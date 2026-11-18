# Flow: Session limits (Pause agents near a limit)

On screen: Settings > Pause agents, and each account card on the Now tab (pause level, budget, Paused and Resume). In code: session limits, the guard.

```
 turn on  Settings > Pause agents > Near a limit -> AppModel.requestSessionLimits(on: true)
          (or, from the Now tab, the first pause level / budget chosen while it is off:
           AppModel.setPauseAt / setChatBudget -> requestSessionLimits(on: true, applying:), the same card;
           once accepted only the chosen trigger is on)
            -> confirm card: the guard script, each connected Claude profile's settings.json,
               each Codex folder's hooks.json, the .keel-backup copies, /hooks trust, KEEL_GUARD_OFF=1
            -> turnOnSessionLimits: Config.sessionLimits.enabled = true, then on actionQueue
               reconcileGuards: ClaudeIntegration.addGuard (PreToolUse + UserPromptSubmit, backup once),
               CodexHooksFile.addGuard (hooks.json), the script itself (KeelScripts.guardScript), and
               removal from folders added earlier that are gone (guardInstalled); then refreshGuardStatus
               tells the work queue which folders really have the guard (workGuarded; a change asks for a
               tick at once, so an account already over its line is paused without waiting for the timer)
 tick     workQueue: Claude status snapshots (limits + cost.total_cost_usd) and Codex rollout reads
            (rate_limits + token_count total_token_usage) -> AgentSession.conversationId / conversationAmount
          -> makeLimitInputs (connected, guarded folders only) -> SessionLimitRules.pruned + evaluate
          -> [LimitPause]  -> GuardFiles.sync: one file per pause under guard/, atomic, 0600,
             rewritten only when GuardFileRules.needsWrite (less than 5 min left), removed when gone
              |
              v  main (TickResult.limitPauses -> AppModel.apply -> applySessionLimits)
          limitPauses -> Now tab: "Paused" pill + Resume on the account card (target = the account's folder), on a
          session row (target = its conversation, a budget pause); the card's meter says "back at 2:00 pm";
          one notification per new notifyKey (limitNotified, saved)
 agent    Claude Code / Codex run  keel-guard.sh <claude|codex> <PreToolUse|UserPromptSubmit>
          reads guard/claude-<key>, guard/codex-<key> or guard/session-<id>; live file -> stop JSON,
          else nothing. (read only, no network, KEEL_GUARD_OFF=1 skips it)
 accounts apply -> maintainGuards: when the connected profiles or Codex folders change, reconcileGuards again
 choose   Now tab "Pause at ..." / "Budget ... a chat" menus -> NowViewModel.choosePauseAt / chooseBudget
            -> AppModel.setPauseAt(percent?) / setChatBudget(provider, amount?): global settings (all accounts), at once
               while the feature is on; "Don't pause" / "Off" with nothing else left turns the feature off
 resume   Now tab Resume (account card or session row) -> NowViewModel.resumePause -> AppModel.resumeLimitPause(id:)
            -> main: card removed at once;  workQueue: ResumeState.resuming (saved, with the line it was
               resumed at), evaluate again from the last inputs, GuardFiles.sync (the file is deleted), result
               back to main. A HIGHER line chosen later pauses the same window again when reached.
 turn off Settings switch -> enabled = false, limitPauses = [], GuardFiles.removeEverything,
            ClaudeIntegration.removeGuard / CodexHooksFile.removeGuard (guard entries only)
 launch / quit  GuardFiles.removeAll (async at start, workQueue.sync in shutdown)
```

Starting a session while the account is already over the line (say 91% with the line at 90%):

```
 Keel knows the numbers   (an earlier session's status line, kept per profile even after 24 h; Codex's
 (the usual case)          newest rollout with rate_limits) -> the account's pause and guard/claude-<key>
                           exist before the session starts -> its FIRST prompt is blocked by UserPromptSubmit
                           ("Keel paused Claude Code: the 5-hour limit is at 91%. Resume in Keel or wait until
                           4:10 pm, then send a message to continue."), and so is its first tool call.
                           The card: "Paused" + Resume, "Paused at 91% of the 5-hour limit, back at 4:10 pm.
                           New sessions wait too; ..." and the meter "back at 4:10 pm".
 Keel does not know yet   (fresh install, nothing read yet) -> no file: the first prompt runs. Claude Code's
                           status line brings the numbers with its first reply; the next tick (15 s, 2 s with
                           the panel open; Codex limits are read at most once a minute) writes the file and the
                           NEXT tool call or prompt is stopped. A few steps can run meanwhile.
 Raise the line / Resume  the next tick (at once: refreshSoon) / the Resume path deletes the file; the next
                           prompt or tool call runs.
 The window resets        the file's expiry IS the reset time, so the script allows from that second; Keel
                           drops the pause at its next tick. Keel not running: every file lapses within 10 min.
 Several accounts         one file per folder (claude-<key>, codex-<key>): account A's pause never stops B.
```

The same guard hook also carries the memory pause: [memory-pause.md](memory-pause.md). A limit pause always wins over it.

Pauses lapse by themselves: every guard file has an expiry (the window's reset or 10 minutes, whichever
is sooner), so a crashed Keel cannot leave an agent stopped. Decisions in [DECISIONS.md](../DECISIONS.md),
"Session limits (v0.7.0)". See `Sources/KeelCore/SessionLimits/README.md` and
`Sources/Keel/SessionLimits/README.md`.

"Pause agents instead of using credits" (`Config.pauseBeforeCredits`) uses this same path: `evaluateSessionLimits` also runs
while only that switch is on, and `SessionLimitRules.evaluate(..., pauseBeforeCredits:)` pauses an account whose window is at
100% (`creditsThreshold`). See [credits-and-burn.md](credits-and-burn.md#5-pause-agents-instead-of-using-credits).
