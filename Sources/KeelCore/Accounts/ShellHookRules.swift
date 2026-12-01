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
        setNames(in: text, watched: ["CLAUDE_CONFIG_DIR", "CODEX_HOME"])
    }

    /// The names among `watched` that a non-comment line OUTSIDE Keel's block sets, in the order of `watched`.
    /// A line sets a name with `export X=...`, `X=...`, `typeset -x X=...`, `declare -x X=...`, `readonly X=...` or
    /// fish's `set -gx X ...` (any flags); several commands on one line (`a=1; export X=2`) each count.
    public static func setNames(in text: String, watched: [String]) -> [String] {
        var found = Set<String>()
        for line in linesOutsideBlock(text) {
            for name in watched where !found.contains(name) {
                if setsVariable(line, name: name) { found.insert(name) }
            }
        }
        // Always in the order of `watched`, whatever order the lines came in.
        return watched.filter { found.contains($0) }
    }

    /// The trimmed non-comment lines that are not inside Keel's marked block.
    static func linesOutsideBlock(_ text: String) -> [String] {
        var result: [String] = []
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
            if inside || trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            result.append(trimmed)
        }
        return result
    }

    /// The words of one simple command (split on spaces and tabs; quotes are not undone, which is enough to
    /// see a NAME= at the start of a word).
    private static func words(_ command: Substring) -> [String] {
        command.split(whereSeparator: { $0 == " " || $0 == "\t" }).map { String($0) }
    }

    /// The commands words that do the setting: "export", "typeset", "declare", "readonly" (sh, zsh, bash).
    private static let declaringWords: Set<String> = ["export", "typeset", "declare", "readonly"]

    /// The simple commands of one line: split at `;`, `&&` and `||` (quotes are not looked at, which is enough to
    /// find an assignment), each without the words that only start a block (`then`, `do`, `else`, `{`, `!`), so
    /// `[ -f ~/.key ] && export ANTHROPIC_API_KEY=...` and `if ...; then export X=...; fi` are seen.
    static func simpleCommands(_ line: String) -> [[String]] {
        let flat = line.replacingOccurrences(of: "&&", with: ";").replacingOccurrences(of: "||", with: ";")
        let openers: Set<String> = ["then", "do", "else", "{", "!"]
        return flat.split(separator: ";").map { command in
            Array(words(command).drop(while: { openers.contains($0) }))
        }
    }

    static func setsVariable(_ line: String, name: String) -> Bool {
        for tokens in simpleCommands(line) {
            guard let first = tokens.first else { continue }
            if first == "set" {
                // fish: set [-flags] NAME value...
                if let target = tokens.dropFirst().first(where: { !$0.hasPrefix("-") }), target == name { return true }
                continue
            }
            if declaringWords.contains(first) {
                for token in tokens.dropFirst() where !token.hasPrefix("-") {
                    if token.hasPrefix(name + "=") { return true }
                }
                continue
            }
            // Plain assignments at the start of a command: `X=1`, `A=1 X=2`.
            for token in tokens {
                guard token.contains("=") else { break }
                if token.hasPrefix(name + "=") { return true }
            }
        }
        return false
    }

    // MARK: - The value a line gives a variable

    /// The value words a non-comment line outside Keel's block gives `name`, in file order, exactly as written
    /// in the file (quotes included: `"$HOME/.claude"`, `~/.claude`, `'/Users/me/.claude'`). The last one is
    /// the one that holds after the file has run. `literalValue` turns one into the text the variable then holds.
    public static func assignedValueWords(of name: String, in text: String) -> [String] {
        var result: [String] = []
        for line in linesOutsideBlock(text) {
            for command in line.split(separator: ";") {
                let trimmed = command.trimmingCharacters(in: .whitespaces)
                let tokens = words(Substring(trimmed))
                guard let first = tokens.first else { continue }
                if first == "set" {
                    // fish: set [-flags] NAME value
                    var rest = tokens.dropFirst().drop(while: { $0.hasPrefix("-") })
                    guard rest.first == name else { continue }
                    rest = rest.dropFirst()
                    if let value = rest.first { result.append(value) }
                    continue
                }
                // Find "NAME=" at the start of a word and read the shell word after it (quotes kept together).
                var searchFrom = trimmed.startIndex
                while let range = trimmed.range(of: name + "=", range: searchFrom..<trimmed.endIndex) {
                    let atStart = range.lowerBound == trimmed.startIndex
                    let before: Character = atStart ? " " : trimmed[trimmed.index(before: range.lowerBound)]
                    if before == " " || before == "\t" {
                        result.append(shellWord(trimmed[range.upperBound...]))
                        break
                    }
                    searchFrom = range.upperBound
                }
            }
        }
        return result
    }

    /// One shell word from the start of `text`: everything up to the first space, tab or `#` outside quotes, with
    /// '...' and "..." kept whole (a backslash in double quotes or outside quotes keeps the next character).
    static func shellWord(_ text: Substring) -> String {
        var out = ""
        var quote: Character? = nil
        var escaped = false
        for character in text {
            if escaped {
                out.append(character)
                escaped = false
                continue
            }
            if let open = quote {
                out.append(character)
                if character == open { quote = nil } else if character == "\\" && open == "\"" { escaped = true }
                continue
            }
            if character == " " || character == "\t" { break }
            if character == "'" || character == "\"" { quote = character }
            if character == "\\" { escaped = true }
            out.append(character)
        }
        return out
    }

    /// The text a variable holds after `word` (as written in a shell file) is assigned, or nil when Keel cannot
    /// know it without running the shell (another `$VARIABLE`, a command substitution, a backslash). Only these
    /// are understood: '...' (taken as it is), "..." and bare text in which `$HOME` and `${HOME}` become `home`,
    /// and a `~` at the very start of a bare word followed by "/" or nothing (zsh and bash expand it in an
    /// assignment; inside quotes it stays a `~`). The result keeps every other character exactly, a trailing
    /// slash included: Claude Code hashes the path as written.
    public static func literalValue(_ word: String, home: String) -> String? {
        var out = ""
        var index = word.startIndex
        var atStart = true
        while index < word.endIndex {
            let character = word[index]
            if character == "'" {
                guard let close = word[word.index(after: index)...].firstIndex(of: "'") else { return nil }
                out += word[word.index(after: index)..<close]
                index = word.index(after: close)
            } else if character == "\"" {
                guard let close = word[word.index(after: index)...].firstIndex(of: "\"") else { return nil }
                guard let inner = expandHome(String(word[word.index(after: index)..<close]), home: home) else { return nil }
                out += inner
                index = word.index(after: close)
            } else {
                // A bare run up to the next quote.
                let end = word[index...].firstIndex(where: { $0 == "'" || $0 == "\"" }) ?? word.endIndex
                var bare = String(word[index..<end])
                if atStart && (bare == "~" || bare.hasPrefix("~/")) {
                    bare = home + bare.dropFirst()
                } else if atStart && bare.hasPrefix("~") {
                    return nil   // ~otheruser/...: another user's home folder
                }
                guard let expanded = expandHome(bare, home: home) else { return nil }
                out += expanded
                index = end
            }
            atStart = false
        }
        return out
    }

    /// `$HOME` and `${HOME}` replaced by `home`; nil when anything else would be expanded ($X, `...`, a backslash).
    private static func expandHome(_ text: String, home: String) -> String? {
        let replaced = text.replacingOccurrences(of: "${HOME}", with: "\u{0}H").replacingOccurrences(of: "$HOME", with: "\u{0}H")
        // "$HOMEDIR" must not count as $HOME followed by DIR.
        if text.range(of: "\\$HOME[A-Za-z0-9_]", options: .regularExpression) != nil { return nil }
        if replaced.contains("$") || replaced.contains("`") || replaced.contains("\\") { return nil }
        return replaced.replacingOccurrences(of: "\u{0}H", with: home)
    }

    // MARK: - ZDOTDIR

    /// Values of ZDOTDIR that still mean "the home folder".
    static let homeValues: Set<String> = ["$HOME", "\"$HOME\"", "${HOME}", "\"${HOME}\"", "~", "~/", "$HOME/", "\"$HOME/\""]

    /// True when a non-comment line sets ZDOTDIR to a folder other than home. zsh then reads its startup files
    /// from that folder, not from ~/. Understood: `ZDOTDIR=...`, `export ZDOTDIR=...` (and `typeset -x` /
    /// `declare -x` with a value), the parameter default `: ${ZDOTDIR:=...}` (or `${ZDOTDIR=...}`), and a bare
    /// `export ZDOTDIR` / `typeset -x ZDOTDIR` (it exports a value set elsewhere, so ZDOTDIR is in use).
    public static func setsZdotdir(_ text: String) -> Bool {
        let needle = "ZDOTDIR="
        for line in splitLines(text) {
            let trimmed = line.content.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#") { continue }
            if setsZdotdirByDefault(trimmed) || exportsZdotdirBare(trimmed) { return true }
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

    /// `${ZDOTDIR:=value}` or `${ZDOTDIR=value}` (usually after `:`): assigns when unset. A value that means home
    /// does not count.
    private static func setsZdotdirByDefault(_ line: String) -> Bool {
        for opener in ["${ZDOTDIR:=", "${ZDOTDIR="] {
            guard let range = line.range(of: opener) else { continue }
            let rest = line[range.upperBound...]
            let value = String(rest.prefix(while: { $0 != "}" }))
            if !homeValues.contains(value) { return true }
        }
        return false
    }

    /// `export ZDOTDIR`, `typeset -x ZDOTDIR`, `declare -x ZDOTDIR` (also `typeset -gx`) with no value of its own.
    private static func exportsZdotdirBare(_ line: String) -> Bool {
        for command in line.split(separator: ";") {
            let tokens = words(command)
            guard let first = tokens.first, first == "export" || first == "typeset" || first == "declare" else { continue }
            let flags = tokens.dropFirst().filter { $0.hasPrefix("-") }
            if first != "export" && !flags.contains(where: { $0.contains("x") }) { continue }
            if tokens.dropFirst().contains("ZDOTDIR") { return true }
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
