// TerminalTitleRules.swift
// Layer: KeelCore / Sessions / rules (pure, no I/O).
// Turns what a terminal tab says about itself into a session name Keel can show.
//
// Claude Code (and Codex) set the title of the tab they run in. Terminal and iTerm2 can be asked for
// those titles with one AppleScript per app; the script prints one line per tab, "tty<TAB>title"
// (iTerm2 adds a third column, "tty<TAB>title<TAB>profile").
// This file does the two pure jobs around it:
//   1. parseTabList / parseTabs: read those lines into a map from the tab's terminal device to its
//                    raw title (and, for iTerm2, the name of the profile the session uses).
//   2. clean:        make a raw title fit to show. Spinner glyphs in front are dropped; a title that
//                    only repeats the shell, the program, the folder or the iTerm2 profile name
//                    ("zsh", "claude", "~/code/dunder", "dunder", "Default") is dropped altogether
//                    (the folder name is shown anyway); a version number in brackets at the end
//                    ("Fix login (2.0.14)") is dropped; the rest is cut at 60 characters. A leading
//                    "<account> · " (Keel's own tab titles, TabTitleRules) is dropped too.
// Titles are only ever kept in memory and shown in the panel. Nothing here writes anything.
import Foundation

/// What a terminal says about one tab: its raw title and, for iTerm2, the profile of the session.
public struct TerminalTab: Equatable {
    public var title: String
    public var profile: String?

    public init(title: String, profile: String? = nil) {
        self.title = title
        self.profile = profile
    }
}

public enum TerminalTitleRules {

    /// The longest name shown, including the "…" when a title was cut.
    public static let maxLength = 60

    // MARK: - The script output

    /// "/dev/ttys003<TAB>✳ Fix login<LF>" lines -> ["/dev/ttys003": "✳ Fix login"]. A line without
    /// a tab, or whose first part is not a terminal device, is ignored (a title that itself holds a
    /// line break makes a second, broken line). When a device appears twice the first line wins, so
    /// the result never depends on anything but the order of the output.
    public static func parseTabList(_ output: String) -> [String: String] {
        var result: [String: String] = [:]
        for (tty, tab) in parseTabs(output, withProfile: false) {
            result[tty] = tab.title
        }
        return result
    }

    /// Like `parseTabList`, and with `withProfile` the text after the LAST tab of a line is the
    /// profile name ("/dev/ttys003<TAB>Default (codex)<TAB>Default<LF>"). A line with only one tab
    /// has no profile, whatever `withProfile` says.
    public static func parseTabs(_ output: String, withProfile: Bool) -> [String: TerminalTab] {
        var result: [String: TerminalTab] = [:]
        let lines = output.split(whereSeparator: { $0.isNewline })
        for line in lines {
            guard let tabIndex = line.firstIndex(of: "\t") else { continue }
            let tty = line[line.startIndex..<tabIndex].trimmingCharacters(in: .whitespaces)
            guard tty.hasPrefix("/dev/tty") || tty.hasPrefix("/dev/pts") else { continue }
            let rest = line[line.index(after: tabIndex)...]
            var title = String(rest)
            var profile: String?
            if withProfile, let last = rest.lastIndex(of: "\t") {
                title = String(rest[rest.startIndex..<last])
                let name = rest[rest.index(after: last)...].trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { profile = name }
            }
            if result[tty] == nil { result[tty] = TerminalTab(title: title, profile: profile) }
        }
        return result
    }

    // MARK: - Cleaning

    /// Names that say nothing about the session: a shell, or the program itself.
    static let boringWords: Set<String> = [
        "zsh", "-zsh", "bash", "-bash", "sh", "-sh", "fish", "-fish", "dash", "ksh", "tcsh", "csh", "nu",
        "login", "claude", "claude code", "codex", "node", "nodejs", "python", "python3", "ruby", "npm", "npx",
        "tmux", "screen", "terminal", "iterm", "iterm2", "shell", "keel", "tend",   // old name, kept so files from Tend still load
        // iTerm2 names a session after its profile, and the stock profile is called "Default".
        "default"
    ]

    /// The glyphs Claude Code puts in front of its title while it works or waits.
    static func isSpinner(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x2733, 0x273B, 0x273D, 0x2736, 0x2722, 0x2737, 0x00B7:   // ✳ ✻ ✽ ✶ ✢ ✷ ·
            return true
        case 0x2800...0x28FF:                                           // braille spinner dots
            return true
        default:
            return false
        }
    }

    /// The name to show, or nil when the title says nothing useful. `cwd` is the session's folder
    /// (used to recognise a title that is only the folder), `home` the user's home folder, `profile`
    /// the iTerm2 profile name of the session (a title that is only that name says nothing either).
    /// `accountLabels`: the account names a title may start with while "Show the account in terminal tab titles" is on
    /// (`TabTitleRules.labels`); a leading "<account> · " is dropped, since the row already shows the account.
    public static func clean(_ raw: String, cwd: String?, home: String, profile: String? = nil,
                             accountLabels: [String] = []) -> String? {
        let flat = flatten(raw)
        if flat.isEmpty { return nil }

        // Terminal.app builds "dunder — zsh — 80×24" from several parts. Judge each part alone.
        var kept: [String] = []
        for piece in flat.components(separatedBy: " \u{2014} ") {
            let part = dropAccountPrefix(stripSpinner(piece), labels: accountLabels)
            if part.isEmpty || isSizeText(part) { continue }
            let trimmed = dropProcessSuffix(part)
            if trimmed.isEmpty || isBoring(trimmed, cwd: cwd, home: home) { continue }
            if let name = profile?.lowercased(), !name.isEmpty, trimmed.lowercased() == name { continue }
            kept.append(trimmed)
        }
        if kept.isEmpty { return nil }
        return shorten(kept.joined(separator: " \u{2014} "))
    }

    /// Control characters become spaces and runs of white space become one space.
    static func flatten(_ text: String) -> String {
        var chars: [Character] = []
        chars.reserveCapacity(text.unicodeScalars.count)
        for scalar in text.unicodeScalars {
            if CharacterSet.controlCharacters.contains(scalar) {
                chars.append(" ")
            } else {
                chars.append(Character(scalar))
            }
        }
        let words = String(chars).split(whereSeparator: { $0.isWhitespace })
        return words.joined(separator: " ")
    }

    /// "Personal · fix-login" -> "fix-login" when "Personal" is one of `labels` (the title Keel's tab titles set, see
    /// TabTitleRules). Anything else is returned as it is.
    static func dropAccountPrefix(_ text: String, labels: [String]) -> String {
        for label in labels where !label.isEmpty {
            let prefix = label + TabTitleRules.separator
            if text.hasPrefix(prefix) {
                return String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            }
        }
        return text
    }

    /// Removes spinner glyphs and spaces from the front (they change every second; the words do not).
    static func stripSpinner(_ text: String) -> String {
        var scalars = Substring(text).unicodeScalars
        while let first = scalars.first, isSpinner(first) || first == " " {
            scalars = scalars.dropFirst()
        }
        return String(scalars).trimmingCharacters(in: .whitespaces)
    }

    /// "80×24" or "80x24" (the size Terminal.app appends to its window title).
    static func isSizeText(_ text: String) -> Bool {
        let parts = text.split(whereSeparator: { $0 == "\u{00D7}" || $0 == "x" || $0 == "X" })
        guard parts.count == 2 else { return false }
        return parts.allSatisfy { part in !part.isEmpty && part.allSatisfy { $0.isNumber } }
    }

    /// iTerm2 names a session "Fix login (node)": the program in brackets at the end is not part of
    /// the name. Only a boring program name or a version number ("(2.0.14)", which the native
    /// Claude Code adds) is removed.
    static func dropProcessSuffix(_ text: String) -> String {
        guard text.hasSuffix(")"), let open = text.lastIndex(of: "(") else { return text }
        let inside = text[text.index(after: open)..<text.index(before: text.endIndex)]
        guard boringWords.contains(inside.lowercased()) || isVersionNumber(inside) else { return text }
        return String(text[text.startIndex..<open]).trimmingCharacters(in: .whitespaces)
    }

    /// "2.0.14" or "1.2": digits in at least two groups separated by dots.
    static func isVersionNumber(_ text: Substring) -> Bool {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count >= 2 else { return false }
        return parts.allSatisfy { part in
            !part.isEmpty && part.allSatisfy { $0.isASCII && $0.isNumber }
        }
    }

    /// True for a shell or program name, and for the session's own folder (as a name or a path).
    static func isBoring(_ text: String, cwd: String?, home: String) -> Bool {
        let lower = text.lowercased()
        if boringWords.contains(lower) { return true }
        // The Homebrew cask's file name ("codex-aarch64-apple-darwin") is the program, not a session name.
        if ProcessClassifier.isCodexBinaryName(lower) { return true }
        guard let cwd = cwd, !cwd.isEmpty else { return false }

        var folder = cwd
        while folder.count > 1 && folder.hasSuffix("/") { folder.removeLast() }
        let name = (folder as NSString).lastPathComponent.lowercased()
        if !name.isEmpty && lower == name { return true }

        var candidate = text
        while candidate.count > 1 && candidate.hasSuffix("/") { candidate.removeLast() }
        if candidate == folder { return true }
        if !home.isEmpty && folder.hasPrefix(home + "/") {
            let tilde = "~" + String(folder.dropFirst(home.count))
            if candidate == tilde { return true }
        }
        if folder == home && candidate == "~" { return true }
        return false
    }

    /// At most `maxLength` characters; a longer title ends in "…" (inside that count).
    static func shorten(_ text: String) -> String {
        let chars = Array(text)
        if chars.count <= maxLength { return text }
        return String(chars[0..<(maxLength - 1)]).trimmingCharacters(in: .whitespaces) + "\u{2026}"
    }
}
