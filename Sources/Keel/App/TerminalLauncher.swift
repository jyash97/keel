// TerminalLauncher.swift
// Layer: App (AppKit glue).
// Two jobs: bring the terminal app that hosts an agent to the front, and open a new Terminal or
// iTerm2 window for one account (Claude profile + Codex home).
//
// AppleScript is run through /usr/bin/osascript on a background queue with a timeout, never on the
// main thread: the first run waits for the user to answer macOS's Automation prompt, and a busy
// Terminal can take a long time to reply, which would freeze the whole panel.
import AppKit
import KeelCore

enum TerminalLauncher {

    /// One script at a time, off the main thread. The tab title reads have their own queue
    /// (TerminalTitleReader), so a slow read never makes a Jump wait.
    static let scriptQueue = DispatchQueue(label: "app.keel.osascript", qos: .userInitiated)

    /// Brings the window that hosts an agent to the front.
    ///   1. Find the app (see TerminalLocator: parent chain, __CFBundleIdentifier, TERM_PROGRAM).
    ///   2. Activate the app right away (main thread, instant).
    ///   3. In Terminal and iTerm2, ask the app (AppleScript, in the background) to select the tab
    ///      whose terminal device is the session's ("/dev/ttys003"). macOS asks once for permission
    ///      to control Terminal / iTerm2; if you say no, the app is still in front.
    /// Returns false only when no app could be found at all.
    static func activateApp(owning pid: Int32) -> Bool {
        let location = TerminalLocator.locate(pid: pid)
        guard let app = runningApp(for: location) ?? NSRunningApplication(processIdentifier: pid) else {
            return false
        }
        let activated = Activation.activate(app)
        if let tty = location.tty, let id = app.bundleIdentifier {
            selectTab(appId: id, tty: tty)   // returns at once; the tab switch follows a moment later
        }
        return activated
    }

    private static func runningApp(for location: TerminalLocation) -> NSRunningApplication? {
        let running = NSWorkspace.shared.runningApplications
        if let path = location.bundlePath, let app = running.first(where: { $0.bundleURL?.path == path }) {
            return app
        }
        for id in [location.bundleId, TerminalLocator.bundleId(forTermProgram: location.termProgram)] {
            if let id = id, let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first {
                return app
            }
        }
        return nil
    }

    /// Selects the tab that owns `tty` in Terminal or iTerm2. Other apps: nothing to do.
    private static func selectTab(appId: String, tty: String) {
        let device = appleScriptEscape(tty)
        let script: String
        switch appId {
        case "com.apple.Terminal":
            script = """
            tell application id "com.apple.Terminal"
                repeat with w in windows
                    repeat with t in tabs of w
                        if tty of t is "\(device)" then
                            set selected of t to true
                            set index of w to 1
                            return
                        end if
                    end repeat
                end repeat
            end tell
            """
        case "com.googlecode.iterm2":
            script = """
            tell application id "com.googlecode.iterm2"
                repeat with w in windows
                    repeat with t in tabs of w
                        repeat with s in sessions of t
                            if tty of s is "\(device)" then
                                select w
                                select t
                                select s
                                return
                            end if
                        end repeat
                    end repeat
                end repeat
            end tell
            """
        default:
            return
        }
        runAppleScript(script, appId: appId, timeout: 5, what: "select the terminal tab")
    }

    /// Apps that a Jump or "Open terminal" has really been allowed to control in this run (the script
    /// ran and succeeded). Only then may the tab-title reader ask the app anything: it must never be
    /// the one to bring up macOS's Automation prompt, because it runs by itself in the background.
    /// Not saved: a new run starts empty, and the first Jump after launch unlocks the titles.
    /// Read from the work queue and written from `scriptQueue`, so it has its own lock.
    private static let grantLock = NSLock()
    private static var granted = Set<String>()

    static func automationGranted(for appId: String) -> Bool {
        grantLock.lock()
        defer { grantLock.unlock() }
        return granted.contains(appId)
    }

    private static func markGranted(_ appId: String) {
        grantLock.lock()
        granted.insert(appId)
        grantLock.unlock()
    }

    /// Apps whose Automation prompt has been answered at least once in this run (a script finished
    /// or failed without hitting the timeout). Touched only inside `scriptQueue`, which is serial.
    private static var answered = Set<String>()

    /// How long the first script for an app may wait: the user may take a while to answer the
    /// macOS Automation prompt, and killing osascript meanwhile would lose the first Jump.
    private static let firstRunTimeout: TimeInterval = 120

    /// Runs `script` with /usr/bin/osascript on a background queue. macOS counts Keel as the app
    /// asking (osascript is Keel's child), so the Automation prompt and its permission say "Keel".
    /// The first script for each app gets a long timeout (the prompt); after that, `timeout`.
    /// - done: runs on the main thread with true when the script ran, false when it failed, was refused (the
    ///   Automation prompt answered "Don't Allow", or turned off in System Settings) or timed out.
    private static func runAppleScript(_ script: String, appId: String, timeout: TimeInterval, what: String,
                                       done: ((Bool) -> Void)? = nil) {
        scriptQueue.async {
            let limit = answered.contains(appId) ? timeout : firstRunTimeout
            let result = Shell.run(executable: "/usr/bin/osascript", args: ["-e", script], timeout: limit)
            // A denial answers quickly, so it counts as answered too. Only a timeout does not.
            if !result.timedOut { answered.insert(appId) }
            if result.ok { markGranted(appId) }
            if !result.ok {
                NSLog("Keel: could not \(what) (exit \(result.exitCode)\(result.timedOut ? ", timed out" : ""))")
            }
            if let done = done {
                let ok = result.ok
                DispatchQueue.main.async { done(ok) }
            }
        }
    }

    /// Opens a new window in Terminal or iTerm2, types `launch.command` into its shell and names the
    /// tab. The command (built by TerminalCommandRules) sets CLAUDE_CONFIG_DIR and CODEX_HOME for one
    /// account; no shell file is touched. This uses AppleScript (in the background), so macOS asks
    /// once, per app, for permission to control it. Terminal opens a new window with a plain `do script`
    /// (never `in window 1`, which could be a restored window); iTerm2 gets `create window with default
    /// profile` and `write text` into that new window's current session.
    /// - completion: runs on the main thread with false when the window could not be opened (a refused or
    ///   unanswered Automation prompt, or the app failed), so the caller can say so: the panel has closed by then,
    ///   and a sign-in that silently never starts looks like a broken button.
    static func openTerminal(_ launch: TerminalLaunch, completion: ((Bool) -> Void)? = nil) {
        let command = appleScriptEscape(launch.command)
        let title = appleScriptEscape(launch.title)
        let script: String
        switch launch.app {
        case .terminal:
            // `do script` without `in window ...` always makes a NEW window with a fresh shell, so the line
            // never lands in a window that was already there. (Typing into `window 1` after a short wait,
            // when Terminal was not running, could hit a window macOS restored from the last session, with
            // its own account and maybe a program running in it.) When Terminal starts it may also open its
            // usual empty window; that one is left alone, but it must not end up in front: a person who looks at
            // that plain window sees a terminal with no account set (so ~/.claude's) and takes it for this one. So
            // the script makes the window first and only then activates Terminal, with Keel's window raised to the
            // front.
            // The title and the raise are niceties: if Terminal refuses them, the window and the command still stand.
            script = """
            tell application "Terminal"
                set newTab to do script "\(command)"
                try
                    set custom title of newTab to "\(title)"
                end try
                try
                    set keelWindow to first window whose selected tab is newTab
                    set index of keelWindow to 1
                end try
                activate
            end tell
            """
        case .iterm2:
            script = """
            tell application "iTerm2"
                activate
                set newWindow to (create window with default profile)
                tell current session of newWindow
                    write text "\(command)"
                    try
                        set name to "\(title)"
                    end try
                end tell
            end tell
            """
        }
        runAppleScript(script, appId: launch.app.bundleId, timeout: 10, what: "open \(launch.app.displayName)",
                       done: completion)
    }

    /// Escapes backslashes and double quotes for use inside an AppleScript string.
    static func appleScriptEscape(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }
}
