# Flow: Agent Awake and lid-closed mode

On screen: the Agent Awake switch and line in the panel footer, the "Your Mac slept" card on the Now tab, Settings >
Mac (battery floor, "Keep running with the lid closed", "Longest run"). In code: `AwakeRules`, `AgentAwakeController`,
`AppModel+Awake`, and for the lid `LidModeRules`, `LidModeCommand`, `AppModel+LidMode`. Whether a lid-closed run held
is the [lid check](lid-check.md).

```
 footer switch -> PanelViewModel.setAwake -> AppModel.setAwake(on)          (main)
 AppModel.apply, every tick (main): lastPower = r.power; lastAgentWork = now when a session works
        |
        v
 refreshAwake(now)
   AwakeRules.decide(enabled, lastAgentWork, onAC, battery, floor, thermal, enabledAt, maxHours, clamshell)
     hold          -> AgentAwakeController.hold()     IOKit "PreventUserIdleSystemSleep" (idle sleep only)
     not hold      -> release()                        (no agent work for 10 min, battery at the floor, heat ...)
     autoDisable   -> switch off after 4 h (or "Longest run" with lid-closed mode on), the line stays as a note
     safetyReason  -> "awake-paused" notification, once
   awake = decision (@Published, only when changed) -> AwakeFooter
   refreshLidMode(now)                                 (a no-op while the lid setting is off)

 sleep and wake (PlatformServices, NSWorkspace observers -> main)
   macWillSleep: remember { Agent Awake on?, the oldest working session }        (memory only)
   macDidWake:   AwakeRules.sleepInterruptedWork -> sleepNotice (Now card) + "awake-slept" notification,
                 unless a failed lid check explains this sleep

 lid-closed mode (opt-in; the first turn-on shows a confirm card)
   refreshLidMode: LidModeRules.engage(inputs) == .engage  (Agent Awake holding, an agent working, power or battery
                   above the floor, not hot)
     -> startLidMode: request file, LidModeCommand.build (one constant root script, validated numbers),
        config.lidRunOpen = true, PlatformActions.runAdminShell -> PrivilegedRunner (macOS password prompt, once)
     -> active: the root watchdog keeps `pmset disablesleep 1` and restores sleep by itself (deadline, request file
        gone, Keel gone, battery floor, heat, 8 h); a startup plist restores it after a crash
     LidModeRules.stop(inputs) -> stopLidMode: request file removed -> restoring until `pmset -g` (lidQueue) says
        SleepDisabled 0
   launch, and every 60 s with the panel open: sleep off with no live watchdog -> LidLeftoverCard
        ("Restore normal sleep" runs only LidModeCommand.restoreCommand)
   quit: lidShutdown removes the request file; the watchdog restores sleep
```

Agent Awake never changes a system setting: closing the lid still sleeps the Mac, unless the Mac is in clamshell mode
(power, an external display, a keyboard or mouse) or lid-closed mode runs. All of this is main-thread state; only the
`pmset` reads run on `lidQueue`, and a generation counter turns a late answer from an older run into a no-op.

More: [Awake (engine)](../../Sources/KeelCore/Awake/README.md), [Awake (app)](../../Sources/Keel/Awake/README.md),
[SECURITY.md](../SECURITY.md) (the root command), [KNOWN_LIMITS.md](../KNOWN_LIMITS.md).
