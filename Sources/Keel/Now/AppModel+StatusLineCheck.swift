// AppModel+StatusLineCheck.swift
// Layer: Features (glue for the Now tab's account cards). Is Keel's status line running where Claude Code runs? Keel
// reads limits from it, so without it a card would wait for ever. The rules are `StatusLineCheck` (KeelCore,
// Sessions/StatusLineCheck.swift); this file feeds them what the tick already has and reads the few small files they
// need, on the work queue.
//
// Tick     tick -> checkStatusLine (work queue: silent sessions from this tick's sessions, events and status files;
//          the settings.json of folders that are not connected, every 30 s; Keel's script and a silent session's
//          project settings files only while a session is silent) -> TickResult.statusLineProblems
//          apply -> `statusLineProblems` (main), keyed by `ProfileDiscovery.matchKey` of the Claude folder
// Card     NowViewModel asks `statusLineProblem(forClaudeDir:)`; "Turn on again" calls `turnOnStatusLineAgain`.
//
// Reads, never writes. A project's settings file is read only for a session that ran hooks but never the status line,
// and only its `statusLine` key is looked at (docs/PRIVACY.md).
import Foundation
import KeelCore

/// What the check remembers from one tick to the next (work queue only; kept in AppModel's tick memory).
struct StatusLineCheckMemory {
    /// Session key -> the earliest reply Keel saw in it while no status file had come (`StatusLineCheck.silentSessions`).
    var clocks: [String: Date] = [:]
    /// Folders (match keys) that showed limits during this run: "no limits" is never said for them.
    var hadLimits = Set<String>()
    /// The folders that are not connected and lost Keel's status line, with when that was last read and for which
    /// folders (read again every 30 s, or at once when that list changes).
    var lost: [String: StatusLineProblem] = [:]
    var lostReadAt = Date.distantPast
    var lostReadFor: [String] = []
}

extension AppModel {

    /// Work queue (called from the tick). One problem per Claude folder that has one, keyed by its match key.
    func checkStatusLine(sessions: [AgentSession], statuses: [StatusSnapshot], events: [SessionEvent],
                         profiles: [ClaudeProfile], now: Date,
                         memory: inout StatusLineCheckMemory) -> [String: StatusLineProblem] {
        dispatchPrecondition(condition: .onQueue(workQueue))
        let defaultDir = paths.defaultClaudeDir
        let found = StatusLineCheck.silentSessions(sessions: sessions, events: events, statuses: statuses,
                                                   defaultConfigDir: defaultDir, clocks: memory.clocks, now: now)
        memory.clocks = found.clocks
        for status in statuses where status.fiveHour != nil || status.weekly != nil || status.spendLimit != nil {
            memory.hadLimits.insert(StatusLineCheck.profileKey(status.configDir, defaultConfigDir: defaultDir))
        }

        // A folder that is not connected: did it lose Keel's status line (Keel's hooks are still there)?
        let notConnected = profiles.filter { !$0.isConnected }.map { ProfileDiscovery.matchKey($0.dir) }.sorted()
        if now.timeIntervalSince(memory.lostReadAt) >= 30 || notConnected != memory.lostReadFor {
            var lost: [String: StatusLineProblem] = [:]
            for profile in profiles where !profile.isConnected {
                if let problem = StatusLineFiles.lostFromSettings(profileDir: profile.dir) {
                    lost[ProfileDiscovery.matchKey(profile.dir)] = problem
                }
            }
            memory.lost = lost
            memory.lostReadAt = now
            memory.lostReadFor = notConnected
        }

        let scriptReady = found.silent.isEmpty ? true : StatusLineFiles.scriptReady(binDir: paths.binDir)
        let home = paths.home
        var problems: [String: StatusLineProblem] = [:]
        for profile in profiles {
            let key = ProfileDiscovery.matchKey(profile.dir)
            if problems[key] != nil { continue }
            let silent = found.silent.filter { $0.profileKey == key }
            let noLimits = profile.isConnected && silent.isEmpty
                && StatusLineCheck.sendsNoLimits(statuses: statuses, profileKey: key, defaultConfigDir: defaultDir,
                                                 everHadLimits: memory.hadLimits.contains(key))
            let problem = StatusLineCheck.problem(
                connected: profile.isConnected, lost: memory.lost[key], silent: silent, scriptReady: scriptReady,
                projectFile: { session in session.cwd.flatMap { StatusLineFiles.projectOverride(cwd: $0, home: home) } },
                sendsNoLimits: noLimits)
            if let problem = problem { problems[key] = problem }
        }
        return problems
    }

    /// Main thread. The problem of one Claude folder, nil when its status line is fine (or Keel cannot tell).
    func statusLineProblem(forClaudeDir dir: String) -> StatusLineProblem? {
        statusLineProblems[ProfileDiscovery.matchKey(dir)]
    }

    /// Main thread. "Turn on again" on a card: the usual connect path. A folder that lost Keel's status line is not
    /// connected, so this is the same confirm card as the account's switch (Keel's backup first, then its smallest
    /// edit). A connected folder whose script is missing gets Keel's scripts written back; its settings.json already
    /// has Keel's entries and is left as it is.
    func turnOnStatusLineAgain(claudeDir dir: String) {
        let key = ProfileDiscovery.matchKey(dir)
        guard let profile = profiles.first(where: { ProfileDiscovery.matchKey($0.dir) == key }) else { return }
        if profile.isConnected {
            guard statusLineProblem(forClaudeDir: dir) == .scriptMissing else { return }
            connectProfile(profile)
        } else {
            requestToggleClaudeConnection(profile: profile)
        }
    }
}
