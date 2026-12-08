// AppModel+Actions.swift
// Layer: Features. Cross-screen actions: the confirm step, Jump (a tab, a terminal, an editor window or an app), and
// where a click on a banner leads (`NotificationTarget`, pure and tested in Tests/KeelTests/NotificationTargetTests.swift).
// (Stopping processes lives in AppModel+Stop.swift.) Anything destructive is only reachable through `requestConfirm`.
import Foundation
import KeelCore
import os

extension AppModel {
    /// The confirm card's log. Card titles can name a folder or a session, so they are `.private` in it.
    static let confirmLog = Logger(subsystem: "app.keel.mac", category: "confirm")

    // MARK: - Confirm step

    /// Shows the confirm card. Nothing happens until the user presses the confirm button.
    /// There is one slot. While a card is open a different request is refused and the open card stays, so a
    /// question the person is reading is never swapped for another. A request with the same title as the open
    /// card replaces it (the same question shown again, with fresh details) and is not counted as shown twice.
    /// Accepting or cancelling empties the slot BEFORE the action runs, so a confirm may open a second one
    /// from its own `onConfirm`. Returns whether the card is now the one on screen.
    @discardableResult
    func requestConfirm(_ request: ConfirmRequest) -> Bool {
        if let open = confirm {
            guard open.title == request.title else {
                // The titles can name a folder or a session, so they are private in the log.
                AppModel.confirmLog.notice("ignored the confirm \"\(request.title, privacy: .private)\" because \"\(open.title, privacy: .private)\" is open")
                return false
            }
            confirm = request
            return true
        }
        confirm = request
        if let event = request.shownEvent { track(event) }
        return true
    }

    func acceptConfirm() {
        guard let request = confirm else { return }
        confirm = nil
        request.onConfirm()
    }

    /// The card's second button (`ConfirmRequest.alternateLabel`), when it has one.
    func acceptConfirmAlternate() {
        guard let request = confirm, let action = request.onAlternate else { return }
        confirm = nil
        action()
    }

    func cancelConfirm() {
        if let event = confirm?.cancelEvent { track(event) }
        confirm = nil
    }

    // MARK: - Jump and Finder

    /// What Jump does for a session (KeelCore `JumpTargetRules`): the rows read it for their button and words, and
    /// `jumpToSession` acts on it, so what a row promises is what the click does.
    func jumpTarget(for session: AgentSession) -> JumpTarget {
        JumpTargetRules.target(for: session, home: paths.home)
    }

    /// Brings the tab, terminal, editor window or app that hosts a session to the front and closes the panel. A
    /// session with nothing to jump to does nothing (its row has no button and says why); when the app can't be
    /// found, the panel stays open with a toast.
    func jumpToSession(pid: Int32) {
        guard let session = sessions.first(where: { $0.pid == pid }) ?? report.agents.first(where: { $0.pid == pid }) else {
            showToast(JumpText.failedToast(host: nil), isError: true)
            return
        }
        let target = jumpTarget(for: session)
        guard target.hasTarget else { return }
        if platform.jump(to: target, pid: pid) {
            trackSessionJumped(pid: pid)
            platform.closePanel()
        } else {
            // The panel stays open so the explanation can be read.
            showToast(JumpText.failedToast(host: session.hostInfo), isError: true)
        }
    }

    /// A click on the body of a banner (see Notifier). Returns true when the panel should be shown,
    /// false when another app was brought forward instead. Where each id leads is `NotificationTarget.forId`.
    func openFromNotification(id: String) -> Bool {
        switch NotificationTarget.forId(id, memoryPaused: memoryPause != nil) {
        case .settings:
            showingSettings = true
        case .nowTab:
            selectedTab = .now
            showingSettings = false
        case .memoryTab:
            reviewMemory()
        case .session(let pid, let start):
            // That exact session (same pid and start time) still runs and has somewhere to jump to that was found: go
            // there. A session with nothing to jump to (its app let go of it) opens the Now tab, where its row says so.
            if let session = sessions.first(where: { $0.pid == pid && $0.startSec == start }) {
                let target = jumpTarget(for: session)
                if target.hasTarget, platform.jump(to: target, pid: pid) {
                    trackSessionJumped(pid: pid)
                    platform.closePanel()
                    return false
                }
            }
            selectedTab = .now
            showingSettings = false
        case .panel:
            break
        }
        return true
    }

    func revealInFinder(_ path: String) {
        platform.revealInFinder(path: path)
        platform.closePanel()
    }

    func quitApp() {
        platform.quit()
    }
}

/// Where a click on the body of a banner leads (`AppModel.openFromNotification`). Pure: decided from the id alone
/// (and whether agents are held for memory), so it is tested without a notification centre.
enum NotificationTarget: Equatable {
    /// Settings, where the update line is.
    case settings
    /// The Now tab.
    case nowTab
    /// The Memory tab.
    case memoryTab
    /// The session's terminal when that exact session (same pid and start time) still runs and its app is found;
    /// else the Now tab.
    case session(pid: Int32, startSec: UInt64)
    /// The panel as it is.
    case panel

    ///  - "update:<version>": Settings.
    ///  - "ask:<id>": the Now tab, where the permission request waits for an answer.
    ///  - "needs:<pid>:<start>" and "finished:<pid>:<start>": that session; the Now tab when the id is malformed.
    ///  - "stuck:<pid>:<start>:<agent id>" (a subagent may be stuck): the parent session, like "needs:".
    ///  - "leak:<pid>", "pressure-warning" and "pressure-critical": the Memory tab; but while agents are held for
    ///    memory (the "Agents paused" notification reuses the pressure ids) the Now tab, where Resume now is.
    ///  - "limitreset:<provider>:<folder>" and "limitpause:<target>": the Now tab (the usage rows, the "Paused by
    ///    Keel" block and its Resume button).
    ///  - "credits:<account key>:<window start>" (work moved to usage credits, or stopped): the Now tab, where the
    ///    account card says so.
    ///  - "burn:<pid>:<start>" (a session using its 5-hour limit fast): that session, like "needs:".
    ///  - anything else: the panel as it is.
    static func forId(_ id: String, memoryPaused: Bool) -> NotificationTarget {
        if id.hasPrefix("update:") { return .settings }
        if id.hasPrefix(AskRules.notificationPrefix) { return .nowTab }
        if id.hasPrefix(SubagentText.notificationPrefix) {
            guard let session = SubagentText.session(fromNotificationId: id) else { return .nowTab }
            return .session(pid: session.pid, startSec: session.startSec)
        }
        if id.hasPrefix("needs:") || id.hasPrefix("finished:") || id.hasPrefix(SpendWords.burnPrefix) {
            let parts = id.components(separatedBy: ":")
            guard parts.count == 3, let pid = Int32(parts[1]), let start = UInt64(parts[2]) else { return .nowTab }
            return .session(pid: pid, startSec: start)
        }
        if id.hasPrefix("pressure") && memoryPaused { return .nowTab }
        if id.hasPrefix("leak:") || id.hasPrefix("pressure") { return .memoryTab }
        if id.hasPrefix("limitreset:") || id.hasPrefix("limitpause:") || id.hasPrefix(SpendWords.creditsPrefix) {
            return .nowTab
        }
        return .panel
    }
}
