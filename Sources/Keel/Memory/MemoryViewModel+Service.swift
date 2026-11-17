// MemoryViewModel+Service.swift
// Layer: Features. The Codex background service group on the Memory tab: what its header says, one row
// per command it started (a "command tree"), and the stop flows for one tree and for all idle trees.
//
// The service is shared by every terminal Codex session. What it started (dev servers, installs, MCP
// servers ...) is explained here instead of being listed as a pile of "Process" rows:
//   header   "Shared by 1 Codex session · 1 open thread" and
//            "Service 321 MB · 3 dev servers 9.6 GB (idle 3 h) · 2 MCP servers 70 MB"
//   rows     "Dev server · :3241", the folder with ~, "3.3 GB · 3 processes", "Started by Codex in dunder"
//   stop     one stop icon per tree, and one text button "Stop 3 idle dev servers · 9.6 GB"; both open a
//            confirm card that lists every tree, and stop through AppModel.stopTargets (SIGTERM first,
//            identity re-checked, Force quit offered for survivors).
// Never in the bulk list: the service itself, MCP servers and other helpers the service started itself,
// a command that a running Codex call waits for, a tree with a protected process inside, and anything that
// is not an idle dev server or a stuck install started by a Codex tool call (CommandTreeRules.bulkTrees).
// The confirm step looks the trees up again in the current report (stopTreesNow).
import Foundation
import KeelCore

extension MemoryViewModel {

    // MARK: - Reading the report

    /// The command trees of the Codex background service, oldest first.
    var serviceTrees: [CommandTree] {
        var out: [CommandTree] = []
        for usage in report.aiApps + report.otherApps where usage.name == ReportBuilder.codexServiceGroup {
            out.append(contentsOf: usage.trees)
        }
        return out
    }

    private var idleThreshold: TimeInterval { app.config.idleThresholdSeconds }

    /// Label of the session behind each Codex conversation, by the lowercased thread id.
    func codexSessionLabels() -> [String: CodexSessionLabel] {
        var out: [String: CodexSessionLabel] = [:]
        for (thread, key) in app.codexThreadOwners {
            var found: AgentSession?
            for session in app.sessions where SessionActivity.key(pid: session.pid, startSec: session.startSec) == key {
                found = session
                break
            }
            guard let session = found else { continue }
            let details = app.sessionDetails[key]
            out[thread] = CodexSessionLabel(folder: session.folderName, title: details?.title, branch: details?.branch)
        }
        return out
    }

    /// "Started by Codex in dunder · Fix login" (see CodexStartedBy). An MCP server or other helper is
    /// started by the service itself, not by a conversation.
    private func startedByText(_ tree: CommandTree, labels: [String: CodexSessionLabel]) -> String {
        if tree.isServiceOwned { return "Started by the Codex helper itself" }
        return CodexStartedBy.text(threadId: tree.threadId, sessions: labels)
    }

    private func folderText(_ tree: CommandTree) -> String? {
        guard let folder = tree.folder, !folder.isEmpty else { return nil }
        return CommandTreeRules.tildePath(folder, home: app.paths.home)
    }

    // MARK: - The header

    /// What the header of the service group says.
    struct ServiceHeader {
        var subtitle: String
        var extraLine: String?
        var tone: Tone
        var flag: String?
        var bulk: GroupBulkModel?
    }

    /// - sharedLine: the first line ("Shared by 1 Codex session · 1 open thread").
    func serviceHeader(_ usage: AppUsage, sharedLine: String) -> ServiceHeader {
        let trees = usage.trees
        let own = CodexServiceBreakdown.serviceBytes(total: usage.bytes, trees: trees)
        // The red tone and "over 4 GB" are for the service's own memory. What it started is explained
        // separately, so the bar stays neutral and a word says where the memory is.
        let tone = sizeTone(own)
        var subtitle = sharedLine
        if tone == .neutral, let mostly = CodexServiceBreakdown.mostlyWord(total: usage.bytes, trees: trees) {
            subtitle = mostly + " \u{00B7} " + sharedLine
        }
        var extra: String?
        if !trees.isEmpty {
            extra = CodexServiceBreakdown.line(serviceBytes: own, trees: trees, thresholdSeconds: idleThreshold)
        }
        var bulk: GroupBulkModel?
        let listed = CommandTreeRules.bulkTrees(trees, thresholdSeconds: idleThreshold)
        if let label = CommandTreeRules.bulkLabel(for: listed) {
            bulk = GroupBulkModel(label: label,
                                  help: "Review the quiet dev servers and stuck installs the Codex helper started. Nothing stops until you confirm.")
        }
        return ServiceHeader(subtitle: subtitle, extraLine: extra, tone: tone, flag: sizeFlag(tone), bulk: bulk)
    }

    // MARK: - The rows

    /// The service's own processes (the service and its updater): everything that is not inside a tree.
    func serviceOwnMembers(_ usage: AppUsage) -> [ProcMember] {
        var inTrees = Set<Int32>()
        for tree in usage.trees { inTrees.formUnion(tree.processPids) }
        return usage.members.filter { !inTrees.contains($0.pid) }
    }

    func treeRows(_ usage: AppUsage) -> [ServiceTreeRowModel] {
        let labels = codexSessionLabels()
        return usage.trees.map { treeRow($0, labels: labels) }
    }

    /// The tree pill says "quiet 3 h" in the engine's words; the screen says "quiet for 3 h".
    private static func quietWords(_ text: String) -> String {
        text.hasPrefix("quiet ") ? "quiet for " + text.dropFirst("quiet ".count) : text
    }

    private func treeRow(_ tree: CommandTree, labels: [String: CodexSessionLabel]) -> ServiceTreeRowModel {
        let isOpen = expanded.contains(tree.viewId)
        let ownPid = ProcessInfo.processInfo.processIdentifier
        let stoppable = StopPlan.stoppable(tree.stopTargets, ownPid: ownPid)
        let count = tree.processCount == 1 ? "1 process" : "\(tree.processCount) processes"
        let help = "Stop this \(Fmt.plural(tree.kindWord, count: 1)) \u{00B7} \(count) \u{00B7} \(Fmt.bytes(tree.bytes))"
        return ServiceTreeRowModel(
            id: tree.viewId, title: CommandTreeRules.title(of: tree),
            idleText: CommandTreeRules.idleText(tree, thresholdSeconds: idleThreshold).map(Self.quietWords),
            folderText: folderText(tree), totalText: CommandTreeRules.totalText(of: tree),
            startedByText: startedByText(tree, labels: labels), stuckText: CommandTreeRules.stuckText(tree),
            isExpanded: isOpen, rows: isOpen ? tree.members.map { memberRow($0) } : [],
            moreText: moreText(tree.hiddenCount), canStop: !stoppable.isEmpty, stopHelp: help)
    }

    // MARK: - Stop flows

    /// The stop icon on a tree row.
    func requestStopTree(id: String) {
        guard let tree = serviceTrees.first(where: { $0.viewId == id }) else { return }
        var notes: [String] = []
        if tree.runsCall {
            notes.append("The Codex task that started this is working right now. Stopping it can end what it is doing.")
        }
        if tree.isMcp {
            notes.append("Codex starts its connected tools (MCP servers) again when it needs them.")
        } else if tree.isServiceOwned {
            notes.append("The Codex helper started this itself, not for a task.")
        }
        let stoppablePids = Set(tree.stopTargets.map { $0.pid })
        let kept = tree.processPids.filter { !stoppablePids.contains($0) }.count
        if kept > 0 {
            notes.append(kept == 1 ? "1 process in it is protected and keeps running."
                                   : "\(kept) processes in it are protected and keep running.")
        }
        presentTrees([tree], title: nil, confirmLabel: nil, sentence: nil, notes: notes)
    }

    /// The text button "Stop 3 quiet dev servers · 9.6 GB".
    func requestStopIdleTrees() {
        let listed = CommandTreeRules.bulkTrees(serviceTrees, thresholdSeconds: idleThreshold)
        guard let label = CommandTreeRules.bulkLabel(for: listed) else { return }
        // "Stop 3 quiet dev servers · 9.6 GB" becomes the question "Stop 3 quiet dev servers using 9.6 GB?".
        let words = label.components(separatedBy: " \u{00B7} ")
        let title = words.count > 1 ? words[0] + " using " + words[1] + "?" : (words.first ?? "Stop quiet commands") + "?"
        presentTrees(listed, title: title, confirmLabel: label,
                     sentence: "These dev servers have done nothing for a while, or these installs look stuck.",
                     notes: ["Listed: dev servers that used no CPU and had no browser connected for the idle threshold, and installs that look stuck. The helper, its connected tools and anything a Codex task is using now stay."])
    }

    private func presentTrees(_ trees: [CommandTree], title: String?, confirmLabel: String?, sentence: String?,
                              notes: [String]) {
        guard !trees.isEmpty else { return }
        let labels = codexSessionLabels()
        var targets: [StopTarget] = []
        var details: [String] = []
        for tree in trees {
            targets.append(contentsOf: tree.stopTargets)
            details.append(CommandTreeRules.confirmLine(
                for: tree, folder: folderText(tree), startedBy: startedByText(tree, labels: labels),
                thresholdSeconds: idleThreshold))
        }
        let ok = StopPlan.stoppable(targets, ownPid: ProcessInfo.processInfo.processIdentifier)
        guard !ok.isEmpty else { return }
        let bytes = ok.reduce(UInt64(0), { $0 + $1.footprint })
        let heading: String
        if let given = title {
            heading = given
        } else {
            let tree = trees[0]
            let noun = tree.isMcp ? "connected tool" : Fmt.plural(tree.kindWord, count: 1)
            heading = "Stop this \(noun) using \(Fmt.bytes(bytes))?"
        }
        let button = confirmLabel ?? "Stop \(MemoryWords.processes(ok.count)) \u{00B7} \(Fmt.bytes(bytes))"
        let ids = trees.map { $0.viewId }
        let isBulk = confirmLabel != nil
        // One plain sentence in the card; the list, the notes and what Keel really sends are under Details.
        let message = sentence ?? notes.first ?? "Keel checks each one is still the same before it asks it to quit."
        let extra = (sentence == nil ? Array(notes.dropFirst()) : notes) + [MemoryWords.stopMechanics]
        app.requestConfirm(ConfirmRequest(
            title: heading,
            message: message,
            details: ConfirmRequest.listDetails(details, extra: extra),
            confirmLabel: button,
            onConfirm: { [app = self.app] in MemoryViewModel.stopTreesNow(ids: ids, bulk: isBulk, app: app) },
            isDestructive: true,
            shownEvent: .stopConfirmShown(scope: isBulk ? .idle : .process, count: ok.count),
            cancelEvent: .stopCancelled(scope: isBulk ? .idle : .process)))
    }

    /// Runs when the confirm card is answered. The trees are looked up again in the CURRENT report: a tree that
    /// ended, changed or became busy since the card opened is left alone, and what a tree started since then is
    /// included. The stopper still re-checks every identity right before the signal.
    static func stopTreesNow(ids: [String], bulk: Bool, app: AppModel) {
        var current: [CommandTree] = []
        for usage in app.report.aiApps + app.report.otherApps where usage.name == ReportBuilder.codexServiceGroup {
            current.append(contentsOf: usage.trees)
        }
        if bulk {
            current = CommandTreeRules.bulkTrees(current, thresholdSeconds: app.config.idleThresholdSeconds)
        }
        let chosen = current.filter { ids.contains($0.viewId) }
        var targets: [StopTarget] = []
        for tree in chosen { targets.append(contentsOf: tree.stopTargets) }
        let ok = StopPlan.stoppable(targets, ownPid: ProcessInfo.processInfo.processIdentifier)
        guard !ok.isEmpty else {
            app.showToast("Nothing was stopped: those commands ended or are in use now.")
            return
        }
        let left = ids.count - chosen.count
        if left > 0 {
            app.showToast(left == 1 ? "1 command was left running: it ended, changed or is in use now."
                                    : "\(left) commands were left running: they ended, changed or are in use now.")
        }
        app.stopTargets(ok, scope: bulk ? .idle : .process)
    }
}
