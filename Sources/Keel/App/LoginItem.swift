// LoginItem.swift
// Layer: App (ServiceManagement glue).
// "Open at login" using SMAppService (macOS 13+). Works for a built .app; it may throw when run as
// a bare executable, and the Settings screen shows that error. The decisions (where the app runs,
// what to repair at launch, the fallback file) are pure and live in KeelCore/Core/LoginItemRules.
//   - It never registers a translocated copy: macOS would record a temporary path that is gone after a restart.
//   - After every register call it reads the status back and reports that, not what it hoped for.
//   - If macOS does not take the item, it writes a launch agent file instead (LoginAgentFile).
import Foundation
import ServiceManagement
import KeelCore

enum LoginItem {
    /// The path of the running app, the same value AppModel stores after a good registration.
    static var bundlePath: String { Bundle.main.bundleURL.path }

    static var location: LoginItemLocation {
        LoginItemRules.location(bundlePath: bundlePath, home: NSHomeDirectory())
    }

    private static var agent: LoginAgentFile { LoginAgentFile() }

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

    /// Reads the system's answer. Not free: AppModel keeps the result and refreshes it when the
    /// panel opens, so Settings never calls this while it draws.
    static var status: LoginItemStatus {
        switch systemStatus {
        case .enabled: return .enabled
        case .requiresApproval: return .needsApproval
        case .notRegistered, .notFound: return agent.isInstalled ? .launchAgent : .off
        }
    }

    /// Registers, reads the status back, and falls back to the launch agent file when macOS does not
    /// take the item. A throw from `register()` only matters when the status still says "not taken".
    static func enable() -> LoginItemResult {
        let place = location
        if place == .translocated {
            return LoginItemResult(status: status, error: LoginItemText.moveFirst)
        }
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
            return LoginItemResult(status: .off, error: "Could not change Open at login: \(reason)")
        }
        do {
            try agent.install(bundlePath: bundlePath)
            return LoginItemResult(status: .launchAgent, error: nil)
        } catch {
            return LoginItemResult(status: .off, error: "Could not change Open at login: \(reason) \(error.localizedDescription)")
        }
    }

    /// Unregisters, removes the fallback file, and reports an error only when it is still on afterwards.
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
            return LoginItemResult(status: now, error: "Could not change Open at login: \(reason)")
        }
        return LoginItemResult(status: now, error: nil)
    }

    /// The launch repair: asks LoginItemRules what to do, then does it.
    static func heal(wantsOpenAtLogin: Bool, storedPath: String?, storedStamp: String?) -> LoginItemResult? {
        let now = systemStatus
        // macOS has the item (or waits for the user): a fallback file from an earlier launch would only
        // open Keel a second time, or around a "no" in System Settings.
        if now == .enabled || now == .requiresApproval { try? agent.remove() }
        let action = LoginItemRules.selfHeal(intent: wantsOpenAtLogin, status: now, storedPath: storedPath,
                                             currentPath: bundlePath, location: location,
                                             storedStamp: storedStamp, currentStamp: buildStamp)
        switch action {
        case .nothing:
            return nil
        case .register:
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
