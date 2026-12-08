# Now (the first tab)

This folder is the **Now tab**: the screen you see first when you open the panel. It answers "what
is happening with my agents, and does anything need me?" in one glance. It is a view model and a
view, nothing else; every number on it is computed elsewhere (the engine in `Sources/KeelCore/`
and the tick in `Sources/Keel/Store/`).

Written for a senior React/TypeScript developer who is new to Swift.

## What, why, how

**What the user sees**, top to bottom (each block is a heading over one raised row group). Under the tab bar a
line says what the tab is for: "What your agents are doing and how much of your limits is left."
(`PanelTab.subtitle`, drawn by `TabSubtitle`). A block with nothing to show is left out, not drawn with "None".

0. **What keeps Keel from telling you** (`NowViewModel.noticeLines`, `NoticeLineView`): one amber line each, only when
   true. The notifications line (W4's `AppModel.noticeProblem`: an agent waits and notifications are off, show no
   banner, or were never allowed) with its fix button (`fixNoticeProblem`) and a close button (`dismissNoticeProblem`,
   "said once" per state); "Keel can't see when Claude Code in Work needs you" for each folder where Show limits and
   status is off while Claude Code runs there (`needsYouBlindSpots`, ignored folders left out), with **Turn on**; "Keel
   sees questions in Work late" for each folder whose question entry could not be added at launch
   (`questionHookProblems`, with the reason). The texts are KeelCore `NoticeGaps`; the menu bar tooltip says the same
   (`AppModel.noticeGapLines`).
1. **Waiting for you** (owner's decision 4: every session that needs you, from every account, and the permission
   requests; see "Waiting for you" below), **Paused for memory** (below) and ONE notice slot:
   the **Lid check** card (a dot and a word: Passed, Didn't hold, Couldn't tell; one sentence; the reason and fix after a
   failure; a "Lid-closed mode…" link; Dismiss) wins over **Slept while working** (the explanation and a Dismiss button).
   See `Sources/Keel/Awake/`.
2. **Your accounts** ("Limits and sessions" with one account; "1 needs you · 2 working · 3 idle" on the right): one card
   (a row group) per Claude Code account and
   per Codex home, in the menu bar's order (`AppModel.usageProviders`), then Claude folders that have an account or a
   running session but no numbers yet, then Codex homes with a running session. A card has:
   - *Header*: the menu bar's badge, the account's colour dot (two or more accounts only), the name ("Claude · Work",
     "Codex"; "Claude" for the only account: `AppModel.claudeName(forFolder:)`, the one naming rule). While a limit pause
     holds the account: an amber **Paused** pill and a **Resume** button (this replaces the old "Paused near a limit"
     block), and under the header why and until when, for sessions started later too
     (`NowViewModel.pauseNote`): "Paused at 91% of the 5-hour limit, back at 4:10 pm. New sessions wait too; after
     Resume, send the agent a message to continue." It names the window the pause itself names (its `kind` and
     `value`, like the agent's sentence and the notification); a pause before credits says "Paused: the 5-hour limit is
     used up, ..."
   - *Meters* (`AccountMeterModel`, `MeterRowView`): two lines, number first: `41%` · "5-hour" · `LimitMeter` (a 120 pt
     bar with a 1.5 x 10 pt tick at the pause level while pausing is on) · "resets 2:00 pm". The same for "week"
     ("resets Thu"). A window that holds the pause says "back at 2:00 pm" instead. The number is neutral until 70 %,
     amber from 70 %, red from 90 %, always next to the window's name. "As of 12 min ago" under them when the numbers
     are older than 10 minutes; for 24 hours after an early reset a green "Reset early · today 16:40" line.
   - *Plan line* (`PlanLineModel`, `PlanLineView`, from `NowViewModel.planLine` over `AppModel.planStates[usageKey]`), right
     under the meters, only when the account is not simply on its plan: amber "Near the 5-hour limit · 92% used"; amber
     with a small `creditcard` symbol "On usage credits · ≈ $4.20 since the 5-hour limit · resets 3:45 pm" (Claude) or
     "On credits · 412 left · 38 used this hour" (Codex); red "Stopped at the weekly limit · resets Sat" / "Credits used
     up". Left out while Keel itself paused the account: the pause note under the header says it. See
     [Usage credits and token burn](../../../docs/flows/credits-and-burn.md).
   - *Controls*: shown once for each tool, on the first Claude Code card and the first Codex card (`showsControls`; a second
     Claude account's card has none, because the menus change every account). One line of two `InlineMenu`s: **Pause at 90%** (Don't pause, 80, 85, 90, 95, a divider, "Different for
     5-hour and week…" which opens Settings at `SettingsSection.limits`) and **Budget $5 a chat** (Codex: "Budget 2M
     tokens a chat"; Off and the existing choice lists). They change the GLOBAL `SessionLimitSettings`: the tooltips say
     "Applies to all accounts". With the feature off, the first choice goes through the same confirm card as Settings and
     is then the only trigger that is on (`AppModel.setPauseAt` / `setChatBudget`, see below). A Claude account whose
     "Show limits and status" is off shows "Keel can't see Personal's usage yet. Turn on to show its limits."
     (`StatusLineText.usageOff`; no name with one account) and **Turn on** for that card's own folder instead of
     meters, chart and controls, never another account's numbers; folded under Other accounts its line says "usage not
     on". One that is connected but has no numbers yet says "Limits appear after Claude's next reply."
   - *Sign-in line* (`AccountCardModel.signIn`, `CardSignInModel`, drawn by `signInBlock` right under the header): when
     Keel KNOWS the card's account has no login (`AppModel.claudeSignedOut` / `codexSignedOut`, Accounts/AppModel+
     SignInState.swift; unknown says nothing), amber words with a warning symbol: "Personal isn't signed in to Claude
     yet." (one account: "Claude isn't signed in yet.") or "Codex isn't signed in for Personal yet.", and **Sign in**
     (`NowViewModel.signIn`: a terminal as that account, `.claudeSignIn` / `.codexLogin`, with the version guard). It
     replaces the hint (`SignInText.cardLines`): no usage can arrive before a sign-in. With no numbers the card then
     shows no controls and no chart (`waitsForSignIn`). Only on an account's own Claude folder and the Codex folder it
     owns; the account in use gets a Codex card for its own signed-out Codex folder even with no reading or session.
     Folded under Other accounts its line ends "not signed in" (instead of "usage not on").
     When Keel's status line does not reach Keel for the folder (`AppModel.statusLineProblems`, see "Status line check"
     below), the hint says where and why instead, in amber words with a warning symbol, also under numbers older than 10
     minutes: "Keel's status line isn't running in api. Its .claude/settings.json sets its own status line, which replaces
     Keel's, so limits can't be read." A **How to fix** text button unfolds one sentence (`StatusLineText.fix`, fold key
     "fix:<card id>"). **Turn on again** is there only where Keel can fix it itself: the folder's settings.json lost Keel's
     status line (the usual Turn on confirm card) or Keel's script is missing (Keel writes its scripts back). Keel never
     edits a project's settings file.
   - *Daily usage*: the account's `UsageChartModel` (`AppModel.usageChartModels`, `Sources/Keel/Usage/`): its headline in
     `Typo.meta` (coloured from the pace tone, the words are already in it), `UsageBars` (compact) and a **Last 14 days** /
     **Show less** text button that toggles the longer chart (kept in `PanelUIState.nowOpen`). No data: `EmptyUsageNote`.
   - *Sessions of the account*, under a hairline (`SessionList`, `SessionRowView`): needs-you and working rows, then a fold
     "3 idle". A row is `[button: dot, "name · state word", branch · age]` plus a trailing 84 pt column, with no nested
     buttons. Trailing: what the conversation has used against its budget ("$3.10 of $5" and a 64 pt bar, amber from 70 %;
     Codex "1.2M of 2M"), else just "$3.10" / "1.2M tokens" when known, then "62% context"; **Paused** and **Resume** when
     this conversation reached its budget; a real jump button on a needs-you row, worded for where it leads (**Jump** for a
     Terminal or iTerm2 tab, **Open Cursor** for an editor chat's window, **Switch to Warp** for an app; KeelCore
     `JumpText`), which keeps its amber background (primary, or secondary while a permission request of that session
     waits in the "Waiting for you" block: Allow is the action then, `jumpIsPrimary`). The host app is in the row's
     tooltip ("Running in iTerm2. Bring its tab to the front"). A session with nothing to jump to (its app let go of it,
     or none is known) is not a button and has no jump button; a line under it says "Detached from Cursor · nothing to
     jump to" or "Not attached to any app", and the tooltip says why. The trailing column is at least 84 pt wide. Words: "Needs you", "Asking you a question",
     "Working", "Idle for 12 min" (`NowViewModel.idleWord`).
3. **Other sessions**: the same rows for sessions that belong to no card (Gemini, opencode, a Claude folder with no card), with
   the tool's name leading the line. Left out when empty. With no card and no session at all: "No agents running" (the first-run
   guidance).
   **Chats left behind by an editor** (KeelCore `LeftBehindRules`, `AppModel.leftBehind`): a Cursor or VS Code chat the
   editor left running is not a session row and not in the "N idle" count or the summary. Instead one quiet line per
   editor under the sessions, "49 chats left behind by Cursor · 9.8 GB" (`NowViewModel.leftBehindLines`, tooltip "49
   Claude Code chats · quiet 12 h"); the whole line is the Review button and opens the Memory tab at "Left running by
   agents". Nothing is stopped from here.
4. **The usage stats question** (at most one ask card; only when the build has the key and nobody has decided): "Help improve
   Keel?" The "Name this account" card is no longer on Now (Settings > Accounts renames an account).
5. **Worth a look**: at most two lines, amount first, each opening a tab: the one memory issue that wins (editor chats
   left behind "9.8 GB · 49 chats left behind by Cursor" and processes left running
   by agents "2.4 GB · 3 left running by agents", else fast growth "2.3 GB · Claude Code in dunder grew in 10 min", else things
   quiet for a while) and the cleanup line ("4.2 GB · 6 old worktrees", or "Old copies of your projects · Not checked yet" with
   Check now; left out once a scan finds nothing old). Review opens the Memory tab at the section or the Cleanup tab. The Memory
   tab still lists every issue.

**Why.** Decisions:

- *All text is built in the view model.* `NowView` draws what it is given. The same strings are never
  composed in two places.
- *Fixed order, oldest first.* Sessions are ordered by start time and pid, never by status or memory,
  so rows do not trade places every refresh.
- *A colour always has a word.* The dot has "Needs you" / "Working" / "Idle for 12 min" next to it; bars carry
  their percentage; amber and red come with text.
- *Limits are handled where the sessions are.* The pause level, the budget and Resume live on each account card, not only in Settings. The menus edit the GLOBAL settings (one level for every account). Per-account levels are a possible next step: `SessionLimitSettings` has no per-account values yet, so the card would need a map by account and the rules a lookup. Until then the tooltip says "Applies to all accounts".
- *Nothing on this tab stops or deletes anything.* "Worth a look" lines only navigate. The buttons are **Resume** (account card or session row) and **Resume now** (the "Paused for memory" block, below): they lift a Session limits pause, they do not start or stop a process. The account card's pause is the one whose target is its folder (`LimitPause.target.id == AccountCardModel.id`); a session row's is the one whose target is its conversation. See `Sources/Keel/SessionLimits/README.md`.
- *"N commands frozen." line* (the hint under the "Paused for memory" block, `MemoryPauseText.frozen(count:)` from `AppModel.frozenCommandCount`): only while "Also freeze running commands" has frozen commands; nothing at 0.
- *"Paused for memory" block* (`memoryPauseSection`, built from `NowViewModel.memoryPauseRow` and `memoryPauseHint`, drawn with `LimitPauseRowView`): only while "Pause agents when memory is tight" is holding the working agents. One row, "Agents paused" (`MemoryPauseText.title`: short, so it never truncates beside the button at 380 pt) over "Memory is very tight. They carry on by themselves when memory frees up." (or "getting tight"; `MemoryPauseText.detail(_:)`, up to three lines), a **Resume now** button that keeps its full width, and one line under the block: how many working sessions are on hold (when any) and "This stops agents starting new work. It does not free memory they already use." Resume now lifts the hold at once; it does not stop a process. See `Sources/Keel/SessionLimits/README.md`.
- *The panel is thrown away on close.* The open folds live in `PanelUIState.nowOpen` so they survive: "idle:<card id>"
  (an account's idle sessions, "idle:other" for Other sessions) and "usage:<card id>" (the 14-day chart).
- *Sessions carry what makes them recognisable.* With details available (panel open) the name is the
  terminal tab's title and the folder moves to the subtitle; the subtitle also holds the branch and age (inside a card the
  account is the card, and the host app is the row's tooltip; under "Other sessions" the tool leads). A "Needs you" subtitle shows the agent's message, cut on a word
  boundary (about 160 characters); a Codex note ("Running a command", "Finished · your turn") leads the
  subtitle.

**How.**

```
AppModel (@Published sessions, sessionDetails, claudeLimits, codexLimits, profiles, accounts, limitPauses, config
          (sessionLimits), usageChartModels, idleItems, report, leakAlerts, worktrees, docker, sleepNotice)
   |  ChangeForwarder: any change re-renders this screen
   v
NowViewModel          accounts (cards, other sessions, summary), worthALookRows, askRows, memoryPauseRow,
   |                  lidCheckCard, sleepNotice, subtitle        pure: meters, chart, worthALook, summary, idleWord
   |   NowGrouping    which card a session belongs to (PauseTarget.id), menu labels / entries, amount vs budget
   v
NowView               noticeSection, accountsSection (AccountCardView > MeterRowView, controls, usage, SessionList),
                      otherSessionsSection, AnalyticsAskCard, worthALookSection

intents:  jump(pid) -> app.jumpToSession            resumePause(id) -> app.resumeLimitPause
          choosePauseAt(id) -> app.setPauseAt (or Settings > limits)     chooseBudget(id, codex:) -> app.setChatBudget
          open(row) -> Memory tab section / Cleanup tab        toggleOpen(key)        turnOnLimits(claudeDir:)
```

In React terms: `NowViewModel` is a `useNow()` hook that returns display props, `NowView` a pure
component, and `ChangeForwarder` the subscription to the store.

## Files in reading order

| File | What it is |
| --- | --- |
| `NowGrouping.swift` | Pure rules: the card id of a session (`SessionLimitRules.targets`, so a pause, a session and a card meet on one key), grouping sessions into cards ("Other" for the rest), the pause and budget menus' labels and entries, and a conversation's amount against its budget. Tested. |
| `NowModels.swift` | The display structs the view model builds and the views draw: `SessionRowModel` (with `extraLine`), `PlanLineModel`, `AccountMeterModel`, `AccountCardModel`, `NowAccountsModel`, `WorthLookRowModel`, `LimitPauseRowModel`, `AskRowModel` and the two notice card models. Final text only. |
| `NowViewModel.swift` | The class: `accounts` (`cardShells`, `groupSessions` (a "Same as" folder's sessions go on the card of the account it counts as; it has no card of its own), `meters`, `pauseNote`, `planLine`, `chart(key:name:in:)`, `row(for:)`, `shortName` cut at 32 characters, `shortenAtWord`, `idleWord`, `summary`), "Worth a look" (`memoryRows`, `worktreeRow`, `worthALook`), the notice cards, the ask rows, the memory pause row and the intents. |
| `AppModel+StatusLineCheck.swift` | The status line check, run by the tick on the work queue (`checkStatusLine`, rules in KeelCore `Sessions/StatusLineCheck.swift`), `statusLineProblem(forClaudeDir:)` for the cards and `turnOnStatusLineAgain` for their button. |
| `NowView.swift` | The tab itself: the subtitle and the blocks in order (`askSection`, `memoryPauseSection`, `noticeSection`, `accountsSection`, `otherSessionsSection`, `worthALookSection`) and the row animation key. |
| `NowAccountCard.swift` | `AccountCardView` (header, pause note, meters, plan line, the two menus, daily usage, the account's sessions), `PlanLineView`, `MeterRowView`. |
| `NowRows.swift` | `SessionList` / `SessionRowView`, `AskRowView`, `LimitPauseRowView`, `WorthLookRowView`, `SleepNoticeCard`, `LidCheckCard`. |

The three view files are rendering only. They use `SectionHeader`, `RowGroup`, `DividedList`, `DisclosureRow`, `EmptyNote`,
`Hairline`, `LimitMeter`, `InlineMenu`, `Pill` from `DesignSystem/` and `UsageBars` from `Usage/`.

## Permissions, safety and privacy

Reads only what is already in memory. The session names may be terminal tab titles (cleaned, never
saved or put in a notification); see `Sources/Keel/Sessions/README.md`.

## Performance and memory

Cheap computed properties over small arrays, evaluated when SwiftUI redraws. The view model is created
with the panel and dropped when it closes.

## Limits and next steps

- A very long Needs you message is shortened; the full text is in the terminal.
- The pause level and the budget are global (see above).
- Every account is its own card, with its own numbers, chart, credits line and pause, even when two accounts seem signed in to one Claude login (Settings warns about that; DECISIONS: "Data per account only; guesses only warn"). A folder counted as part of an account has no card: its sessions and numbers are on the account's. A card finds its chart by `NowGrouping.usageKey` (`UsageHistoryRules.accountKey` with the part-of map `AppModel.usagePartOfFolders`, the one `AppModel.usageChartModels` uses), then by name. If that map changes, change `usageKey` with it.
- "Worth a look" shows only the best memory issue; the Memory tab lists all of them.
- Checks that need a Mac (the hint with two accounts, a tab title on the first line): [Manual tests](../../../docs/MANUAL_TESTS.md#now-tab).

## Usage stats card

When the build has a PostHog key, nobody has decided and the introduction is done, the Now tab shows a one-time card at the top: "Help improve Keel?" with **Share stats** and **No thanks** (`AnalyticsAskCard`, from `AnalyticsViewModel.askCard`, passed through `PanelViewModel` and `NowViewModel`). Either button decides for good, so the card never comes back. See `Sources/Keel/Analytics/README.md`.

## Tests

`NowAccountTests` covers the pure parts: sessions grouped under the right account (by profile folder / CODEX_HOME, unknown to Other sessions),
the menus' words and choices, amount against budget, the meter lines (number, tick, "back at ..."), "Worth a look" and the summary. `PlanLineTests` and
`SessionRowExtraLineTests` (`SpendAppTests.swift`) cover the plan line's words and tones and which extra line a row shows. The
view model itself needs a live `AppModel` and has no unit tests. The rules behind it do: session status
(`SessionStateResolverTests`, `SessionStabilityTests`), labels (`SessionLabelTests`,
`TerminalTitleCleaningTests`), idle summaries (`IdleReportRulesTests`), badge letters
(`BadgeLetterTests`).

```
swift test --filter 'NowGroupingTests|NowCardBuilderTests|NowCardPerAccountTests|NowAccountFoldTests'
swift test --filter StatusLineCheckTests
swift test --filter SessionLabelTests
swift test --filter IdleReportRulesTests
swift test --filter SessionStateResolverTests
```

By hand: [Manual tests](../../../docs/MANUAL_TESTS.md#now-tab).

## Waiting for you (every session that needs you, and permission requests)

`waitingSection` is the first block after the notice lines (owner's decision 4). First, with **Answer permission
prompts in Keel** on, one `AskRowView` per request (`NowViewModel.askRows`: "Claude Code · api", or "Claude Code · Work
· api" with two or more accounts, what it wants, the whole command in monospace), with **Answer in terminal**, **Deny**
and **Allow** (the one primary button; no key is bound to it). Allow is there only when Keel shows all of it
(`AskRules.visibility(of:)` and `caption(for:)`, carried in `AskRowModel.visibility` / `caption`): a command cut at 300
characters, with more than 8 lines, with hidden characters (shown as `<U+202E>` markers), or a request shown only in
part (a file edit, a web fetch, an MCP or other tool: decision 10) gets the line that says why, and **Answer in
terminal** becomes the primary button, with Deny. The answer button names where the agent runs when Keel knows it
(`AskRowModel.answerLabel` from KeelCore `JumpText.answerLabel`: "Answer in Cursor", "Answer in iTerm2"; "Answer in
terminal" when no session matched or inside tmux). The intents call `AppModel.answerAsk` and `answerAskInTerminal`.

Then one `SessionRowView` per session in `AppModel.waitingSessions` (needs you: a question, a permission prompt in the
terminal, another dialog; or a subagent that may be stuck), from every account, oldest first, each naming its tool and,
with two or more accounts, its account (`AppModel.accountName(of:)`). A session whose permission request is already a row
of the block is listed once (the request). The cards leave these sessions out and say "1 needs you, above"
(`AccountCardModel.waitingCount` / `waitingNote`); a folded account's line says "1 needs you" too. The hint under the
block ("Allow lets the agent do exactly this once…") shows only while a request is in it.
Flow: [Answering permission prompts](../../../docs/flows/ask.md).

## Subagents on a session row

`SessionRowModel` has `subagentLine`, `subagentStuck` and `subagentDetails`, filled in `NowViewModel.row(for:)` from
`AppModel.subagentReports(forSessionKey:)` and `SubagentText` (nothing is computed in the view). `SessionRowView` draws the
line under the subtitle ("2 subagents working", or "1 subagent may be stuck · 14 min" in the warning colour: the words
carry the meaning, colour only adds to it), puts one line per subagent (type, running for, last step N min ago, current
tool) in the jump button's tooltip and reads them with the row's accessibility text. A session without subagents is
unchanged. The Memory tab's session group tooltip lists the same lines. See [the flow](../../../docs/flows/subagent-stuck.md).

## Using tokens fast on a session row

`SessionRowModel.burnLine` and `burnTone` come from `AppModel.burnFlags[conversationId]` (`BurnText.rowLine`,
`SpendWords.burnTone`): amber "Using your 5-hour limit fast · 18% in 15 min", red "At this pace the 5-hour limit runs out
around 3:40 pm" (without plan limits: "Spending fast · about $18 an hour", "Using tokens fast · about 1.4M an hour"). The
row has ONE extra line under its subtitle (`SessionRowModel.extraLine`): a stuck subagent wins, then the burn line, then "2
subagents working". It crossfades in 150 ms when the burn tone changes (`.animation(Motion.fade, value: burnTone)`), like
the stuck line. No sorting changes. See [the flow](../../../docs/flows/credits-and-burn.md).

## Status line check

Keel reads limits from Claude Code's status line. `AppModel+StatusLineCheck.swift` tells, from evidence only, when it
does not run (`StatusLineCheck`, `StatusLineFiles` and `StatusLineText` in `Sources/KeelCore/Sessions/StatusLineCheck.swift`):

- a folder that is not connected but still has Keel's hooks lost Keel's status line (another tool such as ccstatusline
  replaced it, or it was removed): "Turn on again";
- an interactive Claude Code session (not `claude -p`, not the editor extensions or apps that run it through its SDK)
  ran a reply hook (`Stop`, `PreToolUse`, `PostToolUse`, `Notification`) 2+ minutes ago and no status file for its
  session id or process ever came. Then, in order: Keel's script is missing; the project's `.claude/settings.local.json`
  (at the git root or the start folder) or `.claude/settings.json` sets its own status line (project settings win over
  the folder's settings.json; only the `statusLine` key is read); else "isn't running in api" with how to find the
  winning setting (`/status`, "Setting sources": managed settings or a `--settings` flag);
- the status line runs, a conversation of 2+ minutes has a cost, and no status file of the folder ever carried a limit:
  Claude Code sends limits only to a Pro or Max login (an API key has none).

Not detectable this way, because then Claude Code runs neither Keel's hooks nor its status line: `disableAllHooks`,
managed `allowManagedHooksOnly`, a folder whose workspace trust was not accepted, a `CLAUDE_CONFIG_DIR` that points at
another folder (that folder has its own card).

## Two or more accounts

With two or more accounts the tab shows the account in use (`NowViewModel.foldOtherAccounts`, pure, tested in
`NowAccountFoldTests`): its Claude card (and any folder counted as part of it) and the card of the Codex folder it OWNS,
first. A folder two accounts use (an account without a Codex folder of its own uses `~/.codex`) belongs to the default
account, then the first in the list, as in `AccountRules.codexSharedWith`; so Personal sharing Default's Codex has no
Codex card of its own, but the card of the Codex folder the account in use USES (its own, or `~/.codex` it shares) is
shown in full (ux-2 #6: its sessions are that account's). Other cards stay in full only when no Keel account uses their
folder (the pill cannot switch to it); every other card is one line under "Other accounts". A session that needs you
never keeps a card open: it is in "Waiting for you" at the top. When the account in use lists no session but a folded account runs one, its first card says "Your
sessions are running in Work. Switch to Work to see them here." Every Codex card names whose sign-in it is ("Codex ·
Work", `AccountText.displayName`, or "Codex · ~/.codex-lab" for a folder no account uses; `codexCardName`). There is one card per Codex
reading in `usageProviders`, so a second reading of the active account's own folder shows up as its card.
