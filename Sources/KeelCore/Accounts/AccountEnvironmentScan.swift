// AccountEnvironmentScan.swift
// Layer: KeelCore / Accounts (pure rules, plus one small service that reads files and asks launchd).
// Switching accounts only changes CLAUDE_CONFIG_DIR and CODEX_HOME. Some settings make that change
// pointless, and the user should hear about them once, calmly, in Settings > Accounts:
//
//   - a variable that hands Claude Code one credential whatever the folder: ANTHROPIC_API_KEY,
//     ANTHROPIC_AUTH_TOKEN, CLAUDE_CODE_OAUTH_TOKEN, CLAUDE_SECURESTORAGE_CONFIG_DIR, ANTHROPIC_PROFILE,
//     CLAUDE_CODE_USE_BEDROCK, CLAUDE_CODE_USE_VERTEX. Looked for in the shell files the user's shell reads
//     (the same files the shell hook looks at for CLAUDE_CONFIG_DIR, plus ~/.zshenv and ~/.zprofile for zsh,
//     and fish's universal variables in ~/.config/fish/fish_variables) and in launchd (`launchctl getenv
//     NAME`, what apps opened from the Dock get);
//   - an `apiKeyHelper` in an account's settings.json (that account then uses the key it prints);
//   - the user's own CLAUDE_CONFIG_DIR set to the DEFAULT folder (`export CLAUDE_CONFIG_DIR=~/.claude`).
//     Claude Code names its Keychain entry after a hash of CLAUDE_CONFIG_DIR as written, and "unset" is
//     another entry, so Keel's default account (which unsets the variable) would look logged out in the
//     terminals that relied on that line. The confirm card of the shell hook says so and offers to keep
//     the user's value (`Config.defaultAccountKeepsConfigDir`).
//
// What this never does: read or keep the VALUE of a credential variable or of apiKeyHelper. A shell line is
// matched by the variable's name only; `launchctl getenv` is asked whether the variable is set, its output
// is compared with "" and thrown away; settings.json is parsed and only the presence of the key is kept.
// CLAUDE_CONFIG_DIR is the one value that is read: it is a folder path, and Keel needs its exact text.
// Nothing is unset or changed here.
import Foundation

/// One thing that makes Claude Code use one sign-in whatever the account's folder.
public struct CredentialOverride: Equatable {
    /// The variable ("ANTHROPIC_API_KEY") or "apiKeyHelper".
    public var name: String
    /// Where it was found, as the screen shows it: "~/.zshrc", "launchctl", "~/.claude-work/settings.json".
    public var source: String
    /// For apiKeyHelper: the id of the account whose settings.json has it (nil for a variable: every account).
    public var accountId: String?

    public init(name: String, source: String, accountId: String? = nil) {
        self.name = name
        self.source = source
        self.accountId = accountId
    }
}

/// The user's own CLAUDE_CONFIG_DIR, when it names the default folder.
public struct DefaultConfigDirSetting: Equatable {
    /// "~/.zshrc" or "launchctl".
    public var source: String
    /// The text the variable holds, exactly ("/Users/me/.claude", "/Users/me/.claude/", "~/.claude").
    public var value: String

    public init(source: String, value: String) {
        self.source = source
        self.value = value
    }
}

/// What one scan found.
public struct AccountEnvironmentReport: Equatable {
    public var overrides: [CredentialOverride]
    public var defaultConfigDir: DefaultConfigDirSetting?

    public init(overrides: [CredentialOverride] = [], defaultConfigDir: DefaultConfigDirSetting? = nil) {
        self.overrides = overrides
        self.defaultConfigDir = defaultConfigDir
    }
}

public enum AccountEnvironmentRules {

    /// The variables that make every account use one credential, in the order the note names them.
    public static let overridingNames = [
        "ANTHROPIC_API_KEY", "ANTHROPIC_AUTH_TOKEN", "CLAUDE_CODE_OAUTH_TOKEN",
        "CLAUDE_SECURESTORAGE_CONFIG_DIR", "ANTHROPIC_PROFILE",
        "CLAUDE_CODE_USE_BEDROCK", "CLAUDE_CODE_USE_VERTEX"
    ]

    /// The shell files a new terminal of `shell` reads, in the order it reads them. zsh: ~/.zshenv, ~/.zprofile,
    /// ~/.zshrc. bash: the files the shell hook edits (the login file bash really reads, then ~/.bashrc when it
    /// exists). fish: fish_variables, where fish keeps its universal variables (a `set -Ux ANTHROPIC_API_KEY ...`
    /// typed once at a prompt lives only there, and fish loads it at start), then config.fish. Another shell: none.
    public static func scanFiles(for shell: ShellKind, home: String, exists: (String) -> Bool) -> [String] {
        switch shell {
        case .zsh: return [home + "/.zshenv", home + "/.zprofile", home + "/.zshrc"]
        case .bash: return ShellHookRules.targetFiles(for: .bash, home: home, exists: exists)
        case .fish: return [home + "/.config/fish/fish_variables", home + "/.config/fish/config.fish"]
        case .other: return []
        }
    }

    /// True when settings.json (its bytes) has a top-level `apiKeyHelper` that is a non-empty string. Only the
    /// answer is kept; the command itself is never stored or shown.
    public static func settingsHasApiKeyHelper(_ data: Data) -> Bool {
        guard let object = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any],
              let helper = object["apiKeyHelper"] as? String else { return false }
        return !helper.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// True when `value` (what CLAUDE_CONFIG_DIR holds) names the default folder ~/.claude: "/Users/me/.claude",
    /// "/Users/me/.claude/", "/Users/me//.claude", or "~/.claude" kept literally (a quoted tilde).
    public static func isDefaultClaudeFolder(_ value: String, home: String) -> Bool {
        var text = value
        if text == "~" || text.hasPrefix("~/") { text = home + text.dropFirst() }
        return ProfileDiscovery.matchKey(text) == ProfileDiscovery.matchKey(home + "/.claude")
    }

    /// Every credential variable the files set, then every one launchd has, then each account's apiKeyHelper.
    /// One entry per variable (the first place it was found), in `overridingNames` order within each source.
    /// - files: (shown path, text) in the order the shell reads them.
    /// - launchdSet: the names `launchctl getenv` answered with a value.
    /// - helpers: (account id, shown settings.json path) of each account whose settings.json has apiKeyHelper.
    public static func overrides(files: [(path: String, text: String)], launchdSet: Set<String>,
                                 helpers: [(accountId: String, path: String)]) -> [CredentialOverride] {
        var result: [CredentialOverride] = []
        var seen = Set<String>()
        for file in files {
            for name in ShellHookRules.setNames(in: file.text, watched: overridingNames) where seen.insert(name).inserted {
                result.append(CredentialOverride(name: name, source: file.path))
            }
        }
        for name in overridingNames where launchdSet.contains(name) && seen.insert(name).inserted {
            result.append(CredentialOverride(name: name, source: "launchctl"))
        }
        for helper in helpers {
            result.append(CredentialOverride(name: "apiKeyHelper", source: helper.path, accountId: helper.accountId))
        }
        return result
    }

    /// The user's own CLAUDE_CONFIG_DIR when it names the default folder, else nil. The shell files win (in a
    /// terminal they run after launchd's environment): the LAST assignment in read order decides, and nil when
    /// it names another folder or cannot be read without running the shell (`ShellHookRules.literalValue`).
    /// With no assignment in any file, launchd's value counts (`launchdValue`; nil when Keel itself set it, the
    /// Dock setting, or when it is not set).
    public static func defaultConfigDir(files: [(path: String, text: String)], launchdValue: String?,
                                        home: String) -> DefaultConfigDirSetting? {
        var last: (path: String, word: String)? = nil
        for file in files {
            if let word = ShellHookRules.assignedValueWords(of: "CLAUDE_CONFIG_DIR", in: file.text).last {
                last = (file.path, word)
            }
        }
        if let found = last {
            guard let value = ShellHookRules.literalValue(found.word, home: home), !value.isEmpty,
                  isDefaultClaudeFolder(value, home: home) else { return nil }
            return DefaultConfigDirSetting(source: found.path, value: value)
        }
        if let value = launchdValue, !value.isEmpty, isDefaultClaudeFolder(value, home: home) {
            return DefaultConfigDirSetting(source: "launchctl", value: value)
        }
        return nil
    }
}

/// Reads the shell files, asks launchd and looks at each account's settings.json. Runs processes
/// (`launchctl getenv`, 3 s each): call it off the main thread.
public struct AccountEnvironmentScanner {
    private let paths: Paths
    /// `launchctl getenv NAME`, or a test's stand-in.
    private let readLaunchd: (String) -> String?

    /// `getenv` replaces `launchctl getenv NAME` (a test passes its own); nil means the real one. It returns the
    /// variable's value, or nil / "" when it is not set.
    public init(paths: Paths = .standard, getenv: ((String) -> String?)? = nil) {
        self.paths = paths
        self.readLaunchd = getenv ?? AccountEnvironmentScanner.launchctlGetenv
    }

    private static func launchctlGetenv(_ name: String) -> String? {
        let result = Shell.run(executable: LaunchctlEnv.executable, args: ["getenv", name], timeout: 3)
        guard result.ok else { return nil }
        // launchctl ends the value with a line break; only that is taken off (a trailing space is part of it).
        var value = result.stdout
        while value.hasSuffix("\n") { value.removeLast() }
        return value
    }

    /// - keelSetsConfigDir: the Dock setting is on, so launchd's CLAUDE_CONFIG_DIR is Keel's own and is not looked at.
    public func scan(shell: ShellKind, accounts: [Account], keelSetsConfigDir: Bool) -> AccountEnvironmentReport {
        let fm = FileManager.default
        var files: [(path: String, text: String)] = []
        for path in AccountEnvironmentRules.scanFiles(for: shell, home: paths.home, exists: { fm.fileExists(atPath: $0) }) {
            let url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
            guard let data = fm.contents(atPath: url.path), let text = String(data: data, encoding: .utf8) else { continue }
            files.append((displayPath(path), text))
        }
        var launchdSet = Set<String>()
        for name in AccountEnvironmentRules.overridingNames {
            // Only "is there a value" is kept; the value goes out of scope here.
            if let value = readLaunchd(name), !value.isEmpty { launchdSet.insert(name) }
        }
        var helpers: [(accountId: String, path: String)] = []
        var seenFolders = Set<String>()
        for account in accounts {
            let key = ProfileDiscovery.matchKey(account.claudeDir)
            guard seenFolders.insert(key).inserted else { continue }
            let file = account.claudeDir + "/settings.json"
            guard let data = fm.contents(atPath: file), data.count < 4 * 1024 * 1024 else { continue }
            if AccountEnvironmentRules.settingsHasApiKeyHelper(data) { helpers.append((account.id, displayPath(file))) }
        }
        let launchdConfigDir = keelSetsConfigDir ? nil : readLaunchd("CLAUDE_CONFIG_DIR")
        return AccountEnvironmentReport(
            overrides: AccountEnvironmentRules.overrides(files: files, launchdSet: launchdSet, helpers: helpers),
            defaultConfigDir: AccountEnvironmentRules.defaultConfigDir(files: files, launchdValue: launchdConfigDir,
                                                                       home: paths.home))
    }

    private func displayPath(_ path: String) -> String {
        if path.hasPrefix(paths.home + "/") { return "~" + String(path.dropFirst(paths.home.count)) }
        return path
    }
}
