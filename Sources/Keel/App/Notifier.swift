// Notifier.swift
// Layer: App (AppKit/UserNotifications glue).
// Sends macOS notifications with a per-id cooldown so nothing repeats too often.
// Notifications only work for a real .app bundle with a bundle identifier. When running the bare
// executable (`swift run`), this class quietly does nothing instead of crashing.
import Foundation
import UserNotifications

/// Minimum seconds between two notifications with the same id (`Notifier.notify(cooldown:)`), for the
/// notifications that may come back while their cause lasts. Notifications sent once per event use 0.
enum NotificationCooldown {
    /// A growing agent (id "leak:<pid>").
    static let leak: TimeInterval = 30 * 60
    /// "Agents paused: memory is tight". It reuses the memory alert's id ("pressure-warning" / "pressure-critical")
    /// so it replaces that banner, and AppModel applies this gap itself (`lastMemoryPauseNotice`). The memory
    /// alerts have no entry here: `PressureAlertRules` applies their 10 minute cooldown itself.
    static let memoryPause: TimeInterval = 10 * 60
    /// "Agent Awake paused" (id "awake-paused").
    static let awakePaused: TimeInterval = 60 * 60
    /// The lid-closed leftover notice (id "lid-leftover").
    static let lidLeftover: TimeInterval = 60 * 60
    /// "Lid-closed run didn't hold" after a failed lid check (id "lid-check").
    static let lidCheck: TimeInterval = 10 * 60
}

/// What macOS answered to "Keel would like to send you notifications".
enum NotificationPermission: Equatable {
    case granted
    case denied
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
    static let askAllowAction = "KEEL_ASK_ALLOW"
    static let askDenyAction = "KEEL_ASK_DENY"
    /// The id prefix of a permission request notification; what follows is the request id.
    static let askPrefix = "ask:"

    /// Builds before the rename used `TEND_*` ids; a notification such a build left in Notification Center
    /// is still answered as its `KEEL_*` equivalent.
    static func currentName(_ id: String) -> String {
        id.hasPrefix("TEND_") ? "KEEL_" + id.dropFirst(5) : id
    }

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

    private var lastSent: [String: Date] = [:]
    /// While macOS shows its notification question: the completions waiting for the answer. Main queue only.
    private var waitingForAnswer: [(NotificationPermission) -> Void]?

    private var isAvailable: Bool {
        Bundle.main.bundleIdentifier != nil && Bundle.main.bundlePath.hasSuffix(".app")
    }

    /// At every launch: makes Keel the notification delegate (so a click or a button on a banner reaches the app)
    /// and registers the button sets. It does NOT ask for permission: the question is asked from the setup's
    /// "Know when an agent needs me" goal, or the first time Keel has something to say (`deliver`), never at launch.
    func prepare() {
        guard isAvailable else { return }
        let center = UNUserNotificationCenter.current()
        // The delegate receives the click on the notification or on its action button.
        // (UNUserNotificationCenter keeps only a weak reference; PlatformServices owns this object.)
        center.delegate = self
        // A category = a named set of buttons. Notifications that set `categoryIdentifier` to this
        // name show a "Review leftovers" button. `.foreground` brings the app forward when pressed.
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
        let askCategory = UNNotificationCategory(identifier: Notifier.askCategory, actions: [askAllow, askDeny],
                                                 intentIdentifiers: [], options: [])
        let askReviewCategory = UNNotificationCategory(identifier: Notifier.askReviewCategory, actions: [askDeny],
                                                       intentIdentifiers: [], options: [])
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
                // first notification at once) waits for the same answer, so it is asked and counted once.
                DispatchQueue.main.async {
                    if self?.waitingForAnswer != nil {
                        self?.waitingForAnswer?.append(completion)
                        return
                    }
                    self?.waitingForAnswer = [completion]
                    center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
                        let answer: NotificationPermission = granted ? .granted : .denied
                        DispatchQueue.main.async {
                            let waiting = self?.waitingForAnswer ?? [completion]
                            self?.waitingForAnswer = nil
                            self?.onPermissionAsked?(answer)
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

    /// Asks macOS whether notifications are switched off for Keel. The answer is delivered on the
    /// main queue. Without an app bundle (`swift run`) there is nothing to be denied, so: false.
    func checkDenied(completion: @escaping (Bool) -> Void) {
        guard isAvailable else {
            completion(false)
            return
        }
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            let denied = settings.authorizationStatus == .denied
            DispatchQueue.main.async { completion(denied) }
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

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        if let category = category { content.categoryIdentifier = category }

        // Re-using an identifier replaces the earlier notification instead of stacking them.
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        deliver(request, id: id)
    }

    /// Adds the request. The first time Keel has something to say on a Mac that was never asked (a new install
    /// that skipped the setup's notification goal), macOS is asked now, in context, and the banner goes out if
    /// the answer is yes. A Mac that already answered is not asked: the request is added at once.
    private func deliver(_ request: UNNotificationRequest, id: String) {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { [weak self] settings in
            guard settings.authorizationStatus == .notDetermined else {
                self?.add(request, id: id)
                return
            }
            DispatchQueue.main.async {
                self?.requestAuthorization { answer in
                    if answer == .granted { self?.add(request, id: id) }
                }
            }
        }
    }

    private func add(_ request: UNNotificationRequest, id: String) {
        // Counted as shown only when macOS accepted it (not when notifications are switched off).
        UNUserNotificationCenter.current().add(request) { [weak self] error in
            guard error == nil else { return }
            DispatchQueue.main.async { self?.onShown?(id) }
        }
    }

    /// Takes a delivered notification (and a waiting one) away: a permission request that was answered elsewhere.
    func remove(id: String) {
        guard isAvailable else { return }
        let center = UNUserNotificationCenter.current()
        center.removeDeliveredNotifications(withIdentifiers: [id])
        center.removePendingNotificationRequests(withIdentifiers: [id])
    }

    // MARK: - UNUserNotificationCenterDelegate

    /// The user pressed "Review leftovers" or "Review", or clicked the notification body (the
    /// leftovers, idle and slept ones open their review; every other body click goes to `onOpen`).
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let category = Notifier.currentName(response.notification.request.content.categoryIdentifier)
        let action = Notifier.currentName(response.actionIdentifier)
        let clickedId = response.notification.request.identifier
        DispatchQueue.main.async { [weak self] in self?.onClicked?(clickedId) }
        let isBodyClick = action == UNNotificationDefaultActionIdentifier
        let isReview = action == Notifier.reviewAction
            || (isBodyClick && category == Notifier.leftoversCategory)
        let isReviewIdle = action == Notifier.reviewIdleAction
            || (isBodyClick && category == Notifier.idleCategory)
        let isReviewSleep = action == Notifier.reviewSleepAction
            || (isBodyClick && category == Notifier.sleepCategory)
        if action == Notifier.askAllowAction || action == Notifier.askDenyAction {
            let id = response.notification.request.identifier
            if id.hasPrefix(Notifier.askPrefix) {
                let requestId = String(id.dropFirst(Notifier.askPrefix.count))
                let allow = action == Notifier.askAllowAction
                DispatchQueue.main.async { [weak self] in self?.onAnswerAsk?(requestId, allow) }
            }
        } else if action == Notifier.resumeLimitPauseAction {
            let id = response.notification.request.identifier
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
            let id = response.notification.request.identifier
            DispatchQueue.main.async { [weak self] in self?.onOpen?(id) }
        }
        completionHandler()
    }

    /// Show the banner even though Keel counts as the active app.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}
