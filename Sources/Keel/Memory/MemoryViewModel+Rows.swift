// MemoryViewModel+Rows.swift
// Layer: Features. Builds the process rows, the "Left running by agents" section and the group header actions.
// All text (summary line, uptime, tags, reasons) is produced here, never in a view. The words are plain
// ("Started by node", "running 2h 5m", "Left running"). A row shows two lines; `summaryLine` is the one fact that
// matters most, everything else goes in `detailLines` behind the row's Details fold.
import Foundation
import KeelCore

extension MemoryViewModel {

    // MARK: - Process rows

    func memberRow(_ m: ProcMember) -> ProcessRowModel {
        let tone: Tone = m.tag == .zombie ? .warn : .neutral
        // Line 2 of a live process is how busy it is and for how long ("CPU 4% · running 1h 40m"); who started it
        // and why Keel will not stop it go behind Details.
        var details = [startedBy(m.parentName)]
        if let reason = m.protectedReason, !reason.isEmpty { details.append(reason) }
        return ProcessRowModel(
            id: m.pid, name: m.displayName, nameIsCommand: false, tagText: tagText(m), tagTone: tone,
            memoryText: Fmt.bytes(m.footprint),
            summaryLine: cpuAndUptime(cpu: m.cpuPercent, uptimeSeconds: m.uptimeSeconds),
            detailLines: details,
            commandShort: shorten(m.shortCommand), commandFull: m.shortCommand,
            canStop: m.isSelectable,
            stopHelp: "Stop \(m.displayName) (PID \(m.pid))",
            showsLock: !m.isSelectable && m.tag != .mainApp,
            lockHelp: m.protectedReason ?? "Keel never stops this process")
    }

    /// The word in the pill: what the process is ("Dev server", "Package install" ...) when the classifier
    /// knows, else the tag ("Process", "Helper" ...). Protected, MCP and main-app tags keep their words.
    private func tagText(_ m: ProcMember) -> String {
        if m.tag == .process, let word = m.kindWord, !word.isEmpty { return MemoryWords.plainKind(word) }
        return m.tag.label
    }

    func leftoverRow(_ l: Leftover) -> ProcessRowModel {
        let kind = MemoryWords.plainKind(l.kindLabel)
        var kindNote = kind
        if let port = l.port { kindNote += " :\(port)" }
        // "Not idle yet": its starter closed a moment ago, so it is not offered for stopping until it has been quiet.
        let tagText = l.isZombie ? MemberTag.zombie.label : (l.isIdle ? MemberTag.leftover.label : "Not quiet yet")
        let summary = MemoryViewModel.leftoverSummary(kind: kind, port: l.port, idleSeconds: l.idleSeconds,
                                                      zombieText: l.isZombie ? l.reasonText : nil)
        var details = [cpuAndUptime(cpu: l.cpuPercent, uptimeSeconds: l.uptimeSeconds),
                       kindNote + " \u{00B7} " + startedBy(l.parentName)]
        // The reason ("Claude Code has closed · quiet for 1h 36m"); a finished process already says it on line 2.
        if !l.isZombie, !l.reasonText.isEmpty { details.append(l.reasonText) }
        return ProcessRowModel(
            id: l.pid, name: l.displayName, nameIsCommand: false,
            tagText: tagText,
            tagTone: l.isIdle || l.isZombie ? .warn : .neutral,
            memoryText: Fmt.bytes(l.footprint),
            summaryLine: summary,
            detailLines: details,
            commandShort: shorten(l.shortCommand), commandFull: l.shortCommand,
            canStop: !l.isZombie && l.isIdle,
            stopHelp: "Stop \(l.displayName) (PID \(l.pid))",
            showsLock: l.isZombie,
            lockHelp: "It already finished. Only the program that started it can clear it.")
    }

    private func totalBytes(_ list: [Leftover]) -> UInt64 {
        list.reduce(UInt64(0)) { $0 + $1.footprint }
    }

    /// Line 2 of a leftover: how long it has been quiet, then its port ("Quiet for 1h 36m · port 3000") or, without
    /// a port, its kind ("Quiet for 1h 36m · Dev server"). Not quiet for a minute yet: the kind (and port) alone. A
    /// finished process (zombie): what it is waiting for ("Already finished · waiting for zsh to clear it").
    static func leftoverSummary(kind: String, port: UInt16?, idleSeconds: Int, zombieText: String?) -> String {
        if let zombie = zombieText, !zombie.isEmpty { return zombie }
        let portText = port.map { "port \($0)" }
        guard idleSeconds >= 60 else {
            return portText.map { "\(kind) \u{00B7} \($0)" } ?? kind
        }
        let quiet = "Quiet for " + LeftoverReason.duration(TimeInterval(idleSeconds))
        return quiet + " \u{00B7} " + (portText ?? kind)
    }

    /// Splits a leftover origin "Claude Code · api" into the title "api" and the tool "Claude Code". An origin without
    /// a folder ("Terminal", "Cursor", "Codex background service") is the title on its own.
    static func originParts(_ origin: String) -> (title: String, tool: String?) {
        guard let range = origin.range(of: " \u{00B7} ") else { return (origin, nil) }
        let tool = String(origin[..<range.lowerBound])
        let folder = String(origin[range.upperBound...])
        guard !tool.isEmpty, !folder.isEmpty else { return (origin, nil) }
        return (folder, tool)
    }

    /// "CPU 4% · running 1h 40m".
    private func cpuAndUptime(cpu percent: Double, uptimeSeconds: Int) -> String {
        "CPU \(Int(percent.rounded()))% \u{00B7} running " + LeftoverReason.duration(TimeInterval(uptimeSeconds))
    }

    private func startedBy(_ parentName: String) -> String {
        "Started by \(parentName)"
    }

    /// Long command lines are cut for the row; the full text is in the tooltip.
    private func shorten(_ text: String) -> String {
        text.count > 64 ? String(text.prefix(63)) + "…" : text
    }

    // MARK: - Group actions

    /// "Stop this session · 2 processes · 376 MB" style action for a list of members.
    /// - extra: stop targets for processes beyond the listed 50 (always stoppable already).
    func stopAllAction(_ members: [ProcMember], extra: [StopTarget] = [], what: String) -> GroupActionModel? {
        let stoppable = members.filter { $0.isSelectable }
        let total = stoppable.count + extra.count
        guard total > 0 else { return nil }
        let listedBytes = stoppable.reduce(UInt64(0)) { $0 + $1.footprint }
        let extraBytes = extra.reduce(UInt64(0)) { $0 + $1.footprint }
        let bytes = listedBytes + extraBytes
        return GroupActionModel(kind: .stopAll, help: "Stop \(what) · \(MemoryWords.processes(total)) · \(Fmt.bytes(bytes))")
    }

    // MARK: - Leftovers

    var leftovers: LeftoversModel {
        let all = report.leftovers
        let stale = report.staleLeftovers
        let staleBytes = report.staleLeftoverBytes

        var byOrigin: [String: [Leftover]] = [:]
        for l in all { byOrigin[l.origin, default: []].append(l) }
        // Alphabetical, not by size: groups keep their place while sizes move.
        let ordered = byOrigin.sorted { a, b in a.key < b.key }
        // Editor chats left behind: one group per editor, first (MemoryViewModel+LeftBehind.swift).
        let editors = leftBehindGroupsCore
        let editorBytes = editors.reduce(UInt64(0)) { $0 + $1.bytes }
        // The bar is scaled to the biggest group, wherever it sits in the alphabetical order.
        let biggest = Double(max(max(ordered.map { totalBytes($0.value) }.max() ?? 1,
                                     editors.map { $0.bytes }.max() ?? 1), 1))

        let groups = ordered.map { entry -> GroupModel in
            let bytes = totalBytes(entry.value)
            let id = "origin:\(entry.key)"
            let isOpen = expanded.contains(id)
            // "Claude Code · api" becomes the title "api" over "Claude Code · 2 processes", so the folder (the part
            // that tells groups apart) is never cut at 380 pt.
            let origin = MemoryViewModel.originParts(entry.key)
            let count = MemoryWords.processes(entry.value.count)
            return GroupModel(
                id: id, title: origin.title, subtitle: origin.tool.map { "\($0) \u{00B7} \(count)" } ?? count,
                flag: nil, bytesText: Fmt.bytes(bytes), bytesTone: .neutral, fraction: Double(bytes) / biggest,
                swatch: .leftovers, isExpanded: isOpen,
                rows: isOpen ? entry.value.map { leftoverRow($0) } : [],
                moreText: nil, action: leftoverAction(entry.value))
        }

        let recent = report.recentlyOrphaned.count
        let freeable = staleBytes + editorBytes
        // What the opt-in automatic stop stopped: the section stays up for this line even when nothing else is left.
        let stopped = leftBehindStoppedNote
        return LeftoversModel(
            title: "Left running by agents",
            subtitle: "Processes an agent or terminal started that are quiet and no longer needed.",
            trailing: freeable > 0 ? "\(Fmt.bytes(freeable)) can be freed" : "",
            isEmpty: all.isEmpty && editors.isEmpty && stopped == nil,
            groups: leftBehindGroups(biggest: biggest) + groups,
            cleanUpLabel: stale.isEmpty ? nil : "Stop \(MemoryWords.processes(stale.count)) \u{00B7} \(Fmt.bytes(staleBytes))",
            recentNote: recent > 0 ? "\(recent) more \(recent == 1 ? "was" : "were") left running recently. Keel waits until \(recent == 1 ? "it is" : "they are") quiet before offering to stop \(recent == 1 ? "it" : "them")." : nil,
            stoppedNote: stopped,
            promise: LeftBehindText.stopPromise(autoStopOn: app.config.stopLeftBehindAutomatically))
    }

    private func leftoverAction(_ list: [Leftover]) -> GroupActionModel? {
        // Zombies cannot be stopped, so they are left out of a stop-all.
        // Zombies can't be stopped, and one that isn't quiet yet may still be in use (a browser tab on a dev server).
        let live = list.filter { !$0.isZombie && $0.isIdle }
        guard !live.isEmpty else { return nil }
        return GroupActionModel(kind: .stopAll, help: "Stop \(MemoryWords.processes(live.count)) left running \u{00B7} \(Fmt.bytes(totalBytes(live)))")
    }
}
