// TerminalTitleReader.swift
// Layer: App (AppKit glue).
// Asks Terminal or iTerm2 for the title of every tab, in ONE AppleScript per app, so the panel can
// show the name a session has in its tab ("Fix login redirect") instead of only its folder.
//
// Rules this file keeps (they protect the user's Automation permission and the main thread):
//   - It only asks an app that is already running (asking a closed app would launch it).
//   - It only asks an app that a Jump or "Open terminal" has already been allowed to control in this
//     run (TerminalLauncher.automationGranted). A background read must never be the thing that makes
//     macOS show the "Keel wants to control Terminal" prompt; until then it silently returns nil.
//   - The script itself starts with `if application id "<id>" is running`: the app may have been quit
//     between the check below and the moment the script runs (it can wait behind other work), and
//     `tell application id` alone would launch it again.
//   - The script runs through /usr/bin/osascript with a short timeout, never on the main thread, on
//     its own serial queue (a slow read never makes a Jump wait). Any failure (denied, busy, timed
//     out) is nil, with no alert.
//   - The titles come back as plain text lines "tty<TAB>title" ("tty<TAB>title<TAB>profile" for
//     iTerm2) and are parsed by TerminalTitleRules. The TAB and the line break are made with
//     `character id 9` and `character id 10` BEFORE the `tell` block: inside it the word `tab` is
//     the app's class (a tab of a window), not the character. They are handed to the caller and
//     kept nowhere here: not on disk, not in a log.
import AppKit
import KeelCore

enum TerminalTitleReader {

    /// How long one read may take before it is given up (a busy terminal can be slow to answer).
    private static let timeout: TimeInterval = 4

    /// Titles are read on their own queue: the Jump scripts (TerminalLauncher.scriptQueue) can last
    /// seconds, and a read must not wait for them nor they for a read.
    private static let titleQueue = DispatchQueue(label: "app.keel.osascript.titles", qos: .utility)

    /// The app's bundle id and its AppleScript, for the host names Keel uses ("Terminal", "iTerm2").
    /// nil for any other host: nothing else can be asked for its tab titles.
    private static func app(forHost host: String) -> (id: String, withProfile: Bool, script: String)? {
        switch host {
        case "Terminal":
            // `custom title` is the name a user or program gave the tab. Terminal's tab has no `name`
            // (only its window has), so the selected tab falls back to the window's title, which
            // `TerminalTitleRules.clean` splits at its em dashes (shell, size and so on are dropped there).
            // Each is read inside `try`, so a tab that does not answer gives an empty title instead
            // of an error.
            return ("com.apple.Terminal", false, """
            set sep to character id 9
            set nl to character id 10
            if application id "com.apple.Terminal" is running then
                tell application id "com.apple.Terminal"
                    set outText to ""
                    repeat with w in windows
                        repeat with t in tabs of w
                            set ttl to ""
                            try
                                set ttl to custom title of t
                            end try
                            if ttl is "" then
                                try
                                    if selected of t then set ttl to name of w
                                end try
                            end if
                            try
                                set outText to outText & (tty of t) & sep & ttl & nl
                            end try
                        end repeat
                    end repeat
                    return outText
                end tell
            end if
            return ""
            """)
        case "iTerm2":
            // The profile name is a third column: iTerm2 names a session "Default (codex)" until
            // something sets a title, and the profile name is how that is recognised.
            return ("com.googlecode.iterm2", true, """
            set sep to character id 9
            set nl to character id 10
            if application id "com.googlecode.iterm2" is running then
                tell application id "com.googlecode.iterm2"
                    set outText to ""
                    repeat with w in windows
                        repeat with t in tabs of w
                            repeat with s in sessions of t
                                set ttl to ""
                                set prof to ""
                                try
                                    set ttl to name of s
                                end try
                                try
                                    set prof to profile name of s
                                end try
                                try
                                    set outText to outText & (tty of s) & sep & ttl & sep & prof & nl
                                end try
                            end repeat
                        end repeat
                    end repeat
                    return outText
                end tell
            end if
            return ""
            """)
        default:
            return nil
        }
    }

    /// Reads the tab titles of `host` ("Terminal" or "iTerm2"). `completion` gets a map from terminal
    /// device ("/dev/ttys003") to the raw title (and the iTerm2 profile name), or nil when nothing
    /// was read (not allowed yet, app not running, denied, timed out). It runs on a background queue,
    /// not the main thread.
    static func read(host: String, completion: @escaping ([String: TerminalTab]?) -> Void) {
        guard let found = app(forHost: host),
              TerminalLauncher.automationGranted(for: found.id),
              !NSRunningApplication.runningApplications(withBundleIdentifier: found.id).isEmpty else {
            completion(nil)
            return
        }
        let script = found.script
        let withProfile = found.withProfile
        titleQueue.async {
            let result = Shell.run(executable: "/usr/bin/osascript", args: ["-e", script], timeout: timeout)
            completion(result.ok ? TerminalTitleRules.parseTabs(result.stdout, withProfile: withProfile) : nil)
        }
    }
}
