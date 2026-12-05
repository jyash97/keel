// CommandTreeRowViews.swift
// Layer: UI / Memory. One command the Codex background service started, shown as one row.
// Pure rendering of ServiceTreeRowModel; taps call the closures passed in.
//
//   > Dev server · :3241                       [idle 3 h]                  (stop icon)
//     ~/code/dunder
//     3.3 GB · 3 processes
//     Started by Codex in dunder · Fix login
//     Possibly stuck: no CPU or network for 4 h        (only for a stuck package install)
//
// Clicking the text opens or closes the tree (its processes appear as ordinary process rows); the stop
// icon sits beside the toggle, never inside it, so buttons are not nested. Every Button has a
// .contentShape. Opening or closing turns the chevron and fades the processes in or out (Motion.swift).
import SwiftUI

struct CommandTreeRowView: View {
    let model: ServiceTreeRowModel
    let isStopping: Bool
    let onToggle: () -> Void
    let onStop: () -> Void
    let onStopProcess: (Int32) -> Void
    /// Extra room at the end, so the icon lines up with the icons of the rows above and below.
    var extraTrailing: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 6) {
                Button(action: { Motion.animate(opening: !model.isExpanded, onToggle) }) {
                    HStack(alignment: .top, spacing: 8) {
                        DisclosureChevron(isOpen: model.isExpanded, size: 9, weight: .bold, color: Tk.text3, width: 10)
                            .frame(height: 18)
                        details
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, 30)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(model.isExpanded ? "Expanded" : "Collapsed")

                stopButton
                    .padding(.top, 4)
            }
            .padding(.trailing, 6 + extraTrailing)

            if model.isExpanded {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(model.rows.enumerated()), id: \.element.id) { _, row in
                        Hairline()
                            .padding(.leading, nestedIndent)
                            .padding(.trailing, Sp.rowH)
                        ProcessRowView(model: row, isStopping: isStopping,
                                       onStop: { onStopProcess(row.id) },
                                       extraTrailing: extraTrailing)
                            .padding(.leading, 16)
                    }
                    if let more = model.moreText {
                        Text(more)
                            .font(Typo.caption)
                            .foregroundStyle(Tk.text3)
                            .padding(.leading, nestedIndent + 16)
                            .padding(.bottom, 10)
                    }
                }
                .keelTransition(.reveal)
            }
        }
    }

    /// Where the hairlines inside an open tree start.
    private var nestedIndent: CGFloat { 66 }

    private var details: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(model.title)
                    .font(Typo.name)
                    .foregroundStyle(Tk.text)
                    .lineLimit(1)
                if let idle = model.idleText {
                    Pill(text: idle, tone: .neutral)
                }
            }
            if let folder = model.folderText {
                Text(folder)
                    .font(Typo.monoSmall)
                    .foregroundStyle(Tk.text2)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(folder)
            }
            Text(model.totalText)
                .font(Typo.caption)
                .foregroundStyle(Tk.text3)
                .lineLimit(1)
            Text(model.startedByText)
                .font(Typo.caption)
                .foregroundStyle(Tk.text3)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            if let stuck = model.stuckText {
                Text(stuck)
                    .font(Typo.caption)
                    .foregroundStyle(Tk.textColor(.warn))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private var stopButton: some View {
        if model.canStop {
            IconButton(systemName: "stop.circle", help: model.stopHelp, action: onStop)
                .disabled(isStopping)
        } else {
            Color.clear.frame(width: actionSlot, height: actionSlot)
        }
    }
}
