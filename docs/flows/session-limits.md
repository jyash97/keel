# Flow: Session limits (Pause agents near a limit)

On screen: Settings > Limits > "Pause agents near a limit", and the "Paused by Keel" block on the Now tab. In code: session limits, the guard.

```
 turn on  Settings > Limits switch -> AppModel.requestSessionLimits(on: true)
            -> confirm card: the guard script, each connected Claude profile's settings.json,
               each Codex folder's hooks.json, the .keel-backup copies, /hooks trust, KEEL_GUARD_OFF=1
            -> turnOnSessionLimits: Config.sessionLimits.enabled = true, then on actionQueue
               reconcileGuards: ClaudeIntegration.addGuard (PreToolUse + UserPromptSubmit, backup once),
               CodexHooksFile.addGuard (hooks.json), the script itself (KeelScripts.guardScript), and
               removal from folders added earlier that are gone (guardInstalled); then refreshGuardStatus
               tells the work queue which folders really have the guard (workGuarded)
 tick     workQueue: Claude status snapshots (limits + cost.total_cost_usd) and Codex rollout reads
            (rate_limits + token_count total_token_usage) -> AgentSession.conversationId / conversationAmount
          -> makeLimitInputs (connected, guarded folders only) -> SessionLimitRules.pruned + evaluate
          -> [LimitPause]  -> GuardFiles.sync: one file per pause under guard/, atomic, 0600,
             rewritten only when GuardFileRules.needsWrite (less than 5 min left), removed when gone
              |
              v  main (TickResult.limitPauses -> AppModel.apply -> applySessionLimits)
          limitPauses -> Now tab "Paused by Keel" block, "Paused by Keel" note on session rows,
          one notification per new notifyKey (limitNotified, saved)
 agent    Claude Code / Codex run  keel-guard.sh <claude|codex> <PreToolUse|UserPromptSubmit>
          reads guard/claude-<key>, guard/codex-<key> or guard/session-<id>; live file -> stop JSON,
          else nothing. (read only, no network, KEEL_GUARD_OFF=1 skips it)
 accounts apply -> maintainGuards: when the connected profiles or Codex folders change, reconcileGuards again
 resume   Now tab Resume -> NowViewModel.resumePause -> AppModel.resumeLimitPause(id:)
            -> main: card removed at once;  workQueue: ResumeState.resuming (saved), evaluate again from
               the last inputs, GuardFiles.sync (the file is deleted), result back to main
 turn off Settings switch -> enabled = false, limitPauses = [], GuardFiles.removeEverything,
            ClaudeIntegration.removeGuard / CodexHooksFile.removeGuard (guard entries only)
 launch / quit  GuardFiles.removeAll (async at start, workQueue.sync in shutdown)
```

The same guard hook also carries the memory pause: [memory-pause.md](memory-pause.md). A limit pause always wins over it.

Pauses lapse by themselves: every guard file has an expiry (the window's reset or 10 minutes, whichever
is sooner), so a crashed Keel cannot leave an agent stopped. Decisions in [DECISIONS.md](../DECISIONS.md),
"Session limits (v0.7.0)". See `Sources/KeelCore/SessionLimits/README.md` and
`Sources/Keel/SessionLimits/README.md`.
