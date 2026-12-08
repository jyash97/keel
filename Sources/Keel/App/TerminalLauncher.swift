// TerminalLauncher.swift
// Layer: App (AppKit glue).
// Two jobs: Jump (bring the tab, terminal, editor window or app that hosts an agent to the front, as KeelCore's
// JumpTargetRules decided), and open a new Terminal or iTerm2 window for one account (Claude profile + Codex home).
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

    /// Jump: brings forward what KeelCore's `JumpTargetRules` decided for the session whose root is `pid`.
    ///   - terminalTab: the app, then (AppleScript, in the background) the exact tab, un-minimised (`activateApp`);
    ///   - terminalApp / app: the app itself (Keel can't pick a tab there);
    ///   - editorWindow: the session's folder is opened in that editor, which brings forward the window that has it
    ///     open (or opens one); just the app when the folder is gone;
    ///   - none: nothing (callers do not pass it).
    /// Returns false when the app is not running or could not be found.
    static func jump(to target: JumpTarget, pid: Int32) -> Bool {
        switch target {
        case .terminalTab(let app):
            return activateApp(owning: pid, app: app)
        case .terminalApp(let app), .app(let app):
            guard let running = runningApp(for: app) else { return false }
            return bringForward(running)
        case .editorWindow(let app, let folder):
            guard let running = runningApp(for: app) else { return false }
            return openFolder(folder, in: running)
        case .none:
            return false
        }
    }

    /// Brings the window that hosts an agent to the front.
    ///   1. Find the app: the one Jump named (`app`), else from TerminalLocator's clues (parent chain,
    ///      __CFBundleIdentifier, TERM_PROGRAM).
    ///   2. Activate the app right away (main thread, instant).
    ///   3. In Terminal and iTerm2, ask the app (AppleScript, in the background) to select the tab
    ///      whose terminal device is the session's ("/dev/ttys003"), un-minimise its window and come forward.
    ///      macOS asks once for permission to control Terminal / iTerm2; if you say no, the app is still in front.
    /// Returns false only when no app could be found at all.
    static func activateApp(owning pid: Int32, app known: HostAppRef? = nil) -> Bool {
        let location = TerminalLocator.locate(pid: pid)
        guard let app = known.flatMap({ runningApp(for: $0) }) ?? runningApp(for: location)
                ?? NSRunningApplication(processIdentifier: pid) else {
            return false
        }
        let activated = bringForward(app)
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
        // The environment's bundle id first: it tells Cursor and Windsurf from VS Code, which TERM_PROGRAM cannot.
        for id in [location.bundleId, TerminalLocator.bundleId(forTermProgram: location.termProgram)] {
            if let id = id, let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first {
                return app
            }
        }
        return nil
    }

    /// The running app a Jump names: by its .app folder (seen in the parent chain), then its bundle ids in order, then
    /// its .app folder name. nil when it is not running.
    private static func runningApp(for ref: HostAppRef) -> NSRunningApplication? {
        let running = NSWorkspace.shared.runningApplications
        if let path = ref.bundlePath, let app = running.first(where: { $0.bundleURL?.path == path }) {
            return app
        }
        for id in ref.bundleIds {
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first { return app }
        }
        if let name = ref.bundleName,
           let app = running.first(where: { $0.bundleURL?.deletingPathExtension().lastPathComponent == name }) {
            return app
        }
        return nil
    }

    /// Brings another app forward. macOS 14 and later let an app come forward only when the app in front hands over,
    /// so Keel gives way to it first.
    private static func bringForward(_ app: NSRunningApplication) -> Bool {
        if #available(macOS 14.0, *), NSApp.isActive {
            NSApp.yieldActivation(to: app)
        }
        if app.isHidden { _ = app.unhide() }
        return Activation.activate(app)
    }

    /// Opens `folder` in the editor `app` (like dragging the folder onto its icon): an editor that has the folder open
    /// brings that window forward. Not added to Recent Items. When the folder is gone, only the app comes forward.
    private static func openFolder(_ folder: String, in app: NSRunningApplication) -> Bool {
        var isDirectory: ObjCBool = false
        guard let appURL = app.bundleURL,
              FileManager.default.fileExists(atPath: folder, isDirectory: &isDirectory), isDirectory.boolValue else {
            return bringForward(app)
        }
        if #available(macOS 14.0, *), NSApp.isActive {
            NSApp.yieldActivation(to: app)
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.addsToRecentItems = false
        NSWorkspace.shared.open([URL(fileURLWithPath: folder, isDirectory: true)], withApplicationAt: appURL,
                                configuration: configuration) { _, error in
            guard let error = error else { return }
            // The folder could not be handed over: the app still comes forward.
            NSLog("Keel: could not open the session's folder in its editor (%@)", error.localizedDescription)
            DispatchQueue.main.async { _ = Activation.activate(app) }
        }
        return true
    }

    /// Selects the tab that owns `tty` in Terminal or iTerm2, un-minimises its window and brings the app forward (the
    /// activation above can lose to a window macOS restores). Other apps: nothing to do.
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
                            try
                                set miniaturized of w to false
                            end try
                            set selected of t to true
                            set index of w to 1
                            activate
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
                                try
                                    set miniaturized of w to false
                                end try
                                select w
                                select t
                                select s
                                activate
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
    /// once, per app, for permission to control it. The new window must end up in front AND be the one that takes
    /// the keyboard (`openScript`): typing into an older window of another account was the bug this guards against.
    /// - completion: runs on the main thread with false when the window could not be opened (a refused or
    ///   unanswered Automation prompt, or the app failed), so the caller can say so: the panel has closed by then,
    ///   and a sign-in that silently never starts looks like a broken button.
    static func openTerminal(_ launch: TerminalLaunch, completion: ((Bool) -> Void)? = nil) {
        let appId = launch.app.bundleId
        let coldStart = NSRunningApplication.runningApplications(withBundleIdentifier: appId).isEmpty
        // macOS 14 and later only let an app come forward when the app in front hands over: Keel gives way to the
        // terminal it is about to open, so the script's `activate` is not ignored.
        if #available(macOS 14.0, *), NSApp.isActive {
            NSApp.yieldActivation(toApplicationWithBundleIdentifier: appId)
        }
        let script = openScript(launch, coldStart: coldStart)
        runAppleScript(script, appId: appId, timeout: coldStart ? 20 : 10, what: "open \(launch.app.displayName)",
                       done: { ok in
            // Last safety net: the script ran but the terminal is still not the app in front.
            if ok, NSWorkspace.shared.frontmostApplication?.bundleIdentifier != appId,
               let app = NSRunningApplication.runningApplications(withBundleIdentifier: appId).first {
                _ = Activation.activate(app)
            }
            completion?(ok)
        })
    }

    /// The script behind `openTerminal`. Internal so tests can read it.
    ///
    /// Why this order: when an app that is in the background is brought forward, macOS gives the keyboard back to
    /// the window that had it last (an older window, with its own account). Raising a window (`index`) moves it on
    /// top but does not give it the keyboard. So the app is brought forward FIRST (waiting, up to two seconds, until
    /// it really is in front), and only then is the new window made: a window made by the app in front takes the
    /// keyboard. Then that window is found by its terminal device and made frontmost again, which also covers
    /// windows macOS restores a moment later when the app was not running (`coldStart`).
    ///
    /// Terminal: `do script` without `in window ...` always makes a NEW window with a fresh shell, so the line never
    /// lands in a window that was already there. iTerm2: `create window with default profile`, `write text` into
    /// its session, then `select` it. The title and the final raise are niceties: if refused, the window and the
    /// command still stand.
    static func openScript(_ launch: TerminalLaunch, coldStart: Bool) -> String {
        let command = appleScriptEscape(launch.command)
        let title = appleScriptEscape(launch.title)
        let settle = coldStart ? "\n    delay 0.6\n    activate" : ""
        // Terminal was not running: it opened its usual window (with no account set) as it started. Keel's line goes
        // into that one window when it is the only one and nothing runs in it, so no second, plain window is left
        // behind the right one. Otherwise (windows restored from last time, or one that is busy) a new window.
        let reuse = coldStart ? """

                set newTab to missing value
                if (count of windows) is 1 then
                    try
                        if not (busy of selected tab of window 1) then set newTab to do script "\(command)" in window 1
                    end try
                end if
                if newTab is missing value then set newTab to do script "\(command)"
            """ : "\n    set newTab to do script \"\(command)\""
        switch launch.app {
        case .terminal:
            return """
            tell application id "com.apple.Terminal"
                activate
                repeat 40 times
                    if frontmost then exit repeat
                    delay 0.05
                end repeat\(reuse)
                try
                    set custom title of newTab to "\(title)"
                end try\(settle)
                try
                    set newTTY to tty of newTab
                    repeat with w in windows
                        repeat with t in tabs of w
                            if tty of t is newTTY then
                                set selected of t to true
                                set index of w to 1
                                try
                                    set frontmost of w to true
                                end try
                                return
                            end if
                        end repeat
                    end repeat
                end try
            end tell
            """
        case .iterm2:
            return """
            tell application id "com.googlecode.iterm2"
                activate
                repeat 40 times
                    if frontmost then exit repeat
                    delay 0.05
                end repeat
                set newWindow to (create window with default profile)
                tell current session of newWindow
                    write text "\(command)"
                    try
                        set name to "\(title)"
                    end try
                end tell\(settle)
                try
                    select newWindow
                end try
            end tell
            """
        }
    }

    /// Escapes backslashes and double quotes for use inside an AppleScript string.
    static func appleScriptEscape(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }
}
