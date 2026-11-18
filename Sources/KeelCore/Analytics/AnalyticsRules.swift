// AnalyticsRules.swift
// Layer: KeelCore / Analytics / models + rules (pure: no clock, no disk, no network).
// The decisions behind opt-in usage stats, each a small function with a test:
//   - consent: off (never ask, send nothing), holding (not decided yet: events wait in memory) or sending
//   - the ask card on the Now tab, and the switch on the last introduction step
//   - buckets for counts, install age, uptime and scan time (no exact number ever leaves the Mac)
//   - "at most once a day / an hour" gating
//   - the super properties every event carries
//   - mapping Keel's own enums onto the fixed analytics choices
//   - the exact JSON body of one PostHog batch request
// What may be sent is in AnalyticsEvent.swift. The words are in `AnalyticsText` below.
import Foundation

// MARK: - Consent

/// What the consent value allows. `Config.analyticsConsent`: nil = not asked yet, false = declined, true = on.
public enum AnalyticsMode: Equatable {
    /// No key in this build, or the user said no: nothing is queued, nothing is sent, no id exists.
    case off
    /// Not decided yet: events are kept in memory (never on disk, never sent). Turning stats on sends them
    /// with the first flush; saying no (or quitting) throws them away.
    case holding
    /// Opted in: events are queued and sent.
    case sending
}

/// One event waiting to be sent: its name, its properties (its own plus the super properties) and when it
/// happened. No identifier is stored here; the random id is added when the batch is built.
public struct QueuedAnalyticsEvent: Equatable {
    public var name: AnalyticsEventName
    public var properties: [String: AnalyticsValue]
    public var timestamp: Date

    public init(name: AnalyticsEventName, properties: [String: AnalyticsValue], timestamp: Date) {
        self.name = name
        self.properties = properties
        self.timestamp = timestamp
    }
}

/// The properties every event carries.
public struct AnalyticsContext: Equatable {
    public var appVersion: String
    /// "15.1": major and minor only.
    public var macOS: String
    /// "arm64" or "x86_64".
    public var arch: String
    /// A random id made at each launch, kept in memory only.
    public var sessionId: String
    /// A range of days since the first launch: "0", "1", "2-7", "8-30", "31+".
    public var installAge: String
    /// A bucket of the number of accounts.
    public var accounts: String

    public static let propertyNames = ["app_version", "macos", "arch", "session_id", "install_age", "accounts"]

    public init(appVersion: String, macOS: String, arch: String, sessionId: String, installAge: String,
                accounts: String) {
        self.appVersion = appVersion
        self.macOS = macOS
        self.arch = arch
        self.sessionId = sessionId
        self.installAge = installAge
        self.accounts = accounts
    }

    public func properties() -> [String: AnalyticsValue] {
        ["app_version": .text(AnalyticsRules.cleanVersion(appVersion)), "macos": .text(macOS), "arch": .text(arch),
         "session_id": .text(sessionId), "install_age": .text(installAge), "accounts": .text(accounts)]
    }

    /// "15.1" for macOS 15.1.2.
    public static func macOSText(major: Int, minor: Int) -> String { "\(major).\(minor)" }

    /// The chip this build runs on.
    public static var currentArch: String {
        #if arch(arm64)
        return "arm64"
        #else
        return "x86_64"
        #endif
    }
}

public enum AnalyticsRules {

    // MARK: - Consent and the cards

    /// Off without a key; holding until the user decides; sending once they opt in.
    public static func mode(consent: Bool?, hasAnalytics: Bool) -> AnalyticsMode {
        guard hasAnalytics else { return .off }
        guard let consent = consent else { return .holding }
        return consent ? .sending : .off
    }

    /// The one-time card on the Now tab: only with a key, only while nobody decided, only after the
    /// introduction is out of the way (this covers people who upgraded and people who skipped it).
    public static func showsAskCard(hasAnalytics: Bool, consent: Bool?, onboardingDone: Bool) -> Bool {
        hasAnalytics && consent == nil && onboardingDone
    }

    /// The switch on the last introduction step exists only in a build with a key.
    public static func showsOnboardingSwitch(hasAnalytics: Bool) -> Bool { hasAnalytics }

    /// What the introduction decides. `statsOn` is the switch when Start was pressed, nil for Skip.
    /// Skip leaves the consent exactly as it was (nil stays nil: the Now card asks later).
    public static func consentAfterOnboarding(current: Bool?, statsOn: Bool?) -> Bool? {
        guard let statsOn = statsOn else { return current }
        return statsOn
    }

    // MARK: - Buckets

    /// "0", "1", "2-5", "6-20", "21+".
    public static func bucket(_ count: Int) -> String {
        if count <= 0 { return "0" }
        if count == 1 { return "1" }
        if count <= 5 { return "2-5" }
        if count <= 20 { return "6-20" }
        return "21+"
    }

    /// "0", "1", "2-7", "8-30", "31+" (days since the first launch).
    public static func installAgeBucket(days: Int) -> String {
        if days <= 0 { return "0" }
        if days == 1 { return "1" }
        if days <= 7 { return "2-7" }
        if days <= 30 { return "8-30" }
        return "31+"
    }

    /// Whole calendar days (local) from the first launch to now; 0 when unknown or the clock moved back.
    public static func installAgeDays(firstSeen: Date?, now: Date, calendar: Calendar = .current) -> Int {
        guard let first = firstSeen else { return 0 }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: first),
                                           to: calendar.startOfDay(for: now)).day ?? 0
        return max(days, 0)
    }

    /// "<1h", "1-8h", "8-24h", "1d+".
    public static func uptimeBucket(_ seconds: TimeInterval) -> String {
        if seconds < 3600 { return "<1h" }
        if seconds < 8 * 3600 { return "1-8h" }
        if seconds < 24 * 3600 { return "8-24h" }
        return "1d+"
    }

    /// "<5s", "5-30s", "30s+".
    public static func scanDurationBucket(_ seconds: TimeInterval) -> String {
        if seconds < 5 { return "<5s" }
        if seconds < 30 { return "5-30s" }
        return "30s+"
    }

    /// "<1m", "1-5m", "5-30m", "30m+": how long a memory pause held.
    public static func holdDurationBucket(_ seconds: TimeInterval) -> String {
        if seconds < 60 { return "<1m" }
        if seconds < 5 * 60 { return "1-5m" }
        if seconds < 30 * 60 { return "5-30m" }
        return "30m+"
    }

    /// "<5s", "5-30s", "30s+": how long a permission request waited for its answer.
    public static func askWaitBucket(_ seconds: TimeInterval) -> String {
        if seconds < 5 { return "<5s" }
        if seconds < 30 { return "5-30s" }
        return "30s+"
    }

    /// What kind of request this was, in the stats.
    public static func askKind(_ kind: AskKind) -> AnalyticsAskKind {
        switch kind {
        case .run: return .bash
        case .edit: return .edit
        case .web: return .web
        case .mcp: return .mcp
        case .other, .question: return .other
        }
    }

    /// "<10s", "10-30s", "30-60s", "60s+": how long commands stayed frozen (a stretch lasts 90 s at most).
    public static func freezeDurationBucket(_ seconds: TimeInterval) -> String {
        if seconds < 10 { return "<10s" }
        if seconds < 30 { return "10-30s" }
        if seconds < 60 { return "30-60s" }
        return "60s+"
    }

    /// What a thaw's reason is called in the stats.
    public static func freezeEnd(_ reason: FreezeThawReason) -> AnalyticsFreezeEnd {
        switch reason {
        case .recovered: return .recovered
        case .manual: return .manual
        case .cap: return .cap
        case .off: return .off
        case .quit: return .quit
        }
    }

    /// What a memory pause's end is called in the stats. nil for "the setting was turned off": that is not sent.
    public static func memoryPauseEnd(_ end: MemoryPauseEnd) -> AnalyticsMemoryPauseEnd? {
        switch end {
        case .recovered: return .recovered
        case .manual: return .manual
        case .cap: return .cap
        case .settingOff: return nil
        }
    }

    /// A version number as it may be sent: letters, digits, dots, dashes and plus, at most 20 characters.
    /// Anything else (a path, a sentence) becomes "unknown".
    public static func cleanVersion(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let allowed = CharacterSet(charactersIn: "0123456789abcdefghijklmnopqrstuvwxyz.-+")
        guard !trimmed.isEmpty, trimmed.count <= 20,
              trimmed.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return "unknown" }
        return trimmed
    }

    // MARK: - "At most once" gating

    /// True when `now` is on a different local calendar day than `last` (or there is no `last`).
    /// Used for app_active: one a day, and a launch after midnight counts as a new day.
    public static func isNewDay(last: Date?, now: Date, calendar: Calendar = .current) -> Bool {
        guard let last = last else { return true }
        return !calendar.isDate(last, inSameDayAs: now)
    }

    /// True when `interval` seconds have passed since `last` (or never, or the clock moved far back).
    public static func isDue(last: Date?, interval: TimeInterval, now: Date) -> Bool {
        guard let last = last else { return true }
        let elapsed = now.timeIntervalSince(last)
        return elapsed >= interval || elapsed < -interval
    }

    /// Which of the levels 70, 90 and 100 a usage window newly crossed, once per reset window.
    /// `sent` maps a level to the reset time (seconds; 0 when unknown) of the window it was sent for. A level
    /// is sent again only when the window is a different one (its reset time moved by 30 minutes or more),
    /// and a level the percentage fell below is forgotten, so the next window sends it again.
    public static func limitCrossings(percent: Double, resetsAt: Date?,
                                      sent: [Int: Double]) -> (levels: [Int], sent: [Int: Double]) {
        let window = resetsAt?.timeIntervalSince1970 ?? 0
        var updated = sent
        var crossed: [Int] = []
        for level in [70, 90, 100] {
            if percent >= Double(level) {
                if let before = sent[level], abs(before - window) < 1800 { continue }
                updated[level] = window
                crossed.append(level)
            } else {
                updated.removeValue(forKey: level)
            }
        }
        return (crossed, updated)
    }

    // MARK: - Mapping Keel's own values onto the fixed choices

    public static func agent(_ provider: LimitProvider) -> AnalyticsAgent {
        provider == .claude ? .claude : .codex
    }

    public static func agent(_ kind: ProcKind) -> AnalyticsAgent? {
        switch kind {
        case .claudeCode: return .claude
        case .codex: return .codex
        default: return nil
        }
    }

    public static func window(_ kind: LimitWindowKind) -> AnalyticsLimitWindow {
        kind == .fiveHour ? .fiveHour : .weekly
    }

    public static func pauseReason(_ kind: LimitPauseKind) -> AnalyticsPauseReason {
        switch kind {
        case .fiveHour: return .fiveHour
        case .weekly: return .weekly
        case .budget: return .budget
        }
    }

    public static func pressure(_ pressure: Pressure) -> AnalyticsPressure {
        switch pressure {
        case .normal: return .normal
        case .warning: return .elevated
        case .critical: return .critical
        }
    }

    /// The kind of app that hosts a session, from the host name Keel found ("Terminal", "iTerm2", "Cursor",
    /// "Code" ...). The name itself is never sent.
    public static func hostCategory(_ host: String?) -> AnalyticsHost {
        let name = (host ?? "").lowercased()
        if name.contains("iterm") { return .iterm2 }
        if name.contains("terminal") { return .terminal }
        if name.contains("cursor") { return .cursor }
        if name.contains("code") { return .vscode }
        return .other
    }

    /// Which kind of notification an id belongs to. nil for an id Keel does not know.
    public static func notificationKind(forId id: String) -> AnalyticsNotification? {
        if id.hasPrefix("needs:") { return .needsYou }
        if id.hasPrefix("finished:") { return .finished }
        if id == "pressure" || id.hasPrefix("pressure-") { return .memoryPressure }
        if id == "memory-pause" { return .memoryPaused }
        if id.hasPrefix("leak:") { return .leak }
        if id == "idle" { return .idleProcesses }
        if id.hasPrefix("limitreset:") { return .limitReset }
        if id.hasPrefix("update:") { return .update }
        if id == "awake-slept" { return .macSlept }
        if id == "lid-leftover" { return .sleepStillOff }
        if id == "awake-paused" { return .awakePaused }
        if id == "account-switch" { return .accountSwitch }
        if id.hasPrefix("limitpause:") { return .sessionPaused }
        if id.hasPrefix(AskRules.notificationPrefix) { return .ask }
        if id.hasPrefix(SubagentText.notificationPrefix) { return .subagentStuck }
        if id.hasPrefix("credits:") { return .credits }
        if id.hasPrefix("burn:") { return .tokenBurn }
        return nil
    }

    /// Why Agent Awake stopped holding the Mac awake, from the decision it just made.
    public static func awakeEndReason(autoDisable: Bool, hasSafetyReason: Bool, thermal: Int,
                                      enabled: Bool) -> AnalyticsAwakeEnd {
        if autoDisable { return .timeLimit }
        if hasSafetyReason { return thermal >= 2 ? .heat : .battery }
        if !enabled { return .manual }
        return .idle
    }

    /// Why a lid-closed run ended. nil is "Restore normal sleep now".
    public static func lidEnd(_ stop: LidModeStop?) -> AnalyticsLidEnd {
        guard let stop = stop else { return .manual }
        switch stop {
        case .settingOff: return .settingOff
        case .awakeOff: return .awakeOff
        case .awakePaused: return .awakePaused
        case .hot: return .hot
        case .lowBattery: return .lowBattery
        case .timeLimit: return .timeLimit
        }
    }

    // MARK: - Queueing

    /// The event as it waits in the queue: its own properties plus the super properties.
    public static func queued(_ event: AnalyticsEvent, context: AnalyticsContext, at date: Date) -> QueuedAnalyticsEvent {
        var properties = event.properties
        for (key, value) in context.properties() { properties[key] = value }
        return QueuedAnalyticsEvent(name: event.name, properties: properties, timestamp: date)
    }

    /// Appends and drops the oldest events beyond `limit`.
    public static func appending(_ event: QueuedAnalyticsEvent, to queue: [QueuedAnalyticsEvent],
                                 limit: Int) -> [QueuedAnalyticsEvent] {
        var result = queue
        result.append(event)
        if result.count > limit { result.removeFirst(result.count - limit) }
        return result
    }

    // MARK: - The request

    /// `{host}/batch/` for a PostHog host such as https://us.i.posthog.com.
    public static func batchURL(host: URL) -> URL? {
        guard host.scheme?.lowercased() == "https", let name = host.host, !name.isEmpty,
              var components = URLComponents(url: host, resolvingAgainstBaseURL: false) else { return nil }
        var path = components.path
        while path.hasSuffix("/") { path.removeLast() }
        components.path = path + "/batch/"
        components.query = nil
        components.fragment = nil
        return components.url
    }

    /// The JSON body of one batch request:
    /// `{"api_key": key, "batch": [{"event", "distinct_id", "properties", "timestamp"}]}`.
    /// An event's properties are cut down to the names its event lists (plus the super properties), and
    /// every event is marked `$process_person_profile: false`, `$geoip_disable: true`, `$lib: "keel-mac"`.
    public static func payload(key: String, distinctId: String, events: [QueuedAnalyticsEvent]) -> Data? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var batch: [[String: Any]] = []
        for event in events {
            let allowed = Set(event.name.propertyNames).union(AnalyticsContext.propertyNames)
            var properties: [String: Any] = [:]
            for (name, value) in event.properties where allowed.contains(name) {
                properties[name] = value.json
            }
            properties["$process_person_profile"] = false
            properties["$geoip_disable"] = true
            properties["$lib"] = "keel-mac"
            batch.append(["event": event.name.rawValue, "distinct_id": distinctId, "properties": properties,
                          "timestamp": formatter.string(from: event.timestamp)])
        }
        let body: [String: Any] = ["api_key": key, "batch": batch]
        return try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
    }
}

// MARK: - The words

/// One line of "What's sent".
public struct AnalyticsSentLine: Equatable, Identifiable {
    public var name: String
    public var line: String
    public var id: String { name }

    public init(name: String, line: String) {
        self.name = name
        self.line = line
    }
}

public enum AnalyticsText {
    public static let switchTitle = "Share anonymous usage stats"
    public static let settingsLine = "Off by default. Helps decide what to build next. No names, paths, prompts or code, ever."
    public static let whatsSentTitle = "What's sent"
    /// Under the switch on the last introduction step.
    public static let onboardingCaption = "Off by default. No names, paths or code. You can change it in Settings."

    public static let askTitle = "Help improve Keel?"
    public static let askBody = "Share anonymous usage stats: which features are used, never names, paths or code. You can change this in Settings."
    public static let askAccept = "Share stats"
    public static let askDecline = "No thanks"

    /// Said in "What's sent" and in docs/PRIVACY.md.
    public static let heldNote = "If you turn stats on, events from the current run so far are included."

    /// Above the list.
    public static let whatsSentIntro = "Only the events below can ever be sent, each with these facts and no others: Keel's version, the macOS version (like 15.1), the chip (arm64 or x86_64), a random id made when you turn stats on, a random id for this run, how long ago you installed Keel (a range) and how many accounts you have (a range). Counts are ranges (0, 1, 2-5, 6-20, 21+). Turning stats off deletes the id and drops anything waiting."

    /// Every event with its one line, generated from the enum so it cannot drift from what is sent.
    public static var sentList: [AnalyticsSentLine] {
        AnalyticsEventName.allCases.map { AnalyticsSentLine(name: $0.rawValue, line: $0.summary) }
    }
}
