# SessionLimits (KeelCore side)

This folder decides **when an agent should be paused** and carries out the two file-level parts of that:
writing the tiny "guard files" an agent's hook looks for, and adding or removing the hook entry in
Codex's `hooks.json`. It has no UI. The tick step, the confirm card and the buttons are in
`Sources/Keel/SessionLimits/` (read that README next); the hook script itself (`keel-guard.sh`) is the raw
string in `Sources/KeelCore/Sessions/KeelScripts.swift`; the Claude Code half of the hook entry is
`ClaudeSettingsEditor.addGuard` in `Sources/KeelCore/Sessions/`.

**Flow:** how the data moves, step by step: [Session limits](../../../docs/flows/session-limits.md) and
[Pause agents when memory is tight](../../../docs/flows/memory-pause.md).

This folder also holds the **memory pause** ("Pause agents when memory is tight"): a second reason to hold an
agent that uses the same hook script and the same folder of guard files, but waits instead of stopping. It is
described in its own section at the end of "What, why, how".

Written for a senior React/TypeScript developer who is new to Swift. No file here imports SwiftUI or
AppKit.

## What, why, how

**What the user sees.** Settings > Pause agents > **Near a limit** has one choice: **Off** (the default),
**At 90%** (5-hour and weekly at 90%, no budgets: `SessionLimitSettings.isNearLimitPreset` is true) or
**Custom**, which shows the four choices: the 5-hour and weekly percentage (80, 85, 90, 95 or off) and a budget
per conversation (Claude Code in dollars, Codex in tokens, or off). When something trips, the agent stops at
its next step and prints why, the Now tab shows **Paused** and a **Resume** button on that account's card, and one
notification is sent.

**Why.** A usage limit is easy to run into in the middle of long, unattended runs. Stopping politely
before the next step, with the reason in the agent's own words and a button to carry on, is the cheapest
safe thing Keel can do: it does not kill anything and does not type into a terminal. Decisions
(`docs/DECISIONS.md`, "Session limits (v0.7.0)"):

- *Pause = stop before the next step, with Resume.* The mechanism is the agent's own hook system.
- *A file and a script, nothing running.* `keel-guard.sh` reads a guard file Keel wrote. No daemon, no
  socket, no network, no `jq`. The script never writes.
- *Pauses lapse by themselves.* Line 1 of a guard file is its expiry: the window's reset or 10 minutes from
  now, whichever is sooner, renewed while less than 5 minutes remain. Files are deleted at launch and quit. The
  script ignores an expiry more than 20 minutes ahead (`GuardFileRules.maxAheadInScript`): Keel never writes one,
  so a forged "paused until 2050" file cannot hold an agent for good (docs/SECURITY.md).
- *Claude Code budget = `cost.total_cost_usd`*, Claude Code's own estimate from the status line. Codex budget
  = `(input - cached input) + output` tokens from the rollout's `token_count`. Transcripts are never read.
- *Opt-in, with a confirm card* listing the files; backups are kept; a Codex hook needs `/hooks` trust.

**How.**

```
every tick (workQueue)                                       SessionLimitRules (pure)
  AccountLimitInput  (per Claude profile / Codex folder: 5 h and weekly LimitWindow)
  ConversationInput  (per live conversation: dollars or blended tokens)
  ResumeState        (what the user already resumed)         evaluate(...) -> [LimitPause]
        + SessionLimitSettings, now                          pruned(...)   -> ResumeState
                                  |
                                  v
                       GuardFiles.sync(pauses, now)   one file per pause in .../Keel/guard/
                                  |                    claude-<folder key>   codex-<folder key>
                                  |                    session-<conversation id>
                                  v
              keel-guard.sh <claude|codex> <PreToolUse|UserPromptSubmit>   (run by the agent)
                reads the file for its folder and its session id; a live file means "stop"
```

Guard file: line 1 is the expiry (unix seconds), line 2 is the reason (one sentence, at most 280 bytes, no
newline). The file name key is the folder path (no trailing slash) with `_` written `_u`, `/` written `_s` and
space written `_w` (`GuardFileRules.key(forFolder:)`; the script computes the same with
`sed -e 's/_/_u/g' -e 's|/|_s|g' -e 's/ /_w/g'`). It is one-to-one, so `/a_b`, `/a/b` and `/a b` never share a
file. (`Paths.origKey`, used for the older status-line files, is not and is unchanged.) A path of about 120
characters or more can exceed the 255-byte file-name limit; the write then fails and the pause is shown but
not enforced.

**The rules** (`SessionLimitRules`, each has a test):

- A window pauses its account when its rounded used percent is at or over the threshold and the window has
  not ended (`LimitWindow.isLive`, the same test the credits rules use: `resetsAt` in the future, or, without
  one, numbers younger than the window's length). An ended window is ignored (its stored percent is stale).
- When both windows are over there is **one** pause for the account, worded for the weekly one, lifting at
  the later reset (unknown if either has none).
- A conversation pauses when its amount reaches the budget; only that conversation is paused.
- **Pause before credits** (`evaluate(..., pauseBeforeCredits: true)`, from `Config.pauseBeforeCredits`): a window at 100%
  or more (not rounded, `SpendRules.limitPercent`; its reset still ahead) trips at `creditsThreshold` (100), whatever the
  pause line and also while the near-limit feature is off (budgets then stay off). It speaks before a window that is only
  over its line, its sentence is `SessionLimitText.creditsReason` ("Keel paused Claude Code: the 5-hour limit is used up,
  so agents would start using credits. Resume in Keel to keep going on credits, or wait until 4:10 pm."), and its notify
  key ends in `|credits`. Because 100 is above every pause line, a resume at 90% does not cover it; a resume at 100%
  re-arms 10 points under 100 when the reset time was unknown (`pruned`). An account known to have no credits
  (`AccountLimitInput.canContinueOnCredits == false`: Codex's `credits` with `has_credits` false and not `unlimited`) is
  not paused for it, since it stops at the limit by itself; its near-limit pause still applies.
- **Resume**: every window that held the pause is "resumed until its reset time". A different reset time
  (more than 5 minutes, `ResetDetector.margin`) is a new window and can pause again. With no reset time the
  resume holds until used% is 10 points under the threshold (or 8 days). A resume covers the line it was
  pressed at and lower ones (`WindowResume.threshold`): a higher line chosen afterwards pauses the same window
  again once usage reaches it (a resume saved before this field covers any line). A resumed conversation is
  never budget-paused again.
- **The folders of one account** (`expandingAccountFolders`): an account's own Claude folder and the folders the person
  counted as part of it (`FolderRoles.folderGroups`) share one limit, so a window pause (near the limit or before
  credits) of one of them is copied to every other folder of the group that has the guard and no pause of its own.
  Never to another account, even one that seems signed in to the same login: each account pauses from its own
  status line's numbers. A copy carries
  `sharedFrom` (the original's target) and the original's `notifyKey`, so the limit is announced once
  (`SessionLimitNotices.fresh` keeps one pause per key); Resume on a copy resumes the original and with it every copy
  (`resumeSource`). When several folders of one account are over the line on their own (both used lately), they share
  the first one's notification key (`sharingNotifyKeys`, one notification) and one Resume resumes all of them
  (`resumeSources`). Budget pauses (one conversation) and Codex folders are never copied. Keel never switches to another
  account at a limit.
- A pause belongs to the account, not to a session: a session started while the account is already over its
  line is stopped at its first prompt (`UserPromptSubmit`) and at its first tool call, with the same sentence.
  When Keel does not know the numbers yet (they come with Claude Code's first reply, or Codex's first
  `token_count`, read at most once a minute), the first prompt goes through and the next step after Keel's next
  tick is stopped.
- `pause(for: session, in: pauses, ...)` finds the pause that holds a session row (its profile folder or
  CODEX_HOME, or its conversation) for the "Paused by Keel" note.

### Pause agents when memory is tight

**What the user sees.** Under the memory choice in Settings > Pause agents ("When memory is tight"): **Off** (the default) / **Very tight** (pause at
Critical) / **Getting tight** (pause at Elevated or Critical). While memory is at or above that level, the working
agents wait before their next step and carry on by themselves when memory frees up. The Now tab shows "Agents paused"
over "Memory is very tight. They carry on by themselves when memory frees up." and **Resume now**; one notification is
sent when the hold begins (it replaces the memory alert) and none when it lifts.

**Why a waiting hook.** The hook is already there (Session limits installs it), runs before every tool call and
can simply not return for a while. SIGSTOP on the agent was rejected (`docs/DECISIONS.md`, "Pause agents when
memory is tight"). Honest limit: a hold stops an agent from starting new work (builds, tests, servers, more tool
calls), which stops it adding to memory use; it does not free what the agent already uses.

**How.**

```
every tick (workQueue)                                          MemoryPauseRules (pure)
  polled pressure (Normal / Elevated / Critical) + Config.pauseOnMemory
  state: pausedSince / overSince / underSince / suppressed      step(state, setting, pressure, now)
                                  |                              -> new state, started?, ended? (recovered / manual / cap)
                                  v
              GuardFiles.syncMemory(reason, now)   guard/memory   line 1 expiry (now + 2 min), line 2 reason
                                  |                               rewritten when < 90 s remain; deleted when lifted
                                  v
   keel-guard.sh <claude|codex> PreToolUse  [max-wait-seconds, default 540]   (run by the agent)
      a limit pause is live  -> stop (as before)   |   memory file live -> sleep 2, poll, until gone or expired,
      then exit 0 so the step runs; at the cap one step runs and the next waits again.  UserPromptSubmit never waits.
```

**The rules** (`MemoryPauseRules`, each has a test in `MemoryPauseRulesTests`):

- **Enter** after 10 s in a row at or above the level (a flicker does not pause); **lift** after 30 s in a row below it.
- **Resume now** lifts at once and does not hold again until the pressure has been below the level for 30 s once.
- **Cap:** a hold never lasts more than 30 minutes in a row; after that Keel lets go and holds again only after the
  pressure has been below the level once for 30 s.
- **Off** (or no folder with the guard) ends a hold. The setting is `Config.pauseOnMemory`
  (`MemoryPauseSetting`, stored as `off` / `veryTight` / `gettingTight`; a missing, wrong-typed or unknown value is `off`).
- Only agents that are working are held (an idle agent runs no tool call), and only a memory pause resumes by itself.
- The opt-in **Also freeze running commands** (`Config.freezeCommandsOnMemory`) builds on a hold: it freezes the commands the working agents
  started, only while a hold is active and the pressure is Critical. Its rules and service are in `Sources/KeelCore/Memory/` (`FreezeRules`,
  `FreezeSchedule`, `ProcessFreezer`); flow: [memory-pause.md](../../../docs/flows/memory-pause.md#also-freeze-running-commands-opt-in).

**The hook entries.** The PreToolUse entry must be allowed to wait: its `timeout` is 600 s
(`ClaudeSettingsEditor.guardTimeoutSeconds`) for the script's 540 s wait (`guardWaitSeconds`; the script's default
`max=540` is the same number). Claude Code's hook `timeout` is in seconds. Codex's `hooks.json` entries already carry
a `timeout` in seconds (Keel wrote 5 from the start), so Codex gets the same 600; no smaller cap is passed. The long
timeout is written only while a memory level is chosen (`addGuard(..., allowWait: true)`): an existing entry with the
right command and the old 5 s is fixed in place (same position, nothing else changes), `CodexHooksEditor.hasCurrentGuard`
says "not current" for it, and with the option off an existing entry is never touched (so Codex does not ask to trust a
changed hook for nothing). The repair runs through the same path as every other guard edit (`reconcileGuards`, with the
backup rules above), and choosing a level the first time goes through the Session limits confirm card. Codex asks the
user to trust a changed hook again (`/hooks`).

## Files in reading order

| File | What it is |
| --- | --- |
| `SessionLimitSettings.swift` | `Config.sessionLimits`: `enabled` (false), `fiveHourPercent` (90), `weeklyPercent` (90), `claudeBudgetUSD` (0), `codexBudgetTokens` (0). Plain integers, 0 = off, snapped to the offered choices (`percentChoices`, `claudeBudgetChoices`, `codexBudgetChoices`). Tolerant decode: a config written by an older Keel loads with these defaults. `isNearLimitPreset` and `applyNearLimitPreset()` are the "At 90%" setting (Settings derives Off / At 90% / Custom from the stored values, so the config has no new key). |
| `SessionLimitModels.swift` | The values: `AccountLimitInput`, `ConversationInput`, `PauseTarget` (Claude profile, Codex home or one conversation), `LimitPause` (what the Now tab and the guard file are made from), `TrippedWindow`, and `ResumeState` / `WindowResume` (what was resumed, tolerant `Codable`). |
| `SessionLimitRules.swift` | The decision engine above, pure: `evaluate`, `pruned`, `isResumed`, and `targets(for:)` / `pause(for:)` for session rows. |
| `SessionLimitText.swift` | The fixed English sentences: the reason the agent prints, the two lines of a pause row ("Claude · Work" over "5-hour at 91%, back at 2:00 pm"), dollars and token formatting, and times as "2:00 pm" / "Thu 9:00 am" (12 h, lower-case am / pm, the time zone is a parameter). |
| `GuardFileRules.swift` | Pure file rules: the key and file name for a target, the sanitizers (no control characters, at most 280 bytes), `fileText`, `expiry(resetsAt:now:)`, `needsWrite`; and for the memory file `memoryFileName`, `memoryExpiry`, `memoryNeedsWrite`. |
| `GuardFiles.swift` | The service that owns the `guard/` folder (0700). `installScript()`, `sync(_:now:)` (write what is missing or nearly expired, delete the rest), `syncMemory(reason:now:)` (the single `memory` file, kept apart from `sync`), `removeAll()`, `removeEverything()`. Files are 0600, written to a hidden temp name and `rename(2)`d into place, so the script never reads half a file. |
| `MemoryPauseRules.swift` | The memory pause: `MemoryPauseSetting` (`off` / `veryTight` / `gettingTight`), the state machine `MemoryPauseRules.step` and `manualResume`, `MemoryPauseEnd`, `MemoryPauseStatus`, and `MemoryPauseText` (every sentence of it: the Now block, the notification, the Settings captions). Pure: no clock, no files. |
| `CodexHooksEditor.swift` | Pure JSON editing of Codex's `hooks.json` (same shape as Claude's `settings.json` hooks): add the two guard groups, remove them, detect them, refuse an unknown shape. Reuses `ClaudeSettingsEditor` for the shared parts. `keepingPositions(before:after:)` runs after every edit: Codex keys hook trust by position, so each of the user's groups keeps its index, an unchanged Keel group keeps its own, a new or moved Keel group takes the first free slot (a moved script path lands where its old group was), a free slot nobody takes becomes `{"hooks": []}` and placeholders at the end are dropped. An event that is not a list, or whose user groups do not line up one for one, is left as the editors made it. |
| `CodexHooksFile.swift` | The service around it: reads `<CODEX_HOME>/hooks.json` (bounded, `UserFileGuard`), backs it up to `hooks.json.keel-backup` once (in Keel's `link-backups/`, without secret values, when the file is reached through a link), writes atomically keeping the mode and the file's own layout (only Keel's entries change: `UserFileJSON`; a result equal to the file before Keel is the backup's bytes), deletes a file it created when removal leaves it empty, unless it is reached through a link (then `{}`). Whether Keel made the file is recorded in `codex-hooks-origins.json` in Keel's folder (real path -> true/false; a file it has no record of falls back to the old rule "no backup means Keel made it"). Before every write or delete it calls `backupBeforeChange` (the snapshot in Keel's Backups folder, set by the app at launch); every edit holds `FileLock` and is redone from a fresh read when the file changed in between. A read-only, locked, hard-linked or dangling file is refused. A missing Codex folder throws (Keel never creates it). |
| `SessionLimitNotices.swift` | Which pauses are new (`fresh`), the notification text, the notification id (`limitpause:` + target id), and `GuardTargets.codexFolders` (which Codex folders get the guard). |
| `SessionLimitStore.swift` | `sessionLimitResumes.v1`, `sessionLimitNotified.v1` and `sessionLimitGuarded.v1` (the target ids the guard was added to) in `UserDefaults`; unreadable data is an empty result. |

Elsewhere (the other pieces of this feature):

- `Sessions/KeelScripts.swift` `guardScript`, `Sessions/ClaudeSettingsEditor.swift` `addGuard` /
  `removeGuard`, `Sessions/ClaudeIntegration.swift` `addGuard` / `removeGuard` / `hasGuard`.
- `Sessions/ClaudeStatusParser.swift` and `StatusSnapshot.costUSD` (the Claude cost).
- `Codex/CodexTokenUsage.swift`, `CodexTurnRules.swift` (`CodexEventExtractor.parse`) and
  `CodexRolloutReader.swift` (the conversation's token total, from the same 64 KB tail).
- `Core/ProcModels.swift` `AgentSession.conversationId` / `conversationAmount`, filled by
  `SessionAssembler`.

## Permissions, safety and privacy

- With the switch off (and no memory level chosen) nothing here runs and no file is written.
- Turning it on edits `settings.json` of each Connected Claude Code profile and `hooks.json` of each Codex
  folder that exists, after a card that lists them. Backups: `settings.json` uses the Connect backup (a
  profile that was never Connected gets one); `hooks.json` gets `hooks.json.keel-backup` if none exists (in Keel's
  `link-backups/` when the file is reached through a link). Before each change a snapshot goes to Keel's Backups
  folder too; when it cannot be made, nothing is written. Only Keel's own entries are ever removed, and every
  other group keeps its position (Codex trusts hooks by position).
- `keel-guard.sh` only reads files in `~/Library/Application Support/Keel/guard/`; it has no network code
  and never writes. `KEEL_GUARD_OFF=1` in an agent's environment skips it. With a memory hold it also
  sleeps (`sleep 2` between reads), never longer than the cap.
- The `memory` file holds an expiry and one sentence ("Keel is holding agents while memory is very tight. They continue
  when memory frees up."). It is rewritten on every tick while the hold lasts and expires 2 minutes after the last write.
- Guard files hold an expiry and one sentence (tool, account name, numbers). No prompt, no path, no
  conversation text.
- Preferences hold the resumes (folder paths or conversation ids, window names, times), the announced
  pause keys and the folders the guard was added to. Nothing else.
- Codex runs a hook only after the user trusts it with `/hooks`. Keel cannot see that.

## Performance and memory

- The rules are a few comparisons per account and conversation per tick.
- An unchanged pause does not rewrite its file: `needsWrite` is true only for a new file, a changed reason or
  less than 5 minutes left. One existence check per pause and tick finds a file that went missing (a second copy of
  Keel cleared the folder when it started or quit), which is then written again at once. With nothing paused the only work is listing the `guard/` folder.
- The script costs about 3 ms when there is no file (measured with `dash`), one `stat`-sized read when there
  is one.

## Limits and next steps

- Memory pause: a hold only delays the *next* step. A build or test already running, and every process an agent already
  started, keep using memory. A held agent sits at its next step with the hook still running; one
  step runs when the 540 s cap is reached (the next waits again). A session in a folder without the guard, or a tool
  that does not run the hook, is not held. Agents that are idle are not held (nothing to wait for).

- A pause stops the *next* step; a long tool call or a reply already streaming finishes first. The agent has
  then ended its turn, so after Resume the user sends it a message to continue (the words say so).
- A paused agent sends nothing, so its numbers freeze. A window with no reset time and numbers older than the
  window itself is ignored (`AccountLimitInput.asOf`), and the card says "as of ..." when they are over an
  hour old. If the limit was reset early or the plan changed, press Resume. Not checked: the Claude login
  (a `/login` to another account in the same folder keeps showing the old numbers until the next reply).
- A pause is made only for a folder whose settings file really has the guard (`workGuarded` in the Keel
  target); a running `CODEX_HOME` that is not one of the user's accounts is never paused and its
  `hooks.json` is never edited.
- Codex limits are watched for the one folder Keel reads (the Codex usage row's folder); conversation
  budgets cover every conversation whose thread Keel is certain of.
- A Codex token total is unknown after a Keel relaunch until a `token_count` line is in the last 64 KB.
- Disabling cleans the folders Keel knows (profiles, account Codex homes, `~/.codex`). A hook entry in a
  folder Keel does not know stays and does nothing once the script reports no file (the script remains).
- Checks that need a Mac (Codex hooks, the whole flow end to end): [Manual tests](../../../docs/MANUAL_TESTS.md#session-limits).

## Tests

`SessionLimitRulesTests` (thresholds, both windows, ended window, resume until reset, resume with an
unknown reset, a raised line after Resume, budgets, resume of a budget, off when disabled, `pruned`, the session-to-pause match),
`PauseBeforeCreditsRulesTests` (in `SessionLimitRulesTests.swift`: at 100% with the near-limit feature off, the Claude and Codex
sentences, nothing under 100 or with the switch off, no budgets, a resume at 90% then 100%, the used-up window speaks first,
the unknown-reset re-arm),
`GuardFileRulesTests` (names, sanitizers, expiry, `needsWrite`), `GuardFilesTests` (the service in a temp
folder), `SessionLimitSettingsTests`, `SessionLimitStoreTests`, `SessionLimitNoticesTests`,
`SessionLimitTextTests`, `MemoryPauseRulesTests` (the setting and its config decoding, enter / lift timing, Resume now, the
cap, off, the words, and `MemoryGuardFileTests`: the memory file and `GuardFiles.syncMemory`), `MemoryGuardEntryTests` and
`MemoryGuardClaudeFileTests` (the long hook timeout, in place, with the option off, in the file service), `GuardScriptTests`
(`keel-guard.sh` run with `/bin/sh` against a throw-away HOME: it waits, ends by itself, never waits for a prompt, a limit pause
wins), `PressureAlertRulesTests` (the memory notification rule, in `Memory/`), `CodexHooksEditorTests` and `CodexHooksFileTests` (editor and file),
`ClaudeGuardEditorTests` and `ClaudeGuardFileTests` (the `settings.json` editor, removal that must not touch
other content, and `ClaudeIntegration`), `CodexTokenUsageTests` (token_count parsing) and
`CodexConversationTokensTests` (the reader's conversation total), and `ClaudeCostParserTests` (the status line cost).

```
swift test --filter SessionLimitRulesTests
swift test --filter 'MemoryPauseRulesTests|MemoryGuard|GuardScriptTests|PressureAlertRulesTests'
swift test --filter GuardFileRulesTests
swift test --filter GuardFilesTests
swift test --filter 'CodexHooks|ClaudeGuard|ClaudeCostParser'
swift test --filter CodexTokenUsageTests
```

## React terms

`SessionLimitRules.evaluate` is a pure selector: `(settings, inputs, resumes, now) -> pauses`. `GuardFiles`
is an effect that makes a folder match that list (like reconciling a list against the DOM: write what is
new, delete what is gone). The guard file is a lease, a record with an expiry that has to be renewed, so
nothing needs a cleanup effect to be safe. `ResumeState` is persisted reducer state.

## Subagent entries in Codex's hooks.json

`CodexHooksEditor.isManagedByKeel` (the file has Keel's guard or ask entry) and `reconcilingSubagent` keep the two
subagent entries (`SubagentStart`, `SubagentStop`, `keel-subagent.sh codex <Event>`, `statusMessage` "Keel") in step with
the guard and the ask entry: `CodexHooksFile.addGuard`, `addAsk`, `removeGuard` and `removeAsk` all end with it, and
`syncSubagent(codexHome:)` (called for every Codex home at launch from `migrateIntegrationsThenRefreshScripts`) catches up
a file an older Keel made. A file Keel does not manage is never given the entries. Codex asks you to trust changed
hooks with `/hooks`. Codex detection of a stuck subagent is start, stop and the log's last change only.
