// PlatformServices.swift
// Layer: App (AppKit glue).
// The one place that implements `PlatformActions` (declared in Store/Presentation.swift).
// View models ask for "pick a folder" or "show in Finder"; the AppKit calls happen here.
import AppKit
import CoreGraphics
import UniformTypeIdentifiers
import KeelCore

final class PlatformServices: PlatformActions {
    private let notifier = Notifier()
    /// The sleep and wake observers on NSWorkspace's own notification center (see `startSleepWatch`).
    private var willSleepObserver: NSObjectProtocol?
    private var didWakeObserver: NSObjectProtocol?
    /// The launch and quit observers for the old Tend app (see `startLegacyAppWatch`).
    private var legacyLaunchObserver: NSObjectProtocol?
    private var legacyQuitObserver: NSObjectProtocol?

    /// Set by AppDelegate: re-open the panel after a system dialog closed it.
    var reopenPanel: (() -> Void)?

    /// Set by AppDelegate: close the panel because another app is coming forward.
    var closePanelHandler: (() -> Void)?

    func closePanel() {
        closePanelHandler?()
    }

    /// Set by AppDelegate: the appearance (Dark / Light / system) the panel uses right now, so
    /// dialogs Keel opens match it.
    var currentAppearance: (() -> NSAppearance?)?

    /// Set by AppDelegate: the "Review" action of the idle notification.
    var onReviewIdle: (() -> Void)? {
        get { notifier.onReviewIdle }
        set { notifier.onReviewIdle = newValue }
    }

    /// Set by AppDelegate: the "Review" action of the "your Mac slept" notification.
    var onReviewSleep: (() -> Void)? {
        get { notifier.onReviewSleep }
        set { notifier.onReviewSleep = newValue }
    }

    /// Set by AppDelegate: the "Resume" action of a limit-pause notification (gets the pause's target id).
    var onResumeLimitPause: ((String) -> Void)? {
        get { notifier.onResumeLimitPause }
        set { notifier.onResumeLimitPause = newValue }
    }

    /// Set by AppDelegate: Allow (true) or Deny (false) on a permission request notification (gets the request id).
    var onAnswerAsk: ((_ requestId: String, _ allow: Bool) -> Void)? {
        get { notifier.onAnswerAsk }
        set { notifier.onAnswerAsk = newValue }
    }

    /// Set by AppDelegate: a click on the body of any other notification (gets the notification id).
    var onNotificationOpen: ((String) -> Void)? {
        get { notifier.onOpen }
        set { notifier.onOpen = newValue }
    }

    /// Set by AppDelegate (usage stats): a notification was shown / clicked; gets its id.
    var onNotificationShown: ((String) -> Void)? {
        get { notifier.onShown }
        set { notifier.onShown = newValue }
    }

    var onNotificationPermissionAsked: ((NotificationPermission) -> Void)? {
        get { notifier.onPermissionAsked }
        set { notifier.onPermissionAsked = newValue }
    }

    var onNotificationClicked: ((String) -> Void)? {
        get { notifier.onClicked }
        set { notifier.onClicked = newValue }
    }

    /// Set by AppDelegate: the "Review leftovers" notification action.
    var onReviewLeftovers: (() -> Void)? {
        get { notifier.onReviewLeftovers }
        set { notifier.onReviewLeftovers = newValue }
    }

    func chooseFolder(completion: @escaping (String?) -> Void) {
        // Run on the next main-loop turn: the dialog closes the popover (and its views), and we
        // must not do that while a view's button action is still executing.
        DispatchQueue.main.async { [weak self] in
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.allowsMultipleSelection = false
            panel.prompt = "Add folder"
            panel.message = "Choose a folder that contains your code projects."
            panel.appearance = self?.currentAppearance?()

            Activation.activateSelf()
            let response = panel.runModal()
            completion(response == .OK ? panel.url?.path : nil)
            // The panel normally stays open behind the dialog; if it was closed, show it again.
            self?.reopenPanel?()
        }
    }

    /// Library > Export…: a Save dialog. Same dance as `chooseFolder`: next main-loop turn, match the
    /// panel's appearance, come forward, run the dialog, then show the panel again if it closed.
    func chooseSaveLocation(suggestedName: String, completion: @escaping (URL?) -> Void) {
        DispatchQueue.main.async { [weak self] in
            let panel = NSSavePanel()
            panel.nameFieldStringValue = suggestedName
            panel.allowedContentTypes = [UTType.json]
            panel.canCreateDirectories = true
            panel.prompt = "Export"
            panel.message = "Save a copy of the lockfile. It lists your agent setup with hashes, and no secrets."
            panel.appearance = self?.currentAppearance?()

            Activation.activateSelf()
            let response = panel.runModal()
            completion(response == .OK ? panel.url : nil)
            self?.reopenPanel?()
        }
    }

    /// Library > Compare…: an Open dialog for one file of the given types.
    func chooseFile(allowedExtensions: [String], completion: @escaping (URL?) -> Void) {
        DispatchQueue.main.async { [weak self] in
            let panel = NSOpenPanel()
            panel.canChooseFiles = true
            panel.canChooseDirectories = false
            panel.allowsMultipleSelection = false
            let types = allowedExtensions.compactMap { UTType(filenameExtension: $0) }
            if !types.isEmpty { panel.allowedContentTypes = types }
            panel.prompt = "Compare"
            panel.message = "Choose a Keel lockfile (keel-lock.json) to compare with this Mac."
            panel.appearance = self?.currentAppearance?()

            Activation.activateSelf()
            let response = panel.runModal()
            completion(response == .OK ? panel.url : nil)
            self?.reopenPanel?()
        }
    }

    func revealInFinder(path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    func jump(to target: JumpTarget, pid: Int32) -> Bool {
        TerminalLauncher.jump(to: target, pid: pid)
    }

    func openTerminal(_ launch: TerminalLaunch) {
        TerminalLauncher.openTerminal(launch)
    }

    func openTerminal(_ launch: TerminalLaunch, completion: @escaping (Bool) -> Void) {
        TerminalLauncher.openTerminal(launch, completion: completion)
    }

    func isITerm2Installed() -> Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: TerminalApp.iterm2.bundleId) != nil
    }

    func runningEditors() -> [EditorApp] {
        EditorApp.known.filter { editor in
            !NSRunningApplication.runningApplications(withBundleIdentifier: editor.bundleId).isEmpty
        }
    }

    /// Graceful quit (`terminate()`, like Cmd-Q), then a check every half second for up to a minute
    /// that the app is gone, then NSWorkspace opens it again. An app that asks about unsaved files
    /// simply takes longer. If it never quits, it is left alone and `completion(false)` says so.
    func restartEditor(_ editor: EditorApp, completion: @escaping (Bool) -> Void) {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: editor.bundleId)
        guard let app = running.first, let url = app.bundleURL else {
            completion(false)
            return
        }
        _ = app.terminate()
        waitForExit(of: app, appURL: url, attempts: 0, completion: completion)
    }

    private func waitForExit(of app: NSRunningApplication, appURL: URL, attempts: Int,
                             completion: @escaping (Bool) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            if app.isTerminated {
                NSWorkspace.shared.openApplication(at: appURL,
                                                   configuration: NSWorkspace.OpenConfiguration(),
                                                   completionHandler: nil)   // explicit nil: avoids the async overload
                completion(true)
            } else if attempts >= 120 {
                completion(false)
            } else {
                self?.waitForExit(of: app, appURL: appURL, attempts: attempts + 1, completion: completion)
            }
        }
    }

    func copyToClipboard(_ text: String) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(text, forType: .string)
    }

    func openURL(_ url: URL) {
        // Only https addresses are ever opened (the model checks them too).
        guard url.scheme?.lowercased() == "https" else { return }
        NSWorkspace.shared.open(url)
    }

    func terminalTabTitles(host: String, completion: @escaping ([String: TerminalTab]?) -> Void) {
        TerminalTitleReader.read(host: host, completion: completion)
    }

    func prepareNotifications() {
        notifier.prepare()
    }

    func requestNotificationPermission(completion: @escaping (NotificationPermission) -> Void) {
        notifier.requestAuthorization(completion: completion)
    }

    func notificationStatus(completion: @escaping (NotificationStatus) -> Void) {
        notifier.checkStatus(completion: completion)
    }

    var lastNotificationStatus: NotificationStatus? { notifier.lastStatus }

    func sendTestNotification(completion: @escaping (NotificationTestResult) -> Void) {
        notifier.sendTest(completion: completion)
    }

    /// System Settings > Notifications. `?id=` asks for Keel's own page (macOS 13 and later open it; an older or
    /// unknown answer still lands on the Notifications list).
    func openNotificationSettings() {
        var address = "x-apple.systempreferences:com.apple.Notifications-Settings.extension"
        if let id = Bundle.main.bundleIdentifier, !id.isEmpty { address += "?id=" + id }
        guard let url = URL(string: address) else { return }
        NSWorkspace.shared.open(url)
    }

    /// Privacy & Security > Files and Folders, where Keel's switches for Desktop, Documents, Downloads and
    /// volumes are (macOS 13 and later understand this address).
    func openFilesAndFoldersSettings() {
        guard let url = URL(string: FolderAccessRules.settingsAddress) else { return }
        NSWorkspace.shared.open(url)
    }

    var ownBundleIdentifier: String? {
        guard let id = Bundle.main.bundleIdentifier, !id.isEmpty else { return nil }
        return id
    }

    /// `tccutil reset <service> <bundle id>` for Keel's own bundle id only (read here, never passed in), with an
    /// argument array (no shell). Resetting a user-level privacy service (Desktop, Documents, Downloads,
    /// removable and network volumes) for one's own app needs no admin rights. After it, macOS shows its
    /// "Keel would like to access files in your Desktop folder" prompt again at Keel's next read there.
    /// Note for development: an ad-hoc signed build is a new identity after each rebuild, so TCC may treat it as a
    /// new app (it asks again anyway, and a reset may find nothing to clear for it).
    func resetFolderAccess(service: String, completion: @escaping (String?) -> Void) {
        guard let args = FolderAccessRules.resetArguments(service: service, bundleId: ownBundleIdentifier) else {
            completion("Keel can only ask again when it runs as an app")
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Shell.run(executable: FolderAccessRules.tccutilPath, args: args, timeout: 10, mergeStderr: true)
            let failure: String? = result.ok ? nil
                : FolderAccessRules.resetFailureText(exitCode: result.exitCode, output: result.stdout,
                                                     timedOut: result.timedOut)
            DispatchQueue.main.async { completion(failure) }
        }
    }

    func notify(id: String, title: String, body: String, cooldown: TimeInterval) {
        notifier.notify(id: id, title: title, body: body, cooldown: cooldown)
    }

    func notifyLeftovers(id: String, title: String, body: String, cooldown: TimeInterval) {
        notifier.notify(id: id, title: title, body: body, cooldown: cooldown, category: Notifier.leftoversCategory)
    }

    func notifyIdle(id: String, title: String, body: String, cooldown: TimeInterval) {
        notifier.notify(id: id, title: title, body: body, cooldown: cooldown, category: Notifier.idleCategory)
    }

    func notifySleep(id: String, title: String, body: String, cooldown: TimeInterval) {
        notifier.notify(id: id, title: title, body: body, cooldown: cooldown, category: Notifier.sleepCategory)
    }

    func notifyLimitPause(id: String, title: String, body: String, cooldown: TimeInterval) {
        notifier.notify(id: id, title: title, body: body, cooldown: cooldown, category: Notifier.limitPauseCategory)
    }

    func notifyAsk(id: String, title: String, body: String, canAllow: Bool) {
        notifier.notify(id: id, title: title, body: body, cooldown: 0,
                        category: canAllow ? Notifier.askCategory : Notifier.askReviewCategory)
    }

    func removeNotification(id: String) {
        notifier.remove(id: id)
    }

    /// Tells VoiceOver (if it is running) to say `text` now. High priority, so it is not dropped behind other speech.
    func announce(_ text: String) {
        guard NSWorkspace.shared.isVoiceOverEnabled, let element = NSApp else { return }
        NSAccessibility.post(element: element, notification: .announcementRequested,
                             userInfo: [.announcement: text,
                                        .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    /// Any screen that is not the built-in display counts as external. Each NSScreen carries its
    /// CGDirectDisplayID under the "NSScreenNumber" key of its device description.
    func hasExternalDisplay() -> Bool {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        for screen in NSScreen.screens {
            guard let number = screen.deviceDescription[key] as? NSNumber else { continue }
            let displayID = CGDirectDisplayID(number.uint32Value)
            if CGDisplayIsBuiltin(displayID) == 0 { return true }
        }
        return false
    }

    /// Observes "the Mac is about to sleep" and "the Mac woke up" on NSWorkspace's notification center
    /// (not the default one: workspace notifications are posted there). Both blocks run on the main
    /// queue. The tokens are kept so `stopSleepWatch` can remove them.
    func startSleepWatch(onWillSleep: @escaping () -> Void, onDidWake: @escaping () -> Void) {
        stopSleepWatch()
        let center = NSWorkspace.shared.notificationCenter
        willSleepObserver = center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil,
                                               queue: OperationQueue.main) { _ in onWillSleep() }
        didWakeObserver = center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil,
                                             queue: OperationQueue.main) { _ in onDidWake() }
    }

    func stopSleepWatch() {
        let center = NSWorkspace.shared.notificationCenter
        if let token = willSleepObserver { center.removeObserver(token) }
        if let token = didWakeObserver { center.removeObserver(token) }
        willSleepObserver = nil
        didWakeObserver = nil
    }

    deinit {
        stopSleepWatch()
        stopLegacyAppWatch()
    }

    /// Opens the folder in Terminal.app by handing the folder URL to the app. This is a plain
    /// "open with", so macOS asks for no Automation permission.
    func openFolderInTerminal(path: String) -> Bool {
        // Only a folder: Terminal RUNS a file it is asked to open (a script, a .command).
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), isFolder.boolValue else {
            return false
        }
        guard let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else {
            return false
        }
        NSWorkspace.shared.open([URL(fileURLWithPath: path, isDirectory: true)],
                                withApplicationAt: terminal,
                                configuration: NSWorkspace.OpenConfiguration(),
                                completionHandler: nil)   // explicit nil: avoids picking the async overload
        return true
    }

    /// The bundle identifier from the Info.plist of the app at `path`.
    func bundleIdentifier(atPath path: String) -> String? {
        guard let id = Bundle(path: path)?.bundleIdentifier, !id.isEmpty else { return nil }
        return id
    }

    /// The pid macOS lists for the app: among the running apps with this bundle identifier (never Keel
    /// itself), the one that runs from the same .app folder, else the only one. nil when none matches.
    func runningAppPid(bundleId: String?, bundlePath: String) -> Int32? {
        guard let id = bundleId, !id.isEmpty else { return nil }
        let ownPid = ProcessInfo.processInfo.processIdentifier
        let found = NSRunningApplication.runningApplications(withBundleIdentifier: id).filter { app in
            !app.isTerminated && app.processIdentifier != ownPid
        }
        if let same = found.first(where: { $0.bundleURL?.path == bundlePath }) { return same.processIdentifier }
        return found.count == 1 ? found[0].processIdentifier : nil
    }

    /// The running app with exactly this pid (never Keel itself), nil when gone or not an app.
    private func runningApp(pid: Int32?) -> NSRunningApplication? {
        guard let pid = pid, pid != ProcessInfo.processInfo.processIdentifier,
              let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated else { return nil }
        return app
    }

    /// `terminate()` only asks, like Cmd-Q. Only the main process Keel checked is asked.
    func askToQuit(_ target: AppQuitTarget) -> AppSignalResult {
        guard let running = runningApp(pid: target.mainPid) else { return .notFound }
        return running.terminate() ? .sent : .refused
    }

    /// Whether the main process Keel asked is still running (not any other instance of the app).
    func isRunning(_ target: AppQuitTarget) -> Bool {
        runningApp(pid: target.mainPid) != nil
    }

    /// `forceTerminate()` ends the app without asking. Only the exact main process Keel checked.
    func forceQuit(_ target: AppQuitTarget) -> AppSignalResult {
        guard let running = runningApp(pid: target.mainPid) else { return .notFound }
        return running.forceTerminate() ? .sent : .refused
    }

    /// Copies of the old Tend app (before v0.9.0). Keel's own process is never listed.
    func legacyAppInstances() -> (running: [MigrationRules.LegacyAppInstance], installed: [String]) {
        let id = MigrationRules.legacyBundleId
        let ownPid = ProcessInfo.processInfo.processIdentifier
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: id)
            .filter { !$0.isTerminated && $0.processIdentifier != ownPid }
            .map { MigrationRules.LegacyAppInstance(pid: $0.processIdentifier, bundlePath: $0.bundleURL?.path ?? "") }
        let installed = NSWorkspace.shared.urlsForApplications(withBundleIdentifier: id)
            .map { $0.path }
            .filter { FileManager.default.fileExists(atPath: $0) }
        return (running, installed)
    }

    /// Launch and quit of the old app, from NSWorkspace's notification center (workspace notifications
    /// are not posted on the default one). The handler runs on the main queue.
    func startLegacyAppWatch(_ handler: @escaping (_ running: Bool) -> Void) {
        stopLegacyAppWatch()
        let center = NSWorkspace.shared.notificationCenter
        func isLegacyApp(_ note: Notification) -> Bool {
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            return app?.bundleIdentifier == MigrationRules.legacyBundleId
        }
        legacyLaunchObserver = center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil,
                                                  queue: OperationQueue.main) { note in
            if isLegacyApp(note) { handler(true) }
        }
        legacyQuitObserver = center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil,
                                                queue: OperationQueue.main) { note in
            if isLegacyApp(note) { handler(false) }
        }
    }

    func stopLegacyAppWatch() {
        let center = NSWorkspace.shared.notificationCenter
        if let token = legacyLaunchObserver { center.removeObserver(token) }
        if let token = legacyQuitObserver { center.removeObserver(token) }
        legacyLaunchObserver = nil
        legacyQuitObserver = nil
    }

    var loginItemStatus: LoginItemStatus { LoginItem.status }

    func setLoginItem(enabled: Bool) -> LoginItemResult {
        enabled ? LoginItem.enable() : LoginItem.disable()
    }

    func healLoginItem(wantsOpenAtLogin: Bool, storedPath: String?, storedStamp: String?) -> LoginItemResult? {
        LoginItem.heal(wantsOpenAtLogin: wantsOpenAtLogin, storedPath: storedPath, storedStamp: storedStamp)
    }

    var loginItemBuildStamp: String? { LoginItem.buildStamp }

    func openLoginItemsSettings() {
        LoginItem.openSystemSettings()
    }

    func openFolder(path: String) {
        NSWorkspace.shared.open(URL(fileURLWithPath: path, isDirectory: true))
    }

    func quit() {
        NSApp.terminate(nil)
    }

    /// The macOS admin password prompt and one command as root (lid-closed mode only; see
    /// PrivilegedRunner). A child process, so the main thread never waits; the completion comes back on
    /// the main thread.
    func runAdminShell(_ command: String, prompt: String, completion: @escaping (Result<Void, AdminError>) -> Void) {
        PrivilegedRunner.run(command: command, prompt: prompt, completion: completion)
    }

    func cancelAdminShell() {
        PrivilegedRunner.cancel()
    }
}
