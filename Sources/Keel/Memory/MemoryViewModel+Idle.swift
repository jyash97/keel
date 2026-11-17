// MemoryViewModel+Idle.swift
// Layer: Features. The "Quiet for a while" section of the Memory tab (called "Idle for a while" before):
// display values for its rows and the stop intent with its confirm card.
// The list itself is decided in KeelCore (IdleReportRules) and arrives in AppModel.idleItems; this
// file only turns it into text. There is no "stop all" for this section: an idle dev server or
// session may well be wanted, so each row has its own stop icon and its own confirm card.
import Foundation
import KeelCore

extension MemoryViewModel {

    /// nil while nothing is idle for a while (the section is then not drawn).
    var idleSection: IdleSectionModel? {
        let items = app.idleItems
        guard !items.isEmpty else { return nil }
        let total = items.reduce(UInt64(0)) { $0 + $1.bytes }
        let ownPid = ProcessInfo.processInfo.processIdentifier
        let rows = items.map { item -> IdleRowModel in
            let canStop = !StopPlan.stoppable(item.targets, ownPid: ownPid).isEmpty
            var stopHelp = item.kind == .session
                ? "Stop the \(item.name) session (PID \(item.pid))"
                : "Stop \(item.name) (PID \(item.pid))"
            if !canStop { stopHelp = "Kept safe: Keel will not stop this" }
            return IdleRowModel(
                id: item.id, kindWord: MemoryWords.plainKind(item.kind.word), name: item.name,
                detailLine: item.place + " \u{00B7} " + MemoryWords.quietFor(seconds: item.idleSeconds),
                memoryText: Fmt.bytes(item.bytes), stopHelp: stopHelp, canStop: canStop)
        }
        return IdleSectionModel(
            title: "Quiet for a while",
            subtitle: "Still open, but they have not done anything for a while.",
            trailing: Fmt.bytes(total), rows: rows,
            note: "Stop one only if you no longer need it; nothing stops until you confirm.",
            noteDetail: "These are still attached to a terminal or app, so Keel does not call them left running.")
    }

    /// The stop icon on an idle row: a confirm card first, nothing runs before it.
    func requestStopIdle(id: String) {
        guard let item = app.idleItems.first(where: { $0.id == id }) else { return }
        var notes: [String] = []
        if let note = item.note { notes.append(note) }
        present(targets: item.targets, notes: notes, scope: .idle)
    }
}
