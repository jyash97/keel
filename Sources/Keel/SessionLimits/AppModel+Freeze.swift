// AppModel+Freeze.swift
// Layer: Features. "Also freeze running commands" (Settings > Limits, under "Pause agents when memory is
// tight"): while a memory hold is active AND the polled pressure is Critical (Very tight), the commands the
// working Claude Code and Codex sessions started are frozen with SIGSTOP and continued with SIGCONT when
// memory recovers. The decisions are KeelCore's (FreezeRules picks what, FreezeSchedule says when); the
// signals, the crash-safety record and the watchdog are `ProcessFreezer`. This file connects them to the
// tick, Resume now, the Settings switch, launch and quit.
//
// What is never frozen: the agent itself (freezing a foreground terminal process triggers shell job
// control and breaks the session), MCP servers (an in-flight MCP call would hang), Keel and its scripts,
// other users' processes, apps and system programs. See FreezeRules.
//
// Crash safety: the record file (written before the first signal, read at launch) and the detached
// watchdog (`sleep; kill -CONT`) live in ProcessFreezer. A stretch lasts 90 s at most, then 30 s of rest.
//
// Threading: `workFreeze`, `freezer` and `freezeReader` are work queue only. `frozenCommandCount` is main
// thread. Signals and process scans never run on main.
import Foundation
import KeelCore

/// What one tick (a Resume now, a quit) says about frozen commands. Built on the work queue, read on main.
struct FreezeTick: Equatable {
    /// How many commands are frozen after this tick.
    var frozenCount = 0
    /// True when this tick froze the first commands of a stretch, and how many.
    var started = false
    var startedCount = 0
    /// Set when frozen commands were continued in this tick, and how long they had been frozen.
    var thawed: FreezeThawReason? = nil
    var thawedSeconds = 0
}

extension AppModel {

    // MARK: - Every tick (work queue)

    /// Decides whether commands are frozen now and freezes or continues them. Called once per tick, after the
    /// memory pause step (it reads that step's result). With nothing frozen and no hold it does nothing: no
    /// process table is read.
    func evaluateFreeze(pressure: Pressure, sessions: [AgentSession], config cfg: Config, now: Date) -> FreezeTick {
        dispatchPrecondition(condition: .onQueue(workQueue))
        if workShuttingDown { return FreezeTick() }
        // Freezing is part of the memory pause: with the pause off, or in no folder with the guard, it is idle.
        let settingOn = cfg.freezeCommandsOnMemory && cfg.pauseOnMemory != .off && !workGuarded.isEmpty
        let before = workFreeze
        let outcome = FreezeSchedule.step(state: before, settingOn: settingOn, holdActive: workMemoryPause.isPaused,
                                          critical: pressure == .critical, now: now)
        return finishFreeze(outcome, before: before, sessions: sessions, now: now)
    }

    /// Stores the new state and does what the schedule says.
    private func finishFreeze(_ outcome: FreezeOutcome, before: FreezeState, sessions: [AgentSession],
                              now: Date) -> FreezeTick {
        workFreeze = outcome.state
        var tick = FreezeTick()
        switch outcome.action {
        case .none:
            break
        case .begin, .keep:
            let had = freezer.frozenCount
            freezeNewCommands(sessions: sessions, state: outcome.state, now: now)
            if had == 0 && freezer.frozenCount > 0 {
                tick.started = true
                tick.startedCount = freezer.frozenCount
            }
        case .thaw(let reason):
            tick = thawEverything(reason: reason, before: before, now: now)
        }
        tick.frozenCount = freezer.frozenCount
        return tick
    }

    /// Freezes the commands below the working Claude Code and Codex sessions that are not frozen yet.
    private func freezeNewCommands(sessions: [AgentSession], state: FreezeState, now: Date) {
        let roots = sessions.filter { session in
            session.status == .working && (session.kind == .claudeCode || session.kind == .codex)
        }.map { ProcKey(pid: $0.pid, startSec: $0.startSec) }
        if roots.isEmpty { return }
        let procs = freezeReader.snapshot(roots: roots)
        let keys = FreezeRules.select(procs: procs, sessions: roots, myUid: getuid(), ownPid: getpid(),
                                      alreadyFrozen: freezer.frozenKeys)
        if keys.isEmpty { return }
        freezer.freeze(keys, secondsIntoStretch: FreezeSchedule.elapsedSeconds(state: state, now: now))
    }

    /// Continues everything frozen. The tick carries the reason and the duration only when something was frozen.
    private func thawEverything(reason: FreezeThawReason, before: FreezeState, now: Date) -> FreezeTick {
        var tick = FreezeTick()
        let had = freezer.frozenCount
        freezer.thawAll()
        if had > 0 {
            tick.thawed = reason
            tick.thawedSeconds = FreezeSchedule.elapsedSeconds(state: before, now: now)
        }
        tick.frozenCount = 0
        return tick
    }

    // MARK: - Resume now, launch, quit

    /// Resume now (work queue): everything frozen continues at once. The memory pause rule keeps a new hold
    /// away until memory has been fine for 30 s, so nothing is frozen again right after.
    func manualThawFreeze(now: Date) -> FreezeTick {
        dispatchPrecondition(condition: .onQueue(workQueue))
        let before = workFreeze
        let outcome = FreezeSchedule.manualThaw(state: before, now: now)
        workFreeze = outcome.state
        if case .thaw(let reason) = outcome.action {
            return thawEverything(reason: reason, before: before, now: now)
        }
        var tick = FreezeTick()
        tick.frozenCount = freezer.frozenCount
        return tick
    }

    /// Called from `start()`, before the first tick: continues whatever a Keel that crashed left frozen
    /// (every recorded pid whose start time still matches), then deletes the record.
    func startFreezeRecovery() {
        let service = freezer
        workQueue.async { _ = service.thawLeftovers() }
    }

    /// Called from `shutdown()` after `shutdownSessionLimits()` (which sets `workShuttingDown`, so no tick can
    /// freeze again): continues everything and records the end. Main thread.
    func shutdownFreeze() {
        dispatchPrecondition(condition: .onQueue(.main))
        let now = Date()
        var tick = FreezeTick()
        workQueue.sync {
            let before = self.workFreeze
            let outcome = FreezeSchedule.shutdown(state: before, now: now)
            self.workFreeze = outcome.state
            if case .thaw(let reason) = outcome.action {
                tick = self.thawEverything(reason: reason, before: before, now: now)
            }
            // Whatever the state says, nothing may stay frozen (a no-op with nothing recorded).
            self.freezer.thawAll()
        }
        applyFreeze(tick)
    }

    // MARK: - Main thread: showing and counting

    /// Called from `apply` (and after Resume now and at quit): publishes the count and sends the usage events.
    func applyFreeze(_ tick: FreezeTick) {
        dispatchPrecondition(condition: .onQueue(.main))
        // With the setting or the pause off nothing is shown, even for a tick that began before it was turned off.
        let shown = (config.freezeCommandsOnMemory && config.pauseOnMemory != .off) ? tick.frozenCount : 0
        if frozenCommandCount != shown { frozenCommandCount = shown }
        if tick.started {
            track(.commandsFrozen(count: tick.startedCount))
        }
        if let reason = tick.thawed {
            track(.commandsThawed(reason: AnalyticsRules.freezeEnd(reason),
                                  durationSeconds: TimeInterval(tick.thawedSeconds)))
        }
    }

    // MARK: - Settings: the switch

    /// Settings > Limits > "Also freeze running commands". Turning it off continues what is frozen at the
    /// next tick, which is started right away.
    func setFreezeCommands(_ on: Bool) {
        let changed = config.freezeCommandsOnMemory != on
        updateConfig { $0.freezeCommandsOnMemory = on }
        if changed { trackFeature(.freezeCommands, on: on, source: .settings) }
        refreshSoon()
    }
}
