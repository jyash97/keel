// AppModel+Details.swift
// Layer: Features. The extra facts that make a session recognisable: the name in its terminal tab
// and the git branch of its folder (the model name comes from the status line, see SessionAssembler).
//
// When it runs:
//   - Only while the panel is open. When the panel closes, the titles are dropped from memory and
//     nothing is read until it opens again.
//   - The branch comes from `.git/HEAD` (GitBranchReader, cached for 30 s, no git process).
//   - The tab title comes from Terminal or iTerm2, for sessions hosted there, at most every 15 s, with
//     one AppleScript per app. The read is silent: it needs an Automation permission that a Jump or
//     "Open terminal" already obtained (the platform layer refuses to ask otherwise), so this
//     background refresh can never bring up the macOS permission prompt. A host that did not answer
//     is left alone for 60 s, and the titles it gave before stay on the rows meanwhile.
//
// Privacy: a title can hold anything the user or the agent typed into it. It is cleaned
// (TerminalTitleRules), kept in memory for the panel and shown there. It is not saved, not logged and
// never put in a notification.
//
// Threading: everything here runs on the work queue except the final `sessionDetails` assignment,
// which is made on the main thread.
import Foundation
import KeelCore

extension AppModel {

    /// How often the tab titles are asked for while the panel is open.
    static let titleRefreshSeconds: TimeInterval = 15
    /// After a host did not answer, it is not asked again for this long.
    static let titleBackoffSeconds: TimeInterval = 60
    /// The hosts whose tabs can be asked for their titles.
    static let titleHosts: Set<String> = ["Terminal", "iTerm2"]

    // MARK: - Panel open and close (main thread)

    func detailsPanelOpened() {
        workQueue.async { [weak self] in
            guard let self = self else { return }
            self.detailsWatching = true
            self.lastTitleRead = Date.distantPast
            self.titleBackoffUntil = [:]
        }
    }

    func detailsPanelClosed() {
        workQueue.async { [weak self] in
            guard let self = self else { return }
            self.detailsWatching = false
            self.tabTitles = [:]
            self.sessionTtys = [:]
            self.lastTitleRead = Date.distantPast
            self.titleBackoffUntil = [:]
        }
        if !sessionDetails.isEmpty { sessionDetails = [:] }
    }

    // MARK: - Each tick (work queue)

    func updateSessionDetails(sessions: [AgentSession], now: Date) {
        dispatchPrecondition(condition: .onQueue(workQueue))
        detailSessions = sessions
        guard detailsWatching else { return }

        // Forget sessions that are gone, so these maps never outgrow the live sessions.
        let live = Set(sessions.map { $0.sessionKey })
        tabTitles = tabTitles.filter { live.contains($0.key) }
        sessionTtys = sessionTtys.filter { live.contains($0.key) }
        gitBranches.prune(keeping: Set(sessions.compactMap { $0.cwd }))

        if !titleReadInFlight, now.timeIntervalSince(lastTitleRead) >= AppModel.titleRefreshSeconds {
            startTitleRead(sessions: sessions, now: now)
        }
        publishDetails(now: now)
    }

    /// Starts one read of the tab titles for the sessions hosted in Terminal or iTerm2. A host that
    /// failed lately (not answered, timed out) is left alone for `titleBackoffSeconds`.
    private func startTitleRead(sessions: [AgentSession], now: Date) {
        var hosts = Set<String>()
        for session in sessions {
            guard let host = session.host, AppModel.titleHosts.contains(host) else { continue }
            let key = session.sessionKey
            if sessionTtys[key] == nil, let tty = TerminalLocator.tty(pid: session.pid) {
                sessionTtys[key] = tty
            }
            if let until = titleBackoffUntil[host], until > now { continue }
            hosts.insert(host)
        }
        lastTitleRead = now
        if hosts.isEmpty { return }
        titleReadInFlight = true
        readTitles(hosts: hosts.sorted(), collected: [:], answered: [])
    }

    /// Asks the hosts one after the other (at most two), then hands over everything that came back
    /// and the hosts that answered.
    private func readTitles(hosts: [String], collected: [String: TerminalTab], answered: Set<String>) {
        guard let host = hosts.first else {
            finishTitleRead(collected, answered: answered)
            return
        }
        let rest = Array(hosts.dropFirst())
        platform.terminalTabTitles(host: host) { [weak self] map in
            // The platform answers on a background queue; continue on the work queue.
            self?.workQueue.async {
                guard let self = self else { return }
                var all = collected
                var done = answered
                if let map = map {
                    done.insert(host)
                    for (tty, tab) in map where all[tty] == nil { all[tty] = tab }
                } else {
                    self.titleBackoffUntil[host] = Date().addingTimeInterval(AppModel.titleBackoffSeconds)
                }
                self.readTitles(hosts: rest, collected: all, answered: done)
            }
        }
    }

    /// Replaces the titles of the sessions whose host answered; the others keep what they had, so
    /// one failed read does not make the first line of a row flip back to the folder name.
    private func finishTitleRead(_ byTty: [String: TerminalTab], answered: Set<String>) {
        titleReadInFlight = false
        guard detailsWatching else { return }   // the panel closed while the read ran: drop the result
        var next: [String: String] = [:]
        // Keel's own tab titles start with the account ("Personal · fix-login"): the row shows it already.
        let labels = workConfig.accountInTabTitles ? TabTitleRules.labels(of: workConfig.accounts) : []
        for session in detailSessions {
            let key = session.sessionKey
            guard let host = session.host, answered.contains(host) else {
                if let before = tabTitles[key] { next[key] = before }
                continue
            }
            guard let tty = sessionTtys[key], let tab = byTty[tty] else { continue }
            if let name = TerminalTitleRules.clean(tab.title, cwd: session.cwd, home: paths.home, profile: tab.profile,
                                                   accountLabels: labels) {
                next[key] = name
            }
        }
        tabTitles = next
        publishDetails(now: Date())
    }

    /// Builds the per-session details from what is known now and hands them to the main thread.
    private func publishDetails(now: Date) {
        var details: [String: SessionDetails] = [:]
        for session in detailSessions {
            let key = session.sessionKey
            let branch = session.cwd.flatMap { gitBranches.branch(forCwd: $0, now: now) }
            let value = SessionDetails(title: tabTitles[key], branch: branch)
            if !value.isEmpty { details[key] = value }
        }
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            // The panel may have closed since: then there is nothing to show, and nothing to keep.
            let shown = self.panelOpen ? details : [:]
            if self.sessionDetails != shown { self.sessionDetails = shown }
        }
    }
}
