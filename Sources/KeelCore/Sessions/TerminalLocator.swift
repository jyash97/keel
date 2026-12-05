// TerminalLocator.swift
// Layer: KeelCore / Sessions / services.
// "Where is this agent running?" Everything the Jump button needs to bring the right window to
// the front, gathered from independent clues (any one of them is enough to find the app):
//   1. bundlePath:  walk up the parent chain to the first process inside an .app bundle.
//   2. bundleId:    macOS puts the launching app's id in the environment variable
//                   __CFBundleIdentifier ("com.apple.Terminal", "com.googlecode.iterm2",
//                   Cursor's id ...). Shells and everything started from them inherit it.
//      termProgram: TERM_PROGRAM ("iTerm.app", "ghostty" ...), mapped to a bundle id only when the
//                   first two are missing (`bundleId(forTermProgram:)`).
//   3. tty:         the session's terminal device ("/dev/ttys003"). Terminal and iTerm2 can be
//                   asked (AppleScript) which tab owns that device, so Jump selects the exact tab.
// Only reads; nothing is stored.
import Darwin
import Foundation

public struct TerminalLocation: Equatable {
    public var bundlePath: String?
    public var bundleId: String?
    public var termProgram: String?
    public var tty: String?

    public init(bundlePath: String?, bundleId: String?, termProgram: String?, tty: String?) {
        self.bundlePath = bundlePath
        self.bundleId = bundleId
        self.termProgram = termProgram
        self.tty = tty
    }
}

public enum TerminalLocator {
    public static func locate(pid: Int32) -> TerminalLocation {
        var env: [String: String] = [:]
        if let bytes = Libproc.rawArgs(pid),
           let parsed = ProcArgsParser.parse(bytes: bytes, keepEnv: ["__CFBundleIdentifier", "TERM_PROGRAM"]) {
            env = parsed.env
        }
        return TerminalLocation(bundlePath: ProcessAncestry.owningAppBundlePath(of: pid),
                                bundleId: env["__CFBundleIdentifier"].flatMap { $0.isEmpty ? nil : $0 },
                                termProgram: env["TERM_PROGRAM"],
                                tty: Self.tty(pid: pid))
    }

    /// The terminal device a process is attached to ("/dev/ttys003"), or nil when it has none.
    /// A tab in Terminal or iTerm2 is found by this name (see the Jump button and the tab titles).
    public static func tty(pid: Int32) -> String? {
        Libproc.bsdInfo(pid).flatMap { Libproc.ttyPath($0.ttyDev) }
    }

    /// Bundle id for a TERM_PROGRAM value, used only when the other two clues are missing.
    public static func bundleId(forTermProgram value: String?) -> String? {
        switch value ?? "" {
        case "Apple_Terminal": return "com.apple.Terminal"
        case "iTerm.app": return "com.googlecode.iterm2"
        case "ghostty": return "com.mitchellh.ghostty"
        case "WarpTerminal": return "dev.warp.Warp-Stable"
        case "WezTerm": return "com.github.wez.wezterm"
        case "vscode": return "com.microsoft.VSCode"
        default: return nil
        }
    }
}
