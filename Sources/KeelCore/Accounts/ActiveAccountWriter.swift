// ActiveAccountWriter.swift
// Layer: KeelCore / Accounts (the pure text of the two files, plus the small write around it).
// The "active-account files" are how a switch reaches new terminals:
//
//   ~/Library/Application Support/Keel/active-account.sh      (sh, zsh, bash: `export` / `unset`)
//   ~/Library/Application Support/Keel/active-account.fish    (fish: `set -gx` / `set -e -g`)
//
// The shell hook (ShellHookRules) makes every new terminal read the file. It holds folder names and
// the account's name, never a secret, and is written with mode 0600, atomically (a new terminal
// never sees half a file). Every value is single-quoted with the quote rules from ShellHookRules, so
// a folder with a space or a ' in its name is safe.
//
// Example for the account "Work" (a default account would say `unset CLAUDE_CONFIG_DIR`):
//
//     export CLAUDE_CONFIG_DIR='/Users/y/.claude-work'
//     export CODEX_HOME='/Users/y/.codex-work'
//     export KEEL_ACCOUNT='Work'
//     export TEND_ACCOUNT='Work'      (the name before v0.9.0, so a prompt theme that reads it keeps working)
//
// With "keep my CLAUDE_CONFIG_DIR" (Config.defaultAccountKeepsConfigDir) the default account exports the
// user's own text (`export CLAUDE_CONFIG_DIR='/Users/y/.claude'`) instead of unsetting it: see
// AccountRules.environment. A user's own CODEX_HOME is kept by pairing the default account with that folder
// (UserCodexHome.swift), so the default account then says `export CODEX_HOME='/Users/y/.config/codex'`.
//
// With "Show the account in terminal tab titles" on (TabTitleRules), both files end with the tab title lines:
// `export CLAUDE_CODE_DISABLE_TERMINAL_TITLE=1` and a prompt function for interactive shells. They are never part of
// `launchctl` (LaunchctlEnv uses `folderVariables` only). With the setting off the files are exactly as above.
import Foundation

public struct ActiveAccountWriter {
    private let paths: Paths

    public init(paths: Paths = .standard) {
        self.paths = paths
    }

    // MARK: - The text (pure)

    private static let shHeader = [
        "# Written by Keel. It is rewritten every time you switch accounts, so edits here are lost.",
        "# It holds folder names only: no login, no token."
    ]

    /// The sh / zsh / bash file for an account.
    /// - keepDefaultConfigDir: `Config.defaultConfigDirToKeep` (see AccountRules.environment).
    /// - tabTitlesMap: "Show the account in terminal tab titles" is on: the path of its folder list
    ///   (`Paths.tabTitlesFile`), and the title lines (`TabTitleRules.shellLines`) end the file. nil (the setting is
    ///   off) gives exactly the file Keel wrote before that setting existed.
    public static func shContent(for account: Account, home: String, keepDefaultConfigDir: String? = nil,
                                 tabTitlesMap: String? = nil) -> String {
        let env = AccountRules.environment(for: account, home: home, keepDefaultConfigDir: keepDefaultConfigDir)
        var lines = shHeader + env.shellLines(fish: false)
        if let map = tabTitlesMap { lines += TabTitleRules.shellLines(fish: false, mapPath: map) }
        return lines.joined(separator: "\n") + "\n"
    }

    /// The fish file for an account (see `AccountEnvironment.shellLines` for why a variable is cleared with
    /// `set -e -g`, never a bare `set -e`). `tabTitlesMap` as in `shContent`.
    public static func fishContent(for account: Account, home: String, keepDefaultConfigDir: String? = nil,
                                   tabTitlesMap: String? = nil) -> String {
        let env = AccountRules.environment(for: account, home: home, keepDefaultConfigDir: keepDefaultConfigDir)
        var lines = shHeader + env.shellLines(fish: true)
        if let map = tabTitlesMap { lines += TabTitleRules.shellLines(fish: true, mapPath: map) }
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: - Writing

    /// Rewrites both files for `account`. Throws AccountError.writeFailed when a file cannot be written.
    /// The tab title lines are added while the folder list of "Show the account in terminal tab titles" exists
    /// (`Paths.tabTitlesFile`, written only while that setting is on: AppModel+TabTitles), so every caller of a switch
    /// or a rewrite follows the setting without knowing about it.
    public func write(_ account: Account, keepDefaultConfigDir: String? = nil) throws {
        do {
            try paths.ensureSupportDirs()
        } catch {
            throw AccountError.writeFailed(error.localizedDescription)
        }
        let map: String? = FileManager.default.fileExists(atPath: paths.tabTitlesFile) ? paths.tabTitlesFile : nil
        try writeFile(ActiveAccountWriter.shContent(for: account, home: paths.home, keepDefaultConfigDir: keepDefaultConfigDir,
                                                    tabTitlesMap: map),
                      to: paths.activeAccountShFile)
        try writeFile(ActiveAccountWriter.fishContent(for: account, home: paths.home, keepDefaultConfigDir: keepDefaultConfigDir,
                                                      tabTitlesMap: map),
                      to: paths.activeAccountFishFile)
    }

    private func writeFile(_ text: String, to path: String) throws {
        do {
            try text.write(toFile: path, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
        } catch {
            throw AccountError.writeFailed(error.localizedDescription)
        }
    }
}

// MARK: - The variables, as shell lines

extension AccountEnvironment {
    /// The folder variables in the order every file, typed line and `launchctl` call writes them. nil means
    /// "unset it". A third tool's folder variable is one more entry here.
    var folderVariables: [(name: String, value: String?)] {
        [("CLAUDE_CONFIG_DIR", claudeConfigDir), ("CODEX_HOME", codexHome)]
    }

    /// The lines that give a shell this environment, used by the active-account files and "Open terminal":
    /// each folder variable (`export` / `unset` for sh, zsh and bash; `set -gx` / `set -e -g` for fish), then the
    /// account's name as KEEL_ACCOUNT and as TEND_ACCOUNT (the name before v0.9.0, for prompt themes that read it).
    /// Every value is single-quoted. fish clears with `set -e -g`, never a bare `set -e`: without a scope fish
    /// erases the variable from the smallest scope that has it, and when the user keeps their own universal
    /// variable (`set -Ux CODEX_HOME ...`) and no global one exists, that is the universal one, deleted for every
    /// fish session for good. `-g` only clears what this shell inherited; a universal variable of the user's is
    /// left alone (and then wins, like a line in config.fish).
    func shellLines(fish: Bool) -> [String] {
        var lines: [String] = []
        for variable in folderVariables {
            if let value = variable.value {
                lines.append(fish ? "set -gx \(variable.name) " + ShellHookRules.fishQuote(value)
                                  : "export \(variable.name)=" + ShellHookRules.quote(value))
            } else {
                lines.append(fish ? "set -e -g \(variable.name)" : "unset \(variable.name)")
            }
        }
        for name in ["KEEL_ACCOUNT", MigrationRules.legacyAccountVariable] {
            lines.append(fish ? "set -gx \(name) " + ShellHookRules.fishQuote(label)
                              : "export \(name)=" + ShellHookRules.quote(label))
        }
        return lines
    }
}
