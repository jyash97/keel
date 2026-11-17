// MemoryViewModel+Rows.swift
// Layer: Features. Builds the process rows, the "Left running by agents" section and the group header actions.
// All text (PID line, uptime, tags, reasons) is produced here, never in a view. The words are plain
// ("Started by node", "running 2h 5m", "Left running"); the PID stays because it names the process in
// Activity Monitor.
import Foundation
import KeelCore

extension MemoryViewModel {

    // MARK: - Process rows

    func memberRow(_ m: ProcMember) -> ProcessRowModel {
        let tone: Tone = m.tag == .zombie ? .warn : .neutral
        return ProcessRowModel(
            id: m.pid, name: m.displayName, nameIsCommand: false, tagText: tagText(m), tagTone: tone,
            memoryText: Fmt.bytes(m.footprint), cpuText: cpuText(m.cpuPercent),
            uptimeText: "running " + LeftoverReason.duration(TimeInterval(m.uptimeSeconds)),
            detailLine: detailLine(pid: m.pid, parentName: m.parentName),
            commandShort: shorten(m.shortCommand), commandFull: m.shortCommand,
            reasonLine: m.protectedReason, canStop: m.isSelectable,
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
        var kindNote = MemoryWords.plainKind(l.kindLabel)
        if let port = l.port { kindNote += " :\(port)" }
        // "Not idle yet": its starter closed a moment ago, so it is not offered for stopping until it has been quiet.
        let tagText = l.isZombie ? MemberTag.zombie.label : (l.isIdle ? MemberTag.leftover.label : "Not quiet yet")
        return ProcessRowModel(
            id: l.pid, name: l.displayName, nameIsCommand: false,
            tagText: tagText,
            tagTone: l.isIdle || l.isZombie ? .warn : .neutral,
            memoryText: Fmt.bytes(l.footprint), cpuText: cpuText(l.cpuPercent),
            uptimeText: "running " + LeftoverReason.duration(TimeInterval(l.uptimeSeconds)),
            detailLine: kindNote + " · " + detailLine(pid: l.pid, parentName: l.parentName),
            commandShort: shorten(l.shortCommand), commandFull: l.shortCommand,
            reasonLine: l.reasonText, canStop: !l.isZombie,
            stopHelp: "Stop \(l.displayName) (PID \(l.pid))",
            showsLock: l.isZombie,
            lockHelp: "It already finished. Only the program that started it can clear it.")
    }

    private func totalBytes(_ list: [Leftover]) -> UInt64 {
        list.reduce(UInt64(0)) { $0 + $1.footprint }
    }

    private func cpuText(_ percent: Double) -> String {
        "CPU \(Int(percent.rounded()))%"
    }

    private func detailLine(pid: Int32, parentName: String) -> String {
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
        // The bar is scaled to the biggest group, wherever it sits in the alphabetical order.
        let biggest = Double(max(ordered.map { totalBytes($0.value) }.max() ?? 1, 1))

        let groups = ordered.map { entry -> GroupModel in
            let bytes = totalBytes(entry.value)
            let id = "origin:\(entry.key)"
            let isOpen = expanded.contains(id)
            return GroupModel(
                id: id, title: entry.key, subtitle: MemoryWords.processes(entry.value.count),
                flag: nil, bytesText: Fmt.bytes(bytes), bytesTone: .neutral, fraction: Double(bytes) / biggest,
                swatch: .leftovers, isExpanded: isOpen,
                rows: isOpen ? entry.value.map { leftoverRow($0) } : [],
                moreText: nil, action: leftoverAction(entry.value))
        }

        let recent = report.recentlyOrphaned.count
        return LeftoversModel(
            title: "Left running by agents",
            subtitle: "Processes an agent or terminal started that are quiet and no longer needed.",
            trailing: staleBytes > 0 ? "\(Fmt.bytes(staleBytes)) can be freed" : "",
            isEmpty: all.isEmpty,
            groups: groups,
            cleanUpLabel: stale.isEmpty ? nil : "Stop \(MemoryWords.processes(stale.count)) \u{00B7} \(Fmt.bytes(staleBytes))",
            recentNote: recent > 0 ? "\(recent) more \(recent == 1 ? "was" : "were") left running recently. Keel waits until \(recent == 1 ? "it is" : "they are") quiet before offering to stop \(recent == 1 ? "it" : "them")." : nil)
    }

    private func leftoverAction(_ list: [Leftover]) -> GroupActionModel? {
        // Zombies cannot be stopped, so they are left out of a stop-all.
        let live = list.filter { !$0.isZombie }
        guard !live.isEmpty else { return nil }
        return GroupActionModel(kind: .stopAll, help: "Stop \(MemoryWords.processes(live.count)) left running \u{00B7} \(Fmt.bytes(totalBytes(live)))")
    }
}
