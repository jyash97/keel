# Flow: usage credits and sessions using tokens fast

From numbers Keel already reads (Claude Code's status line and hooks, Codex's session log) to a line on an account card,
a line on a session row, the menu bar colour and at most one notification per account window (credits) or per session
window (token burn). Nothing new is read from the network, and no transcript is opened. Read [tick.md](tick.md) and
[session-limits.md](session-limits.md) first: this flow reuses the tick, the account keys of the usage history and the
Session limits guard.

```
work queue (tick)                                    main (apply)
files.statuses, files.events     \                   observeSpend (Usage/AppModel+Spend.swift; keys: usagePartOfFolders)
workCodexConversations            -> spendSources ->   SpendInputBuilder.build -> [SpendAccountInput], [BurnAccountInput]
workCodexRolloutTimes            /   TickResult.spend   SpendRules.observe(paused:) -> spendBook, events -> planStates
codexCache (CodexUsageReading)  /                       SpendRules.planState per account          (Now card, menu bar)
.claude.json login (hasLogin)  /                        notices: credits:<account>:<window start>
                                                        SpendStore.save (at once after an event, else at most once a
                                                          minute, and on quit)
                                                        BurnRules.observe(announced:) -> burnBook (memory), flags -> burnFlags
                                                        notices: burn:<pid>:<start> (red only); burnAnnounced.v1 saved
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
- the Codex folder Keel reads the limits of this tick;
- for each Claude folder with a live session but no rate limits this tick, whether its `.claude.json` holds a Claude login
  (`AccountIdentityReader.hasLogin`: true, false when the file was read whole without one, absent when it said nothing).

The numbers themselves are merged before this step. Every Claude Code process writes the rate limits of its own last
reply, and every Codex rollout those of its own last turn, so with two sessions at work the newest file can carry older,
lower numbers. `ClaudeStatusParser.limits` therefore takes, per folder, the newest snapshot's windows and time but each
window's HIGHEST percent among the snapshots whose reset time is within `ResetDetector.margin` of it; a window that resets
more than the margin later is a newer window and wins (`LimitMerge`). `CodexLimitsReader.readDetailed` does the same with up
to 3 other rollouts written within 15 minutes of the newest one (same bucket and plan, written after the current login).

## 2. Inputs per account (main)

`SpendInputBuilder.build` (pure, `Usage/SpendInputBuilder.swift`). One account is its own Claude folder plus the folders
the person counted as part of it, keyed like the usage history (`UsageHistoryRules.accountKey`, with
`usagePartOfFolders()`), so the Now card finds its verdict by its `usageKey`. Never grouped by a guessed login.

- **Claude.** The newest `ProfileLimits` of the account's folders (windows and `asOf`); a gateway profile with no window
  uses `ClaudeStatusParser.spendLimits(from:)`. Conversations: `SpendInputs.claudeSessions` (every status file of the
  folders, newest cost each; a live session's process start so a conversation begun after the limit counts from 0).
  Stops: `SpendInputs.claudeStops`. Burn: the live sessions of the folders (weight = amount = cost, at = the status
  file's time). With no windows but a reply that cost something, burn without plan limits only on positive evidence
  (`claudeWithoutPlanLimits`): a folder's `.claude.json` has no Claude login (an API key, Bedrock, Vertex). A login there
  means a plan, even when this Claude Code sends no rate limits. When the file says nothing, only an account that never
  had windows counts (`keysWithWindows`: the usage history's accounts and every account this run saw with a window).
- **Codex.** The `CodexUsageReading` of the folder read (default `codex` bucket only): windows, `credits`,
  `creditsAsOf`, `rate_limit_reached_type`. Conversations: thread id, blended tokens, the rollout's time. Burn weight:
  `CodexTokenUsage.weight`. Burn without plan limits only when there is no reading at all (a reading kept from another
  folder or of another bucket says nothing about this one), the folder never had windows, and its conversations count
  tokens. Keel never opens auth.json, so it does not know the login mode itself.

Nothing waits for the accounts' logins: the keys come from Keel's own list (the accounts' folders and the "Part of"
links), so two accounts that seem signed in to one login keep their own credits and burn, like their usage history
(DECISIONS: "Data per account only; guesses only warn").

## 3. Credits (main)

`SpendRules.observe(book:inputs:now:paused:)` keeps the episode per account (a window at 100% whose reset is ahead; a
window with no reset time counts until its own length, 5 hours or 7 days, has passed since its numbers), the baselines,
the running sums and the Codex credits, and returns events (at most one `creditsStarted` and one `blocked` per account
and episode; outside an episode one `blocked` per reason and window, for a Codex workspace limit or used-up credits while
the windows are under 100%, or a gateway's spend limit). `SpendRules.planState(_:input:pauseLine:now:)` gives the
verdict; the pause line is the lower Session limits level while that feature is on (`spendPauseLine`).

- A fall under 100% with the same reset time (within 5 minutes) is another session's older numbers and does not end the
  episode, unless it is 10 points or more, or under 2% (`ResetDetector.fallIsRestart`). The usage history and the burn
  rules ignore such a dip the same way (a small fall in the same window is no restart and no "reset" bar).
- `paused` is the set of account keys Keel's own pauses hold this tick (`pausedAccountKeys(r.limitPauses)`). While
  paused, conversation growth only moves the baselines (an agent makes one more call after Keel's deny), a falling Codex
  balance is counted but is no sign of work, and nothing is announced or marked as announced. After a Resume at the limit,
  real growth starts the credits notice then.

- `planStates` (published, by account key) -> the Now card's plan line (`NowViewModel.planLine`: amber near a limit and on
  credits with a card symbol, red when stopped; left out while Keel itself paused the account, whose pause note says it),
  and the menu bar: `.warning` while any account is on credits, a tooltip line per such account
  (`SpendWords.tooltipLine`).
- Events -> with `Config.notifyCredits`: `SpendText.creditsNotice` / `SpendText.blockedNotice`, id
  `credits:<account key>:<episode start, unix seconds>` (a stop of the same window replaces the credits banner). An
  account that Keel paused this tick has no events (see `paused`; the pause's own notification says it). Click: the Now
  tab.
- The card line shows a Codex balance older than 10 minutes with its time ("412 left as of 2:10 pm"), and for unlimited
  credits the tokens used since the limit ("On credits · unlimited · 1.2M tokens since the limit").
- Saved: `spendState.v1` (`SpendStore`) at once when the tick announced something, otherwise when `observation.changed`
  at most once a minute, and on quit (`shutdownSpend`). Loaded once in `init` (`loadSpend`).

## 4. Token burn (main)

`BurnRules.observe(book:inputs:settings:now:)` with `BurnSettings(config:)` (the two "Fast use without plan limits"
numbers). `burnBook` is memory only. `flags` (by conversation id) -> `burnFlags` -> the session row's extra line
(`BurnText.rowLine`; a stuck subagent's line wins the slot) and its tone (`SpendWords.burnTone`). `.runningOutSoon`
events -> with `Config.notifyTokenBurn`: `BurnText.notice`, named as the row names the session, id `burn:<pid>:<start>`
(time-sensitive; once per session and 5-hour window, kept by the rules). The marks of what was announced
(`Observation.announced`: conversation id -> window end, only windows that have not ended) are saved as
`burnAnnounced.v1` (`SpendStore.saveBurnAnnounced`) when they change and passed back in each tick, so a relaunch inside the
window does not announce again. Click: that session's terminal, like `needs:`.

## 5. Pause agents instead of using credits

`Config.pauseBeforeCredits` (Settings > Pause agents, off by default) goes into the existing guard:
`evaluateSessionLimits` runs while near-limit pausing OR this switch is on, and passes `pauseBeforeCredits` to
`SessionLimitRules.evaluate`. There a window at 100% or more (not rounded, reset ahead) trips at the line
`creditsThreshold` (100) whatever the pause level; budgets stay with the near-limit feature. Because 100 is above every
pause level, a Resume at 90% does not cover it (`WindowResume.threshold`), and a Resume at 100% lets the account carry on
with credits until the window resets. The sentence is `SessionLimitText.creditsReason` ("... the 5-hour limit is used up,
so agents would start using credits. Resume in Keel to keep going on credits, or wait until 4:10 pm."), and the notify key
ends in `|credits`, so this stop is announced even after a near-limit pause of the same window. A Codex account whose
`credits` say it cannot go on (`has_credits` false and not `unlimited`) is not paused for this
(`AccountLimitInput.canContinueOnCredits`): Codex stops at the limit by itself; the near-limit pause still applies. The
card's pause note names the same window as the agent's sentence ("Paused: the 5-hour limit is used up, back at 4:10 pm").
Everything else is the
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
| The card line, the row line | `Sources/Keel/Now/NowViewModel.swift` (the models), `NowAccountCard.swift` (`PlanLineView`), `NowRows.swift` (`SessionRowView`, `LimitPauseRowView` with Resume) |
| The pause before credits | `Sources/KeelCore/SessionLimits/SessionLimitRules.swift`, `Sources/Keel/SessionLimits/AppModel+SessionLimits.swift` |

Checks that need a real Mac: [MANUAL_TESTS.md](../MANUAL_TESTS.md#usage-credits-and-sessions-using-tokens-fast).
