// LoginItemRules.swift
// Layer: KeelCore / Core / rules (pure).
// The decisions behind "Open at login": where the app is running from (a translocated copy or a disk image
// cannot be opened at login), which way to open it (macOS's login item for a Developer ID build, a launch agent
// for an ad-hoc build), what to do at launch to put it right (self-heal), the text of the launch agent file, and
// the sentences Settings shows. No IO and no ServiceManagement here: the App layer reads the system and passes
// values in.
import Foundation

/// Where the running app lives.
public enum LoginItemLocation: Equatable {
    /// In /Applications or ~/Applications.
    case applications
    /// A normal folder somewhere else (Downloads after a Finder move, a build folder, an external disk).
    case elsewhere
    /// A temporary read-only copy macOS made for a quarantined app (App Translocation). The path
    /// disappears when the app quits or the Mac restarts, so a login item recorded from it never starts.
    case translocated
    /// On a mounted disk image (a read-only volume under /Volumes). It is gone once the image is ejected.
    case diskImage
    /// Not an .app folder (`swift run`): there is no login item to make.
    case notAnApp
}

/// What `SMAppService.mainApp.status` said, copied here so this file needs no ServiceManagement.
public enum LoginItemSystemStatus: Equatable {
    case enabled
    /// Registered, but the user has to allow it in System Settings > General > Login Items.
    case requiresApproval
    case notRegistered
    case notFound
}

/// How the running app is signed, as far as Open at login cares.
public enum LoginItemSigning: Equatable {
    /// Signed with a team identity (Developer ID). macOS knows the app by its team and bundle id.
    case developerID
    /// Ad hoc (or unsigned): no team. macOS knows the app only by the hash of this exact build.
    case adHoc
}

/// The launch agent file, as Keel finds it.
public enum LoginAgentState: Equatable {
    case missing
    /// Keel's file with today's command (`open -b <bundle id>`).
    case current
    /// Keel's file from an older version (`open -a <path>`) or one that cannot be read: it is written again.
    case stale
}

/// What Keel does at launch about Open at login.
public enum LoginItemHeal: Equatable {
    case nothing
    /// Register again (the system lost the record, or it never stuck).
    case register
    /// Unregister, then register, so the record points at the app where it is now.
    case reregister
    /// Write (or refresh) the launch agent and drop macOS's login item for Keel, so one thing opens Keel.
    case useAgent
}

public enum LoginItemRules {
    /// The label and file name of the launch agent.
    public static let agentLabel = "app.keel.mac.login"
    /// Keel's bundle id, used when the running app has none (`swift run`).
    public static let appBundleId = "app.keel.mac"

    // MARK: - Where the app is

    public static func isTranslocated(path: String) -> Bool {
        path.contains("/AppTranslocation/")
    }

    /// True for a path inside /Applications or ~/Applications (a subfolder counts).
    public static func isInApplications(path: String, home: String) -> Bool {
        if path.hasPrefix("/Applications/") { return true }
        return !home.isEmpty && path.hasPrefix(home + "/Applications/")
    }

    /// `volumeIsReadOnly` is what the App layer read for a path under /Volumes (nil when unknown or not asked).
    /// A read-only volume there is a disk image; so is an unknown one, because registering from a disk image
    /// makes a login item that dies at the next eject. An external disk that can be written to is `elsewhere`.
    public static func location(bundlePath: String, home: String, volumeIsReadOnly: Bool? = nil) -> LoginItemLocation {
        var path = bundlePath
        while path.count > 1 && path.hasSuffix("/") { path.removeLast() }
        if isTranslocated(path: path) { return .translocated }
        if !path.hasSuffix(".app") { return .notAnApp }
        if path.hasPrefix("/Volumes/") && volumeIsReadOnly != false { return .diskImage }
        return isInApplications(path: path, home: home) ? .applications : .elsewhere
    }

    /// True when the app should be moved before Open at login can be trusted: Settings then shows the note.
    public static func needsMove(_ location: LoginItemLocation) -> Bool {
        switch location {
        case .translocated, .diskImage, .elsewhere: return true
        case .applications, .notAnApp: return false
        }
    }

    /// Open at login is only set up from a stable .app path: never from a translocated copy or a disk image.
    public static func canRegister(_ location: LoginItemLocation) -> Bool {
        location == .applications || location == .elsewhere
    }

    // MARK: - Which way

    /// No team identifier in the signature means ad hoc (or unsigned).
    public static func signing(teamIdentifier: String?) -> LoginItemSigning {
        guard let team = teamIdentifier, !team.isEmpty else { return .adHoc }
        return .developerID
    }

    /// An ad-hoc build opens through the launch agent. macOS keeps an ad-hoc login item by the hash of that one
    /// build, and every update is a new hash: the record can stay "enabled" in System Settings while it no longer
    /// opens the new copy. The agent runs Apple's `/usr/bin/open -b <bundle id>`, which does not depend on Keel's
    /// signature or path, so it survives updates and moves. A Developer ID build uses macOS's login item first.
    public static func prefersLaunchAgent(_ signing: LoginItemSigning) -> Bool {
        signing == .adHoc
    }

    // MARK: - Registration (Developer ID)

    /// After a register call: true when the system did not take the item, so the launch agent is the
    /// next try. `.requiresApproval` is not a failure (the user decides), and it must never be
    /// worked around, because that would override a "no" in System Settings.
    public static func needsFallback(after status: LoginItemSystemStatus, location: LoginItemLocation) -> Bool {
        guard canRegister(location) else { return false }
        return status == .notRegistered || status == .notFound
    }

    /// Which build of the app is running: the version, the executable's modification time (whole seconds)
    /// and its size. A rebuild or a replaced app changes it. nil when the date or size could not be read,
    /// and then no repair is based on it.
    public static func buildStamp(version: String?, modified: Date?, size: UInt64?) -> String? {
        guard let modified = modified, let size = size else { return nil }
        let seconds = Int64(modified.timeIntervalSince1970.rounded(.down))
        return "\(version ?? "-")|\(seconds)|\(size)"
    }

    /// What to do at launch. `intent` is the stored "wants Open at login"; `storedPath` and `storedStamp` are
    /// the app path and build Keel recorded after its last good registration (nil when none); `currentStamp`
    /// is the running build (nil when unknown: the stamp is then ignored). `signing` and `agent` pick the way:
    /// an ad-hoc build is kept on the launch agent (see `prefersLaunchAgent`).
    public static func selfHeal(intent: Bool, status: LoginItemSystemStatus, storedPath: String?,
                                currentPath: String, location: LoginItemLocation,
                                storedStamp: String? = nil, currentStamp: String? = nil,
                                signing: LoginItemSigning = .developerID,
                                agent: LoginAgentState = .missing) -> LoginItemHeal {
        guard canRegister(location) else { return .nothing }
        if prefersLaunchAgent(signing) {
            return selfHealWithAgent(intent: intent, status: status, storedPath: storedPath, agent: agent)
        }
        switch status {
        case .requiresApproval:
            // The user has not allowed it, or switched it off in System Settings. That is their choice.
            return .nothing
        case .notRegistered, .notFound:
            return intent ? .register : .nothing
        case .enabled:
            if intent {
                if storedPath != currentPath { return .reregister }
                // Same path, another build: macOS may still say "enabled" for a record that no longer opens
                // this app. Register once more; the new stamp is stored only after that worked, so an
                // unchanged build never repeats it.
                if let current = currentStamp, storedStamp != current { return .reregister }
                return .nothing
            }
            // Enabled with no stored intent: it was switched on by v0.9.0, which kept no record of where the
            // app was. Make it point at this copy once; the path is stored afterwards.
            return storedPath == nil ? .reregister : .nothing
        }
    }

    /// The ad-hoc branch of `selfHeal`. Wanted (or on from v0.9.0, which kept no record): the agent must be
    /// current, and macOS's own login item must go, so Keel is opened once. A login item waiting for approval
    /// is left alone: that may be a "no" in System Settings, and the agent must not go around it.
    private static func selfHealWithAgent(intent: Bool, status: LoginItemSystemStatus, storedPath: String?,
                                          agent: LoginAgentState) -> LoginItemHeal {
        if status == .requiresApproval { return .nothing }
        let wanted = intent || (status == .enabled && storedPath == nil)
        guard wanted else { return .nothing }
        return agent != .current || status == .enabled ? .useAgent : .nothing
    }

    // MARK: - The launch agent

    /// What the agent runs: Apple's `open`, by bundle id, so the path of Keel does not matter.
    public static func agentProgramArguments(bundleId: String) -> [String] {
        ["/usr/bin/open", "-b", bundleId]
    }

    /// The text of ~/Library/LaunchAgents/app.keel.mac.login.plist. It loads at the next login by itself,
    /// so nothing runs `launchctl`.
    public static func agentPlistData(bundleId: String) throws -> Data {
        let plist: [String: Any] = [
            "Label": agentLabel,
            "ProgramArguments": agentProgramArguments(bundleId: bundleId),
            "RunAtLoad": true,
            "LimitLoadToSessionType": "Aqua"
        ]
        return try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    }

    /// Reads the file's bytes (nil when there is no file): current only when it has Keel's label and runs
    /// today's command for this bundle id.
    public static func agentState(data: Data?, bundleId: String) -> LoginAgentState {
        guard let data = data else { return .missing }
        guard let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let plist = object as? [String: Any],
              plist["Label"] as? String == agentLabel,
              plist["ProgramArguments"] as? [String] == agentProgramArguments(bundleId: bundleId) else { return .stale }
        return .current
    }
}

/// The sentences Settings (and the last setup screen) show for Open at login.
public enum LoginItemText {
    /// The heading over the place note in Settings, with Show in Finder and Open Applications.
    public static let placeTitle = "Move Keel to Applications"
    public static let translocated = "Keel is running from a temporary copy macOS made, so it can't open at login. "
        + "Quit Keel, drag Keel on its own into Applications (if it is there already, drag it to the Desktop and back), "
        + "then open it from Applications."
    public static let diskImage = "Keel is running from the disk image, so it can't open at login. "
        + "Drag Keel to Applications, open it from there, then eject the disk image."
    public static let elsewhere = "Keel is not in your Applications folder. Move it there, then open it from there, "
        + "so Open at login keeps finding it."
    public static let approval = "Allow Keel in System Settings > Login Items"
    /// The caption under the switch while the launch agent opens Keel.
    public static let agentCaption = "Opens through a launch agent. If Keel does not open at login, check "
        + "Allow in the Background in System Settings > Login Items."
    /// The exact words (with the file and command) under "Details".
    public static let launchAgent = "Keel opens at login through ~/Library/LaunchAgents/app.keel.mac.login.plist, "
        + "which runs open -b app.keel.mac. It keeps working after updates and when Keel moves."
    /// The caption while the switch waits for macOS.
    public static let working = "Checking with macOS\u{2026}"
    public static let notTaken = "macOS did not turn Open at login on."

    /// The note under Open at login, or nil when the app is where it should be.
    public static func placeNote(for location: LoginItemLocation) -> String? {
        switch location {
        case .translocated: return translocated
        case .diskImage: return diskImage
        case .elsewhere: return elsewhere
        case .applications, .notAnApp: return nil
        }
    }

    /// The answer to turning the switch on where that cannot work, with the next step; nil where it can.
    public static func cannotTurnOn(for location: LoginItemLocation) -> String? {
        switch location {
        case .translocated:
            return "Keel is running from a temporary copy macOS made. Move Keel to Applications on its own, "
                + "open it from there, then turn this on."
        case .diskImage:
            return "Keel is running from the disk image. Drag it to Applications, open it from there, then turn this on."
        case .notAnApp:
            return "Open at login needs Keel.app. This copy of Keel runs without one."
        case .applications, .elsewhere:
            return nil
        }
    }

    /// A change that macOS refused, with the reason it gave and the next step.
    public static func failed(_ reason: String) -> String {
        let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        let sentence = trimmed.hasSuffix(".") ? trimmed : trimmed + "."
        return "Could not change Open at login: \(sentence) You can add Keel by hand in System Settings > General > Login Items."
    }
}
