// AppDelegate.swift
// Layer: App (AppKit glue).
// Creates the AppModel and the menu bar item when the app launches, and releases the
// sleep-prevention assertion when it quits. Also receives `keel://` links (and the old `tend://` ones):
// any such link just opens the panel. On the very first launch of a build with the introduction it opens
// the panel once, so people see it. A second copy of Keel asks the one already running to quit, then starts.
// Opening Keel again while it runs (a double-click in Applications, Spotlight, the Dock) shows the panel: a menu bar
// app has no window, so without this nothing at all would happen. Run from a disk image or Downloads, the panel opens on
// "Move Keel to Applications?" (Settings/AppModel+AppMove.swift); the copy that move starts says so in a toast.
import AppKit
import CoreServices
import KeelCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let platform = PlatformServices()
    private var model: AppModel?
    private var statusController: StatusItemController?
    /// A link arrived before the menu bar item existed (macOS can deliver a link while the app is launching).
    private var openPanelWhenReady = false
    /// Usage stats: Keel was started by a `keel://` link, and whether macOS said it was started as a login
    /// item (an Apple event property, read once at launch).
    private var openedByLink = false
    private var launchedAsLoginItem = false
    /// "Keel became the active app": the notification status is read again (see finishLaunching).
    private var becameActiveObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        launchedAsLoginItem = AppDelegate.detectLoginItemLaunch()
        // A second copy of Keel (the disk image's and the one in Applications, or one in Downloads) would watch and
        // edit the same files as the first: two menu bar items, two banners for every event, and the first copy's
        // quit taking away the pauses and permission requests of the second. The copy opened last is the one the
        // person wants, so an older one is asked to quit first (its normal quit, like Cmd-Q).
        if let older = AppDelegate.olderRunningCopy() {
            older.terminate()
            startWhenGone(older, deadline: Date().addingTimeInterval(15))
            return
        }
        finishLaunching()
    }

    /// Another running Keel (same app id, another process) that started before this one. Only the later copy asks,
    /// so two copies started at the same moment never ask each other to quit (launch time, then pid, decides).
    private static func olderRunningCopy() -> NSRunningApplication? {
        guard let id = Bundle.main.bundleIdentifier else { return nil }   // `swift run`: no app id, no check
        func order(_ app: NSRunningApplication) -> (Double, Int32) {
            ((app.launchDate ?? Date.distantPast).timeIntervalSince1970, app.processIdentifier)
        }
        let me = NSRunningApplication.current
        return NSRunningApplication.runningApplications(withBundleIdentifier: id).first { app in
            app.processIdentifier != me.processIdentifier && !app.isTerminated && order(app) < order(me)
        }
    }

    /// Polls every quarter second until the older copy has quit, then starts. If it is still there at `deadline`
    /// (hung), this copy starts anyway: two copies are better than none.
    private func startWhenGone(_ older: NSRunningApplication, deadline: Date) {
        let gone = older.isTerminated || (kill(older.processIdentifier, 0) != 0 && errno == ESRCH)
        if gone || Date() >= deadline {
            finishLaunching()
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.startWhenGone(older, deadline: deadline)
        }
    }

    /// The launch itself: the model, the menu bar item, the platform hooks, then `start()`.
    private func finishLaunching() {
        let model = AppModel(platform: platform)
        self.model = model

        let controller = StatusItemController(model: model)
        statusController = controller
        // After a system dialog (folder picker) the popover is closed; bring it back.
        platform.reopenPanel = { [weak controller] in controller?.showPopover(source: .other) }
        // Jump, Show in Finder and Open in Terminal bring another app forward; the panel closes.
        platform.closePanelHandler = { [weak controller] in controller?.closeForHandOff() }
        // The folder picker uses the same look as the panel.
        platform.currentAppearance = { [weak controller] in controller?.currentAppearance }

        // "Review leftovers" notification action: show the panel on the Memory tab, at Leftovers.
        platform.onReviewLeftovers = { [weak model, weak controller] in
            model?.reviewLeftovers()
            controller?.showPopover(source: .notification)
        }
        // The idle notification's "Review" action: the Memory tab, at "Idle for a while".
        platform.onReviewIdle = { [weak model, weak controller] in
            model?.reviewIdle()
            controller?.showPopover(source: .notification)
        }

        // The "Your Mac slept ..." notification: show the panel on the Now tab, where its card is.
        platform.onReviewSleep = { [weak model, weak controller] in
            model?.reviewSleepNotice()
            controller?.showPopover(source: .notification)
        }

        // The limit-pause notification's "Resume" button: the same intent as Resume on the Now tab. The panel stays closed.
        platform.onResumeLimitPause = { [weak model] targetId in
            model?.resumeLimitPause(id: targetId)
        }

        // The Allow and Deny buttons of a permission request notification: the same intent as the buttons on the
        // Now tab. The panel stays closed.
        platform.onAnswerAsk = { [weak model] requestId, allow in
            model?.answerAsk(id: requestId, answer: allow ? .allow : .deny, place: .notification)
        }

        // A click on any other banner: go where it points (the session's terminal, the Memory tab)
        // or, failing that, show the panel. Keel never stays frontmost with nothing on screen.
        platform.onNotificationOpen = { [weak model, weak controller] id in
            guard let model = model else { return }
            if model.openFromNotification(id: id) { controller?.showPopover(source: .notification) }
        }
        // Usage stats (only does anything after an opt-in): which kind of notification was shown or clicked.
        // The model gets the id and maps it to a kind; the text is never passed on.
        platform.onNotificationShown = { [weak model] id in model?.analyticsNotificationShown(id: id) }
        platform.onNotificationClicked = { [weak model] id in model?.analyticsNotificationClicked(id: id) }
        // macOS was just asked (the setup, the first notification, or Allow in Settings): count the answer and read
        // the status again, so Settings > Alerts and prompts shows it.
        platform.onNotificationPermissionAsked = { [weak model] answer in
            model?.analyticsNotificationPermission(answer)
            model?.refreshNotificationStatus()
        }
        // Back from System Settings (or any other app): the notification status may have changed there, and so
        // may Keel's access to a folder the Cleanup scan could not read.
        becameActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: OperationQueue.main
        ) { [weak model] _ in
            model?.refreshNotificationStatus()
            model?.rescanIfFolderAccessMayHaveChanged()
        }

        // Before `start()`, which may change settings files: the snapshot every change to a settings file takes
        // first, and (once, when no backup exists) the first-launch backup. That one runs on the backup queue, so a
        // large ~/.claude.json cannot hold up the launch; every write to a settings file waits until it is done
        // (see `firstLaunchBackup` in Settings/BackupsActions.swift).
        model.prepareBackups()
        model.start()
        // Started by "Move Keel to Applications": say where Keel is now, on the panel.
        let movedHere = ProcessInfo.processInfo.arguments.contains(AppMoveRules.movedArgument)
        if movedHere { model.showToast(AppMoveText.movedToast) }
        // Run from a disk image or Downloads: the card goes up before the panel opens (once per copy).
        let moveOffered = !movedHere && model.offerAppMoveIfDue()
        openPanelAtLaunchIfNeeded(model: model, controller: controller, also: movedHere || moveOffered)
        // Sent a moment later, so a `keel://` link that started Keel has been seen (it says "url").
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self, weak model] in
            guard let self = self, let model = model else { return }
            model.trackLaunch(source: self.launchSource(openAtLogin: model.config.openAtLogin))
        }
        // A link that opened Keel: show the panel now that the menu bar item exists.
        if openPanelWhenReady {
            openPanelWhenReady = false
            controller.showPopover(source: .url)
        }
    }

    /// The panel opens by itself in two cases, so people see what needs them: the first-launch introduction
    /// (once; it is the panel's content until Skip or Start, and shows again whenever the panel is opened,
    /// but Keel does not pop it open on later launches), and the old Tend app being open (the panel then
    /// carries the "Remove the old Tend app?" card; it is asked at most once per launch).
    private static let introductionOpenedKey = "introductionOpened.v1"

    /// - also: open it whatever else says (the "Move Keel to Applications?" card is up, or this copy was just moved).
    private func openPanelAtLaunchIfNeeded(model: AppModel, controller: StatusItemController, also: Bool = false) {
        let defaults = UserDefaults.standard
        let introductionDue = model.showsOnboarding && !defaults.bool(forKey: AppDelegate.introductionOpenedKey)
        guard introductionDue || model.legacyAppRunning || also else { return }
        if introductionDue { defaults.set(true, forKey: AppDelegate.introductionOpenedKey) }
        // A moment for the menu bar item to get its place on screen, so the panel opens under it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak controller] in
            controller?.showPopover(source: introductionDue ? .onboarding : .other)
        }
    }

    /// A `keel://` (or old `tend://`) link was opened (macOS calls this for the URL schemes in Info.plist).
    /// Whatever the link says, it only shows the panel.
    func application(_ application: NSApplication, open urls: [URL]) {
        openedByLink = true
        guard let controller = statusController else {
            openPanelWhenReady = true
            return
        }
        controller.showPopover(source: .url)
    }

    /// Keel was opened again while it runs (a double-click in Applications or Spotlight, `open -a Keel`). A menu bar
    /// app has no window to bring back, so the panel opens: the setup while it is not done, else the tabs. (While Keel
    /// still waits for an older copy to quit, the panel opens as soon as the menu bar item exists.)
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard let controller = statusController else {
            openPanelWhenReady = true
            return false
        }
        controller.showPopover(source: .other)
        return false
    }

    // MARK: - How Keel was started (usage stats)

    /// True when macOS says this launch was the login item starting Keel: the "open application" Apple event
    /// carries the property `keyAELaunchedAsLogInItem`. This is not seen for every kind of login item (a
    /// launch agent has no such event), so a missing signal never means "by hand" on its own.
    private static func detectLoginItemLaunch() -> Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              event.eventID == AEEventID(kAEOpenApplication),
              let property = event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData)) else { return false }
        return property.enumCodeValue == AEKeyword(keyAELaunchedAsLogInItem)
    }

    /// A link wins; then macOS's own word that it was the login item; with Open at login off it can only have
    /// been by hand; with it on and no signal Keel does not guess.
    private func launchSource(openAtLogin: Bool) -> AnalyticsLaunchSource {
        if openedByLink { return .url }
        if launchedAsLoginItem { return .loginItem }
        return openAtLogin ? .unknown : .manual
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let token = becameActiveObserver { NotificationCenter.default.removeObserver(token) }
        model?.shutdown()
    }
}
