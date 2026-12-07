// AppModel+NotificationsDelivery.swift
// Layer: Features. How Keel's notifications go out as a whole (docs/DECISIONS.md, "Calmer notifications"); the
// rules are KeelCore's NoticeText.swift:
//   notice(id:...)          the one way a feature sends a notification. Right away (an agent waits, a pause at a
//                           limit, memory very tight, sleep left off) goes to the Notifier at once, with sound. Later
//                           waits in `NoticeRuntime.held` and goes out silently as one summary at most once an hour,
//                           never in quiet hours (10 pm to 8 am by default).
//   reconcileNotices        once per refresh: every notification whose cause ended since the last refresh is taken
//                           back (and a Later one that has not gone out yet is dropped).
//   noticeProblem           an agent needs the person and Keel could not tell them (notifications off, alert style
//                           None, never allowed): the Now tab and the menu bar say so once, with a fix button.
//   ensureEventWatch        a watcher on the hook events folder: a prompt that waits for the person refreshes at once,
//                           instead of on the next 15 s tick (a later event, such as a subagent's tool, can replace
//                           the file before that tick, and the prompt was then never seen).
// The state lives in `NoticeRuntime` (main thread, except the watcher's fields: its queue).
import Foundation
import KeelCore

/// Main-thread state of notification delivery. One per AppModel (`AppModel.noticeRuntime`).
final class NoticeRuntime {
    /// Later notices waiting for the next summary, oldest first.
    var held: [HeldNotice] = []
    /// When the last Later banner went out (one notice or a summary).
    var lastLaterSent: Date?
    /// When each Later id was last queued (its cooldown).
    var lastQueued: [String: Date] = [:]
    /// The ids in the last summary of two or more notices: it is taken back when all of them have ended.
    var summaryMembers = Set<String>()
    /// The ids that were true at the last refresh (NoticeTakeBack.live).
    var liveIds = Set<String>()
    /// Pids whose "grows fast" notice went out this run.
    var leakPids = Set<Int32>()
    /// The first refresh has run (launch-time clean-up done).
    var started = false
    /// What macOS allowed the last time the problem line looked, and when Keel last asked macOS again.
    var lastReach: NoticeReach?
    var lastStatusRead = Date.distantPast
    /// Claude folders whose question entry (PreToolUse, AskUserQuestion) could not be added at launch: folder ->
    /// the reason. Without it a question is only seen when Claude's own notification comes, about 6 s later.
    var questionHookProblems: [String: String] = [:]

    // The events folder watcher: `queue` only.
    let queue = DispatchQueue(label: "app.keel.notices", qos: .utility)
    var watcher: DispatchSourceFileSystemObject?
    var seen: [String: Date] = [:]
    /// The first look is done: files that were there before the watcher started never ask for a refresh.
    var primed = false
    var readScheduled = false
}

/// Holds an AppModel's runtime without a stored property in AppModel.swift (an extension cannot add one). The owner
/// is weak, so a new AppModel at the same address (tests) never gets an old runtime.
private final class NoticeRuntimeBox {
    weak var owner: AppModel?
    let runtime = NoticeRuntime()
}

/// The button set a notification is sent with (it picks the platform call).
enum NoticeCategory: String {
    case plain, leftovers, idle, sleep, limitPause
}

extension AppModel {

    // MARK: - The runtime

    private static var noticeBoxes: [ObjectIdentifier: NoticeRuntimeBox] = [:]

    /// Main thread.
    var noticeRuntime: NoticeRuntime {
        let key = ObjectIdentifier(self)
        if let box = AppModel.noticeBoxes[key], box.owner === self { return box.runtime }
        AppModel.noticeBoxes = AppModel.noticeBoxes.filter { $0.value.owner != nil }
        let box = NoticeRuntimeBox()
        box.owner = self
        AppModel.noticeBoxes[key] = box
        return box.runtime
    }

    // MARK: - Settings (the model behind Settings > Notifications)

    /// Saved in config.json (`Config.notices`).
    var noticeSettings: NoticeSettings { config.notices }

    /// "Later" notifications at all. Off drops the ones waiting.
    func setLaterNotices(_ on: Bool) {
        updateConfig { $0.notices.laterOn = on }
        if !on { noticeRuntime.held = [] }
    }

    /// Quiet hours on or off. Turned off, what waited goes out now.
    func setQuietHours(_ on: Bool) {
        updateConfig { $0.notices.quietHoursOn = on }
        flushLaterNotices(now: Date())
    }

    /// The quiet hours, each an hour of the day (0 to 23).
    func setQuietHours(from: Int, until: Int) {
        updateConfig {
            $0.notices.quietFrom = NoticeSettings.clampHour(from)
            $0.notices.quietUntil = NoticeSettings.clampHour(until)
        }
        flushLaterNotices(now: Date())
    }

    /// "Later notifications wait from 10 pm to 8 am." for the line under the quiet hours switch.
    var quietHoursLine: String { NoticeSchedule.quietLine(noticeSettings) }

    /// How many Later notifications wait for the next summary (for a quiet line such as "2 waiting until 8 am").
    var heldNoticeCount: Int { noticeRuntime.held.count }

    // MARK: - Sending

    /// The one way a feature sends a notification. Right away: now, with sound. Later: silent, in the next summary
    /// (at most one Later banner an hour, none in quiet hours, none at all with Later switched off). `cooldown`:
    /// the least time between two of this id (a Later one is not even queued inside it).
    func notice(id: String, title: String, body: String, category: NoticeCategory = .plain, cooldown: TimeInterval = 0) {
        let now = Date()
        if NoticeLevels.level(forId: id) == .rightAway {
            send(id: id, title: title, body: body, category: category, cooldown: cooldown)
            return
        }
        guard noticeSettings.laterOn else { return }
        let rt = noticeRuntime
        if cooldown > 0, let last = rt.lastQueued[id], now.timeIntervalSince(last) < cooldown { return }
        if rt.lastQueued.count > 200 { rt.lastQueued = rt.lastQueued.filter { now.timeIntervalSince($0.value) < 24 * 3600 } }
        rt.lastQueued[id] = now
        rt.held = NoticeDigest.adding(HeldNotice(id: id, title: title, body: body, category: category.rawValue, at: now),
                                      to: rt.held)
        flushLaterNotices(now: now)
    }

    /// Sends what waits when it is due (called by `notice` and on every refresh).
    func flushLaterNotices(now: Date) {
        let rt = noticeRuntime
        let quiet = NoticeSchedule.isQuiet(now, settings: noticeSettings)
        guard NoticeDigest.isDue(held: rt.held, lastSent: rt.lastLaterSent, now: now, quiet: quiet),
              let out = NoticeDigest.summary(rt.held) else { return }
        rt.summaryMembers = rt.held.count > 1 ? Set(rt.held.map { $0.id }) : []
        rt.held = []
        rt.lastLaterSent = now
        let category = out.category.flatMap { NoticeCategory(rawValue: $0) } ?? .plain
        send(id: out.id, title: out.title, body: out.body, category: category, cooldown: 0)
    }

    private func send(id: String, title: String, body: String, category: NoticeCategory, cooldown: TimeInterval) {
        switch category {
        case .plain: platform.notify(id: id, title: title, body: body, cooldown: cooldown)
        case .leftovers: platform.notifyLeftovers(id: id, title: title, body: body, cooldown: cooldown)
        case .idle: platform.notifyIdle(id: id, title: title, body: body, cooldown: cooldown)
        case .sleep: platform.notifySleep(id: id, title: title, body: body, cooldown: cooldown)
        case .limitPause: platform.notifyLimitPause(id: id, title: title, body: body, cooldown: cooldown)
        }
    }

    /// A notification whose cause ended at once (no need to wait for the next refresh): taken back, and dropped
    /// if it is still waiting for a summary.
    func takeBackNotice(id: String) {
        let rt = noticeRuntime
        rt.held.removeAll { $0.id == id }
        rt.liveIds.remove(id)
        platform.removeNotification(id: id)
    }

    // MARK: - Taking back (every refresh)

    /// Main thread, from `sendNotifications`. Takes back every notification whose cause ended since the last refresh,
    /// sends what waited when it is due, and keeps the problem line current.
    func reconcileNotices(_ r: TickResult) {
        let rt = noticeRuntime
        if !rt.started {
            rt.started = true
            // "Keel X is available" from before this update: it is installed now.
            platform.removeNotification(id: "update:" + AppModel.appVersion)
        }
        rt.leakPids = rt.leakPids.filter { AppModel.isProcessAlive($0) }
        let stuck = subagents.values.flatMap { $0 }.filter { $0.status.isStuck }.map { SubagentText.notificationId(for: $0) }
        let awakeOff = awake.safetyReason != nil || (!awakeEnabled && awakeAutoOffNote != nil)
        let facts = NoticeFacts(sessions: r.sessions, idleCount: r.idle.count, pressure: r.memory.pressure,
                                memoryHeld: memoryPause != nil, leakPidsAlive: rt.leakPids,
                                limitPauseIds: Set(limitPauses.map { SessionLimitNotices.notificationId(for: $0) }),
                                stuckIds: Set(stuck), awakeStillOff: awakeOff, sleepStillOff: lidLeftover)
        let current = NoticeTakeBack.live(facts)
        let ended = NoticeTakeBack.ended(previous: rt.liveIds, current: current)
        rt.liveIds = current
        if !ended.isEmpty {
            rt.held.removeAll { ended.contains($0.id) }
            for id in ended.sorted() { platform.removeNotification(id: id) }
            // A summary goes when everything in it has ended.
            if !rt.summaryMembers.isEmpty {
                rt.summaryMembers.subtract(ended)
                if rt.summaryMembers.isEmpty { platform.removeNotification(id: NoticeDigest.summaryId) }
            }
        }
        flushLaterNotices(now: r.now)
        watchNoticeReach(waiting: r.sessions.contains(where: { $0.status.isNeedsYou }) || !askRequests.isEmpty, now: r.now)
    }

    // MARK: - When Keel could not tell the person

    /// What macOS lets Keel do, from the last read (the Notifier keeps it current with every delivery).
    var noticeReach: NoticeReach? {
        platform.lastNotificationStatus.map { AppModel.reach(of: $0) }
    }

    static func reach(of status: NotificationStatus) -> NoticeReach {
        switch status {
        case .on: return .banners
        case .bannersOff: return .noBanners
        case .off: return .off
        case .notAsked: return .notAsked
        case .unavailable: return .unavailable
        }
    }

    private static let noticeProblemDismissedKey = "noticeProblemDismissed"

    /// The reach the person dismissed the problem line for ("said once"); it shows again only when the reach changes.
    var noticeProblemDismissed: NoticeReach? {
        UserDefaults.standard.string(forKey: AppModel.noticeProblemDismissedKey).flatMap { NoticeReach(rawValue: $0) }
    }

    /// The line the Now tab and the menu bar show (W2 draws it): while an agent needs the person (a session that
    /// needs you, or a permission request in Keel) and Keel's notification could not reach them. nil otherwise.
    var noticeProblem: NoticeProblem? {
        let waiting = sessions.filter { $0.status.isNeedsYou }.count + askRequests.count
        return NoticeProblems.needsYou(reach: noticeReach, waiting: waiting, dismissed: noticeProblemDismissed)
    }

    /// The line's button: System Settings > Notifications, or the macOS question.
    func fixNoticeProblem() {
        guard let problem = noticeProblem else { return }
        switch problem.fix {
        case .openSystemSettings: performNotificationStatusAction(.openSystemSettings)
        case .allow: performNotificationStatusAction(.allow)
        }
    }

    /// The line's close button: not shown again for this same reach.
    func dismissNoticeProblem() {
        guard let reach = noticeReach else { return }
        UserDefaults.standard.set(reach.rawValue, forKey: AppModel.noticeProblemDismissedKey)
        objectWillChange.send()
    }

    /// Claude folders where Keel cannot see "needs you" at all: a Claude Code session runs there and Show limits and
    /// status is off (its hooks are the only source). For a line such as "Keel can't see when Claude Code in Work
    /// needs you" with the existing Turn on button.
    /// A folder the person chose to Ignore is left out: Keel leaves it alone on purpose.
    var needsYouBlindSpots: [ClaudeProfile] {
        let running = Set(sessions.filter { $0.kind == .claudeCode }
            .map { ProfileDiscovery.matchKey($0.configDir ?? paths.defaultClaudeDir) })
        return profiles.filter {
            !$0.isConnected && running.contains(ProfileDiscovery.matchKey($0.dir)) && folderRole($0.dir) != .ignored
        }
    }

    /// Claude folders whose question entry could not be added at launch (folder -> reason); see `NoticeRuntime`.
    var questionHookProblems: [String: String] { noticeRuntime.questionHookProblems }

    /// Any queue (the launch refresh of the hook entries runs on the work queue): the question entry could not be
    /// added to this folder's settings.json. Shown, never swallowed. `nil` reason: it is there now.
    func noteQuestionHook(profileDir: String, problem: String?) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            let rt = self.noticeRuntime
            if rt.questionHookProblems[profileDir] == problem { return }
            rt.questionHookProblems[profileDir] = problem
            self.objectWillChange.send()
        }
    }

    /// Redraws when what macOS allows changed, forgets a dismissal once notifications work again, and reads the
    /// settings again at most every 5 minutes while something waits for the person (the person may have turned
    /// notifications off since the last banner).
    private func watchNoticeReach(waiting: Bool, now: Date) {
        let rt = noticeRuntime
        let reach = noticeReach
        if reach == .banners, noticeProblemDismissed != nil {
            UserDefaults.standard.removeObject(forKey: AppModel.noticeProblemDismissedKey)
        }
        if reach != rt.lastReach {
            rt.lastReach = reach
            objectWillChange.send()
        }
        guard waiting, now.timeIntervalSince(rt.lastStatusRead) >= 5 * 60 else { return }
        rt.lastStatusRead = now
        platform.notificationStatus { [weak self] _ in
            guard let self = self else { return }
            let next = self.noticeReach
            if next != self.noticeRuntime.lastReach {
                self.noticeRuntime.lastReach = next
                self.objectWillChange.send()
            }
        }
    }

    // MARK: - The hook events folder

    /// Main thread, every refresh: starts the watcher on the events folder when it is not running (the folder may
    /// not exist yet, or was replaced).
    func ensureEventWatch() {
        let rt = noticeRuntime
        let dir = paths.eventsDir
        rt.queue.async { [weak self] in
            guard rt.watcher == nil else { return }
            let fd = open(dir, O_EVTONLY)
            guard fd >= 0 else { return }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .delete, .rename],
                                                                    queue: rt.queue)
            source.setEventHandler { [weak self, weak rt, weak source] in
                guard let rt = rt else { return }
                if let source = source, !source.data.intersection([.delete, .rename]).isEmpty {
                    // The folder itself went away or was replaced: the next refresh watches the new one.
                    source.cancel()
                    rt.watcher = nil
                    return
                }
                // A burst of writes (the script writes a temp file, then moves it) is read once.
                guard !rt.readScheduled else { return }
                rt.readScheduled = true
                rt.queue.asyncAfter(deadline: .now() + 0.2) { [weak self, weak rt] in
                    guard let rt = rt else { return }
                    rt.readScheduled = false
                    if AppModel.newWaitingEvent(in: dir, runtime: rt) {
                        DispatchQueue.main.async { self?.refreshSoon() }
                    }
                }
            }
            source.setCancelHandler { close(fd) }
            rt.watcher = source
            source.resume()
            // Files already there are remembered, so only what changes from now on can ask for a refresh.
            _ = AppModel.newWaitingEvent(in: dir, runtime: rt)
            _ = self
        }
    }

    /// `queue` only. True when a file changed since the last look holds a prompt that waits for the person. Only
    /// files whose modification time moved are opened; each is a few hundred bytes.
    private static func newWaitingEvent(in dir: String, runtime rt: NoticeRuntime) -> Bool {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: dir) else { return false }
        var found = false
        var next: [String: Date] = [:]
        for name in names where name.hasSuffix(".json") && !name.hasPrefix(".") {
            let path = dir + "/" + name
            guard let attrs = try? fm.attributesOfItem(atPath: path),
                  (attrs[.type] as? FileAttributeType) == .typeRegular,
                  let modified = attrs[.modificationDate] as? Date else { continue }
            next[name] = modified
            if let before = rt.seen[name], before >= modified { continue }
            let size = (attrs[.size] as? NSNumber)?.intValue ?? 0
            guard size > 0, size <= 64 * 1024,
                  let data = fm.contents(atPath: path),
                  let event = HookEventParser.parse(data: data) else { continue }
            if NoticeRules.isWaitingEvent(event) { found = true }
        }
        let first = !rt.primed
        rt.primed = true
        rt.seen = next
        return found && !first
    }
}
