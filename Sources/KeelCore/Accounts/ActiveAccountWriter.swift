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
// AccountRules.environment.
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
    public static func shContent(for account: Account, home: String, keepDefaultConfigDir: String? = nil) -> String {
        let env = AccountRules.environment(for: account, home: home, keepDefaultConfigDir: keepDefaultConfigDir)
        var lines = shHeader
        if let dir = env.claudeConfigDir {
            lines.append("export CLAUDE_CONFIG_DIR=" + ShellHookRules.quote(dir))
        } else {
            lines.append("unset CLAUDE_CONFIG_DIR")
        }
        if let codex = env.codexHome {
            lines.append("export CODEX_HOME=" + ShellHookRules.quote(codex))
        } else {
            lines.append("unset CODEX_HOME")
        }
        lines.append("export KEEL_ACCOUNT=" + ShellHookRules.quote(env.label))
        lines.append("export \(MigrationRules.legacyAccountVariable)=" + ShellHookRules.quote(env.label))
        return lines.joined(separator: "\n") + "\n"
    }

    /// The fish file for an account. A variable is cleared with `set -e -g`, never a bare `set -e`:
    /// without a scope fish erases the variable from the smallest scope that has it, and when the
    /// user keeps their own universal variable (`set -Ux CODEX_HOME ...`) and no global one exists,
    /// that is the universal one, deleted for every fish session for good. `-g` only clears what
    /// this shell inherited; a universal variable of the user's is left alone (and then wins, like
    /// a line in config.fish).
    public static func fishContent(for account: Account, home: String, keepDefaultConfigDir: String? = nil) -> String {
        let env = AccountRules.environment(for: account, home: home, keepDefaultConfigDir: keepDefaultConfigDir)
        var lines = shHeader
        if let dir = env.claudeConfigDir {
            lines.append("set -gx CLAUDE_CONFIG_DIR " + ShellHookRules.fishQuote(dir))
        } else {
            lines.append("set -e -g CLAUDE_CONFIG_DIR")
        }
        if let codex = env.codexHome {
            lines.append("set -gx CODEX_HOME " + ShellHookRules.fishQuote(codex))
        } else {
            lines.append("set -e -g CODEX_HOME")
        }
        lines.append("set -gx KEEL_ACCOUNT " + ShellHookRules.fishQuote(env.label))
        lines.append("set -gx \(MigrationRules.legacyAccountVariable) " + ShellHookRules.fishQuote(env.label))
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: - Writing

    /// Rewrites both files for `account`. Throws AccountError.writeFailed when a file cannot be written.
    public func write(_ account: Account, keepDefaultConfigDir: String? = nil) throws {
        do {
            try paths.ensureSupportDirs()
        } catch {
            throw AccountError.writeFailed(error.localizedDescription)
        }
        try writeFile(ActiveAccountWriter.shContent(for: account, home: paths.home, keepDefaultConfigDir: keepDefaultConfigDir),
                      to: paths.activeAccountShFile)
        try writeFile(ActiveAccountWriter.fishContent(for: account, home: paths.home, keepDefaultConfigDir: keepDefaultConfigDir),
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
