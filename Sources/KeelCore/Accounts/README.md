# Accounts (KeelCore side)

This folder is the engine of the Accounts switcher: the account model, the pure rules (names, ids,
migration, the Codex pairing, shared-login detection), the two small files a switch writes, the
shell hook, and the readers that tell which Claude and Codex login each account has. The app side
(the store, the view model and the views) is in `Sources/Keel/Accounts/`; read its README for how
it reaches the screen.

**Flow:** how the data moves, step by step: [Accounts](../../../docs/flows/accounts.md).

Written for a senior React/TypeScript developer who is new to Swift. No file here imports SwiftUI
or AppKit.

## What, why, how

**What.** An *account* is a Claude Code folder (`~/.claude`, `~/.claude-work`) plus the Codex folder
that goes with it (`~/.codex`, `~/.codex-work`), a name and a colour. One account is *active*.

**One login, one account.** A second Claude folder signed in to the same Claude login should not be a second account:
once the person counts it as *part of* that account (`Config.linkedFolders`), every screen counts it as that account.
Keel only offers this (the shared-login warning, the setup's pick); until the person says so, the two stay two
accounts with their own numbers, cards and pauses ("Data per account only; guesses only warn"). One rule says what a
folder is, `FolderRoles.role` (`FolderRoles.swift`): `account(A)`, `partOf(A)`, `ignored` (`Config.ignoredFolders`) or
`unchosen`. The app asks it through `AppModel.folderRole`, `owningAccount(ofClaudeFolder:)` and `claudeFolders(of:)`.
With one account Keel shows no account UI at all (`AppModel.showsAccountUI`). `~/.claude`'s account is named from its
login (`AccountRules.loginRename`: the organisation, else "Personal") and the word "Default" never shows
(`AccountText.displayName`); it carries the "Always kept" tag and one sentence, `AccountText.alwaysKeptLine`.

**Why.** "An easy way to switch from my personal to my work Claude." Claude Code picks its profile
from `CLAUDE_CONFIG_DIR` and Codex from `CODEX_HOME`, so switching means: new terminals start with
the active account's two variables, and a terminal can be opened for any account without switching.
Apps that do not read your shell setup can follow through `launchctl`. VS Code and Cursor read the shell setup when they start, so the shell hook alone reaches them after a restart.

**How a switch reaches a terminal.**

```
click an account (pill, dropdown, menu bar menu or Settings)
   AppModel.switchAccount          config.activeAccountId = "work"   (saved in config.json)
        |
   ActiveAccountWriter             ~/Library/Application Support/Keel/active-account.sh     (0600)
        |                          ~/Library/Application Support/Keel/active-account.fish   (0600)
        |   export CLAUDE_CONFIG_DIR='/Users/y/.claude-work'
        |   export CODEX_HOME='/Users/y/.codex-work'
        |   export KEEL_ACCOUNT='Work'
        v
   the shell hook (opt in)         one marked block in ~/.zshrc reads that file when a shell starts
        v
   every NEW terminal              starts as Work. Terminals that are already open keep their account.
```

In React terms: `Account` is the persisted slice, `AccountRules` its selectors and reducers,
`ActiveAccountWriter` writes a `.env` file, `ShellHookRules` is a codemod that adds one import line
and can take it out again, and the readers are small async data sources.

## Files in reading order

| File | What it is |
| --- | --- |
| `AccountText.swift` | Pure text: the toasts, confirm cards, Settings cards and status lines of Accounts, so the wording lives in one place. `displayName(_:)` is the one name every screen shows for an account ("Default" shows as "Personal"); `alwaysKeptTag` / `alwaysKeptLine` are ~/.claude's tag and sentence; the "Count <account> as part of <account>" card; the Add form's words for naming both accounts. |
| `FolderRoles.swift` | Pure: `FolderRole` (`account`, `partOf`, `ignored`, `unchosen`, with `owner` and `choice`), `FolderRoles.role(of:accounts:linked:ignored:defaultClaudeDir:)` (an account's own folder wins over a link, a link over Ignore; an empty folder is `~/.claude`), `folders(of:)` (an account's own folder, then its parts), `folderGroups` (each account with its parts: the only grouping for usage, limits and pauses), `applying` (a choice moves a folder between `linkedFolders` and `ignoredFolders`), `AccountMerge` and `partOfSuggestions` (accounts that seem to be on one login, and the account that keeps it: an offer, never applied by itself), `ensuringDefault` (`~/.claude` is always an account: an older Keel let it be removed), `loginName` / `loginRename` (`~/.claude` named from its login while Keel chose its name). |
| `AccountModels.swift` | `Account` (with a tolerant decoder), `ClaudeIdentity`, `CodexLoginState`, terminal and editor types, `ShellKind`, `AccountProposal`, `AccountError`, `Config.activeAccount`. |
| `AccountRules.swift` | Pure rules: clean names, slugs and ids, which account is active, the first-run migration, the Codex pairing, what Add account proposes, which account a session belongs to, the environment an account stands for (with the user's kept `CLAUDE_CONFIG_DIR` for the default account), shared-login groups, their warning text and fix buttons, and which account shares another's Codex folder. Codex folders: `codexFolder(of:)` (an account with none uses `~/.codex`), `codexOwner(ofFolder:)` (whose sign-in a folder holds: Default first, then list order; nil for a folder no account uses), `codexMatchKey` (matching only: "//", a trailing "/" and symbolic links do not matter; never stored or exported, the one place these rules read the disk) and `activeCodexFolderToRead` (the active account's own folder, read too while Codex runs in another). |
| `ShellHookRules.swift` | Pure text work for the shell hook: the marked block, detect / insert / remove (an exact inverse pair that keeps every line ending as it was), quoting for sh and fish, which files a shell really reads (bash: the login file order), a line the user added by hand. |
| `ShellHookRules+UserLines.swift` | Reading the user's own lines outside the block: the variables they set (`setNames`, `userExportNames`), the text a line gives one (`assignedValueWords`, `literalValue`; nil when only running the shell could tell), `ZDOTDIR` (also `: ${ZDOTDIR:=...}` and a bare `export ZDOTDIR`). |
| `ShellHookInstaller.swift` | The file handling around it: backup first, symlinks resolved, atomic writes, Connect and Disconnect, the state of the hook, whether the current shell follows, whether `ZDOTDIR` is set, and `userLinesThatWin` (the user's own lines that set a folder variable after Keel's line, so the switch toast can say new terminals keep the user's value). |
| `ActiveAccountWriter.swift` | The text of the two active-account files and the atomic 0600 write. Also `AccountEnvironment.folderVariables` and `shellLines(fish:)`: the one place the `export` / `unset` / `set -gx` / `set -e -g` lines are written, used by the files, "Open terminal" and `launchctl`. While the tab titles list exists (the setting below is on), the two files end with `TabTitleRules.shellLines`; otherwise they are byte for byte what they were before it. |
| `TabTitleRules.swift` | "Show the account in terminal tab titles" (Settings > Advanced, off by default): tabs read "Personal · fix-login". The folder list Keel keeps (`Paths.tabTitlesFile`, `~/Library/Application Support/Keel/tab-titles`, 0600: "<Claude folder><TAB><account name>" per line, `~/.claude` for the default account, parts of an account under its owner; `mapText`, `sync`), the names (`label`: control characters off, 24 characters), and the lines the active-account files end with while it is on (`shellLines`): `export CLAUDE_CODE_DISABLE_TERMINAL_TITLE=1` (Claude Code's own title, which it rewrites every second, is off) and, in an interactive shell only, a prompt function that sets "<account> · <branch or folder>" (zsh `precmd` and `preexec`, bash `PROMPT_COMMAND` once, fish `fish_title` only while it is fish's own). The account is looked up by the shell's own `CLAUDE_CONFIG_DIR`, never `KEEL_ACCOUNT`; the branch from `.git/HEAD`, never git (main, master, trunk and develop show the folder). Inside Claude Code, keel-hook.sh sets the title (KeelScripts). `TabTitleText`: the setting's words. |
| `TerminalCommandRules.swift` | The one line typed into a new terminal for "Open terminal as ...", the guarded sign-in of Sign in to Claude (`claudeLoginCommand`: the browser line, any credential variable that would win, then `claude auth login`, or `claude` before 2.1.290), the guarded `codex login` of Sign in to Codex (`codexLoginCommand`), the guarded `claude auth logout; claude auth login` of "Sign in again" (`claudeReloginCommand`), the one-liners of Copy sign-in command (`copyableClaudeLogin`, `copyableCodexLogin`: the folder is set on the command itself, for any terminal app), and which terminal app opens (Terminal or iTerm2). The plain line ends with what the window prints (`accountCheckLines`): the account, its folder and, from `TerminalLoginNote`, who is signed in there and which accounts share that login; any credential variable set in that shell (names only); a `claude` alias, function or shell script that sets its own folder (zsh and bash); and a warning when CLAUDE_CONFIG_DIR or CODEX_HOME is not the account's. The same line is what Copy command for another terminal copies. With `tabTitles` (the tab titles setting is on) `export CLAUDE_CODE_DISABLE_TERMINAL_TITLE=1` follows the folder variables. |
| `ClaudeLoginText.swift` | Pure text of signing in: the hint in an open row, the new-account card's lines and notes (`SignInStep`, `SignInStepState`; the browser decides the account, a keyless Console sign-in is shared), the credential variables that would win over a sign-in (names only), Update Claude Code first, and "Keel could not open Terminal". |
| `SignInText.swift` | The "not signed in" lines outside Settings (Now card, folded line, dropdown row, menu bar tooltip). `SignInRules.claudeSignedOut` is true only when Keel KNOWS: Claude Code's current answer said not logged in, or no `.claude.json` exists for the account on Claude Code 2.1.88 or later; never while a credential variable or apiKeyHelper applies (`keyInUse`) or before the environment scan ran. `codexSignedOut` (`codex login status` said so, own folder only), `loginFiles` (the `.claude.json` paths to stat). `SignInText`: the words, `cardLines` (the sign-in line wins over the usage hint), `statusWithoutSignIn`. Runs nothing, reads nothing. |
| `TerminalCheckScript.swift` | `keel-terminal.sh`, installed in Keel's bin folder before a terminal opens: what the new window prints about itself (account, folder, login, credential variables by name, a `claude` script on the PATH that picks its own folder, CODEX_HOME and CLAUDE_CONFIG_DIR not the account's). Run as a child of the shell, it sees exactly what `claude` will. It keeps the typed line under 1,024 bytes, the most a shell that is still starting keeps of a typed line. |
| `SameLoginRules.swift` | Two accounts on one Claude login: `groups` (the same email in two folders, unless both name different organisations: a personal plan and a Team seat on one email are two logins), `key` / `visible` for Keep both (`Config.keptSameLogins`, the folders only, never the email), and the words of the Now tab line, the menu bar tooltip and the Sign in again confirm card. `AccountRules.sharedLoginGroups` calls it. |
| `AccountSharedLogin.swift` | `AccountRules.loginIdentities` (the `.claude.json` emails corrected by `claude auth status`: signed out means no identity, signed in with an email means that email) and `sharesLogin` (which account a new one shares its Claude login with). |
| `UserCodexHome.swift` | The user's own `CODEX_HOME` for Default: `UserCodexHomeRules.find` (the last plain assignment in the shell files outside Keel's block, else launchd's value; nil for the default folder or a value Keel cannot read), `pairingDefault` (Default keeps that folder when it exists and no other account uses it, so switching never unsets it), `keptDetail` (the Connect card line) and `UserCodexHomeScanner` (read-only: the shell files and `launchctl getenv CODEX_HOME`). |
| `LaunchctlEnv.swift` | The `launchctl setenv / unsetenv` calls for "Apps opened from the Dock use the selected account too" (one per `folderVariables` entry), and the snapshot of what launchd had before the setting was turned on (`launchd-before-dock-setting.json` in Keel's Application Support folder, folder paths only, 0600), put back when it is turned off (`restoreCommands(saved:)`). |
| `AccountIdentityReader.swift` | Reads `oauthAccount` (email, name, organisation) out of `.claude.json`, and nothing else in it. For the default account `~/.claude.json` decides whenever it exists (also while it is cut in half or too big: then the last good answer, or none); `~/.claude/.claude.json` is read only when `~/.claude.json` is missing. Any other account reads only `<its folder>/.claude.json`. |
| `CodexLoginStatus.swift` | Parses `codex login status` and runs it (3 s) with a fallback. The `codex` program is found with `CLILocator` in the usual places only (nvm versions newest first, compared as numbers); a test can pass its own `locate`. |
| `ClaudeAuthStatus.swift` | The real Claude login: `ClaudeAuthStatusParser` keeps `loggedIn` and `authMethod` from `claude auth status --json` (both spellings; anything else is "can't tell"), `ClaudeLoginRules` (every 30 minutes per account, on a timer only from 2.1.317, never while the account has a Claude session running (`busyAccountIds`, `heldBack`), the `.claude.json` that must exist first, `claude auth login` from 2.1.290, the 2.1.88 version rule), `CLILocator` (where `claude` and `codex` live, and the PATH they run with) and `ClaudeLoginChecker` (runs it with CLAUDE_CONFIG_DIR set or removed exactly as Keel would; waits 30 s, and a check still running is left to finish, never stopped, because stopping it mid token refresh could sign the folder out). The email of the answer is kept in memory only and never printed. |
| `AccountEnvironmentScan.swift` | What makes switching pointless: credential variables (`ANTHROPIC_API_KEY` and six more) in the shell files and `launchctl`, an `apiKeyHelper` in an account's settings.json, and the user's own `CLAUDE_CONFIG_DIR` set to the default folder (its exact text). Names only, never a value. |
| `AccountDiscovery.swift` | Migration from the Claude profiles found, the `~/.codex*` folders, creating the two empty folders for Add account, and making a Codex folder again (0700) when it was deleted before `CODEX_HOME` points at it (`recreateMissingCodexFolder`). |
| `AccountCopy.swift` | Pure: the rows of "Copy from <account>", the never-copied names, `AccountCopyPlan.make` (what goes where; refuses anything outside the two account folders, skips what already exists), the 200 MB cap, and the result sentence. |
| `AccountCopier.swift` | The file work for the copy: what the current account holds, sizes, and the copy itself (links followed with a loop guard; settings.json copied without keys and without Keel's hooks). |

## The rules in plain words

- **Migration (first launch with no accounts yet).** `~/.claude`'s account only (paired with `~/.codex`), with the
  name and colour Keel already knew for it. It is always there and starts as the active account. Every other
  Claude folder Keel finds is listed in Settings under "Other Claude folders" with Separate account / Part of /
  Ignore, and becomes an account only when the person chooses Separate account: making one per folder gave two
  accounts for one person when an old or extra folder was signed in to the same Claude login. When added, `.claude-x`
  pairs with `.codex-x` if that folder exists, otherwise with nothing (CODEX_HOME is then cleared for that account,
  so Codex uses ~/.codex). On every launch `ensuringDefault` puts `~/.claude`'s account back if Keel 1.0.0 or older
  let it be removed (first in the list; no folder is touched).
- **`~/.claude` named from its login.** The first launch still saves "Default" (older files have it too); as soon as
  Keel has read the login (`.claude.json`, corrected by `claude auth status`), `loginRename` names it: the
  organisation (`organizationName` unless Claude named it after its owner, "me@x.com's Organization", else the email's
  domain), else "Personal", else "Claude" when another account has that name. Only while the person never named it
  (`Config.confirmedAccountNames`) and its name is still "Default", "Personal" or "Claude". Until then
  `AccountText.displayName` shows "Personal". `KEEL_ACCOUNT` follows the saved name like any rename.
- **One login, one account.** A folder that is part of an account counts as it everywhere: its sessions, limits,
  pauses, skills and the menu bar. "Show limits and status" on an account covers its parts too (the confirm card lists
  each settings.json). Accounts that an older Keel made from two folders of one login get **Count <account> as part
  of <account>** (`partOfSuggestions`: every account of a shared-login group but the one that keeps the login,
  `~/.claude`'s first): a confirm card, then the account leaves Keel's list and its folder is linked to the other one
  (its own parts move with it). Folders, sign-ins and settings are never touched.
- **Ids.** The id is a slug of the folder name ("work", "client-x") and never changes when the name
  does. Names are cut to 24 characters and cleaned of line breaks, control characters and the
  right-to-left overrides, because the name ends up in `KEEL_ACCOUNT`. Emoji keep their joiners, so a
  name such as "Work" with a person-at-a-laptop emoji stays in one piece.
- **The environment of an account.** The default account *unsets* `CLAUDE_CONFIG_DIR`; so does an
  account whose Codex folder is `~/.codex` for `CODEX_HOME`. Every value is single-quoted and a `'`
  inside it is escaped (`'\''` for sh, `\'` for fish), so a folder with a space or a quote is safe.
  Exception, on request: when the user's own file or launchd sets `CLAUDE_CONFIG_DIR` to the default folder and they
  chose "Turn on and keep it" (`Config.defaultAccountKeepsConfigDir`), the default account EXPORTS exactly that text
  (`Config.defaultConfigDirToKeep`) in the two files, "Open terminal", the sign-in lines and `launchctl`. Claude Code names
  the Keychain entry after a hash of the variable as written, and unset is another entry, so the text is never cleaned.
- **Folder spellings.** `ProfileDiscovery.matchKey` (trailing slashes off, `//` made `/`) is used wherever two folders
  are compared: accounts and sessions, shared-login groups, status-line limits (`ClaudeStatusParser.limits`), hook
  events (`SessionAssembler.sameProfile`), Add account's free-slug check and the pauses. It is never stored or exported.
- **Add account.** You type a name. Keel proposes `~/.claude-<slug>` and `~/.codex-<slug>`, asks, and
  creates the two folders *empty* (mode 0700). A folder that already exists is used as it is. It
  refuses any path that is not a hidden folder directly in your home folder (`~/.` and `~/..` included). A slug
  whose Claude OR Codex folder another account already uses gets "-2", so a new account never shares a Codex
  folder that was paired by hand.
- **Copy from the current account (Add account).** Optional, one time, off the main thread, only after the two
  folders exist. Rows (hidden when the current account has nothing for them): Slash commands and subagents
  (`commands/`, `agents/`, Codex `prompts/`), Global instructions
  (`CLAUDE.md`, `AGENTS.md`), both on by default, and Settings (`settings.json` only), off by default because it can
  hold permissions, hooks and keys. Never copied, at any depth: sign-ins (`.credentials.json`, `.claude.json`,
  `auth.json`), history (`projects`, `sessions`, `history.jsonl`, Codex `*.sqlite` files) and MCP servers (inside
  `.claude.json` and `config.toml`). The plan refuses a source or destination outside the two account folders and
  skips any item whose destination exists: nothing is overwritten or merged. `.git` folders inside skills are
  copied as they are; a link is followed and its content copied (never-copied names left out, loop guard; a broken
  link, one into the new account, or one to, into or above any other `~/.claude*` / `~/.codex*` account folder or your home folder is not followed). Over 200 MB (or with very many files) the card asks first.
  Settings: Keel's own hooks and status line and key-like entries are left out. The toast says what was copied (`Added "Personal". Copied 12 skills, 4 commands and CLAUDE.md.`) and
  lists anything that failed. "Found on this Mac" Add does not copy.
- **Skills are not copied.** The Skills row is not in the "Copy from" list
  (`AccountCopyRow.isOffered` is false for it, `visibleRows` leaves it out, and `AccountCopier.availability` no
  longer counts skills). Skills are shared as links instead: with "Keep every account up to date" on, the new account gets a
  link to each global skill sync may link (Keel's own, or linked into Claude once; never one with a critical finding) right after its folders exist (`GlobalSkillsService.linkGlobalSkills(into:heldNames:)`, also run when a found folder is added as an account; see
  `Sources/KeelCore/Library/README.md`, "Global skills"). `AccountCopyPlan.make` still knows the skills row, so
  nothing that asks for it breaks, but no screen does.
- **Naming a setup Keel found.** Keel suggests a name for a setup it found ("Default" for `~/.claude`, `.claude-work`
  gives "Work") and asks first. `AccountRules.needsNaming(account:confirmed:)` is true when the account is not in
  `Config.confirmedAccountNames` and its label is still the automatic one for its folder; a label the user typed
  counts as named already. The card is drawn when you press Add on a folder under "Found on this Mac" in Settings > Accounts (the Now tab no longer draws it).
  `nameSuggestions(email:currentLabel:)` gives at most four chips, in order and without repeats (any letter case):
  Work, Personal, an organisation from the email domain (`orgName(fromEmail:)`: subdomains and the public suffix
  are dropped, "you@mail.acme.co.uk" gives Acme, "me@example.com" gives Example; personal mail providers such
  as gmail.com and icloud.com give none), and the current name unless it is "Default". Why: a silent name is a
  guess, and the user asked to be asked (2026-10-24). Privacy: only the label changes, through the normal rename
  (which rewrites the active-account files, so `KEEL_ACCOUNT` follows); the id never changes; no folder is
  created, moved or touched; the email is read as before and used for display and the chip only, never saved.
  `Config.confirmedAccountNames` (ids, tolerant decoding, default empty) remembers "Keep" and "Save". On the first
  0.5.3 launch, `seededConfirmedNames` marks as named every non-default account whose folder has a saved profile
  label (once; `Config.confirmedNamesSeeded`), so a name the user chose in an older version is not asked about.
- **Remove account.** Removes it from Keel's list only. No folder or login is touched. The card says when Keel's
  status line and hooks stay in its settings.json (turn off Show limits and status first to take them out) and that
  skills Keel linked into it keep working. Folders that were part of it become "not chosen" again (their links go).
- **Shared login.** Claude Code keeps one sign-in per `CLAUDE_CONFIG_DIR`, so two accounts in two different Claude
  folders that report the same Claude email were signed in to the same account twice (usually from a terminal of the
  other account, or through a variable that applies to every account). Settings shows the calm warning from
  `AccountRules.sharedLoginWarning` with **Count <account> as part of <account>** (one login, one account) and a
  **Sign in again in <account>** button for every account of the group but the
  one that keeps the login (`sharedLoginFixTargets`: the default account, else the first; no button while
  `claude --version` is older than 2.1.88, whose logout would sign every folder out). The warning is all the guess
  does: until the person counts one as part of the other, the two accounts keep their own usage history, credits,
  cards and pauses (DECISIONS: "Data per account only; guesses only warn"). Two accounts that list the same folder
  (a hand-edited `config.json`, or
  two spellings of one folder) are one login, not a shared one: no warning, and a session there belongs to the first.
- **The real login.** `claude auth status --json` with the account's environment says whether it is signed in and how
  (`ClaudeAuthStatus.swift`); the email in `.claude.json` only stands in while Claude Code was not asked. Only where the
  `.claude.json` Claude Code would use already exists (it creates one in an empty folder).
- **Codex.** An account with no Codex folder of its own, or the same one as another account, shares that account's
  Codex sign-in (`codexSharedWith`; the row says "Shares Default's Codex sign-in"). Codex keeps the sign-ins of its MCP
  servers for every folder alike, so those never change with the account.

## The shell hook

Opt in, one time, in Settings > Accounts > "New terminals use the selected account".

| Shell | What Connect does |
| --- | --- |
| zsh | Appends the marked block to `~/.zshrc` (creates the file if missing). Not when `ZDOTDIR` is set (see below). |
| bash | The block goes into the login file bash really reads: the first that exists of `~/.bash_profile`, `~/.bash_login` and `~/.profile` (when none exists, `~/.bash_profile` is created). The same block also goes into `~/.bashrc` where it exists. Keel never creates a `~/.bash_profile` next to an existing `~/.profile`, because that would hide it. |
| fish | Writes its own file `~/.config/fish/conf.d/keel-accounts.fish`. No file of yours is edited. |
| anything else (`/bin/sh`, nu, tcsh ...) | Nothing. Settings shows the exact line so you can add it yourself. |

```
# >>> keel accounts >>>
if [ -f "$HOME/Library/Application Support/Keel/active-account.sh" ]; then . "$HOME/Library/Application Support/Keel/active-account.sh"; fi
# <<< keel accounts <<<
```

The line is an `if`, not `[ -f ... ] && ...`: when the file is missing, the last command of your
startup file still succeeds, so a prompt theme does not show an error marker in every new terminal.
A block written by an older Keel with the `&&` form is found by its markers and removed the same way.

- A confirm card shows the files and the line first, says which files are edited and which are
  created, names the real backup file, and says when your own file already sets `CLAUDE_CONFIG_DIR`
  or `CODEX_HOME` (in zsh and bash Keel's block comes last, so the active account wins; in fish
  `config.fish` is read after Keel's file, so your line wins). Connect twice adds one block.
- Before the first change a backup `<file>.keel-backup` is made, only when none exists yet. It sits
  next to the path the shell reads (`~/.zshrc.keel-backup`), also when that path is a symlink into a
  dotfiles folder: it holds the real file's content but is never placed in your dotfiles repository.
  If the backup cannot be made, nothing is changed.
- A file that is not UTF-8 text, or has a start marker without an end marker (or the other way
  round), is left alone with an error.
- Before Disconnect the card is built from `ShellHookInstaller.disconnectPlan()`: each file that
  loses the block, and each file Keel will delete (`ShellHookDisconnectStep`).
- Disconnect removes exactly the lines between the two markers and keeps the backup. Every other
  line keeps its own line ending (a file with mixed LF and CRLF comes back as it was). A file is
  deleted only when no backup exists and it holds exactly what Keel writes into a new file, byte for
  byte; any file with anything else in it, even blank lines, is edited, never deleted. The fish file
  is deleted only if it still starts with Keel's marker comment. Disconnect looks at every file a
  block could be in (`~/.zshrc`, `~/.bash_profile`, `~/.bash_login`, `~/.profile`, `~/.bashrc`, the fish file).
- Symlinks (dotfiles setups) are followed: the real file is edited and the link stays.
- "Connected" means the CURRENT shell follows: Keel's block is in a file that shell reads, or you
  added the line yourself (a non-comment line that sources Keel's file). A block that is only in
  another shell's file shows as "Connected for another shell"; a line you added yourself shows as
  "Connected (line added by hand)" and Keel never removes it.
- **ZDOTDIR.** zsh reads its startup files from `$ZDOTDIR` when it is set in `~/.zshenv`,
  `~/.zprofile`, `/etc/zshenv` or the environment. Then `~/.zshrc` is not read, so Connect changes
  nothing and says so: add the line shown in Settings to the `.zshrc` in that folder yourself. A line
  you add there by hand is not seen by Keel, so Settings keeps showing "Not connected".

## Open terminal as an account

A new Terminal or iTerm2 *window* (not a tab) is opened by AppleScript (App layer), and Keel *types
one line* into the new shell: the `export` lines for that account, then `clear` (or `codex login`).
It does not wrap the shell (`exec env ... $SHELL -l`) on purpose: a new login shell would read
`.zshrc` again and the hook would put the active account back, so "open a terminal as Personal" would
not stay Personal. The line is built for the user's shell (`export` for sh, zsh and bash, `set -gx`
for fish).

The same reason is a limit: the line is typed once, into the first shell of that window. Anything
that starts a new shell inside it (tmux, a nested `zsh`, `exec zsh`) reads your shell file again and,
with the hook connected, goes back to the active account. In fish a variable is cleared with `set -e -g`,
never a bare `set -e`, which would delete the user's own universal variable.

**Signing in.** `claude auth login`, `/login` and `codex login` write the sign-in into whatever folder the variable
names, so a line the shell did not take (a terminal profile running another shell, a startup file that sets the
variable again) would sign the work folders in to the new account. So Sign in to Claude ends with
`claudeLoginCommand`: it clears the screen and, only when the live `$CLAUDE_CONFIG_DIR` is the account's text (empty for
the default account), says the browser decides which Claude account signs in, names any credential variable that
would win, and runs `claude auth login`; otherwise one line says why nothing ran. Sign in to Codex runs `codex login`
only when the live `$CODEX_HOME` is the account's folder (`[ "$CODEX_HOME" = '<folder>' ] && codex login`, empty for
`~/.codex`), and otherwise prints why it did not run. All of these lines work in sh, zsh, bash and fish 3. No line ever
tells anyone to sign in from a terminal they opened themselves: it may run as another account. For any other
terminal app, Copy sign-in command puts the folder on the command itself (`CLAUDE_CONFIG_DIR='…' claude auth login`,
`env` for fish).

## Permissions and safety

- **Never** read or write the Keychain, a token, `.credentials.json` or the contents of `auth.json`.
  For Codex, existence of `auth.json` is checked (`fileExists`), nothing more.
- `claude auth status --json` (`accountCheckQueue`; waits 30 s, then left to finish, never stopped): `loggedIn`,
  `authMethod` and the email are kept, the email in memory only (never saved, logged or printed by `description`);
  anything else it prints is dropped with the output. `claude --version` once per launch.
- The environment scan reads the shell files the user's shell reads (for fish also `~/.config/fish/fish_variables`,
  its universal variables; a credential variable is matched by its NAME only, never its value) and each account's `settings.json` (only whether
  `apiKeyHelper` is there), and runs `launchctl getenv NAME` for the seven credential variables and `CLAUDE_CONFIG_DIR`.
  A credential value is compared with "" and dropped; only `CLAUDE_CONFIG_DIR` (a path) is kept, for "keep it". Nothing
  is unset or edited.
- Reading `.claude.json`: only the `oauthAccount` object is copied out (a byte walker steps over
  everything else), and only `emailAddress`, `displayName` and `organizationName` are kept, cleaned
  and cut, in memory. Nothing is written to disk or logs. A file over 64 MB is skipped. A half-written
  file keeps the last good answer.
- `codex login status` runs with `CODEX_HOME` set, a 3 second limit and the usual install places for
  `codex`; only its first state line is used and the text is thrown away. If it fails, the fallback
  is "Logged in" when `auth.json` exists.
- Files Keel writes for this feature: `config.json` (accounts), the two active-account files (0600),
  the shell block in your shell file (after Connect, with a backup), two empty folders (after
  Add account) and, only if you tick them, copies of commands, instructions and settings inside those
  new folders. Nothing else. (Global skills also makes links inside a new account's `skills/` folder, listed in
  the ledger; see the Library README.)
- `launchctl setenv` only runs when "Apps opened from the Dock use the selected account too" is on (off by
  default). Turning it on first saves what launchd had for both variables (if that cannot be saved, launchd is not
  changed); turning it off puts those values back and unsets the rest (`LaunchctlEnv.restoreCommands`), so a value
  the user or a login agent set before is never lost. It is done with an argument list, not a shell.
- No network.

## Performance and memory

- Reading the Claude email is a `stat` per account plus, only when the file changed, one read
  (and a login read less than 60 seconds ago is not read again for a timed refresh; `force` skips this).
  It runs at launch, while the panel is open (at most every 5 seconds), and right after you add or
  re-pair an account.
- `codex login status` runs at launch, right after you add, add back or re-pair an account, and
  while the panel is open at most once a minute (15 s while Settings is open): one process per
  account, on its own private queue (not the queue that writes the account files, so a slow `codex`
  never delays a switch), never on the main thread.

## Limits and next steps

- Terminals that are already open keep their account (an environment cannot be changed from outside).
- VS Code, Cursor and Windsurf keep the account they started with; Keel can restart them (after a
  confirm card) and offers it when the Dock setting is on or new terminals follow (an editor started
  by macOS runs your login shell, which reads the hook). When neither applies the switch message
  only says that running editors keep their account.
- With the Dock setting on and the shell hook not connected, Terminal and iTerm2 are apps too: a
  terminal app that was already running keeps the account it started with.
- `ZDOTDIR` is not supported for Connect (see above), and `/bin/sh` is treated as an unsupported shell
  because a login `sh` reads only `~/.profile`.
- "Open terminal as" is undone by anything that starts a new shell inside that window (see above).
- `launchctl` variables are forgotten at reboot; Keel sets them again at each launch.
- No automatic switching by folder, and no moving of tokens between profiles. No automatic switching to another
  account when a limit is reached either (a product decision: Keel must not encourage using several accounts to get
  past usage limits).
- Managed settings (`forceLoginOrgUUID`, `apiKeyHelper` from the organisation) apply to every folder and are not
  looked at. The Claude desktop app keeps its own sign-in and ignores Keel.
- A value Keel cannot read without running the shell (`CLAUDE_CONFIG_DIR=$XDG_CONFIG_HOME/claude`) is not guessed: no
  warning and no "keep it" for it.
- Two tools are built in (Claude Code and Codex). A third tool's folder variable would need: a field on `Account`
  (and its decoder), one entry in `AccountEnvironment.folderVariables` (the files, "Open terminal" and `launchctl`
  follow), its default-folder rule in `AccountRules.environment`, the pairing and proposal rules, a login checker
  like `CodexLoginChecker` (`CLILocator` already finds any program), and its words in `AccountText.statusLine`.

## How to test

`swift test` (needs Xcode): `AccountShellHookTests`, `AccountFilesTests`, `AccountMigrationTests`,
`AccountIdentityTests`, `AccountConfigTests`, `AccountNamingTests`, `AccountCopyTests`, `AccountEnvironmentTests`,
`ClaudeLoginTests`, `AccountSharedLoginTests`, `SignInTextTests`. The installer tests use a temporary home folder and an
installer that ignores the machine's own `ZDOTDIR` and `/etc/zshenv`.

## Old names

Installs made under the name Tend have old shell block markers. `ShellHookRules` recognises both the old Tend markers and the
Keel ones (`hasLegacyBlock`, `upgradeLegacy(in:)`), never writes the old ones, and treats a block with one old
and one new marker as damaged. The shell file is not touched at launch: Connect rewrites an old block in place
(no new backup), Disconnect removes either. Fish's own file (`tend-accounts.fish` under the old name) is handled by
`ShellHookInstaller`. The active account is exported as both `KEEL_ACCOUNT` and `TEND_ACCOUNT`.
