// ProcessRowViews.swift
// Layer: UI / Memory. One process row inside an expanded group of the Memory tab (sessions, apps,
// "Left running by agents", and the processes of a Codex command tree).
// Pure rendering of ProcessRowModel; the stop icon calls the closure it is given.
//
// Look: the name lines up with the group title above it (`nameIndent`, MemoryGroups.swift), and the
// stop icon or lock sits in the same 28 pt slot (`actionSlot`) as the header's icons, so sizes line up.
//
// Hit-area rule: the Details fold and the stop icon are separate buttons, side by side, never nested;
// each has a .contentShape covering its whole visible shape.
import SwiftUI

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
                // One baseline for the 13 pt name, the 11 pt pill and the 12 pt size.
                HStack(alignment: .firstTextBaseline, spacing: 6) {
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
