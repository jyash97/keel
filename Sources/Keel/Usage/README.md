# Usage (app side)

This folder has two files. `UsageProviders.swift` builds the single ordered list of "whose usage is
this" (every Claude profile with known limits, then Codex), with a name and a small badge for each.
The menu bar and the Now tab both read this list, so they always agree on order, names and badges.
`AppModel+Resets.swift` notices usage-limit resets that nobody announced (an early or silent reset) from
the same numbers, tells you, and keeps a short history.
Where the numbers come from is in `Sources/KeelCore/Usage/` (profiles and Codex) and
`Sources/KeelCore/Sessions/` (Claude's status line).

Written for a senior React/TypeScript developer who is new to Swift.

## What, why, how

**What the user sees.**

- *Menu bar*: at most two badges with a percentage ("C 86%", "X 12%"), then "+N" if there are more.
  The tooltip lists all of them ("Claude Code · Work: 5 h 86%, week 40%").
- *Now tab* ("Usage limits"): one row per provider named "Claude · Work" or "Codex", with a ring, "41% of 5-hour · 58% of week", "resets 2:00 pm", "as of ..." when old, and a hint line.
  For 24 hours after an early reset of that account, a small green line "Reset early · today 16:40"
  under the row's text (the same words follow the numbers in the menu bar tooltip).
- *A notification* "Codex limits were reset early" (or "Codex (Work) ...", "Claude ...") with one line
  per window: "Weekly: 72% → 0%. It was due Thu 09:00. Still 72% at 13:05, 0% by 16:40." Clicking it opens
  the panel on the Now tab.
- *Settings > Notifications*: "Usage limits reset early" (on) and, only while that is on, "Scheduled resets
  too" (off). The last five resets, with a Clear button, are under **Settings > Advanced > Usage limit resets >
  Recent resets**.

Badges are small monograms, never another company's logo:

- Claude Code is a **filled** rounded square with "C". With two or more profiles the letter is the
  profile's initial ("W" Work, "P" Personal) so accounts can be told apart.
- Codex is an **outlined** rounded square with "X".

Filled versus outlined tells the tool apart even in the monochrome menu bar; the letter tells the
account apart. Colour is never the only signal.

**Why.** Two screens that each sorted and named the accounts would drift apart. One computed property,
`AppModel.usageProviders`, is the only place that decides. Decisions it carries:

- *The active account first.* The Claude profile of the active account (Settings > Accounts) goes
  first, so the badge you see first is the one new terminals use. The others follow in profile order
  (Default first, then alphabetical). The order never depends on which profile updated last.
- *Letters come from the stable order, not the display order*, so switching the active account never
  swaps the letters of two accounts that start with the same initial (`AccountRules.badgeLetters`).
- *The account that owns the folder names it* (the name edited in Settings > Accounts); a folder with
  no account falls back to the profile label, then to the default label.
- *Codex says whose it is.* "Codex", or "Codex · Work" when the numbers come from a running session's
  folder that is not the active account's, so the row never looks like the active account's usage.
- *Headline percent* is the tighter of the two windows after resets are applied (`effectivePercent`
  is 0 once a window has reset).

**How.**

```
AppModel (@Published) claudeLimits [ProfileLimits], codexLimits ProfileLimits?, profiles, config.accounts
        |
AppModel.usageProviders  (computed; no storage)
   sort claudeLimits: active account folder first, then stable profile slot, then path
   names, badge letters, colour index from accounts or profiles
   + the Codex provider if codexLimits exists
        v
   [UsageProvider { name, badge: AgentBadge, colorIndex, limits }]
        |-- AppModel.updateMenuBar        first two + "+N", tooltip lines, MenuBarState.usages
        |-- NowViewModel.limitRows        one LimitRowModel per provider
        `-- NowViewModel hint             tightest Claude account at 90% or more of its 5 h window
```

In React terms: a selector (`selectUsageProviders(state)`) that two components call; because it is a
computed property, there is no second copy of the data to keep in sync.

Reset detection (`AppModel+Resets.swift`):

```
TickResult (claudeLimits, codexReading)  --AppModel.apply, main thread-->  observeLimitResets
   -> LimitReading per Claude profile and for Codex   (accountKey = the folder; label only with 2+ accounts)
   -> resetTracker.observe(...)                       (KeelCore: ResetTracker / ResetDetector)
   -> resetStore.saveSnapshots / saveHistory          (UserDefaults, only when something changed)
   -> recentResets (@Published)  ->  Now tab note, Settings list, menu bar tooltip
   -> platform.notify("limitreset:<provider>:<folder>:<time>")   when "Usage limits reset early" is on
```

Everything here is main-thread state; the work per tick is a few comparisons over a handful of accounts.
Detection runs whatever the two switches say: they only decide what is announced. The Codex numbers
arrive with the tick (`codexReading`), so no extra file is read.

## Files in reading order

| File | What it is |
| --- | --- |
| `AppModel+Resets.swift` | `loadLimitResets` (from `init`), `observeLimitResets` (every tick), the private notification step, `claudeReading` / `codexReading` (readings and account labels), `limitResetNote(for:now:)` for the Now row and the tooltip, the two Settings intents and `clearResetHistory`. |
| `UsageProviders.swift` | `AgentBadge` (letter and filled or outlined style), `UsageProvider` (name, badge, colour index, limits, `headlinePercent(now:)`, `summary(now:)` for the tooltip), and `extension AppModel` with `usageProviders` and the private `codexName(for:)`. The badges are drawn by `MenuBarIcon` (AppKit, in `App/`) and `AgentBadgeView` (SwiftUI, in `DesignSystem/Indicators.swift`). |

## Permissions, safety and privacy

Nothing is read here. `UsageProviders.swift` combines values already in memory (percentages, reset times,
account labels). The tick (`AppModel.swift`) reads the Claude login of a profile, hashed to 12 characters,
only when that profile's numbers could make a reset event (first sight, a window that appeared or went, a
reset time that moved, usage that fell), through the existing `AccountIdentityReader`; the Codex login tag
is `auth.json`'s modification time (a `stat`, never opened). `AppModel+Resets.swift` keeps, in Keel's own preferences, the last snapshot per account
and window and the last 20 early and 5 scheduled resets: numbers, dates, the account's folder and its label, never a prompt or
any log text (details in `Sources/KeelCore/Usage/README.md`). No network, no new process, no sign-in.

## Performance and memory

A computed property over a handful of items, called when the menu bar state is updated (once per tick
that changes something) and when the Now tab renders. No caching needed.

## Limits and next steps

- Keel learns of a reset only when Codex or Claude next reports usage, so a message says "Still 72% at
  13:05, 0% by 16:40", never an exact time. The row note's time is when the new numbers were reported.
  It shows for 24 hours from then, so a reset learned at launch after a long gap is in the notification
  and the list, not on the row. The line "Keel notices a reset the next time Codex or Claude reports
  usage." is also in Settings.
- Two profiles on one login (or two Codex folders on one account) get one notification for one reset.
- The menu bar shows two badges at most because a wide item can be hidden by the notch; the rest are in
  the tooltip and the Now tab.
- With many accounts, the letter falls back to a number when two initials collide
  (`AccountRules.badgeLetters`).
- Check that needs a Mac (switching the account changes the first badge, not the letters): [Manual tests](../../../docs/MANUAL_TESTS.md#accounts).

## Tests

`BadgeLetterTests` and `CodexFolderChoiceTests` (`CodexFolderChoiceTests.swift`) cover the rules this
file calls; `ResetDetectorTests` and `CodexResetReadingTests` cover the reset rule, the text and the saved
copy. The computed property and the AppModel hook need a live `AppModel` and are checked by hand.
Checks that need a Mac (a real reset, logins and false alarms, how often `auth.json` changes): [Manual tests](../../../docs/MANUAL_TESTS.md#usage-limits-and-resets).

```
swift test --filter BadgeLetterTests
swift test --filter CodexFolderChoiceTests
swift test --filter ResetDetectorTests
swift test --filter CodexResetReadingTests
```
