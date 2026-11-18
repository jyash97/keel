// MemoryGroups.swift
// Layer: UI / Memory. Expandable group rows and process rows for the Memory tab.
// Pure rendering of GroupModel / ProcessRowModel; taps call the closures passed in.
//
// Look: owner dot, name and a small second line on the left, a bar and the size on the right, and
// icon buttons at the very end:
//   - group header: stop everything in the group (agents, leftovers) or quit the app (power icon);
//                   an agent session also has a Jump icon (arrow) before it, which brings its terminal
//                   or editor to the front
//   - process row:  stop this one process, or a lock when Keel will never stop it. Two lines (name, pill, size;
//                   then one fact), the rest behind the row's own small Details fold
// Every group header keeps the place of the Jump icon even when it has none (an app group, a leftover
// group, or a session whose host is unknown), and the rows inside it leave the same room. The idle and
// Docker rows leave it too, so every size on the Memory tab ends at the same place.
// Every stop still opens a confirm card that lists exactly what will be stopped.
// Motion: opening or closing a group turns its chevron and fades its rows in (a 4 pt drop) or out; in "Left running
// by agents" (`animatesRows`) a process that leaves an open group (after a Stop) fades and shrinks out. Reduce
// Motion: fades only.
//
// Hit-area rule: every Button has a .contentShape covering its whole visible shape, and buttons
// are never nested (the header's toggle area and its icon button sit side by side).
import SwiftUI

/// Where a process row's name starts, so it lines up with the group title above it:
/// row padding 12 + chevron 10 + gap 10 + dot 8 + gap 10.
private let nameIndent: CGFloat = 50
/// Width reserved for the trailing icon button, so sizes line up whether or not a row has one.
private let actionSlot: CGFloat = 28
/// The room a group header gives its Jump icon: the icon (28) and the gap before the next icon (4).
/// Rows inside a group, and the rows of the Idle and Docker sections, leave the same room at their end.
let jumpExtra: CGFloat = 32

/// A group header (chevron, owner dot, name, bar, size, action icon). Clicking anywhere except the
/// icon opens or closes the group.
struct GroupRowView: View {
    let model: GroupModel
    let isStopping: Bool
    let onToggle: () -> Void
    let onStopProcess: (Int32) -> Void
    var onAction: (() -> Void)?
    var onJump: (() -> Void)?
    /// The command trees of the Codex background service: open or close one, stop one.
    var onToggleTree: ((String) -> Void)?
    var onStopTree: ((String) -> Void)?
    /// The text button under the header ("Stop 3 idle dev servers · 9.6 GB").
    var onBulk: (() -> Void)?
    /// A process that leaves or arrives fades (and shrinks) out or in: on for "Left running by agents", whose row
    /// changes run inside MemoryView's row animation. Off in "What's using memory", where rows change on ordinary
    /// refreshes with no animation (a leaving row would fade over the rows that moved up into its place).
    var animatesRows = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            serviceLines
            bulkLine
            if model.isExpanded {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, row in
                        Hairline()
                            .padding(.leading, index == 0 ? Sp.rowH : nameIndent)
                            .padding(.trailing, Sp.rowH)
                        processRow(row)
                    }
                    ForEach(Array(model.treeRows.enumerated()), id: \.element.id) { index, tree in
                        Hairline()
                            .padding(.leading, (index == 0 && model.rows.isEmpty) ? Sp.rowH : nameIndent)
                            .padding(.trailing, Sp.rowH)
                        CommandTreeRowView(model: tree, isStopping: isStopping,
                                           onToggle: { onToggleTree?(tree.id) },
                                           onStop: { onStopTree?(tree.id) },
                                           onStopProcess: onStopProcess,
                                           extraTrailing: jumpExtra)
                    }
                    if let more = model.moreText {
                        Text(more)
                            .font(Typo.caption)
                            .foregroundStyle(Tk.text3)
                            .padding(.leading, nameIndent)
                            .padding(.bottom, 10)
                    }
                }
                .padding(.bottom, 6)
                .keelTransition(.reveal)
            }
        }
    }

    @ViewBuilder
    private func processRow(_ row: ProcessRowModel) -> some View {
        let view = ProcessRowView(model: row, isStopping: isStopping,
                                  onStop: { onStopProcess(row.id) },
                                  extraTrailing: jumpExtra)
        if animatesRows {
            view.keelTransition(.listItem)
        } else {
            view
        }
    }

    /// Second line: when the size is highlighted, the reason comes FIRST in its colour ("over 2 GB ·
    /// Claude Code · 3 MCP servers"), so a narrow row can never cut the word that explains the colour.
    private var subtitleText: Text {
        let base = Text(model.subtitle).foregroundColor(Tk.text3)
        guard let flag = model.flag else { return base }
        return Text(flag).foregroundColor(Tk.textColor(model.bytesTone))
            + Text(" · ").foregroundColor(Tk.text3) + base
    }

    /// Neutral unless the size is highlighted (then amber / red, with the word in the subtitle).
    private var barColor: Color {
        model.bytesTone == .neutral ? Tk.text3 : Tk.fill(model.bytesTone)
    }

    /// The toggle area (chevron, dot, title and second line, bar, size) and the two icons. The title comes first: it
    /// has the layout priority and is cut at its end, never in the middle. When the title would not fit beside the
    /// small bar, the bar is left out (ViewThatFits picks the first line that fits at its ideal width); the size
    /// keeps its fixed column, so sizes still line up. The Codex background service (`extraLine`) keeps its bar: its
    /// title wraps to two lines instead.
    private var header: some View {
        HStack(spacing: 4) {
            Button(action: { Motion.animate(opening: !model.isExpanded, onToggle) }) {
                Group {
                    if model.extraLine == nil {
                        ViewThatFits(in: .horizontal) {
                            headerLine(showsBar: true)
                            headerLine(showsBar: false)
                        }
                    } else {
                        headerLine(showsBar: true)
                    }
                }
                .padding(.leading, Sp.rowH)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            jumpButton
            actionButton
                .padding(.trailing, 6)
        }
    }

    /// One header line, with or without the small bar before the size.
    private func headerLine(showsBar: Bool) -> some View {
        HStack(spacing: 10) {
            DisclosureChevron(isOpen: model.isExpanded, size: 9, weight: .bold, color: Tk.text3, width: 10)
            // Owner colour, the same as this owner's swatch in the legend.
            SwatchDot(swatch: model.swatch)
            titleBlock
                .layoutPriority(1)
            Spacer(minLength: 8)
            if showsBar {
                MiniBar(fraction: model.fraction, width: 40, color: barColor)
            }
            Text(model.bytesText)
                .font(Typo.label)
                .foregroundStyle(model.bytesTone == .neutral ? Tk.text : Tk.textColor(model.bytesTone))
                .lineLimit(1)
                .frame(width: 56, alignment: .trailing)
        }
    }

    /// The title and, under it, the second line.
    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 2) {
            // A long name is cut at its end ("Claude Code in dund…"), never in the middle.
            Text(model.title)
                .font(Typo.name)
                .foregroundStyle(Tk.text)
                .lineLimit(model.extraLine == nil ? 1 : 2)
                .truncationMode(.tail)
            // The second line wraps to two lines instead of being cut with "…", except for an
            // agent session (it has `help`): one line, cut at the end, full text in the tooltip.
            // The Codex background service shows its two lines below the header instead
            // (`serviceLines`), at full width.
            if model.extraLine == nil {
                subtitleText
                    .font(Typo.caption)
                    .lineLimit(model.subtitleLines ?? (model.help == nil ? 2 : 1))
                    .fixedSize(horizontal: false, vertical: true)
                    // Its ideal width is 0, so only the title decides whether the bar fits (a long second line
                    // wraps or is cut; it never pushes the bar out).
                    .frame(minWidth: 0, idealWidth: 0, alignment: .leading)
            }
        }
        .help(model.help ?? "")
    }

    /// The Codex background service: its two explanation lines under the header, at full width, so nothing
    /// is cut at 380 pt.
    @ViewBuilder
    private var serviceLines: some View {
        if let extra = model.extraLine {
            VStack(alignment: .leading, spacing: 2) {
                subtitleText
                Text(extra).foregroundStyle(Tk.text3)
            }
            .font(Typo.caption)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, nameIndent)
            .padding(.trailing, Sp.rowH)
            .padding(.bottom, 6)
        }
    }

    /// The text button of a group (beside the toggle area, on its own line), if it has one.
    @ViewBuilder
    private var bulkLine: some View {
        if let bulk = model.bulk, let onBulk = onBulk {
            HStack(spacing: 0) {
                TextButton(title: bulk.label, action: onBulk)
                    .disabled(isStopping)
                    .help(bulk.help)
                Spacer(minLength: 0)
            }
            .padding(.leading, nameIndent)
            .padding(.trailing, Sp.rowH)
            .padding(.bottom, 4)
        }
    }

    /// The Jump icon of an agent session; an empty place of the same size when there is none.
    @ViewBuilder
    private var jumpButton: some View {
        if let jump = model.jump, let onJump = onJump {
            IconButton(systemName: "arrow.up.forward.app", help: jump.help, isDestructive: false, action: onJump)
        } else {
            Color.clear.frame(width: actionSlot, height: actionSlot)
        }
    }

    @ViewBuilder
    private var actionButton: some View {
        if let action = model.action, let onAction = onAction {
            IconButton(systemName: action.kind == .quitApp ? "power" : "stop.circle",
                       help: action.help, action: onAction)
                .disabled(isStopping)
        } else {
            Color.clear.frame(width: actionSlot, height: actionSlot)
        }
    }
}

/// One process inside an expanded group, two lines by default: name, pill and memory on the first (the stop icon, or
/// a lock for processes Keel never stops, at its end), the one most useful fact on the second ("Quiet for 1h 36m ·
/// port 3000" for a leftover, "CPU 4% · running 1h 40m" for a live process) with a small "Details" fold at its end.
/// Details holds the rest: CPU and uptime of a leftover, who started it, why it is left running or protected, and the
/// command (monospaced, full text in the tooltip). The fold turns its chevron and drops its lines in like every other
/// fold (Motion.animate + `.keelTransition(.reveal)`; Reduce Motion: a fade). VoiceOver reads the first line as one
/// element with every line of the row, folded or not (`spokenLabel`), so nothing is lost while Details is closed; the
/// Details button and the stop icon stay their own buttons (keyboard and VoiceOver).
struct ProcessRowView: View {
    let model: ProcessRowModel
    let isStopping: Bool
    let onStop: () -> Void
    /// Extra room at the end, so the memory lines up with the size of a header that has a Jump icon.
    var extraTrailing: CGFloat = 0
    @State private var showsDetails = false

    // Explicit init: a private @State would make the memberwise init private (CommandTreeRowViews creates rows too).
    init(model: ProcessRowModel, isStopping: Bool, onStop: @escaping () -> Void, extraTrailing: CGFloat = 0) {
        self.model = model
        self.isStopping = isStopping
        self.onStop = onStop
        self.extraTrailing = extraTrailing
    }

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(model.name)
                        .font(model.nameIsCommand ? Typo.mono : Typo.name)
                        .foregroundStyle(Tk.text)
                        .lineLimit(1)
                    Pill(text: model.tagText, tone: model.tagTone)
                    Spacer(minLength: 4)
                    Text(model.memoryText)
                        .font(Typo.label)
                        .foregroundStyle(Tk.text2)
                        .lineLimit(1)
                }
                // VoiceOver: the whole row in one label, every line whether Details is open or not.
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(model.spokenLabel)
                HStack(spacing: 6) {
                    Text(model.summaryLine)
                        .font(Typo.caption)
                        .foregroundStyle(Tk.text3)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(model.summaryLine)
                        .accessibilityHidden(true)   // already in the first line's label
                    Spacer(minLength: 4)
                    if model.hasDetails {
                        detailsToggle
                    }
                }
                if showsDetails && model.hasDetails {
                    details
                        .accessibilityHidden(true)   // already in the first line's label
                        .keelTransition(.reveal)
                }
            }
            .padding(.top, 4)   // centres the first line on the 28 pt icon

            trailing
        }
        .padding(.leading, nameIndent)
        .padding(.trailing, 6 + extraTrailing)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The small "Details" fold at the end of line 2: quiet text and the shared chevron; the padded label is the hit
    /// area. It sits beside the stop icon's column, never inside another button.
    private var detailsToggle: some View {
        Button { Motion.animate(opening: !showsDetails) { showsDetails.toggle() } } label: {
            HStack(spacing: 3) {
                Text("Details")
                    .font(Typo.caption)
                    .foregroundStyle(Tk.text2)
                DisclosureChevron(isOpen: showsDetails, size: 8, weight: .semibold, color: Tk.text3, width: 8)
            }
            .padding(.vertical, 2)
            .padding(.leading, 4)
            // Hit area rule: the whole padded label.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help(showsDetails ? "Hide details" : "Show who started it and the command")
        .accessibilityLabel(Text("Details for \(model.name)"))
        .accessibilityValue(Text(showsDetails ? "Expanded" : "Collapsed"))
    }

    /// What the fold holds: the plain lines, then the command in monospace.
    private var details: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(model.detailLines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(Typo.caption)
                    .foregroundStyle(Tk.text2)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !model.commandShort.isEmpty {
                Text(model.commandShort)
                    .font(Typo.monoSmall)
                    .foregroundStyle(Tk.text2)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(model.commandFull)
            }
        }
        .padding(.top, 2)
    }

    @ViewBuilder
    private var trailing: some View {
        if model.canStop {
            IconButton(systemName: "stop.circle", help: model.stopHelp, action: onStop)
                .disabled(isStopping)
        } else if model.showsLock {
            Image(systemName: "lock")
                .font(.system(size: 12))
                .foregroundStyle(Tk.text3)
                .frame(width: actionSlot, height: actionSlot)
                .help(model.lockHelp)
                .accessibilityLabel(model.lockHelp)
        } else {
            Color.clear.frame(width: actionSlot, height: actionSlot)
        }
    }
}
