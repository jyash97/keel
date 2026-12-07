// UserCodexHome.swift
// Layer: KeelCore / Accounts (pure rules, plus one small service that reads the shell files and asks launchd).
// Some people keep Codex in a folder of their own: `export CODEX_HOME=~/.config/codex` in ~/.zshrc. Keel's default
// account clears CODEX_HOME when it has no Codex folder or has ~/.codex (AccountRules.environment), and Keel's line
// runs last in a new terminal, so Codex would start in ~/.codex there: signed out, with the guard in the wrong
// hooks.json and the limits read from the wrong folder. So at first launch and when the shell hook is turned on, the
// default account is paired with the user's own folder. AccountRules.environment then EXPORTS that folder for the
// default account instead of clearing the variable: a CODEX_HOME the user set is never unset by Keel.
//
// Claude Code needs the exact text of CLAUDE_CONFIG_DIR (its Keychain entry is named after it, see
// Config.defaultAccountKeepsConfigDir). Codex canonicalizes CODEX_HOME and names its sign-in after the canonical
// folder, so for Codex the folder is what counts: the account keeps the absolute path the user's line gives.
//
// What this never does: change a shell file, unset anything, or pair the default account with a folder that does not
// exist (Codex refuses one), that another account already uses, or when the user already gave the default account a
// Codex folder of their choice. A value Keel cannot read without running the shell ($OTHER, a command) is left alone.
import Foundation

/// The user's own CODEX_HOME, as their shell file or launchd sets it.
public struct UserCodexHomeSetting: Equatable {
    /// "~/.zshrc" or "launchctl".
    public var source: String
    /// The absolute folder the variable holds ("$HOME" and a leading "~" already expanded).
    public var value: String

    public init(source: String, value: String) {
        self.source = source
        self.value = value
    }
}

public enum UserCodexHomeRules {

    /// The user's own CODEX_HOME, or nil. The shell files win (in a terminal they run after launchd's environment): the
    /// LAST assignment in read order decides, and nil when it cannot be read without running the shell
    /// (`ShellHookRules.literalValue`). With no assignment in any file, launchd's value counts (`launchdValue`: pass nil
    /// when Keel sets CODEX_HOME there itself, the Dock setting). nil too for an empty or relative value, and for the
    /// default folder (`defaultCodexHome`): there is nothing to keep, clearing the variable gives the same folder.
    /// Lines inside Keel's own block are never read (`ShellHookRules.assignedValueWords`).
    public static func find(files: [(path: String, text: String)], launchdValue: String?, home: String,
                            defaultCodexHome: String) -> UserCodexHomeSetting? {
        var last: (path: String, word: String)? = nil
        for file in files {
            if let word = ShellHookRules.assignedValueWords(of: "CODEX_HOME", in: file.text).last {
                last = (file.path, word)
            }
        }
        var found: UserCodexHomeSetting? = nil
        if let assigned = last {
            guard let value = ShellHookRules.literalValue(assigned.word, home: home) else { return nil }
            found = UserCodexHomeSetting(source: assigned.path, value: value)
        } else if let value = launchdValue {
            found = UserCodexHomeSetting(source: "launchctl", value: value)
        }
        guard var setting = found else { return nil }
        setting.value = ProfileDiscovery.normalize(setting.value)
        guard setting.value.hasPrefix("/"),
              ProfileDiscovery.matchKey(setting.value) != ProfileDiscovery.matchKey(defaultCodexHome) else { return nil }
        return setting
    }

    /// The accounts with the default account paired with the user's own CODEX_HOME (`userCodexHome`), or nil when
    /// nothing changes: no such value, no default account, the folder does not exist (`folderExists`), the default
    /// account already uses it, another account uses it (it is that account's Codex sign-in), or the default account
    /// already has a Codex folder other than `defaultCodexHome` (a choice the user made in Settings stays).
    public static func pairingDefault(accounts: [Account], userCodexHome: String?, defaultCodexHome: String,
                                      folderExists: (String) -> Bool) -> [Account]? {
        guard let raw = userCodexHome else { return nil }
        let wanted = ProfileDiscovery.normalize(raw)
        guard wanted.hasPrefix("/"), folderExists(wanted),
              let index = accounts.firstIndex(where: { $0.isDefault }) else { return nil }
        let wantedKey = AccountRules.codexMatchKey(wanted)
        let current = AccountRules.codexFolder(of: accounts[index], defaultCodexHome: defaultCodexHome)
        let currentKey = AccountRules.codexMatchKey(current)
        guard currentKey != wantedKey, currentKey == AccountRules.codexMatchKey(defaultCodexHome) else { return nil }
        let usedElsewhere = accounts.contains { account in
            !account.isDefault && account.codexHome != nil
                && AccountRules.codexMatchKey(AccountRules.codexFolder(of: account, defaultCodexHome: defaultCodexHome))
                    == wantedKey
        }
        if usedElsewhere { return nil }
        var result = accounts
        result[index].codexHome = wanted
        return result
    }

    /// The line on the shell hook's confirm card when the default account keeps the user's own CODEX_HOME.
    /// - source: where the line is ("~/.zshrc", "launchctl"); value: the folder as the screen shows it.
    public static func keptDetail(source: String, value: String, defaultName: String) -> String {
        "\(source) sets CODEX_HOME to \(value). \(defaultName) keeps that Codex folder, so new terminals of"
            + " \(defaultName) still use it and its sign-in."
    }
}

/// Reads the shell files a new terminal reads and asks launchd, for the user's own CODEX_HOME. Runs a process
/// (`launchctl getenv CODEX_HOME`, 3 s at most): call it off the main thread. Reads only; changes nothing.
public struct UserCodexHomeScanner {
    private let paths: Paths
    /// `launchctl getenv CODEX_HOME`, or a test's stand-in.
    private let readLaunchd: () -> String?

    /// `getenv` replaces `launchctl getenv CODEX_HOME` (a test passes its own); nil means the real one.
    public init(paths: Paths = .standard, getenv: (() -> String?)? = nil) {
        self.paths = paths
        self.readLaunchd = getenv ?? UserCodexHomeScanner.launchctlGetenv
    }

    private static func launchctlGetenv() -> String? {
        let result = Shell.run(executable: LaunchctlEnv.executable, args: ["getenv", "CODEX_HOME"], timeout: 3)
        guard result.ok else { return nil }
        var value = result.stdout
        while value.hasSuffix("\n") { value.removeLast() }
        return value.isEmpty ? nil : value
    }

    /// - keelSetsEnvironment: the Dock setting is on, so launchd's CODEX_HOME is Keel's own and is not looked at.
    public func find(shell: ShellKind, keelSetsEnvironment: Bool) -> UserCodexHomeSetting? {
        let fm = FileManager.default
        var files: [(path: String, text: String)] = []
        for path in AccountEnvironmentRules.scanFiles(for: shell, home: paths.home, exists: { fm.fileExists(atPath: $0) }) {
            let url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
            // UserFileGuard.read: one bounded read that refuses a pipe or a huge file instead of waiting on it.
            guard case .file(let data, _) = UserFileGuard.read(url.path),
                  let text = String(data: data, encoding: .utf8) else { continue }
            files.append((displayPath(path), text))
        }
        let launchd = keelSetsEnvironment ? nil : readLaunchd()
        return UserCodexHomeRules.find(files: files, launchdValue: launchd, home: paths.home,
                                       defaultCodexHome: paths.defaultCodexDir)
    }

    private func displayPath(_ path: String) -> String {
        if path.hasPrefix(paths.home + "/") { return "~" + String(path.dropFirst(paths.home.count)) }
        return path
    }
}
