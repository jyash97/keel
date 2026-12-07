# Flow: usage limits, early resets and the daily chart

On screen: one card per account on the Now tab (the 5-hour and weekly meters, "resets …", the daily chart), the badges
and percentages in the menu bar, "Reset early" notes and notifications. In code: `ProfileLimits`, `UsageProviders`,
`AppModel+Resets`, `AppModel+UsageHistory`. Credits and fast token use start from the same numbers:
[credits-and-burn.md](credits-and-burn.md).

```
 Claude Code (only after "Show limits and status", ClaudeIntegration.connect)
   Claude Code runs keel-statusline.sh on every status-line refresh
     -> <Keel support>/status/<session id>.json   {"t", "cfg", "pid", "gpid", "payload": the status JSON,
                                                   with rate_limits; no conversation text}
 Codex (nothing to install)
   Codex writes rate_limits into its own rollout log, <CODEX_HOME>/sessions/YYYY/MM/DD/*.jsonl
        |
        v  AppModel.tick (workQueue, every tick)
   claude.readState(now)                 only changed files are parsed; files older than 24 h deleted,
                                          except the newest one per profile that holds limits
   ClaudeStatusParser.limits(statuses)   -> [ProfileLimits], one per Claude folder
                                          (LimitMerge: two sessions of one account, the highest reading of a window)
   LimitLogin.tag                        which login the numbers belong to (hashed email, only when they could
                                          make a reset event), so a /login to another account is not a reset
   AccountRules.codexFolderToRead        the folder a running Codex uses, else the active account's
   CodexLimitsReader.readDetailed        at most once a minute, or at once when that folder changes; the last
                                          256 KB of up to 12 recent logs; unchanged files are not read again
        |  TickResult.claudeLimits, .codexLimits, .codexReading, .claudeLoginTags
        v  AppModel.apply (main)
   claudeLimits, codexLimits (@Published, only when changed)
   observeLimitResets(r)     ResetTracker / ResetDetector: early or scheduled reset?   (Usage/AppModel+Resets)
                              -> recentResets, LimitResetStore (UserDefaults, only when something changed)
                              -> "limitreset:<provider>:<folder>:<time>" notification (Config.notifyLimitReset)
   recordUsageHistory(r)     UsageHistoryRules.record -> usageHistory      (Usage/AppModel+UsageHistory)
                              -> usage-history.json on usageHistoryQueue, at most once a minute, and on quit
   observeSpend(r)           credits and fast token use (credits-and-burn.md)
   updateMenuBar             AppModel.usageProviders -> menuBarProviders (the active account's Claude + Codex) -> MenuBarState.usages, tooltip
        |
        v  panel open
   NowViewModel.accounts     usageProviders -> one AccountCardModel per account (AccountMeterModel per window,
                              resetNote from limitResetNote, plan line) -> NowView -> AccountCardView, MeterRowView
                              (NowAccountCard.swift)
   usageChartModels          -> UsageChartModel (14 UsageDayBars, pace line) -> UsageBars
```

`AppModel.usageProviders` (`Usage/UsageProviders.swift`) is the only place that orders and names accounts: the active
account first, the rest in profile order, badge letters from the stable order (`AccountRules.badgeLetters`). The menu
bar, the Now tab and the tooltip all read it, so they never disagree.

Keel learns about a reset only when Claude Code or Codex next reports numbers, so a message gives a range ("Still 72%
at 1:05 pm, 0% by 4:40 pm"), never an exact time. Without "Show limits and status" there are no Claude numbers at all: Keel
does not read Claude Code's logs to guess them.

More: [Usage (engine)](../../Sources/KeelCore/Usage/README.md), [Usage (app)](../../Sources/Keel/Usage/README.md),
[Sessions](../../Sources/KeelCore/Sessions/README.md) (the status-line script and parser).
