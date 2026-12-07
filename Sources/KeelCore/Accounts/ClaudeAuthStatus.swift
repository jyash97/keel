// ClaudeAuthStatus.swift
// Layer: KeelCore / Accounts (pure parsing and version rules, plus one small service that runs the CLI).
// The email in `.claude.json` (`AccountIdentityReader`) says who signed in LAST in a folder, not whether that
// sign-in still works: it stays after a logout, after the Keychain entry is gone, or when CLAUDE_CONFIG_DIR was
// spelled differently. So Keel also asks Claude Code itself, with the account's own environment:
//
//     CLAUDE_CONFIG_DIR=<folder> claude auth status --json        (default account: variable unset)
//
// and keeps three fields of the answer: `loggedIn` (a bool), `authMethod` (a short word such as "claude.ai",
// "api_key", "oauth_token", "none") and the email, in memory only (it groups the shared-login warning and fills
// "Signed in as" on the new-account card; never saved, logged or put in a notification, and left out of this
// type's description). Everything else in the output (the organisation, the plan) is thrown away. An answer Keel
// does not understand is "can't tell", quietly.
//
// `claude auth status` may refresh the sign-in while it runs, and before Claude Code 2.1.317 it could exit before a
// slow refresh was saved, which signed the folder out on the next run (changelog, 2.1.317). So Keel never stops it
// early: it waits up to 30 seconds for the answer, and a check that is still running then is left to finish on its
// own (stopped only after 5 minutes, long after any refresh), with no second check of that folder meanwhile.
// When it runs (AppModel+AccountDetails decides): when an account's row is opened, once after something changed for
// that account (a Keel sign-in terminal, a new email in `.claude.json`), and by itself at most every 30 minutes, but
// only on 2.1.317 or later and never for an account with a Claude session running. Only for a folder that already
// has `.claude.json` (Claude Code would create one in an empty folder), never on the main thread. `claude --version` is
// read once per launch: separate sign-ins per folder need 2.1.88 or later.
//
// The `claude` program is found like `codex` (CLILocator): the usual install places, then the folders on Keel's
// own PATH. Not found: nothing runs and nothing is shown.
import Foundation

/// The fields Keel keeps from `claude auth status --json`.
public struct ClaudeAuthStatus: Equatable {
    /// nil when the answer did not say.
    public var loggedIn: Bool?
    /// "claude.ai", "api_key", "oauth_token", "none" ... (cleaned, at most 40 characters), or nil.
    public var authMethod: String?
    /// The email Claude Code says this folder is signed in with (cleaned, at most 120 characters), nil when it did not
    /// say or is not signed in. Memory only: never saved or logged, and not part of `description`.
    public var email: String?

    public init(loggedIn: Bool?, authMethod: String?, email: String? = nil) {
        self.loggedIn = loggedIn
        self.authMethod = authMethod
        self.email = email
    }
}

/// A log line or a test failure prints this type: the email is never part of it.
extension ClaudeAuthStatus: CustomStringConvertible, CustomDebugStringConvertible {
    public var description: String {
        let state = loggedIn.map { String($0) } ?? "nil"
        let method = authMethod ?? "nil"
        let shown = email == nil ? "none" : "hidden"
        return "ClaudeAuthStatus(loggedIn: " + state + ", authMethod: " + method + ", email: " + shown + ")"
    }

    public var debugDescription: String { description }
}

/// What the account row says about the real Claude login.
public enum ClaudeLoginState: Equatable {
    case signedIn
    case notSignedIn
    /// Claude Code uses an API key (`authMethod` "api_key" or "api_key_helper"): a variable or apiKeyHelper, not the
    /// folder's sign-in.
    case apiKey
    /// Claude Code uses a long-lived token (`authMethod` "oauth_token", CLAUDE_CODE_OAUTH_TOKEN).
    case token
    /// The answer said nothing Keel understands, or Claude Code was not asked.
    case unknown
}

public enum ClaudeAuthStatusParser {

    /// The fields, or nil when the output holds no JSON object Keel can read. Both spellings are accepted
    /// (`loggedIn` / `logged_in`, `authMethod` / `auth_method`). When `loggedIn` is missing, an `authMethod` of
    /// "none" means not logged in and any other method means logged in. The email is kept only while signed in.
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
        var email: String? = nil
        if loggedIn == true, let raw = object["email"] as? String {
            let clean = AccountRules.cleanText(raw, limit: 120)
            if clean.contains("@") { email = clean }
        }
        return ClaudeAuthStatus(loggedIn: loggedIn, authMethod: method, email: email)
    }

    /// A JSON true / false (not a number or a string that looks like one).
    private static func bool(_ value: Any?) -> Bool? {
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else { return nil }
        return number.boolValue
    }

    /// The row's state for an answer (nil: not asked or not understood). "third_party" (Bedrock, Vertex, Foundry) is
    /// signed in as far as the row's status goes; `usesCloudProvider` names it for the open row.
    public static func state(_ status: ClaudeAuthStatus?) -> ClaudeLoginState {
        guard let status = status, let loggedIn = status.loggedIn else { return .unknown }
        if !loggedIn { return .notSignedIn }
        switch status.authMethod {
        case .some("api_key"), .some("apikey"), .some("api key"), .some("api_key_helper"): return .apiKey
        case .some("oauth_token"): return .token
        default: return .signedIn
        }
    }

    /// True when Claude Code runs on a cloud provider (`authMethod` "third_party": Bedrock, Vertex or Foundry), so no
    /// folder sign-in is in use. The open row then says `AccountText.claudeLoginCloudProvider`, not "Signed in".
    public static func usesCloudProvider(_ status: ClaudeAuthStatus?) -> Bool {
        status?.loggedIn == true && status?.authMethod == "third_party"
    }

    /// True when the answer names an apiKeyHelper (`authMethod` "api_key_helper"): the open row can say so even when the
    /// environment scan did not find the helper.
    public static func usesApiKeyHelper(_ status: ClaudeAuthStatus?) -> Bool {
        status?.loggedIn == true && status?.authMethod == "api_key_helper"
    }
}

public enum ClaudeLoginRules {
    /// How often one account's login may be asked about by itself (only from `safeTimedCheckVersion` on).
    public static let interval: TimeInterval = 30 * 60
    /// An account held back because a Claude session runs in it is due again this much later.
    public static let busyRetry: TimeInterval = 2 * 60
    /// How long Keel waits for one answer of `claude auth status`.
    public static let statusTimeout: TimeInterval = 30
    /// A check still running after `statusTimeout` is left alone this long (it may be saving a refreshed sign-in),
    /// then asked to stop.
    public static let abandonedCheckLimit: TimeInterval = 5 * 60
    /// The oldest Claude Code that keeps a separate sign-in for each CLAUDE_CONFIG_DIR.
    public static let minimumVersion = [2, 1, 88]
    /// From this version a `claude auth login` before the first session also skips the login prompt of first-run
    /// setup (docs, Authentication: "before v2.1.290, the prompt appeared during setup whether or not you were
    /// signed in"). Older versions sign in through `claude` itself.
    public static let authLoginSkipsSetupVersion = [2, 1, 290]
    /// From this version `claude auth status` waits for a slow token refresh to be saved before it exits (changelog,
    /// 2.1.317). Older versions are asked only on demand, never on a timer.
    public static let safeTimedCheckVersion = [2, 1, 317]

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

    /// What "last asked" becomes for an account the timed round holds back (a Claude session runs in it): it is due
    /// again `busyRetry` from now, and asked then if nothing runs in it any more.
    public static func heldBack(now: Date) -> Date {
        now.addingTimeInterval(busyRetry - interval)
    }

    /// The ids of the accounts with a Claude Code session running now. `claudeSessionDirs` holds the CLAUDE_CONFIG_DIR
    /// of each running Claude Code session (nil or empty: the default folder).
    public static func busyAccountIds(claudeSessionDirs: [String?], accounts: [Account],
                                      defaultClaudeDir: String) -> Set<String> {
        var ids = Set<String>()
        for dir in claudeSessionDirs {
            if let account = AccountRules.account(forClaudeDir: dir, accounts: accounts, defaultClaudeDir: defaultClaudeDir) {
                ids.insert(account.id)
            }
        }
        return ids
    }

    /// True when Keel may ask about logins on a timer: the version is known and is 2.1.317 or later.
    public static func timedChecksAllowed(versionOutput: String?) -> Bool {
        guard let output = versionOutput, let version = parseVersion(output) else { return false }
        return isAtLeast(version, safeTimedCheckVersion)
    }

    /// True when Sign in to Claude runs `claude auth login`; false (a known version older than 2.1.290) runs `claude`,
    /// whose first-run setup signs in. An unknown version gets `claude auth login`: it signs in to the right folder
    /// either way, and at worst the setup shows its login prompt once more.
    public static func prefersAuthLogin(versionOutput: String?) -> Bool {
        guard let output = versionOutput, let version = parseVersion(output) else { return true }
        return isAtLeast(version, authLoginSkipsSetupVersion)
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

    /// The answer for one account's environment, or nil when `claude` is not installed, the folder has no
    /// `.claude.json`, a check of the same folder is still running, no answer came within 30 seconds, or the answer
    /// was not understood. CLAUDE_CONFIG_DIR is set to the account's text exactly, or removed for the default account,
    /// as Keel's own files would do. A slow check is never stopped early (see `PatientRun`).
    public func status(environment env: AccountEnvironment) -> ClaudeAuthStatus? {
        guard mayAsk(environment: env), let executable = findClaude() else { return nil }
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = CLILocator.searchPath(for: executable)
        let key: String
        if let dir = env.claudeConfigDir, !dir.isEmpty {
            environment["CLAUDE_CONFIG_DIR"] = dir
            key = dir
        } else {
            environment.removeValue(forKey: "CLAUDE_CONFIG_DIR")
            key = ""
        }
        guard let output = PatientRun.output(executable: executable, args: ["auth", "status", "--json"],
                                             environment: environment, key: key) else { return nil }
        // Not logged in exits with 1 and still prints the JSON.
        return ClaudeAuthStatusParser.parse(output)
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

/// Runs `claude auth status` without ever stopping it early. Why not `Shell.run`: its timeout stops the child, and a
/// `claude auth status` stopped while it saves a refreshed sign-in can leave the folder signed out (the bug Claude Code
/// fixed for its own exit in 2.1.317). So Keel waits `ClaudeLoginRules.statusTimeout` for the answer; a check that is
/// still running then is left to finish by itself, and asked to stop (SIGTERM, then SIGKILL 5 seconds later) only after
/// `abandonedCheckLimit`. Meanwhile no second check of the same folder starts (`key`: the CLAUDE_CONFIG_DIR text, empty
/// for the default folder).
private enum PatientRun {
    private static let lock = NSLock()
    private static var running = Set<String>()

    private static func begin(_ key: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if running.contains(key) { return false }
        running.insert(key)
        return true
    }

    private static func end(_ key: String) {
        lock.lock()
        running.remove(key)
        lock.unlock()
    }

    /// What the child printed so far (filled on a background queue).
    private final class Output {
        private let lock = NSLock()
        private var data = Data()

        func append(_ chunk: Data) {
            lock.lock()
            data.append(chunk)
            lock.unlock()
        }

        var text: String {
            lock.lock()
            defer { lock.unlock() }
            return String(decoding: data, as: UTF8.self)
        }
    }

    /// The standard output of one run, or nil when a check of `key` is still running, the program could not start, or
    /// it did not finish within `statusTimeout` (it then goes on by itself). Blocks the calling (background) thread.
    static func output(executable: String, args: [String], environment: [String: String], key: String) -> String? {
        guard begin(key) else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = args
        process.environment = environment
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        let output = Output()
        let outputEnded = DispatchSemaphore(value: 0)
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }
        let reader = pipe.fileHandleForReading
        reader.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil   // end of output
                outputEnded.signal()
            } else {
                output.append(chunk)
            }
        }
        do {
            try process.run()
        } catch {
            reader.readabilityHandler = nil
            end(key)
            return nil
        }
        if exited.wait(timeout: .now() + ClaudeLoginRules.statusTimeout) == .success {
            // The answer is printed before the exit; the last bytes get a moment to arrive.
            _ = outputEnded.wait(timeout: .now() + 2)
            reader.readabilityHandler = nil
            end(key)
            return output.text
        }
        // Still running, maybe saving a refreshed sign-in: not stopped now. The closure keeps the process alive.
        let pid = process.processIdentifier
        DispatchQueue.global(qos: .utility).async {
            if exited.wait(timeout: .now() + ClaudeLoginRules.abandonedCheckLimit) == .timedOut {
                process.terminate()
                if exited.wait(timeout: .now() + 5) == .timedOut { kill(pid, SIGKILL) }
            }
            reader.readabilityHandler = nil
            end(key)
        }
        return nil
    }
}
