# Accounts (app side)

This folder is the Accounts switcher on screen: the model extension with the actions, the view model,
the display models, and the SwiftUI views (header pill, dropdown, the editor restart card and
Settings > Accounts). The engine is in `Sources/KeelCore/Accounts/`; read its README first for the
rules, the files a switch writes and the shell hook.

**Flow:** how the data moves, step by step: [Accounts](../../../docs/flows/accounts.md).

Written for a senior React/TypeScript developer who is new to Swift.

## What, why, how

**What.** A pill next to "Keel" in the header with the active account ("Work"). Click it for a list
of accounts. Click a row to switch; click the terminal icon on a row to open a terminal as that
account without switching. The menu bar icon's right-click menu has the same two things. Settings >
Accounts manages them.

**One login, one account; no account UI until a second account.** A Claude folder the person counted as *part of* an
account is that account on every screen (Keel offers it for a folder on the same login, and never assumes it: until
then each account shows only its own numbers, DECISIONS "Data per account only; guesses only warn"), and every screen
asks the same rule (`AppModel+FolderRoles.swift`:
`folderRole`, `owningAccount(ofClaudeFolder:)`, `claudeFolders(of:)`, over KeelCore's `FolderRoles`). With one account
(`showsAccountUI` false) there is no pill, no dropdown, no "Current"/"Use", no colour dots and no terminals switch;
adding the second account asks for both names (the Add form's second field, or the found folder's naming card).
Every name shown is `AccountText.displayName`: `~/.claude`'s account is named from its login and never shows as
"Default"; it carries "Always kept" (`AlwaysKeptTag`) and the one sentence `AccountText.alwaysKeptLine`.

**Why.** To move between a personal and a work Claude (and Codex) without editing files by hand.

**How (click to screen).**

```
AccountPill / AccountDropdown / right-click menu / Settings
        |  taps
   AccountsViewModel         reads AppModel, builds the display models, forwards taps
        |  intents
   AppModel+Account*         switch, add, rename, remove, shell hook, editors, terminals
                             (one file per job, listed below)
        |  accountQueue (background): files, launchctl, the shell hook, emails
        |  accountCheckQueue (background): codex login status
        v
   AppModel.config (accounts, activeAccountId)  + accountIdentities / codexStates / shellHookState / shellHookFollows
        |
   the views re-render        (instant: switching accounts does not animate)
```

In React terms: the `AppModel+Account*` files are the slice with its thunks, `AccountsViewModel` a
`useAccounts()` hook that returns props, `AccountRows` the prop types, and the views dumb components.

## Files in reading order

| File | What it is |
| --- | --- |
| `AppModel+Accounts.swift` | The shared part: small lookups (`accounts`, `activeAccount`, `account(for:)`, `claudeProfile(for:)`) and start-up (migration, `~/.claude`'s account put back if an older Keel removed it, writing the active-account files, `launchctl`). Its header comment lists the files below. |
| `AppModel+FolderRoles.swift` | The API every screen uses: `folderRole(_:)`, `owningAccount(ofClaudeFolder:)` (its own or "part of"), `claudeFolders(of:)`, `showsAccountUI` (two or more accounts), `mainAccount` (`~/.claude`'s), `folderDisplayName(_:)` and `partOfSuggestions()`. |
| `AppModel+AccountSwitching.swift` | Switching: writing the active-account files and `launchctl` on `accountQueue`, putting the old files back if that fails, the `account-switch` toast, the Dock setting, "Open terminal as ..." (what runs in that terminal is one `AccountTerminalPurpose`: plain, Claude sign-in, sign in again, Codex login), the dropdown. |
| `AppModel+AddAccount.swift` | The Add account card (with the current account's name while there is one), creating the folders after the confirm, the three choices for another Claude folder (`applyClaudeFolderChoice`: Separate account, Part of any account, Ignore) and the naming step of a found folder. |
| `AppModel+ShellHook.swift` | The shell hook: Connect / Disconnect after a confirm card, and the line to copy. |
| `AppModel+TabTitles.swift` | "Show the account in terminal tab titles": one subscription to `config` (started in `startAccounts`) writes or removes Keel's `tab-titles` list (KeelCore `TabTitleRules`) on `accountQueue` whenever the setting or an account name or folder changes, and writes the active-account files again when the list appears or goes (their title lines follow it). `setAccountInTabTitles` and its toast. Never `launchctl`. |
| `AppModel+AccountDetails.swift` | Rename, recolour, re-pair Codex, remove, "Count <account> as part of <account>" (`requestCountAsPartOf`), Connect / Disconnect of the Claude hooks per account (its own folder and its parts), `~/.claude` named from its login (`nameMainAccountFromLogin`), the editor restart, and the refresh of emails and Codex logins. |
| `AppModel+AccountLogin.swift` | `claude auth status` per account (when its row opens, and on the timer of `AppModel+AccountDetails.scheduleClaudeLoginChecks`: from 2.1.317, at most every 30 minutes; never while the account has a Claude session running) and `claude --version` once, the environment scan (credential variables, apiKeyHelper, the user's own `CLAUDE_CONFIG_DIR`), "keep my CLAUDE_CONFIG_DIR", and the shared-login groups handed to the work queue for the pauses. |
| `AppModel+SignInState.swift` | Whether Keel KNOWS an account has no Claude or Codex login (`claudeSignedOut`, `codexSignedOut`, from the last `claude auth status` answer while nothing changed since, the `.claude.json` stat of `refreshAccountDetails`, the version, the environment scan and `codex login status`; it asks nothing itself), `startSignIn` (the same `openTerminal` path and guards as Settings) and the menu bar's `signInTooltipLine`. Used by the Now cards, the dropdown rows and the tooltip; the words are KeelCore `SignInText`. |
| `AccountRows.swift` | The display models (props): pill, dropdown row (with its `signIns` warn lines), settings row, hook, found profile, editor card. Plain values. |
| `NewAccountCard.swift` | The card after Add account and its model (`NewAccountStepsModel`): what is left to sign in (Claude, and Codex with a folder of its own), Sign in / Sign in again / Update Claude Code, Copy sign-in command, the notes, the "Show limits and status" switch. |
| `NewAccountSignIn.swift` | The AppModel side of signing in: builds that card (`newAccountSteps(for:)`), Copy sign-in command, Update Claude Code (`claude update` in a new terminal), and what Keel says when macOS did not let it open the terminal. |
| `AccountsViewModel.swift` | Builds those models from the state (all the wording is here) and forwards taps. |
| `AccountPill.swift` | The header pill. |
| `AccountDropdown.swift` | The list under the pill: rows, the terminal icon, "Manage accounts...". A sign-in Keel knows is missing is an amber line under its row ("Claude not signed in · Sign in", warning symbol, never colour alone), its own button (not nested in the row's), which starts that sign-in. |
| `EditorRestartCard.swift` | "VS Code and Cursor keep their account until restarted" with Restart buttons. |
| `SetupNaming.swift` | The wording and the taps of the "Name this account" card of a found folder chosen as Separate account (with the current account's name while there is one account). |
| `NameSetupCard.swift` | The naming card: one sentence, chips, a field, Save and Cancel. |
| `AddAccountCard.swift` | The Add account card: one sentence and one checkbox; the steps, "How switching works", the individual copy rows, the global skills line and what is never copied sit under Details. |
| `AccountsSettingsSection.swift` | Settings > Accounts (`AccountsSettingsSection`: shared-login warning with "Count <account> as part of <account>" and "Sign in again in <account>", the note about credential variables, the Claude Code version line, the new-account card, Other Claude folders (path, Separate account / Part of / Ignore, none selected while not chosen), Add account (two fields while there is one account; Esc clears a field), the one terminals switch with two accounts). |
| `AccountSettingsRow.swift` | One account's row in Settings > Accounts: dot, name ("Always kept" on `~/.claude`'s), status; opened in place it holds the rename field (Esc puts the name back), colour dots, the "Show limits and status" switch, Open terminal, Sign in to Codex and Remove. With one account: no dot, no "Current"/"Use", no colour dots. Also `AlwaysKeptTag`. |
| `AccountsAdvancedSection.swift` | The Accounts part of Advanced (`AccountsAdvancedSection`, `CodexFolderRow`): Apps opened from the Dock, which terminal to open, the shell line with Copy line, "Default keeps your CLAUDE_CONFIG_DIR" (while it is on or applies), "Show the account in terminal tab titles" (with two accounts, or while it is on; words in `TabTitleText`), each account's Codex folder. |

Shared pieces it touches: `PanelViewModel` owns an `AccountsViewModel`; `PanelView` draws the pill and
overlays; `SettingsView` draws `AccountsSettingsSection` first and `AccountsAdvancedSection` inside Advanced; `StatusItemController` adds the
"Account" and "Open terminal as" submenus and puts the dropdown in the Esc order (confirm card,
Add account card, Library comparison, account dropdown, then the panel); `UsageProviders` sorts the active account's
Claude limits first; `NowViewModel` gives session rows the account colour dot; `PlatformActions`
gained `openTerminal(_ launch:)`, `isITerm2Installed`, `runningEditors`, `restartEditor`,
`copyToClipboard`.

## What the screens show

- **Pill.** Colour dot and name. Click toggles the dropdown. The memory words next to it ("Memory
  normal", "Memory high", "Memory critical") are never cut, and the name keeps at least 40 pt, so a few
  letters of it always show.
- **Dropdown.** One row per account: dot, name, "Current" on the active one and a plain status ("Claude signed in · Codex signed in", "Claude not signed in"). Click a row to switch; the terminal icon opens a terminal as that account. "Manage accounts..." opens Settings. With two or more accounts a quiet line above it says how switching works (with "Turn on" while new terminals do not follow); with one account it is left out, as is the "New terminals use the selected account" switch in Settings while it is off (nothing to follow). Esc or a click outside closes it.
- **Switch toast.** "Switched to Work. New terminals use Work; open ones keep their account." If the
  current shell does not follow the hook it says so instead: "... To make new terminals follow,
  turn on \"New terminals use the selected account\" in Settings." Running editors are named when they keep their account.
  A switch from the right-click menu happens with the panel closed, so the same sentence goes out as
  a notification (labels only, never a path or an email).
- **If the files cannot be written.** The previous account's files are put back and the pill goes
  back: "Could not switch to Work. New terminals still use Personal." If even that write fails, the
  message says new terminals may use Work, and Settings shows the error. If only the update of the
  apps opened from the Dock fails, the switch stays and the message says the Dock apps were not updated.
- **Settings > Accounts.** One row per account: colour dot, name, a plain status ("Claude signed in ·
  Codex signed in") and "Current" or a **Use** button. A row opens in place, one at a time. The open row has
  rename (saved when the field loses focus; a duplicate name is refused), the colour dots (named, "Colour:
  blue"), "Signed in as ..." when known, the **Show limits and status** switch (the old Connect /
  Disconnect of the Claude hooks, still behind its confirm card), Open terminal ("Open terminal" opens a new
  window, not a tab), **Sign in to Codex** (only when Codex is not signed in) and Remove. Under the rows: the
  shared-login warning (with its Sign in again buttons) when two accounts in different folders report the same email, the
  new-account card after Add account (NewAccountCard: "Next: sign in to Work", one line each for Claude and, with a Codex
  folder of its own, Codex, which follow the real state ("Claude: signed in as w@acme.com", then "Work is ready"); Sign in
  to Claude, Sign in to Codex, Copy sign-in command, Done. Each sign-in opens a new window as that account and starts the
  sign-in only when `CLAUDE_CONFIG_DIR` (or `CODEX_HOME`) there really is the account's; the browser decides which
  Claude or ChatGPT account signs in, and the card says so. While Claude Code keeps one sign-in for every folder (older
  than 2.1.88) the button is Update Claude Code instead. When macOS does not let Keel open the terminal, a notification
  says how to allow it and points to Copy sign-in command. Open terminal in a row that is not signed in to Claude yet
  starts the same sign-in), one line "Other Claude folders on this Mac · 2 to choose" (or a quiet "2 other Claude
  folders" when every one is decided) that opens to list them, **Add account** (a name field and Add; while there is
  one account, a field for the current account's name too), and, with two or more accounts, one switch, **New terminals use the selected account**
  (the shell hook; its confirm card is one sentence with the file under Details). **Settings > Advanced** keeps
  the rest: the shell hook's state in words and the exact line with Copy line, "Apps opened from the Dock
  use the selected account too", "Open terminal in", the `CLAUDE_CONFIG_DIR` footnote and each account's Codex folder
  (Change opens the list of `~/.codex*` folders and any `CODEX_HOME` seen on a process).
- **Naming a setup you add.** When you press **Separate account** on a folder under "Other Claude folders" in Settings > Accounts, a card
  opens first and asks for a name. It is one sentence ("Pick a name so you can tell your accounts apart. Nothing else
  changes."), chips (Work, Personal, your organisation from the sign-in email's domain, the current name), a field
  prefilled with the name Keel lists for the folder ("Work" for `~/.claude-work`), **Save** (off while the field is empty) and
  **Cancel**. Save adds the account with that name; Cancel adds nothing. An account that already exists is renamed in
  its open row in Settings. No folder is created, moved or touched, and the email is used for a chip but never saved.
  Above the card: "Last signed in as me@work.com" (the email in the folder's `.claude.json`, read for the chips; memory
  only, never logged) and, when that is the Claude account a listed account is signed in to, "This folder was last signed
  in as the same Claude account as Work. Adding it gives that login two names. One login is one account: count it as part
  of Work.", with **Part of Work** (any account, not only `~/.claude`'s). While there is one account the card also asks
  for the current account's name. Typing a name in Add account whose folder (`~/.claude-<name>`) is already listed under Found on
  this Mac opens that folder's naming card instead of the Add account card. Folders are matched as paths
  (`ProfileDiscovery.matchKey`: a trailing "/" or "//" does not matter).
- **Add account card.** Title `Add "Personal"?`, one sentence about what is made, and ONE checkbox,
  "Copy my commands and instructions from Work" (ticked to start with; it ticks and unticks the commands and instructions rows
  together and shows a dash when they differ; the settings row is never part of it and starts off, because settings.json can hold keys and hooks). Everything else is folded under **Details**: the numbered
  list of what happens, "How switching works" (worded from your real settings), the individual copy
  checkboxes (Slash commands and subagents, Global instructions: on; Settings: off, with the note
  "Permissions, hooks and model choice. Keys and Keel's own hooks are left out."), "A one-time copy; later
  changes stay in each account.", one line about skills ("Skills you use everywhere (12) are added to the new account automatically."
  with "Keep every account up to date" on; "Turn on Keep every account up to date in Skills to add shared
  skills to new accounts." with it off) and always "Never copied: sign-ins, history, MCP servers." with the file names. Over 200 MB, a
  second card asks first. The copy runs on a work queue after the folders exist. Closing the panel cancels
  the card. While an account is being added, Settings says so and Add waits.
- **Now tab.** With two or more accounts each session row has a small dot in its account's colour
  before the second line, and Codex rows say which account they run under. A "Needs you" row puts
  the account's name in front of the message, because the message replaces the usual second line.
  Account names and colours come from the account first, then from the profile.

- **Who is really signed in.** The open row shows what `claude auth status` said: "Signed in", "Not signed in · Sign in"
  (the button opens the same terminal as Sign in to Claude; no button while Claude Code is older than 2.1.88), "Uses an
  API key (ANTHROPIC_API_KEY)" ("apiKeyHelper" or another variable when the scan or Claude Code names it) or "Uses a
  cloud provider (Bedrock, Vertex or Foundry)". The status line ("Claude signed in") follows that answer when there is one,
  else the email. An account on another account's Codex folder reads "Shares Default's Codex sign-in" and has no Sign in
  to Codex.
- **Shared login.** The warning card names the accounts, says the same account was signed in twice, and has one
  **Sign in again in <account>** button per account that should get its own login (a new window as that account runs
  `claude auth logout; claude auth login` only when `CLAUDE_CONFIG_DIR` there is the account's). The warning is the
  only thing the guess drives: each account's numbers, card and pauses stay its own.
- **Notes under the list.** One note when a credential variable or an apiKeyHelper decides the sign-in ("ANTHROPIC_API_KEY
  is set in ~/.zshrc. While it is set, every account uses that one sign-in, so switching accounts does not change who
  Claude Code bills."), and one line when Claude Code is older than 2.1.88. Icon and grey text, no colour.
- **The terminals switch, when your own file sets `CLAUDE_CONFIG_DIR=~/.claude`.** Its confirm card says the default
  account would clear it (a separate sign-in for Claude Code) and has a second button, **Turn on and keep it**. The confirm
  card can carry a second button for this (`ConfirmRequest.alternateLabel`; it goes on its own line when three do not fit).
- **A Codex folder that was deleted** is made again before Keel sets `CODEX_HOME` to it, with one toast (a notification
  when the panel is closed): "Codex folder was missing; Keel made it again, sign in to Codex."

Every status is a word as well as a colour.

## Permissions and safety

- Folders are created only after a confirm card (Add account). Folders are never deleted: Remove
  says so on its card.
- The shell file is edited only after its confirm card (the "New terminals use the selected account" switch); a backup comes first.
- `launchctl setenv` runs only when the Dock setting is on (off by default).
- An editor is restarted only after a confirm card, with a graceful quit (like Cmd-Q: unsaved work
  prompts). Keel waits up to a minute, then opens it again; if it never quits, it is left alone.
- Terminals are opened with AppleScript, so macOS asks once, per app, whether Keel may control it.
- Nothing reads a Keychain, a token or `auth.json`. `claude auth status` and `launchctl getenv` run on
  `accountCheckQueue`; only `loggedIn` / `authMethod` and "is it set" are kept, never a value of a credential variable.
  Nothing is unset.
- The naming card only adds a found folder to Keel's list under the chosen name: no folder is touched. The copy in Add account never touches sign-ins, history or MCP
  files, never overwrites, and only runs inside the two account folders.
- With "Keep every account up to date" on, Add account (and adding a found Claude folder as an account) also makes
  symbolic links (one per global skill that sync may link) inside the new account's `skills/` folder, on `libraryQueue` (the one writer of the ledger), after the folders exist. It never
  creates an account folder for this, never overwrites, and the links are listed in the ledger
  (`~/Library/Application Support/Keel/skill-links.json`). The card reads only a count and the switch
  (`GlobalSkillsService.summary()` on `accountQueue`, no write; the count is only what would really be linked).
- Views do not touch `AppModel`. Three of them (`AccountDropdown`, `AccountSettingsRow`, `AccountsSettingsSection`)
  import `KeelCore` only for fixed words from `AccountText`; every decision reaches them through `AccountsViewModel`.
- When the Dock setting is on, Keel removes `CODEX_HOME` and `CLAUDE_CONFIG_DIR` from its own
  environment at launch. Both came from its own `launchctl setenv`, and a relaunched Keel would
  otherwise take the account that was active at the last switch for its own setting.

## Performance and memory

- The Claude email is looked at at launch, while the panel is open (at most every 5 s, a `stat` per
  account), and right after you add or re-pair an account. `codex login status` runs at launch, right
  after you add or re-pair an account, and while the panel is open at most once a minute, off the main
  thread and on its own queue, so a slow `codex` cannot delay a switch. Published values are only
  assigned when they changed.
- `.claude.json` is big and Claude Code rewrites it often while it works. A changed file whose login
  was read less than a minute ago is not read again (a timed refresh); a refresh that follows a
  user action (add, re-pair, opening Settings) always reads.
- Switching off "New terminals use the selected account" shows a card that names each file: which ones lose Keel's
  block, and which Keel created and will delete. "Open terminal as" in a shell Keel does not support
  (`/bin/sh` and others) says so instead of typing bash syntax. The limits row for Codex follows the
  Codex that is running (named "Codex · <account>" when that is not the active account's); the badge
  letters follow the profile-list order, so they do not swap when you switch.
- No timers and no animations of its own (the shared folds and the press feedback come from the design system).

## Limits and next steps

- Open terminals and running editors keep their account; this is how environments work.
- The editor restart is offered when the Dock setting is on, or when new terminals follow the switch
  (an editor started by macOS runs your login shell, which reads the hook). When neither applies, a
  restart cannot change the account, so the switch message only says that running editors keep theirs.
- The restart card is shown only when the switch is made in the panel. A switch from the menu bar
  names the editors in its notification instead.
- Terminal and iTerm2 are apps too: with the Dock setting on and the hook not connected, a terminal app
  that was already running keeps its account (the Dock setting's caption says so).
- zsh with `ZDOTDIR` set cannot be connected from Settings; add the line to the `.zshrc` in that folder.
- Inside a window opened with "Open terminal", anything that starts a new shell (tmux, a nested zsh)
  goes back to the active account once the hook is connected.
- A removed account whose folder still exists shows up again under "Other Claude folders" (not chosen).
- Terminals other than Terminal and iTerm2 (Ghostty, WezTerm, Warp) are not supported yet; the
  `.zshrc` hook still works in them.
- Terminal: "Open terminal" always uses `do script` without a window, so the line never goes into a restored window;
  when Terminal was not running it may also show its own empty window.
- Keel never switches accounts by itself, also not when a limit is reached.

## How to test

The rules are unit tested in `Tests/KeelCoreTests/Account*Tests.swift`. By hand: [Manual tests](../../../docs/MANUAL_TESTS.md#accounts).
