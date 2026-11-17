// LoginItemRules.swift
// Layer: KeelCore / Core / rules (pure).
// The decisions behind "Open at login": where the app is running from (a translocated copy or a folder
// outside Applications cannot be opened at login), what to do at launch to put a login item right
// (self-heal), when the fallback launch agent is needed, the text of that agent file, and the sentences
// Settings shows. No IO and no ServiceManagement here: the App layer reads the system and passes values in.
import Foundation

/// Where the running app lives.
public enum LoginItemLocation: Equatable {
    /// In /Applications or ~/Applications.
    case applications
    /// A normal folder somewhere else (Downloads after a Finder move, a build folder).
    case elsewhere
    /// A temporary read-only copy macOS made for a quarantined app (App Translocation). The path
    /// disappears when the app quits or the Mac restarts, so a login item recorded from it never starts.
    case translocated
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

/// What Keel does at launch about the login item.
public enum LoginItemHeal: Equatable {
    case nothing
    /// Register again (the system lost the record, or it never stuck).
    case register
    /// Unregister, then register, so the record points at the app where it is now.
    case reregister
}

public enum LoginItemRules {
    /// The label and file name of the fallback launch agent.
    public static let agentLabel = "app.keel.mac.login"

    // MARK: - Where the app is

    public static func isTranslocated(path: String) -> Bool {
        path.contains("/AppTranslocation/")
    }

    /// True for a path inside /Applications or ~/Applications (a subfolder counts).
    public static func isInApplications(path: String, home: String) -> Bool {
        if path.hasPrefix("/Applications/") { return true }
        return !home.isEmpty && path.hasPrefix(home + "/Applications/")
    }

    public static func location(bundlePath: String, home: String) -> LoginItemLocation {
        var path = bundlePath
        while path.count > 1 && path.hasSuffix("/") { path.removeLast() }
        if isTranslocated(path: path) { return .translocated }
        if !path.hasSuffix(".app") { return .notAnApp }
        return isInApplications(path: path, home: home) ? .applications : .elsewhere
    }

    /// True when the app should be moved before Open at login can be trusted: Settings then shows the note.
    public static func needsMove(_ location: LoginItemLocation) -> Bool {
        location == .translocated || location == .elsewhere
    }

    /// A login item is only made from a stable .app path, never from a translocated copy.
    public static func canRegister(_ location: LoginItemLocation) -> Bool {
        location == .applications || location == .elsewhere
    }

    // MARK: - Registration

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
    /// is the running build (nil when unknown: the stamp is then ignored).
    public static func selfHeal(intent: Bool, status: LoginItemSystemStatus, storedPath: String?,
                                currentPath: String, location: LoginItemLocation,
                                storedStamp: String? = nil, currentStamp: String? = nil) -> LoginItemHeal {
        guard canRegister(location) else { return .nothing }
        switch status {
        case .requiresApproval:
            // The user has not allowed it, or switched it off in System Settings. That is their choice.
            return .nothing
        case .notRegistered, .notFound:
            return intent ? .register : .nothing
        case .enabled:
            if intent {
                if storedPath != currentPath { return .reregister }
                // Same path, another build: the ad-hoc signature changed, and macOS may still say "enabled"
                // for a record that no longer opens this app. Register once more; the new stamp is stored
                // only after that worked, so an unchanged build never repeats it.
                if let current = currentStamp, storedStamp != current { return .reregister }
                return .nothing
            }
            // Enabled with no stored intent: it was switched on by v0.9.0, which kept no record of where the
            // app was. Make it point at this copy once; the path is stored afterwards.
            return storedPath == nil ? .reregister : .nothing
        }
    }

    // MARK: - The fallback launch agent

    /// The text of ~/Library/LaunchAgents/app.keel.mac.login.plist. It loads at the next login by itself,
    /// so nothing runs `launchctl`.
    public static func agentPlistData(bundlePath: String) throws -> Data {
        let plist: [String: Any] = [
            "Label": agentLabel,
            "ProgramArguments": ["/usr/bin/open", "-a", bundlePath],
            "RunAtLoad": true,
            "LimitLoadToSessionType": "Aqua"
        ]
        return try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    }
}

/// The sentences Settings shows for Open at login.
public enum LoginItemText {
    public static let translocated = "Keel is running from a temporary location, so it can't open at login. "
        + "Move Keel to your Applications folder, then open it from there."
    public static let elsewhere = "Keel is not in your Applications folder. Move it there, then open it from there, "
        + "so Open at login keeps finding it."
    public static let approval = "Allow Keel in System Settings > Login Items"
    public static let launchAgent = "Opens through a launch agent in ~/Library/LaunchAgents, because macOS did not accept Keel as a login item."
    /// The answer to the switch while the app runs translocated.
    public static let moveFirst = "Move Keel to your Applications folder and open it from there, then turn this on."
    public static let notTaken = "macOS did not turn Open at login on."

    /// The note under Open at login, or nil when the app is where it should be.
    public static func placeNote(for location: LoginItemLocation) -> String? {
        switch location {
        case .translocated: return translocated
        case .elsewhere: return elsewhere
        case .applications, .notAnApp: return nil
        }
    }
}
