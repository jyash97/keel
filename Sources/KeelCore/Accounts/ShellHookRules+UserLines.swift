// ShellHookRules+UserLines.swift
// Layer: KeelCore / Accounts (pure rules: text in, answers out, no files).
// Reading the user's OWN lines in a shell file, outside Keel's marked block (ShellHookRules.swift):
//
//   - which variables a line sets (`setNames`, `userExportNames`): the shell hook's confirm card says when
//     the user's file also sets CLAUDE_CONFIG_DIR or CODEX_HOME, and AccountEnvironmentScan looks for the
//     credential variables (ANTHROPIC_API_KEY ...) by name only;
//   - the text a line gives one variable (`assignedValueWords`, `literalValue`): the user's own
//     CLAUDE_CONFIG_DIR, kept exactly for "Turn on and keep it";
//   - whether ZDOTDIR moves zsh's startup files away from ~ (`setsZdotdir`).
//
// This is not a shell parser. It splits a line into simple commands and words, understands quotes only as
// far as these questions need, and answers nil ("cannot tell without running the shell") for anything
// else ($OTHER, a command substitution, a backslash), so Keel never guesses a value.
import Foundation

extension ShellHookRules {

    // MARK: - The user's own exports

    /// The names among CLAUDE_CONFIG_DIR and CODEX_HOME that a non-comment line OUTSIDE Keel's block
    /// sets (`export X=...`, `X=...`, `set -gx X ...`), in that fixed order. In zsh and bash Keel's block
    /// comes last in the file, so the active account wins over such a line; the confirm card says so.
    public static func userExportNames(in text: String) -> [String] {
        setNames(in: text, watched: ["CLAUDE_CONFIG_DIR", "CODEX_HOME"])
    }

    /// The names among `watched` that a non-comment line OUTSIDE Keel's block sets, in the order of `watched`.
    /// A line sets a name with `export X=...`, `X=...`, `typeset -x X=...`, `declare -x X=...`, `readonly X=...`,
    /// fish's `set -gx X ...` (any flags) or, in fish_variables, `SETUVAR --export X:...`; several commands on one
    /// line (`a=1; export X=2`) each count.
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

    /// The names among `watched` that a non-comment line sets AFTER Keel's line has run, in the order of `watched`:
    /// after the end of Keel's last marked block, or after a line that sources Keel's file by hand. Such a line runs
    /// last, so it wins over the account Keel wrote, and a switch does not change that variable in new terminals.
    /// A line before Keel's does not count (Keel's line replaces or clears what it set).
    /// - hookRunsFirst: the shell reads this whole file after Keel's line (~/.zlogin after ~/.zshrc, fish's config.fish
    ///   and fish_variables after conf.d), so a line counts from the top, unless the file sources Keel's file itself.
    public static func namesSetAfterHook(in text: String, watched: [String], hookRunsFirst: Bool = false) -> [String] {
        var found = Set<String>()
        var hookSeen = hookRunsFirst
        var inside = false
        for line in splitLines(text) {
            let trimmed = line.content.trimmingCharacters(in: .whitespaces)
            if isBegin(trimmed) {
                inside = true
                continue
            }
            if isEnd(trimmed) {
                // Keel's line has just run: only what comes after it can win.
                inside = false
                hookSeen = true
                found.removeAll()
                continue
            }
            if inside || trimmed.isEmpty || trimmed.hasPrefix("#") { continue }
            if sourcesKeelFile(trimmed) {
                hookSeen = true
                found.removeAll()
                continue
            }
            for name in watched where setsVariable(trimmed, name: name) {
                found.insert(name)
            }
        }
        guard hookSeen else { return [] }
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
        return flat.split(separator: ";").map { command in
            Array(words(command).drop(while: { blockOpeners.contains($0) }))
        }
    }

    /// The words that only start a block, before a command.
    private static let blockOpeners: Set<String> = ["then", "do", "else", "{", "!"]

    /// The assignment words of a command that is only assignments (`X=1`, `A=1 X="a b"`, `X=1  # mine`), or nil when
    /// a command follows them (`X=1 claude "$@"`: set for that one command, not for the shell). The words were split
    /// on spaces, so a quoted value with a space in it is joined back; a word that starts with `#` outside quotes
    /// starts a comment.
    static func assignmentsOnly(_ tokens: [String]) -> [String]? {
        var result: [String] = []
        var quote: Character? = nil
        for token in tokens {
            if quote == nil {
                if token.hasPrefix("#") { break }
                guard token.contains("=") else { return nil }
                result.append(token)
            }
            for character in token {
                if let open = quote {
                    if character == open { quote = nil }
                } else if character == "'" || character == "\"" {
                    quote = character
                }
            }
        }
        return result
    }

    static func setsVariable(_ line: String, name: String) -> Bool {
        for tokens in simpleCommands(line) {
            guard let first = tokens.first else { continue }
            if first == "set" {
                // fish: set [-flags] NAME value...
                if let target = tokens.dropFirst().first(where: { !$0.hasPrefix("-") }), target == name { return true }
                continue
            }
            if first == "SETUVAR" {
                // fish's own file of universal variables (`set -Ux`), ~/.config/fish/fish_variables:
                // `SETUVAR --export NAME:value`. Only an exported one reaches Claude Code. fish writes the value
                // escaped (a space or `;` as \x20, \x3b), so the line is one simple command.
                guard tokens.contains("--export") else { continue }
                if let target = tokens.dropFirst().first(where: { !$0.hasPrefix("-") }), target.hasPrefix(name + ":") { return true }
                continue
            }
            if declaringWords.contains(first) {
                for token in tokens.dropFirst() where !token.hasPrefix("-") {
                    if token.hasPrefix(name + "=") { return true }
                }
                continue
            }
            // Plain assignments at the start of a command: `X=1`, `A=1 X=2`. Followed by a command
            // (`X=1 claude "$@"`, a wrapper like `claude-personal`), they are set for that one command only, not
            // for the shell, so they do not count.
            guard let assignments = assignmentsOnly(tokens) else { continue }
            if assignments.contains(where: { $0.hasPrefix(name + "=") }) { return true }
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
                // `NAME=value command ...` sets the variable for that one command, not for the shell.
                if !declaringWords.contains(first), tokens.allSatisfy({ !$0.hasPrefix("export") }),
                   assignmentsOnly(Array(tokens.drop(while: { blockOpeners.contains($0) }))) == nil {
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
}
