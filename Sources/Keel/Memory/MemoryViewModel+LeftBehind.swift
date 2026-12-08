// MemoryViewModel+LeftBehind.swift
// Layer: Features. Editor chats left behind (KeelCore LeftBehindRules, in AppModel.leftBehind) on the Memory tab: one
// group per editor at the top of "Left running by agents" ("Left behind by Cursor" over "49 Claude Code chats · quiet
// 12 h"), one row per chat when open, one stop icon for the whole group and one per chat. Both go through a confirm
// card with one line per chat (size, folder, quiet time). The card is calm when the editor let go of every chat, and
// destructive-styled as soon as one may still be open in a tab. These sessions are left out of "AI agents" and of the
// agents' part of the memory bar (they count as left running there). With "Stop chats editors left behind" on, one calm
// line under the groups says what Keel stopped by itself.
import Foundation
import KeelCore

extension MemoryViewModel {

    /// The left-behind groups, by editor name.
    var leftBehindGroupsCore: [LeftBehindGroup] {
        LeftBehindRules.groups(app.leftBehind)
    }

    /// What "Stop chats editors left behind" stopped since Keel started: "Keel stopped 12 chats Cursor left behind ·
    /// 2.4 GB freed". nil when it stopped nothing (or is off).
    var leftBehindStoppedNote: String? {
        LeftBehindText.autoStopLine(app.leftBehindStopped)
    }

    /// Memory of every left-behind chat (moved from "AI agents" to "Left running" in the memory bar).
    var leftBehindBytes: UInt64 {
        app.leftBehind.reduce(UInt64(0)) { $0 + $1.bytes }
    }

    /// One group per editor for "Left running by agents". `biggest` scales the group bars with the other groups.
    func leftBehindGroups(biggest: Double) -> [GroupModel] {
        leftBehindGroupsCore.map { group -> GroupModel in
            let isOpen = expanded.contains(group.id)
            return GroupModel(
                id: group.id, title: LeftBehindText.groupTitle(host: group.host),
                subtitle: LeftBehindText.groupSubtitle(group),
                flag: nil, bytesText: Fmt.bytes(group.bytes), bytesTone: .neutral,
                fraction: Double(group.bytes) / max(biggest, 1), swatch: .leftovers, isExpanded: isOpen,
                rows: isOpen ? group.sessions.map { leftBehindRow($0) } : [],
                moreText: nil,
                action: GroupActionModel(kind: .stopAll, help: LeftBehindText.groupStopHelp(group)))
        }
    }

    /// One chat: its folder, a pill ("Left behind" or "Quiet"), its size and what Keel knows ("Cursor reloaded or
    /// closed its window · quiet 12 h"). Details: the folder's path.
    private func leftBehindRow(_ chat: LeftBehindSession) -> ProcessRowModel {
        var details: [String] = []
        if let cwd = chat.cwd, !cwd.isEmpty { details.append(Self.homeShortened(cwd, home: app.paths.home)) }
        details.append("\(chat.kind.label) \u{00B7} \(MemoryWords.processes(chat.targets.count))")
        return ProcessRowModel(
            id: chat.pid, name: chat.folderName, nameIsCommand: false,
            tagText: LeftBehindText.tag(chat.certainty),
            tagTone: chat.certainty.isCertain ? .warn : .neutral,
            memoryText: Fmt.bytes(chat.bytes),
            summaryLine: LeftBehindText.rowLine(chat),
            detailLines: details,
            commandShort: "", commandFull: "",
            canStop: true,
            stopHelp: LeftBehindText.rowStopHelp(chat),
            showsLock: false, lockHelp: "")
    }

    /// "~/code/dunder" for a folder inside the home folder.
    static func homeShortened(_ path: String, home: String) -> String {
        guard !home.isEmpty, home != "/" else { return path }
        if path == home { return "~" }
        if path.hasPrefix(home + "/") { return "~" + String(path.dropFirst(home.count)) }
        return path
    }

    /// The stop icon of a group ("editor:<host>", every chat of that editor) or of one chat (`key`). A confirm card
    /// first: "Stop 12 Claude Code chats left behind by Cursor?". At the confirm, only chats that are STILL left behind
    /// are stopped (one that was used again since the card opened is left alone).
    func requestStopLeftBehind(host: String, key: String? = nil) {
        let chats = app.leftBehindChats(host: host).filter { key == nil || $0.key == key }
        let ownPid = ProcessInfo.processInfo.processIdentifier
        let targets = StopPlan.stoppable(chats.flatMap { $0.targets }, ownPid: ownPid)
        guard !chats.isEmpty, !targets.isEmpty else { return }
        let keys = Set(chats.map { $0.key })
        let scope: AnalyticsStopScope = key == nil ? .origin : .session
        app.requestConfirm(ConfirmRequest(
            title: LeftBehindText.confirmTitle(chats, host: host),
            message: LeftBehindText.confirmBody(chats, host: host),
            details: ConfirmRequest.listDetails(chats.map { LeftBehindText.detailLine($0) },
                                                extra: [MemoryWords.stopMechanics]),
            confirmLabel: LeftBehindText.confirmLabel(count: chats.count),
            onConfirm: { [app = self.app] in
                // Still left behind now (a chat used again since the card opened drops out of the list).
                let still = app.leftBehind.filter { keys.contains($0.key) }
                let now = StopPlan.stoppable(still.flatMap { $0.targets }, ownPid: ownPid)
                guard !now.isEmpty else {
                    app.showToast("Nothing was stopped: those chats are no longer left behind.")
                    return
                }
                app.stopTargets(now, scope: scope)
            },
            isDestructive: chats.contains { $0.certainty == .likely },
            shownEvent: .stopConfirmShown(scope: scope, count: targets.count),
            cancelEvent: .stopCancelled(scope: scope)))
    }

    /// The left-behind chat whose root is `pid`, if any (a row's stop icon).
    func leftBehindChat(pid: Int32) -> LeftBehindSession? {
        app.leftBehind.first { $0.pid == pid }
    }
}
