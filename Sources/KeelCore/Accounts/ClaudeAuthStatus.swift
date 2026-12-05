// ClaudeAuthStatus.swift
// Layer: KeelCore / Accounts (pure parsing and version rules, plus one small service that runs the CLI).
// The email in `.claude.json` (`AccountIdentityReader`) says who signed in LAST in a folder, not whether that
// sign-in still works: it stays after a logout, after the Keychain entry is gone, or when CLAUDE_CONFIG_DIR was
// spelled differently. So Keel also asks Claude Code itself, with the account's own environment:
//
//     CLAUDE_CONFIG_DIR=<folder> claude auth status --json        (default account: variable unset; 5 s limit)
//
// and keeps two fields of the answer: `loggedIn` (a bool) and `authMethod` (a short word such as "claude.ai",
// "api_key", "oauth_token", "none"). Everything else in the output (it can hold the email and the organisation)
// is thrown away and never stored, shown or logged. An answer Keel does not understand is "can't tell", quietly.
//
// When it runs: at most once per account every 10 minutes, and when the account's row is opened in Settings;
// never on the main thread; only for a folder that already has `.claude.json` (Claude Code would create one in
// an empty folder). `claude --version` is read once per launch: separate sign-ins per folder need 2.1.88 or later.
//
// The `claude` program is found like `codex` (CLILocator): the usual install places, then the folders on Keel's
// own PATH. Not found: nothing runs and nothing is shown.
import Foundation

/// The two fields Keel keeps from `claude auth status --json`.
public struct ClaudeAuthStatus: Equatable {
    /// nil when the answer did not say.
    public var loggedIn: Bool?
    /// "claude.ai", "api_key", "oauth_token", "none" ... (cleaned, at most 40 characters), or nil.
    public var authMethod: String?

    public init(loggedIn: Bool?, authMethod: String?) {
        self.loggedIn = loggedIn
        self.authMethod = authMethod
    }
}

/// What the account row says about the real Claude login.
public enum ClaudeLoginState: Equatable {
    case signedIn
    case notSignedIn
    /// Claude Code uses an API key (`authMethod` "api_key"): a variable or apiKeyHelper, not the folder's sign-in.
    case apiKey
    /// Claude Code uses a long-lived token (`authMethod` "oauth_token", CLAUDE_CODE_OAUTH_TOKEN).
    case token
    /// The answer said nothing Keel understands, or Claude Code was not asked.
    case unknown
}

public enum ClaudeAuthStatusParser {

    /// The two fields, or nil when the output holds no JSON object Keel can read. Both spellings are accepted
    /// (`loggedIn` / `logged_in`, `authMethod` / `auth_method`). When `loggedIn` is missing, an `authMethod` of
    /// "none" means not logged in and any other method means logged in.
    public static func parse(_ output: String) -> ClaudeAuthStatus? {
        guard let open = output.firstIndex(of: "{"), let close = output.lastIndex(of: "}"), open < close,
              let data = String(output[open...close]).data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any] else {
            return nil
        }
        var loggedIn = bool(object["loggedIn"]) ?? bool(object["logged_in"])
        var method: String? = nil
        if let raw = (object["authMethod"] as? String) ?? (object["auth_method"] as? String) {
            let clean = AccountRules.cleanText(raw, limit: 40).lowercased()
            if !clean.isEmpty { method = clean }
        }
        if loggedIn == nil, let known = method { loggedIn = known != "none" }
        if loggedIn == nil && method == nil { return nil }
        return ClaudeAuthStatus(loggedIn: loggedIn, authMethod: method)
    }

    /// A JSON true / false (not a number or a string that looks like one).
    private static func bool(_ value: Any?) -> Bool? {
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
        return number.boolValue
    }

    /// The row's state for an answer (nil: not asked or not understood).
    public static func state(_ status: ClaudeAuthStatus?) -> ClaudeLoginState {
        guard let status = status, let loggedIn = status.loggedIn else { return .unknown }
        if !loggedIn { return .notSignedIn }
        switch status.authMethod {
        case .some("api_key"), .some("apikey"), .some("api key"): return .apiKey
        case .some("oauth_token"): return .token
        default: return .signedIn
        }
    }
}

public enum ClaudeLoginRules {
    /// How often one account's login is asked about by itself.
    public static let interval: TimeInterval = 10 * 60
    /// The oldest Claude Code that keeps a separate sign-in for each CLAUDE_CONFIG_DIR.
    public static let minimumVersion = [2, 1, 88]

    /// The `.claude.json` Claude Code reads for this environment: `<CLAUDE_CONFIG_DIR>/.claude.json`, or
    /// `~/.claude.json` when the variable is unset. Keel asks Claude Code only when this file exists, because
    /// `claude auth status` would otherwise create it in an empty folder.
    public static func loginFile(environment env: AccountEnvironment, home: String) -> String {
        if let dir = env.claudeConfigDir, !dir.isEmpty {
            var folder = dir
            if folder == "~" || folder.hasPrefix("~/") { folder = home + folder.dropFirst() }
            while folder.count > 1 && folder.hasSuffix("/") { folder.removeLast() }
            return folder + "/.claude.json"
        }
        return home + "/.claude.json"
    }

    /// True when an account should be asked now: `force` (its row was just opened), or it was never asked, or
    /// the last answer is at least `interval` old.
    public static func isDue(lastAsked: Date?, now: Date, force: Bool) -> Bool {
        if force { return true }
        guard let last = lastAsked else { return true }
        return now.timeIntervalSince(last) >= interval
    }

    /// "2.1.88 (Claude Code)" gives [2, 1, 88]; "claude 2.0.5" gives [2, 0, 5]. The first word made of digits and
    /// dots (with at least one dot) counts; nil when there is none.
    public static func parseVersion(_ output: String) -> [Int]? {
        for word in output.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" || $0 == "(" || $0 == ")" }) {
            var text = String(word)
            if text.hasPrefix("v") { text.removeFirst() }
            let parts = text.split(separator: ".", omittingEmptySubsequences: false)
            guard parts.count >= 2 else { continue }
            var numbers: [Int] = []
            for part in parts {
                // "88-beta" keeps 88.
                let digits = part.prefix(while: { $0.isASCII && $0.isNumber })
                guard !digits.isEmpty, let value = Int(digits) else { numbers = []; break }
                numbers.append(value)
            }
            if !numbers.isEmpty { return numbers }
        }
        return nil
    }

    /// True when `version` is `minimum` or newer, compared number by number (a missing part counts as 0).
    public static func isAtLeast(_ version: [Int], _ minimum: [Int]) -> Bool {
        let count = max(version.count, minimum.count)
        for index in 0..<count {
            let have = index < version.count ? version[index] : 0
            let need = index < minimum.count ? minimum[index] : 0
            if have != need { return have > need }
        }
        return true
    }

    /// True when the quiet "update Claude Code" line should show: the version is known and older than 2.1.88.
    public static func needsUpdate(versionOutput: String?) -> Bool {
        guard let output = versionOutput, let version = parseVersion(output) else { return false }
        return !isAtLeast(version, minimumVersion)
    }
}

/// Where a command-line program may live. A menu bar app does not get the PATH of your shell, so the usual
/// install places are tried, then the folders on Keel's own PATH.
public enum CLILocator {

    /// The usual install places of `program`, in order. `nodeVersions` are the folder names inside
    /// ~/.nvm/versions/node ("v22.1.0"); the newest is tried first. Claude Code's own installer adds
    /// ~/.claude/local/claude (older installs) next to ~/.local/bin/claude.
    public static func candidatePaths(program: String, home: String, nodeVersions: [String]) -> [String] {
        var list = ["/opt/homebrew/bin/" + program,
                    "/usr/local/bin/" + program,
                    home + "/.local/bin/" + program,
                    home + "/.npm-global/bin/" + program,
                    home + "/.volta/bin/" + program,
                    home + "/.bun/bin/" + program]
        if program == "claude" { list.append(home + "/.claude/local/claude") }
        for version in CodexLoginStatus.newestFirst(nodeVersions) {
            list.append(home + "/.nvm/versions/node/" + version + "/bin/" + program)
        }
        return list
    }

    /// The first executable `program` in the usual places, then on `pathVariable` (Keel's own PATH), or nil.
    public static func locate(program: String, home: String,
                              pathVariable: String? = ProcessInfo.processInfo.environment["PATH"]) -> String? {
        let fm = FileManager.default
        let versions = (try? fm.contentsOfDirectory(atPath: home + "/.nvm/versions/node")) ?? []
        var candidates = candidatePaths(program: program, home: home, nodeVersions: versions)
        for folder in (pathVariable ?? "").split(separator: ":") where folder.hasPrefix("/") {
            candidates.append(String(folder) + "/" + program)
        }
        return candidates.first { fm.isExecutableFile(atPath: $0) }
    }

    /// The PATH a found program runs with. npm installs start with `#!/usr/bin/env node`, so node (next to the
    /// program) must be on it.
    public static func searchPath(for executable: String) -> String {
        (executable as NSString).deletingLastPathComponent + ":/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
    }
}

/// Runs `claude auth status --json` and `claude --version`. Each call runs a process: off the main thread.
public struct ClaudeLoginChecker {
    private let paths: Paths
    private let locate: (() -> String?)?

    /// `locate` replaces the search for `claude` (a test passes `{ nil }`); nil means the usual search.
    public init(paths: Paths = .standard, locate: (() -> String?)? = nil) {
        self.paths = paths
        self.locate = locate
    }

    private func findClaude() -> String? {
        if let custom = locate { return custom() }
        return CLILocator.locate(program: "claude", home: paths.home)
    }

    /// True when Keel may ask about this environment: its `.claude.json` exists (see ClaudeLoginRules.loginFile).
    public func mayAsk(environment env: AccountEnvironment) -> Bool {
        FileManager.default.fileExists(atPath: ClaudeLoginRules.loginFile(environment: env, home: paths.home))
    }

    /// The two fields for one account's environment, or nil when `claude` is not installed, the folder has no
    /// `.claude.json`, the command timed out or its answer was not understood. CLAUDE_CONFIG_DIR is set to the
    /// account's text exactly, or removed for the default account, as Keel's own files would do.
    public func status(environment env: AccountEnvironment) -> ClaudeAuthStatus? {
        guard mayAsk(environment: env), let executable = findClaude() else { return nil }
        var environment = ["PATH": CLILocator.searchPath(for: executable)]
        var unsetting: [String] = []
        if let dir = env.claudeConfigDir, !dir.isEmpty {
            environment["CLAUDE_CONFIG_DIR"] = dir
        } else {
            unsetting = ["CLAUDE_CONFIG_DIR"]
        }
        let result = Shell.run(executable: executable, args: ["auth", "status", "--json"], timeout: 5,
                               environment: environment, unsetting: unsetting)
        if result.timedOut { return nil }
        // Not logged in exits with 1 and still prints the JSON.
        return ClaudeAuthStatusParser.parse(result.stdout)
    }

    /// The output of `claude --version`, or nil when `claude` is not installed or did not answer.
    public func versionOutput() -> String? {
        guard let executable = findClaude() else { return nil }
        let result = Shell.run(executable: executable, args: ["--version"], timeout: 5,
                               environment: ["PATH": CLILocator.searchPath(for: executable)])
        guard result.ok else { return nil }
        let text = result.trimmed
        return text.isEmpty ? nil : String(text.prefix(200))
    }
}
