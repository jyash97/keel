# Keel: decisions log

Every product and engineering decision that shapes how Keel behaves, and why. Newest at the bottom of
each section. If you change one of these, add a line saying what changed and why instead of deleting it.

Format: **Decision**: why. *(where it lives)*

---

## Principles (apply everywhere)

- **No cloud, no hidden telemetry, and two kinds of network call.** Keel sends nothing anywhere except one
  small GET of a version file at most once a day (which carries nothing but the request itself, and which a
  switch turns off) and, only when the person turned it on, anonymous usage stats (see "Usage stats
  (opt-in)" below; off by default). No crash reports, no third-party SDK. It is described in the README privacy
  table, in "Licensing and updates (v0.8.0)" below and in `docs/PRIVACY.md`. *Changed in v0.10.0:* from v0.8.0
  to v0.9.1 Keel also made three public license calls to Dodo Payments (activate, validate, deactivate); they
  were removed when Keel became free (see "Free (v0.10.0)"). The v0.2-era promise of "one call per Mac, key +
  hashed Mac id" had been replaced by that, and is now simply gone. *(Updates, Analytics, all)*
- **Metadata only.** Keel never stores prompts, tool output, transcripts, terminal titles or file
  contents. Where it has to read a file that contains them (Codex session logs, `~/.claude.json`), it
  parses in memory and keeps only named fields. *(all)*
- **Nothing destructive without a list.** Every stop, quit, trash, prune or edit of a user file shows a
  confirm card that names exactly what will happen and the amount ("Stop 2 · 376 MB"). *(all)*
- **Old worktrees go to the Trash by default; Delete for good is a choice, behind the safety re-checks** (see
  "Permanent delete for old worktrees"). `node_modules` and kept-safe worktrees always go to the Trash. *(Workspace)*
- **Never touch credentials.** No Keychain, no OAuth tokens, no `auth.json` contents. Claude limits come
  from Claude Code's official status line, not from reusing its subscription token (Anthropic's terms,
  Feb 2026). *(Usage, Accounts)*
- **Low memory.** The SwiftUI view tree exists only while the panel is open; sampling is 2 s open,
  5 s closed under pressure, 15 s closed otherwise; caches are bounded and pruned. *(App, AppModel)*
- **Quiet until it matters.** Graphite and white; colour only for meaning and always paired with a word.
  *(DesignSystem)*
- **Quiet motion** (replaces "No animations at all", see "Motion (unreleased)"): motion only where it says
  something (where a thing came from or went, that a press landed, that a state changed), short (250 ms in,
  150 ms out), one ease-out curve with no bounce, only position, scale and opacity, and a plain fade with Reduce
  Motion. Nothing loops and nothing moves on an ordinary refresh. The popover itself still opens at once.
  *(DesignSystem/Motion.swift, popover.animates = false)* *Changed (unreleased):* until then the rule was "No
  animations at all: the user asked for none. State changes are instant; pressed buttons only change colour", with
  the first-launch introduction as the one exception. The owner asked for animations, so the rule became the
  motion rules below.
- **Whole visible shape is clickable**: every Button has a `.contentShape` (the user found tabs that only
  reacted on the text). No nested buttons. *(UI)*
- **Architecture**: KeelCore (rules + services, no UI frameworks, unit tested) → Features (view models,
  AppModel store) → UI (render only) + App (AppKit glue). Views never touch AppModel or KeelCore.
- **One folder per feature, a README in each.** In both targets every file lives in the folder of its
  feature, and the folder's `README.md` explains what, why, how, the files, safety, performance, limits and
  tests. The roles above (models, rules, services, view model, view) are kept as roles of files inside a
  folder, named in each file's header comment. A new README must be added to the target's `exclude:` in
  `Package.swift`. *(all)*
- **Swift 5.9 compatible**: no trailing commas before `)` (only Swift 6.1+ accepts them); written
  without a compiler on the build box, so every batch ends with a compile-only review.

## Process

- **Implement with Sonnet, review with Opus (and Fable when available), verify every finding with Opus
  before fixing.** Reviews must trace real-Mac behaviour end to end, not only "does it compile": the user
  found flicker, closing panels and broken Jump that compile-only reviews missed.

## Sessions and status

- **Hooks first, CPU second.** With Claude Code connected, status comes from hook events; without them, a
  CPU heuristic. *(SessionStateResolver)*
- **CPU status uses a 60 s quiet hold**: a waiting model uses ~0 % CPU, so single samples flickered. *(SessionActivity)*
- **Stable row order (oldest first)**: sorting by memory made rows swap every tick. Applies to every list. *(NowViewModel, MemoryViewModel)*
- **Hook events are matched to the exact Claude process by pid** (the script records its parent and
  grandparent), not by folder: two sessions in one folder got the same status. *(SessionAssembler, KeelScripts)*
- **The hook script stores only session id, folder, event name and the short "needs you" message**:
  the first version stored whole payloads, including prompts. Old event files are deleted on upgrade. *(KeelScripts)*
- **`idle_prompt` is Idle, not Needs you**: Claude sends it after ~60 s of no input; treating it as
  Needs you re-notified every idle session. *(SessionStateResolver)*
- **A question is seen through its own `PreToolUse`, not through Claude's Notification.** Claude Code's
  multiple-choice question (`AskUserQuestion`) raises a Notification only after ~6 s without typing, and
  with the kind `permission_prompt` and the text "Claude needs your permission" (Claude Code 2.1; a
  dedicated kind was announced, its name is unknown). Keel adds `PreToolUse` with the matcher
  `AskUserQuestion` to Connect (and to Connected profiles at launch) so the question is Needs you the
  moment it appears; the Notification after it carries the question's time (`"q"`) so it stays one event,
  one banner, "<agent> in <folder> is asking you a question". A question is never turned into Working by
  CPU (its answer fires `PostToolUse`) and never held back by "Answer permission prompts in Keel". Only
  the tool's name is stored, never the question's text. *(KeelScripts, SessionStateResolver, AgentNoticeRules)*
- **The approval guess ignores a CPU sample that reaches back before the prompt.** A sample is the average
  since the previous tick (15 s with the panel closed), so one taken a few seconds after a prompt measured
  the work that showed it; that turned prompts into "Working" and delayed their banner by a minute.
  Only a sample at least 17 s after the prompt's margin counts. *(SessionAssembler)*
- **Notification kinds that are news are not written** (`auth_success`, `agent_completed`,
  `plugin_notification`, `quota_auto_resume_disabled`): they overwrote a waiting prompt. Answers
  (`elicitation_response`, `elicitation_complete`, `quota_auto_resume_fired`) mean the turn goes on, not
  Needs you. *(KeelScripts, SessionStateResolver)*
- **After an approved prompt, the session returns to Working once the command starts; an interrupted
  turn (Esc) falls back to the CPU rule after 5 min.** *(SessionStateResolver, SessionAssembler)*
- **Codex "Needs you" is inferred, never guessed.** Codex writes tool calls to its session log before
  asking for approval (verified in openai/codex source), but never writes the approval request itself.
  So: an approval-capable call with no output and no command running for it = Needs you. Web search,
  image generation and tool search are never pending. *(CodexTurnRules, CODEX facts in ARCHITECTURE)*
- **Codex's shared background service (app-server daemon) changes everything**: commands run under the
  service, not the session. Keel matches commands by `CODEX_THREAD_ID` / `CODEX_TOOL_CALL_ID`
  (read from the command's environment, nothing else); if it can't tell, it shows a calm "Running a
  command or waiting for approval" with no notification. *(CodexCommandProbe)*
- **The Codex service is never a leftover while a Codex session, app, editor or open thread uses it,
  and "Stop this session" never includes it or other sessions' processes**: the daemon is a child of
  the first session, so stopping that session could kill everyone's work. *(LeftoverEngine, ReportBuilder)*
- **Session names come from the terminal tab title, read only after the first successful Jump** (so the
  background refresh can never trigger the Automation permission prompt), kept in memory only. Fallback:
  git branch from `.git/HEAD` (no git process). *(TerminalTitleReader, GitBranchReader)*

## Memory and leftovers

- **A leftover is idle AND abandoned** (Strays rules): idle = no CPU change for the threshold, no client
  on its port for the threshold, and nothing it started busy (stopping a wrapper also stops the dev
  server below it); abandoned = its agent or parent is gone. An orphan in a terminal tab that is still
  open (its terminal is shared with the tab's shell; macOS clears the terminal of a closed tab) and an
  orphan launchd started (no terminal, its own session leader) are not abandoned, unless their agent
  exited. The reason never says a terminal closed: Keel cannot know that. Guards (tmux, supervisors,
  Docker, services, system, Keel) are never offered. *(LeftoverEngine, AbandonRules, LeftoverGuards)*
- **Stopping is SIGTERM, then a separate Force quit after 3 s; identity (pid + start time + uid + name)
  is re-checked right before every signal.** *(ProcessStopper, StopPlan)*
- **Stop icons on rows instead of checkboxes + a Stop N button**: the user's request. *(MemoryGroups)*
- **"Idle for a while" reports long-idle processes even when their parent is alive** (≥ threshold,
  ≥ 200 MB), the user's request; nothing is stopped automatically. *(IdleReportRules)*
- **Go, Rust, Java/Kotlin added to leftover detection**; build daemons labelled "Build daemon";
  language servers only once their editor is gone. *(LeftoverClassifier)*
- **Docker: read-only, local engine only, never wakes a stopped engine, containers stopped one at a
  time and never in "Clean up all".** *(DockerService)*
- **Owner bar keeps distinct colours** even though the design spec used a grey ramp: the user asked for
  colours. *(Tokens, OwnerBar)*
- **Command lines are redacted** (`--token`, `KEY=...`, URL path secrets) before being shown or stored. *(ProcessClassifier, LibraryRedaction)*
- **The memory notification comes from the polled level, not from the kernel's event** (unreleased; the report was
  "when memory is elevated it doesn't show notification"). What the header and the menu bar call Elevated or Critical
  is `kern.memorystatus_vm_pressure_level`, read every tick. The event source was the only thing that notified, and it
  is unreliable: it never fires for a level that was already there at launch and may not be delivered at all. Both
  levels also shared the id `pressure` with one 10 minute cooldown, so a warning hid a later critical. Now
  `PressureAlertRules` decides from the polled level once per tick: a rise alerts (also the first reading after launch),
  Elevated to Critical always alerts, each level has its own cooldown and its own notification id
  (`pressure-warning`, `pressure-critical`), and a new rise counts after about a minute at Normal. The kernel event stays
  only to ask for an extra tick; it must not notify (it would double the alerts). "Warn me at" is unchanged.
  *(PressureAlertRules, AppModel+MenuBar)*

## Workspace

- **Git never runs repo-configured programs** (`core.fsmonitor=false`, `core.hooksPath=/dev/null`,
  submodules ignored); repos with repo-local filters are not inspected. *(Shell.safeGitConfig, GitFilterRules)*
- **Never delete a branch with unique commits; never the default branch.** Protected worktrees are
  removable only on explicit selection: stash first, rescue branch for detached HEADs, skip on any
  failure. *(ProtectedRemovalPlan, ProtectedWorktreeRemover)*
- **Prune removes only the records the user confirmed** (not a repo-wide `git worktree prune`, which
  could drop worktrees on an unplugged drive). *(WorktreeRecords)*
- **The last scan is cached on disk** (`workspace-cache.json`, tolerant decoding) so updates don't
  forget it; refreshed in the background. *(WorkspaceCacheStore)*

## Usage and the menu bar

- ~~**One badge per tool/account in the menu bar** (filled square = Claude, outlined = Codex, letter =
  profile initial), never company logos. At most 2 + "+N" so the notch can't hide it.~~ Replaced on 2026-12-07 by the
  next bullet (owner's decision 3).
- **The menu bar shows only the account in use (owner's decision 3, 2026-12-07).** One Claude badge and one Codex
  badge, both the active account's (its own Claude folder or a folder that is part of it; the Codex folder it uses),
  never "+N" and never another account's numbers. Badges stay monograms (filled square = Claude, outlined = Codex),
  never company logos; the letter is the account's initial only with two or more accounts ("C" with one), and the
  account colour (Settings > Appearance) likewise. Another account shows up only when it needs the person: the amber
  mark (any session that needs you, a permission request, a stuck subagent, an account on credits or paused by Keel,
  or notifications that can't reach the person) and the tooltip's first line ("Claude Code in api needs you (Work)",
  "3 need you"), which VoiceOver reads too. Why: two badges for one login, a removed account's badge, the active
  account's Codex pushed behind "+1", letters that change when an account is added; the owner asked "when I switch to
  Personal, show only that account's Claude and Codex". The Now tab still lists every account (folded to one line
  each). *(AppModel+MenuBar.menuBarProviders, UsageProviders)*
- **"Waiting for you" holds everything that needs the person (owner's decision 4, 2026-12-07).** At the top of the Now
  tab: the permission requests (with "Answer permission prompts in Keel") and every session that needs the person (a
  question, a permission prompt in the terminal, a subagent that may be stuck), from every account, the account named
  on the row only with two or more accounts. Account cards keep a count ("1 needs you, above"), and the folded line of
  another account says it too, so a session that needs you is never below a chart or behind a fold. A session whose
  permission request is in the block is listed once (the request). Above the block, one line each says what keeps Keel
  from telling the person at all: notifications off / no banner / never allowed (once per state, with its fix and a
  close button), a folder where Show limits and status is off while Claude Code runs there (Turn on), a folder whose
  question entry could not be added. The menu bar tooltip says the same. *(NowViewModel.accounts/noticeLines,
  AppModel.waitingSessions, NoticeGaps)*
- **One rule for saying an account's name (2026-12-07).** `NoticeNames.accountName`: a folder of the only account has no
  name to say (the card is "Claude", the tooltip "Claude: 5-hour 41%", Memory leaves it out, notifications say
  "Claude"); with two or more accounts it is the account's name (`AccountText.displayName`, so "Default" never shows);
  a folder no account owns always says its own name, so its numbers never pass for the account's. The menu bar, the
  Now tab, Memory, Skills, resets, credits, the usage chart and the pause notification all ask it. A folder set to
  Ignore gets no card, no badge, no Turn on and no Skills listing; its sessions are under Other sessions.
- **Codex limits come from its session logs**, newest files first until one has limits; last known
  numbers are kept ("as of …"). The row follows the Codex that is running. *(CodexLimitsReader)*
- **Silent reset detection from existing numbers only; no polling. The user's choice, 2026-10-23.**
  OpenAI has been resetting Codex usage limits early without warning, and the user asked to be told.
  Asked how, the user chose: use the usage and limits Keel already reads, and catch abrupt resets from
  them. So there is no new network use, no new process and no credential. Keel keeps the last numbers it
  saw per account and window (Codex: the folder it read; Claude: the profile folder) and compares them
  with the next ones: an **early reset** is a drop of 10 points or more, seen more than 5 minutes before
  the window was due, with a really restarted window (a new reset time, none, or 2% or a tenth of
  before, the last two only after a second reading confirms them); a
  **scheduled** one is the same drop seen at or after the due time (history only, announced only on
  request). Guards against false alarms: a known difference in account, `plan_type`, `limit_id`, window
  length or login tag means no event (a side that leaves a field out keeps the last known value);
  older data never replaces a snapshot; stale readings are skipped; one event per account and window per
  30 minutes. The
  cost of "no polling" is stated in the copy: Keel learns of a reset only when Codex or Claude next
  reports usage, so it says what it read and when ("Still 72% at 1:05 pm, 0% by 4:40 pm"), never an exact time. Snapshots survive a
  relaunch (`limitSnapshots.v1`, `limitResetHistory.v1`: numbers, dates, folder and label only), so a
  reset while Keel was closed is still caught. Snapshots are kept per Codex limit bucket (`limit_id`)
  because Codex writes the numbers of whichever bucket the last turn used; since the review that
  followed, only the default bucket (`codex`) is tracked. The Codex line timestamp
  (`timestamp` of the rollout line, checked against codex-rs) is when the numbers were true.
  *(ResetDetector, ResetTracker, ResetHistory, ResetNotice, LimitResetStore, CodexLimitsReader, AppModel+Resets)*
- **Reset detection knows the login without credentials (2026-10-24).** Claude: a 12-character SHA-256
  prefix of the `oauthAccount` email Keel already reads. It is also read while the panel is closed, but
  only when a profile's numbers could make an event (reset detection reads it on demand, see Usage).
  Codex: the `stat` modification time of `<CODEX_HOME>/auth.json`, never opened. A change starts again
  from the new numbers (no event). Accepted cost: a Codex reset seen across a sign-in or token refresh is
  not announced.

## Library

- **Read-only, no network.** Inventory of skills, MCP servers, plugins, commands, hooks across Claude,
  Codex, Gemini, Cursor. `~/.claude.json` is read in memory only for MCP entries and only when it changed. *(Library)*
- **Lockfile with SHA-256 hashes, identity by profile folder (not label)**: renaming a profile must not
  turn everything into New + Missing. *(LockfileRules)*
- **Security scan tuned for near-zero noise**: code in README examples isn't flagged; real
  download-and-run, uploads and secret reads are. *(SecurityScanRules)*
- **Plugins come from `installed_plugins.json`**, not folder scans. *(LibraryReaders)*

## Accounts

- **Switching uses separate folders (`CLAUDE_CONFIG_DIR`, `CODEX_HOME`), never credential swapping.**
  Claude Code keeps one sign-in per `CLAUDE_CONFIG_DIR` (a Keychain entry named after a hash of the path as written;
  unset is its own entry), Codex one per `CODEX_HOME`. When two folders report the same email, the same account was
  signed in twice (from a terminal of the other account, or through a global variable): Keel says so and offers
  "Sign in again in <account>" (a guarded `claude auth logout; claude auth login`), instead of blaming Claude Code. *(Accounts)*
- **Keel checks the real login and names what overrides it, read-only (2026-12).** `claude auth status --json` per
  account (only `loggedIn` and `authMethod` kept; at most every 10 minutes, only where `.claude.json` exists),
  `claude --version` once per launch (below 2.1.88: one quiet line), and one note when `ANTHROPIC_API_KEY` and the
  other credential variables are set in a shell file or `launchctl`, or an `apiKeyHelper` in an account's settings.json.
  Never a value, never an unset. *(ClaudeAuthStatus, AccountEnvironmentScan)* *Changed (unreleased):* kept now are
  `loggedIn`, `authMethod` and, in memory only, the email, which corrects a stale `.claude.json` in the shared-login
  warning. A check is never stopped early: Keel waits 30 s, then leaves it to finish. On a timer only from 2.1.317
  (older versions could exit before a slow token refresh was saved and sign the folder out; there only an opened row
  asks), every 30 minutes at most and never while that account has a Claude session running; still only where
  `.claude.json` exists. *(ClaudeLoginRules, AppModel+AccountDetails.scheduleClaudeLoginChecks)*
- **Sign-in lines never tell anyone to sign in from their own terminal (unreleased).** A terminal the user opened may
  run as another account, and the sign-in lands in whatever folder its `CLAUDE_CONFIG_DIR` names. Every sign-in runs in
  a terminal Keel set to the account (and checks the variable there before it starts), or through Copy sign-in
  command, which sets the folder on the command itself; and each one says the browser decides which Claude or ChatGPT
  account signs in. While Claude Code keeps one sign-in for every folder (older than 2.1.88), Keel offers Update Claude
  Code instead of a sign-in. *(TerminalCommandRules.claudeLoginCommand, ClaudeLoginText, NewAccountCard)*
- **The user's own `CLAUDE_CONFIG_DIR=~/.claude` is kept on request, as written.** Unsetting it for the default account
  would move those terminals to another Keychain entry; the shell hook's card warns and offers "Turn on and keep it"
  (`Config.defaultAccountKeepsConfigDir`), which exports exactly the user's text everywhere Keel writes the default
  account. Folder paths are normalised for MATCHING only (trailing slashes, `//`), never for what Keel stores or exports.
  *(AccountRules.environment, ProfileDiscovery.matchKey)*
- **The folders of one account share one limit pause** (its own folder and the folders the person counted as part of
  it: a copy of the pause per guarded folder, announced once, Resume on any resumes all). Never another account's
  folder, even one that seems signed in to the same login (see "Data per account only; guesses only warn" below).
  **No automatic switching to another account at a limit**: Keel must not encourage using several accounts to get past
  usage limits. *(SessionLimitRules.expandingAccountFolders, FolderRoles.folderGroups)*
- **The switch changes new terminals (via a marked shell block, added only on Connect, backed up first),
  "Open terminal as" tabs, and optionally Dock-launched editors (launchctl), the user's choice. No
  auto-switch by folder** (the user did not choose it). *(ShellHookRules, LaunchctlEnv)*
- **bash: never create a `~/.bash_profile` that hides `~/.profile`; zsh: respect ZDOTDIR.** *(ShellHookRules)*
- **The shell line uses `if [ -f … ]; then . …; fi`** so a missing file never leaves an error status. *(ShellHookRules)*
- **Keel asks the user to name a setup it found instead of naming it silently (user request 2026-10-24); only the label changes.**
  A confirmation card ("Name your current setup") shows for any account whose name Keel chose ("Default", or the
  folder-derived label). Name chips: Work, Personal, an organisation from the email domain (personal mail providers
  skipped), the current name. The id, the folders and the logins never change; the email is display and chip only and
  is never saved. *(AccountRules, SetupNaming, NameSetupCard)*
- **Add account can copy skills, commands and subagents, global instructions and (opt-in) settings.json from the
  current account, once (user request 2026-10-24).** Sign-ins, history and MCP servers are never copied, at any depth;
  nothing is overwritten or merged; a source or destination outside the two account folders is refused; a copy over
  200 MB asks first. "Found on this Mac" Add does not copy. *(AccountCopyPlan, AccountCopier, AddAccountCard)*
- **The Add account copy follows links (2026-10-24).** What a link points at is copied as real files, with the
  never-copied filter, the size count and a loop guard, so the new account never shares a file with the old one. A
  link that is broken, points into the new account, or points at an account folder or a folder holding one is not
  followed. A link to a never-copied name is left out. This replaces "copyItem keeps symlinks" in the addendum.
  *(AccountCopyPlan.linkDecision, AccountCopier)*
- **A copied settings.json leaves out Keel's own hooks and status line (your own status line is put back) and
  key-like entries (apiKeyHelper, awsAuthRefresh, awsCredentialExport, otelHeadersHelper, mcpServers, env names with
  KEY/TOKEN/SECRET/PASSWORD/CREDENTIAL/HEADERS).** Connect the new account on its own. The hooks come out through the
  same code Disconnect uses. *(AccountCopyPlan.settingsForCopy, ClaudeSettingsEditor.disconnect)*
- **Upgrade to 0.5.3:** non-default accounts whose folder has a saved profile label count as named; the naming card
  asks only about names Keel chose. Done once (`Config.confirmedNamesSeeded`). *(AccountRules.seededConfirmedNames)*
- **One login, one account (owner's decision 1, 2026-12-07).** Claude folders signed in to the same Claude login
  should be one account everywhere: the switcher, the menu bar, the Now tab, Memory, Skills and pause/resume, once the
  person says so (Keel offers it; it never assumes it). A second folder on a login is "part of" that account (`Config.linkedFolders`, any account, not only `~/.claude`'s: "Same as Default" is
  now "Part of <account>"). One rule says what a folder is (`FolderRoles.role`: account, part of, ignored, not chosen),
  and every screen asks it through `AppModel.folderRole` / `owningAccount(ofClaudeFolder:)` / `claudeFolders(of:)`.
  Ignore is stored (`Config.ignoredFolders`) so it is not the same as "not chosen yet". "Show limits and status" on an
  account covers its parts too, behind the same confirm card (each settings.json listed). The "part of" link only
  changes Keel's list: no folder, sign-in or setting is touched. Accounts that Keel 1.0.0 made from two folders of one
  login get **Count <account> as part of <account>** (Settings' shared-login warning, and the setup's folders step
  once after the update: "Part of" ticked on that account's row, Continue shows the same card), each behind a confirm
  card. No automatic switching anywhere. *Changed (2026-12-08):* the separate one-time folders review
  (`Config.foldersReviewed`) is gone; see "Setup steps are remembered one by one".
  *(FolderRoles, AppModel+FolderRoles, AppModel+AccountDetails.requestCountAsPartOf, AppModel+Onboarding folders step)*
  Until the person confirms "part of", two accounts are two accounts: see the next bullet.
- **Data per account only; guesses only warn (owner's request, 2026-12-07).** Every account shows only what ITS OWN
  folders report: its own Claude folder plus the folders the person explicitly counted as part of it
  (`Config.linkedFolders`). Usage numbers, reset times, the 14-day chart, the credits line, the Now card, the menu bar
  badge and limit pauses are keyed by those folders (`AppModel.usagePartOfFolders` = `ClaudeFolderLinks.targets`;
  `FolderRoles.folderGroups` for pauses). Nothing is ever merged, borrowed or grouped by a GUESSED identity (the email
  in `.claude.json`, `claude auth status`, `AccountRules.sharedLoginGroups`). The guess still drives the shared-login
  WARNING in Settings ("Work and Personal are signed in to the same Claude account", with **Count X as part of Y** and
  **Sign in again**) and the upgrade review: a warning may use the guess; data never does. An account whose status
  line is not on shows no numbers at all, never another account's: its card says "Keel can't see Personal's usage
  yet. Turn on to show its limits." with one **Turn on** for that account's own folder (a folder Keel has not listed
  yet is turned on as it is, never the current account's instead), and its folded line says "usage not on". Each
  account's "Signed in as" line comes from its own folder (`<dir>/.claude.json`, `~/.claude.json` for `~/.claude`;
  `claude auth status` with its own `CLAUDE_CONFIG_DIR`, unset for `~/.claude`), so two accounts showing one email is
  the truth, and the warning explains it. A truly shared login still pauses each account from its own status line.
  Codex numbers belong to the Codex folder and the accounts that use it, never to another by guess. Why: a friend
  without Keel's status line in Personal saw Default's numbers, reset times and sign-in on Personal's merged card and
  could not tell that Personal's usage was not on. This supersedes the identity-based card merge ("one card for two
  folders on one login"), the identity-based usage keys and the pause expansion to folders on the same login (the
  2026-12-07 review). History recorded before this under a merged key stays under the first account's key.
  *(AppModel+UsageHistory.usagePartOfFolders, NowViewModel.accounts, SessionLimitRules.expandingAccountFolders,
  StatusLineText.usageOff, AppModel.requestTurnOnLimitsAndStatus)*
- **No account UI until a second account (owner's decision 2).** With one account there is no header pill, no
  dropdown, no "Account" / "Open terminal as" menus, no terminals switch (unless it is on), no "Your accounts" plural,
  no colour dot and no account name in card titles: every view asks `AppModel.showsAccountUI`. Adding the second
  account asks for both names (the Add form, or a found folder's naming card), so two accounts never sit side by side
  as "Default" and "Work". *(AppModel+FolderRoles.showsAccountUI, AccountsViewModel, AccountsSettingsSection)*
- **`~/.claude` is named from its login; "Default" never shows (owner's decision 8).** The organisation of the
  signed-in account (`organizationName`, unless Claude named it after its owner; else the email's domain), else
  "Personal" (else "Claude" when another account has that name), and only while the person never named it. Every
  name on screen is `AccountText.displayName`, which shows a saved "Default" as "Personal". It is still permanent: the
  "Always kept" tag and one sentence everywhere: "Keel always keeps this folder: you can rename it, not remove it. Keel
  never moves or deletes anything in it." An older Keel let it be removed; it is put back at launch
  (`AccountRules.ensuringDefault`). This replaces "Default" in the naming bullet above. *(AccountRules.loginRename,
  AccountText.displayName, AccountText.alwaysKeptLine)*
- **A Claude folder the shell points at is found even before a session ran there.** `ProfileDiscovery` reads the
  `CLAUDE_CONFIG_DIR` the user's own shell files set (any name, not only `~/.claude-*`; at most every five minutes, the
  folder path only), so the setup and Settings can ask about it. *(ProfileDiscovery.shellConfigDir)*

## Panel behaviour

- **The panel closes on a clear outside click, Esc, the icon, a Space switch, or an action that brings
  another app forward. It does not close on "lost focus"**: macOS takes focus from menu bar apps on its
  own and the panel closed while in use. Focus returns to the previous app. *(StatusItemController)*
- **Quit lives in Settings, the right-click menu and Cmd-Q** (no Dock icon means no app menu). *(StatusItemController)*
- **Appearance defaults to Match system** (the theme control is in Settings > Appearance). *(AppearanceResolver)*
- **Keel's own memory and disk use are always visible** under Agent Awake. *(PanelView)*

## Agent Awake

- **Lid-open only by default.** It holds an idle-sleep assertion; closing a MacBook lid sleeps it unless
  lid-closed mode (below) is running. The footer says so, and after a sleep that interrupted work Keel
  explains what happened and suggests lid-closed mode or clamshell mode. *(AwakeRules, AgentAwakeController)*
- **Safety pauses**: off after 4 h (or the lid-closed hours, up to 8, when that setting is on), at serious
  heat, at the battery floor, or after 10 min of no agent work.
- **Lid-closed mode is built (v0.5.0), opt-in, with the admin password.** The user explicitly asked for it
  and approved the version that asks for the password and has a watchdog that always restores sleep
  (2026-10-22). It runs `pmset -a disablesleep 1` as root through the macOS password prompt
  (`do shell script ... with administrator privileges`), then a detached watchdog that restores sleep on
  every exit path. Rules that came with the approval: the root script is a constant compiled into the app,
  never a file; only validated integers and one validated, quoted path are interpolated; every exit path
  re-enables sleep; the prompt appears only after the setting is on and the warning card was accepted.
  No signed privileged helper tool and no always-running daemon (rejected: more machinery and more to
  trust for a feature that runs a few hours at a time). *(LidModeRules, LidModeCommand, PmsetParser,
  AppModel+LidMode, PrivilegedRunner)*
- **A boot-time restore file: the user's choice, 2026-10-22 (U1, option b).** `pmset -a disablesleep 1` is
  stored on disk and macOS applies it again at every boot, so a crash, a power loss or a `kill -9` of the
  watchdog would leave the Mac unable to sleep (lid closed, low battery, overheating) until someone
  noticed. Two options were put to the user: (a) Keel remembers the run (`lidRunOpen`), notifies at the
  next launch and shows a card that cannot be dismissed; (b) option (a), plus the same admin prompt
  installs one constant LaunchDaemon that restores sleep at the next startup, and a normal end of the run
  removes it. **The user chose (b).** This reverses the earlier "nothing is installed" rule for exactly
  this one file. Its terms: the plist text is a literal in the root script, so no variable and nothing
  from the user's Mac reaches it; root writes it only into `/Library/LaunchDaemons` and only if that is a
  real folder (not a symlink) owned by root that group and others cannot write, atomically (`mktemp`,
  `chown root:wheel`, `chmod 0644`, `mv`), and exits 8 before touching sleep if that fails; it is written
  after the busy check and before `disablesleep 1`; it is removed only after `pmset -g` reads
  `SleepDisabled 0` (a write that did not land keeps it); a SIGKILL keeps it on purpose; the "Restore
  normal sleep" command removes it as well. Costs we accept and state: macOS 13+ may show "Background Items
  Added" and list the item under Login Items (switching it off disables the net; whether it notifies on
  every run is to be checked on a Mac); a leftover file would undo a deliberate `disablesleep 1` at the
  next startup. Option (a)'s notification and firm card stay as the second net. *(LidModeCommand,
  AppModel+LidMode, Config.lidRunOpen)*
- **The root shell never inherits Keel's environment.** `do shell script` starts `/bin/sh -c` with its
  parent's environment, and bash run as `sh` imports functions (`BASH_FUNC_*`) and honours `SHELLOPTS` and
  `PS4`. So the prompt runs in a child `osascript` with a minimal environment, and the command itself
  starts with `env -i`. NSAppleScript was dropped: it is main-thread only, `with timeout` does not govern
  `do shell script`, and it left the queue blocked after a "timeout". *(PrivilegedRunner, LidModeCommand)*
- **Liveness is a heartbeat, acted on twice.** The watchdog touches its pid file every pass; Keel calls it
  alive when the pid answers `kill(pid, 0)` and the file is under 75 s old, and acts on "gone" only after two
  reads in a row. One slow `ps` used to be enough to end a healthy run. *(LidModeService, AppModel+LidMode)*
- **After a normal end with the lid closed, sleep now** when macOS would have slept on lid close
  (`AppleClamshellCausesSleep`): turning `disablesleep` off does not re-check the lid. Never from the TERM
  path. *(LidModeCommand)*
- **Heat on every Mac.** `pmset -g therm` prints no level on Apple silicon, so the watchdog also reads
  `notifyutil -g com.apple.system.thermalpressurelevel` and stops at 2 (heavy), the level Agent Awake calls
  serious. A "Thermal Warning Level = 0" is normal. *(LidModeCommand, PmsetParser)*
- **Prompt cadence.** A cancelled or refused prompt is not asked again until agents have been idle for 10
  minutes; two cancels in a row, or a failed start, hold it until the setting is toggled. *(AppModel+LidMode)*
- **A run never outlasts Agent Awake's own limit,** and the time limit is reported before "Agent Awake
  off". The battery stop is "at or below the floor", like Agent Awake and starting. *(LidModeRules)*

### v0.5.2: silent limit resets

See "Usage and the menu bar" above: reset detection from the numbers Keel already reads, no polling.

### v0.5.1: the Codex service group, and Quit

- **Codex service children are explained and grouped. One bulk stop for idle dev servers and stuck
  installs, confirm-listed, re-checked at confirm, only for commands started by a Codex tool call
  (`CODEX_TOOL_CALL_ID`); MCP servers and other service-owned helpers are never offered. A connected browser
  tab counts as use.**
  The 10 GB under "Codex background service" was real but unreadable: one "Process" row per node, no
  folder, no port, no idea which Codex task started it. What the service starts is grouped into one row
  per direct child of the service (a "command tree": `npm run dev` -> node -> next-server), named by kind
  (the `LeftoverClassifier` kinds, plus the new "Package install"), with its port (listen sockets of any
  process below the service), its folder, one total, and "Started by Codex in ..." from the root command's
  `CODEX_THREAD_ID` (the same two variables the approval probe already reads; no other value is read).
  The "over 4 GB" flag and the red bar are for the service's own memory only. Idle means no process of
  the tree used 1% CPU for the idle threshold, and idle trees feed "Idle for a while" and the Now summary
  (the engine never looked below the service). The bulk button never includes the service, an MCP server
  or other helper the service started itself, or a tree a Codex task is using now (a pending call id, or a
  conversation with any pending call: `write_stdin` polling has other ids). Checked against the Codex
  source: only a model command (`exec_command`) carries `CODEX_TOOL_CALL_ID`; a user `!cmd` has only the
  thread id, and MCP servers from the config and the code-mode host have neither (their environment is
  cleared). So the button lists a tree only when the id was read from its root (an unreadable environment
  is never bulk-stopped), nothing in it is protected, and it is an idle dev server or a stuck install. It
  stops through the usual StopPlan path (SIGTERM, identity re-check, Force quit for survivors) after a card
  that lists each tree, and the trees are looked up again in the current report when the card is
  answered. An ESTABLISHED socket on one of the process's own listening ports (a browser tab) counts as
  use, so an open tab keeps a dev server out of the list; outbound connections do not. Processes below the
  service are never leftovers (the trees own idle reporting for them).
  "Possibly stuck" is only words: libproc gives no network byte counts, so it compares the number of
  established connections over time. A fresh Keel knows an idle time only from the moment it first sees
  the process (unless it is old and has used almost no CPU), so "idle 3 h" appears after Keel has watched
  for the threshold. Idle clocks below the service survive a Keel relaunch when the process used under 1 s
  of CPU in between (saved once a minute in `UserDefaults`: pid, start time and two numbers each; used once
  at the first scan; a CPU-time-versus-age guess was rejected, because an average says nothing about
  recency).
  *(CommandTree, CommandTreeBuilder, CommandTreeRules, LeftoverEngine, MemoryViewModel+Service)*
- **Quit verifies, then offers Force quit.** Quit and Force quit act only on the main process Keel
  identified (bundle id -> registered pid, checked by pid + start time); freed memory is what actually
  ended. `terminate()` only asks, and matching "the first process with that bundle path" could pick a
  helper. Quit now picks the main process (the one macOS lists for the bundle identifier when it is one of the
  app's own executables, else the executable named like the bundle; its identity travels in the report,
  uncapped), asks that pid, and 5 seconds later checks whether it is gone: a toast with the memory that
  really ended, or a card with Force quit (confirm, identity re-checked, `forceTerminate()` on that process
  only) and "Leave it". The platform answers sent, not found or refused, and each has its own toast. A newer
  Quit, a running stop or another app's card is never overwritten, and a card goes away when the app quits. Whether Quit is offered is a pure rule, `QuitRules.canOfferQuit`: never for
  system paths, system app names or identifiers, XPC services, helper apps or a group with no main app.
  Terminal and iTerm2 add "Sessions running in it will end." and list the hosted sessions. Note that Apple's
  own Terminal lives under /System, so it gets no Quit button (the old rule already said so).
  *(QuitRules, PlatformServices, AppModel+Stop)*
- **Global skills.** Global skills via ~/.agents/skills + links; project skills stay in place (linked); nothing written to AGENTS.md/CLAUDE.md (user choices 2026-10-25); skill copy removed from Add account.
  Checked first: Codex reads `~/.agents/skills` and follows symlinked skill folders; Claude Code reads
  `<claudeDir>/skills`, follows symlinked skill folders, and does not read `~/.agents/skills`, so each Claude
  account gets one link per skill. Every link is in a ledger and only ledger links that still point where
  recorded are ever removed or repaired.
  *(GlobalSkillsRules, GlobalSkillsPlan, GlobalSkillsService, GlobalSkillsLedger, AppModel+GlobalSkills)*
- **Global skills review (2026-10-25).** Make all pre-ticks only skills whose last git change is the user's (global/system `user.email`; never-committed counts as the user's), no network; sync links only Keel-made or once-approved entries without a critical finding; one confirm card lists every link for every action; a global skill overriding a differing project copy is stated, not blocked; only accounts in Keel get links.
  *(GlobalSkillsOwner, GlobalSkillsService, GlobalSkillsPlan, AppModel+GlobalSkills)*

## Session limits (v0.7.0)

User's choices (2026-10-29), given before the work started:

- **Pause means "stop before the next step", with a Resume button in Keel.** The agent finishes the step
  it is on, then stops and says why. Keel never kills a process and never types into a terminal.
- **Three triggers**: the 5-hour limit, the weekly limit, and a budget per conversation. Each can be off.
- **Both tools**: Claude Code and Codex.
- **The numbers**: the limit percentages Keel already reads; Claude Code's budget is dollars
  (`cost.total_cost_usd`), Codex's budget is tokens.
- **Opt-in, default off**, behind a confirm card that lists every file that will be edited, with backups.

Design decisions that follow from them:

- **The mechanism is a hook script that reads a tiny file.** `keel-guard.sh` runs as `PreToolUse` and
  `UserPromptSubmit` in both tools and looks for `guard/claude-<key>`, `guard/codex-<key>` or
  `guard/session-<id>`. It is plain `sh`, has no `jq` and no network code, and never writes. With no file it
  prints nothing and exits 0 (about 3 ms). Keel writes and removes the files; the script only reads them.
  Rejected: a long-running daemon or socket (more to trust and to keep alive), editing `settings.json`
  to deny tools (a stale entry would block the agent after a crash), signals or `kill -STOP` (they stop
  work in the middle of a step, which can leave files half written).
- **Every pause expires by itself.** Line 1 of a guard file is its expiry: the window's reset time or 10
  minutes from now, whichever is sooner, renewed while less than 5 minutes remain. All files are deleted at
  launch, at quit, when the feature is turned off, and one by one on Resume or when the pause ends. A crash
  or a force quit therefore cannot leave an agent stuck for more than 10 minutes.
- **Claude Code is stopped with `continue:false`, Codex with `deny`.** Claude Code honours
  `continue:false` + `stopReason` (the turn ends and the user sees the reason) and a `deny` decision on
  `PreToolUse`; on `UserPromptSubmit` it gets `continue:false` + `decision:block`. Codex does not support
  `continue:false` on tool calls, so it gets `deny` with "Do not retry. Stop now and tell the user." and, for
  a prompt, `{"decision":"block","reason":...}`. The reason is one sentence of at most 280 bytes made of the
  tool, the account name and numbers; it never contains a path or conversation text.
- **Claude Code budget = `cost.total_cost_usd` from the status line.** It is Claude Code's own running
  estimate for the conversation, so Keel does not guess prices. The `context_window.total_*_tokens` fields
  are not cumulative (they describe the current context), and transcripts are never read, so tokens are not
  a usable Claude budget. A status line without `cost` means no budget pause for that conversation.
- **Codex budget = blended tokens from the rollout's `token_count`**: `info.total_token_usage` as
  (input - cached input) + output, with a missing cached count read as 0; when only `total_tokens` exists, that
  is used. This is the number Codex itself shows as tokens used, and cached input is nearly free. It is
  parsed from the tail Keel already reads, so there is no new file access. After a Keel relaunch the total
  is unknown until a `token_count` line is inside the 64 KB tail.
- **A Codex conversation is paused only when Keel is certain which one it is.** The Codex thread id
  (lowercased) is the `session_id` Codex's hooks receive. It is used only for a file the session has open or
  an anchored match, never for a folder guess; a wrong guess would pause the wrong conversation.
- **Resume covers "until reset time".** A resumed window stays resumed until its reset time; a different
  reset time (more than 5 minutes apart) is a new window and can pause again. With no reset time the resume
  holds until usage is 10 points under the threshold (or 8 days). A resumed conversation is never
  budget-paused again (the user said "I know"). Resume covers every window that held the pause at that
  moment. When both windows are over, there is one pause for the account, worded for the weekly one.
- **A resume covers its line, not a higher one (2026-11-18).** Resume at 91% with the line at 90, then
  "Pause at 95%": the same window pauses again at 95% (the person set a new line after resuming). A lower line
  is still covered. `WindowResume.threshold` records the line; a resume saved without it covers any line, as
  before. Before this, a raised line did nothing until the window reset.
- **Only connected Claude Code profiles are watched.** A profile that is not Connected supplies no limits
  or cost, and a pause shown for it would enforce nothing. Settings lists it as "Connect to watch".
  Disconnect removes the guard hooks with the status line and the other hooks.
- **The script is installed on demand.** Connect alone writes two scripts as before; `keel-guard.sh` is
  written only when Session limits is turned on, and refreshed on a Keel update only if it already exists.
- **Codex hooks go in `<CODEX_HOME>/hooks.json`.** Codex runs a hook only after the user trusts it with
  `/hooks`; Keel cannot see whether that happened, so the card, the README and Settings say so. A missing
  Codex folder is not created. Whether a Codex build needs a feature flag for hooks is not verified.
- **One backup per file, made once.** `hooks.json.keel-backup` is written only if there is none. For
  `settings.json` the Connect backup counts; `addGuard` makes a backup only for a profile that was never
  connected and has none.
- **Settings are plain integers with 0 = off** (`fiveHourPercent` 90, `weeklyPercent` 90,
  `claudeBudgetUSD` 0, `codexBudgetTokens` 0), snapped to the offered choices. Both budgets default to off
  because a budget a user did not choose would be the surprise.
- **Codex limits are watched for the one folder Keel reads** (the same rule as the Codex usage row);
  per-conversation budgets cover every certain conversation. Disabling cleans the folders Keel knows
  (profiles, account Codex homes, `~/.codex`) and the ones it remembers having edited.
- **One notification per pause**, deduplicated by a key (target, window, reset time) kept 24 hours and saved,
  so a relaunch does not announce the same pause again. The text is the sentence the agent prints.
- **The guard is reconciled whenever the set of accounts changes** (and on the first tick of a launch): the
  hooks are added to every Connected Claude profile and existing Codex folder, and removed from folders Keel
  added them to earlier that are no longer on the list (remembered in `sessionLimitGuarded.v1`). It replaced
  "repair once per launch", which missed new accounts, unpaired Codex folders and Codex-only Macs. A file that
  already has the hooks is not touched.
- **A pause is made only where the guard is in the file.** A running `CODEX_HOME` that is not one of the user's
  accounts is never paused and its `hooks.json` is never edited (the user never saw it on the confirm card).
- **Guard file names use a one-to-one key** (`_` -> `_u`, `/` -> `_s`, space -> `_w`), for the guard files only.
  `Paths.origKey` (status-line files, `orig-statusline`) keeps its older scheme, in which `/a_b`, `/a/b` and
  `/a b` collide; that is a documented pre-existing limit. Guard files are deleted at every launch and quit and
  the script is rewritten on update, so the new key needs no migration; an old script meeting a new file name
  simply finds no file and allows the call.
- **The words say what Resume does.** The agent has ended its turn when it is stopped, so Resume removes the
  pause and the user sends the agent a message to continue. The reason sentence, the Now tab and the README say so.
- **Numbers freeze while paused, so they get a bound.** A window with no reset time and numbers older than the
  window (5 h / 7 days) is ignored; the card says "as of ..." after an hour. Not built: checking that the
  Claude login is still the one the numbers came from (listed as a limit).
- **Removing the guard changes only Keel's entries.** A file without the guard is returned untouched (an empty
  `hooks` table or an empty event list of the user's stays), and a file Keel cannot read is only an error when
  it mentions `keel-guard`.
- **Codex notifications say "Keel asked Codex to pause"** (until 2026-12-07: "to stop"), because Keel cannot see whether the hook was trusted.
- **The notify key buckets the reset time to 15 minutes** (Codex can report only "resets in N seconds", so the
  time can move by seconds), and a key whose pause still holds is never forgotten.
- **`KEEL_GUARD_OFF=1`** in an agent's environment skips the guard for that run (an escape hatch for the
  user, documented in Settings and the README).
- **Resume is applied on the work queue** (it is serial with the tick), from the inputs of the last tick,
  so the file is gone before the next tool call; a tick already in flight can bring the card back for one
  refresh, and then the saved resume holds.

## Licensing and updates (v0.8.0)

**Superseded in v0.10.0.** Keel is free now: the trial, the license key, Dodo Payments, the seat counter and
everything under "Selling" and "Licensing" below were removed (see "Free (v0.10.0)"). Only the update notice
stays; its code moved to `Sources/KeelCore/Updates` and `Sources/Keel/Updates`. The decisions below are kept
as the record of what v0.8.0 to v0.9.1 did and why. Two more were reversed later: releases are signed with a Developer ID and notarized
since 1.0.3, and Keel installs a new version itself when you click Update now.

Code (until v0.9.1): `Sources/KeelCore/Licensing` (rules, text, Dodo protocol, file store, update rules) and
`Sources/Keel/Licensing` (AppModel extensions, view model, Settings section, cards). The details were in
both READMEs; the decisions are here.

**Selling**

- **Dodo Payments, one product, $15, no subscription.** Dodo is the merchant of record (tax, invoices,
  payouts) and generates the license keys, so Keel needs no server of its own. *(docs/PAYMENTS.md)*
- **The first 100 licenses cost $8.99 with the code EARLY100.** The cap is enforced by Dodo (usage limit 100 on
  the discount code), not by the app. The app shows the code with a Copy button when the build has one
  (`DODO_EARLY_CODE`) and shows nothing when the build has none, so ending the offer means clearing `DODO_EARLY_CODE` in `.env`
  for the next build and a one-line change on the website. *(LicenseText.earlyLine)*
- **A key works on up to 3 Macs and never expires.** The limit is Dodo's activation limit (3); the app only
  reports Dodo's 422 as "already active on 3 Macs" and offers **Deactivate this Mac** to free a slot.
- **14-day free trial, no account, no card.** The trial starts the first time Keel runs after the update.
  Everything works during the trial.
- **No refunds.** All sales are final; the trial is how a buyer evaluates. This is a sales policy, not code:
  the app has nothing to enforce, and the sales page and the Dodo product text must say it.
- **No Apple Developer ID; the app stays ad-hoc signed.** Users open it once through System Settings >
  Privacy & Security > Open Anyway (macOS 15 and later) or right-click > Open (macOS 13 and 14). The README
  "Installing" section says why: no paid Developer ID, and the app is built from the source in this repo.
- **No Sparkle and no auto-install.** Buyers are emailed about new versions, and the app shows a small notice
  (below). Nothing is ever downloaded or installed by Keel itself.

**Privacy**

- **Two kinds of network call, nothing else** (see the principle at the top). The license calls use Dodo's
  public endpoints, which need no API key; the secret API key and the webhook key never ship in the app.
  An ephemeral `URLSession` (no cookies, no cache, no credentials) and a 15 second timeout. The headers are
  `Content-Type: application/json` (the POSTs), `User-Agent: Keel` and `Accept-Language: en` (set by Keel, so
  the app's version and the Mac's language are not sent), plus URLSession's standard `Accept` and
  `Accept-Encoding`. **No redirects for the license calls** (a redirect would replay the key to another
  address); the version file may redirect only to the same host over https. Unknown fields in an answer are
  ignored. *(HTTPTransport)*
- **The Mac is named by its model plus 4 hex characters.** `hw.model` (for example `MacBookPro18,3`) +
  " · " + the first 4 characters of a random install id that Keel makes once. Never the user name, the
  computer name or a hardware serial. Dodo shows that name next to each activation, so a person can tell
  their Macs apart when freeing a slot. *(LicenseNaming)*
- **The license is a 0600 file, never the Keychain.** `~/Library/Application Support/Keel/license.json`
  (folder 0700, atomic write: a temp file created 0600, then `rename`). Keel promises not to touch the
  Keychain, and a key that works on 3 Macs does not need hardware-bound secrets. *(LicenseStore)*
- **The update check is a plain GET, at most once a day, and can be switched off.** Settings > Updates >
  "Check for updates" (on by default). Off means no request at all. The request has no body, no version number
  and no identifier. A build without `KEEL_UPDATE_URL` never checks. *(UpdateClient, UpdateRules)*

**The trial and the clock**

- **A determined local bypass is accepted.** The check is local: someone who edits the file, deletes the
  UserDefaults copy as well, runs the app in a new user account, or patches the binary can use Keel without a
  license. That is a deliberate trade at this price: more machinery (signed tokens, hardware ids, a server for
  the trial) would cost honest users privacy and reliability, and would not stop that person. The checks exist
  to keep honest people honest and to make accidents (a deleted file, a wrong clock) harmless.
- **Clock safety is one rule.** Keel keeps `latestSeen`, the latest time it has observed. If `now` is more than
  1 day behind it, the stored time is used instead, so winding the clock back does not extend the trial.
  (A day of slack covers time-zone and daylight-saving changes and a clock that is corrected.) `latestSeen`
  moves every minute in memory and is written at most once an hour. Times in the record (activation, last
  check, last attempt) are stamped with that effective clock, never with a `latestSeen` that is a little
  ahead. *(LicenseRules.effectiveNow)*
- **A clock set back by more than a day ends the trial instead of freezing it.** Using the stored time alone
  would freeze the trial for as long as the clock is wrong (set it back a year and the trial stands still
  for a year). So while `now` is more than a day behind `latestSeen` and there is no license, the state is
  "Trial ended"; when the clock is right again the trial continues where it was. The "ended" notification is
  sent once, so a person with a wrong clock sees it once and not again (harmless). *(LicenseRules.state)*
- **A forward jump that was saved is accepted.** `latestSeen` ratchets forward to any time Keel sees. If the
  clock was wrong in the future while Keel ran (and the file was saved, which happens within the hour and at
  every launch), correcting the clock afterwards leaves the effective clock pinned to the wrong future and
  the trial can end early. Fixing that needs a monotonic-clock ceiling (`clock_gettime_nsec_np`) and one
  `licenseNow()` used everywhere; it is not worth the machinery before release. The way out is the key or
  the support email.
- **A corrupt or missing license file never starts a new trial.** The trial start is also kept in
  UserDefaults (`licenseTrialStart.v1`); when both exist the earlier one wins, and a start in the future is
  clamped to now. A file that is not JSON is kept as `license.json.bad` before it is replaced. Fields of the
  wrong type are dropped one by one (tolerant decode), and a key without an instance id (or the reverse) is
  dropped as a pair. A date must be a number from September 2020 to the year 2100: `true`, `1` and `0` are not
  dates (a boolean reads as the number 1 and would end the trial at once), and the same floor applies to the
  UserDefaults copy. A file cut short by a crash is not valid JSON, but its key, instance id, install id and trial
  start are picked out of the text (`LicenseFileRules.salvage`), so the activation survives; the damaged bytes are
  still kept as `license.json.bad`. The key is never copied to UserDefaults: the license lives in the 0600 file
  only. *(LicenseFileRules, LicenseStore)*
- **`daysLeft` rounds up, and the last day says so.** Thirteen hours left is "1 day left" internally and the
  words are "Trial · last day" and "Trial ends within a day", never "0 days". *(LicenseRules.state,
  LicenseText)*

**Validation and offline use**

- **The key is validated when the last success is more than 3 days old, and never more often than every 6
  hours.** The attempt is written down before the request (`lastAttemptAt`), so a crash or a failing network
  cannot cause a retry storm, and the 6 hours survive a relaunch. *(LicenseRules.shouldValidate)*
- **Dodo saying "not valid" ends the license; anything else does not.** `valid: false`, or a 403/404 that is
  Dodo's own answer (a JSON content type and a JSON object body, `DodoProtocol.isDodoBody`), means the
  license on this Mac is no longer active. A timeout, an offline Mac, a 5xx, or a 403/404 with an HTML page (a
  proxy, a firewall, a captive portal) is "unreachable" and never revokes. The same rule decides activate
  errors (a 403/404/422 that is not Dodo's is a plain server error, "try another network") and deactivate.
  *(DodoProtocol)*
- **A revoked key is not final.** It is asked about again every 3 days (counted from the last attempt, within
  the existing network budget), has a **Check again** button and a key field with the key already in it, and
  a trial that still has days left keeps working while the key is not active. The words say "The license on
  this Mac is no longer active", not "this key is dead", because Dodo's `valid: false` can also mean only that
  this Mac's activation was removed (for example by Deactivate on another Mac or by the support email). A
  copied `license.json` on another Mac works the same way: one Activate gives that Mac its own slot.
- **No refunds, so no refund revocation.** A chargeback's key is disabled by hand in the Dodo dashboard for
  now (later by the Worker, which is not built); the app then sees `valid: false` at the next check.
- **An unreachable server gets 30 days of grace.** For 30 days after the last success a licensed Mac keeps
  working and says so ("Licensed · couldn't reach the license server, fine until Nov 12"). After that actions
  wait, with a **Check again** button, and monitoring keeps working. A Mac that was offline for more than 30
  days can show the "not reached" state for a moment at launch until the first check answers.
- **Deactivate is local-first about the result.** **Deactivate this Mac** asks first, tells Dodo, and only then
  clears the key. If Dodo cannot be reached the key stays and the error is shown, so a slot is never lost
  silently. 403 and 404 count as done (the slot is already free) only when they are Dodo's own JSON answer;
  an HTML 403 from a proxy leaves the key in place. Known limit: any 200, 201 or 204 counts as done without
  looking at the body, because Dodo's success body is not documented; a proxy that answered 200 with a page
  would clear the key locally while the slot stays taken. The cost is one Deactivate on the server (support
  email) and is accepted.
- **Activating again never orphans a slot.** Pasting the key this Mac already holds first asks the server
  whether this Mac's activation still exists and keeps it if so (activating again would take a second
  slot and leave the first one taken). A Mac that holds a working license refuses another key until the
  person presses Deactivate this Mac. When a different key replaces a stored one that could not be
  checked, the old activation is freed best effort, and only after the new key worked (freeing first would
  lose the old activation if the new key has a typo).
- **"Already active on 3 Macs" has an exit.** The text says to press Deactivate this Mac on one of them, and,
  for a Mac that is gone, to write to the maintainer to reset the activations (there is no self-service for
  that in Dodo's public endpoints).
- **A key belongs to one Dodo environment.** `license.json` records "test" or "live" at activation; a build
  of the other kind drops the key (keeps the trial) and says so, instead of treating Dodo's 404 for an unknown
  key as a revocation. A file from before the field counts as a match.

**What waits for a license, and how**

- **Monitoring is free forever; actions need a license.** Seven things are gated (`GatedAction`): stopping and
  force quitting processes, Trash and node_modules clean-up, global skills sync, Library export, Agent Awake
  (turning it on), lid-closed mode (turning it on and starting a run) and Session limits (turning it on and
  producing pauses). Everything that only reads stays free: the memory view, usage numbers, sessions and
  notifications, the worktree scan, the Library scan, docker listing, Settings, Connect and Disconnect.
- **One gate, one behaviour.** A gated button keeps its normal label. Pressing it calls
  `AppModel.requireLicense(_:)`, which opens Settings (the License section is its first block) with a toast
  that says why ("Stopping processes needs a license. The trial has ended."). Disabled buttons were rejected
  because a greyed button cannot say why or lead anywhere. The same check runs when a confirm card is
  opened and again when it is accepted (`ConfirmRequest.requires`, because the trial may end while the card is
  open), and inside the execution function itself as a second line of defence. *(requireLicense,
  AppModel+Actions)*
- **Losing the license releases things in the usual way, and deletes nothing.** On the change from allowed to
  not allowed: Agent Awake lets go like it does at its own time limit (the switch goes off, the footer says
  "Off · Agent Awake needs a license"); lid-closed mode restores normal sleep through its existing restore
  path (the switch is treated as off, so the usual "setting off" flow runs, and sleep is never left disabled);
  Session limits stop producing pauses and delete their guard files while the hooks stay installed (they are
  harmless without guard files); the global skills sync is skipped. User settings are kept, so a later license
  brings everything back. Turning things **off** never needs a license.
- **Removing links is free.** Remove (a global skill's links) and Unlink from Claude call no gate and their
  confirm card has no `requires`: leaving Keel's links in place after a license ends would make a person
  edit them by hand. Every intent that makes a link still needs the license, and the scan after a free
  removal runs with `allowSync` off, so "Keep agents in sync" never links anything without a license.
- **A switch that waits says so.** Session limits (on) and "Keep agents in sync" (on) keep their setting when
  the license stops allowing actions, and a quiet line under each says "Waiting for a license" / "Sync waits
  for a license" (the same way Agent Awake and lid-closed mode already do), so a green switch never claims
  work that is not happening.
- **Stop-type actions that the spec did not list are gated too, for consistency:** stopping a Docker
  container, quitting an app from Memory, and removing worktree records (these are the same family as "Stop"
  and "Trash").

**Notifications and links**

- **Two trial notices, each sent once:** two days before the trial ends and when it ends. A click opens
  Settings > License. The sent notices are remembered in UserDefaults (`licenseNoticesSent.v1`), so a relaunch
  does not repeat them. If the trial is already over when the first check runs, only the "ended" notice is sent.
- **`keel://activate?key=...` fills the key and asks; it never activates by itself.** The website's thanks page
  can link to it (`license_key=` works too). A link is untrusted input (any page or app can open `keel://`; the old `tend://` opens the same flow):
  it opens Settings > License with the key in the field and a confirm card that shows the masked key and what
  will be sent, and says to continue only after buying Keel or opening your own link. A link never replaces a
  question that is already on screen (it would let a link swap in its card as someone presses a Stop confirm):
  it shows a toast and waits to be opened again. A Mac that already has a license only shows a toast.
  *(LicenseURLRules, handleLicenseURL)*
- **Every request shows.** A background check also shows "Checking..." and disables the buttons while it
  runs, Check again opens Settings so the result is visible wherever the button was pressed, and a failed
  Check again or Deactivate shows its reason under the status line when the key field is not there.
- **The panel footer speaks only when it must:** the trial has 3 days or less left, or there is no license; and
  "Update available". A Now-tab card appears while actions are refused and says what still works; when the only problem is that the
  server could not be reached, it offers Check again (no Enter key, no Buy: the key is fine as far as anyone knows).

**Updates**

- **A small notice, not an updater.** Keel fetches the JSON at `KEEL_UPDATE_URL` (for example
  `https://example.com/version.json`) at most once a day. It needs `version` and an https `url`; `notes`
  (cut to one line of 160 characters) and `minimumMacOS` are optional; the file may not exceed 64 KB; unknown
  fields are ignored. If the version is newer than the running one (a plain semantic-version compare with
  proper pre-release order) and the Mac can run it, Settings shows "Keel 0.8.1 is out" with a Download button
  (it opens the address in the browser), the footer says "Update available", and one notification is sent per
  version. *(SemanticVersion, UpdateRules, AppModel+Updates)*
- **The version is stored cleanly and compared as a version.** `version` is rewritten from the parsed number
  ("v0.9+2" becomes "0.9.0"; a build part is dropped), "one notification per version" compares versions rather
  than text, and a pre-release's numbers lose leading zeros ("rc.01" is "rc.1") so equal versions are equal
  and neither is "older" than the other. An empty pre-release part ("rc..1") is not a version. *(SemanticVersion)*
- **The attempt is written down before the request.** A failing network is asked again after a day, not every
  minute. A file that does not parse changes nothing (the notice that was showing stays).

## The rename to Keel and the first-launch introduction (v0.9.0)

**The rename**

- **User-visible Tend becomes Keel; code names stay.** The SwiftPM targets, folders and modules (`KeelCore`,
  `Tend`) keep their names: renaming them would touch every file and every import for nothing a person can
  see. What changed: the product and executable (`Keel`), `build/Keel.app`, the bundle id `app.keel.mac`,
  `~/Library/Application Support/Keel`, the scripts (`keel-statusline.sh`, `keel-hook.sh`, `keel-guard.sh`),
  the backup suffix (`.keel-backup`), the shell block markers, the lid daemon (`app.keel.lid-restore`), the
  URL scheme `keel`, `KEEL_GUARD_OFF`, `KEEL_UPDATE_URL` and `KEEL_ACCOUNT`. *(Package.swift, build-app.sh)*
- **Old names are still understood, never written.** `tend://` links, `TEND_GUARD_OFF`, `TEND_UPDATE_URL`,
  `.tend-backup`, the old shell block, the old hook commands and the old lid pid file and plist are all
  recognised. `TEND_ACCOUNT` is the one old name still written (next to `KEEL_ACCOUNT`), because a prompt
  theme may read it and a missing variable would silently change someone's prompt. *(MigrationRules)*
- **Migration is safe, idempotent and quiet.** The first launch: (1) renames the Tend folder to Keel and
  leaves a relative link `Tend` -> `Keel` (copying through `Keel.partial-<pid>` if the rename fails); if both
  exist as real folders nothing is moved or merged and the rest of the migration waits (below);
  (2) copies a fixed list of UserDefaults keys from `app.tend.mac` once (the key that already exists in the new
  domain wins; a key the user later removes is not copied back); (3) rewrites `settings.json` and
  `hooks.json` entries to `keel-*.sh` through the same atomic editors Connect uses, **without a new
  backup** (the existing backup is still the original; "no backup" must consider both suffixes);
  (4) recognises the old shell-hook markers; (5) shows one notice, "Tend is now Keel. Your settings came
  with it.", once. A second run finds nothing to do. *(LegacyMigration, MigrationRules)*
- **The shell startup file is never edited at launch.** The old block keeps working through the folder link;
  the next **Connect** rewrites it in place (no new backup), **Disconnect** removes either kind. A block
  with one old and one new marker is "damaged", like any half block, and is left alone. *(ShellHookRules)*
- **The `Tend` link stays forever.** The first design removed it "when nothing uses the old name", but
  nothing can prove that: a shell block the user edited, a line in a dotfiles repo, a project script, a
  `settings.json` in a folder Keel never saw. A relative link costs one directory entry; a broken path costs
  someone a session. So it is never removed (Uninstall step 4 says to delete it by hand). *(MigrationRules,
  LegacyMigration)*
- **The old scripts live as forwarders until a week after last use.** A Claude Code session that is already
  open keeps the hook command it started with, so deleting `tend-hook.sh` would make every hook of that
  session fail. Each old script becomes three lines that `exec` the new one and `touch` themselves; one that
  was not used for 7 days is deleted, whether or not a settings file we know still names it (those are
  rewritten anyway). A real old script (not our forwarder) is never deleted, and a missing `keel-*.sh` is
  installed before an old script becomes a forwarder. This is the one place the work is not "removed after
  success"; the cost is three tiny files. *(MigrationRules.shim, LegacyMigration)*
- **No migration and no notice while the folder is unsettled.** When the rename fails Keel copies the
  folder (`Keel.partial-<pid>`, then a rename into place), leaves Tend behind as a stale real folder, sets
  `tendFolderCopied.v1`, and says in Settings that it can go to the Trash. When both folders exist, or the old
  link points nowhere, Keel changes nothing and says why in Settings; settings files are not rewritten to
  scripts Keel could not bring over, and the "your settings came with it" notice is not shown. The plan is
  recomputed on every launch, so moving the Keel folder to the Trash repairs it. *(MigrationRules.SupportFolderPlan)*
- **The old Tend.app gets one confirm card.** Tend 0.8 and Keel share the support folder and undo each
  other's settings (Tend would show every profile as "Not connected" and Connect again), so while
  `app.tend.mac` runs, step 2 (rewriting settings, old scripts) waits, and Keel offers once per launch to quit
  it the normal way and move it to the Trash (once ever if it is only installed). When it quits, step 2 runs.
  Nothing is quit or moved without the card. *(MigrationRules.legacyAppPlan, AppModel+Migration)*
- **The notice wording.** "Tend is now Keel. Your settings came with it." and, when a Codex `hooks.json` was
  rewritten, "In Codex, run /hooks once to trust Keel's guard again." in the same toast. The flags are
  taken at display time, so a toast that never showed is not lost.
- **The status line cannot call itself.** A saved original that is one of our scripts (two Connects of two
  versions on one profile) made `keel-statusline.sh` start itself forever. The script runs the saved command
  only when `KEEL_STATUSLINE_ACTIVE` is unset (it sets it for the child) and the saved text names neither of our
  scripts; a refresh also deletes a poisoned saved original. *(KeelScripts, ClaudeIntegration)*
- **The menu bar mark is 18 pt wide** (`MenuBarIcon.markWidth`), 18 wide and 16 tall,
  deliberate per the comment on it. Accepted as designed.
- **A known race, left alone (NEW-3).** Tend 0.8 writing during the rename can recreate a real `Tend` folder
  before the link exists (a tiny window). That lands in the unsettled state above, with its note in Settings.
- **What cannot be migrated, said plainly.** Codex asks to trust a changed hook command again (`/hooks`).
  Open at login and the notification permission belong to the bundle id, so macOS asks again. Both are in
  the README's "What's new in v0.9.0".
- **The notice waits for the introduction.** The panel shows one thing at a time, so a migrated user sees
  the introduction first and the notice on the next open. The notice is never shown on a new install.
- **The lid-closed daemon's old names are cleaned by the same root script** that already cleans its own
  files, the next time lid mode is switched; nothing at launch needs a password. *(LidModeCommand)*
- **The menu bar shows the Keel mark when no limit is known**, in place of the empty ring glyph. Badges and
  percentages are unchanged, memory mode is unchanged. The mark is drawn from one set of path data
  (`KeelMarkData`) for both the SwiftUI shape and the AppKit template image, so they cannot differ.
- **The "C" and "X" badge letters are strokes, not font glyphs.** The font's X sat off-centre at 14 pt
  whatever the metrics; strokes in a fixed 14 x 14 box centre exactly. Other letters (profile initials)
  stay glyph outlines. *(MenuBarIcon.BadgeSymbol)*
- **The app icon is made at build time** from `Resources/AppIcon.iconset` with `iconutil`; without it the
  build warns and carries on.

**The first-launch introduction** *(the tour; replaced by "The first-launch setup" below, kept for history)*

- **Shown once, to new installs and upgraders alike**, as the content of the normal panel (not a separate
  window), until Skip or Start sets `Config.onboardingDone` (a tolerant decode: absent means false). The
  panel opens by itself once (`introductionOpened.v1`), not on every launch until it is done: Keel never
  grabs attention twice. **Settings > Show the introduction again** brings it back.
- **Six steps of 3 seconds, advancing by themselves** (four steps of 3.5 s until the tour of Oct 2026, which
  shows every feature in about 18 s), a six-part progress bar that jumps on click, and the last step stays
  until Start. With **Reduce motion** on nothing moves by itself: steps are shown whole
  with a Next button (the design reference jumped to the last step; the spec's version keeps the story).
- **It shows the person's real state, not a demo.** Step 3 uses their Session-limits threshold; step 4 the
  real trial days (or "Your license is active on this Mac."; since v0.10.0 the fixed line "Keel is free. Every
  feature is on, with no account."), the real Connect state and whether Codex is found. Step 2 is made-up rows, so it carries the label "Example".
- **Exception to "no animations at all"**, approved with the design: the introduction animates, and only
  the introduction. Constraints that keep it cheap and safe: one easing curve for every movement; every
  value is a pure function of the step-time (`OnboardingModel`, tested), drawn by a `TimelineView` that
  pauses itself when the last step has settled and does not exist once the panel closes; nothing animates
  in the rest of the app. *(OnboardingModel, OnboardingView)*
- **Deviations from the design file, on purpose.** The ticks on step 2 are 0.35 s apart (the spec) and the
  meter on step 3 takes 1.2 s (the spec); the design file had 0.56 s and 1.54 s.

**The first-launch setup (Nov 2026, replaces the six-step tour above)**

- **Why.** Three UX reviews and the owner ("we should have better onboarding", "simple to use, not too complicated") agreed: the
  tour showed features but turned almost nothing on, advanced by itself so people could not read it, and said untrue things
  ("Every feature is on"). It is replaced by a short, user-paced, goal-based setup.
- **Three screens, no timer.** 1 "What do you want Keel to do?" (what Keel found, five goals to tick), 2 "Here's what changes" (one
  consent screen), 3 "You're set." (the real result of each goal). Nothing advances by itself: no playback, no hover hold, no
  progress bar. Eyebrow "1 of 3". "Skip for now" writes nothing and marks the setup seen.
- **Goals, not features.** Don't run out of usage, Know when an agent needs me, Keep my Mac fast, Free up disk space, Keep the
  Mac awake on long runs. The first two are ticked at first (when an agent was found), "Keep my Mac fast" when the Mac has 16 GB or
  less; disk and awake never. With neither Claude Code nor Codex found, only memory, disk and awake are offered.
- **One consent screen instead of N confirm cards.** A card per feature (Show limits and status per account, Pause agents near a
  limit, Pause agents when memory is tight) would be 3 to 6 interruptions in a row. Screen 2 lists one plain bullet per change and the
  exact files under Details (built from the lines the cards already build), and "Turn on" is the confirmation. It is skipped when no
  ticked goal edits a file; then "Set up N things" on screen 1 is the confirmation of changes to Keel's own settings. Return is the
  primary button on screens 1 and 3 but deliberately not on screen 2: the consent takes a click. *(AppModel.applyOnboardingGoals)*
- **A batch intent, not a copy of the cards.** `applyOnboardingGoals` calls the same "do it" code the cards' `onConfirm` closures call
  (`connectProfile`, `reconcileGuards`, `setAwake`, `scanWorkspace`), in a fixed order, and collects a result per goal. The two
  private `turnOn...` functions are mirrored (their config lines), so one `reconcileGuards` serves both pause goals. The cards stay
  for Settings and the Now tab.
- **Results are honest.** Screen 3 says what is on ("Limits on for Work and Personal · numbers appear after Claude's next reply") or the
  cause and "Try again". If Codex was found and a pause goal worked it says what is left to do ("in a Codex session, type /hooks and
  choose Trust for Keel"). A macOS "no" for notifications has no retry (macOS asks once) and points to System Settings.
- **The notification question moved out of launch.** `AppModel.start()` only prepares the delegate and button sets. macOS is asked from
  the "Know when an agent needs me" goal, or the first time Keel has a notification to send on a Mac that was never asked (the status
  is checked first, so everyone who already answered is never asked again). Reason: asking before the person knows what Keel is for
  is the lowest-converting moment, and a "no" there is permanent.
- **State lives in the store.** The panel's views are rebuilt each time it opens, and the macOS question can close it, so the screen,
  the ticks and the results are `AppModel.onboardingFlow`, not view state. Not saved: quitting mid-setup starts again.
- **Existing users are not shown it again.** `Config.onboardingDone` (a Bool; absent decodes as false) is unchanged, so no version bump
  is needed: everyone who finished or skipped the tour has it true. "Play introduction" (now "Run setup again") replays the screens only: nothing is ticked at
  first, Open at login shows what it is now, and nothing is applied until the person ticks goals and presses the button.
- **Open at login is on by default on screen 3** and applied by "Open Keel" through the existing login item path (with its
  "not in Applications" note). Usage stats stay off by default and keep their consent rules (Skip leaves it undecided).
- **Still the one exception to "no animations".** The water and boat stay as a still 92 pt strip on screens 1 and 3. The boat settles
  once (a damped rock, `OnboardingModel.boatSettle`, 3 s, then exactly still, no loop); a TimelineView runs only for those 3 seconds.
  With Reduce motion it is a still picture. The tour's timeline, the easing and the per-step motions are gone. *Changed (unreleased):* the boat
  is no longer the only motion (see "Motion (unreleased)"); it is still the only one that runs for seconds, and
  moving between the three screens now crossfades.
- **Usage stats.** New: `onboarding_goals_chosen` (goal ids), `onboarding_applied` (`id:ok` or `id:failed`), `notification_permission_result`
  (granted or denied; only when macOS was really asked), and `feature_toggled` source `onboarding`. `onboarding_step_viewed` and
  `onboarding_skipped` now count screens 1 to 3 (they counted steps 1 to 6 before: break funnels at this change).

## Open at login that survives a restart (v0.9.1)

- **Never register a translocated copy.** A quarantined app opened from Downloads runs from a temporary
  `/AppTranslocation/` path, and `SMAppService` records that path; it does not exist after a restart. Keel detects
  it from the path (`LoginItemRules.isTranslocated`; the private `SecTranslocate*` calls were not needed), refuses
  to register, and says why in Settings with a Show in Finder and an Open Applications button. It does not move
  itself: moving an app the user did not choose to move is not Keel's call. *(LoginItemRules, LoginItem)*
- **The switch shows the system, not the wish.** After `register()` Keel reads the status back. A throw from
  `register()` counts only when the status still says "not taken" (a second call can throw while the item is
  fine). `requiresApproval` shows an "Allow Keel in System Settings > Login Items" row; Keel never works around
  it, because the user may have said no. *(LoginItem, SettingsViewModel)*
- **The wish is stored, and used at launch.** `Config.openAtLogin` and `Config.loginItemPath` (the app path at the
  last good registration). At launch: wanted and `notRegistered` / `notFound` -> register again; wanted and
  `enabled` for another path -> unregister, then register; `enabled` with no stored choice (turned on by v0.9.0,
  which kept no path) -> once, the same repair. `requiresApproval` and a translocated copy are left alone. The
  work runs on `actionQueue`, not on the main thread; it stays quiet unless something fails. *(LoginItemRules.selfHeal,
  AppModel+LoginItem)*
- **A fallback launch agent, last.** Only when the status is still `notRegistered` / `notFound` after registering and
  the app is not translocated: `~/Library/LaunchAgents/app.keel.mac.login.plist` (`/usr/bin/open -a <Keel.app>`; `open -b app.keel.mac` since 2026-12,
  `RunAtLoad`, `LimitLoadToSessionType` `Aqua`). It needs no `launchctl`. It is removed when the switch goes off and
  when macOS later takes the login item, so the app is never asked to open twice. Never written while approval is
  pending, and removed (at launch and after a register) once macOS says it waits for approval, so the file never
  opens Keel around a "no". *(LoginAgentFile)*
- **A failed Off is stored as on.** When `unregister()` fails and macOS keeps the item, the stored choice stays on;
  otherwise the next launch would read "enabled, no stored path" as a v0.9.0 record and register it again. A
  translocated copy never stores its path. *(AppModel+LoginItem)*
- **A new build at the same path registers once more.** An ad-hoc app gets a new signature with every rebuild or
  replacement, and macOS may keep saying `enabled` for a record that no longer opens it. `Config.loginItemStamp`
  (`LoginItemRules.buildStamp`: CFBundleVersion, executable date in whole seconds, size) is stored with the path;
  wanted, `enabled`, same path, other stamp -> unregister, then register. The stamp is stored only after that worked,
  and an unreadable executable (no stamp) never triggers it, so it cannot repeat. *(LoginItemRules.selfHeal, LoginItem)*
- **Not done:** repairing a login item that belongs to the old Tend app id (`app.tend.mac`); the system keeps that
  record under the old app and Keel cannot reach it.

## Open at login for ad-hoc builds, and failures shown at the switch (2026-12)

A friend's Mac: the switch was off, turning it on did nothing visible. Two causes, both fixed.
- **The answer was out of sight.** A failed On went to the red note at the top of Settings, while the user was
  scrolled down to Mac. Now the switch's answer (the reason and the next step) shows right under the switch
  (`SettingsViewModel.loginItemProblem`), the caption says "Checking with macOS..." while the change is on its way,
  and a copy that cannot open at login is answered at once instead of waiting behind the action queue. The repair at
  launch still uses the top note, which is in view when Settings opens. *(AppModel+LoginItem, SettingsViewModel)*
- **Never from a disk image.** A path under /Volumes on a read-only (or unknown) volume is `diskImage`: no login item,
  no agent, and the note says to drag Keel to Applications and open it from there. A writable external disk is a
  normal folder. An unsigned disk image is also translocated, and since macOS 13.3.1 a quarantined app can be
  translocated even after a move into Applications, so the translocated note says to drag Keel on its own into
  Applications, or to the Desktop and back if it is there already. *(LoginItemRules.location, LoginItemText)*
- **An ad-hoc build opens through the launch agent, by bundle id.** Background Task Management attributes a login
  item to its signer; an ad-hoc app has no team, only the hash of that one build, and every update is a new hash.
  Reports: an unsigned build gets `.notFound` and a new "Login Item Added" at every build (sindresorhus/LaunchAtLogin
  #100); Apple DTS on the forums says ad-hoc ("Sign to Run Locally") signing causes SMAppService trouble, and a login
  item that loses its permission at restart points to signing. So a build with no team identifier (read with
  `SecCodeCopySigningInformation`; unreadable counts as ad hoc) writes `~/Library/LaunchAgents/app.keel.mac.login.plist`
  running `/usr/bin/open -b app.keel.mac`. The program is Apple's, nothing in it names Keel's path or signature, so it
  survives updates and moves. A Developer ID build keeps SMAppService first and the agent as the fallback.
  *(LoginItemRules.prefersLaunchAgent, LoginItem)*
- **One way at a time.** When the agent is written, Keel unregisters its own SMAppService record, so Keel is opened
  once. The repair at launch moves an ad-hoc build to the agent (`.useAgent`: an old `open -a <path>` file, a missing
  file, or an `enabled` system record); with a current agent and no system record it does nothing, whatever the build
  stamp says. `requiresApproval` is still never worked around. If the agent file cannot be written, SMAppService is
  tried as before. *(LoginItemRules.selfHeal)*
- **The switch shows the truth.** For an ad-hoc build the switch is on when the agent file is there, whatever macOS
  says about its own record. The one thing Keel cannot see is the user turning the agent off under Allow in the
  Background (only `sudo sfltool dumpbtm` shows that), so the caption says where to look.
- **Known limit:** `open -b` lets Launch Services pick the copy when there are several with the same bundle id (it
  prefers the newest version); a build folder copy on a developer's Mac can win over /Applications.

## Edits of your files that never lose anything (2026-12)

From the data-safety audit (`acct-dataloss`): every way a Keel write could lose something a user saved.
- **Disconnect never removes your own status line.** Keel keeps your whole `statusLine` object (type, command,
  padding, any other key) in `orig-statusline/<key>.json`, the command in `<key>` as before, under two keys: the folder
  as Keel knows it and its real path (`realpath`). The wrapper looks up the first, then the second (`pwd -P`), so a
  folder reached through a link or spelled with `//` still finds it. When neither copy is there (Keel's folder wiped,
  two profiles that are one folder), Disconnect reads the status line back from the `.keel-backup` made before
  Connect when it is not Keel's. The saved copy is deleted only after the line is back in the file, or once the file
  no longer runs Keel's status line. Only `type` and `command` come from the saved object; other keys keep what the
  file has now. *(ClaudeIntegration.savedStatusLine, ClaudeSettingsEditor.restoredStatusLine, KeelScripts.statusLine)*
- **No lost update.** Every read-modify-write of settings.json, hooks.json and a shell file holds an advisory `flock`
  on `<support folder>/.edit.lock` (another copy of Keel waits up to 3 seconds, then "Another copy of Keel is changing
  your settings right now"), and checks just before the write that size, modification time and SHA-256 are still
  what it read. If Claude Code wrote the file in between, Keel reads it again and redoes its change (three tries, then
  "changed while Keel was editing it", nothing written). *(FileLock, UserFileGuard, UserFileEdit)*
- **Refused, not replaced.** A read-only file, a locked one (`uchg`/`schg`), one with a second hard link, a link to a
  file that is gone, a pipe or a file over 8 MB is left exactly as it is with a plain message. An atomic write would
  have bypassed the lock, split the hard link or turned the link into a plain file without a word.
- **Backups stay out of dotfiles repositories.** When settings.json or hooks.json is reached through a link (the file
  or its folder), its `.keel-backup` goes to `<support folder>/link-backups/` (0700/0600), not next to the real file
  where it could be committed with the keys in `env`. Older backups next to the real file still count.
- **No raw secrets in Keel's folder (2026-12-07).** The copies in `link-backups/` go through the same filter as
  Backups (`BackupFilters.jsonSecrets`): a value under `env` whose name looks secret, and every header value, becomes
  `<removed by Keel: secret>`; everything else keeps its bytes. Copies an earlier Keel made raw are filtered at launch.
  The `.keel-backup` next to a file that is not reached through a link stays an exact copy, so
  `cp settings.json.keel-backup settings.json` still restores it; a linked file's copy needs its secret values put back
  by hand. *(BackupFiles.saveLinkCopy, removeSecretsFromLinkCopies)*
- **settings.json and hooks.json stay as you wrote them (2026-12-07).** Keel used to rewrite the whole file with
  JSONSerialization (keys sorted, `"key" : value`, no final newline), so a dotfiles repository showed every line
  changed. Now only Keel's entries change: every part Keel did not touch is copied byte for byte (key order, spacing,
  escapes, how each number is written, the final newline or its absence), and what Keel adds follows the file's own
  indent, colon spacing and line ending (on one line inside an object the file has on one line). A key Keel adds goes
  after the others. A result that is exactly the file before Keel (every entry of Keel's taken out) is written as the
  backup's bytes, so Connect then Disconnect gives the file back to the byte, and so does the layout-keeping writer when
  the backup is gone. An empty `"hooks": {}` or event list the person had comes back too. A file with a key written
  twice is written in the standard layout (two spaces, `": "`, final newline), as is a new file. *(UserFileJSON,
  ClaudeIntegration.writeSettings / exactBackup, ClaudeSettingsEditor.keepingEmptyHooks)*
- **A file Keel made is never deleted through a link.** Taking Keel's last entry out of a file Keel created deletes the
  file, but not when it is reached through a link (the link would point at nothing, and the file may be in a dotfiles
  repository): it is written as `{}`. A file Keel may not write (read-only, locked, hard-linked) is refused before a
  snapshot or a `.keel-backup` is made of it.
- **Codex hooks keep their positions.** Codex keys hook trust and on/off state by position
  (`<path>:<event>:<group>:<handler>`). Keel's edits of hooks.json now keep every group at its index: an emptied
  group stays as `{"hooks": []}` (dropped at the end of a list), a new or moved Keel group takes the first free place.
  Claude's settings.json does not key by position and is unchanged. *(CodexHooksEditor.keepingPositions)*
- **Who made hooks.json** is recorded in `codex-hooks-origins.json`, not guessed from a missing backup (the old sign
  is used only for a file Keel has no record of). *(CodexHooksFile.madeByKeel)*
- **An edited status line script is kept.** Before keel-statusline.sh is rewritten (launch, Connect), a file that
  matches no Keel version (a list of SHA-256s, `KeelScripts.knownStatusLineSHA256`, checked by a test) is copied
  beside it as `keel-statusline.sh.user-edited-<date>`; `refreshScriptsIfInstalled` returns that path so the app can
  say so once.
- **Lines typed inside the shell block stay.** Disconnect removes the two markers and Keel's source line; any other
  line between them is the user's and stays where it was. *(ShellHookRules.remove)*
- **Global skills: look again right before unlinking.** A ledger link is removed only when `lstat`/`readlink` just
  before `unlink` still show it pointing where Keel recorded. *(GlobalSkillsService.unlinkIfStill)*
- **Restart editor names what it ends.** Quitting VS Code, Cursor or Windsurf ends the agent sessions running in its
  terminals and extensions; the card names them ("This ends the 2 agent sessions running in it: Claude Code in keel,
  Codex in site.") and is drawn as destructive then, so Return does not confirm it. *(AccountText.restartEditorMessage)*

## Free (v0.10.0)

Keel has no price, no trial and no license keys. Anyone can use every feature from the first launch, and anyone
who wants to help can star it on GitHub.

**Why**

- **Build an audience.** A free tool gets installed, tried and talked about; a paid one with a 14-day clock
  gets looked at and closed. Keel needs people using it more than it needs a few dozen sales.
- **A portfolio.** Keel is the proof of what its author builds: a small native app with careful rules, tests and
  docs. That works best when anyone can run it without a purchase step in the way.
- **Trust.** Keel stops processes, moves folders to the Trash and edits other tools' settings. Asking for
  money before that is allowed made every action feel like a sales gate. Free removes the question "is this
  button locked, or broken?", and with it a check on your Mac that was easy to get around and awkward to
  explain.
- **Agents are getting their own cleanup.** Claude Code and Codex are learning to tidy up what they leave
  behind (worktrees, dev servers, background processes), so the part of Keel that does this is likely to be less
  unique over time. A price set today would have to fall later; free does not.

**What changed**

- **Every action simply works.** The gate (`requireLicense`, `GatedAction`, `ConfirmRequest.requires`) and every
  state that depended on it are gone: Stop and Force quit, Trash, global skills sync, Library export, Agent Awake,
  lid-closed mode, Session limits. Nothing is greyed, nothing opens Settings to explain a refusal. *(Memory,
  Workspace, Library, Awake, SessionLimits)*
- **Licensing code is deleted, not disabled.** The trial rules, the license file, the Dodo client and
  protocol, the license cards, the footer trial line, the Settings > License section, the two trial
  notifications and their tests are removed, so no dead path can come back by accident. The seat-counter Worker
  (`worker/seats/`) is deleted with them. `docs/PAYMENTS.md` is a short note. *(Updates, Settings, Now, Panel)*
- **The update notice stays.** It never depended on a license: `KEEL_UPDATE_URL`, the once-a-day GET, "Keel x is
  out", the footer line, the notification and the **Check for updates** switch work as before. Wording that
  talked about buyers is gone. The shared network transport and the semantic versions moved with it into
  `Updates/`. *(Updates)*
- **Support Keel, in Settings: only a star.** One quiet line ("If Keel helps, a star on GitHub helps other
  people find it.") and one button, **Star Keel on GitHub**, that opens the browser; the last setup screen makes
  the same ask with **Star on GitHub**. Keel asks for nothing else: no payment or donation links, in the app or
  its docs (v0.10.0 had two donation buttons here; they were removed after it). The address is build config,
  like the update address (`KEEL_REPO_URL` in `.env`, copied into Info.plist by `build-app.sh`; Keel's own
  repository when empty), so a fork points at its own repository. The section is hidden when the address is
  not https (`BuildConfig`, tested). It sits near the end, not at the top: a thank-you is not what a person
  opens Settings for. *(BuildConfig, SettingsView)*
- **The `keel://` scheme stays registered and only opens the panel.** `keel://activate?key=...` existed only
  for licensing. Links already sent out (the old thanks page, emails) and the pre-v0.9.0 `tend://` links still
  open Keel instead of failing with "no application", and nothing is read from them. Nothing else in the app
  used the scheme (the introduction does not). *(build-app.sh, AppDelegate)*
- **Old installs are cleaned once, quietly.** The first launch of v0.10.0 removes the `licenseTrialStart.v1` and
  `licenseNoticesSent.v1` preferences and `license.json` (and `license.json.bad`) from the support folder, then
  sets `retiredLicenseCleanup.v1`. Decoding stays tolerant: `config.json` never held licensing, and unknown keys
  are ignored. The two preference keys are no longer carried over from the Tend app. *(RetiredLicenseCleanup)*
- **The introduction says it.** The last step's line is now "Keel is free. Every feature is on, with no
  account." instead of the trial days. *(OnboardingModel)*

**Not done here (outside the repo):** closing the Dodo product and the EARLY100 code, and updating the website
(the thanks page, the seats widget, the price). Keys bought earlier simply stop mattering.

## Usage stats (opt-in)

Keel can send a short list of anonymous events to PostHog, only after a person turns it on. The aim is to
decide what to build next and to see where the first run loses people, not to count or follow anyone.

**Decisions**

- **Off by default, asked three ways, decided by the person.** A switch on the last introduction step (above
  Start; Start with it on gives consent, Start with it off declines, Skip leaves it undecided), a one-time
  **Help improve Keel?** card on the Now tab once the introduction is done (no waiting period), and the switch
  in Settings > Usage stats. The consent is `Config.analyticsConsent`, a `Bool?`: `nil` is "not asked".
- **Undecided means held in memory, never on disk, never sent.** While the consent is `nil`, events wait in
  memory (cap 500, oldest dropped) so that the first run can be understood if the person later says yes. They
  go out with the first flush after opting in, and are discarded on "No thanks" or on quit. The sentence
  "If you turn stats on, events from the current run so far are included." is shown in What's sent and in
  PRIVACY.md. Opting in is the only thing that releases them.
- **A build without a PostHog key has none of it.** `KEEL_POSTHOG_KEY` (and `KEEL_POSTHOG_HOST`, https only,
  default `https://us.i.posthog.com` when the key is set and the host empty) come from Info.plist like the update
  and support addresses. No key: no client, no queue, no switch, no card. A forked build is silent unless its
  maker adds their own key.
- **A random id, never derived from anything.** A UUID made when stats are turned on (`analyticsId.v1`),
  deleted when they are turned off; turning on again makes a new one. Every event is marked
  `$process_person_profile: false` and `$geoip_disable: true` (so PostHog makes no person and looks up no
  location), and the PostHog project should also have **Discard client IP data** on.
- **An event can only be built by a typed function.** `AnalyticsEvent` has no public initializer; the factories
  take enums, flags, counts (bucketed on the way in) or an update's version number, never a free string. The
  payload builder also drops any property or event name the enum does not declare. Why: the promise "no names,
  paths, prompts or code, ever" is checked by the compiler and by a test, not by care at each call site.
- **Counts are ranges, ages are ranges.** `0`, `1`, `2-5`, `6-20`, `21+`; install age `0`, `1`, `2-7`, `8-30`,
  `31+`; uptime `<1h` ... `1d+`. The exact number is not needed to decide anything and is more identifying.
- **Raise events where the outcome is known.** `cleanup_completed` after the move ended, not when the card
  opened; `account_connected` after the file was written. Funnel steps (a confirm card shown, then cancelled or
  completed) are raised from the one place that shows every confirm card (`ConfirmRequest.shownEvent` /
  `cancelEvent`). Chatty events are rate-limited (`app_active` once a day, `memory_tab_state` once an hour, a usage
  level once per reset window, `limits_first_seen` once per install).
- **Sends are small and polite.** 30 events, every 30 minutes, right after opting in, and at quit (waiting at most
  2 seconds). A failed send keeps the events and waits 5 minutes: no retry loop. The one serial queue is
  `analyticsQueue`; nothing runs on main but a dictionary lookup.
- **Same network code as the update check.** `HTTPTransport` / `URLSessionTransport` (ephemeral session, no
  cookies, `User-Agent: Keel`, 15 seconds). A redirect answer to the POST counts as a failed send.
- **Not PostHog's SDK.** The SDK adds a dependency, device identifiers, autocapture, session recording options
  and its own disk queue. One `POST /batch/` and a fixed event list is a few hundred lines and says exactly what is
  sent.

**Not done.** Crash reporting; any per-feature timing; any exact numbers; a way to send from a build with no key;
the lid-closed run end that macOS ends by itself (the watchdog) is not reported, because Keel only learns it
ended, not why.

## Branches stay unless "Delete merged PR branches" is ticked (unreleased)

- **Removing an old worktree only removes the folder.** The branch is the person's to decide on: a merged PR's
  branch may still be wanted (to compare, to reopen, or because the remote is the only other copy). The Cleanup
  tab's tick box **Delete merged PR branches** (`git branch -d`), off by default and remembered
  (`Config.deleteMergedBranches`), adds the old behaviour back: `git branch -d --` for merged branches only, never
  the default branch. The choice is captured when the card is confirmed and travels with the removal, like the
  Trash / Delete for good choice. *(WorktreeActions.removeWorktrees(deleteMergedBranches:), WorkspaceViewModel)*

## Permanent delete for old worktrees (unreleased)

- **Why.** Cleanup felt stuck: the Trash move, the git records and a full rescan of every scan folder all ran
  before the list changed, and the removed rows stayed on screen, ticked, next to "Looking…". And the Trash was
  never emptied, so the space Keel promised was not freed. The owner asked for `rm -rf` of the worktree only,
  and for the rows to leave the list at once. This replaces the earlier rule "Trash, never rm".
- **What protects the work now** is what always did: only worktrees the scan marked old and unprotected are
  offered; right before acting Keel re-checks that nothing has its working directory inside, `HEAD` is the scanned
  commit, `git status` is empty, no commits exist only here (unless merged) and no other worktree or repo is
  inside. A skipped worktree is not touched (nothing is renamed). The confirm card says the delete is permanent
  and that files git ignores (`.env`, build output) go too. Branches still only go with `git branch -d`.
- **Rename first, `rm -rf` later.** The folder is renamed to `.<name>.keel-deleting-<8 hex>` in its own parent
  (same volume: one atomic, instant rename), git's record and the merged branch are handled as before, and the
  renamed folder is deleted on a queue of its own after the outcome is reported. `rm -rf -- <path>` runs only on a
  path that passes `DeletingFolders.refusal` (absolute, clean, not `/` or home, Keel's exact name pattern, the
  parent it was renamed in, not a link). A scan deletes leftovers of an interrupted delete, only names matching
  the exact pattern, only in folders it walks or next to worktrees it lists, and never lists them as repos.
- **Move to Trash is the default; Delete for good is a choice.** The Cleanup tab bar, "Move to Trash | Delete for good" (it
  first lived in Settings > Advanced; the safe choice comes first). Delete for good was the default at first; after a
  screenshot review the main button being red by default read as too much, so the Trash is the default again. A stored
  mode is kept only when `Config.worktreeRemovalChosen` is true (set the moment the person picks either one): every older
  file holds `"delete"` because the old default was saved with every other setting, so a stored "delete" cannot tell a
  choice from the default and decodes as the Trash, the safer side. Someone who did choose Delete for good picks it once
  more. The mode shown on the confirm card still travels with the removal.
- **Still Trash.** `node_modules` (the person said only the worktree) and kept-safe worktrees ("Remove anyway"):
  they may hold ignored files such as `.env`, and the confirm card already explains the rescue steps.
- **No full rescan after an action.** Rows are removed (ticks cleared) when the card is confirmed, a quiet line
  says "Removing N worktrees…", and when the work ends only what did not happen is put back (skipped worktrees,
  with their old data and ticks), a record git kept is shown as "deleted folder still listed", sizes missing are
  measured, and the cache is saved. "Check again" still scans everything. Prune and node_modules work the same
  way. The older rule that a scan must follow every action is gone.

## Pause agents when memory is tight (unreleased)

- **Request.** "An option to pause and resume sessions: if memory is elevated, pause a session and once we have
  memory continue it, just for the ones we do automatically." Settings > Pause agents > "When memory is tight":
  Off (default) / Very tight (Critical) / Getting tight (Elevated or Critical). *(Config.pauseOnMemory, MemoryPauseRules)*
- **A waiting hook, not SIGSTOP.** The first idea was to freeze the agent process. Rejected: a stopped foreground
  process is put into the background by the shell's job control, which breaks the interactive session (the terminal
  gets the prompt back, the agent is "Suspended", and `fg` is the person's job); and a frozen agent has open network
  streams that time out and fail when it wakes. The hook is already installed for Session limits, runs before every tool call,
  and can simply not return for a while, so the agent stays exactly where it is, in its own terminal, and goes on by
  itself when the script exits. *(keel-guard.sh)*
- **One global `memory` guard file, a different effect.** Same two lines (expiry, reason) as the other guard files, but a
  live file makes `PreToolUse` WAIT (poll every 2 s) until the file is gone or expired, then exit 0 so the step runs.
  `UserPromptSubmit` never waits (the person is there). A limit pause (the existing files) still stops, and wins. The script
  still never writes, never uses the network, allows on any doubt and keeps the fast path and `KEEL_GUARD_OFF`. The wait is
  capped at 540 s per step (an optional third argument, default 540); at the cap one step runs and the next waits again.
- **Hook timeout 600 s on PreToolUse, for Claude Code and Codex.** The entry's `timeout` (seconds) must exceed the wait.
  Claude Code's hook `timeout` is in seconds. Codex's `hooks.json` entries already had a `timeout` in seconds (Keel wrote 5), so it
  gets 600 too and no smaller cap is passed. It is written only while a memory level is chosen; an existing entry with the
  right command and the old 5 s is fixed in place through the normal guard edit (backup rules unchanged); with the option off
  an entry is never touched, because Codex asks the user to trust a changed hook again.
- **Hysteresis and safety.** Hold after 10 s at or above the level, lift after 30 s below it. Keel rewrites the file every
  tick with an expiry 2 minutes ahead, so a quit or a crash lets the agents go within 2 minutes; the file is also deleted at
  launch, at quit and when the option is turned off. A hold never lasts more than 30 minutes in a row. Resume now
  lifts at once and blocks a new hold until memory has been below the level for 30 s once (so it cannot snap back); the cap
  does the same.
- **Honest about what it does.** Holding agents stops them adding to memory use (new builds, tests, servers); it does
  not free the memory they already use. Only agents that are working are held, since only they run tool calls; and
  only memory pauses resume by themselves, a pause near a limit still waits for **Resume**. The words say so.
- **Same opt-in as Session limits.** The check lives in the same hook entries, so choosing a level the first time shows the
  same confirm card (`guardInstallDetails`), and the hooks stay while either the limits switch or a memory level needs
  them (`guardWanted`). A hold is made only while at least one folder really has the guard.
- **Quiet.** One notification when a hold begins ("Agents paused" with the Review action when leftovers exist), none when it
  lifts. The memory alert is always sent first (a short spike is never missed); the "Agents paused" notification reuses its id and
  replaces it, so a rise leaves one notification, not two. Usage stats (opt-in): `memory_pause_started [level]`, `memory_pause_lifted [reason, duration]`, and
  `feature_toggled [memory_pause]`; no paths or names.

### Also freeze running commands (unreleased)

- **Request.** The hold stops an agent at its next step; a test suite or build already running keeps going and keeps using
  memory. The owner wanted an extra, immediate pause that freezes what the agents started and unfreezes it when memory
  recovers. Settings > Pause agents, right under the memory pause choice (only while it is not Off): "Also freeze running commands".
  Opt-in, off by default. *(Config.freezeCommandsOnMemory, FreezeRules, FreezeSchedule, ProcessFreezer)*
- **SIGSTOP is right here, and wrong for the agent.** The memory pause itself still uses a waiting hook (see above). Commands are
  different: they are not foreground processes of a terminal and have no hook to wait in. **Never the agent process itself**:
  freezing a foreground terminal process triggers the shell's job control (the terminal gets its prompt back, the agent shows
  "Suspended" and `fg` becomes the person's job), which breaks the session. The same reason excludes any agent process below a
  session, but its commands are still frozen (an npm-installed Codex is a node wrapper around the native program that starts them).
- **Only at Very tight, only while a hold is active.** Freezing is a stronger step than waiting, so it needs the polled pressure to
  be Critical, whatever level the hold was chosen at (a hold at Getting tight freezes once the pressure reaches Critical). It
  never freezes without a hold: Resume now, the cap and the setting turned off all end it too.
- **What is excluded.** The agent; MCP servers (an in-flight MCP call would hang) and everything below them; the Codex background
  service; Keel and its scripts (`keel-*.sh`, with the guard's `sleep`: freezing the guard would stall the very hold that is
  running); other users' processes; zombies; processes someone else already stopped (Keel would otherwise continue a process the
  person stopped with Ctrl-Z); apps (`.app` bundles: freezing a window freezes its app); macOS's own folders; anything without a
  readable start time. Everything else below a working session is frozen, a parent shell together with its child included.
  Commands the Codex background service runs for a terminal `codex` are not below the session process, so they are not frozen.
- **Identity.** (pid, start time) as everywhere in Keel (`StopPlan`), checked right before SIGSTOP and again before SIGCONT, so a
  reused pid is never signalled. Owner is checked too.
- **90 s on, 30 s off.** A frozen command cannot answer anyone: agents have time limits on commands and network peers time out. So a
  stretch never exceeds 90 s, then the commands run for at least 30 s before another stretch. They continue 10 s after the pressure
  left Critical (a flicker does not thaw and refreeze). A command frozen past its agent's time limit may be stopped and retried by
  the agent; the Settings caption says so. A stretch that finds no command freezes nothing and sends no event.
- **Crash safety is mandatory.** A frozen process never gets better by itself. (1) A small record file (pid + start time only)
  is written before the first signal and read at launch, where every recorded identity that still matches gets SIGCONT. If the
  file cannot be written nothing is frozen. (2) A detached watchdog, `/bin/sh -c 'sleep 100; kill -CONT <pids> 2>/dev/null'`,
  is started per batch (shorter for a later batch of the same stretch, so all end together), through `Shell.startDetached` (no
  input or output, not waited on, not killed by Keel), so a Keel that crashed and is never relaunched still continues everything.
  Only integers reach the shell. **Known risk:** the watchdog is not cancelled when the commands were continued normally, so for
  up to ~100 s a recycled pid could receive a SIGCONT. It is CONT only (harmless to a process that is not stopped) and the window
  is short; cancelling would leave an orphan `sleep` and add code for no gain.
- **Reading the process table.** The scan Keel already does keeps no flat list and does not read shells' arguments, so
  `FreezeSnapshotReader` reads the table itself, only while a stretch is on: parents for every pid, then the path and (for shells and
  agent/MCP candidates) the arguments only for the processes below a working session, cached by (pid, start time, name).
- **Quiet and honest.** Now: "N commands frozen." in the "Agents paused" block, nothing at 0; no notification. Usage stats
  (opt-in): `commands_frozen [count]` (a range), `commands_thawed [reason, duration]` (reason recovered, manual, cap, off or quit;
  duration in ranges), and `feature_toggled [freeze_commands]`; no names or paths.

## Answer permission prompts in Keel (unreleased)

Decided: an opt-in setting that puts the agents' permission prompts on the Now tab and in a notification. Keel adds one
`PermissionRequest` hook (`keel-ask.sh`) to Connected Claude Code profiles and Codex folders; the script writes the request
into a private folder and waits for Keel's answer.

- **`PermissionRequest`, not `PreToolUse`.** `PermissionRequest` runs only when the agent would have asked the person, so
  Keel is asked exactly when the terminal would be. A `PreToolUse` hook runs for every tool call and would have to
  decide for itself what needs asking, which means Keel judging what is safe. It does not: it only relays.
- **Keel never allows by itself.** There is no rule, remembered choice or timeout that allows. Every failure (Keel closed,
  stale heartbeat, unwritable folder, timeout, a request Keel cannot read) ends with no output and exit 0, which makes the
  agent ask in its terminal. Exit code 2 is never used because it blocks the agent.
- **Allow is hidden in notifications for long commands.** A banner cuts text. Allow is offered there only when the whole
  command is in the banner (at most 120 characters, one line); otherwise the banner has Deny and the line "Review it in
  Keel to allow it." Nobody should approve what they could not read. The Allow action also needs the Mac unlocked
  (`authenticationRequired`).
- **No Allow at all for what Keel cannot show whole.** The panel shows up to 300 characters and 8 lines, unclipped. A
  command that is longer, or that has characters that do not show on screen (control characters, ANSI escapes,
  zero-width or text-direction characters such as U+202E, unusual spaces), gets no Allow in the panel or the
  notification: only Deny and Answer in terminal, with a line that says why. Hidden characters are shown as markers such
  as `<U+202E>`, never dropped: dropping them would show a command that differs from the one that runs. It is one pure
  rule (`AskRules.canAllowInKeel` / `mayAllow`), checked by the row, the notification and `answerAsk`. Text that only
  looks like a marker, or an emoji with a variation selector, also loses Allow: the safe side.
- **Allow only for a request Keel shows whole (2026-12-07).** A shell command and a web search are shown whole (the
  command, the query). A file edit (Keel shows the file, not the change), a web fetch (the site, not the address, which
  could carry data out), a tool of an MCP server or any other tool (its name, not what it is given) is not: those get no
  Allow in the panel or the notification, only Deny and **Answer in terminal**, where the agent shows all of it, with a
  line that says which part Keel cannot show. `AskSummary.partial` and `AskVisibility.partial`; `AskRules.caption(for:)`
  words the line per kind. Keel's own Allow for such a request is refused in `answerAsk` too.
- **The Codex /hooks hint goes once it is done.** Keel cannot read Codex's trust, but a request from Codex proves it:
  once one arrives, Settings stops showing the hint (`AppModel.showsCodexTrustHint`), until Keel adds its entry to a
  Codex folder that had none. The hint is worded to stay true either way ("If Codex still asks in its terminal: ...").
- **No `AskUserQuestion` answering.** That tool asks the person something; an Allow or Deny does not answer it. The script
  and the reader both skip it, so the question stays in the terminal.
- **The timeout falls back to the terminal.** The script waits 2 minutes (the hook's timeout is 150 s) and then prints
  nothing. Keel drops the request 5 s after the cap. Long waits would hold the agent for hours when you are away.
- **A heartbeat, not the process list.** Keel rewrites `ask/.alive` (time and pid) every tick; the script waits only
  while it is under 45 seconds old and that pid exists. A crashed Keel leaves a heartbeat that goes stale, so agents
  never wait for nobody. Content (time and pid) is used rather than the file's modification time so a copied or touched
  file cannot look alive.
- **A private folder, nothing logged.** Requests hold commands and file names, so they live in a 0700 folder
  (`Keel/ask`) with 0600 files, are deleted when answered, expired, at launch and at quit, and are not logged or sent. The
  two stats events carry no text (agent, kind, answer, place and a range of seconds).
- **Needs Show limits and status for Claude Code.** The same Connected profile Keel already edits, so one consent covers
  one set of files. The switch refuses with a toast when there is no Connected profile and no Codex folder, and
  hints offer **Turn on**. Codex needs `/hooks` trust, as for the guard.
- **One banner.** While a request is waiting for a session, its plain "needs you" notification is not sent.

Not known (check by hand, see MANUAL_TESTS): whether the agent's own terminal dialog shows while the hook waits, or only
after it returns nothing (either way the answer in Keel wins when given, and the terminal is used otherwise); whether Codex
requires `hookEventName` in the output; whether Codex keeps trusting a hook after its timeout or `statusMessage` changes.

## Keyboard and VoiceOver (unreleased)

- **Esc peels one layer.** Confirm card, other cards, account dropdown, then (new) Settings back to the tabs, then the panel.
  Command-, toggles Settings and Command-1 to 4 pick Now, Memory, Cleanup, Skills through the hidden main menu (the same trick
  as Cmd-Q and Edit), only while the panel is open. The tab tooltips name the shortcut.
- **Names, values and traits live in the design system**, not at every call site: `Switch(label:)` and `SegmentedChoice(label:)` take the
  row's title; switches say On or Off, chosen segments are selected, disclosures say Expanded or Collapsed, checkboxes say Selected, Not
  selected or Some selected, section titles are headers, cards are modal and their scrims hidden. No `.isToggle` (macOS 14 only).
- **A confirm card has Cancel on Esc and, unless it is destructive, Return on the confirm button.** A destructive card has no default, so
  Return can never delete.
- **Every toast is announced** to VoiceOver (high priority). An error toast (`showToast(_, isError: true)`, for failures the person must act
  on) has a red mark, stays 12 s instead of 5 s and a click hides it; ordinary toasts still let clicks through.
- **The introduction is slower and under the person's control**: 5 s a step, Back and Next always, it waits while the pointer is over the
  panel (a step finishes arriving, then holds) or VoiceOver runs, and each step title is announced.
- **Limit-pause notification has a Resume button** (category `KEEL_LIMITPAUSE`), the same intent as Resume on the Now tab, without opening the panel.
- **Contrast**: dark text3 #9296A0, light critFill #C43328, critText #B52E24, goodText #16703B, warnFill #B57F12 (icons, dots and bars only);
  the chosen segment has a 1 px line. Switches follow macOS and iOS: a white knob in both states, on a green track when on and a neutral grey track when off (the owner asked for this instead of the earlier dark knob and outline).

## Stuck subagents (unreleased)

- **Say "may be stuck", never "is".** A long Bash command, a slow tool or a model that is thinking looks the same as a
  hang from outside, so the words, the row and the notification all say "may be". The cost of a wrong "is" is a
  person killing good work.
- **Three rules, not one timer.** No progress for 5, 10, 20 or 30 minutes (default 10) while no tool runs; a Bash
  command running over 12 minutes; any other tool running over 35 minutes. A tool in flight is not silence, so the
  quiet-time rule skips it, and the tool rules have their own, longer limits.
- **Never while Keel or you caused the wait.** A session that needs you, a usage-limit pause, the memory pause and
  frozen commands all hold the verdict (the agents were told to wait). Time asleep and time held do not count.
- **Hooks, not transcripts.** A small script (`keel-subagent.sh`) keeps one tiny file per running subagent: ids,
  times, the tool's name and the first 80 characters of a Bash command (secrets masked). It never reads a prompt or
  an answer, and leaves within a few milliseconds for every call that is not a subagent's. *(SubagentHookEditor,
  SubagentFiles, SubagentRules)*
- **One notification per episode.** It is announced once, and again only after the subagent made progress and
  stalled again. The Now-tab line and the menu bar colour show it whatever the notification switch says.
- **The setting is split.** The switch "Tell me when a subagent may be stuck" is under Alerts and prompts, where the
  other notifications are. "Counts as stuck after" is a threshold, so it is under Advanced > Thresholds.

## Notifications that arrive (unreleased)

- **A fresh identifier for every event.** macOS swaps a delivered notification whose identifier is reused, often
  without a banner, so the second "needs you" of one session could be silent. The Notifier adds `#e<serial>` to
  every id; clicks, cooldowns and usage stats use the id without it. *(NotificationIds)*
- **Time-sensitive for what is urgent.** Needs you, questions, permission prompts, stuck subagents, "Memory is very
  tight" and the test are marked time-sensitive. macOS lets those through a Focus only for an app with Apple's
  entitlement, which needs a provisioning profile Keel's builds do not have, so for now the answer to a Focus is
  "allow Keel in the Focus". *(KNOWN_LIMITS)*
- **Show the state, offer a test.** Settings > Alerts and prompts says what macOS says about Keel's notifications and
  has a **Send test** button on that row; failures are logged (kind and reason, never the text).
- **A held "needs you" is not lost.** With "Answer permission prompts in Keel" on, the banner for a prompt is held
  while Keel waits for your answer. Turning that setting off releases the held banner on the next tick.

## Calmer notifications (owner's decision 5, 2026-12-07)

- **Two levels.** **Right away** (sound, time-sensitive): an agent needs you now (a question, a permission prompt), Keel
  paused an agent at a limit, memory is very tight, sleep was left off after lid-closed mode. **Later** (silent):
  everything else (finished, stuck subagents, sessions using tokens fast, usage credits, resets, quiet for a while,
  grows fast, updates, Agent Awake letting go, the lid check, the lid-closed offer). Later notices are collected into
  one banner at most once an hour (one notice as itself, several as "N updates from Keel") and held between 10 pm and
  8 am by default (`Config.notices`). This replaces "time-sensitive for stuck subagents and tokens fast" above: three
  fast sessions no longer give three chimes. Messages that answer a click (switched account, a terminal that could not
  open) are never held. *(NoticeLevels, NoticeDigest, NoticeSchedule, AppModel.notice)*
- **Nothing stays after it stops being true.** One check per refresh takes back every notification whose cause ended:
  a session that quit or whose turn ended, a "finished" followed by a new prompt, memory back to normal, a pause that
  lifted, a stuck subagent that moved on, Agent Awake on again, normal sleep back, "Keel X is available" once X runs.
  A "needs you" is NOT taken back while the session is still working: a subagent's tool can replace the event while the
  prompt still waits, and a false "it is over" would hide a real wait. *(NoticeTakeBack, AppModel.reconcileNotices)*
- **One name for an account and a session.** "Claude · Work" (no account name with one account), "Claude Code in
  API refactor" (the tab title when Keel has read one, else the folder), in every notification. *(NoticeNames)*
- **Keel says when it could not tell you.** When an agent needs you and Keel's notification could not reach you
  (notifications off, alert style None, never allowed), the Now tab and the menu bar say so once, with Open System
  Settings or Allow. The Notifier keeps what macOS said at every delivery, so this is current without opening
  Settings. *(NoticeProblems, AppModel.noticeProblem)*
- **A prompt is seen within a second.** Keel watches its hook events folder and refreshes as soon as a prompt that
  waits for you lands, instead of on the next 15 s tick; before, a subagent's next tool could replace the event file
  first and the prompt was never seen. *(AppModel.ensureEventWatch, NoticeRules.isWaitingEvent)*
- **A held banner is held only for a permission prompt.** With "Answer permission prompts in Keel" on, only a
  permission prompt waits for Keel's own request; a question, an MCP form or any other wait is announced at once
  (before, it could be held for a request it was not, and never sent). *(AgentNoticeRules.isPermissionPrompt)*
- **The lid-closed password prompt opens only from a click.** It used to open by itself whenever agents started
  working, taking keyboard focus from the terminal. Now the footer offers "Start lid-closed mode" (and one Later
  notification per burst of work); a cancel holds nothing back. Every other lid-closed rule stays. *(AppModel+LidMode)*
- **Agent Awake never says "paused".** After its time limit it "turned off" (the switch is off); for heat or the
  battery it "is waiting" (it goes on by itself). Not chosen: remembering Agent Awake across launches.

## Settings by subject (owner's decision 6, 2026-12-07)

- **One place per subject.** Settings is Accounts, Agents, Usage limits, Memory, Mac, Appearance, Backups, a smaller
  Advanced and the footer. Before, it was sorted by mechanism (alerts / pauses / thresholds), so memory was in four
  places and usage limits in three, and two notifications that are on by default could only be turned off inside
  Advanced. "Alerts and prompts", "Pause agents", "Thresholds" and "Usage limit resets" are gone as headings; every
  control moved, none was dropped (the table is in `Sources/Keel/Settings/README.md`). The old link targets stay as
  aliases. *(SettingsView, SettingsSection)*
- **Each number under its switch, only while it is on.** Scheduled resets and Recent resets (under A usage limit
  resets early), the 5-hour and weekly levels (under Pause agents at > Different, no fold), Budget per session (while
  pausing), Quiet hours' From and Until. Exceptions, on purpose: a number another screen also uses stays visible with
  its notification off: "Counts as left running after" (the Memory tab's offer to stop), "Counts as stuck after" (the
  Now tab's stuck line) and Fast use without plan limits (the Now tab's fast-use lines).
- **What can't apply is hidden.** Codex budget and Codex fast-use stepper without Codex; the battery floor and the lid
  rows without a battery; the lid footnote while lid-closed mode is off; Fast use without plan limits unless an account
  uses an API key or a cloud provider (or a value was changed); the update switch in a build without an update
  address; Open at login is off and dimmed where it cannot work (a temporary copy, the disk image), and the place note
  offers Move to Applications instead. A switch that cannot be used dims (`Switch` reads `isEnabled`).
- **Each error under the control that caused it.** `settingsError` is still one string many features write; Settings
  decides where it belongs when it arrives: the control the person used in the last two minutes, while Settings is open.
  Only a problem no click caused (an unreadable `config.json`) is at the top, with Dismiss. Closing Settings clears a
  placed error. The launch-time Open at login repair shows under its switch. *(SettingsViewModel.error(at:))*
- **"Keel always tells you when an agent needs you" is gone.** It was false with notifications off or an account
  without Show limits and status. "An agent needs you" is now a row with Send test and a line that says so only when
  it is true, else names the gap with Turn on. The notification status shows at the top only when there is something
  to do. *(SettingsText.needsYouCaption)*
- **Pause agents at uses the Now tab's words.** Don't pause | At 90% | Different. At 90% while on now sets both levels to
  90% and keeps the budgets (before, it also cleared them, because budgets lived in the Custom fold). One Codex step
  for permission prompts and pauses, said once at the top, gone once a Codex request reaches Keel.
- **Open at login waiting for approval reads on.** It is what the person asked for; tapping it off unregisters.
- **Something grows fast has an Off.** A switch (`Config.notifyLeak`, on by default, so nothing changes for anyone who
  never touches it) with the GB stepper under it while on, like every other number. Off stops the notification only:
  the Memory tab's card and the menu bar mark stay, because they tell you without interrupting.

## Move Keel to Applications (owner's decision 7, 2026-12-07)

- **Asked once per copy, on first open from a disk image or Downloads** (or any temporary copy macOS made): the panel
  opens on "Move Keel to Applications?" with Move / Not now. Never at launch from a build folder; Settings > Mac keeps a
  Move to Applications button wherever Keel is not in Applications. *(AppMoveRules.shouldOffer)*
- **The usual way apps do it, with one rule about the person's copy:** from Downloads it is a plain move (one rename of
  the bundle the person just opened; nothing copied and deleted); from a disk image, or when a rename cannot cross
  disks, it is a copy and the original stays. The copy goes to a hidden name first, is checked (app id, versions, its
  program, the signature when the original's checks out) and only then renamed into place. The download quarantine
  comes off the copy in Applications, or macOS would run it from a temporary copy again and Open at login would still
  not work (the person already opened this build). Then the copy opens as a new instance and this one quits; the new
  copy also asks older copies to quit. *(App/AppMover.swift)*
- **Already in Applications:** an older Keel is replaced only after Replace and goes to the Trash (put back if anything
  fails); a newer one is offered to open instead. **No write access:** the card says so and opens Finder for a drag
  (Finder asks for an administrator). Keel never asks for an administrator password itself for this.
- **Opening Keel again shows the panel** (`applicationShouldHandleReopen`): a menu bar app has no window, so a
  double-click in Applications used to do nothing.

## Motion (unreleased)

- **Why the change.** The owner asked for animations ("Please add animations"). Instant changes also hid what
  happened: a row that vanished after Stop, a question card that appeared, a fold whose content simply popped in.
  Motion now carries that information, and nothing else. The earlier rule ("No animations at
  all") is kept above as history.
- **Productivity-tool restraint.** Keel is opened many times a day for a few seconds, so motion is short and
  quiet: opening or arriving 250 ms, closing or leaving 150 ms, a press 100 ms, all on cubic-bezier(0.22, 1,
  0.36, 1) (fast start, soft landing). No springs, no bounce, no overshoot, no loops, no pulsing dots or spinners.
  *(Motion.open, Motion.close, Motion.press)*
- **Only position, scale and opacity.** Content moves 4 pt (folds, rows) or 6 pt (toasts, the confirm card); a
  pressed button scales to 96 %; a leaving row shrinks to 98 %. Folds also grow in height through SwiftUI's own
  transition, and a bar's fill length glides to a new value. Nothing else animates. *(Motion.swift)*
- **Where it moves.** Buttons (press), folds (the chevron turns from right to down, the content fades in with a
  small drop), the tab switch (the content crossfades in 150 ms; the panel and the tab bar do not slide, only the
  selected pill moves to the new tab), rows that come and go while you look (sessions, the "Waiting for you"
  question, worktrees removed by Cleanup, rows removed after a Stop), the toast and the confirm card, the main
  Cleanup button's words, a session's state word and dot, bar fills, and the screens of the first-launch setup.
- **Never on an ordinary refresh.** The panel refreshes every 2 s. A list animates only when its rows change (a
  key of row ids, compared by the view: `.animation(..., value: ids)`), never when only numbers change; a bar's
  fill animates only when its own value changes and never on first appear. The animation is attached in the
  view, not with `withAnimation` around the store's refresh, so it cannot leak into the rest of the panel.
  Rows that change on ordinary refreshes ("What's using memory") get no transition at all: they change at once.
  *(NowView, MemoryView, WorkspaceView rowKey / staleIds; GroupRowView.animatesRows)*
- **Reduce Motion.** With System Settings > Accessibility > Display > Reduce motion on, nothing moves or scales:
  each change is a 150 ms crossfade (the chevron and the bars change at once, the press only changes colour). A
  fold opens and closes at once, with no animation around it, because a crossfade would still animate the height
  and slide the rows below; only the fold's content fades in (its transition carries its own 150 ms fade).
  Views read `@Environment(\.accessibilityReduceMotion)`; button actions read
  `NSWorkspace.shared.accessibilityDisplayShouldReduceMotion` (`Motion.reduceMotion`). *(Motion.swift)*
- **What stays still, on purpose.** The popover opening, hover (an instant colour change), the switch thumb, menus,
  scroll jumps to a section, the account dropdown and the other floating cards (Add account, compare, global
  skills). The first-launch boat keeps its own one-time settle (a TimelineView) and is still the only motion that
  runs longer than a fraction of a second.

## Screenshot review fixes (unreleased)

- **Short titles beside a button.** The memory pause block is titled "Agents paused"; how tight memory is goes on the
  line under it ("Memory is very tight. They carry on by themselves when memory frees up.", up to three lines) and in
  the header's memory dot. The title never truncates beside **Resume now** at 380 pt, which keeps its full width.
- **Two lines per process.** A process row on the Memory tab shows its name, pill, size and stop icon, then one fact:
  for a leftover how long it has been quiet and its port (or kind), for a live process its CPU and running time. Who
  started it, the command and the closed-session reason are behind the row's own **Details** (the shared chevron and
  reveal). VoiceOver still reads every line on the row's first element, so closing the fold hides nothing from it.
- **The part that tells groups apart goes first.** A leftover group is titled by its folder ("api") with the tool on
  the second line ("Claude Code · 2 processes"); group titles have the layout priority, are cut at the end (never in the
  middle), and the small bar is left out when the title would otherwise be cut (ViewThatFits; the size keeps its
  column).
- **Setup screens scroll and say so.** Every setup screen scrolls; a short fade at the bottom shows while more is below
  and goes once the end is in view. Text beside a switch or button takes the remaining width (no Spacer) and the row is
  as tall as its words at that width, so a caption is never measured at one width and drawn at a narrower one.

## Usage credits and sessions using tokens fast (unreleased)

- **From numbers Keel already reads.** Claude Code's status line and hooks and Codex's session log; nothing new from the
  network, no transcript. *(SpendRules, BurnRules, flows/credits-and-burn.md)*
- **An estimate is marked as one.** Codex reports its credits; Claude Code does not, so Keel infers them from the
  conversation costs past a limit and writes "≈" in front. *(SpendText)*
- **Quiet by default.** At most one credits notification per account and limit window, and one token-burn notification
  per session and window, only at the red level; the amber level is a line on the session row. *(SpendWords, BurnRules)*
- **Pausing instead of credits is opt-in** and uses the existing Session limits guard, not a new mechanism.
  *(SessionLimitRules.creditsThreshold)*

## Folders macOS blocks in Cleanup (unreleased)

- **Say why a folder looks empty.** A scan folder macOS refuses (Don't Allow on Desktop, Documents or Downloads, a
  volume) is recorded instead of skipped, and the Cleanup tab shows a card for it. *(RepoDiscovery, BlockedFolders)*
- **`tccutil` only for Keel, only on a press.** "Ask again" runs `/usr/bin/tccutil reset <service> app.keel.mac` for
  the services Keel knows, never through a shell and never for another app; a failure opens System Settings instead.
  *(FolderAccessRules.resetArguments, AppModel+FolderAccess)*
- **Not remembered.** The blocked list is not written to the scan cache, so a fixed permission never shows a stale card.

## Back up first in the setup (owner's request, 2026-12-08)

- **A recommended backup step, not a required one.** The owner asked for a backup at install that the user can see and
  take any time; a step before the consent screen ("Back up your settings first", Back up now / Skip) shows what is in
  it and what never is before anything changes, while Skip stays free because Keel already backs up by itself before
  its first change to any file (a forced step would only add a wait). Its list is built from `BackupRules.plan`, so the
  words cannot drift from what is saved. Its small picture is quiet line art (the owner picked it from five options on
  2026-12-08): two hairline folders in a frame named "On this Mac"; it draws in once and rests, and its only loop runs
  while the backup itself runs (files crossing to Backups); green appears once, when the backup is done; one still per
  state with Reduce motion. *(OnboardingBackup, BackupScreen, BackupTossPicture)*

## Setup steps are remembered one by one (owner's request, 2026-12-08)

- **Keel records which setup steps the person has been through** (`Config.setupStepsSeen`: the steps' fixed ids
  "goals", "folders", "backup", "changes", "done"), so a version that adds a step shows only that step. The owner's
  words: "if in future we add a new feature for which we want to show an onboarding step, we can just show that step."
  Adding one is a case with its id, its place in `OnboardingModel.setupOrder`, its rule in `SetupSteps.applies` and its
  view (recipe in Sources/KeelCore/Onboarding/README.md). Ids are never renamed or reused; ids a newer Keel wrote are
  kept as they are. *(SetupSteps, OnboardingModel.Screen.id, Config.setupStepsSeen)*
- **A step counts as seen when the person gets past it**: Continue, the step's own Skip, the setup going on without it
  (the consent screen when nothing edits a file), Open Keel, or "Skip for now" (the whole setup, so every step of it).
  **Later** marks nothing: the steps come back on the next launch, never twice in one launch. A step that does not apply
  (the folders step with only `~/.claude`) stays unseen, so it shows once it applies (a second Claude folder later).
- **New steps never pop up.** The first setup still opens the panel by itself once. After an update the unseen steps
  show the next time the person clicks the menu bar icon, in place of the Now tab ("New in Keel · 1 of 2", Later at the
  top right); never when the panel opens on Settings, from a notification or a link. Keel waits until it has read the
  logins (the folders step ticks "Part of" from them).
- **Migration.** A file without the list made by a finished setup counts Keel 1.0.0's steps (goals, changes, done) as
  seen, and the folders step too when the old one-time folders review was closed (`foldersReviewed`, now read only for
  this and no longer written). An update from 1.0.0 therefore shows exactly the folders step (when it applies) and the
  backup step. `Config.onboardingDone` keeps its meaning: the first setup was finished or skipped (first setup vs the
  steps that are new).
- **The ending of a run of only new steps.** "You're set." shows only when it is itself unseen (screen 1 always brings
  the consent screen and "You're set." with it: nothing that edits a file is set up without the consent screen). A run
  without it closes on its last step and one toast says "All set." ("All set. Keel's account list is updated." after an
  account change): the smallest ending that still says the steps are done, without a screen of switches that were already
  answered.
- **This replaces the separate one-time folders review** (`isReview`, `foldersReviewed`, "One login, one account",
  Done): one mechanism, not two. Its job is the folders step's: every account besides `~/.claude`'s has a row with
  Separate account (what it is now, ticked at first) / Part of <account> / Ignore. "Part of" is ticked at first only
  when Keel thinks the account shares a login with another (`partOfSuggestions`), with the reason shown ("Signed in as
  the same login as Work"). Part of and Ignore for an account are applied on Continue behind one confirm card with the
  words of Settings' own cards (Count as part of, Remove), through the same `removeAccount`; Ignore also puts the folder
  in `ignoredFolders`. A found folder's earlier choice (a link, an Ignore) stays as it is until the person changes it.
- **Run setup again.** "Play introduction" is renamed **Run setup again** (Settings > Advanced, row "Setup") and is also
  in the menu bar icon's right-click menu ("Run setup again…", under Settings…): one name for both. It runs every step
  that applies as a replay (nothing ticked; only what the person confirms is applied) and marks steps seen as it goes.
- **Usage stats.** No new event and no new value: a run after an update sends `onboarding_step_viewed` with the same
  fixed screen numbers (1 to 7) for the screens it shows, and not `onboarding_started`, `onboarding_skipped` or
  `onboarding_completed` (those stay the first setup's funnel and the replay's). Later sends nothing.
- **The terminals step (owner's request, 2026-12-08: "The terminal setup should be part of onboarding").** Id
  "terminals", after the folders step and before the backup step, only with two or more accounts (counting what the
  folders step's choices will make), zsh, bash or fish, and the shell hook not on; it follows those choices until the
  person goes past the folders step, then its place is fixed. It shows the exact lines and file, so its **Turn on** is the
  consent and runs Settings' own connect path (backup first, `.keel-backup`, the same errors, shown under the buttons);
  Settings' card appears only when it carries a warning the step does not (the person's own CLAUDE_CONFIG_DIR). Nothing
  edits a shell file before that press. **Not now** (Esc) counts it as seen. People who update with two accounts see it
  once as "New in Keel". *(OnboardingTerminals, SetupSteps.applies, AppModel+ShellHook.connectShellHookFromSetup)*
- **The status line step (owner's request, 2026-12-08: "Detect that Keel's status line is missing or old and ask in
  onboarding to fix it").** Id "statusline", after the backup step and before the consent screen; never in the first
  setup (screen 1's "Don't run out of usage" covers it), so it shows in a run after an update (automatically, once, as
  "New in Keel") and in Run setup again, when an account's folder (its own or one counted as part of it; never an ignored
  one) has "Show limits and status" off, its status line replaced, or Keel's script missing. A project's own
  `.claude/settings.json` is not fixable from there (the Now tab says so). An OLD script body needs no step: Keel writes
  keel-statusline.sh again at every launch. Turn on shows the usual "Show limits and status" card for every folder it
  fixes, then `connectProfile` for each (backup first; a person's own status line keeps running through Keel's); a
  failure is one line per account under the buttons. *(OnboardingStatusLine, AppModel+Onboarding.turnOnOnboardingStatusLine)*
- **The setup shows how Claude Code will look (owner's request, 2026-12-08).** The consent screen, when it turns on
  "Show limits and status", and the status line step show a small drawn terminal: a prompt line and Keel's own status line
  with sample values (~/.claude's account name first with two or more accounts), and "Claude Code shows this line under
  your prompt. If you already have your own status line, yours stays and Keel reads the limits behind it." The sample is
  `StatusLinePreview.sample`, checked against the real script's output in a test, so the two cannot drift.
- **A folder with no sign-in says so on its row (owner's request, 2026-12-08).** The folders step says "Not signed in to
  Claude yet" (and "Codex: not signed in yet" when Codex is on the Mac and the account's Codex folder is known to be
  signed out), with "You can sign in after setup: Settings › Accounts, or the account's checklist." Only states Keel
  already reads; unknown says nothing (a missing Codex sign-in file proves nothing). *(OnboardingSignIn)*

## Terminals and accounts that do what they say (owner's request, 2026-12-08)

- **Why.** A friend opened a terminal "as Personal" and ended up working as Work: the new window opened behind an
  older one, which kept the keyboard; and both folders may have been signed in to one login.
- **Focus.** "Open terminal as" activates the terminal app first (waiting until it is in front), then opens the
  window, then raises it by its terminal device; the panel closes first; on macOS 14+ Keel yields activation to the
  terminal. `TerminalLauncher.openScript` holds both scripts so tests read them.
- **The window says who it is.** The typed line ends with the account, folder and login email (Keel already shows
  that email in Settings; never a token), shared logins, credential variables by name, a `claude` wrapper that picks
  its own folder, and CODEX_HOME. The default account stays `unset`, never `export $HOME/.claude`: Claude Code keys
  its sign-in on the variable as written.
- **Same login.** `SameLoginRules`: one email in two folders is one login unless both name different organisations.
  Shown on the Now tab, the menu bar tooltip and Settings, with Sign in again behind a confirm card and Keep both
  (folders only saved, never the email). Keel never signs anything in or out on its own.
- **Not done.** Typing into Warp or Ghostty (no AppleScript to type a line): Copy command instead.

## Usage from the VS Code extension: the newer of two readings (owner's request, 2026-12-08)

- **Why.** Claude Code's status line runs only in a terminal `claude`. The VS Code and Cursor extension and the Claude
  desktop app never run it, so a friend who works in the extension saw numbers from his last terminal session.
- **What.** Claude Code saves the usage it last loaded in each folder's `.claude.json` (`cachedUsageUtilization`, with
  `fetchedAtMs`). Keel reads only that object (and `oauthAccount.accountUuid`, to check the numbers are this login's)
  and, per account, shows whichever reading is newer: the status line's or the saved one (`ClaudeLimitSources.merged`;
  within one window the higher percent stays, as before). The time shown is that reading's own.
- **Not done, on purpose.** Calling Anthropic's usage address with the Claude Code sign-in (it means reading a token,
  which Anthropic's terms forbid for other apps), reading claude.ai cookies, guessing from transcripts (off by
  multiples), and running Claude Code to refresh the numbers. The Claude desktop app's own usage file is left out too:
  percentages only, no reset times, and reported to have stopped updating in late November 2026.
- **Risk.** The shape is undocumented and Claude Code decides when it refreshes it. Anything not understood gives no
  numbers (never wrong ones); the status line works as before.

## One host table and an honest Jump (owner's request, 2026-12-08)

- **Why.** A friend who works in Cursor saw Jump on chats that have no terminal, and on ~50 Claude Code processes the
  extension had let go of; clicking one brought Cursor forward through a stale environment value and "succeeded". Eight
  places named host apps, and disagreed ("vscode" always meant VS Code).
- **What.** `HostRules` (KeelCore/Sessions) is the one table: kind, bundle ids, .app names, TERM_PROGRAM values, path
  markers (an editor's extension folder still names the editor after its window reloaded). `resolve` reads the clues
  in a fixed order (multiplexer, first .app in the chain, path marker, bundle id, TERM_PROGRAM) and says whether the
  session has a terminal or is a chat panel. `JumpTargetRules` decides the Jump: an exact tab in Terminal and iTerm2;
  "Switch to Warp" for other terminals and apps; "Open Cursor" opens the chat's folder in the editor (that window comes
  forward); nothing when the app let go (parent launchd, no terminal) or no clue names one. Then the row is not a
  button and says "Detached from Cursor · nothing to jump to".
- **Rule.** A session whose owner is gone never falls back to the inherited bundle id: no Jump is better than a wrong
  window. The toast names tmux only for a session inside tmux.
- **For later.** `AgentSession.ownerGone`, `sdkDriven`, `hostInfo` and `rootHasTTY` are there for the "left behind by
  Cursor" rule.

## Editor chats left behind (owner's request, 2026-12-08)

- **Why.** The Claude Code extension of Cursor and VS Code leaks a `claude` per new chat, closed tab, archived chat or
  Reload Window. A friend saw ~50 "agents" started 12 h ago at 0 % CPU, 10 GB: fifty idle rows on Now, fifty groups
  under AI agents, fifty "Quiet for a while" rows with one stop button each.
- **What.** `LeftBehindRules` (KeelCore/Leftovers) judges editor chats only (a chat panel of an editor, or a program in
  an editor's extension folder; never a terminal, an unknown host or an agent app), Idle, not held by Keel, no running
  subagent. *Certain*: the editor let go of it (parent launchd, no terminal) and it is quiet 10 min. *Likely*: 2 h old,
  quiet 2 h, no hook event for 2 h (6 h of quiet when no event is known), and not the most recently active chat of its
  editor and folder (that one is probably the open tab and is always kept). They leave the session lists and "Quiet for
  a while"; the Memory tab has one group per editor under "Left running by agents" ("Left behind by Cursor") with one
  Stop all through a confirm card (one line per chat), calm when every chat is certain, destructive-styled as soon as
  one may still be open; the Now tab has one folded line per editor and a "Worth a look" line.
- **Rule.** Nothing is stopped without the card, and at the confirm only chats still left behind are stopped. A held
  agent, a working one and one that needs you are never judged.
- **Also.** An agent root that is itself a leftover (a headless `claude -p` whose starter closed) now counts in its
  session's `leftoverBytes`, so the memory bar no longer counts it twice.
- **Second round (owner's request, 2026-12-08).** *Slow to show:* the quiet clocks start when Keel starts, so after a
  launch a likely chat appeared only 2 to 6 hours later. The extension starts `claude ... --resume=<session id>` (or
  `--resume <id>`); `ProcessScanner` now reads that id from the FULL arguments (`EditorChatArgs`, kept only when it is
  hex digits and dashes, 8 to 64 characters; never with `--fork-session`), and `TranscriptClock` stats
  `<config>/projects/<encoded cwd>/<id>.jsonl` (cached per id, re-stat at most once a minute; a listing of
  `<config>/projects` at most once per 5 minutes per folder, only when the encoded path missed; the file is never
  opened). With the transcript found, quiet runs from the latest of the process start, the transcript's time, the last
  hook event, the hook's idle time and the last busy CPU reading (`updateBusyMarks`, which never counts Keel's own start
  as activity), and the 6-hour "no event known" wait no longer applies. Without it the old rule stands. *Duplicates:*
  after an extension-host restart two live chats can carry the same id (anthropics/claude-code#75761); every copy but
  the newest by start time is certain, `.replaced` ("Another copy of this chat took over · quiet 12 h"), quiet from its
  own evidence (the shared transcript is the newer copy's). *Spare workers:* old builds leaked pre-warmed workers
  (`--model default` with `--max-thinking-tokens 0`, no id; #15906): certain, `.spareWorker`, after 10 quiet minutes,
  but only with no hook event ever seen and never the newest spare of its editor and folder while the editor holds it
  (the extension may hand that one the next chat). *Opt-in stop:* `Config.stopLeftBehindAutomatically` (off),
  Settings > Memory > "Stop chats editors left behind": the tick stops only chats whose editor let go
  (`.ownerGone`, nothing can reach them) quiet 10 minutes (`LeftBehindAutoStop`); older copies and spare workers wait
  for the person, since two open copies of one chat cannot be told apart, through the confirm card's stopper (StopPlan, identity re-check, SIGTERM), each chat at most
  once, no Force quit, no toast and no notification; the Memory tab keeps one line, "Keel stopped 12 chats Cursor left
  behind · 2.4 GB freed" (memory only). Likely chats, held, Working, Needs-you and terminal sessions are never stopped.
  *Risk:* if a Claude Code version writes a resumed conversation to a new file, the old file's time understates the
  chat's activity; hook events, busy CPU and "the newest chat of a folder is kept" still guard the likely rule, and
  only `.ownerGone` chats are stopped automatically.

## The account in terminal tab titles (owner's request, 2026-12-08)

- **Why.** With Personal and Work open side by side, nothing on a tab says which account its agent runs as.
- **What.** Opt-in (`Config.accountInTabTitles`, off): "Personal · fix-login". Claude Code rewrites the tab title about
  every second, has no setting for its wording, and a hook cannot write to the terminal. So the active-account files
  and "Open terminal as" export `CLAUDE_CODE_DISABLE_TERMINAL_TITLE=1` (Claude Code's title, and its AI session titles,
  off), the prompt sets the title in an interactive shell, and keel-hook.sh prints a `terminalSequence` on
  SessionStart and UserPromptSubmit (Claude Code 2.1.141+). The account is looked up by the shell's own
  `CLAUDE_CONFIG_DIR` in Keel's `tab-titles` list, never `KEEL_ACCOUNT` (a `claude-personal` style wrapper changes only
  the folder). The headline: the /rename title (`session_title`), else the branch from `.git/HEAD` (not main, master,
  trunk or develop), else the folder. Keel's panel drops the "<account> · " again (`TerminalTitleRules.clean`).
- **Not done, on purpose.** `launchctl`: an app from the Dock keeps its own titles. Stop prints only with a session
  title (Stop has none, and the branch would replace a renamed session's title). fish's `fish_title` is replaced only
  while it is fish's own. With the setting off every file is byte for byte as before (tested).
- **Risk.** A Claude Code older than 2.1.141 may report the unknown `terminalSequence` field as a hook error; the
  setting is off by default.

## Unreleased builds (unreleased)

- **The newest main for people who ask for it.** Every push to `main` that passes CI replaces one rolling pre-release,
  `Keel-unreleased.dmg` under the tag `unreleased`, with the notes that are not released yet. It never changes
  `VERSION`, `CHANGELOG.md` or `version.json`, so installed copies are never told about it.
  *(.github/workflows/unreleased.yml, RELEASING.md)* *Changed (unreleased):* it is now **Keel Canary**
  (`canary.yml`): built on every push to `main` that changes the app, without waiting for the tests, and each build
  is its own pre-release and tag, `vX.Y.Z-canary.N` (the next minor after the last release, then the run number), so
  older ones stay available. The Release workflow skips `-canary.` tags; the old rolling `unreleased` release is
  removed by the first canary run.

## Not built yet (decided order)

1. Export / import bundle (settings, prompts, lockfile; no secrets).
2. ~~One folder per feature for the older features (Library and Accounts already follow it).~~ Done: every
   file now lives in a feature folder in both targets, with a README in each (see `docs/ARCHITECTURE.md`,
   "The folders"). Files were moved only; no code changed except the layer line in each
   moved file's header comment.
3. ~~Lid-closed mode~~ (built in v0.5.0 after the user's approval), notch variant, ~~onboarding~~ (built in
   v0.9.0, see below),
   ~~licensing (one-time key, activation limit)~~ (built in v0.8.0, see "Licensing and updates (v0.8.0)"; the
   offline *signed* licence and the license Worker were never built, and since v0.10.0 are not planned: Keel is
   free), Developer ID signing.
