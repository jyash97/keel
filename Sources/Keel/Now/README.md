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

Order, top to bottom: Paused for memory, Paused near a limit, Slept while working, Usage limits, Sessions, then at
most one question card (Name your current setup, else the usage stats question), then Memory and Cleanup. The list
below keeps its old numbers.

0. **Name your current setup** (below Sessions; only while an account still carries a name Keel chose, such as "Default"; at most
   one card, hidden by "Later" until the next launch): one sentence, chips, a field and Save / Later. Only the label
   changes. See `Sources/Keel/Accounts/`.
1a. **Lid check** (only after a lid-closed period that was worth checking; above the slept card): "Lid check", a dot and a word
   (Passed, Didn't hold, Couldn't tell), one sentence, the reason and fix after a failure, a "Lid-closed mode…" link when the fix is
   in Settings, and Dismiss. A failed check replaces the slept card for the same wake. See `Sources/Keel/Awake/`.
1. **Slept while working** (only after the Mac slept while Agent Awake was on and an agent was
   working): a card with the explanation and a Dismiss button. See `Sources/Keel/Awake/`.
2. **Usage limits**: one row per provider from `AppModel.usageProviders` (see `Sources/Keel/Usage/`): the
   ring, the badge, the account name ("Claude · Work", "Codex"), a line that leads with the numbers
   ("41% of 5-hour · 58% of week") and a line "resets 2:00 pm" (or "as of 12 min ago" when the
   numbers are older than 10 minutes). The numbers are neutral until 70 %, amber from
   70 %, red from 90 %, always with the words. For 24 hours after Keel noticed an early reset of an
   account, a green line "Reset early · today 16:40" sits under its text (the time is when the new numbers were reported;
   see `Sources/Keel/Usage/`). Under the group, one calm hint: "Turn on Show limits and status for this
   account in Settings to see limits.", "Limits appear after Claude's next reply.", or "Claude's
   5-hour limit is nearly used; it resets in 40 min."
3. **Sessions** ("1 needs you · 2 working · 3 idle"): needs-you and working sessions as rows
   (status dot plus the word, name, a subtitle, "34% context", a Jump arrow), then a disclosure "3 idle
   sessions" that opens the idle ones. Rows read plainly: "api · Needs you", "api · Working", "api · Idle for
   12 min" (`NowViewModel.idleWord`). Empty: "No agents running" (kept: it is the first-run guidance).
4. **Memory**: only when something needs a look, each as one sentence with the amount first: "2.4 GB · 3 things
   quiet for over 1 h", "1.1 GB · 2 processes left running by agents", "2.3 GB · Claude Code in dunder grew in
   10 min". Each line opens the Memory tab at its section.
5. **Cleanup**: one row that switches to the Cleanup tab: "Old copies of your projects · Not checked yet" with
   Check now, or "1.4 GB · 3 old worktrees you can remove" with Review. Left out once a scan finds nothing old.

**Why.** Decisions:

- *All text is built in the view model.* `NowView` draws what it is given. The same strings are never
  composed in two places.
- *Fixed order, oldest first.* Sessions are ordered by start time and pid, never by status or memory,
  so rows do not trade places every refresh.
- *A colour always has a word.* The dot has "Needs you" / "Working" / "Idle for 12 min" next to it; bars carry
  their percentage; amber and red come with text.
- *Nothing on this tab stops or deletes anything.* Memory lines and the Worktrees row only navigate. The buttons are **Resume**, on the "Paused near a limit" block, and **Resume now**, on the "Paused for memory" block (below) (`limitPauseSection`, `LimitPauseRowView`, rows from `NowViewModel.limitPauseRows`, each like "Claude · Work" over "5-hour at 91%, back at 2:00 pm", with one hint line under the block): it lifts a Session limits pause, it does not start or stop a process. A session row that a pause holds begins "Paused near a limit · ". See `Sources/Keel/SessionLimits/README.md`.
- *"N commands frozen." line* (the hint under the "Paused for memory" block, `MemoryPauseText.frozen(count:)` from `AppModel.frozenCommandCount`): only while "Also freeze running commands" has frozen commands; nothing at 0.
- *"Paused for memory" block* (`memoryPauseSection`, built from `NowViewModel.memoryPauseRow` and `memoryPauseHint`, drawn with the same `LimitPauseRowView`): only while "Pause agents when memory is tight" is holding the working agents. One row, "Agents paused · memory is very tight" (or "getting tight") over "They carry on by themselves when memory frees up.", a **Resume now** button, and one line under the block: how many working sessions are on hold (when any) and "This stops agents starting new work. It does not free memory they already use." Resume now lifts the hold at once; it does not stop a process. See `Sources/Keel/SessionLimits/README.md`.
- *The panel is thrown away on close.* The open or closed state of the idle group lives in
  `PanelUIState` so it survives (`idleExpanded`).
- *Sessions carry what makes them recognisable.* With details available (panel open) the name is the
  terminal tab's title and the folder moves to the subtitle; the subtitle also holds the tool, profile
  or account, host app, branch and age. A "Needs you" subtitle shows the agent's message, cut on a word
  boundary (about 160 characters); a Codex note ("Running a command", "Finished · your turn") leads the
  subtitle.

**How.**

```
AppModel (@Published sessions, sessionDetails, claudeLimits, codexLimits, profiles, accounts,
          idleItems, report, leakAlerts, worktrees, docker, sleepNotice)
   |  ChangeForwarder: any change re-renders this screen
   v
NowViewModel          limitRows, limitsHint, needsYouRows / workingRows / idleRows, sessionSummary,
   |                  subtitle, memoryRows, worktreeRow (nil when nothing is old), sleepNotice
   v
NowView               sleepNoticeSection, limitsSection, sessionsSection, memorySection, cleanupSection

intents:  jump(pid) -> app.jumpToSession          openMemory(target) -> app.showMemorySection
          openWorkspace() -> select tab, scan if never scanned     dismissSleepNotice, toggleIdleExpanded
```

In React terms: `NowViewModel` is a `useNow()` hook that returns display props, `NowView` a pure
component, and `ChangeForwarder` the subscription to the store.

## Files in reading order

| File | What it is |
| --- | --- |
| `NowViewModel.swift` | Row structs (`LimitRowModel`, `SessionRowModel`, `CleanupRowModel`, `MemoryNoteRowModel`, `SleepNoticeCardModel`, `SessionDot`), then the class: limits (`makeRow`, `limitsHint`), sessions (`row(for:)`, `shortName` cut at 32 characters, `shortenAtWord`, ordering and counts), memory lines, the cleanup row (`worktreeRow`, optional), the sleep card and the intents. |
| `NowView.swift` | The subtitle and the five sections, `SessionRowView`, the limit row with its bars, and the small row views. Rendering only. Uses `SectionHeader`, `RowGroup`, `DividedList`, `DisclosureRow`, `EmptyNote`, `Hairline` from `DesignSystem/`. |

## Permissions, safety and privacy

Reads only what is already in memory. The session names may be terminal tab titles (cleaned, never
saved or put in a notification); see `Sources/Keel/Sessions/README.md`.

## Performance and memory

Cheap computed properties over small arrays, evaluated when SwiftUI redraws. The view model is created
with the panel and dropped when it closes.

## Limits and next steps

- A very long Needs you message is shortened; the full text is in the terminal.
- `limitsHint` considers only the 5-hour window of Claude accounts.
- Checks that need a Mac (the hint with two accounts, a tab title on the first line): [Manual tests](../../../docs/MANUAL_TESTS.md#now-tab).

## Usage stats card

When the build has a PostHog key, nobody has decided and the introduction is done, the Now tab shows a one-time card at the top: "Help improve Keel?" with **Share stats** and **No thanks** (`AnalyticsAskCard`, from `AnalyticsViewModel.askCard`, passed through `PanelViewModel` and `NowViewModel`). Either button decides for good, so the card never comes back. See `Sources/Keel/Analytics/README.md`.

## Tests

The view model needs a live `AppModel` and has no unit tests. The rules behind it do: session status
(`SessionStateResolverTests`, `SessionStabilityTests`), labels (`SessionLabelTests`,
`TerminalTitleCleaningTests`), idle summaries (`IdleReportRulesTests`), badge letters
(`BadgeLetterTests`).

```
swift test --filter SessionLabelTests
swift test --filter IdleReportRulesTests
swift test --filter SessionStateResolverTests
```

By hand: [Manual tests](../../../docs/MANUAL_TESTS.md#now-tab).

## Waiting for you (permission requests)

With **Answer permission prompts in Keel** on, `askSection` is the first block of the tab: one `AskRowView` per request
(`NowViewModel.askRows`: "Claude Code · api", what it wants, the command in monospace up to six lines), with **Answer in
terminal**, **Deny** and **Allow** (the one primary button; no key is bound to it). The intents call `AppModel.answerAsk`
and `answerAskInTerminal`. A session that needs you and has a request in the block says "Waiting for your answer, above."
Flow: [Answering permission prompts](../../../docs/flows/ask.md).
