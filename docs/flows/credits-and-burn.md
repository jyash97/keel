# Flow: usage credits and sessions using tokens fast

From numbers Keel already reads (Claude Code's status line and hooks, Codex's session log) to a line on an account card,
a line on a session row, the menu bar colour and at most one notification per account window (credits) or per session
window (token burn). Nothing new is read from the network, and no transcript is opened. Read [tick.md](tick.md) and
[session-limits.md](session-limits.md) first: this flow reuses the tick, the account keys of the usage history and the
Session limits guard.

```
work queue (tick)                                    main (apply)
files.statuses, files.events     \                   observeSpend (Usage/AppModel+Spend.swift)
workCodexConversations            -> spendSources ->   SpendInputBuilder.build -> [SpendAccountInput], [BurnAccountInput]
workCodexRolloutTimes            /   TickResult.spend   SpendRules.observe -> spendBook, events -> planStates
codexCache (CodexUsageReading)                          SpendRules.planState per account          (Now card, menu bar)
                                                        notices: credits:<account>:<window start>
                                                        SpendStore.save (changed, at most once a minute, and on quit)
                                                        BurnRules.observe -> burnBook (memory), flags -> burnFlags (rows)
                                                        notices: burn:<pid>:<start> (red only)
evaluateSessionLimits (pauseBeforeCredits) -> SessionLimitRules.evaluate -> guard files   (the existing guard)
```

## 1. What the work queue copies (every tick)

`AppModel.tick` sets `TickResult.spend = spendSources(...)` (`Usage/AppModel+Spend.swift`):

- every Claude Code status snapshot (`files.statuses`): each conversation's `cost.total_cost_usd`, its time, and a
  gateway's `rate_limits.spend_limit`;
- only the hook events that are stop signs (`SpendInputs.stopSignal(for:)`: a `StopFailure` classified as a limit, the
  spend limit or billing, or a `quota_auto_resume_*` notification);
- each live Codex conversation that surely belongs to its session (`workCodexConversations`, set by
  `AppModel+Codex.codexTurnVerdicts`, now with the cumulative `usage` for the burn weight) and the rollout's last change
  (`workCodexRolloutTimes`), its `CODEX_HOME`, and whether it was started with `codex resume` (then its process start says
  nothing about its totals);
- the Codex folder Keel reads the limits of this tick.

## 2. Inputs per account (main)

`SpendInputBuilder.build` (pure, `Usage/SpendInputBuilder.swift`). One account is one login, keyed like the usage history
(`UsageHistoryRules.accountKey`, with `usageSharedFolders()`), so the Now card finds its verdict by its `usageKey`.

- **Claude.** The newest `ProfileLimits` of the account's folders (windows and `asOf`); a gateway profile with no window
  uses `ClaudeStatusParser.spendLimits(from:)`. Conversations: `SpendInputs.claudeSessions` (every status file of the
  folders, newest cost each; a live session's process start so a conversation begun after the limit counts from 0).
  Stops: `SpendInputs.claudeStops`. Burn: the live sessions of the folders (weight = amount = cost, at = the status
  file's time); with no windows but a reply that cost something, burn without plan limits.
- **Codex.** The `CodexUsageReading` of the folder read (default `codex` bucket only): windows, `credits`,
  `creditsAsOf`, `rate_limit_reached_type`. Conversations: thread id, blended tokens, the rollout's time. Burn weight:
  `CodexTokenUsage.weight`. The folder read with no rate limits at all while its conversations count tokens: burn without
  plan limits.

## 3. Credits (main)

`SpendRules.observe(book:inputs:now:)` keeps the episode per account (a window at 100% whose reset is ahead), the
baselines, the running sums and the Codex credits, and returns events (at most one `creditsStarted` and one `blocked` per
account and episode). `SpendRules.planState(_:input:pauseLine:now:)` gives the verdict; the pause line is the lower
Session limits level while that feature is on (`spendPauseLine`).

- `planStates` (published, by account key) -> the Now card's plan line (`NowViewModel.planLine`: amber near a limit and on
  credits with a card symbol, red when stopped; left out while Keel itself paused the account, whose pause note says it),
  and the menu bar: `.warning` while any account is on credits, a tooltip line per such account
  (`SpendWords.tooltipLine`).
- Events -> with `Config.notifyCredits`: `SpendText.creditsNotice` / `SpendText.blockedNotice`, id
  `credits:<account key>:<episode start, unix seconds>` (a stop of the same window replaces the credits banner). A stop of
  an account that Keel paused this tick is not announced (the pause's own notification says it). Click: the Now tab.
- Saved: `spendState.v1` (`SpendStore`) when `observation.changed`, at most once a minute, and on quit
  (`shutdownSpend`). Loaded once in `init` (`loadSpend`).

## 4. Token burn (main)

`BurnRules.observe(book:inputs:settings:now:)` with `BurnSettings(config:)` (the two "Fast use without plan limits"
numbers). `burnBook` is memory only. `flags` (by conversation id) -> `burnFlags` -> the session row's extra line
(`BurnText.rowLine`; a stuck subagent's line wins the slot) and its tone (`SpendWords.burnTone`). `.runningOutSoon`
events -> with `Config.notifyTokenBurn`: `BurnText.notice`, named as the row names the session, id `burn:<pid>:<start>`
(time-sensitive; once per session and 5-hour window, kept by the rules). Click: that session's terminal, like `needs:`.

## 5. Pause agents instead of using credits

`Config.pauseBeforeCredits` (Settings > Pause agents, off by default) goes into the existing guard:
`evaluateSessionLimits` runs while near-limit pausing OR this switch is on, and passes `pauseBeforeCredits` to
`SessionLimitRules.evaluate`. There a window at 100% or more (not rounded, reset ahead) trips at the line
`creditsThreshold` (100) whatever the pause level; budgets stay with the near-limit feature. Because 100 is above every
pause level, a Resume at 90% does not cover it (`WindowResume.threshold`), and a Resume at 100% lets the account carry on
with credits until the window resets. The sentence is `SessionLimitText.creditsReason` ("... the 5-hour limit is used up,
so agents would start using credits. Resume in Keel to keep going on credits, or wait until 4:10 pm."), and the notify key
ends in `|credits`, so this stop is announced even after a near-limit pause of the same window. Everything else is the
ordinary limit pause: the guard file, expiry, Resume, the notification and the card's Paused state. `guardWanted` includes
the switch, so the hooks stay in the files while it is on; turning it on from nothing asks first (the confirm card lists the
files), and turning everything off takes them out.

## Where to change things

| Change | File |
| --- | --- |
| Which numbers make an input | `Sources/Keel/Usage/SpendInputBuilder.swift` |
| The rules (episode, on credits, stops, near line) | `Sources/KeelCore/Usage/SpendRules.swift` |
| The burn rules | `Sources/KeelCore/Usage/BurnRules.swift` |
| The words | `SpendText.swift`, `BurnText.swift` (KeelCore), `SpendWords` (app) |
| The card line, the row line | `Sources/Keel/Now/NowViewModel.swift`, `NowView.swift` |
| The pause before credits | `Sources/KeelCore/SessionLimits/SessionLimitRules.swift`, `Sources/Keel/SessionLimits/AppModel+SessionLimits.swift` |

Checks that need a real Mac: [MANUAL_TESTS.md](../MANUAL_TESTS.md#usage-credits-and-sessions-using-tokens-fast).
