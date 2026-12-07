# Flow: Accounts

```
 launch   AppModel.start -> startAccounts
            first launch: ProfileDiscovery -> AccountDiscovery.migrate -> the Default account only (others: Found on this Mac)
            every launch: ActiveAccountWriter.write (+ LaunchctlEnv when the Dock setting is on)
 switch   AccountPill / AccountDropdown / menu bar submenu / Settings -> AccountsViewModel
            -> AppModel.switchAccount: activeAccountId changes at once (config.json), menu bar order too
              |
              v  accountQueue (serial)
            ActiveAccountWriter: active-account.sh and .fish (0600, atomic)
              |  if the files cannot be written, the previous account's files are written again on the
              |  same queue, the pill goes back and the toast says which account new terminals use
              |  (or "may use" the new one when that write fails too); Settings shows why
            LaunchctlEnv: launchctl setenv / unsetenv  (only when "Apps opened from the Dock follow" is on);
              |  if only this fails the switch stays and the toast says the Dock apps were not updated
              v  main
            toast; the "Restart VS Code" card for running editors (panel open, and the Dock setting
            is on or the current shell follows the hook); a switch from the menu bar with the panel
            closed goes out as a notification instead (labels only)
 terminals  new ones follow through the shell hook (opt in, ShellHookInstaller sources active-account.sh);
            "follows" is about the current shell (its files, or a line the user added by hand)
            "Open terminal as": TerminalCommandRules builds the line, PlatformActions.openTerminal types it
 details    launch, and while the panel is open at most every 5 s: AccountIdentityReader (email from
            .claude.json, a stat each) and the hook state, on accountQueue;
            CodexLoginChecker (codex login status, at most 1 per minute while open) on accountCheckQueue,
            so a slow codex never delays a switch -> accountIdentities, codexStates, shellHookFollows
            ClaudeLoginChecker (claude auth status --json, each account at most every 10 min and when its row
            opens, only where .claude.json exists; claude --version once) on accountCheckQueue -> claudeAuthStates
            AccountEnvironmentScanner (shell files, launchctl getenv, apiKeyHelper; panel open, at most 1 per
            minute) on accountCheckQueue -> accountEnvironment (one note; the hook card's "keep it" warning)
 shared     identities -> AccountRules.sharedLoginGroups -> workSharedClaudeGroups (work queue) ->
            SessionLimitRules.expandingSharedLogins: a limit pause holds every guarded folder of one login
            Settings > Accounts: AccountsViewModel.sharedLoginWarnings (AccountRules.sharedLoginWarning) ->
            warning card -> "Sign in again in <account>" -> openTerminal(forAccount:signInAgain:) ->
            TerminalCommandRules.claudeReloginCommand (logout and login in that folder only, and only when the
            shell's CLAUDE_CONFIG_DIR really is the account's; otherwise one line says why nothing ran)
 overrides  accountEnvironment.overrides -> AccountsViewModel.overrideNote: a variable such as ANTHROPIC_API_KEY,
            or an apiKeyHelper, makes every account use one sign-in (names only, never values)
```

Accounts live in `Config.accounts` (tolerant decode: a broken entry is dropped alone). Keel never reads the Keychain, a token or `auth.json`; it sets `CLAUDE_CONFIG_DIR` and `CODEX_HOME` and lets the tools do their own login. Creating folders (Add account, through its own card that explains the steps and offers a one-time copy of skills, commands, instructions and settings (links followed; settings.json without keys or Keel's hooks)), editing a shell file (Connect), restarting an editor and removing an account each ask first. A setup Keel named itself ("Default", or a folder-derived label) is confirmed by the user through the "Name your current setup" card (`Config.confirmedAccountNames`); only the label changes. See `Sources/KeelCore/Accounts/README.md` and `Sources/Keel/Accounts/README.md`.
