// MemoryViewModel.swift
// Layer: Features (view model for the "Memory" tab).
// Prepares display-ready values: the by-owner memory bar, what agents left running, agent and app groups.
// All words are plain ("Left running by agents", "connected tools", "Memory is fine"); the technical names
// live in tooltips and under "Details" (see MemoryWords).
// UI state is not in the views: which groups are expanded lives in PanelUIState (see there), so it survives the panel closing.
// Row building is in MemoryViewModel+Rows.swift, intents and confirm cards in +Intents.swift.
import Foundation
import Combine
import KeelCore

struct LeakCardModel: Identifiable {
    var id: Int32
    var pid: Int32
    var title: String
    var detail: String
    var textBeforeCommand: String
    var command: String
    var textAfterCommand: String
}

final class MemoryViewModel: ObservableObject {
    let app: AppModel
    private var forwarder: ChangeForwarder?

    /// Ids of the groups that are open ("agent:123", "app:Cursor", "origin:Terminal"). Stored in
    /// `PanelUIState` so the open groups survive the panel closing; changing it re-renders this screen.
    var expanded: Set<String> {
        get { app.panelUI.expandedGroups }
        set {
            objectWillChange.send()
            app.panelUI.expandedGroups = newValue
        }
    }

    /// The order of the app groups, decided when the panel first draws and then kept for as long as
    /// this view model lives (one panel open). Sizes change every refresh; without this the groups
    /// would swap places under the mouse. A new open starts again from the biggest first.
    private var aiAppOrder: [String] = []
    private var otherAppOrder: [String] = []
    /// The (up to) 4 apps that get a legend colour in the by-owner bar, chosen when the panel first
    /// draws and kept while they exist, like `aiAppOrder`. A new open starts again from the biggest.
    private var ownerRankOrder: [String] = []
    /// How many "Other apps" are shown.
    private static let otherAppLimit = 5

    init(app: AppModel) {
        self.app = app
        self.forwarder = ChangeForwarder(from: app, to: objectWillChange)
    }

    var report: ProcessReport { app.report }
    var isStopping: Bool { app.isStoppingProcesses }

    /// The one plain line under the top of the tab.
    var subtitle: String { PanelTab.memory.subtitle ?? "" }

    /// The quiet last line: "Keel itself uses 59 MB memory · 37 MB on disk" (the Settings footer's numbers).
    var keelSelfLine: String {
        var line = "Keel itself uses \(Fmt.bytes(app.selfMemory)) memory"
        if let storage = app.selfStorage { line += " \u{00B7} \(Fmt.bytes(storage.totalBytes)) on disk" }
        return line
    }

    /// Its tooltip: what the memory counts and where the disk use is.
    var keelSelfDetail: String {
        var parts = ["Keel\u{2019}s own process, measured like any app\u{2019}s"]
        if let s = app.selfStorage {
            parts.append("app \(Fmt.bytes(s.appBytes)), data \(Fmt.bytes(s.dataBytes))"
                         + (s.cacheBytes > 0 ? ", cache \(Fmt.bytes(s.cacheBytes))" : ""))
        }
        return parts.joined(separator: ". ") + "."
    }

    // MARK: - Overview

    var overview: OverviewModel {
        let m = app.memory
        let total = Double(max(m.total, 1))
        let allApps = (report.aiApps + report.otherApps).map { (name: $0.name, bytes: $0.bytes) }
        // A leftover inside an agent's tree is already part of that agent's total; take it out so it
        // is counted once, as a Leftover. Editor chats left behind count as left running, not as agents.
        let agentBytes = listedAgents.reduce(UInt64(0)) {
            $0 + ($1.totalBytes > $1.leftoverBytes ? $1.totalBytes - $1.leftoverBytes : 0)
        }
        let leftoverBytes = leftBehindBytes
            + report.leftovers.filter { !$0.isZombie }.reduce(UInt64(0)) { $0 + $1.footprint }
        let owners = MemoryBreakdown.segments(apps: allApps, agentBytes: agentBytes,
                                              leftoverBytes: leftoverBytes, used: m.used,
                                              rankOrder: frozenRankOrder(allApps))
        let segments = owners.map { o in
            OwnerSegmentModel(name: Self.ownerName(o), fraction: Double(o.bytes) / total,
                              bytesText: Fmt.bytes(o.bytes), swatch: Self.swatch(o.kind))
        }
        return OverviewModel(
            pressureWord: m.pressure.plainWord, pressureTone: pressureTone,
            usedNumber: Fmt.gigabytesNumber(m.used), usedRest: " of \(Fmt.ramSize(m.total)) used",
            segments: segments,
            caption: MemoryBreakdown.captionLine(app: m.app, wired: m.wired, compressed: m.compressed,
                                                 cached: m.cached, swap: m.swapUsed))
    }

    /// The legend apps in a steady order: the ones already chosen stay (while they exist), free
    /// places are filled with the biggest apps not yet chosen.
    private func frozenRankOrder(_ all: [(name: String, bytes: UInt64)]) -> [String] {
        let present = Set(all.filter { $0.bytes > 0 }.map { $0.name })
        var kept = ownerRankOrder.filter { present.contains($0) }
        for app in MemoryBreakdown.largest(all) where kept.count < MemoryBreakdown.maxApps && !kept.contains(app.name) {
            kept.append(app.name)
        }
        ownerRankOrder = kept
        return kept
    }

    var pressureTone: Tone {
        switch app.memory.pressure {
        case .normal: return .good
        case .warning: return .warn
        case .critical: return .crit
        }
    }

    /// The legend word for an owner of memory. The engine's name for the striped segment is "Leftovers";
    /// the screen says what it means.
    static func ownerName(_ owner: OwnerSegment) -> String {
        owner.kind == .leftovers ? "Left running" : owner.name
    }

    static func swatch(_ kind: OwnerKind) -> Swatch {
        switch kind {
        case .app(let rank): return .category(rank)
        case .agents: return .agents
        case .leftovers: return .leftovers
        case .other: return .other
        }
    }

    // MARK: - Leak alerts

    var leakCards: [LeakCardModel] {
        app.leakAlerts.map { alert in
            // The advice depends on the tool: Claude Code and Codex can resume a conversation, others cannot.
            let advice = LeakAdvice.forKind(alert.kind)
            return LeakCardModel(
                id: alert.pid, pid: alert.pid,
                title: "\(alert.name) is growing fast",
                detail: "Up \(Fmt.bytes(alert.growthBytes)) in \(LeakDetector.windowPhrase) · now \(Fmt.bytes(alert.currentBytes))",
                textBeforeCommand: advice.before,
                command: advice.command,
                textAfterCommand: advice.after)
        }
    }

    // MARK: - Agent groups

    /// The agent sessions listed under "AI agents": every session but the editor chats left behind (those are one
    /// group per editor under "Left running by agents", MemoryViewModel+LeftBehind.swift).
    var listedAgents: [AgentSession] {
        let left = app.leftBehindKeys
        guard !left.isEmpty else { return report.agents }
        return report.agents.filter { !left.contains($0.sessionKey) }
    }

    var agentGroups: [GroupModel] {
        let agents = listedAgents
        let biggest = Double(max(agents.map { $0.totalBytes }.max() ?? 1, 1))
        let leaking = Set(app.leakAlerts.map { $0.pid })

        let now = Date()
        return agents.map { agent -> GroupModel in
            let details = app.sessionDetails[SessionActivity.key(pid: agent.pid, startSec: agent.startSec)]
            let folder = agent.folderName
            let name = details?.title
            // First line: the session's name (its terminal tab title) when it has one, else the folder.
            let title = SessionLabelRules.titleLine(name: name, folder: folder)

            // The account, named as on the Now tab and in the menu bar (one rule, `claudeAccountName`): its account's
            // name with two or more accounts, nothing with one, the folder's own name for a folder no account owns.
            var profile: String?
            if agent.kind == .claudeCode {
                profile = app.claudeAccountName(forFolder: agent.configDir ?? "")
            }
            // The model comes from the assembled session (the status line); the scan has no status line.
            let model = app.sessions.first { $0.pid == agent.pid && $0.startSec == agent.startSec }?.model
            var mcp: String?
            if !agent.mcpChildren.isEmpty {
                mcp = MemoryWords.connectedTools(agent.mcpChildren.count)
            }
            let age = Fmt.duration(now.timeIntervalSince(Date(timeIntervalSince1970: TimeInterval(agent.startSec))))
            // "dunder · Claude Code · Work · Opus 4.1 · iTerm2 · feat/login · 2 h · 3 connected tools": the
            // folder only when the first line shows a name instead; missing parts are left out; the least
            // useful part (the tool count, which the open group lists anyway) is last, so a cut loses it first.
            // An editor's chat panel reads "Claude Code in Cursor" (the host is then not repeated); a session whose
            // app let go of it says "detached" right after the tool.
            let target = app.jumpTarget(for: agent)
            let tool = HostRules.toolInHost(tool: agent.kind.label, host: agent.hostInfo) ?? agent.kind.label
            let hostPart: String? = agent.hostInfo?.isEditorChat == true ? nil : agent.hostInfo.map { HostRules.label($0) }
            let subtitle = SessionLabelRules.subtitle([name == nil ? nil : folder, tool, JumpText.detachedWord(target),
                                                       profile, model, hostPart, details?.branch, age, mcp])

            let id = "agent:\(agent.pid)"
            let isOpen = expanded.contains(id)
            let isLeaking = leaking.contains(agent.pid)
            let tone: Tone = isLeaking ? .crit : sizeTone(agent.totalBytes)
            let flag: String? = isLeaking ? "growing fast" : sizeFlag(tone)
            var fullText = flag == nil ? title + "\n" + subtitle : title + "\n" + (flag ?? "") + " · " + subtitle
            // The session's subagents (type, running for, last step, current tool), one line each.
            let subagentLines = SubagentText.detailLines(
                app.subagentReports(forSessionKey: SessionActivity.key(pid: agent.pid, startSec: agent.startSec)), now: now)
            if !subagentLines.isEmpty { fullText += "\n" + subagentLines.joined(separator: "\n") }
            // The Jump icon only when there is somewhere to jump to (KeelCore `JumpTargetRules`, the Now tab's rule).
            var jump: GroupJumpModel?
            if target.hasTarget {
                jump = GroupJumpModel(help: JumpText.help(target, host: agent.hostInfo))
            } else if let reason = target.noTargetReason {
                // No icon: the tooltip says why there is nothing to bring forward.
                fullText += "\n" + JumpText.noTargetHelp(reason)
            }
            return GroupModel(
                id: id, title: title, subtitle: subtitle,
                flag: flag, bytesText: Fmt.bytes(agent.totalBytes),
                bytesTone: tone,
                fraction: Double(agent.totalBytes) / biggest, swatch: .agents, isExpanded: isOpen,
                rows: isOpen ? agent.members.map { memberRow($0) } : [],
                moreText: moreText(agent.hiddenCount),
                action: stopAllAction(agent.members, extra: agent.hiddenTargets, what: "this session"),
                help: fullText, jump: jump)
        }
    }

    // MARK: - App groups

    var aiAppGroups: [GroupModel] { appGroups(orderedApps().ai) }
    var otherAppGroups: [GroupModel] { appGroups(orderedApps().others) }

    /// The app groups in a steady order (see `aiAppOrder`). First call: biggest first, and the 5
    /// biggest "other" apps. Later calls keep that order, drop apps that are gone, add new ones at
    /// the end, and keep the same "other" apps while they still exist.
    private func orderedApps() -> (ai: [AppUsage], others: [AppUsage]) {
        func byBytes(_ list: [AppUsage]) -> [AppUsage] {
            list.sorted { a, b in a.bytes != b.bytes ? a.bytes > b.bytes : a.name < b.name }
        }
        let ai = report.aiApps
        let aiNames = Set(ai.map { $0.name })
        var aiKept = aiAppOrder.filter { aiNames.contains($0) }
        for usage in byBytes(ai) where !aiKept.contains(usage.name) { aiKept.append(usage.name) }
        aiAppOrder = aiKept

        let candidates = report.otherApps
        let candidateNames = Set(candidates.map { $0.name })
        var otherKept = otherAppOrder.filter { candidateNames.contains($0) }
        if otherKept.count < Self.otherAppLimit {
            for usage in byBytes(candidates) where otherKept.count < Self.otherAppLimit && !otherKept.contains(usage.name) {
                otherKept.append(usage.name)
            }
        }
        otherAppOrder = otherKept

        func pick(_ names: [String], from list: [AppUsage]) -> [AppUsage] {
            names.compactMap { name in list.first { $0.name == name } }
        }
        return (pick(aiKept, from: ai), pick(otherKept, from: candidates))
    }

    private func appGroups(_ apps: [AppUsage]) -> [GroupModel] {
        let all = (report.aiApps + report.otherApps).map { (name: $0.name, bytes: $0.bytes) }
        let order = frozenRankOrder(all)
        let biggest = Double(max(apps.map { $0.bytes }.max() ?? 1, 1))
        return apps.map { usage -> GroupModel in
            let id = "app:\(usage.name)"
            let isOpen = expanded.contains(id)
            let rank = order.firstIndex(of: usage.name)
            var tone = sizeTone(usage.bytes)
            let isService = usage.name == ReportBuilder.codexServiceGroup
            var subtitle = MemoryWords.processes(usage.processCount)
            var help: String?
            var action: GroupActionModel?
            var flagText: String?
            var extraLine: String?
            var subtitleLines: Int?
            var bulk: GroupBulkModel?
            var shownRows: [ProcessRowModel] = []
            var treeRowModels: [ServiceTreeRowModel] = []
            var more = moreText(usage.hiddenCount)
            if isService {
                // The Codex background service: say who uses it, and offer no stop while it is in use.
                // The tone and "over 4 GB" are for the service's own memory; what it started is explained
                // in the second line and in one row per command.
                let header = serviceHeader(usage, sharedLine: codexServiceLine(fallback: subtitle))
                subtitle = header.subtitle
                extraLine = header.extraLine
                tone = header.tone
                bulk = header.bulk
                subtitleLines = 2
                help = subtitle + (extraLine.map { "\n" + $0 } ?? "") + "\n" + Self.codexServiceHelp
                action = codexServiceInUse
                    ? nil : stopAllAction(usage.members, extra: usage.hiddenTargets, what: "all \(usage.name)")
                if isOpen {
                    shownRows = serviceOwnMembers(usage).map { memberRow($0) }
                    treeRowModels = treeRows(usage)
                }
                // The commands carry their own "and N more"; the group's list has no unlisted rows of its own.
                if !usage.trees.isEmpty { more = nil }
                flagText = header.flag
            } else {
                action = canQuit(usage)
                    ? GroupActionModel(kind: .quitApp, help: "Quit \(usage.name)")
                    : stopAllAction(usage.members, extra: usage.hiddenTargets, what: "all \(usage.name)")
                flagText = sizeFlag(tone)
                if isOpen { shownRows = usage.members.map { memberRow($0) } }
            }
            return GroupModel(
                id: id, title: usage.name, subtitle: subtitle,
                flag: flagText, bytesText: Fmt.bytes(usage.bytes), bytesTone: tone,
                fraction: Double(usage.bytes) / biggest, swatch: rank.map { Swatch.category($0) } ?? Swatch.other,
                isExpanded: isOpen, rows: shownRows,
                moreText: more, action: action, help: help, jump: nil, extraLine: extraLine,
                subtitleLines: subtitleLines, bulk: bulk, treeRows: treeRowModels)
        }
    }

    // MARK: - The Codex background service

    /// What the row's tooltip says about the service.
    static let codexServiceHelp = "Runs the work of your terminal Codex sessions. Stopping it ends their running turns. "
        + "codex app-server daemon stop stops it cleanly."

    /// True when any Codex background service is in use (a session, an app, an open thread ...).
    var codexServiceInUse: Bool {
        report.codexServices.contains { $0.inUse }
    }

    /// The row's second line: who shares the service, or that nothing does.
    /// "Shared by 2 Codex sessions · 3 open threads" or "Not in use · Codex starts it again when needed".
    func codexServiceLine(fallback: String) -> String {
        let services = report.codexServices
        guard !services.isEmpty else { return fallback }
        if !codexServiceInUse { return "Not in use \u{00B7} Codex starts it again when needed" }
        let sessions = report.agents.filter { $0.kind == .codex }.count
        let threads = services.reduce(0) { $0 + $1.openThreads }
        var line: String
        if sessions > 0 {
            line = "Shared by \(sessions) Codex \(sessions == 1 ? "session" : "sessions")"
        } else if services.contains(where: { $0.remoteControl }) {
            line = "Open to other devices"
        } else {
            line = "In use by an app or editor"
        }
        if threads > 0 { line += " \u{00B7} \(threads) open \(threads == 1 ? "conversation" : "conversations")" }
        return line
    }

    /// An app gets a Quit button only when it is a real app with a main process, outside macOS itself:
    /// Finder, the Dock, XPC services and groups of helpers are never offered for quitting (QuitRules).
    func canQuit(_ usage: AppUsage) -> Bool {
        guard let bundle = usage.bundlePath, !LeftoverGuards.isSystemPath(bundle) else { return false }
        let hasMain = usage.mainAppPid != nil
        // The path alone decides most cases; the Info.plist is read only for the apps that pass it.
        guard QuitRules.canOfferQuit(bundlePath: bundle, bundleId: nil, hasMainApp: hasMain) else { return false }
        return QuitRules.canOfferQuit(bundlePath: bundle, bundleId: app.platform.bundleIdentifier(atPath: bundle),
                                      hasMainApp: hasMain)
    }

    /// 2 GB and up turns the number amber, 4 GB and up red (for a single group).
    func sizeTone(_ bytes: UInt64) -> Tone {
        switch MemoryBreakdown.sizeLevel(bytes) {
        case 2: return .crit
        case 1: return .warn
        default: return .neutral
        }
    }

    /// The word that goes with an amber / red size, so the colour is never alone.
    func sizeFlag(_ tone: Tone) -> String? {
        switch tone {
        case .warn: return "over 2 GB"
        case .crit: return "over 4 GB"
        default: return nil
        }
    }

    /// Total memory of all AI agent sessions, shown at the end of the "AI agents" heading.
    var agentsTrailing: String {
        let total = listedAgents.reduce(UInt64(0)) { $0 + $1.totalBytes }
        return total > 0 ? Fmt.bytes(total) : ""
    }

    func moreText(_ hidden: Int) -> String? {
        hidden > 0 ? "and \(hidden) more" : nil
    }
}
