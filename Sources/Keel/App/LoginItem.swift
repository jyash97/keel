// LoginItem.swift
// Layer: App (ServiceManagement glue).
// "Open at login". Two ways, one at a time, so Keel is never asked to open twice:
//   - an ad-hoc build (no Developer ID, the canary and current release builds) writes a launch agent that runs
//     `open -b app.keel.mac` (LoginAgentFile). macOS keeps an ad-hoc login item by the hash of one build, and an
//     update can leave it "enabled" while it no longer opens the new copy; the agent does not depend on that.
//   - a Developer ID build uses SMAppService (macOS 13+), and the agent only when macOS does not take the item.
// It never sets anything up from a translocated copy or a disk image: both paths are gone after a restart or an
// eject. After every change it reads the state back and reports that, not what it hoped for. The decisions are
// pure and live in KeelCore/Core/LoginItemRules.
import Foundation
import Security
import ServiceManagement
import KeelCore

enum LoginItem {
    /// The path of the running app, the same value AppModel stores after a good registration.
    static var bundlePath: String { Bundle.main.bundleURL.path }

    /// What the launch agent opens.
    static var bundleId: String { Bundle.main.bundleIdentifier ?? LoginItemRules.appBundleId }

    static var location: LoginItemLocation {
        let url = Bundle.main.bundleURL
        return LoginItemRules.location(bundlePath: url.path, home: NSHomeDirectory(),
                                       volumeIsReadOnly: volumeIsReadOnly(url))
    }

    /// Only a path under /Volumes needs the answer (a disk image is read-only; an external disk usually is not).
    /// nil when not asked or unknown.
    static func volumeIsReadOnly(_ url: URL) -> Bool? {
        guard url.path.hasPrefix("/Volumes/") else { return nil }
        return (try? url.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly
    }

    private static var agent: LoginAgentFile { LoginAgentFile() }

    /// Read once from the app's own signature: a team identifier means Developer ID. Anything unreadable counts
    /// as ad hoc, which picks the launch agent, the way that does not depend on the signature.
    static let signing: LoginItemSigning = {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL, [], &code) == errSecSuccess,
              let staticCode = code else { return .adHoc }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: UInt32(kSecCSSigningInformation)), &info) == errSecSuccess,
              let cfInfo = info else { return .adHoc }
        let team = (cfInfo as NSDictionary)[kSecCodeInfoTeamIdentifier as String] as? String
        return LoginItemRules.signing(teamIdentifier: team)
    }()

    /// The running build (`LoginItemRules.buildStamp`): CFBundleVersion, and the executable's date and size.
    /// One file stat, safe on any queue. nil when the executable cannot be read.
    static var buildStamp: String? {
        guard let exe = Bundle.main.executablePath,
              let attrs = try? FileManager.default.attributesOfItem(atPath: exe) else { return nil }
        let version = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
        let size = (attrs[.size] as? NSNumber)?.uint64Value
        return LoginItemRules.buildStamp(version: version, modified: attrs[.modificationDate] as? Date, size: size)
    }

    /// The raw system answer.
    static var systemStatus: LoginItemSystemStatus {
        switch SMAppService.mainApp.status {
        case .enabled: return .enabled
        case .requiresApproval: return .requiresApproval
        case .notRegistered: return .notRegistered
        case .notFound: return .notFound
        @unknown default: return .notFound
        }
    }

    /// Reads the system's answer and the agent file. Not free: AppModel keeps the result and refreshes it when the
    /// panel opens, so Settings never calls this while it draws. On only when something will open Keel: for an
    /// ad-hoc build the agent file is that thing, whatever macOS says about its own (possibly stale) record.
    static var status: LoginItemStatus {
        let agentInstalled = agent.isInstalled
        if LoginItemRules.prefersLaunchAgent(signing) && agentInstalled { return agentStatus }
        switch systemStatus {
        case .enabled: return .enabled
        case .requiresApproval: return .needsApproval
        case .notRegistered, .notFound: return agentInstalled ? agentStatus : .off
        }
    }

    /// The launch agent file is there, but macOS may have it switched off (System Settings > Login Items, "Allow in
    /// the Background"): then nothing opens Keel at login, and the switch must not say on. macOS's answer for a file
    /// in ~/Library/LaunchAgents; only an explicit "needs approval" counts, so a file macOS has not looked at yet
    /// (just written) still reads as on.
    private static var agentStatus: LoginItemStatus {
        let url = URL(fileURLWithPath: agent.path)
        return SMAppService.statusForLegacyPlist(at: url) == .requiresApproval ? .needsApproval : .launchAgent
    }

    /// Turns Open at login on the way that suits this build, then reads the state back. A copy that cannot be
    /// opened at login (translocated, on a disk image, not an .app) gets the reason and the next step.
    static func enable() -> LoginItemResult {
        let place = location
        if let text = LoginItemText.cannotTurnOn(for: place) {
            return LoginItemResult(status: status, error: text)
        }
        if LoginItemRules.prefersLaunchAgent(signing) { return enableWithAgent() }
        return enableWithLoginItem(place: place)
    }

    /// Ad hoc: the launch agent, and macOS's own record for Keel dropped so Keel opens once. A login item that waits
    /// for approval is left to the user (it may be a "no" in System Settings). If the file cannot be written, macOS's
    /// login item is the next try: it works until the next update, and the repair at launch tries the agent again.
    private static func enableWithAgent() -> LoginItemResult {
        let before = systemStatus
        if before == .requiresApproval { return LoginItemResult(status: .needsApproval, error: nil) }
        do {
            if agent.state(bundleId: bundleId) != .current { try agent.install(bundleId: bundleId) }
            if before == .enabled { try? SMAppService.mainApp.unregister() }
            // Switched off in System Settings earlier: the switch shows the "Allow Keel" line, not on.
            return LoginItemResult(status: agentStatus, error: nil)
        } catch {
            let agentReason = error.localizedDescription
            try? SMAppService.mainApp.register()
            switch systemStatus {
            case .enabled: return LoginItemResult(status: .enabled, error: nil)
            case .requiresApproval: return LoginItemResult(status: .needsApproval, error: nil)
            case .notRegistered, .notFound: return LoginItemResult(status: .off, error: LoginItemText.failed(agentReason))
            }
        }
    }

    /// Developer ID: registers, reads the status back, and falls back to the launch agent file when macOS does not
    /// take the item. A throw from `register()` only matters when the status still says "not taken".
    private static func enableWithLoginItem(place: LoginItemLocation) -> LoginItemResult {
        var thrown: Error?
        do {
            try SMAppService.mainApp.register()
        } catch {
            thrown = error
        }
        let after = systemStatus
        switch after {
        case .enabled:
            // macOS has it, so the fallback file would only open a second copy of the request.
            try? agent.remove()
            return LoginItemResult(status: .enabled, error: nil)
        case .requiresApproval:
            // The user decides in System Settings. A launch agent left from an earlier fallback would open
            // Keel anyway while the switch shows off, so it goes.
            try? agent.remove()
            return LoginItemResult(status: .needsApproval, error: nil)
        case .notRegistered, .notFound:
            break
        }
        let reason = thrown?.localizedDescription ?? LoginItemText.notTaken
        guard LoginItemRules.needsFallback(after: after, location: place) else {
            return LoginItemResult(status: .off, error: LoginItemText.failed(reason))
        }
        do {
            try agent.install(bundleId: bundleId)
            return LoginItemResult(status: .launchAgent, error: nil)
        } catch {
            return LoginItemResult(status: .off, error: LoginItemText.failed("\(reason) \(error.localizedDescription)"))
        }
    }

    /// Unregisters, removes the agent file, and reports an error only when it is still on afterwards.
    static func disable() -> LoginItemResult {
        var thrown: Error?
        do {
            try SMAppService.mainApp.unregister()
        } catch {
            thrown = error
        }
        do {
            try agent.remove()
        } catch {
            thrown = thrown ?? error
        }
        let now = status
        if now.isOn {
            let reason = thrown?.localizedDescription ?? "macOS kept it on."
            return LoginItemResult(status: now, error: LoginItemText.failed(reason))
        }
        return LoginItemResult(status: now, error: nil)
    }

    /// The launch repair: asks LoginItemRules what to do, then does it.
    static func heal(wantsOpenAtLogin: Bool, storedPath: String?, storedStamp: String?) -> LoginItemResult? {
        let now = systemStatus
        let usesAgent = LoginItemRules.prefersLaunchAgent(signing)
        // Developer ID: macOS has the item (or waits for the user), so a fallback file from an earlier launch would
        // only open Keel a second time, or around a "no" in System Settings. (For an ad-hoc build the file is the
        // way Keel opens, and the rules below drop macOS's record instead.)
        if !usesAgent && (now == .enabled || now == .requiresApproval) { try? agent.remove() }
        let action = LoginItemRules.selfHeal(intent: wantsOpenAtLogin, status: now, storedPath: storedPath,
                                             currentPath: bundlePath, location: location,
                                             storedStamp: storedStamp, currentStamp: buildStamp,
                                             signing: signing, agent: agent.state(bundleId: bundleId))
        switch action {
        case .nothing:
            return nil
        case .register, .useAgent:
            return enable()
        case .reregister:
            // Drop the old record first so the new one points at this copy.
            try? SMAppService.mainApp.unregister()
            return enable()
        }
    }

    static func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }
}
