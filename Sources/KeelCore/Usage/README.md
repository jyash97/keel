# Usage (KeelCore side)

This folder finds the **accounts whose usage Keel can show**: the Claude Code config folders
(profiles) and the Codex session logs that carry rate-limit numbers. It also **notices a usage-limit
reset that nobody announced** (an early or silent reset), from those same numbers, tells **whether work
past a limit runs on usage credits or has stopped** (`SpendRules`), and **which session is using the
5-hour limit fast** (`BurnRules`). It has no UI. The
ordered list of "whose usage is this" with its badges is built in `Sources/Keel/Usage/` (read that
README), and the Claude half of the numbers is parsed in `Sources/KeelCore/Sessions/`
(`ClaudeStatusParser`, `LimitWindow`, `ProfileLimits`).

Written for a senior React/TypeScript developer who is new to Swift. No file here imports SwiftUI or
AppKit.

## What, why, how

**What the user sees.** In the menu bar and on the Now tab: one bar per account with the five-hour and
weekly usage, "5 h resets 14:30", and "as of 12 min ago" when the numbers are old. In Settings: the
list of Claude profiles ("Default", "Work") with their Connect state. This folder produces the
inputs: the profile list and the Codex numbers.

**Why.** People run several Claude Code accounts (`~/.claude`, `~/.claude-work`, a folder in
`CLAUDE_CONFIG_DIR`) and Codex. Limits are per account, and Claude Code and Codex publish them in
different places. Decisions from `docs/DECISIONS.md` and the code comments:

- *Only folders that are certainly profiles.* A `~/.claude-*` folder counts only if it holds a file
  Claude Code itself creates (`settings.json`, `.claude.json`, `.credentials.json` or `projects/`),
  so `~/.claude-code-router` or `~/.claude-squad` of other tools are not listed. A folder seen in a
  running Claude process or a status file counts without the check.
- *Stable order*: the default folder first, then the rest alphabetically. Colours and badge letters
  follow that order, so they do not move when a profile updates.
- *Codex numbers are best effort.* Codex has no status line, but it writes `rate_limits` into its
  session logs. A failure returns nothing, never an error, and the caller keeps the last known value
  (shown as "as of ...").
- *No network, no credentials.* Nothing here reads a token or calls an API.
- *Claude numbers from two places, the newer wins.* The status line (terminal sessions) and the numbers Claude Code saves
  in `.claude.json` (`ClaudeUsageCache`, also written by the VS Code extension, which never runs the status line).
- *Silent resets are caught from numbers Keel already reads* (your decision, 2026-10-23). Codex has
  been resetting usage limits early without warning. Keel does not poll anything for this: it keeps
  the last numbers it saw for each account and window, and compares them with the next numbers Codex
  or Claude reports. No new network use, no new process, no sign-in. The rule is in `ResetDetector`
  and is written to avoid false alarms (see below).

**The whole flow at a glance.** Every usage feature reads the same numbers once per tick and then goes its own way.
Read left to right; the sections below zoom in on each rule.

```
FILES (work queue)           PARSE + MERGE, per account           RULES (pure)                     SHOWN BY THE APP
Claude status files     ->   ClaudeStatusParser.limits      ->   ResetTracker / ResetDetector ->  reset notice, list
  rate_limits                  newest snapshot per folder,         UsageHistoryRules.record     ->  daily chart, pace
  (five_hour, seven_day),      each window raised to the           SpendRules.observe,          ->  plan line, menu bar
  cost.total_cost_usd          highest % (LimitMerge)                planState
Codex rollouts          ->   CodexLimitsReader.readDetailed ->   BurnRules.observe            ->  "using fast" line
  token_count: rate_limits,    newest file + up to 3 others        SessionLimitRules.evaluate   ->  guard files, Paused
  credits,                     written within 15 min                 (work queue)
  rate_limit_reached_type      (LimitMerge)
                             = [ProfileLimits] + CodexUsageReading, handed to the main thread in TickResult
```

The app (`Sources/Keel/Usage/`, `Sources/Keel/SessionLimits/`) only turns these values into each rule's input type
(one account = its own Claude folder plus the folders the person counted as part of it, keyed by
`UsageHistoryRules.accountKey(provider:folder:shared:)`; never grouped by a guessed login) and publishes the results.

**Shared rules, one place each.** Several features ask the same questions; each answer lives in one place, so the
features cannot disagree:

| Question | Answer | Asked by |
| --- | --- | --- |
| Several readings of one account: which percent? | `LimitMerge.window`: the highest within one window | `ClaudeStatusParser`, `CodexLimitsReader` |
| Is another reset time another window? | More than `ResetDetector.margin` (5 min) apart; `ResetDetector.resetMoved` | history, burn, `fallIsRestart`; reset detection, `LimitMerge`, and `SpendRules.resetMargin`, `BurnRules.resetMargin`, `SessionLimitRules.sameWindowMargin` use the same margin |
| A lower percent in one window: a restart, or another session's older numbers? | `ResetDetector.fallIsRestart` | history, credits (`isStaleDip`), burn |
| Has a window ended (also without a reset time)? | `LimitWindow.isLive` with `LimitWindowKind.length` | `SpendRules.windowAtLimit`, `SessionLimitRules` (both pause lines) |
| At the limit? | `SpendRules.limitPercent` (100, not rounded) | credits, and the pause before credits |
| Which Codex numbers count? | The default bucket: `CodexUsageReading.defaultBucket` ("codex"), `isDefaultBucket` | resets (`ResetTracker`), history, credits, burn |

**How.**

```
every 10 s, or at once when something changed (AppModel.tick, workQueue)
  agents' CLAUDE_CONFIG_DIR + status files' config dirs + every account's Claude folder
        -> ProfileDiscovery.discover(extraDirs, config, isConnected) -> [ClaudeProfile]
           (label from Settings or "Default" / "Work"; colour index; isConnected; isDefault)

at most every 60 s, or when the folder to read changes
  folder = AccountRules.codexFolderToRead(running homes, active account's home)    (Accounts folder)
        -> CodexLimitsReader.read(codexHome:) -> ProfileLimits?
           <CODEX_HOME>/sessions/YYYY/MM/DD/*.jsonl, 7 latest day folders, newest 12 files first,
           last 256 KB of each, newest line with "rate_limits"; stops at the first file that has it
  with two or more accounts, also AccountRules.activeCodexFolderToRead(...) -> AppModel.activeCodexLimits
           (the active account's own folder while Codex runs in another; the reader's cache keeps the readings
           of the 2 folders read last, so reading both each minute does not read every tail again)
```

**Reset detection.**

```
every tick (AppModel.apply, main thread)
  Claude profiles' ProfileLimits  +  Codex's CodexUsageReading (plan_type, limit_id, window minutes)
        -> LimitReading per account  (key = the folder actually read; observedAt = when numbers were true)
        -> ResetTracker.observe(reading, now) -> events (ResetDetector.check per window)
        -> LimitResetStore  (limitSnapshots.v1, limitResetHistory.v1 in UserDefaults)
        -> ResetNotice.make(events, includeScheduled) -> notification;  recentResets -> Now tab + Settings
```

`ResetDetector.check(previous:current:windowKind:)` compares the snapshot kept with the new one
(usedPercent, resetsAt, observedAt, plus identity fields):

- **Early reset**, when all hold: the previous snapshot has a reset time and the new look came more
  than 5 minutes before it ("not due yet"); the new numbers are newer than the old; usage fell by 10
  points or more and was at least 10 before; and the window really restarted (a new reset time more
  than 5 minutes later; or no reset time, or usage at 2% or a tenth of before, which Keel counts only
  after one more reading confirms it).
- **Seen after the due time** but the new window began more than an hour before it (`resetsAt` minus
  the window length): early.
- **Scheduled reset** (history only; announced only if the user asks): the new look is at or after
  the old reset time and usage fell by 10 points or more.
- **Identity**: one snapshot per account (Codex: the normalized `CODEX_HOME` that was read; Claude: the
  profile's config folder), so switching accounts can never look like a reset. `plan_type`, `limit_id`,
  window length and the login tag are compared only when both sides have them. A side that leaves one
  out keeps the last known value, which is Codex's own rule (core/src/state/session.rs
  `merge_rate_limit_fields`; a missing `limit_id` is "codex"). A known difference starts again from the
  new numbers without an event. Login tag: for Claude, a 12-character hash of the `oauthAccount` email;
  for Codex, auth.json's modification time (stat only, never opened). Stale numbers are skipped: a
  reading whose own reset time is more than 30 minutes before its time stamp, and a window whose reset
  time moved back. Older data never replaces a snapshot. At most one event per account and window per
  30 minutes.
- **Buckets**: only the default Codex bucket (`codex`) is tracked; other buckets (`codex_other`) are
  ignored.

**Timing is honest.** Keel learns of a Codex reset only when Codex next writes numbers (a session
gets a reply), and of a Claude reset when a Claude Code status line next refreshes. Every message
therefore says what it read and when ("Still 72% at 1:05 pm, 0% by 4:40 pm": the last look that still
showed the old numbers, and the first that showed the new ones), never an exact moment. A reset while Keel was closed is still
caught at the next look, because the last snapshot per account and window is saved (`limitSnapshots.v1`).
The README line: "Keel notices a reset the next time Codex or Claude reports usage."

**Daily usage history.**

```
every tick (AppModel.apply, main thread)
  Claude profiles' and Codex's weekly + 5-hour used percent, and when the numbers were true
        -> UsageSample (one UsageSampleAccount per account; folders on one login map to one key first)
        -> UsageHistoryRules.record(history:sample:now:calendar:)  -> UsageHistory (35 days kept)
        -> UsageHistoryStore  (usage-history.json, at most once a minute, and on quit)
chart:  UsageHistoryRules.dailyPoints (14 days) + pace  ->  UsageHistoryText.headline / chartSummary
```

The metric is the **share of the weekly limit used each day, per account (per login)**: not tokens and not
dollars, which would need the transcripts (Keel never reads them). `record` keeps, per account and local
calendar day: `firstWeekly`, `lastWeekly`, `usedPoints`, `hit5hAt90`, `sawReading` (and `sawWeeklyReset`).

- `usedPoints` is the sum of the positive changes of the weekly percent inside one weekly window. The
  window counts as restarted when its reset time moved by more than `ResetDetector.margin`, or the percent
  fell by `ResetDetector.minimumDrop` (10) points or more, or to under 2% (an early reset too): the new value
  then counts as the change, from 0. A smaller fall (more than half a point) with the same reset time is
  older numbers with a newer stamp and the reading is ignored (`ResetDetector.fallIsRestart`).
- The first reading of an account counts 0 (nothing to compare with). Usage between two readings that
  straddle midnight, or while Keel was closed, lands on the day of the later reading; a day Keel did not read
  has no record and is drawn as "no reading", never as zero.
- `hit5hAt90` counts crossings of 90% by the 5-hour percent (an earlier reading below, a later one at or
  above). A first reading above 90 is not counted.
- Ignored: readings with no weekly window, older or equal numbers than the last kept, a window that had
  ended 30 minutes before the reading was stamped, a reset time that moved back, a clock more than an hour
  ahead (the same guards as `ResetTracker`).
- An account is its own Claude folder plus the folders the person counted as part of it: the app maps each such
  folder to its account's folder (`ClaudeFolderLinks.targets`) before `record`, so they are not added twice. Two
  accounts that only seem signed in to one login (the same email) keep two histories: a guess only warns (Settings),
  it never merges data. Codex is keyed by its folder.
- `pace` looks at the current weekly window: used percent, days left, the even pace for the rest of it
  (`(100 - used) / days left` points a day) and, at the average of the last three full days with a reading
  (within the last week), when it would run out. Verdicts: `.plenty` (under 50% used and not running out),
  `.onPace`, `.ahead(runsOutAt:)` (the limit would be used up before the reset), `.unknown` (no full day
  of data yet; only today's points so far can still say "ahead", because the real rate is at least that).
- `UsageHistoryText.headline` is one calm sentence: "58% of week used · on pace", "71% of week used · at
  this pace you run out Thu around 3 pm", "12% of week used · plenty left", "Tracking since Tue"; numbers
  that came without a reset time say only "37% of week used". Fixed English, 12-hour times rounded to the
  hour; the calendar (time zone) is a parameter.

**Usage credits past a limit (`SpendRules`, `SpendText`, `SpendStore`).** Neither tool says "this account is
on credits now". Codex says whether the account *has* credits (`rate_limits.credits`: `has_credits`,
`unlimited`, `balance`, a number of credits sent as a string, not dollars) and why it stopped
(`rate_limit_reached_type`); Claude Code says nothing about usage credits (no on/off, balance, spend or cap) and
only a gateway sends `rate_limits.spend_limit`. So Keel infers it:

```
every tick (the app, main thread), one SpendAccountInput per account (one login, keyed like the usage history)
  windows + asOf, every conversation's amount (Claude: cost.total_cost_usd; Codex: blended tokens),
  Codex credits / creditsAsOf / rate_limit_reached_type, Claude stop signs (SpendInputs.claudeStops), gateway spend
        -> SpendRules.observe(book:inputs:now:) -> book (save with SpendStore when `changed`), events
        -> SpendRules.planState(state, input, pauseLine, now) -> PlanState -> SpendText.cardLine
        events -> SpendText.creditsNotice / blockedNotice (once per account and episode)
```

- *The episode*: a window at 100% or more (used percent can exceed 100) whose reset is still ahead (a window with no
  reset time: until its own length, 5 hours or 7 days, has passed since its numbers). It starts with a baseline per
  conversation and ends at the reset (without one, after the window's length since the newest numbers), on newer
  numbers that clearly restarted (10 points or more under 100, under 2%, or another reset time; a smaller dip with the
  same reset time is another session's older numbers and is ignored), or when the same window's reset time jumps
  forward (a new window at its limit again: a new episode, announced again). Weekly wins over 5-hour.
- *Keel's own pause* (`observe(..., paused:)`, the account keys Keel's pauses hold): growth only moves the baselines,
  a falling Codex balance is counted but is no sign of work, and nothing is announced or marked as announced.
- *On credits*: Codex with `has_credits` or `unlimited`, and tokens grew or the balance fell during the episode.
  Claude, any conversation's cost grew during the episode ("likely": inferred; the dollars are Claude Code's own
  estimate at list price, labelled "≈"). Growth in the first 2 minutes only moves the baseline (a reply already on
  its way when the limit was reached); a conversation whose process started after the limit counts from 0; a total
  that fell (a reset) moves the baseline, never subtracts. A falling Codex balance is credits used (a top-up is
  not); the drops of the last hour give "used this hour".
- *Blocked*: Codex's `rate_limit_reached_type` (words per kind: limit, credits used up, workspace credits used up,
  workspace usage limit); a gateway's spend limit at 100%; Claude's StopFailure classified as a limit, the spend
  limit or billing, or a `quota_auto_resume_*` notification, from 5 minutes before the episode to its reset, unless
  work grew after it (credits were turned on). A stop outside an episode (a Codex workspace stop while the windows
  are under 100%, a gateway's spend limit) is announced once per reason and window (`outsideBlockCode`/`Window`).
- *Near*: a window at or above the Session limits pause line or 90% (whichever is lower); the fullest wins.
- *Words*: "On usage credits · ≈ $4.20 since the 5-hour limit · resets 3:45 pm", "On usage credits · $42.10 of $50 ·
  resets 3:45 pm" (gateway, exact), "On credits · 412 left · 38 used this hour", "On credits · 412 left as of 2:10 pm
  · resets 3:45 pm" (a balance older than 10 minutes), "On credits · unlimited · 1.2M tokens since the limit",
  "Stopped at the weekly limit ·
  resets Sat", "Credits used up", "Near the 5-hour limit · 92% used". Notification: "Claude · Work is now using usage
  credits" / "5-hour limit reached at 2:10 pm. Agents keep going on credits until 3:45 pm. ≈ $0.80 so far."
- *Saved*: `spendState.v1` in Keel's preferences (`SpendStore`): per account the episode (window, since, reset),
  per-conversation baselines (conversation id to a number), running sums, the last Codex credits, the stop time and
  kind, two "announced" flags, and the code and window of a stop announced outside an episode. Accounts with no input
  for 8 days are forgotten. Token burn's "already announced" marks are `burnAnnounced.v1` (conversation id to the end
  of the 5-hour window), dropped once that window ends.

**Using the 5-hour limit fast (`BurnRules`, `BurnText`).** In memory (`BurnBook`), per account (one login): the
5-hour percent of the last 15 minutes and each live session's cumulative weight (Claude: dollars; Codex:
`CodexTokenUsage.weight` = new input + 0.05 x cached + 5 x output). The account's rise is split across the sessions
by the weight each added (rises only); with no rise in any weight it is "other use". A session is amber
(`usingFast`) when there are 2 or more readings at least 5 minutes apart, the newest under 3 minutes old, the
account rose 2 points or more, the session's share of the pace is 30 points an hour or more and 40% or more of the
rise, and at the account's pace the limit runs out before it resets; red (`runningOutSoon`) when that is within 60
minutes. A flag clears after 10 minutes under 20 points an hour. Without rate limits (API key, Bedrock) a session is
amber above `Config.burnDollarsPerHour` (Claude, $15) or `burnTokensPerHour` (Codex, 1M blended tokens), clearing
after 10 minutes under two thirds of it. A fall of the 5-hour percent clears the history only when it is a restart
(`ResetDetector.fallIsRestart`); a small dip with the same reset time is ignored. Red notifies once per session and
5-hour window (the marks survive a relaunch: `observe(..., announced:)` and `Observation.announced`, saved by the app):
"api is using your 5-hour
limit fast" / "18% in the last 15 min, 70% of your use. At this pace it runs out around 3:40 pm; resets 5:10 pm."
Row lines: "Using your 5-hour limit fast · 18% in 15 min", "At this pace the 5-hour limit runs out around 3:40 pm".

The app side (`Sources/Keel/Usage/AppModel+Spend.swift` and `SpendInputBuilder.swift`) builds the inputs per account on the
main thread from what the tick copied (`TickResult.spend`), saves the book, publishes `planStates` and `burnFlags`, and sends
the `credits:` and `burn:` notifications. "Pause agents instead of using credits" is the Session limits guard at 100%
(`SessionLimitRules.creditsThreshold`). Flow: [credits-and-burn.md](../../../docs/flows/credits-and-burn.md).

**Several sessions, one account (`LimitMerge`).** Every Claude Code process writes the rate limits of its own last
reply, and every Codex rollout those of its own last turn, so the newest file can carry older, lower numbers.
`ClaudeStatusParser.limits` and `CodexLimitsReader.readDetailed` therefore take, per account and window, the highest
percent among the readings whose reset time is within `ResetDetector.margin` of the newest reading's (a window that
resets more than the margin later is a newer window and wins). Codex looks at up to 3 other rollouts written within
15 minutes of the newest one, of the same bucket and plan and written after the current login (`merged`).

In React terms: `ProfileDiscovery` is a selector over the file system ("list the profiles"), and
`CodexLimitsReader` is a polling fetch with a cache the caller owns (`codexCache`) so a failed fetch
does not blank the UI.

## Files in reading order

| File | What it is |
| --- | --- |
| `ProfileDiscovery.swift` | `discover(extraDirs:config:isConnected:)` builds `[ClaudeProfile]`: the default folder, `~/.claude-*` folders with a marker file, and the extra folders; default first, rest alphabetical; label from `Config.profileLabels` or `defaultLabel` ("Default" for `~/.claude`, `.claude-work` becomes "Work"); colour index from `Config.profileColors` or its position modulo 3. Also `normalize` (trailing slashes) used all over the code base. |
| `ClaudeUsageCache.swift` | The usage Claude Code saved itself in a folder's `.claude.json` (`cachedUsageUtilization`; the VS Code extension writes it too, and never runs the status line). `ClaudeUsageCacheParser.parse`: copies out only that object and `oauthAccount` (the byte walker of `AccountIdentityReader`), skips numbers saved for another login (`accountUuid`), needs `fetchedAtMs`, reads `five_hour`/`seven_day` under `utilization`, at the top or in the `limits` list (`session`, `weekly_all`); a null `five_hour` is no 5-hour limit. `ClaudeUsageCacheReader.limits(forClaudeDir:isDefault:)`: the same file as the login (~/.claude.json for the default folder), read at most once a minute when changed, last answer kept while the file is half written. `ClaudeLimitSources.merged`: per folder the newer of the status line and the saved reading, each window the highest within one window, the status line's spend limit kept. |
| `CodexLimitsReader.swift` | `read(codexHome:)`: finds the newest session files (a resumed session appends to an older day's file, so seven day folders are looked at), reads the last 256 KB of each, finds the newest `rate_limits` object (any depth), and builds a `ProfileLimits`: `primary` and `secondary` windows are assigned by `window_minutes` (600 or less is the five-hour window, more is weekly), or by position when the length is missing; `resets_at` (seconds or milliseconds) or `resets_in_seconds` relative to the file time. `asOf` is the `timestamp` of the line that held `rate_limits` (every rollout line carries an ISO 8601 UTC one, for example `2025-01-03T12:00:00.000Z`; it is ignored when unreadable or more than 5 minutes after the file's last write) and the file's modification time when the line has none. `readDetailed` also returns `plan_type`, `limit_id` (a missing one reads as `"codex"`, Codex's own default: `CodexUsageReading.defaultBucket`, `isDefaultBucket`), the window lengths and the login tag (`CodexUsageReading`); `read` is the same without them. Since the usage-credits work it also returns `credits` (`CodexCredits`: `has_credits`, `unlimited`, `balance` as a number; taken from an older line of the same tail when the newest leaves it out, with `creditsAsOf`) and `rate_limit_reached_type`; `used_percent` above 100 is kept. `reading(fromLine:fileTime:home:)` parses one line (tests). `readDetailed` also reads up to 3 other rollouts written within 15 minutes of the newest one and raises each window to the highest percent of the same window (`merged`). |
| `LimitSnapshot.swift` | The models: `LimitProvider`, `LimitWindowKind` (5-hour, weekly, and its `length`), `LimitWindow.isLive` (the window has not ended), `LimitResetKind` (early, scheduled), `LimitSnapshot` (one window of one account), `LimitReading` (both windows plus identity), `LimitResetEvent` (a noticed reset with `since` and `until`), and `LimitLogin` (the login tag and when a Claude profile's login is worth reading). Codable by hand: plain numbers and strings, and a record that cannot be read throws so the caller can drop it. |
| `ResetDetector.swift` | The rule above, pure, plus `fallIsRestart` (a fall within one window: restart or older numbers) and `resetMoved` (another reset time is another window), used by the usage history, the credits and the burn rules. |
| `LimitMerge.swift` | `window(base:others:)`: the highest percent of one window among several readings of an account; `sameWindow`; `shownClaudeReadings`: the Claude readings the menu bar and the Now tab show (a "Same as" folder and its account are one reading, the newer one's; a folder no account uses only while a session runs in it). |
| `ResetTracker.swift` | The state around it: the last snapshot per account, window and bucket, the history, the skips for stale or wrong-clock readings, "older data never replaces", the field merge and identity reset, the second look for weak early events, forgetting accounts not seen for 30 days. `observe` returns the events and whether anything worth saving changed. |
| `ResetHistory.swift` | Newest first, 20 early and 5 scheduled at most, never the same reset twice (same account and window within 30 minutes). |
| `ResetNotice.swift` | `ResetNotice.make` (one notification per account, both windows in one body) and `ResetText` (the lines of the notification, the list in Settings and the note on a usage row; fixed English 24-hour times, the time zone is a parameter; the account is named "Codex · Work" through `NoticeNames.account`, like every notification). |
| `LimitResetStore.swift` | `limitSnapshots.v1` and `limitResetHistory.v1` in `UserDefaults`; tolerant decode (unreadable data is an empty result, a bad record is dropped). |
| `UsageHistory.swift` | The models: `UsageDay`, `AccountUsage`, `UsageHistory` (tolerant `Codable`: a bad account or day is dropped), `UsageSample` and `UsageSampleAccount` (what a tick reports), `UsageDayPoint` (one bar), `UsagePace` and `UsagePaceVerdict`. |
| `UsageHistoryRules.swift` | `record`, `prune`, `dailyPoints`, `accountKeys`, `trackedSince`, `pace`, `accountKey`, `shouldSave`: the rules above, pure. |
| `UsageHistoryText.swift` | `headline` (two forms), `runOutPhrase`, `chartSummary` (the VoiceOver sentence), weekday names and initials, `emptyNote`. |
| `UsageHistoryStore.swift` | `usage-history.json` in Keel's Application Support (`Paths.usageHistoryFile`), 0600, atomic write, tolerant read; `encode` / `decode` for tests. |
| `SpendModels.swift` | `PlanState` (`.plan`, `.nearLimit`, `.onCredits(CreditsInfo)`, `.blocked(BlockReason, resetsAt:)`), `CreditsInfo`, `BlockReason` (with a saved `code` and `init(codexReachedType:window:)`), `SpendWindow`, the tick's `SpendAccountInput` / `SpendSessionReading` / `SpendStopSignal`, the kept `SpendAccountState` (tolerant `Codable`) and `SpendBook`, and `SpendEvent`. |
| `SpendRules.swift` | `observe`, `update`, `planState`, `windowAtLimit`: the rules above, pure. `SpendInputs`: `stopSignal(for:)` (StopFailure word or quota notification to a stop sign), `claudeStops`, `claudeSessions` (the newest cost per conversation of an account's folders). |
| `SpendText.swift` | `cardLine`, `creditsLine`, `blockedLine`, `gatewayLine`, `creditsNotice`, `blockedNotice`, and the pieces (`clock` "3:45 pm", `when`, `resetPhrase`, `money`, `count`). `SpendNotice` (title and body). |
| `SpendStore.swift` | `spendState.v1` in `UserDefaults`; tolerant decode (a bad account is dropped). `burnAnnounced.v1`: token burn's announced marks. |
| `BurnRules.swift` | `BurnSettings` (from Config), the tick's `BurnAccountInput` / `BurnSessionReading`, `BurnFlag`, `BurnLevel`, `BurnEvent`, the kept `BurnBook`, and `BurnRules.observe` with `increase` and the hold. Pure. |
| `BurnText.swift` | `rowLine`, `notice`, `around` (a time rounded to 5 minutes), `tokens` ("1.4M"). |
| `MenuBarGlyph.swift` | `MenuBarGlyphRules.glyph(mode:usageCount:)`: what the menu bar item draws, a pure choice. In "AI limits" mode it is the usage badges when at least one limit is known and the Keel mark otherwise; in "Memory" mode the memory blocks. |

## Permissions, safety and privacy

- Reads folder names under your home and, for Codex, the end of recent session logs. The logs contain
  prompts and outputs; only the line with `rate_limits` is parsed, in memory, and only its percent,
  reset time, line timestamp, plan name, limit id, the credits (two flags and the balance) and the stop kind
  (`rate_limit_reached_type`) are kept. `auth.json` is only `stat`ed (its
  modification time); it holds the login and is never opened.
- Reset detection saves, in Keel's own preferences (`UserDefaults`), a few numbers and strings per
  account and window (percent, reset time, time seen, folder, label, plan name, limit id, login tag: a
  12-character hash of the Claude email, or auth.json's modification time) and the last 20 early and 5
  scheduled resets. Never the email itself. No prompts, no log text, nothing else.
- The daily usage history saves, in `usage-history.json` (0600), per account key (the provider and the
  folder path) and per day: numbers only (used points, first and last weekly percent, a count of 5-hour
  crossings), plus the last weekly and 5-hour numbers, a reset time and a time seen. No email, no label
  (names are looked up when the chart is drawn), no prompt, no log text, no project or file name.
- Usage credits (`spendState.v1`): per account key, numbers and dates only (the episode, running sums, the last
  Codex credits: `has_credits`, `unlimited`, balance), conversation ids with one number each, a stop kind word, two
  flags. The Codex balance comes from the same local log line as the limits; nothing is fetched. The token-burn
  history is kept in memory only; only its "already announced" marks are saved (`burnAnnounced.v1`: conversation
  ids and window end times).
- No network, no keychain, no new process.
- A guessed profile is never created on disk; the Accounts folder owns creating and switching accounts.

## Performance and memory

- Profile discovery lists the home folder (names only) every 10 seconds; the result is a handful of
  small structs.
- The Codex read is at most one pass per minute: seven folder listings, at most 12 file attributes,
  and 256 KB per file until one has limits. It runs on the work queue and never on the main thread.
  A file whose size and modification time are unchanged since the last pass (for the same Codex
  folder) is not read again: its reading is kept (`CachedReading`, at most the dozen listed files), so
  with no Codex running the pass reads no file at all.

## Limits and next steps

- The daily history only knows what Keel saw: a day Keel was closed has no bar, and usage between two
  readings lands on the later reading's day. Percent points are shares of the weekly limit, which the
  plan sets, so 10 points are not the same work on two plans. Keel keeps 35 days and shows 14.
- The recent rate averages days when Keel may have run for only part of the day, so it can be low for the
  first days; "Tracking since ..." is said until one full day has a reading.

- Claude usage credits are inferred (a window at 100% and the cost still growing); Claude Code sends no credits
  switch, balance, spend or monthly cap, so "≈ $X since the limit" is Claude Code's own estimate at list price,
  summed over the conversations Keel saw, not a bill. Behind a gateway the spend limit numbers are exact.
- The Codex balance is as of the newest log line that had it (the last turn), carried forward like Codex does.
- Token burn splits the account's rise by each session's weight; use outside Keel's sessions (claude.ai, another
  Mac) lowers every share, and a quiet account has no pace at all, so it errs on the side of saying nothing.
- A Codex session that has not yet received a response has no limits line; the reader then falls back
  to older files, and the caller keeps the last value.
- If Codex changes the shape of `rate_limits` the Codex row quietly disappears until the parser is
  updated; the reader accepts `used_percent` only.
- Reset detection is only as fresh as the numbers: a Codex reset is noticed after the next Codex reply,
  not when it happens.
- A reset noticed in the same interval as a Codex sign-in or token refresh (auth.json rewritten, about
  weekly) is not announced. A Claude or Codex login without a tag (an API key, Codex keyring storage) is
  told apart only by plan and numbers. Only the default Codex bucket is watched.
- Checks that need a Mac (a real Codex reply, a second profile): [Manual tests](../../../docs/MANUAL_TESTS.md#usage-limits-and-resets).

## Tests

`ProfileAndConfigTests` (labels, in `RulesTests.swift`); `IntegrationFilesTests` (profile discovery:
default plus marker folders, a foreign `~/.claude-squad` ignored, a folder seen in a process always counted, and the Codex
cases: the newest file across the last day folders, and a fallback when the newest session has no
limits yet); `CodexFolderChoiceTests` and
`BadgeLetterTests` (the folder choice and the letters in the Accounts rules that these numbers feed).
`UsageHistoryRecordTests`, `UsagePaceTests`, `UsageHistoryTextTests` and `UsageHistoryStoreTests`
(`UsageHistoryTests.swift`: the daily points, a restart mid-day and early, one login counted once, 5-hour
crossings, pruning, the verdicts, the sentences, the saved file with junk records).
`SpendRulesTests`, `SpendTextTests` and `SpendConfigTests` (`SpendRulesTests.swift`: plan, near and the pause
line, at the limit, Claude growth with the grace and new conversations, stops of each kind and their times, the
episode's end and a new episode, older numbers, weekly over 5-hour, the gateway, Codex credits growth, balance,
top-up, unlimited, carried credits and every reached type, the saved book, the words, the Config fields);
`BurnRulesTests` (amber, red once per window, each calm condition, the hold, a new window and an ended session, rises
only, Claude dollars and Codex tokens without rate limits, the words); `CodexCreditsReadingTests` and
`ClaudeSpendLimitParsingTests` (`SpendParsingTests.swift`: the research sample line, over 100, credits carried
forward, `spend_limit` and `total_duration_ms`).
`ResetDetectorTests` (the rule and every guard, the tracker, stale and wrong-clock readings, the second
look, another login, dedupe within 30 minutes, history trimmed to 20 early and 5 scheduled, the
notification and list text, the same server window from two folders, the login tag, the saved copy with
junk records, the two settings defaults) and `CodexResetReadingTests` (the line timestamp, the file-time
fallback, `plan_type` and `limit_id`, and `auth.json` only stat'ed for the login tag, with fixture lines
typed from the real rollout format).

```
swift test --filter ProfileAndConfigTests
swift test --filter IntegrationFilesTests
swift test --filter CodexFolderChoiceTests
swift test --filter ResetDetectorTests
swift test --filter ClaudeUsageCacheTests
swift test --filter UsageHistoryRecordTests
swift test --filter UsagePaceTests
swift test --filter UsageHistoryTextTests
swift test --filter UsageHistoryStoreTests
swift test --filter CodexResetReadingTests
swift test --filter SpendRulesTests
swift test --filter SpendTextTests
swift test --filter BurnRulesTests
swift test --filter CodexCreditsReadingTests
```
