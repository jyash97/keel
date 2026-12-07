// Notifier.swift
// Layer: App (AppKit/UserNotifications glue).
// Sends macOS notifications with a per-id cooldown so nothing repeats too often.
// Notifications only work for a real .app bundle with a bundle identifier. When running the bare
// executable (`swift run`), this class quietly does nothing instead of crashing (and says so once in the log).
//
// Delivery, step by step (docs/flows/needs-you.md, "Delivery"):
//   notify(id:)  cooldown per id -> a fresh identifier "<id>#e<serial>" (NotificationIds), the interruption level,
//                relevance and sound from the id (NotificationUrgency: Right away or Later, KeelCore NoticeLevels)
//   deliver      reads the settings (and keeps them as `lastStatus`): never asked -> asks macOS now and adds the
//                banner only after a yes; off -> logged, not added; otherwise -> add
//   add          on the main queue: still the latest request of its id (not withdrawn by remove(id:), not followed
//                by a newer event)? -> UNUserNotificationCenter.add; an error is logged (and a time-sensitive
//                request is tried once more as active); once in, the earlier banners of the same id are removed,
//                so Notification Center keeps one per id
//   willPresent  [.banner, .sound, .list]: shown even while Keel's panel is open
// The log: subsystem "app.keel.mac", category "notifications" (Console.app, or
// `log stream --predicate 'subsystem == "app.keel.mac"'`). It names the kind of notification ("needs"), never
// its text, folder or pid.
import Foundation
import KeelCore
import UserNotifications
import os

/// Minimum seconds between two notifications with the same id (`Notifier.notify(cooldown:)`), for the
/// notifications that may come back while their cause lasts. Notifications sent once per event use 0.
enum NotificationCooldown {
    /// A growing agent (id "leak:<pid>").
    static let leak: TimeInterval = 30 * 60
    /// "Agents paused: memory is tight". It reuses the memory alert's id ("pressure-warning" / "pressure-critical")
    /// so it replaces that banner, and AppModel applies this gap itself (`lastMemoryPauseNotice`). The memory
    /// alerts have no entry here: `PressureAlertRules` applies their 10 minute cooldown itself.
    static let memoryPause: TimeInterval = 10 * 60
    /// "Agent Awake turned off" / "Agent Awake is waiting" (id "awake-paused").
    static let awakePaused: TimeInterval = 60 * 60
    /// The lid-closed leftover notice (id "lid-leftover").
    static let lidLeftover: TimeInterval = 60 * 60
    /// "Your Mac slept with the lid closed" after a failed lid check (id "lid-check").
    static let lidCheck: TimeInterval = 10 * 60
}

/// What macOS answered to "Keel would like to send you notifications".
enum NotificationPermission: Equatable {
    case granted
    case denied
}

/// How strongly a notification may interrupt. Pure: decided from the id alone (KeelCore `NoticeLevels`, the two
/// levels of docs/DECISIONS.md "Calmer notifications"), so it is tested without a notification centre.
enum NotificationUrgency: Equatable {
    /// Right away: `.timeSensitive`, with the default sound and the top relevance. It may break through a Focus that
    /// allows time-sensitive notifications. macOS honours the level only for an app signed with the time-sensitive
    /// entitlement (Keel's builds are not, see Resources/Keel.entitlements); otherwise it is delivered as `.active`,
    /// still with its sound.
    case timeSensitive
    /// Later: `.active`, a normal banner held back by Focus, with no sound. Most Later notices reach the Notifier as
    /// one summary (AppModel+NotificationsDelivery.swift); a feature that still calls `notify` directly gets a
    /// silent banner of its own.
    case active

    /// Right away: "needs:" (an agent needs you or asks a question), "ask:" (a permission request with Allow and
    /// Deny), "limitpause:" (Keel paused an agent at a limit), "test:" (the Settings test, so it shows what a "needs
    /// you" banner does under the current Focus), and the ids "pressure-critical" (memory is very tight, and the
    /// memory hold's notice that replaces it at that level) and "lid-leftover" (sleep is still turned off).
    /// Everything else (finished, stuck, tokens fast, credits, resets, quiet for a while, grows fast, updates ...)
    /// is Later.
    static func forId(_ id: String) -> NotificationUrgency {
        NoticeLevels.level(forId: NotificationIds.base(of: id)) == .rightAway ? .timeSensitive : .active
    }

    var interruptionLevel: UNNotificationInterruptionLevel {
        self == .timeSensitive ? .timeSensitive : .active
    }

    /// `UNNotificationContent.relevanceScore` (0 to 1): how high it sorts in a notification summary.
    var relevanceScore: Double { self == .timeSensitive ? 1 : 0.5 }

    /// The default sound plays only for what needs the person now.
    var playsSound: Bool { self == .timeSensitive }
}

/// The identifiers macOS sees. Pure.
///
/// Every banner Keel adds gets a fresh identifier, "<id>#e<serial>": macOS swaps a delivered notification whose
/// identifier is reused in place, often without showing a new banner, so a second "needs you" of the same session
/// (same id "needs:<pid>:<start>") could arrive silently. Everything Keel itself does with an id (the cooldown, the
/// click routing, `remove(id:)`, usage stats) uses the id without the suffix (`base(of:)`), and once the new banner
/// is in, the earlier ones of the same id are taken away (`stale`), so Notification Center still holds one per id.
enum NotificationIds {
    static let eventMarker = "#e"

    /// "needs:12:345" and 7 -> "needs:12:345#e7".
    static func fresh(_ id: String, serial: UInt64) -> String {
        id + eventMarker + String(serial)
    }

    /// The id Keel made, without the "#e<digits>" suffix. Anything else (an identifier from a build before this
    /// one, or a "#e" that is not followed by digits only) is returned as it is.
    static func base(of identifier: String) -> String {
        guard let marker = identifier.range(of: eventMarker, options: .backwards) else { return identifier }
        let serial = identifier[marker.upperBound...]
        guard !serial.isEmpty, serial.allSatisfy({ $0.isASCII && $0.isNumber }) else { return identifier }
        return String(identifier[..<marker.lowerBound])
    }

    /// The kind for the log: the id up to its first ":" ("needs", "limitreset", "pressure-critical"). Never the
    /// pid, the folder or the request id after it.
    static func kind(of id: String) -> String {
        String(base(of: id).prefix { $0 != ":" })
    }

    /// The delivered identifiers to take away for `id`: every one of that id except `keep` (the latest banner;
    /// nil takes them all, after `remove(id:)`).
    static func stale(of id: String, in delivered: [String], keeping keep: String?) -> [String] {
        delivered.filter { $0 != keep && base(of: $0) == id }
    }
}

final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    /// Category of notifications that carry the "Review leftovers" button.
    static let leftoversCategory = "KEEL_LEFTOVERS"
    static let reviewAction = "KEEL_REVIEW_LEFTOVERS"
    /// Category of the "Idle for a while" notification, with a "Review" button.
    static let idleCategory = "KEEL_IDLE"
    static let reviewIdleAction = "KEEL_REVIEW_IDLE"
    /// Category of the "Your Mac slept while ... was working" notification, with a "Review" button.
    static let sleepCategory = "KEEL_SLEPT"
    static let reviewSleepAction = "KEEL_REVIEW_SLEPT"
    /// Category of the "Paused near a limit" notification (ids "limitpause:<target>"), with a "Resume" button.
    static let limitPauseCategory = "KEEL_LIMITPAUSE"
    static let resumeLimitPauseAction = "KEEL_RESUME_LIMITPAUSE"
    /// The id prefix of a limit-pause notification; what follows is the pause's target id.
    static let limitPausePrefix = "limitpause:"
    /// Category of a permission request notification ("Answer permission prompts in Keel", ids "ask:<id>") whose whole
    /// text is in its body: "Allow" and "Deny" buttons.
    static let askCategory = "KEEL_ASK"
    /// Category of one that is too long or has several lines to be approved from a banner: "Deny" only; the body
    /// click opens the panel, where the whole text is.
    static let askReviewCategory = "KEEL_ASK_REVIEW"
    /// What a permission request shows in place of its body while macOS hides previews (a locked Mac).
    static let askHiddenPreview = "An agent is waiting for your answer"
    static let askAllowAction = "KEEL_ASK_ALLOW"
    static let askDenyAction = "KEEL_ASK_DENY"
    /// The id prefix of a permission request notification; what follows is the request id.
    static let askPrefix = "ask:"
    /// The Settings test ("test:<serial>": a banner of its own every time). Its click opens the panel.
    static let testPrefix = "test:"
    static let testTitle = "Keel test: notifications work"
    static let testBody = "This is how Keel tells you when an agent needs you."

    /// Builds before the rename used `TEND_*` ids; a notification such a build left in Notification Center
    /// is still answered as its `KEEL_*` equivalent.
    static func currentName(_ id: String) -> String {
        id.hasPrefix("TEND_") ? "KEEL_" + id.dropFirst(5) : id
    }

    /// What macOS's notification settings mean for Settings > Alerts and prompts. Pure.
    static func status(authorization: UNAuthorizationStatus, alertStyle: UNAlertStyle) -> NotificationStatus {
        switch authorization {
        case .notDetermined: return .notAsked
        case .denied: return .off
        // Quiet delivery: Notification Center only (Keel never asks for it, but the person may have chosen it).
        case .provisional: return .bannersOff
        default: return alertStyle == UNAlertStyle.none ? .bannersOff : .on
        }
    }

    private static let log = Logger(subsystem: "app.keel.mac", category: "notifications")

    /// Set by the App layer: open the panel on the Memory tab. Never stops a process by itself.
    var onReviewLeftovers: (() -> Void)?
    /// Set by the App layer: open the panel on the Memory tab at "Idle for a while".
    var onReviewIdle: (() -> Void)?
    /// Set by the App layer: open the panel on the Now tab, where the "your Mac slept" card is.
    var onReviewSleep: (() -> Void)?
    /// Set by the App layer: the "Resume" button of a limit-pause notification. Gets the pause's target id
    /// (the notification id without "limitpause:"), the same id the Now tab's Resume button uses. Main queue.
    var onResumeLimitPause: ((String) -> Void)?
    /// Set by the App layer: Allow (true) or Deny (false) on a permission request notification. Gets the request id
    /// (the notification id without "ask:"). Main queue.
    var onAnswerAsk: ((_ requestId: String, _ allow: Bool) -> Void)?
    /// Set by the App layer: a click on the body of any other notification (a session that needs
    /// you or finished, a memory alert, ...). Called on the main queue with the notification's id.
    var onOpen: ((String) -> Void)?
    /// Set by the App layer (usage stats, only used after an opt-in): a notification was really added, or
    /// clicked (the body or any of its buttons). Both get the notification's id, never its text. Main queue.
    var onShown: ((String) -> Void)?
    var onClicked: ((String) -> Void)?
    /// Set by the App layer (usage stats): macOS was really asked just now (the status was still undecided) and
    /// answered. Main queue.
    var onPermissionAsked: ((NotificationPermission) -> Void)?

    /// What macOS said the last time `checkStatus` asked. Main queue.
    private(set) var lastStatus: NotificationStatus?

    private var lastSent: [String: Date] = [:]
    /// While macOS shows its notification question: the completions waiting for the answer. Main queue only.
    private var waitingForAnswer: [(NotificationPermission) -> Void]?
    /// When macOS was last asked while `waitingForAnswer` is set. Main queue only.
    private var askedAt: Date?
    /// The identifier of the latest banner of each id, and when it was made. Main queue only. A request is added
    /// only while it is still the latest of its id: `remove(id:)` (a permission request answered elsewhere) or a
    /// newer event of the same id cancels one that is still waiting for the settings read or the macOS question.
    private var latest: [String: (identifier: String, at: Date)] = [:]
    /// The last serial handed out (milliseconds since 1970, made strictly increasing). Main queue only.
    private var lastSerial: UInt64 = 0

    private var isAvailable: Bool {
        Bundle.main.bundleIdentifier != nil && Bundle.main.bundlePath.hasSuffix(".app")
    }

    /// At every launch: makes Keel the notification delegate (so a click or a button on a banner reaches the app)
    /// and registers the button sets. It does NOT ask for permission: the question is asked from the setup's
    /// "Know when an agent needs me" goal, Allow in Settings, or the first time Keel has something to say
    /// (`deliver`), never at launch.
    func prepare() {
        guard isAvailable else {
            lastStatus = .unavailable
            Notifier.log.notice("No app bundle (swift run?): notifications are off for this run. Build Keel.app to test them.")
            return
        }
        let center = UNUserNotificationCenter.current()
        // The delegate receives the click on the notification or on its action button.
        // (UNUserNotificationCenter keeps only a weak reference; PlatformServices owns this object.)
        center.delegate = self
        // A category = a named set of buttons. Notifications that set `categoryIdentifier` to one of these
        // names show its buttons ("Review", "Resume", "Allow" / "Deny"). `.foreground` brings the app forward
        // when pressed.
        let review = UNNotificationAction(identifier: Notifier.reviewAction, title: "Review", options: [.foreground])
        let category = UNNotificationCategory(identifier: Notifier.leftoversCategory, actions: [review],
                                              intentIdentifiers: [], options: [])
        let reviewIdle = UNNotificationAction(identifier: Notifier.reviewIdleAction, title: "Review", options: [.foreground])
        let idleCategory = UNNotificationCategory(identifier: Notifier.idleCategory, actions: [reviewIdle],
                                                  intentIdentifiers: [], options: [])
        let reviewSleep = UNNotificationAction(identifier: Notifier.reviewSleepAction, title: "Review", options: [.foreground])
        let sleepCategory = UNNotificationCategory(identifier: Notifier.sleepCategory, actions: [reviewSleep],
                                                   intentIdentifiers: [], options: [])
        // "Resume" does not bring Keel forward (no .foreground): the person can lift the pause from the banner.
        let resumePause = UNNotificationAction(identifier: Notifier.resumeLimitPauseAction, title: "Resume", options: [])
        let limitPauseCategory = UNNotificationCategory(identifier: Notifier.limitPauseCategory, actions: [resumePause],
                                                        intentIdentifiers: [], options: [])
        // Permission requests: neither button brings Keel forward. Allow also needs an unlocked Mac.
        let askAllow = UNNotificationAction(identifier: Notifier.askAllowAction, title: "Allow", options: [.authenticationRequired])
        let askDeny = UNNotificationAction(identifier: Notifier.askDenyAction, title: "Deny", options: [])
        // Their body is the command or question itself (it can hold a path or a token). When macOS hides
        // previews (a locked Mac, "Show previews: When Unlocked"), it shows this line instead of the body.
        let askCategory = UNNotificationCategory(identifier: Notifier.askCategory, actions: [askAllow, askDeny],
                                                 intentIdentifiers: [],
                                                 hiddenPreviewsBodyPlaceholder: Notifier.askHiddenPreview,
                                                 options: [])
        let askReviewCategory = UNNotificationCategory(identifier: Notifier.askReviewCategory, actions: [askDeny],
                                                       intentIdentifiers: [],
                                                       hiddenPreviewsBodyPlaceholder: Notifier.askHiddenPreview,
                                                       options: [])
        center.setNotificationCategories([category, idleCategory, sleepCategory, limitPauseCategory,
                                          askCategory, askReviewCategory])
    }

    /// Asks macOS to allow notifications, but only when it has not been asked before: someone who already
    /// said yes (every install before this version was asked at launch) or no is never asked again, and the
    /// answer is simply returned. Without an app bundle (`swift run`) there is nothing to deny: granted.
    /// The completion runs on the main queue.
    func requestAuthorization(completion: @escaping (NotificationPermission) -> Void) {
        guard isAvailable else {
            DispatchQueue.main.async { completion(.granted) }
            return
        }
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { [weak self] settings in
            switch settings.authorizationStatus {
            case .notDetermined:
                // One question at a time: a second ask while macOS is still waiting for the person (the setup and a
                // first notification at once) waits for the same answer, so it is asked and counted once. A question
                // left without an answer for a minute (closed without a choice) is put again by the next ask, so a
                // later Allow in Settings never waits on a question that is gone; every waiting completion is
                // answered exactly once, by whichever answer comes first.
                DispatchQueue.main.async {
                    guard let self = self else { return }
                    if self.waitingForAnswer != nil {
                        self.waitingForAnswer?.append(completion)
                        if let asked = self.askedAt, Date().timeIntervalSince(asked) < 60 { return }
                    } else {
                        self.waitingForAnswer = [completion]
                    }
                    self.askedAt = Date()
                    center.requestAuthorization(options: [.alert, .sound]) { [weak self] granted, error in
                        if let error = error {
                            // An unsigned or damaged app gets "Notifications are not allowed for this application".
                            let nsError = error as NSError
                            Notifier.log.error("Permission request failed: \(nsError.domain, privacy: .public) \(nsError.code, privacy: .public) \(nsError.localizedDescription, privacy: .public)")
                        }
                        let answer: NotificationPermission = granted ? .granted : .denied
                        DispatchQueue.main.async {
                            // nil: an earlier question's answer already served everyone waiting.
                            guard let self = self, let waiting = self.waitingForAnswer else { return }
                            self.waitingForAnswer = nil
                            self.askedAt = nil
                            self.onPermissionAsked?(answer)
                            for done in waiting { done(answer) }
                        }
                    }
                }
            case .denied:
                DispatchQueue.main.async { completion(.denied) }
            default:
                DispatchQueue.main.async { completion(.granted) }
            }
        }
    }

    /// Reads what macOS says about Keel's notifications now and remembers it (`lastStatus`). The answer is
    /// delivered on the main queue. Without an app bundle (`swift run`): `.unavailable`, at once.
    func checkStatus(completion: @escaping (NotificationStatus) -> Void) {
        guard isAvailable else {
            lastStatus = .unavailable
            completion(.unavailable)
            return
        }
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            let status = Notifier.status(authorization: settings.authorizationStatus, alertStyle: settings.alertStyle)
            DispatchQueue.main.async { [weak self] in
                self?.lastStatus = status
                completion(status)
            }
        }
    }

    /// - cooldown: minimum seconds between two notifications with the same `id`.
    func notify(id: String, title: String, body: String, cooldown: TimeInterval, category: String? = nil) {
        guard isAvailable else { return }
        let now = Date()
        if let last = lastSent[id], now.timeIntervalSince(last) < cooldown { return }
        // Ids include pids and folders, so forget old entries now and then (all cooldowns are < 1 day).
        if lastSent.count > 100 {
            lastSent = lastSent.filter { now.timeIntervalSince($0.value) < 24 * 3600 }
        }
        lastSent[id] = now
        post(id: id, title: title, body: body, category: category, completion: nil)
    }

    /// Settings > Alerts and prompts > "Send a test notification": a real banner through the same path as every
    /// other notification (`post`), with an id of its own each time. The completion runs on the main queue.
    func sendTest(completion: @escaping (NotificationTestResult) -> Void) {
        guard isAvailable else {
            DispatchQueue.main.async { completion(.unavailable) }
            return
        }
        let id = Notifier.testPrefix + String(nextSerial())
        post(id: id, title: Notifier.testTitle, body: Notifier.testBody, category: nil) { outcome in
            switch outcome {
            case .added, .superseded: completion(.sent)
            case .off: completion(.off)
            case .failed(let reason): completion(.failed(reason))
            }
        }
    }

    /// Takes a delivered notification (and a waiting one) away: a permission request that was answered elsewhere.
    /// A request of this id that is still on its way is not added any more.
    func remove(id: String) {
        guard isAvailable else { return }
        let known = latest.removeValue(forKey: id)?.identifier
        let center = UNUserNotificationCenter.current()
        // The id itself covers a banner left by a build before fresh identifiers.
        let exact = [id] + (known.map { [$0] } ?? [])
        center.removeDeliveredNotifications(withIdentifiers: exact)
        center.removePendingNotificationRequests(withIdentifiers: exact)
        removeStale(of: id)
    }

    // MARK: - Delivery

    /// What became of one request (`post`).
    private enum Outcome {
        /// macOS took it.
        case added
        /// Withdrawn (`remove(id:)`) or followed by a newer event of the same id before it was added.
        case superseded
        /// Notifications are off for Keel, or the person said no to the question just now.
        case off
        /// `UNUserNotificationCenter.add` failed (its error's description).
        case failed(String)
    }

    /// A fresh identifier for this event, the content for its urgency, then `deliver`. Main queue.
    private func post(id: String, title: String, body: String, category: String?,
                      completion: ((Outcome) -> Void)?) {
        let identifier = NotificationIds.fresh(id, serial: nextSerial())
        remember(identifier, for: id)
        let urgency = NotificationUrgency.forId(id)
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        if let category = category { content.categoryIdentifier = category }
        content.interruptionLevel = urgency.interruptionLevel
        content.relevanceScore = urgency.relevanceScore
        if urgency.playsSound { content.sound = .default }
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        deliver(request, id: id, completion: completion)
    }

    /// The first time Keel has something to say on a Mac that was never asked (a new install that skipped the
    /// setup's notification goal), macOS is asked now, in context, and the banner is added only after a yes (it
    /// waits for the answer; nothing is added before it). A Mac that already answered is not asked: the request is
    /// added at once, or, when notifications are off, logged and dropped.
    private func deliver(_ request: UNNotificationRequest, id: String, completion: ((Outcome) -> Void)?) {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { [weak self] settings in
            // Every delivery reads the settings anyway: keep `lastStatus` current with it, so the Now tab and the
            // menu bar can say "Keel couldn't notify you" when a notification is turned off or has no banner
            // (AppModel.noticeProblem), not only after Settings was opened.
            let seen = Notifier.status(authorization: settings.authorizationStatus, alertStyle: settings.alertStyle)
            DispatchQueue.main.async { self?.lastStatus = seen }
            switch settings.authorizationStatus {
            case .notDetermined:
                DispatchQueue.main.async {
                    self?.requestAuthorization { answer in
                        if answer == .granted {
                            self?.add(request, id: id, completion: completion)
                        } else {
                            Notifier.log.notice("Not sent (\(NotificationIds.kind(of: id), privacy: .public)): the permission question was declined")
                            completion?(.off)
                        }
                    }
                }
            case .denied:
                Notifier.log.notice("Not sent (\(NotificationIds.kind(of: id), privacy: .public)): notifications are off for Keel in System Settings")
                DispatchQueue.main.async { completion?(.off) }
            default:
                if settings.alertStyle == UNAlertStyle.none {
                    Notifier.log.notice("Sent without a banner (\(NotificationIds.kind(of: id), privacy: .public)): Keel's alert style is None")
                }
                self?.add(request, id: id, completion: completion)
            }
        }
    }

    /// Adds the request if it is still the latest of its id (checked on the main queue).
    private func add(_ request: UNNotificationRequest, id: String, completion: ((Outcome) -> Void)?) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            guard self.latest[id]?.identifier == request.identifier else {
                completion?(.superseded)
                return
            }
            self.addNow(request, id: id, retryAsActive: true, completion: completion)
        }
    }

    /// `UNUserNotificationCenter.add`. An error is logged and never swallowed: a time-sensitive request is tried
    /// once more as `.active` (in case macOS refuses the level for an app without the entitlement), anything else
    /// reaches `completion` as `.failed`. Once in: counted as shown, and the earlier banners of the id go.
    private func addNow(_ request: UNNotificationRequest, id: String, retryAsActive: Bool,
                        completion: ((Outcome) -> Void)?) {
        let center = UNUserNotificationCenter.current()
        center.add(request) { [weak self] error in
            guard let error = error else {
                DispatchQueue.main.async {
                    // Counted as shown only when macOS accepted it (not when notifications are switched off).
                    self?.onShown?(id)
                    self?.removeStale(of: id)
                    completion?(.added)
                }
                return
            }
            let nsError = error as NSError
            let kind = NotificationIds.kind(of: id)
            Notifier.log.error("Not sent (\(kind, privacy: .public)): \(nsError.domain, privacy: .public) \(nsError.code, privacy: .public) \(nsError.localizedDescription, privacy: .public)")
            if retryAsActive, request.content.interruptionLevel == .timeSensitive,
               let content = request.content.mutableCopy() as? UNMutableNotificationContent {
                content.interruptionLevel = .active
                let again = UNNotificationRequest(identifier: request.identifier, content: content, trigger: nil)
                self?.addNow(again, id: id, retryAsActive: false, completion: completion)
                return
            }
            DispatchQueue.main.async { completion?(.failed(nsError.localizedDescription)) }
        }
    }

    /// Takes away the delivered banners of `id` other than its latest one (none after `remove(id:)`).
    private func removeStale(of id: String) {
        let center = UNUserNotificationCenter.current()
        center.getDeliveredNotifications { notes in
            let delivered = notes.map { $0.request.identifier }
            DispatchQueue.main.async { [weak self] in
                let keep = self?.latest[id]?.identifier
                let stale = NotificationIds.stale(of: id, in: delivered, keeping: keep)
                if !stale.isEmpty { center.removeDeliveredNotifications(withIdentifiers: stale) }
            }
        }
    }

    /// Strictly increasing, and unlike a counter it does not start again at a relaunch (a banner of the last run
    /// may still be in Notification Center with a low serial). Main queue.
    private func nextSerial() -> UInt64 {
        let millis = UInt64(max(0, Date().timeIntervalSince1970 * 1000))
        lastSerial = max(millis, lastSerial + 1)
        return lastSerial
    }

    /// Main queue. Old entries are forgotten now and then (ids include pids and request ids).
    private func remember(_ identifier: String, for id: String) {
        let now = Date()
        if latest.count > 200 {
            latest = latest.filter { now.timeIntervalSince($0.value.at) < 24 * 3600 }
        }
        latest[id] = (identifier: identifier, at: now)
    }

    // MARK: - UNUserNotificationCenterDelegate

    /// The user pressed "Review leftovers" or "Review", or clicked the notification body (the
    /// leftovers, idle and slept ones open their review; every other body click goes to `onOpen`).
    /// Every id handed on is the id Keel made, without the "#e<serial>" of the identifier.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let category = Notifier.currentName(response.notification.request.content.categoryIdentifier)
        let action = Notifier.currentName(response.actionIdentifier)
        let id = NotificationIds.base(of: response.notification.request.identifier)
        DispatchQueue.main.async { [weak self] in self?.onClicked?(id) }
        let isBodyClick = action == UNNotificationDefaultActionIdentifier
        let isReview = action == Notifier.reviewAction
            || (isBodyClick && category == Notifier.leftoversCategory)
        let isReviewIdle = action == Notifier.reviewIdleAction
            || (isBodyClick && category == Notifier.idleCategory)
        let isReviewSleep = action == Notifier.reviewSleepAction
            || (isBodyClick && category == Notifier.sleepCategory)
        if action == Notifier.askAllowAction || action == Notifier.askDenyAction {
            if id.hasPrefix(Notifier.askPrefix) {
                let requestId = String(id.dropFirst(Notifier.askPrefix.count))
                let allow = action == Notifier.askAllowAction
                DispatchQueue.main.async { [weak self] in self?.onAnswerAsk?(requestId, allow) }
            }
        } else if action == Notifier.resumeLimitPauseAction {
            if id.hasPrefix(Notifier.limitPausePrefix) {
                let target = String(id.dropFirst(Notifier.limitPausePrefix.count))
                DispatchQueue.main.async { [weak self] in self?.onResumeLimitPause?(target) }
            }
        } else if isReview {
            DispatchQueue.main.async { [weak self] in self?.onReviewLeftovers?() }
        } else if isReviewIdle {
            DispatchQueue.main.async { [weak self] in self?.onReviewIdle?() }
        } else if isReviewSleep {
            DispatchQueue.main.async { [weak self] in self?.onReviewSleep?() }
        } else if isBodyClick {
            DispatchQueue.main.async { [weak self] in self?.onOpen?(id) }
        }
        completionHandler()
    }

    /// Show the banner even though Keel counts as the active app (its panel is open, or it was just clicked), and
    /// keep it in Notification Center's list as well.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }
}
