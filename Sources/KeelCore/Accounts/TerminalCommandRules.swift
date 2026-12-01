// TerminalCommandRules.swift
// Layer: KeelCore / Accounts (pure rules).
// "Open terminal as <account>": Keel opens a new window in Terminal or iTerm2 and TYPES one line into
// the new shell. That line exports CLAUDE_CONFIG_DIR and CODEX_HOME for the chosen account (no shell
// file is touched), then clears the screen, or runs one command (`codex login`).
//
// Why typed and not a wrapper like `exec env ... $SHELL -l`: a new login shell reads ~/.zshrc again,
// and with the shell hook connected that would put the ACTIVE account back. A line typed after the
// shell has started wins over the hook, so "open a terminal as Personal" stays Personal while Work is
// active.
//
// Which words a shell understands differs, so the line is built per shell: sh / zsh / bash use
// `export` and `unset`, fish uses `set -gx` and `set -e -g` (never a bare `set -e`: with no global
// variable it would erase the user's own universal one, `set -Ux`, for every fish session; the same
// rule as the active-account fish file).
//
// Limit: the line is typed once, into the FIRST shell of that window. Anything that starts a new
// shell inside it (tmux, a nested `zsh`, `exec zsh`) reads your shell file again and, with the shell
// hook connected, goes back to the ACTIVE account. The window itself is a window, not a tab.
//
// The AppleScript that types the line lives in the App layer (TerminalLauncher); this file only
// decides the text and which app to use.
import Foundation

public enum TerminalCommandRules {

    /// The line to type into a new shell for `account`.
    /// - extra: a command to run after the variables are set (for example "codex login"); nil clears the screen.
    /// - keepDefaultConfigDir: `Config.defaultConfigDirToKeep` (see AccountRules.environment). The same value must be
    ///   passed to the sign-in lines below, so their check matches what this line set.
    public static func setupCommand(account: Account, home: String, shell: ShellKind, extra: String?,
                                    keepDefaultConfigDir: String? = nil) -> String {
        let env = AccountRules.environment(for: account, home: home, keepDefaultConfigDir: keepDefaultConfigDir)
        var parts: [String] = []
        switch shell {
        case .fish:
            if let dir = env.claudeConfigDir {
                parts.append("set -gx CLAUDE_CONFIG_DIR " + ShellHookRules.fishQuote(dir))
            } else {
                parts.append("set -e -g CLAUDE_CONFIG_DIR")
            }
            if let codex = env.codexHome {
                parts.append("set -gx CODEX_HOME " + ShellHookRules.fishQuote(codex))
            } else {
                parts.append("set -e -g CODEX_HOME")
            }
            parts.append("set -gx KEEL_ACCOUNT " + ShellHookRules.fishQuote(env.label))
            parts.append("set -gx \(MigrationRules.legacyAccountVariable) " + ShellHookRules.fishQuote(env.label))
        case .zsh, .bash, .other:
            if let dir = env.claudeConfigDir {
                parts.append("export CLAUDE_CONFIG_DIR=" + ShellHookRules.quote(dir))
            } else {
                parts.append("unset CLAUDE_CONFIG_DIR")
            }
            if let codex = env.codexHome {
                parts.append("export CODEX_HOME=" + ShellHookRules.quote(codex))
            } else {
                parts.append("unset CODEX_HOME")
            }
            parts.append("export KEEL_ACCOUNT=" + ShellHookRules.quote(env.label))
            parts.append("export \(MigrationRules.legacyAccountVariable)=" + ShellHookRules.quote(env.label))
        }
        if let command = extra, !command.isEmpty {
            parts.append(command)
        } else {
            parts.append("clear")
        }
        return parts.joined(separator: "; ")
    }

    /// What "Sign in to Claude" runs after the variables (the `extra` of `setupCommand`): it clears the
    /// screen and prints the account, the LIVE value of CLAUDE_CONFIG_DIR in this shell and the value it
    /// should have. Why: `/login` writes the sign-in into whatever folder the variable names. If the line
    /// was not taken (a terminal profile that runs another shell, a startup file that sets the variable
    /// again), a plain `clear` would hide that and the person would sign in to the work account's folder
    /// by mistake. Every text is single-quoted for the shell; only "$CLAUDE_CONFIG_DIR" is expanded.
    public static func claudeSignInNote(account: Account, home: String, shell: ShellKind,
                                        keepDefaultConfigDir: String? = nil) -> String {
        let env = AccountRules.environment(for: account, home: home, keepDefaultConfigDir: keepDefaultConfigDir)
        let first = "Keel: this terminal is \(env.label). CLAUDE_CONFIG_DIR is now:"
        var expected = "It should be "
        if let dir = env.claudeConfigDir {
            expected += dir + "."
        } else {
            expected += "empty (Claude Code then uses ~/.claude)."
        }
        let last = "If it is, type claude, then /login. If not, close this window and do not sign in here."
        let quote: (String) -> String = { shell == .fish ? ShellHookRules.fishQuote($0) : ShellHookRules.quote($0) }
        return "clear; echo " + quote(first) + " \"$CLAUDE_CONFIG_DIR\"; echo " + quote(expected)
            + "; echo " + quote(last)
    }

    /// What "Sign in to Codex" runs after the variables: `codex login` only when CODEX_HOME in this shell
    /// really is the account's Codex folder (empty for an account paired with ~/.codex), otherwise one line
    /// that says so. Why: `codex login` writes auth.json into whatever folder CODEX_HOME names, so a line
    /// the shell did not take would sign the work account's ~/.codex in to another login. The test and
    /// the `&&` / `||` work the same in sh, zsh, bash and fish 3; the folder is single-quoted for the shell.
    public static func codexLoginCommand(account: Account, home: String, shell: ShellKind) -> String {
        let env = AccountRules.environment(for: account, home: home)
        let quote: (String) -> String = { shell == .fish ? ShellHookRules.fishQuote($0) : ShellHookRules.quote($0) }
        let check: String
        let expected: String
        if let codex = env.codexHome {
            check = "[ \"$CODEX_HOME\" = " + quote(codex) + " ]"
            expected = codex
        } else {
            check = "[ -z \"$CODEX_HOME\" ]"
            expected = "empty"
        }
        let warning = "Keel: CODEX_HOME in this terminal is not \(expected), so codex login did not run. Close this window and try again from Keel."
        return check + " && codex login; " + check + " || echo " + quote(warning)
    }

    /// "Sign in again in <account>" (two folders report the same Claude email): signs this account's folder out
    /// and in again, `claude auth logout; claude auth login`, but only when CLAUDE_CONFIG_DIR in this shell really
    /// is the account's text (unset for the default account, or the user's own kept text), the same guard as
    /// `codexLoginCommand`. Claude Code keeps one sign-in per CLAUDE_CONFIG_DIR, so the logout touches this
    /// account's sign-in only. Otherwise one line says why nothing ran. Works in sh, zsh, bash and fish 3.
    public static func claudeReloginCommand(account: Account, home: String, shell: ShellKind,
                                            keepDefaultConfigDir: String? = nil) -> String {
        let env = AccountRules.environment(for: account, home: home, keepDefaultConfigDir: keepDefaultConfigDir)
        let quote: (String) -> String = { shell == .fish ? ShellHookRules.fishQuote($0) : ShellHookRules.quote($0) }
        let check: String
        let expected: String
        if let dir = env.claudeConfigDir {
            check = "[ \"$CLAUDE_CONFIG_DIR\" = " + quote(dir) + " ]"
            expected = dir
        } else {
            check = "[ -z \"$CLAUDE_CONFIG_DIR\" ]"
            expected = "empty"
        }
        let warning = "Keel: CLAUDE_CONFIG_DIR in this terminal is not \(expected), so Keel did not sign out or in. Close this window and try again from Keel."
        return check + " && claude auth logout; " + check + " && claude auth login; " + check + " || echo " + quote(warning)
    }

    /// Which terminal app opens. An explicit choice wins (iTerm2 falls back to Terminal when it is
    /// not installed). Automatic uses iTerm2 only when more of the running sessions are hosted by
    /// iTerm2 than by Terminal; a tie, or no sessions, means Terminal.
    public static func resolveApp(choice: TerminalChoice, hosts: [String], iterm2Installed: Bool) -> TerminalApp {
        switch choice {
        case .terminal:
            return .terminal
        case .iterm2:
            return iterm2Installed ? .iterm2 : .terminal
        case .automatic:
            guard iterm2Installed else { return .terminal }
            let iterm = hosts.filter { $0 == "iTerm2" }.count
            let terminal = hosts.filter { $0 == "Terminal" }.count
            return iterm > terminal ? .iterm2 : .terminal
        }
    }
}
