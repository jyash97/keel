# Flow: Quiet for a while (idle)

On screen this is "Quiet for a while" (Memory tab). In code it is "idle": `IdleReportRules`, `IdleItem`, `idleItems`.

```
 LeftoverEngine.update(...)                               (pure, value type, same call as leftovers)
   after the leftovers are decided: quiet = candidates that are NOT leftovers, not guarded, not inside an agent
   tree, whose parent is alive or that sits in a terminal tab that is still open, whose CPU time did not change
   for the idle threshold and (for a server) that had no client for it, and whose descendants are quiet too. Only kinds IdleKind knows (dev server, language
   server, build daemon, MCP server, node / Python script, headless Chrome, test runner). Nested candidates
   fold into the outer row. Each QuietProcess carries its tree's memory and up to 50 StopTargets; a
   leftover below it (and what that started) is left out of the memory and the targets, so each process
   is counted in one section only.
        │  ProcessScanner copies engine.quiet into ProcessReport.quiet
        ▼
 AppModel.tick (workQueue)
   IdleReportRules.updateQuietClocks    ── per session: since when the whole tree's CPU stayed under 1 %,
                                           seeded by the hook's idle time; gone sessions dropped
   IdleReportRules.items                ── sessions that are Idle for the threshold (the later of the CPU
                                           clock and the hook's statusSince), not in tmux / screen / zellij,
                                           memory (minus leftovers inside) >= 200 MB; plus QuietProcess >= 200 MB.
                                           Sorted by kind, name, pid. Never by size.
        │  TickResult.idle
        ▼
 AppModel.apply (main)
   idleItems (published)  ──►  MemoryViewModel+Idle (IdleSectionModel) → MemoryView "Quiet for a while"
                          ──►  NowViewModel "Memory" block (IdleReportRules.summary, Docker idle containers included)
   sendNotifications: IdleReportRules.notice → one batched notification (category KEEL_IDLE, "Review" action)
                      → AppModel.reviewIdle → opens the Memory tab scrolled to the section
```

The quiet clocks live in memory only (a relaunch starts the clocks again). The notified ids and the last notice time are saved to `UserDefaults` when a notice is sent (a few writes a day at most; the ids are `proc:<pid>:<start>` and `session:<pid>:<start>`, so no names, paths or content) and read back in `AppModel.init`, so a relaunch does not announce the same process again or break the 6 hour pause. The notified map keeps an id while it is listed and for 7 days after it was announced, so something that was busy for a minute is not announced twice, and it is cleared of older ids on every tick.
