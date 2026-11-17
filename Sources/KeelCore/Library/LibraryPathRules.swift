// LibraryPathRules.swift
// Layer: KeelCore / Library (pure rules).
// Writes the user's home folder as "~" so a lockfile never contains "/Users/<name>", and turns it
// back into a real path when the app needs to open a file in Finder.
import Foundation

public enum LibraryPathRules {

    /// Replaces the home folder with "~" everywhere in `text`:
    ///   "/Users/me/.claude/skills/pdf"  becomes  "~/.claude/skills/pdf"
    ///   "/Users/me2/x" is left alone (a different folder that starts the same way).
    public static func tildify(_ text: String, home: String) -> String {
        var base = home
        while base.count > 1 && base.hasSuffix("/") { base.removeLast() }
        if base.isEmpty || base == "/" { return text }
        // Not preceded by a name character (so "/opt/Users/me" is left alone) and not followed by
        // one (so "/Users/me2" is left alone).
        let pattern = "(?<![A-Za-z0-9._-])" + NSRegularExpression.escapedPattern(for: base) + "(?![A-Za-z0-9._-])"
        return text.replacingOccurrences(of: pattern, with: "~", options: .regularExpression)
    }

    /// "~/.claude/skills/pdf" becomes "/Users/me/.claude/skills/pdf". Other paths are returned as is.
    public static func expand(_ path: String, home: String) -> String {
        if path == "~" { return home }
        if path.hasPrefix("~/") { return home + String(path.dropFirst(1)) }
        return path
    }

    /// The stable key of an agent profile folder: its path with the home folder written as "~" and
    /// the leading "~/" dropped (".claude", ".claude-work", ".codex"). Unlike the profile LABEL,
    /// which the user can rename in Settings, it is the same after a rename and on another Mac. A
    /// folder outside the home folder keeps its full path.
    public static func profileKey(dir: String, home: String) -> String {
        var key = tildify(dir, home: home)
        while key.count > 1 && key.hasSuffix("/") { key.removeLast() }
        if key.hasPrefix("~/") { key = String(key.dropFirst(2)) }
        return key
    }

    /// The last folder or file name of a path ("~/code/dunder" gives "dunder").
    public static func lastComponent(_ path: String) -> String {
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        if let last = parts.last { return String(last) }
        return path
    }
}
