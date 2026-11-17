// QuitRules.swift
// Layer: KeelCore / Memory / rules (pure: values in, values out).
// Which apps may get a "Quit" button on the Memory tab. Quit asks an app to quit like Cmd-Q, so it is
// offered only for a real app that the user started themselves: never for macOS itself (Dock, Finder,
// WindowServer, loginwindow, SystemUIServer, Control Center ...), never for an XPC service or a helper
// app inside another app, and never for a group in which no process is the app's main process (a group
// like "MTLCompilerService" has only helpers). The lookup of the running app (bundle identifier,
// NSRunningApplication) is done by the App layer; this file only decides whether Quit is offered.
import Foundation

public enum QuitRules {
    /// Names (the .app folder without ".app", or the process name) that are part of macOS itself.
    static let systemNames: Set<String> = [
        "Dock", "Finder", "WindowServer", "loginwindow", "SystemUIServer", "ControlCenter",
        "NotificationCenter", "Notification Center", "Spotlight", "UserNotificationCenter",
        "coreservicesd", "launchd", "kernel_task"
    ]

    /// Bundle identifiers of those system apps.
    static let systemBundleIds: Set<String> = [
        "com.apple.dock", "com.apple.finder", "com.apple.loginwindow", "com.apple.windowserver",
        "com.apple.systemuiserver", "com.apple.controlcenter", "com.apple.notificationcenterui",
        "com.apple.spotlight", "com.apple.coreservices.uiagent"
    ]

    /// Folders that hold macOS itself.
    static let systemPrefixes: [String] = [
        "/System/", "/usr/libexec/", "/usr/sbin/", "/usr/bin/", "/usr/lib/", "/bin/", "/sbin/",
        "/Library/Apple/", "/private/var/db/"
    ]

    /// True when the group may be offered a Quit button.
    /// - bundlePath: the main app's .app folder ("/Applications/1Password.app"), nil when unknown.
    /// - bundleId: its CFBundleIdentifier, nil when it could not be read (the app is then found by pid).
    /// - hasMainApp: the group has a process that is the app's main process (not only helpers).
    public static func canOfferQuit(bundlePath: String?, bundleId: String?, hasMainApp: Bool) -> Bool {
        guard hasMainApp, var path = bundlePath, !path.isEmpty else { return false }
        while path.count > 1 && path.hasSuffix("/") { path.removeLast() }

        // A real app bundle, not a helper inside another app and not an XPC service.
        guard path.hasSuffix(".app") else { return false }
        if path.components(separatedBy: ".app/").count > 1 { return false }
        if path.contains(".xpc") { return false }

        // macOS itself.
        for prefix in systemPrefixes where path.hasPrefix(prefix) { return false }
        let name = appName(ofPath: path)
        if systemNames.contains(name) { return false }
        if let id = bundleId?.lowercased(), systemBundleIds.contains(id) { return false }
        return true
    }

    /// "1Password" for "/Applications/1Password.app".
    static func appName(ofPath path: String) -> String {
        let last = path.split(separator: "/").last.map(String.init) ?? path
        return last.hasSuffix(".app") ? String(last.dropLast(4)) : last
    }

    /// Terminal and iTerm2: quitting one ends the shells (and the agent sessions) running in it.
    public static func isTerminalApp(name: String, bundleId: String?) -> Bool {
        if name == "Terminal" || name == "iTerm2" || name == "iTerm" { return true }
        guard let id = bundleId?.lowercased() else { return false }
        return id == "com.apple.terminal" || id == "com.googlecode.iterm2"
    }

    /// The `AgentSession.host` value for a terminal app ("Terminal", "iTerm2"), nil for other apps.
    public static func sessionHost(forApp name: String, bundleId: String?) -> String? {
        guard isTerminalApp(name: name, bundleId: bundleId) else { return nil }
        switch bundleId?.lowercased() {
        case "com.googlecode.iterm2": return "iTerm2"
        case "com.apple.terminal": return "Terminal"
        default: break
        }
        return name == "iTerm" ? "iTerm2" : name
    }

    /// The extra line of the confirm card when a terminal is quit.
    public static let terminalWarning = "Sessions running in it will end."
}
