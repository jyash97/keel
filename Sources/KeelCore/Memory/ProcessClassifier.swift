// ProcessClassifier.swift
// Layer: KeelCore / Memory / rules (pure).
// Decides what kind of process something is (Claude Code, Codex, MCP server ...), whether it is
// worth reading its arguments, and how to name it briefly.
import Foundation

public enum ProcessClassifier {
    /// Names that suggest a process may be an agent or an MCP server. Only these get their
    /// arguments read (which costs a sysctl call), and only once per process lifetime.
    private static let candidateWords = ["node", "claude", "codex", "npx", "uvx", "uv", "python",
                                         "bun", "deno", "docker", "gemini", "opencode", "mcp",
                                         // Go, Rust and JVM tools (leftovers; see LeftoverClassifier)
                                         "go", "air", "dlv", "gopls", "cargo", "cargo-watch",
                                         "rust-analyzer", "java", "kotlin", "jdtls"]

    /// Go, Rust and JVM tools: their arguments are read for the leftover rules, and a folder, user
    /// name or classpath that happens to contain "mcp" must not turn them into an "MCP server".
    private static let languageToolNames: Set<String> = ["go", "air", "dlv", "gopls", "cargo", "cargo-watch",
                                                         "rust-analyzer", "java", "kotlin", "jdtls"]

    /// True for the program's name: `codex`, or the file name the Homebrew cask installs
    /// (`codex-aarch64-apple-darwin`, `codex-x86_64-apple-darwin`; the cask links it as `codex`, but the
    /// kernel may name the process after the file). A process name is cut to 16 characters, so the
    /// prefix `codex-aarch64-ap` counts as well. `lowered` must already be lowercase.
    public static func isCodexBinaryName(_ lowered: String) -> Bool {
        if lowered == "codex" { return true }
        guard lowered.hasPrefix("codex-") else { return false }
        return lowered.contains("apple-darwin") || lowered.hasPrefix("codex-aarch64") || lowered.hasPrefix("codex-x86_64")
    }

    /// True for the `codex` an app ships inside its bundle (`/Applications/Codex.app/Contents/Resources/codex`,
    /// the same in ChatGPT.app). The app starts it as `codex app-server` over stdio for its own chats, so it is the
    /// one program inside a bundle whose arguments and CODEX_HOME are worth reading.
    public static func isBundledCodex(name: String, path: String) -> Bool {
        isCodexBinaryName(name.lowercased()) && path.contains(".app/Contents/Resources/")
    }

    /// True when `path` is inside an app bundle (`X.app/Contents/...`). A folder that only has ".app" in its name
    /// (`~/Library/Application Support/com.conductor.app/bin/claude`, Conductor's own Claude Code) is not a bundle.
    static func isInsideBundle(_ path: String) -> Bool {
        path.range(of: ".app/Contents/", options: .caseInsensitive) != nil
    }

    /// True when the process is not part of an .app bundle and its name or path looks interesting. The one
    /// exception inside a bundle is the app's own `codex` (`isBundledCodex`).
    public static func isArgsCandidate(name: String, path: String) -> Bool {
        if isInsideBundle(path) { return isBundledCodex(name: name, path: path) }
        let n = name.lowercased()
        let p = path.lowercased()
        // Codex installed by the Homebrew cask: the file is codex-<target>, in the cask's folder.
        if isCodexBinaryName(n) || p.contains("/caskroom/codex/") { return true }
        for word in candidateWords {
            if word == "python" {
                if n.hasPrefix("python") || p.contains("/python") { return true }
            } else if n == word || n.hasPrefix(word + " ") {
                return true
            }
        }
        if n.contains("mcp") || p.contains("mcp") { return true }
        // Native Claude Code installs live in .../claude/versions/<version>, so the process name
        // is a version number rather than "claude".
        if p.contains("/claude/versions/") { return true }
        return false
    }

    /// The text a process is classified on: its arguments joined by spaces, cut to 1024
    /// characters. A JVM command line is long and its main class comes last, so for `java` and
    /// `kotlin` the cut is 8192. This is a local value that is dropped after classifying.
    public static func classificationText(name: String, args: [String]) -> String {
        let n = name.lowercased()
        let limit = (n == "java" || n == "kotlin") ? 8192 : 1024
        return String(args.joined(separator: " ").prefix(limit))
    }

    public static func classify(name: String, path: String, args: [String]) -> ProcKind {
        let inApp = isInsideBundle(path)
        let n = name.lowercased()
        let joined = args.joined(separator: " ")
        let lowered = joined.lowercased()

        if !inApp {
            if n == "claude" || joined.contains("@anthropic-ai/claude-code") || joined.contains("claude-code/cli")
                || path.contains("/claude/versions/") {
                return .claudeCode
            }
        }
        if !inApp && (isCodexBinaryName(n) || joined.contains("@openai/codex")) {
            return codexKind(path: path, args: args)
        }
        // The Codex app's (or ChatGPT app's) own `codex app-server`: a Codex service, so its CODEX_HOME and
        // conversations are seen. Anything else that bundled program runs stays part of the app.
        if inApp && isBundledCodex(name: name, path: path) {
            return codexMode(args: args) == "app-server" ? .codexAppServer : .other
        }
        if !inApp && (joined.contains("@google/gemini-cli") || n == "gemini") { return .gemini }
        if !inApp && n == "opencode" { return .opencode }
        // "mcp" anywhere in the arguments, except for Go / Rust / JVM tools (see languageToolNames).
        if !inApp && lowered.contains("mcp") && !languageToolNames.contains(n) { return .mcp }
        // A process whose own name says "mcp" (e.g. "context7-mcp") is an MCP server too.
        if !inApp && n.contains("mcp") { return .mcp }
        // A JVM MCP server is normally started as `java -jar <something-mcp>.jar`.
        if !inApp && (n == "java" || n == "kotlin"), let jar = args.firstIndex(of: "-jar"), jar + 1 < args.count,
           URL(fileURLWithPath: args[jar + 1]).lastPathComponent.lowercased().contains("mcp") {
            return .mcp
        }
        return .other
    }

    // MARK: - Codex: a session, the background service, or an MCP server

    /// What a process that runs Codex is:
    ///  - `codex app-server` is `.codexAppServer`: the Codex background service, not a session. Three
    ///    starters are known: the Codex desktop app, an IDE extension, and a plain terminal `codex`
    ///    (the Codex CLI starts a shared daemon, `codex app-server --listen unix://`, the first time it
    ///    runs, and every later terminal session connects to it). A binary under `~/.codex/packages/`
    ///    whose path also says "app-server" is the same. (`~/.codex/packages/standalone/` alone is where
    ///    the standalone CLI installs itself, so the packages folder by itself says nothing.)
    ///    `codex app-server daemon pid-update-loop` (the daemon's updater) and `codex app-server daemon
    ///    start|stop|version` (short commands) are `.codexAppServer` too; `codexServiceRole` tells them
    ///    apart from the server.
    ///  - `codex mcp-server` / `codex mcp serve` are `.mcp`.
    ///  - anything else is a session: `.codex`.
    static func codexKind(path: String, args: [String]) -> ProcKind {
        let mode = codexMode(args: args)
        if mode == "app-server" { return .codexAppServer }
        if mode == "mcp-server" || mode == "mcp" { return .mcp }
        let lowerPath = path.lowercased()
        if lowerPath.contains("/.codex/packages/") && lowerPath.contains("app-server") { return .codexAppServer }
        return .codex
    }

    /// "app-server", "mcp-server" or "mcp" when the arguments ask for that mode, else nil. The words
    /// after the program name are looked at (the first 8 at most): `app-server` and `mcp-server`
    /// anywhere among them. `mcp` counts only as the first word that is not a flag, and only when it
    /// stands alone or is followed by `serve` (`codex mcp list` / `add` / `remove` are short commands
    /// that manage the configuration, not servers).
    static func codexMode(args: [String]) -> String? {
        let words = args.dropFirst().prefix(8).map { $0.lowercased() }
        if words.contains("app-server") { return "app-server" }
        if words.contains("mcp-server") { return "mcp-server" }
        var rest = words[...]
        if let program = words.firstIndex(where: { isCodexProgramWord($0) }) { rest = words[(program + 1)...] }
        let tail = Array(rest)
        if let at = tail.firstIndex(where: { !$0.hasPrefix("-") }), tail[at] == "mcp" {
            let next = tail[(at + 1)...].first(where: { !$0.hasPrefix("-") })
            if next == nil || next == "serve" { return "mcp" }
        }
        return nil
    }

    /// Which part of the Codex background service a `.codexAppServer` process is:
    ///  - `app-server daemon pid-update-loop`: the updater;
    ///  - `app-server daemon <anything else>` (start, stop, version ...): a short lifecycle command;
    ///  - otherwise (also a path-only match with no `app-server` word): the server.
    static func codexServiceRole(args: [String]) -> CodexServiceRole {
        let words = args.dropFirst().prefix(8).map { $0.lowercased() }
        guard let at = words.firstIndex(of: "app-server"), at + 1 < words.count, words[at + 1] == "daemon" else {
            return .server
        }
        if at + 2 < words.count, words[at + 2] == "pid-update-loop" { return .updater }
        return .lifecycle
    }

    /// True when the arguments contain `--remote-control` (the server accepts other devices).
    static func codexRemoteControl(args: [String]) -> Bool {
        args.dropFirst().prefix(32).contains("--remote-control")
    }

    /// True when the server listens on a Unix socket (`--listen unix://...` or `--listen=unix://...`): the shared
    /// background daemon that terminal `codex` sessions connect to. An editor extension or an app starts a server
    /// of its own over stdio (no `--listen`, or `--listen stdio://`), and that one holds only the app's own chats.
    static func codexListensUnix(args: [String]) -> Bool {
        let words = args.dropFirst().prefix(32).map { $0.lowercased() }
        let prefix = "--listen="
        for (index, word) in words.enumerated() {
            if word.hasPrefix(prefix) {
                if word.dropFirst(prefix.count).hasPrefix("unix://") { return true }
            } else if word == "--listen", index + 1 < words.count, words[index + 1].hasPrefix("unix://") {
                return true
            }
        }
        return false
    }

    /// The thread id of `codex resume <id>` / `codex fork <id>`: the first UUID-shaped word after the
    /// word `resume` or `fork`. nil for a plain session, `resume --last` and the picker.
    static func codexResumeId(args: [String]) -> String? {
        let words = Array(args.dropFirst().prefix(12))
        guard let at = words.firstIndex(where: { $0 == "resume" || $0 == "fork" }) else { return nil }
        for word in words[(at + 1)...] where isThreadId(word) { return word.lowercased() }
        return nil
    }

    /// True when an app drives the agent through Claude Code's SDK: `--input-format stream-json`,
    /// `--input-format=stream-json` or `--output-format stream-json` (either spelling) is in the arguments. An
    /// editor's chat panel and an agent app start Claude Code this way; a person typing in a terminal never does.
    /// Reads every argument: the stored command line is cut to 160 characters and can lose the flag.
    public static func isStreamJsonDriven(args: [String]) -> Bool {
        let flags: Set<String> = ["--input-format", "--output-format"]
        var index = 1
        while index < args.count {
            let arg = args[index]
            if flags.contains(arg), index + 1 < args.count, args[index + 1] == "stream-json" { return true }
            if arg == "--input-format=stream-json" || arg == "--output-format=stream-json" { return true }
            index += 1
        }
        return false
    }

    /// "0199a213-81c0-7800-8aa1-bbab2a035a53": 36 characters, hex digits and four dashes.
    static func isThreadId(_ text: String) -> Bool {
        let chars = Array(text)
        guard chars.count == 36 else { return false }
        for (index, char) in chars.enumerated() {
            if index == 8 || index == 13 || index == 18 || index == 23 {
                if char != "-" { return false }
            } else if !char.isHexDigit {
                return false
            }
        }
        return true
    }

    /// "/x/@openai/codex/bin/codex.js", "codex" (a lowercased argument).
    private static func isCodexProgramWord(_ word: String) -> Bool {
        if word.contains("@openai/codex") { return true }
        let last = word.split(separator: "/").last.map { String($0) } ?? word
        return last == "codex.js" || isCodexBinaryName(last)
    }

    /// "Cursor" for "/Applications/Cursor.app/Contents/MacOS/Cursor": the component that ends
    /// in ".app" at the first "/X.app/" occurrence. nil if the path is not inside a bundle.
    public static func bundleName(fromPath path: String) -> String? {
        guard let range = path.range(of: ".app/") else { return nil }
        let prefix = path[path.startIndex..<range.lowerBound]
        guard let slash = prefix.lastIndex(of: "/") else { return String(prefix) }
        let name = String(prefix[prefix.index(after: slash)...])
        return name.isEmpty ? nil : name
    }

    /// Short label for a process. For MCP servers this is the package or folder name that
    /// contains "mcp" (e.g. "@upstash/context7-mcp@latest" -> "context7-mcp"); otherwise the
    /// process name.
    public static func shortCommand(name: String, args: [String]) -> String {
        // `codex mcp-server`: the arguments hold no package name, so say what it is.
        if let mode = codexMode(args: args), mode != "app-server",
           isCodexBinaryName(name.lowercased()) || args.contains(where: { isCodexProgramWord($0.lowercased()) }) {
            return "Codex MCP server"
        }
        for arg in args.dropFirst() where !arg.hasPrefix("-") && arg.lowercased().contains("mcp") {
            // Find the path component that mentions mcp, then drop any "@version" suffix.
            let parts = arg.split(separator: "/").map(String.init)
            guard let part = parts.first(where: { $0.lowercased().contains("mcp") }) else { continue }
            let cleaned = part.split(separator: "@").first.map(String.init) ?? part
            let label = cleaned.isEmpty ? part : cleaned
            return String(label.prefix(40))
        }
        return String(name.prefix(40))
    }

    // MARK: - Names and command lines for the screen

    /// The name to show people. Native Claude Code installs run from `.../claude/versions/2.0.14`,
    /// so the kernel's process name is a version number; show "claude" instead. Anything that
    /// compares identity (stopping a process) keeps using the real name.
    public static func displayName(name: String, path: String) -> String {
        path.contains("/claude/versions/") ? "claude" : name
    }

    /// The mask that replaces a secret in a command line.
    static let redactionMask = "•••"

    /// Words in a flag or variable name that mean its value is a secret.
    private static let secretWords = ["key", "token", "secret", "passw", "auth", "bearer", "credential", "cookie"]

    /// Characters allowed in a flag or variable name besides letters and digits.
    private static let nameExtras: Set<Character> = ["_", "-", "."]

    private static func looksSecret(_ name: String) -> Bool {
        let lower = name.lowercased()
        return secretWords.contains(where: { lower.contains($0) })
    }

    /// The command line as it may be shown and stored: secrets and prompts are masked with "•••".
    /// Masked:
    ///  - the value of a flag whose name says secret (`--token abc`, `--api-key=abc`, `--password abc`)
    ///  - the value of a `NAME=value` argument whose name says secret (`API_KEY=abc`)
    ///  - the user and password in a URL (`https://user:pass@host` becomes `https://•••@host`)
    ///  - an `Authorization:` / `Bearer` header argument
    ///  - for AI agents: everything after `-p` / `--print` (the prompt of a headless run), and any
    ///    argument with spaces in it (an initial prompt such as `claude "fix the login bug"`)
    /// Keel never stores or shows prompts; this runs before a command line is kept anywhere.
    /// The raw arguments are only used to classify the process and are then dropped.
    public static func redactedCommandLine(args: [String], isAgent: Bool = false) -> String {
        redactedArguments(args: args, isAgent: isAgent).joined(separator: " ")
    }

    /// The same masking as `redactedCommandLine`, but the arguments stay separate (one output per
    /// input, except that an agent's `-p` prompt ends the list). The Library uses it to keep masked
    /// arguments as a list.
    static func redactedArguments(args: [String], isAgent: Bool = false) -> [String] {
        var out: [String] = []
        var maskNext = false
        var index = 0
        while index < args.count {
            let arg = args[index]
            index += 1
            if maskNext {
                maskNext = false
                // A flag that is followed by another flag was a plain switch; leave that flag alone.
                if !arg.hasPrefix("-") {
                    out.append(redactionMask)
                    continue
                }
            }
            if isAgent && (arg == "-p" || arg == "--print") {
                out.append(arg)
                if index < args.count { out.append(redactionMask) }   // the rest is the prompt
                break
            }
            if isAgent && arg.hasPrefix("--print=") {
                out.append("--print=" + redactionMask)
                continue
            }
            out.append(redactArgument(arg, isAgent: isAgent, maskNext: &maskNext, isFirst: out.isEmpty))
        }
        return out
    }

    private static func redactArgument(_ arg: String, isAgent: Bool, maskNext: inout Bool, isFirst: Bool) -> String {
        let lower = arg.lowercased()
        if lower.contains("authorization:") || lower.contains("bearer ") { return redactionMask }

        if let eq = arg.firstIndex(of: "="), eq != arg.startIndex {
            let name = String(arg[arg.startIndex..<eq])
            let looksLikeName = name.allSatisfy { $0.isLetter || $0.isNumber || nameExtras.contains($0) }
            if looksLikeName {
                if looksSecret(name) { return name + "=" + redactionMask }
                return redactUrlUserInfo(arg)
            }
        }
        if arg.hasPrefix("-") {
            if looksSecret(arg) { maskNext = true }
            return arg
        }
        if isAgent && !isFirst && arg.contains(where: { $0 == " " || $0 == "\n" || $0 == "\t" }) {
            return redactionMask   // most likely an initial prompt
        }
        return redactUrlUserInfo(arg)
    }

    /// "https://user:pass@host/x" becomes "https://•••@host/x".
    private static func redactUrlUserInfo(_ text: String) -> String {
        guard text.contains("://"), text.contains("@") else { return text }
        return text.replacingOccurrences(of: "://[^/@\\s]+@", with: "://" + redactionMask + "@",
                                         options: .regularExpression)
    }
}
