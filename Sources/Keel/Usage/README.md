# Usage (app side)

`UsageProviders.swift` builds the single ordered list of "whose usage is
this" (every Claude profile with known limits, then Codex), with a name and a small badge for each.
The menu bar and the Now tab both read this list, so they always agree on order, names and badges.
`AppModel+Resets.swift` notices usage-limit resets that nobody announced (an early or silent reset) from
the same numbers, tells you, and keeps a short history. `AppModel+Spend.swift` says when an account carries on past a
limit with usage credits (or stops), and which live session is using the 5-hour limit fast; `SpendInputBuilder.swift`
turns a tick's numbers into the inputs of those rules.
Where the numbers come from is in `Sources/KeelCore/Usage/` (profiles and Codex) and
`Sources/KeelCore/Sessions/` (Claude's status line).

Written for a senior React/TypeScript developer who is new to Swift.

## What, why, how

**What the user sees.**

- *Menu bar*: only the account in use (owner's decision 3, `AppModel.menuBarProviders`): its Claude badge and the badge
  of the Codex it uses, each with a percentage ("W 86%", "X 12%"; "C" with one account), never "+N". The tooltip
  says theirs ("Claude · Work: 5-hour 86%, week 40%"); another account appears only in the first line when it needs
  you, and in a line when it is on credits or paused by Keel.
- *Now tab* ("Your accounts", "Limits and sessions" with one account): one card per account named "Claude · Work" or
  "Codex" ("Claude" with one account), with one meter line per
  window ("41%" "5-hour" [bar] "resets 2:00 pm"), "As of ..." when the numbers are old, and a hint line while
  Claude has sent no numbers yet (`NowViewModel.accounts`, `AccountCardModel`, drawn in `Now/NowAccountCard.swift`).
  For 24 hours after an early reset of that account, a small green line "Reset early · today 4:40 pm"
  under the meters (the same words follow the numbers in the menu bar tooltip).
- *A notification* "Codex limits were reset early" (or "Codex · Work ...", "Claude ...") with one line
  per window: "Weekly: 72% → 0%. It was due Thu 9:00 am. Still 72% at 1:05 pm, 0% by 4:40 pm." Clicking it opens
  the panel on the Now tab.
- *Settings > Advanced > Usage limit resets*: "Usage limits reset early" (on) and, only while that is on, "Scheduled resets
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
AppModel (@Published) claudeLimits [ProfileLimits], codexLimits ProfileLimits?, activeCodexLimits ProfileLimits?,
                      profiles, config.accounts
        |
AppModel.usageProviders  (computed; no storage)
   sort claudeLimits: active account folder first, then stable profile slot, then path
   names (`claudeName(forFolder:)`: the one rule, `NoticeNames.accountName`), badge letters (initials only with two or
   more accounts), colour index (two or more accounts only) from the owning account (`owningAccount(ofClaudeFolder:)`);
   an ignored folder never gets a reading, even while a session runs in it
   + activeCodexProvider (the active account's own Codex folder, only while the tick read another one)
   + the Codex provider if codexLimits exists (never a second time for one folder: AccountRules.codexMatchKey)
   LimitMerge.shownClaudeReadings: a "Same as" folder (Config.linkedFolders) and its account are one reading, named as
   the account, the newer one's numbers; a folder no account uses shows only while a Claude Code session runs in it
        v
   [UsageProvider { name, badge: AgentBadge, colorIndex, limits }]
        |-- AppModel.updateMenuBar        the active account's Claude + Codex only (menuBarProviders), tooltip lines
        `-- NowViewModel.accounts         one AccountCardModel per provider (meters, reset note, plan line)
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

Daily usage (`AppModel+UsageHistory.swift`):

```
TickResult (claudeLimits, codexReading)  --AppModel.apply, main thread-->  recordUsageHistory
   -> one UsageSampleAccount per account   (key = provider + folder; Claude folders on one login -> the group's first folder)
   -> UsageHistoryRules.record(...)         (KeelCore)  ->  usageHistory (@Published)
   -> usage-history.json  (usageHistoryQueue, at most once a minute; shutdownUsageHistory writes on quit)
usageChartModels (computed)  ->  [UsageChartModel]  ->  the Now tab places `UsageBars` + the headline
```

`usageChartModels` gives one `UsageChartModel` per account with a reading in the last 14 days: the active
account first, then the order of the usage rows (`usageProviders`, so the same names and profile colours),
then accounts that have history but no limits right now. The bars are 14 `UsageDayBar`s, oldest first,
today last. `paceTone` is `.neutral` while the week is fine, `.warn` when the limit would run out before the
reset and `.crit` when that is a day or more before it (the app's `Tone` has `.crit`, not `.critical`).
`paceLine` is the even pace (points a day) and nil while the verdict is unknown. The chart is drawn by
`UsageBars` (`DesignSystem/UsageBars.swift`); the sentence is `headline`, placed by the screen.

Usage credits and token burn (`AppModel+Spend.swift`; flow: [credits-and-burn.md](../../../docs/flows/credits-and-burn.md)):

```
tick (work queue)  spendSources -> TickResult.spend (status snapshots, stop events, Codex conversations + rollout times,
                                    a Claude login or not for folders without rate limits)
apply (main)       observeSpend (each account keyed by its own folders: usagePartOfFolders)
   -> SpendInputBuilder.build      one SpendAccountInput + one BurnAccountInput per account (key = usage history key)
   -> SpendRules.observe(paused:) / planState -> spendBook (spendState.v1: at once after an event, else at most once a
        minute, and on quit), planStates (@Published)
        -> Now card plan line, menu bar .warning + tooltip "Claude · Work: on usage credits (≈ $4.20)"
        -> "credits:<account key>:<window start>" notifications (Config.notifyCredits)
   -> BurnRules.observe(announced:) -> burnBook (memory only), burnAnnounced (burnAnnounced.v1), burnFlags (@Published)
        -> the session row's line; "burn:<pid>:<start>" notification on red (Config.notifyTokenBurn)
```

- Claude: windows from the newest `ProfileLimits` of the account's folders (or a gateway's `spend_limit`), conversations
  from every status file (`SpendInputs.claudeSessions`), stops from the hook events (`SpendInputs.claudeStops`). Burn
  without plan limits when a reply cost something, no window came, and there is evidence of no plan
  (`claudeWithoutPlanLimits`): the folder's `.claude.json` has no Claude login (`SpendTickSources.claudeHasLogin`, read
  with `AccountIdentityReader.hasLogin`); with no answer from that file, the account never had windows
  (`keysWithWindows` = `spendKeysWithWindows` ∪ the usage history's accounts).
- Codex: windows, credits and the stop reason of the folder read (default `codex` bucket); conversations from
  `workCodexConversations` and `workCodexRolloutTimes` (set in `Sessions/AppModel+Codex.swift`); a `codex resume` session
  has no process start (its totals include earlier runs). Burn without plan limits only when there is no Codex reading at
  all (one kept from another folder says nothing about this one) and the folder never had windows.
- An account Keel paused itself this tick (`pausedAccountKeys(r.limitPauses)`) is passed to `SpendRules.observe` as
  `paused`: no event and no "announced" mark (the pause has its own notification), and its growth only moves the baselines.
- The usage history (`recordUsageHistory`) and this step key each account by its own folders only: its Claude folder
  plus the folders the person counted as part of it (`usagePartOfFolders` = `ClaudeFolderLinks.targets`). Nothing
  waits for the logins, and two accounts that only seem signed in to one login (the same email) keep their own
  history, credits and burn (DECISIONS: "Data per account only; guesses only warn").

Everything here is main-thread state; the work per tick is a few comparisons over a handful of accounts.
Detection runs whatever the two switches say: they only decide what is announced. The Codex numbers
arrive with the tick (`codexReading`), so no extra file is read.

## Files in reading order

| File | What it is |
| --- | --- |
| `AppModel+Resets.swift` | `loadLimitResets` (from `init`), `observeLimitResets` (every tick), the private notification step, `claudeReading` / `codexReading` (readings and account labels), `limitResetNote(for:now:)` for the Now row and the tooltip, the two Settings intents and `clearResetHistory`. |
| `AppModel+UsageHistory.swift` | `loadUsageHistory` (from `init`), `recordUsageHistory` (every tick, next to `observeLimitResets`), `shutdownUsageHistory` (from `shutdown`), `usagePartOfFolders` and `usageAccountKey(for:shared:)` (the account key of a usage row, used by the chart and the credits tooltip), `usageChartModels` and its private helpers (fallback names and colours). |
| `AppModel+Spend.swift` | `loadSpend` / `shutdownSpend`, `spendSources` (work queue), `observeSpend` (main, every tick), the two private notification steps, `spendAccountLabel`, `creditsTooltipLines`, `anyAccountOnCredits`, the four Settings intents (`setNotifyCredits`, `setNotifyTokenBurn`, `setBurnDollarsPerHour`, `setBurnTokensPerHour`). |
| `SpendInputBuilder.swift` | Pure: `CodexConversationReading`, `SpendTickSources`, `SpendTickInputs`, `SpendInputBuilder.build` and `SpendWords` (the tooltip line, the `credits:` and `burn:` ids, the burn tone). Tested in `SpendAppTests`. |
| `UsageChartModel.swift` | `UsageDayBar` and `UsageChartModel`: the plain values the Now tab draws. |
| `UsageProviders.swift` | `AgentBadge` (letter and filled or outlined style), `UsageProvider` (name, badge, colour index, limits, `headlinePercent(now:)`, `summary(now:)` for the tooltip), and `extension AppModel` with `usageProviders`, `activeCodexProvider` (the active account's own Codex numbers while the tick read another folder), the private `codexName(for:)` ("Codex", or "Codex · <owner>" from `AccountRules.codexOwner` for another account's folder, or the folder for one no account uses), and the helpers every screen names an account with (one rule, `NoticeNames.accountName`): `claudeAccountFolder` (the cleaned folder a Claude profile is keyed by), `claudeAccountName(forFolder:)`, `claudeName(forFolder:)`, `accountName(of:)` and `codexAccountLabel(forFolder:)`. The badges are drawn by `MenuBarIcon` (AppKit, in `App/`) and `AgentBadgeView` (SwiftUI, in `DesignSystem/Indicators.swift`). |

## Permissions, safety and privacy

Nothing is read here. `UsageProviders.swift` combines values already in memory (percentages, reset times,
account labels). The tick (`AppModel.swift`) reads the Claude login of a profile, hashed to 12 characters,
only when that profile's numbers could make a reset event (first sight, a window that appeared or went, a
reset time that moved, usage that fell), through the existing `AccountIdentityReader`; the Codex login tag
is `auth.json`'s modification time (a `stat`, never opened). `AppModel+Resets.swift` keeps, in Keel's own preferences, the last snapshot per account
and window and the last 20 early and 5 scheduled resets: numbers, dates, the account's folder and its label, never a prompt or
any log text (details in `Sources/KeelCore/Usage/README.md`). No network, no new process, no sign-in.

The daily history reads nothing new: it uses the percentages above, in memory, and writes
`usage-history.json` (numbers and account keys only, 0600; see `docs/PRIVACY.md`). Account names and
colours are looked up when a chart is built, never saved.

## Performance and memory

The history adds a few comparisons per tick (only when an account reported new numbers) and one write of a
few kilobytes at most once a minute, on its own queue, and one on quit. `UsageBars` is plain shapes: no
Swift Charts; the only motion is a bar growing to a new value (250 ms, once per change).

A computed property over a handful of items, called when the menu bar state is updated (once per tick
that changes something) and when the Now tab renders. No caching needed.

## Limits and next steps

- Keel learns of a reset only when Codex or Claude next reports usage, so a message says "Still 72% at
  1:05 pm, 0% by 4:40 pm", never an exact time. The row note's time is when the new numbers were reported.
  It shows for 24 hours from then, so a reset learned at launch after a long gap is in the notification
  and the list, not on the row. The line "Keel notices a reset the next time Codex or Claude reports
  usage." is also in Settings.
- Two profiles on one login (or two Codex folders on one account) get one notification for one reset.
- The menu bar shows two badges at most because a wide item can be hidden by the notch; the rest are in
  the tooltip and the Now tab.
- With many accounts, the letter falls back to a number when two initials collide
  (`AccountRules.badgeLetters`).
- Check that needs a Mac (switching the account changes the first badge, not the letters): [Manual tests](../../../docs/MANUAL_TESTS.md#accounts).

- The chart needs about a day of data before it says "on pace" or "plenty left"; until then the headline is
  "Tracking since ...". Two Codex folders on one account are two accounts here.

## Tests

`BadgeLetterTests` and `CodexFolderChoiceTests` (`CodexFolderChoiceTests.swift`) cover the rules this
file calls; `ResetDetectorTests` and `CodexResetReadingTests` cover the reset rule, the text and the saved
copy. The history rules, text and file are covered by `UsageHistoryTests.swift` (see the KeelCore README). `UsageProviderTests` (`Tests/KeelTests/NotificationTargetTests.swift`) cover `UsageProvider`'s headline number and tooltip line. The computed properties and the AppModel hooks need a live `AppModel` and are checked by hand.
`SpendInputBuilderTests` and `SpendWordsTests` (`Tests/KeelTests/SpendAppTests.swift`) cover the inputs per account (one login
counted once, gateway, stops, Claude and Codex without plan limits, Codex credits and resumed sessions, another bucket) and
the tooltip line and ids; the rules themselves are `SpendRulesTests` and `BurnRulesTests` (KeelCore).
Checks that need a Mac (a real reset, logins and false alarms, how often `auth.json` changes): [Manual tests](../../../docs/MANUAL_TESTS.md#usage-limits-and-resets). Credits and fast sessions: [Manual tests](../../../docs/MANUAL_TESTS.md#usage-credits-and-sessions-using-tokens-fast).

```
swift test --filter BadgeLetterTests
swift test --filter CodexFolderChoiceTests
swift test --filter ResetDetectorTests
swift test --filter CodexResetReadingTests
swift test --filter UsageProviderTests
swift test --filter 'SpendInputBuilderTests|SpendWordsTests'
```

## Naming an account (one rule)

`claudeAccountName(forFolder:)` and `codexAccountLabel(forFolder:)` (UsageProviders.swift) say the account's name only
when it tells something apart (KeelCore `NoticeNames.accountName`): nil for a folder of the only account, the account's
`AccountText.displayName` with two or more, the folder's own name for a folder no account owns. `claudeName(forFolder:)`
makes "Claude · Work" or "Claude"; `accountName(of:)` does it for a session. The cards, the menu bar, the usage chart,
reset and credits notifications, the pause notification, Memory and the "Waiting for you" rows all use them.
