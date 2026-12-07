// NoticeText.swift
// Layer: KeelCore / Core / rules (pure: no clock, no notification centre, no files).
// Everything Keel decides about its notifications as a whole (docs/DECISIONS.md, "Calmer notifications",
// 2026-12-07), so each feature only says WHAT happened:
//
//   NoticeNames     one way to name an account ("Claude · Work") and a session ("Claude Code in api") in every
//                   notification.
//   NoticeLevels    two levels. Right away: sound, for what needs the person now (a question, a permission
//                   prompt, an agent paused at a limit, memory very tight, sleep left off). Later: silent, collected
//                   into one summary, held between 10 pm and 8 am by default (NoticeSettings, NoticeSchedule).
//   NoticeDigest    how the Later notices wait and when they go out as one banner.
//   NoticeTakeBack  "is it still true?": the ids whose cause ended since the last refresh are taken back.
//   NoticeProblems  when an agent needs the person and Keel could not tell them (notifications off, alert style
//                   None, never allowed), what the Now tab and the menu bar say once.
//   NoticeRules     which hook events are a prompt that waits for the person (the events folder watcher uses it
//                   to refresh at once instead of on the next 15 s tick).
// The app side is Sources/Keel/Store/AppModel+Notifications*.swift and Sources/Keel/App/Notifier.swift.
import Foundation

// MARK: - Names

public enum NoticeNames {
    /// "Claude · Work", or just "Claude" when there is one account or the account has no name. `provider` is
    /// "Claude" or "Codex" (the plan, its limits and its sign-in), never "Claude Code" (the program).
    public static func account(provider: String, label: String?, accountCount: Int) -> String {
        account(provider: provider, name: accountCount > 1 ? label : nil)
    }

    /// "Claude · Work", or just "Claude" when `name` is nil or blank. `name` is what `accountName` decided.
    public static func account(provider: String, name: String?) -> String {
        let clean = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return provider }
        return "\(provider) \u{00B7} \(clean)"
    }

    /// THE rule for when an account's name is said (the Now tab, the menu bar, Memory, Skills and every
    /// notification ask this, owner's decision 2, 2026-12-07):
    /// - a folder of the only account: nil. With one account there is nothing to tell apart, so no name.
    /// - a folder of an account, with two or more: the account's name (`AccountText.displayName`).
    /// - a folder no account owns (not chosen yet, or a removed account's): the folder's own name, so its numbers never
    ///   pass for the account's.
    /// `owner` is the account the folder belongs to (its own or "part of"); `showsAccountUI` is "two or more accounts".
    public static func accountName(owner: Account?, showsAccountUI: Bool, folderName: () -> String) -> String? {
        guard let owner = owner else { return folderName() }
        return showsAccountUI ? AccountText.displayName(owner) : nil
    }

    /// "Claude Code in api-refactor": the program and the session's name as its Now row shows it (the tab title
    /// when Keel has read one, else the folder). A session with neither is "Claude Code".
    public static func session(kind: ProcKind, title: String?, folder: String) -> String {
        let name = SessionLabelRules.titleLine(name: title?.trimmingCharacters(in: .whitespacesAndNewlines),
                                               folder: folder)
        guard !name.isEmpty else { return kind.label }
        return "\(kind.label) in \(name)"
    }

    /// The same for a session Keel sees.
    public static func session(_ session: AgentSession, title: String?) -> String {
        Self.session(kind: session.kind, title: title, folder: session.folderName)
    }

    /// "Claude Code in api needs you (Work)": a line about one session, with its account's name after it when one is
    /// worth saying (`account` is what the app's naming rule decided, nil with one account); the line as it is
    /// otherwise. The "needs you" and "finished" notifications and the menu bar's waiting line all say it this way.
    public static func withAccount(_ line: String, account: String?) -> String {
        let clean = (account ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return line }
        return "\(line) (\(clean))"
    }
}

// MARK: - Levels

/// How a notification may interrupt.
public enum NoticeLevel: String, Codable, Equatable {
    /// Sound and the top relevance: the person is needed now.
    case rightAway
    /// Silent; collected into one summary at most once an hour; held during quiet hours.
    case later
}

public enum NoticeLevels {
    /// Ids that start with one of these are Right away: "needs:" (an agent waits: a question, a permission prompt),
    /// "ask:" (a permission request with Allow and Deny), "limitpause:" (Keel paused an agent at a limit),
    /// "test:" (the Settings test, so it shows what a "needs you" banner does).
    public static let rightAwayPrefixes = ["needs:", "ask:", "limitpause:", "test:"]
    /// And these exact ids: "Memory is very tight" (and the memory hold's notice that replaces it at that level),
    /// "Sleep is still turned off" (lid-closed mode did not end normally: the Mac will not sleep).
    public static let rightAwayIds: Set<String> = ["pressure-critical", "lid-leftover"]

    /// The level of a notification id (without the "#e<serial>" suffix the Notifier adds).
    public static func level(forId id: String) -> NoticeLevel {
        if rightAwayIds.contains(id) { return .rightAway }
        if rightAwayPrefixes.contains(where: { id.hasPrefix($0) }) { return .rightAway }
        return .later
    }
}

// MARK: - Settings

/// The notification settings (Settings > Notifications, built by the Settings screen). Saved in `Config.notices`.
public struct NoticeSettings: Codable, Equatable {
    /// False: Later notices are not sent at all (Right away ones still are).
    public var laterOn: Bool
    /// Hold Later notices during quiet hours (default on, 10 pm to 8 am, the Mac's local time).
    public var quietHoursOn: Bool
    /// The hour quiet hours start and end, 0 to 23. Equal hours: never quiet.
    public var quietFrom: Int
    public var quietUntil: Int

    public static let defaultQuietFrom = 22
    public static let defaultQuietUntil = 8

    public init(laterOn: Bool = true, quietHoursOn: Bool = true, quietFrom: Int = NoticeSettings.defaultQuietFrom,
                quietUntil: Int = NoticeSettings.defaultQuietUntil) {
        self.laterOn = laterOn
        self.quietHoursOn = quietHoursOn
        self.quietFrom = NoticeSettings.clampHour(quietFrom)
        self.quietUntil = NoticeSettings.clampHour(quietUntil)
    }

    /// An hour of the day, 0 to 23.
    public static func clampHour(_ hour: Int) -> Int { min(max(hour, 0), 23) }

    private enum CodingKeys: String, CodingKey { case laterOn, quietHoursOn, quietFrom, quietUntil }

    /// Tolerant, like the rest of config.json: a missing or wrong-typed value takes its default.
    public init(from decoder: Decoder) throws {
        let d = NoticeSettings()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        laterOn = (try? c.decodeIfPresent(Bool.self, forKey: .laterOn)) ?? d.laterOn
        quietHoursOn = (try? c.decodeIfPresent(Bool.self, forKey: .quietHoursOn)) ?? d.quietHoursOn
        quietFrom = NoticeSettings.clampHour((try? c.decodeIfPresent(Int.self, forKey: .quietFrom)) ?? d.quietFrom)
        quietUntil = NoticeSettings.clampHour((try? c.decodeIfPresent(Int.self, forKey: .quietUntil)) ?? d.quietUntil)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(laterOn, forKey: .laterOn)
        try c.encode(quietHoursOn, forKey: .quietHoursOn)
        try c.encode(quietFrom, forKey: .quietFrom)
        try c.encode(quietUntil, forKey: .quietUntil)
    }
}

public enum NoticeSchedule {
    /// True when `date` falls in quiet hours. From 22 to 8 covers 22:00 to 7:59 (it wraps past midnight); from 1 to 6
    /// covers 1:00 to 5:59; equal hours are never quiet.
    public static func isQuiet(_ date: Date, settings: NoticeSettings, calendar: Calendar = .current) -> Bool {
        guard settings.quietHoursOn, settings.quietFrom != settings.quietUntil else { return false }
        let hour = calendar.component(.hour, from: date)
        if settings.quietFrom < settings.quietUntil {
            return hour >= settings.quietFrom && hour < settings.quietUntil
        }
        return hour >= settings.quietFrom || hour < settings.quietUntil
    }

    /// "10 pm", "8 am", "12 pm" (the house style for times).
    public static func hourText(_ hour: Int) -> String {
        let h = NoticeSettings.clampHour(hour)
        let twelve = h % 12 == 0 ? 12 : h % 12
        return "\(twelve) \(h < 12 ? "am" : "pm")"
    }

    /// The Settings line under the switch: "Later notifications wait from 10 pm to 8 am."
    public static func quietLine(_ settings: NoticeSettings) -> String {
        "Later notifications wait from \(hourText(settings.quietFrom)) to \(hourText(settings.quietUntil))."
    }
}

// MARK: - The Later summary

/// A Later notification that waits to go out.
public struct HeldNotice: Equatable {
    public var id: String
    public var title: String
    public var body: String
    /// The button set it was sent with (the app's category name), nil for none.
    public var category: String?
    public var at: Date

    public init(id: String, title: String, body: String, category: String? = nil, at: Date) {
        self.id = id
        self.title = title
        self.body = body
        self.category = category
        self.at = at
    }
}

public enum NoticeDigest {
    /// At most one Later banner this often.
    public static let gap: TimeInterval = 60 * 60
    /// The id of a summary of two or more notices (a click opens the panel).
    public static let summaryId = "later-summary"
    /// The most notices kept waiting; the oldest go first beyond it.
    public static let maxHeld = 30
    /// The most lines a summary body lists before "and N more".
    public static let maxLines = 4

    /// `held` with `notice` added. A newer notice of the same id replaces the older one (one per id, as in
    /// Notification Center), in the newer one's place; beyond `maxHeld` the oldest go.
    public static func adding(_ notice: HeldNotice, to held: [HeldNotice]) -> [HeldNotice] {
        var next = held.filter { $0.id != notice.id }
        next.append(notice)
        if next.count > maxHeld { next.removeFirst(next.count - maxHeld) }
        return next
    }

    /// True when the waiting notices go out now: there is one, it is not quiet hours, and no Later banner went out
    /// in the last hour. So the first Later notice after a calm hour goes out at once, and the rest wait for the
    /// next summary.
    public static func isDue(held: [HeldNotice], lastSent: Date?, now: Date, quiet: Bool) -> Bool {
        guard !held.isEmpty, !quiet else { return false }
        guard let last = lastSent else { return true }
        // A clock set back counts as "long ago".
        let since = now.timeIntervalSince(last)
        return since >= gap || since < 0
    }

    /// What goes out: one notice as itself (its id, so a click and a take-back work as for any other); two or more
    /// as one summary, newest first.
    public static func summary(_ held: [HeldNotice]) -> HeldNotice? {
        guard let newest = held.last else { return nil }
        if held.count == 1 { return newest }
        let ordered = Array(held.reversed())
        var lines = ordered.prefix(maxLines).map { $0.title }
        if ordered.count > maxLines { lines.append("and \(ordered.count - maxLines) more") }
        return HeldNotice(id: summaryId, title: "\(held.count) updates from Keel", body: lines.joined(separator: "\n"),
                          category: nil, at: newest.at)
    }
}

// MARK: - Taking back what stopped being true

/// What the take-back check needs to know about this refresh. Every set holds notification ids.
public struct NoticeFacts: Equatable {
    public var sessions: [AgentSession]
    /// "Quiet for a while" items there are now.
    public var idleCount: Int
    public var pressure: Pressure
    /// Keel holds agents for memory: its "Agents paused" notice reuses the memory ids, so they stay while it holds.
    public var memoryHeld: Bool
    /// Pids of the leak notices sent this run whose process is still alive.
    public var leakPidsAlive: Set<Int32>
    /// The pauses Keel holds now ("limitpause:<target>").
    public var limitPauseIds: Set<String>
    /// The subagents judged "may be stuck" now ("stuck:<pid>:<start>:<agent>").
    public var stuckIds: Set<String>
    /// Agent Awake was turned off or let go and the person has not turned it back on.
    public var awakeStillOff: Bool
    /// Sleep is still turned off after a lid-closed run (the firm or soft card is up).
    public var sleepStillOff: Bool

    public init(sessions: [AgentSession], idleCount: Int = 0, pressure: Pressure = .normal, memoryHeld: Bool = false,
                leakPidsAlive: Set<Int32> = [], limitPauseIds: Set<String> = [], stuckIds: Set<String> = [],
                awakeStillOff: Bool = false, sleepStillOff: Bool = false) {
        self.sessions = sessions
        self.idleCount = idleCount
        self.pressure = pressure
        self.memoryHeld = memoryHeld
        self.leakPidsAlive = leakPidsAlive
        self.limitPauseIds = limitPauseIds
        self.stuckIds = stuckIds
        self.awakeStillOff = awakeStillOff
        self.sleepStillOff = sleepStillOff
    }
}

public enum NoticeTakeBack {
    /// The ids whose notification is still true now. An id that was in the last refresh's set and is not in this one
    /// is taken back (`ended`). Kinds that report a one-off fact ("Switched to Work", "limits were reset early") are
    /// never in it, so they are never taken back.
    ///  - "needs:<pid>:<start>": the session still runs and its turn has not ended. A prompt answered in the terminal
    ///    leaves the session Working until its turn ends; it is not taken back then, because a Working status can
    ///    also come from a subagent while the prompt still waits (a false "it is over" would hide a real wait).
    ///  - "finished:<pid>:<start>": the session still runs and is still idle (a new prompt takes it back).
    ///  - "burn:<pid>:<start>": the session still runs.
    ///  - "idle": something is still quiet for a while. "leak:<pid>": that process still runs.
    ///  - "pressure-warning": memory is not back to normal; "pressure-critical": memory is still very tight. Both
    ///    stay while Keel holds agents for memory (that notice uses the same ids).
    ///  - "limitpause:", "stuck:": the pause holds, the subagent is still judged stuck.
    ///  - "awake-paused": Agent Awake is still off. "lid-leftover": sleep is still off.
    public static func live(_ facts: NoticeFacts) -> Set<String> {
        var ids = Set<String>()
        for session in facts.sessions {
            let tail = "\(session.pid):\(session.startSec)"
            if session.status != .idle { ids.insert("needs:" + tail) }
            if session.status == .idle { ids.insert("finished:" + tail) }
            ids.insert("burn:" + tail)
        }
        if facts.idleCount > 0 { ids.insert("idle") }
        for pid in facts.leakPidsAlive { ids.insert("leak:\(pid)") }
        if facts.pressure != .normal || facts.memoryHeld { ids.insert("pressure-warning") }
        if facts.pressure == .critical || facts.memoryHeld { ids.insert("pressure-critical") }
        ids.formUnion(facts.limitPauseIds)
        ids.formUnion(facts.stuckIds)
        if facts.awakeStillOff { ids.insert("awake-paused") }
        if facts.sleepStillOff { ids.insert("lid-leftover") }
        return ids
    }

    /// The ids to take back now: true at the last refresh, not true any more.
    public static func ended(previous: Set<String>, current: Set<String>) -> Set<String> {
        previous.subtracting(current)
    }
}

// MARK: - When Keel could not tell the person

/// What macOS lets Keel do with a notification, as the take-back and the problem line need it (the app maps its
/// own `NotificationStatus` to this).
public enum NoticeReach: String, Equatable {
    /// Allowed, with banners or alerts.
    case banners
    /// Allowed, but the alert style is None (or quiet delivery): Notification Center only, no banner.
    case noBanners
    /// Switched off for Keel in System Settings.
    case off
    /// macOS was never asked, or the question was closed without an answer.
    case notAsked
    /// No app bundle (`swift run`): nothing to fix from the app.
    case unavailable
}

/// The one line the Now tab and the menu bar show while an agent needs the person and Keel could not tell them.
public struct NoticeProblem: Equatable {
    public enum Fix: Equatable {
        /// System Settings > Notifications > Keel.
        case openSystemSettings
        /// Ask macOS now (the same question as the setup's goal).
        case allow
    }
    public var reach: NoticeReach
    public var title: String
    public var message: String
    public var fix: Fix
    public var fixTitle: String
}

public enum NoticeProblems {
    /// The problem to show, or nil. Only while something waits for the person (`waiting` > 0: a session that needs
    /// you, or a permission request in Keel), only when Keel's notification could not reach them, and only until
    /// the person dismissed it for this same reach (`dismissed`): "said once".
    public static func needsYou(reach: NoticeReach?, waiting: Int, dismissed: NoticeReach?) -> NoticeProblem? {
        guard waiting > 0, let reach = reach, reach != dismissed else { return nil }
        let who = waiting == 1 ? "An agent needs you" : "\(waiting) agents need you"
        switch reach {
        case .banners, .unavailable:
            return nil
        case .off:
            return NoticeProblem(reach: reach, title: "Keel couldn't notify you",
                                 message: "\(who), but notifications are off for Keel in System Settings.",
                                 fix: .openSystemSettings, fixTitle: "Open System Settings")
        case .noBanners:
            return NoticeProblem(reach: reach, title: "Keel's notifications show no banner",
                                 message: "\(who), but Keel's alert style is None, so the notification went to Notification Center only. Choose Banners for Keel.",
                                 fix: .openSystemSettings, fixTitle: "Open System Settings")
        case .notAsked:
            return NoticeProblem(reach: reach, title: "Keel couldn't notify you",
                                 message: "\(who), but macOS has not let Keel send notifications yet.",
                                 fix: .allow, fixTitle: "Allow notifications")
        }
    }
}

/// The two gaps Keel knows about besides notifications being off, worded once for the Now tab's top lines and the
/// menu bar tooltip. `name` is the account's name as `NoticeNames.accountName` decided (nil: the only account).
public enum NoticeGaps {
    /// "Keel can't see when Claude Code in Work needs you" (Show limits and status is off where a session runs: its
    /// hooks are the only way Keel hears of a question or a permission prompt).
    public static func blindSpotTitle(name: String?) -> String {
        guard let name = name, !name.isEmpty else { return "Keel can't see when Claude Code needs you" }
        return "Keel can't see when Claude Code in \(name) needs you"
    }

    public static let blindSpotMessage = "Show limits and status is off here, so a question or a permission prompt shows only in the terminal."

    /// "Keel sees questions in Work late" (the question entry could not be added to that settings.json at launch).
    public static func questionHookTitle(name: String?) -> String {
        guard let name = name, !name.isEmpty else { return "Keel sees questions late" }
        return "Keel sees questions in \(name) late"
    }

    /// Why, and what it costs: a question reaches Keel only through Claude Code's own notification, a few seconds on.
    public static func questionHookMessage(reason: String) -> String {
        let clean = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        let why = clean.isEmpty ? "" : " (\(clean.hasSuffix(".") ? String(clean.dropLast()) : clean))"
        return "Keel couldn't add its question entry to settings.json\(why). A question shows about 6 seconds later, through Claude Code's own notification."
    }

    /// "1 session needs you: Claude Code in api (Work)" / "3 need you": the menu bar tooltip's first line.
    /// - single: the one waiting session as notifications name it (`NoticeNames.session`), with its account's name
    ///   when one is worth saying; nil when two or more wait.
    public static func waitingLine(count: Int, single: String?, accountName: String?) -> String? {
        guard count > 0 else { return nil }
        guard count == 1, let single = single else { return "\(count) \(count == 1 ? "needs" : "need") you" }
        return NoticeNames.withAccount("\(single) needs you", account: accountName)
    }
}

// MARK: - Prompts in the hook events

public enum NoticeRules {
    /// True for a hook event that is a prompt waiting for the person: a question (AskUserQuestion, or a Notification
    /// while it is open) or a Notification that is not the idle line, news or an answer (a permission prompt, an MCP
    /// form). The events folder watcher refreshes at once for these, so a prompt is announced within a second and is
    /// not missed when a later event (a subagent's tool) replaces the file before the next 15 s refresh.
    public static func isWaitingEvent(_ event: SessionEvent) -> Bool {
        if SessionStateResolver.isQuestion(event) { return true }
        return SessionStateResolver.isApprovablePrompt(event)
    }
}
