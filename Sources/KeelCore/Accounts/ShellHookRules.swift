// ShellHookRules.swift
// Layer: KeelCore / Accounts (pure rules: text in, text out, no files).
// The "shell hook" is the one line that makes NEW terminals follow the account switch. For zsh and
// bash it is a small block between two marker comments in ~/.zshrc (for bash: the login file bash
// really reads, which is the first that exists of ~/.bash_profile, ~/.bash_login and ~/.profile,
// plus ~/.bashrc when it exists):
//
//     # >>> keel accounts >>>
//     if [ -f "$HOME/Library/Application Support/Keel/active-account.sh" ]; then . "$HOME/Library/Application Support/Keel/active-account.sh"; fi
//     # <<< keel accounts <<<
//
// For fish it is a file of Keel's own in ~/.config/fish/conf.d, so no file of yours is edited.
//
// This file only knows how to detect, insert, remove and quote. Reading and writing the files (with
// the backup) is `ShellHookInstaller`. Both are idempotent: connecting twice adds one block.
//
// For a React/TypeScript reader: like a codemod that adds one import line and can take it out again,
// except that it finds its own lines by the two marker comments instead of by an AST.
import Foundation

/// What one file's text says about the hook.
public enum ShellHookBlockState: Equatable {
    /// No Keel block.
    case absent
    /// One or more complete blocks.
    case present
    /// A start marker without an end marker, or the other way round: Keel leaves the file alone.
    case damaged
}

public enum ShellHookRules {
    public static let beginMarker = "# >>> keel accounts >>>"
    public static let endMarker = "# <<< keel accounts <<<"

    // Before v0.9.0 (when Keel was called Tend) the block, its source line and the fish file had other
    // names. Such a block is still found, so Disconnect removes it; the next Connect rewrites it to the
    // current block in place. Keel never edits a shell file just because it launched.
    public static let legacyBeginMarker = "# >>> tend accounts >>>"   // old name, kept so files from Tend still load
    public static let legacyEndMarker = "# <<< tend accounts <<<"   // old name, kept so files from Tend still load
    public static let legacyPosixSourceLine =
        "if [ -f \"$HOME/Library/Application Support/Tend/active-account.sh\" ]; then . \"$HOME/Library/Application Support/Tend/active-account.sh\"; fi"   // old name, kept so files from Tend still load
    public static let legacyFishFileMarker = "# Added by Tend (Settings > Accounts)."   // old name, kept so files from Tend still load

    /// The line Keel adds for zsh and bash. It is an `if`, not `[ -f ... ] && ...`, so a missing file
    /// leaves the exit status of the last command at 0 (a prompt theme would show an error marker).
    /// Blocks written by an older Keel with the `&&` form are still found by their markers.
    public static let posixSourceLine =
        "if [ -f \"$HOME/Library/Application Support/Keel/active-account.sh\" ]; then . \"$HOME/Library/Application Support/Keel/active-account.sh\"; fi"

    /// The line inside Keel's fish file (and the line a fish user can add by hand).
    public static let fishSourceLine =
        "source \"$HOME/Library/Application Support/Keel/active-account.fish\""

    /// The first line of Keel's fish file. Disconnect deletes a fish file only if it starts with this.
    public static let fishFileMarker = "# Added by Keel (Settings > Accounts)."

    // MARK: - What is shown to the user

    /// The exact line for a shell: what Connect adds, and what "Or add this line yourself" shows.
    public static func displayLine(for shell: ShellKind) -> String {
        switch shell {
        case .fish: return fishSourceLine
        case .zsh, .bash, .other: return posixSourceLine
        }
    }

    /// The whole fish file.
    public static func fishFileContent() -> String {
        let lines = [
            fishFileMarker + " Delete this file to disconnect.",
            "if test -f \"$HOME/Library/Application Support/Keel/active-account.fish\"",
            "    " + fishSourceLine,
            "end"
        ]
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: - Where the hook goes

    public static func fishFile(home: String) -> String {
        home + "/.config/fish/conf.d/keel-accounts.fish"
    }

    /// The fish file an older version wrote (tend-accounts.fish). It sources the old folder name,
    /// which keeps working through the link Keel leaves behind.
    public static func legacyFishFile(home: String) -> String {
        home + "/.config/fish/conf.d/tend-accounts.fish"   // old name, kept so files from Tend still load
    }

    /// The file a login bash reads: the first that exists of ~/.bash_profile, ~/.bash_login and
    /// ~/.profile (bash reads only that one). When none exists, ~/.bash_profile is the one to create.
    public static func bashLoginFile(home: String, exists: (String) -> Bool) -> String {
        let candidates = [home + "/.bash_profile", home + "/.bash_login", home + "/.profile"]
        for path in candidates where exists(path) {
            return path
        }
        return home + "/.bash_profile"
    }

    /// The files Connect edits for a shell. bash: the login file bash really reads (see
    /// `bashLoginFile`, so an existing ~/.profile is never hidden by a new ~/.bash_profile), plus
    /// ~/.bashrc where it exists. zsh: ~/.zshrc. fish: Keel's own file.
    public static func targetFiles(for shell: ShellKind, home: String, exists: (String) -> Bool) -> [String] {
        switch shell {
        case .zsh:
            return [home + "/.zshrc"]
        case .bash:
            var files = [bashLoginFile(home: home, exists: exists)]
            let rc = home + "/.bashrc"
            if exists(rc) { files.append(rc) }
            return files
        case .fish:
            return [fishFile(home: home)]
        case .other:
            return []
        }
    }

    /// Every file that could hold the hook. Disconnect looks at all of them, in case the user
    /// changed shell after connecting.
    public static func allFiles(home: String) -> [String] {
        [home + "/.zshrc",
         home + "/.bash_profile",
         home + "/.bash_login",
         home + "/.profile",
         home + "/.bashrc",
         fishFile(home: home)]
    }

    // MARK: - Detect, insert, remove

    /// A line of a file and the line break that ended it ("" for the last line of a file that has no
    /// final line break). Keeping each line's own break is what lets `remove` give a mixed
    /// LF / CRLF file back exactly as it was.
    struct TextLine {
        var content: String
        var terminator: String
    }

    /// Only "\n", "\r\n" and "\r" end a line here. Other characters that `Character.isNewline`
    /// accepts (form feed, vertical tab, U+0085, U+2028, U+2029) stay inside the line, because a shell
    /// does not treat them as line breaks and Keel must not rewrite them.
    private static func isLineBreak(_ character: Character) -> Bool {
        guard character.isNewline, let first = character.unicodeScalars.first else { return false }
        return first.value == 0x0A || first.value == 0x0D
    }

    /// The text as lines, each with its own line break. Joining `content + terminator` of every entry
    /// gives the text back byte for byte. A text that ends with a line break has no extra empty entry.
    static func splitLines(_ text: String) -> [TextLine] {
        var result: [TextLine] = []
        var current = ""
        for character in text {
            if isLineBreak(character) {
                result.append(TextLine(content: current, terminator: String(character)))
                current = ""
            } else {
                current.append(character)
            }
        }
        if !current.isEmpty {
            result.append(TextLine(content: current, terminator: ""))
        }
        return result
    }

    /// "\r\n" when the text uses it, else "\n". Only `insert` uses it (the block it adds follows the
    /// file's style); `remove` never rewrites a line break.
    static func lineEnding(of text: String) -> String {
        text.contains("\r\n") ? "\r\n" : "\n"
    }

    /// Which marker a trimmed line is: false = the current one, true = the pre-v0.9.0 one, nil = neither.
    private static func beginKind(_ trimmed: String) -> Bool? {
        if trimmed == beginMarker { return false }
        if trimmed == legacyBeginMarker { return true }
        return nil
    }

    private static func endKind(_ trimmed: String) -> Bool? {
        if trimmed == endMarker { return false }
        if trimmed == legacyEndMarker { return true }
        return nil
    }

    private static func isBegin(_ trimmed: String) -> Bool { beginKind(trimmed) != nil }
    private static func isEnd(_ trimmed: String) -> Bool { endKind(trimmed) != nil }

    /// What the text holds: complete blocks of each kind, and whether anything is torn.
    private static func scan(_ text: String) -> (current: Int, legacy: Int, damaged: Bool) {
        var inside = false
        var insideLegacy = false
        var current = 0
        var legacy = 0
        var stray = false
        for line in splitLines(text) {
            let trimmed = line.content.trimmingCharacters(in: .whitespaces)
            if let kind = beginKind(trimmed) {
                if inside { stray = true }
                inside = true
                insideLegacy = kind
            } else if let kind = endKind(trimmed) {
                if inside {
                    if kind != insideLegacy { stray = true }   // a begin of one kind closed by the other
                    inside = false
                    if kind { legacy += 1 } else { current += 1 }
                } else {
                    stray = true
                }
            }
        }
        return (current, legacy, inside || stray)
    }

    public static func state(of text: String) -> ShellHookBlockState {
        let found = scan(text)
        if found.damaged { return .damaged }
        return found.current + found.legacy > 0 ? .present : .absent
    }

    /// True when the text has a complete block written by Tend (before v0.9.0) and is not damaged.
    public static func hasLegacyBlock(_ text: String) -> Bool {
        let found = scan(text)
        return !found.damaged && found.legacy > 0
    }

    public static func isConnected(_ text: String) -> Bool {
        state(of: text) == .present
    }

    /// Adds the block at the end of the text. A text that already has the block (or a damaged one) is
    /// returned as it is, so connecting twice never adds it twice. The block always uses "\n": zsh,
    /// bash and sh read a "\r" as part of the word, so a CRLF block ends in `fi\r`, which is not `fi`
    /// (a syntax error at every new terminal, and the hook does nothing). One CRLF line anywhere in
    /// the file (a pasted comment) was enough to trigger that. `remove` gives the original back either way.
    public static func insert(into text: String) -> String {
        if state(of: text) != .absent { return text }
        let eol = "\n"
        let block = [beginMarker, posixSourceLine, endMarker].joined(separator: eol)
        if let last = text.last, !isLineBreak(last) {
            // The file does not end with a line break: start the block on a new line and leave the
            // end exactly as it was, so `remove` gives the original back byte for byte.
            return text + eol + block
        }
        return text + block + eol
    }

    /// Removes exactly the marked block(s), the marker lines included, and nothing else. Every line
    /// that stays keeps its own line break, so a file with mixed endings comes back unchanged.
    /// Because `insert` adds only those lines (and a line break first if the file did not end with
    /// one), removing right after inserting gives back the original text.
    public static func remove(from text: String) -> String {
        guard state(of: text) == .present else { return text }
        var kept: [TextLine] = []
        var inside = false
        var blockEndedTheFile = false
        for line in splitLines(text) {
            let trimmed = line.content.trimmingCharacters(in: .whitespaces)
            if !inside && isBegin(trimmed) {
                inside = true
                continue
            }
            if inside {
                if isEnd(trimmed) {
                    inside = false
                    // The end marker has no line break only when it is the very last line.
                    blockEndedTheFile = line.terminator.isEmpty
                }
                continue
            }
            blockEndedTheFile = false
            kept.append(line)
        }
        if blockEndedTheFile, var last = kept.popLast() {
            // `insert` started the block on a new line because the file did not end with one:
            // take that line break away again.
            last.terminator = ""
            kept.append(last)
        }
        return kept.map { $0.content + $0.terminator }.joined()
    }

    /// The block Tend (before v0.9.0) added to a new file: its markers and its source line. Disconnect
    /// uses it to know a file held nothing else.
    public static func legacyBlockText() -> String {
        [legacyBeginMarker, legacyPosixSourceLine, legacyEndMarker].joined(separator: "\n") + "\n"
    }

    /// Rewrites blocks written before v0.9.0 to the current block, in place: the two marker lines and
    /// the source line change, every other line and every line break stays. Text without such a block
    /// (or a damaged one) comes back unchanged. `remove` of the result equals `remove` of the input.
    public static func upgradeLegacy(in text: String) -> String {
        guard hasLegacyBlock(text) else { return text }
        var out: [TextLine] = []
        var inside = false
        var insideLegacy = false
        var beginTerminator = ""
        var innerTerminator: String?
        for line in splitLines(text) {
            let trimmed = line.content.trimmingCharacters(in: .whitespaces)
            if !inside, let kind = beginKind(trimmed) {
                inside = true
                insideLegacy = kind
                if kind {
                    beginTerminator = line.terminator
                    innerTerminator = nil
                    out.append(TextLine(content: beginMarker, terminator: line.terminator))
                } else {
                    out.append(line)
                }
                continue
            }
            if inside {
                if isEnd(trimmed) {
                    inside = false
                    if insideLegacy {
                        out.append(TextLine(content: posixSourceLine, terminator: innerTerminator ?? beginTerminator))
                        out.append(TextLine(content: endMarker, terminator: line.terminator))
                    } else {
                        out.append(line)
                    }
                } else if insideLegacy {
                    if innerTerminator == nil { innerTerminator = line.terminator }
                } else {
                    out.append(line)
                }
                continue
            }
            out.append(line)
        }
        return out.map { $0.content + $0.terminator }.joined()
    }

    // MARK: - A line the user added by hand

    /// True when a line OUTSIDE Keel's marked block sources one of Keel's files (and is not a comment):
    /// the user followed "Or add this line yourself".
    public static func hasManualLine(_ text: String) -> Bool {
        var inside = false
        for line in splitLines(text) {
            let trimmed = line.content.trimmingCharacters(in: .whitespaces)
            if isBegin(trimmed) {
                inside = true
                continue
            }
            if isEnd(trimmed) {
                inside = false
                continue
            }
            if inside || trimmed.hasPrefix("#") { continue }
            if trimmed.contains("Keel/active-account.sh") || trimmed.contains("Keel/active-account.fish")
                || trimmed.contains("Tend/active-account.sh") || trimmed.contains("Tend/active-account.fish") {   // old name, kept so files from Tend still load
                return true
            }
        }
        return false
    }

    // MARK: - The user's own exports

    /// The names among CLAUDE_CONFIG_DIR and CODEX_HOME that a non-comment line OUTSIDE Keel's block
    /// sets (`export X=...`, `X=...`, `set -gx X ...`), in that fixed order. In zsh and bash Keel's block
    /// comes last in the file, so the active account wins over such a line; the confirm card says so.
    public static func userExportNames(in text: String) -> [String] {
        let watched = ["CLAUDE_CONFIG_DIR", "CODEX_HOME"]
        var found: [String] = []
        var inside = false
        for line in splitLines(text) {
            let trimmed = line.content.trimmingCharacters(in: .whitespaces)
            if isBegin(trimmed) {
                inside = true
                continue
            }
            if isEnd(trimmed) {
                inside = false
                continue
            }
            if inside || trimmed.hasPrefix("#") { continue }
            for name in watched where !found.contains(name) {
                if setsVariable(trimmed, name: name) { found.append(name) }
            }
        }
        // Always in the order of `watched`, whatever order the lines came in.
        return watched.filter { found.contains($0) }
    }

    private static func setsVariable(_ line: String, name: String) -> Bool {
        var rest = line
        if rest.hasPrefix("export ") {
            rest = String(rest.dropFirst("export ".count)).trimmingCharacters(in: .whitespaces)
        }
        if rest.hasPrefix(name + "=") { return true }
        let tokens = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map { String($0) }
        if tokens.count >= 2 && tokens[0] == "set" {
            for token in tokens.dropFirst() {
                if token.hasPrefix("-") { continue }
                return token == name
            }
        }
        return false
    }

    // MARK: - ZDOTDIR

    /// Values of ZDOTDIR that still mean "the home folder".
    static let homeValues: Set<String> = ["$HOME", "\"$HOME\"", "${HOME}", "\"${HOME}\"", "~", "~/", "$HOME/", "\"$HOME/\""]

    /// True when a non-comment line sets ZDOTDIR (`ZDOTDIR=...`, `export ZDOTDIR=...`) to a folder
    /// other than home. zsh then reads its startup files from that folder, not from ~/.
    public static func setsZdotdir(_ text: String) -> Bool {
        let needle = "ZDOTDIR="
        for line in splitLines(text) {
            let trimmed = line.content.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#") { continue }
            var searchFrom = trimmed.startIndex
            while searchFrom < trimmed.endIndex,
                  let range = trimmed.range(of: needle, range: searchFrom..<trimmed.endIndex) {
                let atStart = range.lowerBound == trimmed.startIndex
                let before: Character = atStart ? " " : trimmed[trimmed.index(before: range.lowerBound)]
                if before == " " || before == "\t" || before == ";" {
                    // ZDOTDIR=$HOME (or ~) points zsh at the home folder, which is where Keel writes
                    // anyway, so it does not move .zshrc.
                    let rest = trimmed[range.upperBound...]
                    let value = rest.prefix(while: { $0 != " " && $0 != "\t" && $0 != ";" })
                    if !homeValues.contains(String(value)) { return true }
                }
                searchFrom = range.upperBound
            }
        }
        return false
    }

    // MARK: - Quoting

    /// 'text' for sh, zsh and bash: single quotes, with each ' written as '\''. Nothing inside single
    /// quotes is special (no $, no backticks, no backslash), so a path with spaces or quotes is safe.
    public static func quote(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// 'text' for fish: single quotes, where only \ and ' need a backslash.
    public static func fishQuote(_ text: String) -> String {
        let escaped = text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
        return "'" + escaped + "'"
    }
}
