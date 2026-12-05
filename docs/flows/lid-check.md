# Flow: the lid check (did lid-closed mode work?)

On screen this is the "Lid check" card on the Now tab, the "Last lid-closed run" line in Settings > Mac, and a
notification when it failed. In code: `LidCheckRecorder`, `LidCheckRules`, `AppModel+LidCheck`.

```
 AppModel.apply (main, every tick: 15 s panel closed, 2 s open)         PlatformServices (NSWorkspace, main)
   lidCheckTick                                                           willSleep -> macWillSleep -> lidCheckWillSleep
        |                                                                 didWake   -> macDidWake   -> lidCheckDidWake
        |    sample = lidCheckSample(now)                                        |  (a wake is noted, then the lid read)
        |      lid         ClamshellReader (IOKit AppleClamshellState; nil on a Mac without a lid)
        |      holding?    lidMode.phase + lidRuntime.lastGuardStatus (pmset -g of the run, < 90 s old)
        |      cause       LidCheckRules.notHoldingCause(phase, LidModeRules.engage, lidRuntime.note, guard)
        |      relevant    LidCheckRules.isRelevant(phase, agentWorking, awakeOn, settingOn)
        |      agents      working sessions, "Claude Code in orbit" (memory only)
        v
 LidCheckRecorder.observe(sample)  (pure)
   closed reading  -> period starts at that reading (marker .set when it is worth checking)
   open reading    -> period ends -> LidCheckRules.evaluate -> result? (nil under 30 s or nothing worth checking)
   note(willSleep / didWake) -> added to the open period
        |  Step { result, pending }
        v
 AppModel.lidCheckObserve
   pending .set / .clear  -> lidQueue: LidCheckStore.setPending   (lid-check.json, 0600, atomic)
   result                 -> lastLidCheck, lidCheckNotice  (@Published)
                          -> lidQueue: LidCheckStore.record
                          -> track(.lidCheck)           (opt-in stats: result and a duration range)
                          -> failed only: sleepNotice = nil; platform.notifySleep("lid-check", cooldown 10 min)
 NowViewModel.lidCheckCard -> NowView.noticeSection (LidCheckCard, NowRows.swift)     (Dismiss -> dismissLidCheckNotice)
 SettingsViewModel.lidCheckLine / lidCheckHint -> SettingsView.lidRows
```

Why a sleep is seen even though Keel does not run while the Mac sleeps: the willSleep reading and note are taken
just before it, and the didWake note and the lid reading just after it. A Keel that quit during the period
leaves the marker; the next launch ends the period as "inconclusive".

While a lid-closed run is active or the lid is closed, `lidCheckUpdateActivity` holds a `ProcessInfo` activity so
App Nap does not delay the timer past the 45 s hole rule. It does not keep the Mac awake.
