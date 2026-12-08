# Sessions (KeelCore side)

This folder is the engine behind every **agent session row** in Keel: it turns a process that looks
like Claude Code or Codex into a session with a status (Working, Idle, Needs you), a name, a model, a
branch, a terminal it can jump to, and a notification key. It also holds the **Connect Claude Code**
integration: the two small scripts and the edit of Claude Code's `settings.json` that make Keel's
status exact. It has no UI. The store side (tick, details refresh, Codex wiring, notifications) is in
`Sources/Keel/Sessions/` and `Sources/Keel/Store/`; the Codex rules are in `Sources/KeelCore/Codex/`.

**Flow:** how the data moves, step by step: [Codex "Needs you"](../../../docs/flows/codex-needs-you.md), [session details](../../../docs/flows/session-details.md).

Written for a senior React/TypeScript developer who is new to Swift. No file here imports SwiftUI or
AppKit.

## What, why, how

**What the user sees.** A row per running agent on the Now tab ("dunder · Working" over "main · 12 min")
with a status dot and a Jump button, under the card of its account; the Memory tab shows the same session
with its memory and the processes in its tree. Behind it:

- **Status.** Working, Idle, or Needs you (with the question the agent asked).
- **Name.** The terminal tab's title when known, else the folder; the line under it holds the branch and
  age (`SessionLabelRules` joins the parts each screen picks).
- **Usage.** The five-hour and weekly limit bars for each Claude profile (from the status line).
- **Jump.** Brings the right place to the front: the exact tab in Terminal and iTerm2, the app for other
  terminals ("Switch to Warp"), the editor window of the session's folder for an editor's chat panel ("Open
  Cursor"), or the app (an agent app, an editor's own terminal). A session whose app let go of it (an editor chat
  after a reloaded window) has no Jump: its row says "Detached from Cursor · nothing to jump to".
- **Connect Claude Code** (Settings): makes all of the above exact instead of guessed.

**Why.** An agent waits for the model most of the time, so its CPU alone says "idle" while it is busy,
and says nothing about a question it asked. Claude Code can run a small program on certain events
(hooks) and on every status line refresh, so Keel asks for that, and falls back to CPU when it is not
connected. Decisions from `docs/DECISIONS.md` and the code comments that live here:

- *Hooks are optional, additive and undoable.* Connect backs up `settings.json`, never replaces a hook
  that is already there, refuses a file shape it does not understand, and Disconnect restores the
  previous status line.
- *A hook never carries prompts or tool output.* The scripts write the pid and grandparent pid, session
  id, folder, event name, the Notification message (cut to 300 characters) and its `notification_type`, and for
  `StopFailure` one classified word (`"fail"`), never the error text.
- *A session is tied to its events by process ids, not by folder.* Two sessions in one folder must not
  mix their events. A folder fallback is allowed only when exactly one session has that folder and
  profile.
- *A quiet reading proves nothing.* An agent stays Working until it has been quiet for 60 seconds
  (`SessionActivity`, `quietHold`). Without this the status flipped every couple of seconds.
- *Only a real prompt is "Needs you".* Claude Code's "waiting for your input" message after a minute of
  idleness (`idle_prompt`) and `auth_success` mean Idle.
- *A guess is never a notification.* Anything the resolver cannot be sure of shows calmly and does not
  notify (the Codex side follows the same rule).
- *Stable order*: sessions are listed by `(start time, pid)`, not by status or memory, so rows do not jump about
  (the Now tab animates a row only when it arrives, leaves or changes list).

**How (disk and processes to a status).**

```
Claude Code (per profile folder, e.g. ~/.claude, ~/.claude-work)
   statusLine  -> keel-statusline.sh   writes  .../Keel/status/<id>.json   (limits, model, cwd, pids)
   hooks       -> keel-hook.sh         writes  .../Keel/events/<id>.json   (event, session id, cwd, pids,
                                                                            message, notification_type,
                                                                            fail: the StopFailure word)
        |
AppModel.tick (workQueue)
   ClaudeIntegration.readState()        deletes files older than 24 h; keeps the newest limits-carrying
        |                               status per profile; ClaudeFileState { statuses, events, ... }
   ClaudeStatusParser / HookEventParser tolerant JSON -> StatusSnapshot / SessionEvent
   SessionActivity.update               "pid:startSec" -> when this session last had work CPU
   Codex verdicts (Codex folder)        [String: CodexVerdict]
        v
   SessionAssembler.assemble(report, state, activity, verdicts, now)
        |    per agent: pick its event (pids in tree; folder fallback), SessionStateResolver.resolve
        |    -> AgentSession { status, note, model, host, profile, finishedToken, needsYouKey, ... }
        v
   TickResult.sessions   ->  AppModel.apply: notifications (AgentNoticeRules), menu bar, Now tab
```

In React terms: the two scripts are event emitters writing to a tiny "outbox" directory,
`ClaudeIntegration.readState` is the polling subscriber, `SessionStateResolver` is a pure reducer
(`(event, cpu, now) -> status`), `SessionAssembler` is the selector that joins three data sources
into the row model, and `ClaudeSettingsEditor` is a JSON patch library with an undo.

## Files in reading order

| File | What it is |
| --- | --- |
| `SessionModels.swift` | The vocabulary: `SessionStatus` (working, idle, needsYou(text)), `SessionEvent` (one hook event; `stopFailure` for a StopFailure), `StopFailureKind` (`limit-session`, `limit-weekly`, `limit-spend`, `limit`, `billing`, `other`), `LimitWindow` / `ProfileLimits` (usage bars, plus a gateway's `spendLimit`), `ClaudeSpendLimit`, `StatusSnapshot` (what a status line refresh said, including `costUSD` from `cost.total_cost_usd` since v0.7.0, `durationMs` from `cost.total_duration_ms` and `spendLimit`), `ClaudeProfile`. Plain values. |
| `HookEventParser.swift` | Pure: one event file's JSON to `SessionEvent`; tolerant of missing keys and older script versions (no pids, no `notification_type`, no `fail`: a StopFailure without a known word is `other`). |
| `ClaudeStatusParser.swift` | Pure: one status file's JSON to `StatusSnapshot`. Accepts `rate_limits.five_hour` and `seven_day`, the spellings `used_percentage`, `used_percent` and `utilization`, and several `resets_at` formats. `limits(from:)` returns one entry per profile, sorted by profile folder: the newest snapshot's windows, time and spend limit, with each window raised to the highest percent among the profile's snapshots whose reset time is within 5 minutes of it (`LimitMerge`; every Claude Code process writes the numbers of its own last reply, so the newest file can be older numbers), and a window that resets later winning over an old one. Also reads `cost.total_cost_usd` (finite, not negative) for the Session limits budget and the usage-credits estimate, `cost.total_duration_ms`, and `rate_limits.spend_limit` (`used_percentage`, which can exceed 100, `resets_at`, `used_usd`, `limit_usd`, `period`; sent only behind a Claude apps gateway; `spendLimits(from:)` gives the newest per profile, also for a profile that sends no window); the `context_window` token fields are not used because they are not cumulative. |
| `KeelScripts.swift` | (keel-hook.sh never lets a subagent's tool event, marked by `"agent_id"`, replace a prompt or question that waits in the session's one event file; the main session's next event still ends it.) The text of `keel-statusline.sh`, `keel-hook.sh` and `keel-subagent.sh` (the subagent script: see [the flow](../../../docs/flows/subagent-stuck.md)), written to `~/Library/Application Support/Keel/bin` with mode 0755. The status line script forwards to the status line you had before, or prints Keel's own line when you had none (see below). Also `guardScript` (`keel-guard.sh`, plain `sh`, no `jq`, no network, never writes; run as `PreToolUse` and `UserPromptSubmit` by Claude Code and Codex; prints a stop answer only when a live guard file in `Keel/guard/` names the agent). It is written only when Session limits is turned on, and refreshed on an update only if it already exists. `askScript` (`keel-ask.sh`) is the `PermissionRequest` hook of "Answer permission prompts in Keel" (see `Ask/README.md`): written when that setting is turned on, refreshed on an update only if it exists, and it prints nothing unless Keel answered. See `SessionLimits/README.md`. keel-hook.sh prints nothing, except while "Show the account in terminal tab titles" is on (`CLAUDE_CODE_DISABLE_TERMINAL_TITLE=1` in the session and Keel's `tab-titles` list present): on SessionStart, UserPromptSubmit and Stop it prints one line, `{"terminalSequence":"\u001b]0;Personal · fix-login\u0007"}`, which Claude Code 2.1.141+ writes to the terminal (interactive sessions). The headline is `session_title` (a /rename title; Stop has none, so Stop prints only with one), else the branch from `.git/HEAD`, else the folder; quotes, backslashes and control characters are dropped. See `Accounts/TabTitleRules.swift`. |
| `ClaudeSettingsEditor.swift` | Pure JSON edit of `settings.json`: adds Keel's command to the hook events (`SessionStart`, `UserPromptSubmit`, `PreToolUse` with the matcher `AskUserQuestion`, `PostToolUse` with `*`, `Notification`, `Stop`, `SessionEnd`, `StopFailure`; `hookMatchers`) and replaces the status line; `isConnected`, `connect`, `disconnect`; `addingMissingHooks` adds only Keel's missing groups to an already Connected file (the launch refresh, `ClaudeIntegration.refreshHooks`). Keeps every other key and hook. A shape it does not understand is refused (`unexpectedShape`). Also `addGuard` / `removeGuard` / `hasGuard` for the two Session limits hooks (`PreToolUse` with matcher `*`, `UserPromptSubmit`; timeout 5; a stale guard entry is replaced), kept apart from `connect`; `disconnect` removes them too. `ClaudeIntegration` has `addGuard(profileDir:)` / `removeGuard` / `hasGuard` (backup only when the profile was never Connected and has none). |
| `ClaudeIntegration.swift` | The file side of Connect: scripts installed, `settings.json` backed up to `settings.json.keel-backup` (refreshed on each connect of an unconnected profile, temp file then swap; for a file reached through a link, in Keel's `link-backups/` instead, never inside a dotfiles repository, and without secret values), the old status line saved under `orig-statusline/<key>`, symlinks resolved, atomic write that keeps the file mode, `disconnect` restores. `writeSettings` changes only Keel's entries: the rest keeps its key order and spacing byte for byte (`UserFileJSON`), and a result equal to the file before Keel is written as the backup's exact bytes (`exactBackup`), so Connect then Disconnect gives the file back to the byte; `keepingEmptyHooks` puts back an empty `hooks` table or event list the person had. The guard and the ask entry share `addEntries` / `removeEntries`; a file that may not be written is refused before any snapshot or backup, and a file Keel made is deleted on removal only when it is not reached through a link (`writeOrRemove`). Before every change (connect, disconnect, `refreshHooks`, the guard and ask entries, the Tend rewrite) it calls `backupBeforeChange`, the snapshot in Keel's Backups folder the app sets at launch; when that throws `BackupError` nothing is written (`connect` and `disconnect` take `skipBackup:` for the person's Go on). Every edit runs through `editing`: this process's lock, then `FileLock`, then the edit redone from a fresh read when the file changed in between (`UserFileEdit`); a read-only, locked, hard-linked or dangling settings.json is refused before anything is written. The user's whole `statusLine` object is saved as `orig-statusline/<key>.json` next to the command in `<key>`, under the folder as given and under its real path (`savedStatusLineKeys`); `savedStatusLine` falls back to the `.keel-backup` when Keel's copy is gone, and the copies are deleted only after the restore write succeeded. `savedStatusLineCommand(profileDir:)` is what Add account's copy of settings.json uses. `refreshScriptsIfInstalled` updates the scripts after an app update and cleans old payload event files; a `keel-statusline.sh` the person edited (its SHA-256 is not one of `KeelScripts.knownStatusLineSHA256`) is first kept as `keel-statusline.sh.user-edited-<date>`, and the copy's path is returned so the app says so once (`editedStatusLineNotice`). `readState` is the per-tick read described above. |
| `StatusLineCheck.swift` | Pure rules (and two bounded reads) that tell from evidence when Keel's status line does not run for a Claude folder, and the words for it. Tested in StatusLineCheckTests. |
| `SessionStateResolver.swift` | Pure: status from the latest event and CPU. Constants: `turnQuietLimit` 300 s, `approvalMargin` 2 s, `cpuWorkingThreshold` 2 %, `quietHold` 60 s, `workingWindow` 15 min (Codex). Events older than the process start are ignored. A question (`isQuestion`: `PreToolUse` of `AskUserQuestion`, or a Notification carrying the open question's time) is Needs you and never turned into Working by CPU. Notification kinds: idle (`idle_prompt`, `auth_success`, `quota_auto_resume_disabled`), answered (`elicitation_response`, `elicitation_complete`, `quota_auto_resume_fired`: the turn goes on), news (`agent_completed`, `plugin_notification`: CPU decides), everything else Needs you. `StopFailure` (a turn that ended on an API error) is Idle. `quotaWaitNotificationTypes` (`quota_auto_resume_fired`, `_stale`, `_disabled`) are the limit-stop kinds `Usage/SpendInputs` reads. |
| `SessionActivity.swift` | Pure: keeps "pid:startSec" to "last time the session had work CPU", so the 60 s hold survives between ticks. `key(pid:startSec:)` is the session identity used everywhere (dictionaries in the store, the details maps, notification ids); `AgentSession.sessionKey` is the same key, and `AgentSession.treeContains(anyOf:)` ties a hook's pids to one session (permission requests, subagents). |
| `SessionAssembler.swift` | Pure: joins the process report, the Claude files, the activity map and the Codex verdicts into `[AgentSession]`. Event matching by pids in the tree; `toolStartedAfterPrompt` (a child process started at least 2 s after the prompt, other than Keel's own scripts, or a turn CPU sample whose whole window, `cpuSampleWindow` 17 s, lies after it, means the approval was given; never for a question); `asksQuestion` set from the event or the Codex verdict; a Stop event gives `finishedToken` "stop:<t>"; a Codex verdict overrides status, note, tokens and `countsAsWork`. |
| `AgentNoticeRules.swift` | Pure: the notification keys and texts. `needsYouKey` ("call:" with a call id, else "at:" with a time) makes sure a question notifies once; `needsYouTitle` / `needsYouBody` ("orbit needs you", or for a question "Claude Code in orbit is asking you a question" over the agent's message made one line by `questionMessage` / `oneLine`); `finishedMinGap` is 120 s; `finishedTitle`. Both titles take the account's name with two or more accounts ("… needs you (Work)", `NoticeNames.withAccount`). |
| `SessionDetails.swift` | `SessionDetails` (tab title and branch of one session) and `SessionLabelRules` (`titleLine`: the tab title, else the folder; `subtitle`: the parts the caller gives, empty ones left out, joined with " · "). |
| `TerminalTitleRules.swift` | Pure: parses the AppleScript answer (`tty<TAB>title[<TAB>profile]`) and cleans a title (spinner glyphs, the shell, program, folder and profile names, a bracketed version, cut to 60 characters; with `accountLabels`, a leading "<account> · " from Keel's own tab titles). |
| `GitBranchRules.swift` | Pure: turns the text of `.git/HEAD` into a branch name or a short detached commit. |
| `GitBranchReader.swift` | Reads `.git/HEAD` (or follows the `gitdir:` file of a worktree), climbing at most 20 folders, reading at most 4096 bytes, cached for 30 s with at most 64 entries. No git process. |
| `ProcessAncestry.swift` | Walks parent processes (up to 32 hops) to the first one inside an `.app` bundle. |
| `HostRules.swift` | Pure: the one host table (`HostApp`: Terminal, iTerm2, Warp, Ghostty, WezTerm, kitty, Alacritty, VS Code and Insiders, VSCodium, Cursor, Windsurf, Zed, JetBrains IDEs, Conductor, the Claude app, the Codex app; tmux, screen and zellij as multiplexers) with each app's kind, bundle ids, .app names, `TERM_PROGRAM` values and path markers (`/.cursor/extensions/`, `/Application Support/Claude/claude-code/` ...), and whether Keel can pick its tab (Terminal and iTerm2 only). `resolve(root:chain:)` gives a `SessionHost` from the clues in order: a multiplexer in the parent chain, the first .app in the chain (the table, else the folder's own name), a path marker in the agent's program, `__CFBundleIdentifier`, `TERM_PROGRAM` ("vscode" alone is "VS Code or Cursor"). `surface`: a terminal device is `.terminal`; none, with SDK flags or an extension folder, is `.chatPanel`; else `.unknown`. `label` ("Cursor chat", "Claude app") and `toolInHost` ("Claude Code in Cursor"). `OriginResolver.fromEnv` and `TerminalLocator` read the same table. |
| `JumpTargetRules.swift` | Pure: `JumpTargetRules.target(for:home:)` decides `JumpTarget` (`.terminalTab`, `.terminalApp`, `.editorWindow(app, folder)`, `.app`, `.none(reason: .detached / .multiplexer / .unknown)`). Rule 1: the owner is gone (`AgentSession.ownerGone`: parent pid 1 and no terminal) is `.none(.detached)`, never the inherited bundle id. `JumpText`: the button ("Jump", "Open Cursor", "Switch to Warp"), the tooltip, VoiceOver's label and hint, the no-target line and its tooltip, the "Answer in Cursor" button of a permission request, the failure toast (tmux named only for a multiplexer). |
| `TerminalLocator.swift` | Where an agent runs, from three clues: the owning app bundle, the `__CFBundleIdentifier` environment value, `TERM_PROGRAM` (mapped to a bundle id through `HostRules`; "vscode" maps to none), and the terminal device (`tty`). Used by the terminal-tab Jump and by the tab title refresh. |
| `SubagentModels.swift` | `SubagentActivity` (one running subagent: ids, type, folder, pids, times, the tool in flight and the first 80 characters of a Bash command with credentials masked by the script, the log's modification time) and `SubagentParser` (one state file to it; safe ids only, 16 KB at most, a tool without a start time is dropped). |
| `SubagentRules.swift` | Pure. `SubagentRules`: progress = latest of last event, log modification and the last wake or hold of the parent session; the three stuck rules (no tool and quiet over the threshold; Bash over 12 min; any other tool over 35 min); held (parent waits for the person, Keel holds the parent session, or, for rule a, a parent whose turn ended by a hook event; a CPU-only Idle does not count); `owner` (pid in the session's tree or its `agentPids`, else conversation id of a session process older than the subagent), `reports`, `limitHeldSessionKeys` (the sessions a limit pause applies to, by `SessionLimitRules.pause(for:in:)`), `anyStuck`, `shouldRemove` (parent gone, older than 24 h). `SubagentEpisodes`: one notice per episode, keyed by the last REAL progress (`SubagentActivity.lastRealProgress`) or the tool call, so a wake or a hold never starts a new one. |
| `SubagentClock.swift` | Pure, kept by the app on its work queue: the last wake (the wake notification, or a tick that finds the wall clock moved more than 30 s further than the system uptime), the last tick that held every agent, and per session the last tick a limit pause held it. `resume(forSessionKey:)` is the time from which a subagent is judged again. |
| `SubagentText.swift` | Pure copy: the notification id (`stuck:<pid>:<start>:<agent id>`), title and body, the row line ("2 subagents working", "1 subagent may be stuck · 14 min"), one detail line per subagent, the Settings strings. A command is masked with `LibraryRedaction.maskTokens`. |
| `SubagentFiles.swift` | File side: installs `keel-subagent.sh`, reads `subagents/` (one read of at most 16 KB per file, one stat of the log), deletes files that are done. |
| `SubagentHookEditor.swift` | Pure JSON edit: adds or removes Keel's subagent entries (Claude: five events; Codex: `SubagentStart` and `SubagentStop`), each in its own group, timeout 5. Used by `ClaudeIntegration` and `CodexHooksFile`. |

## Details worth knowing

- **Status order of evidence.** A hook event for exactly this session beats everything. If the event
  is a working one younger than 5 minutes the session is Working; after that it stays Working only
  while its turn CPU was above 2 % within that window, so an interrupted turn (Esc fires no Stop hook)
  does not stay Working forever. Without a usable event, CPU decides, with the 60 s hold.
- **Needs you and approvals.** Claude Code sends no hook when you approve. The only sign is that the
  session started something after the prompt (a child process at least `approvalMargin` = 2 s after it,
  or busy turn CPU), which turns Needs you back into Working until the next `PostToolUse` arrives. The
  margin keeps the hook script's own start-up from looking like an approved command. A CPU sample is the
  average since the previous tick (15 s with the panel closed), so only a sample taken at least
  `cpuSampleWindow` (17 s) after the margin counts: an earlier one mostly measured the work that showed
  the prompt, and used to hide the banner for a minute.
- **Questions.** Claude Code's multiple-choice question is the `AskUserQuestion` tool. Keel's `PreToolUse`
  entry (matcher `AskUserQuestion`) records it the moment it appears; the Notification Claude sends about
  six seconds later (today `permission_prompt`, "Claude needs your permission") carries the question's
  time in `"q"`, so it is the same event and the same single banner, titled "Claude Code in <folder> is
  asking you a question". The answer fires `PostToolUse`; `idle_prompt` ends a dismissed question. The
  question's text (the tool input) is never read. Flow: [docs/flows/needs-you.md](../../../docs/flows/needs-you.md).
- **Finished.** A `Stop` event gives the token `stop:<time>`; the store notifies once per token and not
  more than every 120 seconds.
- **Profiles.** A profile is a Claude config folder (`~/.claude`, `~/.claude-work`, the folder in
  `CLAUDE_CONFIG_DIR`). Connect is per profile because each has its own `settings.json`.
- **Cleaning.** Files older than 24 hours are deleted on read, except the newest status that still
  carries limits for each profile, so the usage bars survive a quiet day.

## Permissions, safety and privacy

- Keel writes inside each profile folder only on Connect and Disconnect, and always keeps a backup. The
  edit is atomic and keeps the file's mode; it refuses a `settings.json` it cannot parse.
- The scripts run as you, with no network. They write small JSON files into Keel's own Application
  Support folder. No prompt text, tool input or tool output is written.
- Terminal tab titles may contain anything you or the agent typed. They are read only while the panel
  is open, cleaned, kept in memory and never saved or sent (see `Sources/Keel/Sessions/README.md`).
- Jump and the tab title read use AppleScript on Terminal and iTerm2. The background title refresh
  never raises the macOS Automation prompt; only a click on Jump or Open terminal can.

## Performance and memory

- The per-tick work is small: a directory listing and a handful of small JSON files, and pure
  functions. Files are deleted when old; nothing grows. `readState` keeps each file's parsed value
  with its size and modification time, so a file that did not change since the last tick is listed
  but not opened or parsed again (the scripts replace a file with `mv`, so every write gives it a new
  time; a file without its own `t` is parsed again every time, as it takes the read's time). The
  cache holds only the files listed by the last read.
- `SessionActivity` is pruned to live sessions on every update. `GitBranchReader` holds at most 64
  entries for 30 s.
- The read cost is per file on disk, not per write by Claude Code.

## Subagents that may be stuck

`keel-subagent.sh` (hooks `SubagentStart`, `SubagentStop`, `PreToolUse`, `PostToolUse`, `PostToolUseFailure`; Codex: the
first two) keeps one
state file per running subagent in `subagents/`; the rules above judge them every tick. Follow the data in
[the flow](../../../docs/flows/subagent-stuck.md). Codex detection is start, stop and the log's last change only.

## Stopped at a limit (StopFailure)

Usage credits (`Usage/SpendRules`) need to tell "stopped at the limit" from "carrying on with credits", and Claude
Code's status line cannot say which. Keel's event hook therefore also runs for `StopFailure` (a turn that ended on an
API error; added with Connect, and to a profile Connected earlier at launch). The script reads the `error` word and
the error text (`error`, `error_details`, `last_assistant_message`) in memory and writes ONE word in `"fail"`:
`limit-spend` (the text names a "spend limit" or a "budget"), `limit-weekly` ("weekly limit"), `limit-session`
("session limit" or "5-hour limit"), `billing` (`billing_error`), `limit` (a `rate_limit` error whose text named none
of these) or `other`. Never the message. The `quota_auto_resume_*` notifications (stopped at a limit, waiting) are
written too (before, `quota_auto_resume_disabled` was dropped as news), and they end an open question. The event file
is the latest per session, as before, so a later prompt replaces it; the spend rules keep the stop's time.
Tests: `HookScriptStopFailureTests` (the script run with `/bin/sh`), `StopFailureParsingTests` (`SpendParsingTests.swift`).

## Limits and next steps

- Without Connect there are no hook events: Needs you for Claude Code cannot be known and a long quiet
  period reads as Idle.
- A session whose app no clue names, or whose app let go of it, has no Jump at all (the row says so). In a
  terminal other than Terminal and iTerm2, and inside tmux, Keel brings the app forward but cannot pick the tab or
  the tmux window. An editor chat opens the editor on the session's folder: if the chat runs in a subfolder of the
  window's folder, that can open a second window. The bundle ids of the Claude app (`com.anthropic.claudefordesktop`),
  the Codex app (`com.openai.codex`) and Conductor (`com.conductor.app`) are from outside sources, not checked on
  every version; a wrong one only falls back to the .app folder name.
- Claude Code may add or rename hook fields; the parsers are tolerant, but a new event name needs one
  line in `SessionStateResolver`.
- A Claude Code that does not know the `StopFailure` hook event (an older release) ignores the entry or lists it in
  `/hooks`; Keel then sees no stop and can only say "at the limit". The classification looks for English phrases in
  the error text ("session limit", "weekly limit", "spend limit", "budget"); a reworded message falls back to the
  error word (`rate_limit` gives `limit`).
- Checks that need a Mac (Connect then Disconnect leaves `settings.json` as it was, Jump in iTerm2): [Manual tests](../../../docs/MANUAL_TESTS.md#claude-code-sessions-and-connect).

## Tests

`ClaudeStatusParserTests`, `HookEventParserTests`, `SessionStateResolverTests` and
`SessionStabilityTests` in `ClaudeParsingTests.swift`; `ClaudeSettingsEditorTests`
(`SettingsEditorTests.swift`); `IntegrationFilesTests` (backup, restore, cleaning, limits);
`TerminalTabListTests`, `TerminalTitleCleaningTests`, `GitBranchRulesTests`, `GitBranchReaderTests`,
`SessionLabelTests` and `SessionModelNameTests` in `SessionDetailsTests.swift`; `AgentNoticeRulesTests`
and `CodexVerdictAssemblyTests` (the assembler with a Codex verdict) in `CodexTurnTests.swift`;
`HostRulesTests` (every clue and its order, the surface, labels, the SDK flag, and the readers of the table) and
`JumpTargetRulesTests` (every Jump rule and its words).

```
swift test --filter SessionStateResolverTests
swift test --filter SessionStabilityTests
swift test --filter ClaudeSettingsEditorTests
swift test --filter IntegrationFilesTests
swift test --filter TerminalTitleCleaningTests
swift test --filter GitBranchReaderTests
swift test --filter AgentNoticeRulesTests
swift test --filter HostRulesTests
swift test --filter JumpTargetRulesTests
```

`TerminalLocator` and `ProcessAncestry` read live processes and have no unit test; the Jump itself is
exercised by hand.

## Old names

Installs made under the name Tend have the scripts `tend-statusline.sh`, `tend-hook.sh` and
`tend-guard.sh` in their settings. `KeelScripts` keeps the old names (`legacyStatusLineName` ...) and `currentName(forLegacy:)`
for the migration. `ClaudeSettingsEditor` and `ClaudeIntegration` recognise both names everywhere
(`MigrationRules.isStatusLineCommand` / `isHookCommand` / `isGuardCommand`, matched on the exact script file name, so a foreign
`extend-guard.sh` or `my-keel-hook.sh-wrapper` is not ours), `migrateLegacy` rewrites old entries to the new scripts (de-duplicating if both
were present, and `statusMessage` "Tend" becomes "Keel") without a new backup, and Disconnect removes either.
The guard script stops on `KEEL_GUARD_OFF` or the old `TEND_GUARD_OFF`. See `Migration/README.md`.

**The status line cannot call itself.** `keel-statusline.sh` runs the status line you had before (the saved
`orig-statusline/<key>` command). If that saved command is itself one of ours (a Tend 0.8 and a Keel
Connect on top of each other can save it), the script would start itself forever. The script therefore runs
the saved command only when `KEEL_STATUSLINE_ACTIVE` is not set (it sets it for the command it starts) and
the saved text does not mention `keel-statusline` or `tend-statusline`; `refreshScriptsIfInstalled` also
deletes a saved original that names one of our scripts, so Disconnect then falls back to removing the entry.
The script looks up the saved command under the folder as Claude Code gives it first, then under its real path
(`CDPATH= cd -P -- "$cfg" && pwd -P`), so a profile reached through a link, or two profiles that are one folder,
still runs the user's own line.
Tests: `IntegrationFilesTests`.

**Keel's own status line.** With no saved command (or one the loop guard skips), the script prints Keel's line
instead of a bare model name, so turning on Show limits and status always shows something useful. Parts with no
value are left out: `Work · Opus 4.5 · Worktree: fix-login · 5-hour: 82%, resets 4:10 pm · Week: 12% · Context used: 41%`
(`$KEEL_ACCOUNT`; `model.display_name`; `worktree.name`, else `workspace.git_worktree`; `rate_limits.five_hour` with
its reset time from 70%; `rate_limits.seven_day`; `context_window.used_percentage`; whole percents). Without
rate limits (an API key) `cost.total_cost_usd` ends the line (`$1.23`, left out at zero). Values are read with
`/usr/bin/plutil -extract <keypath> raw` (every macOS since 12; jq is not on macOS 13 or 14), at most about five
calls per redraw (a key that is not in the JSON is not asked for); when plutil is missing or cannot read the JSON,
with grep and sed on the one-line JSON, scoped to the right object (five_hour, seven_day and the context all have a
`used_percentage`). Names lose control characters and are cut to 40 characters. Plain text, no colours, always
exit 0. Tests: `StatusLineOutputTests` run the real script with `/bin/sh`, with and without plutil.
