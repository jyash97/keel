// AppModel+Notifications.swift
// Layer: Features. The notifications the tick decides on: "needs you" (once per event), "finished"
// (once per turn), the batched "idle for a while" notice (saved so a relaunch does not repeat it),
// memory leaks, and the actions the notifications open (Review leftovers, Review idle, Review memory).
// The state they keep (`announcedNeeds`, `idleNotified`, ...) is declared in AppModel.swift.
import Foundation
import KeelCore

extension AppModel {

    func sendNotifications(for r: TickResult) {
        // "Needs you" comes from a hook event (Claude Code) or from the rollout log (Codex). Each
        // event has its own name (AgentNoticeRules.needsYouKey), so a session is announced once per
        // event: a second prompt later is a new event and notifies again, while a session that
        // just keeps waiting stays quiet. Nothing here can mute a later event for good: `announcedNeeds`
        // holds only the last event key of each live session, and every map below forgets a session once it
        // is gone.
        var liveKeys = Set<String>()
        for session in r.sessions {
            let key = SessionActivity.key(pid: session.pid, startSec: session.startSec)
            liveKeys.insert(key)

            // Keel is asking about this session already ("Answer permission prompts in Keel"): one banner is
            // enough. Never for a question the agent asks: Keel does not show those as a request.
            let asking = AskRules.suppressesNeedsYou(sessionPid: session.pid, settingOn: config.answerPromptsInKeel,
                                                     pending: askRequests, isQuestion: session.asksQuestion)
            if AgentNoticeRules.shouldAnnounceNeedsYou(session, lastAnnouncedKey: announcedNeeds[key]),
               let eventKey = AgentNoticeRules.needsYouKey(session) {
                announcedNeeds[key] = eventKey
                if asking {
                    // Held, not dropped: if Keel's request runs out unanswered while this prompt still waits,
                    // the banner goes out then (below).
                    askRuntime.heldNeeds[key] = eventKey
                    askRuntime.released.remove(session.pid)
                } else {
                    askRuntime.heldNeeds[key] = nil
                    sendNeedsYou(session)
                }
            } else if let held = askRuntime.heldNeeds[key] {
                let current = AgentNoticeRules.needsYouKey(session)
                // With "Answer permission prompts in Keel" switched off, Keel's request and its banner are gone and
                // the prompt waits in the terminal: a banner still held for it goes out now.
                let released = askRuntime.released.contains(session.pid) || !config.answerPromptsInKeel
                if AskRules.sendsHeldNeedsYou(heldKey: held, currentKey: current,
                                              released: released,
                                              stillAsking: asking) {
                    askRuntime.heldNeeds[key] = nil
                    askRuntime.released.remove(session.pid)
                    sendNeedsYou(session)
                } else if current != held {
                    askRuntime.heldNeeds[key] = nil       // that prompt is over
                }
            }

            // "Tell me when an agent finishes" (off by default): once per turn, and at most once
            // every 2 minutes per session. The turn token is recorded on EVERY refresh, announced or
            // not: a turn that is new is announced once, and one that the 2-minute gap swallowed is
            // not announced later.
            if AgentNoticeRules.shouldAnnounceFinished(session, previous: lastStatus[key],
                                                       lastToken: finishedTokens[key],
                                                       lastNotified: finishedAt[key],
                                                       enabled: config.notifyFinished, now: r.now) {
                finishedAt[key] = r.now
                platform.notify(id: "finished:\(session.pid):\(session.startSec)",
                                title: AgentNoticeRules.finishedTitle(session),
                                body: AgentNoticeRules.finishedBody, cooldown: 0)
            }
            if let token = session.finishedToken { finishedTokens[key] = token }
            lastStatus[key] = session.status
        }
        // Forget sessions that are gone, so the maps never outgrow the number of live sessions.
        announcedNeeds = announcedNeeds.filter { liveKeys.contains($0.key) }
        lastStatus = lastStatus.filter { liveKeys.contains($0.key) }
        finishedTokens = finishedTokens.filter { liveKeys.contains($0.key) }
        finishedAt = finishedAt.filter { liveKeys.contains($0.key) }
        askRuntime.heldNeeds = askRuntime.heldNeeds.filter { liveKeys.contains($0.key) }
        let livePids = Set(r.sessions.map { $0.pid })
        askRuntime.released = askRuntime.released.filter { livePids.contains($0) }

        // "Idle for a while": one batched notification for the things that newly crossed the
        // threshold (each item once, and at most one notification every 6 hours).
        idleNotified = IdleReportRules.prune(idleNotified, items: r.idle, now: r.now)
        if config.notifyIdle,
           let notice = IdleReportRules.notice(items: r.idle, notified: idleNotified, lastNotice: lastIdleNotice,
                                               thresholdSeconds: config.idleThresholdSeconds, now: r.now) {
            idleNotified = IdleReportRules.markNotified(idleNotified, itemIds: notice.itemIds, items: r.idle,
                                                        now: r.now)
            lastIdleNotice = r.now
            saveIdleNotices()
            platform.notifyIdle(id: "idle", title: notice.title, body: notice.body, cooldown: 0)
        }
        for alert in r.leaks {
            platform.notify(id: "leak:\(alert.pid)",
                            title: "\(alert.name) is using \(Fmt.bytes(alert.currentBytes))",
                            body: "It grew by \(Fmt.bytes(alert.growthBytes)) in \(LeakDetector.windowPhrase). \(LeakAdvice.forKind(alert.kind).sentence)",
                            cooldown: NotificationCooldown.leak)
        }
    }

    /// One "needs you" banner: "orbit needs you" over the agent's message, or for a question "Claude Code in
    /// orbit is asking you a question" over its one-line message (AgentNoticeRules). The id names the session
    /// (pid + start time), not the folder, so two sessions in one folder get separate banners. A later event of
    /// the same session is a new banner (the Notifier gives every event a fresh identifier, `NotificationIds`, so
    /// macOS cannot swap it in silently) and the earlier one leaves Notification Center. Time-sensitive with sound
    /// (`NotificationUrgency`). No cooldown: the per-event check is the limiter.
    private func sendNeedsYou(_ session: AgentSession) {
        platform.notify(id: "needs:\(session.pid):\(session.startSec)",
                        title: AgentNoticeRules.needsYouTitle(session),
                        body: AgentNoticeRules.needsYouBody(session), cooldown: 0)
    }

    /// Reads the idle notices that were already sent (see `idleNotified`). Called once, from `init`.
    func loadIdleNotices() {
        let defaults = UserDefaults.standard
        if let saved = defaults.dictionary(forKey: AppModel.idleNotifiedKey) as? [String: Double] {
            idleNotified = saved.mapValues { Date(timeIntervalSince1970: $0) }
        }
        let last = defaults.double(forKey: AppModel.lastIdleNoticeKey)
        if last > 0 { lastIdleNotice = Date(timeIntervalSince1970: last) }
    }

    /// Saves them. Called only when a notice is sent, so it is a few writes a day at most.
    func saveIdleNotices() {
        let defaults = UserDefaults.standard
        defaults.set(idleNotified.mapValues { $0.timeIntervalSince1970 }, forKey: AppModel.idleNotifiedKey)
        if let last = lastIdleNotice {
            defaults.set(last.timeIntervalSince1970, forKey: AppModel.lastIdleNoticeKey)
        }
    }

    // MARK: - Notification actions

    /// The "Review leftovers" notification action: show the Memory tab, scrolled to Leftovers.
    func reviewLeftovers() {
        showMemorySection("leftovers")
    }

    /// The "Review" action of the idle notification: the Memory tab, scrolled to Idle for a while.
    func reviewIdle() {
        showMemorySection("idle")
    }

    /// Shows the Memory tab (a memory alert was clicked).
    func reviewMemory() {
        selectedTab = .memory
        showingSettings = false
    }

    /// Shows the Memory tab and scrolls to one of its sections (the panel does the scrolling once
    /// and clears `scrollTarget`). Also used by the Memory rows on the Now tab.
    func showMemorySection(_ id: String) {
        // The Docker list sits inside the folded "What's using memory" row: open it first.
        if id == "docker" { panelUI.memoryExplorerExpanded = true }
        selectedTab = .memory
        showingSettings = false
        scrollTarget = id
    }
}
