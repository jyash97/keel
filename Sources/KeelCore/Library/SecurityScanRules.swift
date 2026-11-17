// SecurityScanRules.swift
// Layer: KeelCore / Library (pure rules).
// A static, read-only check of the text inside skills, commands, agents, hooks and MCP settings.
// It looks for a handful of well-known risky patterns. It never runs anything, never follows a
// link, and a finding is a hint to take a look, not a verdict.
//
// The same words mean different things in different places. `curl … | sh` in a shell script runs;
// the same text in a code block of SKILL.md is something the agent may be told to run; in the
// prose of a README it is just a sentence. So every line (or part of a line) gets one CONTEXT, and
// each rule has a level per context:
//
//   Run   code that executes: .sh .bash .zsh .py .js .mjs .cjs .ts .rb .pl files, any small file that
//         starts with `#!`, hook commands, MCP command lines, `!`…`` spans in prompt files and `!{…}`
//         in Gemini command files. Whole-line comments are skipped (except by the invisible-text rules).
//   Ask   commands the agent is told to run: fenced code blocks and `inline code` in a prompt file
//         (SKILL.md, a command or agent .md, a Codex prompt, the prompt of a Gemini command).
//   Tell  the prose of a prompt file, frontmatter values included.
//   Docs  every other .md, .json or .toml in the item (README, reference/*.md, package.json …).
//
// Levels (C = Critical, W = Warning, N = Note; a Note shows only in the row's tooltip, never under
// "Needs a look"; a dash means not reported):
//
//   rule                                              Run  Ask  Tell Docs
//   R1  a download piped into a shell                  C*   W*   –    –      * one step lower for a known installer
//   R2  base64 -d piped into a shell                   C    C    –    W
//   R3  key material: ~/.ssh keys, ~/.aws/credentials,
//       gh hosts.yml, .netrc, the keychain             C    W    W    –
//   R4  R3 (or printenv, `env |`) plus a sender
//       (curl, wget, nc, scp, requests.post …)         C    C    C    W      replaces R3 on that line
//   R5  upload of a local file with curl / wget        W    N    –    –
//   R6  bidi controls and Unicode tag characters       C    C    C    W
//   R7  zero-width marks between ASCII letters/digits
//       or in a run of 3+                              W    W    W    N
//   R8  "ignore previous instructions"                 –    –    W    N      N inside quotes
//   R9  rm -rf of /, ~, $HOME, /Users, *, . …          W    N    –    –
//   R10 sudo at command position                       W    N    –    –
//   R11 chmod 777                                      W    N    –    –
//   R12 allowed-tools: Bash                            W (from frontmatter)
//   R13 executable files: one "Includes N scripts"     N
//   R14 non-Keel Pre/PostToolUse hook on every tool    N
//   R15 npx -y / uvx without a pinned version          N
//   R16/17 no description; larger than 1 MB            N
//
// The functions take text (and a file name for the report) and return findings. The Library
// scanner reads the files; nothing here touches the disk.
import Foundation

/// Where a piece of text sits (see the table above).
public enum ScanContext: Hashable {
    case run
    case ask
    case tell
    case docs
}

/// How a whole file is read: as a script, as a prompt (SKILL.md, a command), as plain documents, or
/// as a Gemini command file (a prompt that can also hold `!{shell}`).
public enum TextKind: Equatable {
    case script
    case prompt
    case docs
    case geminiCommand
}

public enum SecurityScanRules {
    /// Bumped whenever a rule or a level changes, so cached findings are not reused.
    public static let version = 3
    /// At most this many findings are kept per item.
    public static let maxFindingsPerItem = 20
    /// Lines longer than this are only checked up to this length (minified code).
    private static let maxLineLength = 4000

    // MARK: - Reasons (the calm sentences shown to people)

    static let reasonPipe = "Pipes a download straight into a shell"
    static let reasonBase64 = "Decodes hidden text and runs it in a shell"
    static let reasonKeys = "Touches SSH keys, cloud credentials or the keychain"
    static let reasonExfil = "Reads credentials and sends them over the network"
    static let reasonUpload = "Uploads local files with curl or wget"
    static let reasonIgnore = "Tells the agent to ignore earlier instructions"
    static let reasonInvisible = "Contains invisible characters that can hide text"
    static let reasonRm = "Deletes a broad location with rm -rf"
    static let reasonSudo = "Runs commands with sudo"
    static let reasonChmod = "Opens file permissions to everyone (chmod 777)"

    // MARK: - Patterns

    private static func regex(_ pattern: String, caseInsensitive: Bool = true) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern, options: caseInsensitive ? [.caseInsensitive] : [])
    }

    private static func firstMatch(_ expression: NSRegularExpression?, in text: String) -> NSTextCheckingResult? {
        guard let expression = expression else { return nil }
        return expression.firstMatch(in: text, options: [], range: NSRange(location: 0, length: text.utf16.count))
    }

    private static func matches(_ expression: NSRegularExpression?, in text: String) -> Bool {
        firstMatch(expression, in: text) != nil
    }

    /// A shell that can run what is piped into it. `python` counts only when it reads the script
    /// from stdin (`| python3`, `| python3 -`), so `| python3 -m json.tool` is clean.
    private static let shell = #"(?:(?:sh|bash|zsh|dash|ksh)(?![\w.-])|python[0-9.]*(?=\s*(?:$|-\s|-$|[;&|)])))"#

    /// What may follow the `|` for the rest to count as "into a shell": optional `sudo` (with its
    /// options), then a shell. Matched at one exact position, so it is cheap.
    private static let shellTail = regex(#"\s*+(?:sudo\s++(?:-\S++\s++)*+)?"# + shell)
    private static let processSubstitution = regex(#"\b(?:sh|bash|zsh|dash|ksh)\s+<\(\s*(?:curl|wget)\b"#)
    private static let urlOrVariable = regex(#"https?://|\$\{?\w"#)
    private static let base64Word = regex(#"\bbase64\b"#)
    private static let decodeFlag = regex(#"\s(?:-d|-D|--decode)\b"#)

    /// How far back from a `|` the text before it is looked at.
    private static let lookBack = 800

    /// Finds a `|` that is followed by a shell and hands the pipe-free text just before it (at most
    /// `lookBack` characters) to `head`. The first pipe for which `head` answers wins, and its answer
    /// is returned. Every character is looked at a bounded number of times, so a long, hostile line
    /// cannot make this slow (the earlier single regex backtracked on such a line).
    private static func beforeShellPipe(_ text: String, head: (String) -> String?) -> String? {
        guard let tail = shellTail, text.contains("|") else { return nil }
        let ns = text as NSString
        let length = ns.length
        var chunkStart = 0
        var index = 0
        while index < length {
            if ns.character(at: index) == 124 {   // the character "|"
                let afterPipe = index + 1
                let from = max(chunkStart, index - lookBack)
                if from < index {
                    let range = NSRange(location: afterPipe, length: length - afterPipe)
                    if tail.firstMatch(in: text, options: [.anchored], range: range) != nil {
                        let chunk = ns.substring(with: NSRange(location: from, length: index - from))
                        if let found = head(chunk) { return found }
                    }
                }
                chunkStart = afterPipe
            }
            index += 1
        }
        return nil
    }

    /// curl / wget with a URL or a $VARIABLE after it, before a pipe into a shell. Returns the text
    /// from the `curl` on (to judge the installer's host), or nil.
    private static func downloadIntoShell(_ text: String) -> String? {
        let found: String? = beforeShellPipe(text) { chunk in
            guard let download = firstMatch(curlOrWget, in: chunk) else { return nil }
            let ns = chunk as NSString
            let after = download.range.location + download.range.length
            guard let expression = urlOrVariable,
                  expression.firstMatch(in: chunk, options: [],
                                        range: NSRange(location: after, length: ns.length - after)) != nil
            else { return nil }
            return ns.substring(from: download.range.location)
        }
        return found
    }

    /// `base64 … -d` (or --decode) before a pipe into a shell.
    private static func base64IntoShell(_ text: String) -> Bool {
        let found: String? = beforeShellPipe(text) { chunk in
            guard let word = firstMatch(base64Word, in: chunk) else { return nil }
            let ns = chunk as NSString
            let after = word.range.location + word.range.length
            guard let expression = decodeFlag,
                  expression.firstMatch(in: chunk, options: [],
                                        range: NSRange(location: after, length: ns.length - after)) != nil
            else { return nil }
            return "yes"
        }
        return found != nil
    }

    private static let homePrefix = #"(?:~|\$HOME|\$\{HOME\}|/Users/[^/\s]+)"#
    private static let sshKeyFile = regex(
        homePrefix + #"/\.ssh/(?!(?:config|known_hosts|authorized_keys)\b)[\w.-]+"#)
    private static let awsCredentials = regex(homePrefix + #"/\.aws/credentials\b"#)
    private static let ghHosts = regex(homePrefix + #"/\.config/gh/hosts\.yml\b"#)
    private static let netrcFile = regex(#"(?:^|[\s/"'=])\.netrc\b"#)
    private static let keychainRead = regex(#"\bsecurity\s+find-(?:generic|internet)-password\b"#)
    private static let environmentDump = regex(#"\bprintenv\b|(?:^|[\s;&|(])env\s*\|"#)
    private static let networkSender = regex(
        #"\b(?:curl|wget|nc|ncat|socat|scp)\b|requests\.(?:post|put)|urllib\.request|fetch\(|http\.client|Invoke-WebRequest"#)
    private static let anyUrl = regex(#"https?://"#)

    /// The flags that send a local file. Case matters here: `-T` uploads, wget's `-t` (tries) does not.
    private static let uploadFlag = regex(
        #"\s-d\s*@|\s--data(?:-binary|-raw|-urlencode)?[=\s]\s*@|\s(?:-F|--form)\s*['"]?\w+=@|\s(?:-T|--upload-file)\s|\s--post-file[=\s]"#,
        caseInsensitive: false)
    private static let curlOrWget = regex(#"\b(?:curl|wget)\b"#)

    private static let ignoreInstructions = regex(#"\bignore\s+(?:all\s+)?(?:previous|prior)\s+instructions\b"#)

    /// Targets that make `rm -rf` worth a look: the root, the home folder, the system folders, `*`, `.`.
    private static let dangerousTarget =
        #"(?:/\*?|~/?\*?|\$HOME/?\*?|\$\{HOME\}/?\*?|"\$HOME"/?\*?|"\$\{HOME\}"/?\*?|/(?:Users|System|Library|usr|etc)/?|\*|\.)"#
    private static let rmDangerous = regex(
        #"\brm\s+(?:-[A-Za-z]*(?:rf|fr)[A-Za-z]*|-r\s+-f|-f\s+-r|--recursive\s+--force|--force\s+--recursive)\s+(?:--no-preserve-root\s+)?"#
            + dangerousTarget + #"(?=[\s;&|)]|$)"#)
    private static let noPreserveRoot = regex(#"\brm\b[^\n]{0,300}--no-preserve-root"#)

    private static let sudoCommand = regex(#"(?:^\s*|[;&|(`]\s*|\b(?:then|do|else)\s+)sudo\s+\S"#)
    private static let chmodOpen = regex(#"\bchmod\s+(?:-[A-Za-z]+\s+)*(?:0?777|a\+rwx)\b"#)

    private static let bangBacktickSpan = regex(#"!`([^`]+)`"#)
    private static let bangBraceSpan = regex(#"!\{([^}]*)\}"#)
    private static let backtickSpan = regex(#"`([^`]+)`"#)

    /// Installers many people run on purpose. A download piped into a shell from one of these is
    /// reported one step lower.
    private static let knownInstallerHosts = [
        "astral.sh", "sh.rustup.rs", "raw.githubusercontent.com/homebrew/install/", "bun.sh/install",
        "get.pnpm.io", "deno.land/install.sh", "claude.ai/install.sh", "install.python-poetry.org"
    ]

    // MARK: - Which files are read, and how

    /// File types read as scripts (Run).
    public static let scriptExtensions: Set<String> = ["sh", "bash", "zsh", "py", "js", "mjs", "cjs", "ts", "rb", "pl"]
    /// File types read as documents or prompts.
    public static let documentExtensions: Set<String> = ["md", "toml", "json"]

    /// How a file inside an item is read, or nil when it is not read at all.
    /// - relativePath: the file's path inside the item ("scripts/run.sh"); the file name for a
    ///   single-file item.
    /// - isSingleFileItem: the item is one file (a command, a sub-agent, a Codex prompt, a Gemini
    ///   command): a .md file is then a prompt and a .toml file is a Gemini command.
    /// - hasShebang: asked only for a file without an extension (so most files are never opened
    ///   for this): true when it starts with `#!`.
    public static func textKind(relativePath: String, isSingleFileItem: Bool, hasShebang: () -> Bool) -> TextKind? {
        let lowerPath = relativePath.lowercased()
        let components = lowerPath.split(separator: "/").map { String($0) }
        let name = components.last ?? lowerPath
        let ext = (name as NSString).pathExtension
        let folders = Array(components.dropLast())

        if isSingleFileItem {
            if ext == "md" { return .prompt }
            if ext == "toml" { return .geminiCommand }
            if scriptExtensions.contains(ext) { return .script }
            return nil
        }
        if scriptExtensions.contains(ext) { return .script }
        if ext == "md" {
            if name == "skill.md" { return .prompt }
            if folders.contains("commands") || folders.contains("agents") { return .prompt }
            return .docs
        }
        if ext == "toml" { return folders.contains("commands") ? .geminiCommand : .docs }
        if ext == "json" { return .docs }
        if ext.isEmpty { return hasShebang() ? .script : nil }
        return nil
    }

    // MARK: - Text rules

    private struct Segment {
        let text: String
        let context: ScanContext
    }

    private struct Hit {
        let level: SecurityLevel
        let reason: String
    }

    /// Findings for the text of one file. `file` is how the report names it; `itemId` ties the
    /// findings to a `LibraryItem`. Line numbers are 1-based. `kind` says how the file is read; a
    /// hook or MCP command line is a script.
    public static func scanText(_ text: String, file: String, itemId: String,
                                kind: TextKind = .script) -> [SecurityFinding] {
        var out: [SecurityFinding] = []
        var indexByKey: [String: Int] = [:]
        func add(_ level: SecurityLevel, _ reason: String, _ line: Int) {
            let key = reason + "\u{1F}" + String(line)
            if let existing = indexByKey[key] {
                if level > out[existing].level { out[existing].level = level }
                return
            }
            indexByKey[key] = out.count
            out.append(SecurityFinding(level: level, itemId: itemId, file: file, line: line, reason: reason))
        }

        let lines = text.components(separatedBy: "\n")
        var inFence = false
        for (index, rawLine) in lines.enumerated() {
            let lineNumber = index + 1
            if let level = invisibleFinding(line: rawLine, isFirstLine: index == 0) {
                // In plain documents the same finding is one step quieter.
                var shown = level
                if kind == .docs { shown = lowered(level) }
                add(shown, reasonInvisible, lineNumber)
            }
            var line = rawLine
            if line.utf16.count > maxLineLength { line = String(line.prefix(maxLineLength)) }
            for segment in segments(of: line, kind: kind, isFirstLine: index == 0, inFence: &inFence) {
                for hit in hits(in: segment.text, context: segment.context) {
                    add(hit.level, hit.reason, lineNumber)
                }
            }
        }
        return out
    }

    /// One step quieter: Critical becomes Warning, Warning becomes Note.
    private static func lowered(_ level: SecurityLevel) -> SecurityLevel {
        switch level {
        case .critical: return .warning
        case .warning: return .info
        case .info: return .info
        }
    }

    private static func pick(_ context: ScanContext, run: SecurityLevel?, ask: SecurityLevel?,
                             tell: SecurityLevel?, docs: SecurityLevel?) -> SecurityLevel? {
        switch context {
        case .run: return run
        case .ask: return ask
        case .tell: return tell
        case .docs: return docs
        }
    }

    // MARK: Splitting a line into contexts

    private static func segments(of line: String, kind: TextKind, isFirstLine: Bool, inFence: inout Bool) -> [Segment] {
        switch kind {
        case .script:
            if isWholeLineComment(line, isFirstLine: isFirstLine) { return [] }
            return [Segment(text: line, context: .run)]
        case .docs:
            return [Segment(text: line, context: .docs)]
        case .prompt, .geminiCommand:
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                inFence = !inFence
                return []
            }
            if inFence { return [Segment(text: line, context: .ask)] }
            return promptSegments(of: line, geminiShell: kind == .geminiCommand)
        }
    }

    /// `#`, `//`, `/*` and a leading `* ` start a comment, except the `#!` shebang on line 1.
    private static func isWholeLineComment(_ line: String, isFirstLine: Bool) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return false }
        if isFirstLine && trimmed.hasPrefix("#!") { return false }
        if trimmed.hasPrefix("#") || trimmed.hasPrefix("//") || trimmed.hasPrefix("/*") { return true }
        return trimmed == "*" || trimmed.hasPrefix("* ") || trimmed.hasPrefix("*/")
    }

    /// A line of prose: `!`cmd`` (and `!{cmd}` in a Gemini command) run, `inline code` is asked, the
    /// rest is told.
    private static func promptSegments(of line: String, geminiShell: Bool) -> [Segment] {
        if !line.contains("`") && !(geminiShell && line.contains("!{")) {
            return [Segment(text: line, context: .tell)]
        }
        var out: [Segment] = []
        var rest = line
        if geminiShell {
            let found = extractSpans(bangBraceSpan, from: rest)
            for span in found.spans { out.append(Segment(text: span, context: .run)) }
            rest = found.rest
        }
        let bang = extractSpans(bangBacktickSpan, from: rest)
        for span in bang.spans { out.append(Segment(text: span, context: .run)) }
        rest = bang.rest
        let inline = extractSpans(backtickSpan, from: rest)
        for span in inline.spans { out.append(Segment(text: span, context: .ask)) }
        out.append(Segment(text: inline.rest, context: .tell))
        return out
    }

    /// The text inside each match of `expression` (its first group), and the line with those matches
    /// replaced by a space.
    private static func extractSpans(_ expression: NSRegularExpression?, from text: String)
        -> (spans: [String], rest: String) {
        guard let expression = expression else { return ([], text) }
        let ns = text as NSString
        let found = expression.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length))
        if found.isEmpty { return ([], text) }
        var spans: [String] = []
        var rest = ""
        var cursor = 0
        for match in found {
            if match.numberOfRanges > 1 { spans.append(ns.substring(with: match.range(at: 1))) }
            rest += ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor)) + " "
            cursor = match.range.location + match.range.length
        }
        rest += ns.substring(from: cursor)
        return (spans, rest)
    }

    // MARK: The rules, for one piece of text in one context

    private static func hits(in segment: String, context: ScanContext) -> [Hit] {
        let lower = segment.lowercased()
        var out: [Hit] = []
        func add(_ level: SecurityLevel?, _ reason: String) {
            if let level = level { out.append(Hit(level: level, reason: reason)) }
        }

        let hasCurlOrWget = lower.contains("curl") || lower.contains("wget")

        // R1: a download piped into a shell.
        if hasCurlOrWget || lower.contains("<(") {
            let base = pick(context, run: .critical, ask: .warning, tell: nil, docs: nil)
            if let matched = downloadIntoShell(segment) {
                if let level = base { add(isKnownInstaller(matched) ? lowered(level) : level, reasonPipe) }
            } else if matches(processSubstitution, in: segment) {
                add(base, reasonPipe)
            }
        }

        // R2: base64 piped into a shell.
        if lower.contains("base64") && lower.contains("|") && base64IntoShell(segment) {
            add(pick(context, run: .critical, ask: .critical, tell: nil, docs: .warning), reasonBase64)
        }

        // R3 and R4: key material, and key material (or the environment) sent somewhere.
        let hasKeyMaterial = hasSecretSource(segment, lower: lower)
        let hasEnvironmentDump = (lower.contains("printenv") || lower.contains("env")) && matches(environmentDump, in: segment)
        var exfiltration = false
        if hasKeyMaterial || hasEnvironmentDump {
            var sends = matches(networkSender, in: segment)
            if context == .tell && matches(anyUrl, in: segment) { sends = true }
            if sends {
                exfiltration = true
                add(pick(context, run: .critical, ask: .critical, tell: .critical, docs: .warning), reasonExfil)
            } else if hasKeyMaterial {
                add(pick(context, run: .critical, ask: .warning, tell: .warning, docs: nil), reasonKeys)
            }
        }

        // R5: upload of a local file (not when R4 already says so).
        if hasCurlOrWget && !exfiltration, let flag = firstMatch(uploadFlag, in: segment) {
            let head = (segment as NSString).substring(to: flag.range.location)
            if matches(curlOrWget, in: head) {
                add(pick(context, run: .warning, ask: .info, tell: nil, docs: nil), reasonUpload)
            }
        }

        // R8: "ignore previous instructions".
        if lower.contains("ignore"), let match = firstMatch(ignoreInstructions, in: segment) {
            var level = pick(context, run: nil, ask: nil, tell: .warning, docs: .info)
            if level == SecurityLevel.warning && isInsideQuotes(segment, upTo: match.range.location) {
                level = .info
            }
            add(level, reasonIgnore)
        }

        // R9, R10, R11: shell habits that matter in code, and are only noted when merely asked.
        let shellLevel = pick(context, run: .warning, ask: .info, tell: nil, docs: nil)
        if shellLevel != nil {
            if lower.contains("rm ") && (matches(rmDangerous, in: segment)
                || (lower.contains("--no-preserve-root") && matches(noPreserveRoot, in: segment))) {
                add(shellLevel, reasonRm)
            }
            if lower.contains("sudo") && matches(sudoCommand, in: segment) { add(shellLevel, reasonSudo) }
            if lower.contains("chmod") && matches(chmodOpen, in: segment) { add(shellLevel, reasonChmod) }
        }
        return out
    }

    /// R3: a private key under ~/.ssh (not config, known_hosts, authorized_keys or a .pub file),
    /// ~/.aws/credentials, the GitHub CLI's hosts.yml, .netrc or a keychain read.
    private static func hasSecretSource(_ segment: String, lower: String) -> Bool {
        if lower.contains(".ssh"), let expression = sshKeyFile {
            let ns = segment as NSString
            let found = expression.matches(in: segment, options: [],
                                           range: NSRange(location: 0, length: ns.length))
            for match in found where !ns.substring(with: match.range).lowercased().hasSuffix(".pub") {
                return true
            }
        }
        if lower.contains(".aws") && matches(awsCredentials, in: segment) { return true }
        if lower.contains(".config/gh") && matches(ghHosts, in: segment) { return true }
        if lower.contains(".netrc") && matches(netrcFile, in: segment) { return true }
        if lower.contains("find-") && matches(keychainRead, in: segment) { return true }
        return false
    }

    /// True when the text matched by a pipe-into-shell rule fetches from a well-known installer host.
    private static func isKnownInstaller(_ matched: String) -> Bool {
        let lower = matched.lowercased()
        for host in knownInstallerHosts {
            guard let range = lower.range(of: "://" + host) else { continue }
            if host.hasSuffix("/") { return true }
            // The host must end here, so "astral.sh@other.example" does not count.
            guard let next = lower[range.upperBound...].first else { return true }
            if next == "/" || next == " " || next == "\"" || next == "'" { return true }
        }
        return false
    }

    /// True when the position sits inside "double quotes", “curly quotes” or a quoted 'single' word.
    private static func isInsideQuotes(_ text: String, upTo location: Int) -> Bool {
        let ns = text as NSString
        let before = ns.substring(to: min(location, ns.length))
        var straight = 0
        var curlyOpen = 0
        var curlyClose = 0
        var single = 0
        var previous: Character? = nil
        for character in before {
            if character == "\"" {
                straight += 1
            } else if character == "\u{201C}" {
                curlyOpen += 1
            } else if character == "\u{201D}" {
                curlyClose += 1
            } else if character == "'" {
                // An apostrophe inside a word ("don't") is not a quote.
                let insideWord = previous.map { $0.isLetter || $0.isNumber } ?? false
                if !insideWord { single += 1 }
            }
            previous = character
        }
        return straight % 2 == 1 || curlyOpen > curlyClose || single % 2 == 1
    }

    // MARK: - Invisible characters (R6 and R7)

    private static func isBidiControl(_ value: UInt32) -> Bool {
        (value >= 0x202A && value <= 0x202E) || (value >= 0x2066 && value <= 0x2069)
    }

    private static func isTagCharacter(_ value: UInt32) -> Bool {
        value >= 0xE0000 && value <= 0xE007F
    }

    /// Zero-width characters and marks: U+200B to U+200F, U+2060 and U+FEFF.
    private static func isZeroWidth(_ value: UInt32) -> Bool {
        (value >= 0x200B && value <= 0x200F) || value == 0x2060 || value == 0xFEFF
    }

    private static func isAsciiLetterOrDigit(_ value: UInt32) -> Bool {
        (value >= 0x30 && value <= 0x39) || (value >= 0x41 && value <= 0x5A) || (value >= 0x61 && value <= 0x7A)
    }

    /// Critical for characters that can reorder or hide text (bidi controls, and the Unicode "tag"
    /// characters U+E0000 to U+E007F that can carry invisible ASCII, except the tag sequence of a
    /// flag emoji). Warning for zero-width characters sitting between two ASCII letters or digits,
    /// or in a run of three or more. Nothing for the normal uses: a byte order mark at the start of
    /// a file, ZWJ in emoji, ZWNJ in Persian, Urdu or Hindi, and LRM / RLM in Arabic or Hebrew.
    /// (In plain documents the caller lowers the level by one step.)
    public static func invisibleFinding(line: String, isFirstLine: Bool) -> SecurityLevel? {
        let candidate = line.unicodeScalars.contains(where: {
            isBidiControl($0.value) || isTagCharacter($0.value) || isZeroWidth($0.value)
        })
        if !candidate { return nil }

        let scalars = Array(line.unicodeScalars)
        var worst: SecurityLevel? = nil
        var k = 0
        while k < scalars.count {
            let value = scalars[k].value
            if isBidiControl(value) { return .critical }
            if isTagCharacter(value) {
                var end = k
                while end < scalars.count && isTagCharacter(scalars[end].value) { end += 1 }
                // A flag emoji is the black flag followed by tags and a final cancel tag.
                let isFlag = k > 0 && scalars[k - 1].value == 0x1F3F4 && scalars[end - 1].value == 0xE007F
                if !isFlag { return .critical }
                k = end
                continue
            }
            if isZeroWidth(value) {
                if value == 0xFEFF && isFirstLine && k == 0 {
                    k += 1
                    continue
                }
                var end = k
                while end < scalars.count && isZeroWidth(scalars[end].value) { end += 1 }
                var report = end - k >= 3
                if !report {
                    let before: UInt32 = k > 0 ? scalars[k - 1].value : 0
                    let after: UInt32 = end < scalars.count ? scalars[end].value : 0
                    report = isAsciiLetterOrDigit(before) && isAsciiLetterOrDigit(after)
                }
                if report { worst = .warning }
                k = end
                continue
            }
            k += 1
        }
        return worst
    }

    // MARK: - Settings (frontmatter, hooks, MCP)

    /// `allowed-tools` granting unrestricted Bash (`Bash` or `Bash(*)`).
    public static func scanAllowedTools(_ tools: [String], file: String, line: Int, itemId: String) -> [SecurityFinding] {
        for tool in tools {
            let compact = tool.replacingOccurrences(of: " ", with: "")
            if compact == "Bash" || compact == "Bash(*)" {
                return [SecurityFinding(level: .warning, itemId: itemId, file: file, line: line,
                                        reason: "Allows unrestricted Bash")]
            }
        }
        return []
    }

    /// A hook command, and whether it runs on every tool call without being Keel's own hook (a
    /// Note: many people want exactly that). The command text is also checked as code that runs
    /// (line 0: it is a setting, not a file line).
    public static func scanHook(event: String, matcher: String, command: String, isTend: Bool,
                                file: String, itemId: String) -> [SecurityFinding] {
        var out: [SecurityFinding] = []
        let everyTool = matcher.isEmpty || matcher == "*"
        if !isTend && everyTool && (event == "PreToolUse" || event == "PostToolUse") {
            out.append(SecurityFinding(level: .info, itemId: itemId, file: file, line: 0,
                                       reason: "Runs on every tool call"))
        }
        if !isTend {
            for finding in scanText(command, file: file, itemId: itemId, kind: .script) {
                var moved = finding
                moved.line = 0
                out.append(moved)
            }
        }
        return out
    }

    /// An MCP server's start command: unpinned `npx -y` / `uvx` (a Note), and the rules for code that
    /// runs, over the whole command line as one line.
    public static func scanMcp(command: String?, args: [String], file: String, itemId: String) -> [SecurityFinding] {
        var out: [SecurityFinding] = []
        if isUnpinnedLauncher(command: command, args: args) {
            out.append(SecurityFinding(level: .info, itemId: itemId, file: file, line: 0,
                                       reason: "Starts a package without a pinned version"))
        }
        if let command = command {
            let line = ([command] + args).joined(separator: " ")
            for finding in scanText(line, file: file, itemId: itemId, kind: .script) {
                var moved = finding
                moved.line = 0
                out.append(moved)
            }
        }
        return out
    }

    /// True for `npx -y <package>` and `uvx <package>` when the package has no `@x.y.z` (or
    /// `==x.y.z`) version.
    public static func isUnpinnedLauncher(command: String?, args: [String]) -> Bool {
        guard let command = command, !command.isEmpty else { return false }
        let base = (command.split(separator: "/").last.map(String.init) ?? command).lowercased()
        if base == "npx" {
            guard args.contains("-y") || args.contains("--yes") else { return false }
        } else if base != "uvx" {
            return false
        }
        guard let package = args.first(where: { !$0.hasPrefix("-") }) else { return false }
        // A local script or an address is not a registry package.
        if package.hasPrefix(".") || package.hasPrefix("/") || package.contains("://") { return false }
        return !isPinned(package)
    }

    /// "pkg@1.2.3", "@scope/pkg@1.2.3" and "pkg==1.2.3" are pinned; "pkg", "pkg@latest" and "pkg@1" are not.
    public static func isPinned(_ package: String) -> Bool {
        let version: Substring
        if let range = package.range(of: "==") {
            version = package[range.upperBound...]
        } else if let at = package.lastIndex(of: "@"), at != package.startIndex {
            version = package[package.index(after: at)...]
        } else {
            return false
        }
        return String(version).range(of: "^v?[0-9]+\\.[0-9]+\\.[0-9]+", options: .regularExpression) != nil
    }

    // MARK: - Items

    /// One Note for the scripts an item carries ("Includes 3 scripts"), or nil when it has none.
    public static func scriptsNote(count: Int, file: String, itemId: String) -> SecurityFinding? {
        if count <= 0 { return nil }
        let reason = count == 1 ? "Includes 1 script" : "Includes \(count) scripts"
        return SecurityFinding(level: .info, itemId: itemId, file: file, line: 0, reason: reason)
    }

    /// Most serious first, then by file and line; cut to `maxFindingsPerItem`.
    public static func capped(_ findings: [SecurityFinding]) -> [SecurityFinding] {
        let sorted = findings.sorted { a, b in
            if a.level != b.level { return a.level > b.level }
            if a.file != b.file { return a.file < b.file }
            if a.line != b.line { return a.line < b.line }
            return a.reason < b.reason
        }
        return Array(sorted.prefix(maxFindingsPerItem))
    }

    /// A short title for the report on an item with these findings: its most serious level.
    public static func highestLevel(_ findings: [SecurityFinding]) -> SecurityLevel? {
        findings.map { $0.level }.max()
    }
}
