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
// Signing in. `claude auth login`, `/login` and `codex login` write the sign-in into whatever folder the variable
// names, so every sign-in line first checks, in the new shell, that the variable really is the account's text (unset
// for the default account) and runs nothing otherwise. A terminal the user opened by hand runs as whatever account its
// shell set, so the copy never tells anyone to sign in there. The browser decides WHICH Claude (or ChatGPT) account
// signs in: an existing claude.ai session is reused and `--email` only pre-fills the form (anthropics/claude-code#87922),
// so every sign-in line says so first. For a terminal app Keel cannot drive (or a refused Automation prompt), the
// `copyable...` one-liners carry the same folder on the command itself.
//
// Which words a shell understands differs, so the line is built per shell: sh / zsh / bash use
// `export` and `unset`, fish uses `set -gx` and `set -e -g` (never a bare `set -e`: with no global
// variable it would erase the user's own universal one, `set -Ux`, for every fish session). The words
// are the same lines as the active-account files (`AccountEnvironment.shellLines`), joined with "; ".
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
    /// - login: who is signed in to this account's folder, for the line the new window prints (`TerminalLoginNote`).
    /// - tabTitles: "Show the account in terminal tab titles" is on: `export CLAUDE_CODE_DISABLE_TERMINAL_TITLE=1`
    ///   (fish: `set -gx`) right after the folder variables, so Claude Code's own title does not take turns with the
    ///   one keel-hook.sh asks for (TabTitleRules).
    /// - checkScript: the path of the installed `TerminalCheckScript`. The window then runs it for the lines about
    ///   itself, which keeps the typed line short (a shell still starting keeps at most 1,024 typed bytes). nil types
    ///   the checks in full (`accountCheckLines`).
    public static func setupCommand(account: Account, home: String, shell: ShellKind, extra: String?,
                                    keepDefaultConfigDir: String? = nil,
                                    login: TerminalLoginNote = TerminalLoginNote(),
                                    tabTitles: Bool = false, checkScript: String? = nil) -> String {
        let env = AccountRules.environment(for: account, home: home, keepDefaultConfigDir: keepDefaultConfigDir)
        // The same lines as the active-account files (sh syntax for zsh, bash and any other shell).
        var parts = env.shellLines(fish: shell == .fish)
        if tabTitles {
            parts.insert(TabTitleRules.disableLine(fish: shell == .fish), at: min(env.folderVariables.count, parts.count))
        }
        if let command = extra, !command.isEmpty {
            parts.append(command)
        } else {
            parts.append("clear")
            if let script = checkScript {
                parts.append(contentsOf: scriptCheckLines(script: script, env: env, home: home, shell: shell, login: login))
            } else {
                parts.append(contentsOf: accountCheckLines(env: env, shell: shell, login: login))
            }
        }
        return parts.joined(separator: "; ")
    }

    /// The last lines of a plain "Open terminal as <account>". The first says which account this terminal now uses,
    /// the folder Claude Code reads and, when Keel knows it, who is signed in there ("signed in as me@x.com", and that
    /// another account is signed in to the same login). Then, by name only (never a value), anything in this shell that
    /// would still pick another account: a credential variable (`AccountEnvironmentRules.overridingNames`), a `claude`
    /// alias or function, or a `claude` script on the PATH, that mentions CLAUDE_CONFIG_DIR or a credential. The last
    /// lines check CLAUDE_CONFIG_DIR and CODEX_HOME and say plainly when either is not the account's value, instead of
    /// leaving a terminal that silently runs another account. The last command ends with status 0 when all is well.
    static func accountCheckLines(env: AccountEnvironment, shell: ShellKind,
                                  login: TerminalLoginNote = TerminalLoginNote()) -> [String] {
        let quote = quoter(shell)
        let (check, expected) = variableCheck("CLAUDE_CONFIG_DIR", value: env.claudeConfigDir, quote: quote)
        let (codexCheck, codexExpected) = variableCheck("CODEX_HOME", value: env.codexHome, quote: quote)
        let folder = env.claudeConfigDir ?? "~/.claude"
        var ok = "Keel: this terminal uses \(env.label). Claude Code here reads \(folder)"
        if let email = login.email, !email.isEmpty {
            ok += ", signed in as \(email)."
        } else {
            ok += "."
        }
        if !login.sharedWith.isEmpty {
            ok += " " + namesList(login.sharedWith)
                + (login.sharedWith.count == 1 ? " is" : " are") + " signed in to the same Claude login."
        }
        let wrong = "Keel: CLAUDE_CONFIG_DIR in this terminal is not \(expected), so claude here would not use "
            + "\(env.label). Something in your shell setup changed it; close this window and try again from Keel."
        let codexWrong = "Keel: CODEX_HOME in this terminal is not \(codexExpected), so codex here would not use "
            + "\(env.label)."
        var lines = [check + " && echo " + quote(ok)]
        for name in AccountEnvironmentRules.overridingNames {
            let text = "Keel: \(name) is set in this terminal, so Claude Code uses it instead of \(env.label)'s sign-in."
            lines.append("[ -n \"$" + name + "\" ] && echo " + quote(text))
        }
        if shell != .fish {
            lines.append(contentsOf: wrapperCheckLines(label: env.label, quote: quote))
        }
        lines.append(codexCheck + " || echo " + quote(codexWrong))
        lines.append(check + " || echo " + quote(wrong))
        return lines
    }

    /// The short form of `accountCheckLines`: run the installed `TerminalCheckScript` with the account's values, then
    /// (zsh and bash) the alias-or-function check, which only the shell itself can answer.
    static func scriptCheckLines(script: String, env: AccountEnvironment, home: String, shell: ShellKind,
                                 login: TerminalLoginNote) -> [String] {
        let quote = quoter(shell)
        var folder = env.claudeConfigDir ?? "~/.claude"
        if folder.hasPrefix(home + "/") { folder = "~" + folder.dropFirst(home.count) }
        var shared = ""
        if !login.sharedWith.isEmpty {
            shared = namesList(login.sharedWith) + (login.sharedWith.count == 1 ? " is" : " are")
                + " signed in to the same Claude login."
        }
        let args = [env.label, env.claudeConfigDir ?? "", env.codexHome ?? "", folder, login.email ?? "", shared]
        var lines = ["sh " + quote(script) + " " + args.map(quote).joined(separator: " ")]
        if shell != .fish {
            let wrapper = "Keel: in your shell, claude is an alias or function that picks its own account, so it may "
                + "not use \(env.label). Type command claude to skip it."
            lines.append("case \"$( { alias claude; declare -f claude; } 2>/dev/null )\" in "
                + "*CLAUDE_CONFIG_DIR*|*CLAUDE_CODE_OAUTH_TOKEN*|*ANTHROPIC_API_KEY*) echo " + quote(wrapper) + ";; esac")
        }
        return lines
    }

    /// "Work", "Work and Home", "Work, Home and Lab".
    static func namesList(_ names: [String]) -> String {
        guard names.count > 1, let last = names.last else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + last
    }

    /// zsh and bash only: says when `claude` in this shell is an alias or function, or a shell script on the PATH, that
    /// sets CLAUDE_CONFIG_DIR or a credential itself (`claude` would then not use the account Keel set). A plain alias
    /// that only adds flags stays quiet. A shell script is told apart from Claude Code's own program by its first line
    /// (`#!` naming a shell), so the native program and npm's `cli.js` (`#!/usr/bin/env node`) are never searched.
    static func wrapperCheckLines(label: String, quote: (String) -> String) -> [String] {
        let pattern = "*CLAUDE_CONFIG_DIR*|*CLAUDE_CODE_OAUTH_TOKEN*|*ANTHROPIC_API_KEY*"
        let wrapper = "Keel: in your shell, claude is an alias or function that picks its own account, so it may not "
            + "use \(label). Type command claude to skip it."
        let script = "Keel: the claude command on your PATH is a script that sets CLAUDE_CONFIG_DIR itself, so it may "
            + "not use \(label)."
        return [
            "case \"$( { alias claude; declare -f claude; } 2>/dev/null )\" in " + pattern + ") echo "
                + quote(wrapper) + ";; esac",
            "_keel_p=\"$(command -v claude 2>/dev/null)\"",
            "case \"$_keel_p\" in /*) head -n 1 \"$_keel_p\" 2>/dev/null | grep -q '^#!.*sh' && grep -q "
                + "CLAUDE_CONFIG_DIR \"$_keel_p\" 2>/dev/null && echo " + quote(script) + ";; esac",
            "unset _keel_p",
        ]
    }

    /// The check a sign-in line runs before anything else: CLAUDE_CONFIG_DIR (or CODEX_HOME) in this shell is exactly
    /// `value`, or empty when `value` is nil. `[ ... ]` and `&&` / `||` work the same in sh, zsh, bash and fish 3; the
    /// value is single-quoted for the shell. `expected` is what the warning names.
    private static func variableCheck(_ name: String, value: String?,
                                      quote: (String) -> String) -> (check: String, expected: String) {
        guard let value = value else { return ("[ -z \"$" + name + "\" ]", "empty") }
        return ("[ \"$" + name + "\" = " + quote(value) + " ]", value)
    }

    /// Single quotes for the shell: fish escapes \ and ' inside them, sh-family shells cannot.
    private static func quoter(_ shell: ShellKind) -> (String) -> String {
        return { (text: String) -> String in
            shell == .fish ? ShellHookRules.fishQuote(text) : ShellHookRules.quote(text)
        }
    }

    /// The first line of every Claude sign-in terminal: the browser decides which Claude account signs in.
    static func claudeBrowserIntro(label: String) -> String {
        "Keel: signing in \(label). Your browser decides which Claude account signs in. If it is signed in to another"
            + " account, sign out of claude.ai there first, or open the sign-in page in a private window."
    }

    /// What "Sign in to Claude" runs after the variables (the `extra` of `setupCommand`): clears the screen, then,
    /// only when CLAUDE_CONFIG_DIR in this shell really is the account's text (unset for the default account), says
    /// which account signs in and that the browser picks the login, prints `notes` (a credential variable that would
    /// win over this sign-in, names only), and starts the sign-in. Otherwise one line says why nothing ran: a line the
    /// shell did not take (a profile that runs another shell, a startup file that sets the variable again) must not
    /// sign the wrong folder in.
    /// - authLogin: `claude auth login` (`ClaudeLoginRules.prefersAuthLogin`); false runs `claude`, whose first-run
    ///   setup signs in (Claude Code older than 2.1.290 shows its login prompt in setup anyway).
    public static func claudeLoginCommand(account: Account, home: String, shell: ShellKind,
                                          keepDefaultConfigDir: String? = nil, authLogin: Bool = true,
                                          notes: [String] = []) -> String {
        let env = AccountRules.environment(for: account, home: home, keepDefaultConfigDir: keepDefaultConfigDir)
        let quote = quoter(shell)
        let (check, expected) = variableCheck("CLAUDE_CONFIG_DIR", value: env.claudeConfigDir, quote: quote)
        var parts = ["clear"]
        for line in [claudeBrowserIntro(label: env.label)] + notes {
            parts.append(check + " && echo " + quote(line))
        }
        if authLogin {
            let done = "Keel: \(env.label) is signed in. You can close this window."
            // `command claude`: a `claude` alias or function of the person's (extra flags, another folder) must not
            // change what Keel runs.
            parts.append(check + " && command claude auth login && echo " + quote(done))
        } else {
            parts.append(check + " && command claude")
        }
        let warning = "Keel: CLAUDE_CONFIG_DIR in this terminal is not \(expected), so Keel did not start the sign-in. Close this window and try again from Keel."
        parts.append(check + " || echo " + quote(warning))
        return parts.joined(separator: "; ")
    }

    /// What "Sign in to Codex" runs after the variables: says that the browser picks the ChatGPT account, then
    /// `codex login`, only when CODEX_HOME in this shell really is the account's Codex folder (empty for an account
    /// paired with ~/.codex), otherwise one line that says so. Why: `codex login` writes auth.json into whatever folder
    /// CODEX_HOME names, so a line the shell did not take would sign the work account's ~/.codex in to another login.
    public static func codexLoginCommand(account: Account, home: String, shell: ShellKind) -> String {
        let env = AccountRules.environment(for: account, home: home)
        let quote = quoter(shell)
        let (check, expected) = variableCheck("CODEX_HOME", value: env.codexHome, quote: quote)
        let intro = "Keel: signing in \(env.label) to Codex. Your browser decides which ChatGPT account signs in. If it is"
            + " signed in to another account, sign out there first, or open the sign-in page in a private window."
        let warning = "Keel: CODEX_HOME in this terminal is not \(expected), so codex login did not run. Close this window and try again from Keel."
        return check + " && echo " + quote(intro) + "; " + check + " && codex login; " + check + " || echo " + quote(warning)
    }

    /// "Sign in again in <account>" (two folders report the same Claude email): signs this account's folder out
    /// and in again, `claude auth logout; claude auth login`, but only when CLAUDE_CONFIG_DIR in this shell really
    /// is the account's text (unset for the default account, or the user's own kept text), the same guard as
    /// `claudeLoginCommand`. Claude Code keeps one sign-in per CLAUDE_CONFIG_DIR, so the logout touches this
    /// account's sign-in only. The browser line comes first: the same browser session would sign the same account in
    /// again. Otherwise one line says why nothing ran. Works in sh, zsh, bash and fish 3.
    public static func claudeReloginCommand(account: Account, home: String, shell: ShellKind,
                                            keepDefaultConfigDir: String? = nil) -> String {
        let env = AccountRules.environment(for: account, home: home, keepDefaultConfigDir: keepDefaultConfigDir)
        let quote = quoter(shell)
        let (check, expected) = variableCheck("CLAUDE_CONFIG_DIR", value: env.claudeConfigDir, quote: quote)
        let warning = "Keel: CLAUDE_CONFIG_DIR in this terminal is not \(expected), so Keel did not sign out or in. Close this window and try again from Keel."
        return check + " && echo " + quote(claudeBrowserIntro(label: env.label)) + "; "
            + check + " && command claude auth logout; " + check + " && command claude auth login; " + check
            + " || echo " + quote(warning)
    }

    // MARK: - Commands to copy (any terminal app)

    /// "Copy sign-in command": one line that signs this account's folder in from any terminal, whatever account that
    /// terminal runs as, because the folder is set on the command itself. zsh and bash:
    /// `CLAUDE_CONFIG_DIR='/Users/y/.claude-work' claude auth login`, or `(unset CLAUDE_CONFIG_DIR; claude auth login)`
    /// for the default account (a subshell, so the terminal keeps its own value). fish: `env CLAUDE_CONFIG_DIR='...'
    /// claude auth login` / `env -u CLAUDE_CONFIG_DIR claude auth login` (works before fish 3.1 too).
    /// - authLogin: as in `claudeLoginCommand`; false gives `claude`.
    public static func copyableClaudeLogin(account: Account, home: String, shell: ShellKind,
                                           keepDefaultConfigDir: String? = nil, authLogin: Bool = true) -> String {
        let env = AccountRules.environment(for: account, home: home, keepDefaultConfigDir: keepDefaultConfigDir)
        return copyable(name: "CLAUDE_CONFIG_DIR", value: env.claudeConfigDir,
                        command: authLogin ? "claude auth login" : "claude", shell: shell)
    }

    /// The same for Codex: `CODEX_HOME='/Users/y/.codex-work' codex login`, or without CODEX_HOME for an account on
    /// ~/.codex.
    public static func copyableCodexLogin(account: Account, home: String, shell: ShellKind) -> String {
        let env = AccountRules.environment(for: account, home: home)
        return copyable(name: "CODEX_HOME", value: env.codexHome, command: "codex login", shell: shell)
    }

    private static func copyable(name: String, value: String?, command: String, shell: ShellKind) -> String {
        if shell == .zsh || shell == .bash {
            // The plain prefix form also works when `claude` is an alias (older local installs).
            guard let value = value else { return "(unset " + name + "; " + command + ")" }
            return name + "=" + ShellHookRules.quote(value) + " " + command
        }
        // fish (any version) and any other shell: `env` sets or removes the variable for this one command.
        guard let value = value else { return "env -u " + name + " " + command }
        return "env " + name + "=" + quoter(shell)(value) + " " + command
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

/// Who is signed in to the folder a new "Open terminal as" window uses, for the line it prints. Plain values Keel
/// already shows in Settings: the email from the folder's `.claude.json` or `claude auth status`, never a token.
public struct TerminalLoginNote: Equatable {
    /// The Claude login's email, nil when Keel does not know it.
    public var email: String?
    /// The other accounts signed in to the same login (`AccountRules.sharedLoginGroups`), by name.
    public var sharedWith: [String]

    public init(email: String? = nil, sharedWith: [String] = []) {
        self.email = email
        self.sharedWith = sharedWith
    }
}
