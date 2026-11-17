// GlobalSkillsViews.swift
// Layer: UI (SwiftUI). The inside of the Skills section of the Skills tab (its rows and the end row), and the
// "Use your skills everywhere" card. Pure rendering of the display models in GlobalSkillsRows.swift; every tap goes
// back through a closure to LibraryViewModel (no KeelCore, no AppModel here).
// Plain words on the surface (Use everywhere, Works in, Needs a fix, Fix, Details); the technical lines and every
// other action sit inside a row's Details.
// House rules: only the shared folds animate (DisclosureRow), every Button covers its whole visible area with a
// contentShape, no Button inside a Button, a colour is always next to a word.
import SwiftUI

// MARK: - The section

struct GlobalSkillsSection: View {
    let content: GlobalSkillsContent
    let onSync: (Bool) -> Void
    let onMakeAll: () -> Void
    /// (skill name, which button)
    let onButton: (String, GlobalSkillButton) -> Void
    /// (skill name, folder path of the version to use)
    let onUse: (String, String) -> Void
    /// (skill name, Use everywhere on or off)
    let onSwitch: (String, Bool) -> Void
    /// A skill's Details open or close.
    let onToggleDetails: (String) -> Void
    /// Fix on two versions: open the row's Details.
    let onShowDetails: (String) -> Void
    /// true = show every row, false = back to the first rows
    let onShowAll: (Bool) -> Void

    /// Flat rows for the inside of the Skills section card (the section's own RowGroup draws the box): one quiet
    /// line, the skills with hairlines between them, "Show all N", then ONE row at the end that holds both
    /// "Use all mine everywhere…" and "Keep every account up to date".
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let note = content.emptyNote {
                // Nothing yet: one line, not a box.
                Text(note)
                    .font(Typo.caption)
                    .foregroundStyle(Tk.text3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Sp.rowH)
                    .padding(.vertical, Sp.rowV)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text(content.useLine)
                    .font(Typo.caption)
                    .foregroundStyle(Tk.text3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Sp.rowH)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Hairline()
                list
                Hairline()
                endRow
            }
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            DividedList(items: content.rows, inset: Sp.rowH) { row in
                GlobalSkillRowView(model: row, switchTitle: content.switchTitle, isBusy: content.isBusy,
                                   onButton: onButton, onUse: onUse, onSwitch: onSwitch,
                                   onToggleDetails: onToggleDetails, onShowDetails: onShowDetails)
            }
            if content.moreCount > 0 {
                Hairline(inset: Sp.rowH)
                DisclosureRow(title: "Show all \(content.totalCount)", expanded: false, action: { onShowAll(true) })
            }
            if content.canCollapse {
                Hairline(inset: Sp.rowH)
                DisclosureRow(title: "Show fewer", expanded: true, action: { onShowAll(false) })
            }
        }
    }

    /// The one row at the end of the section: "Keep every account up to date" with its switch and one line on what
    /// it does, and "Use all mine everywhere…" (opens the pick-and-confirm card) when some skills are ready for it.
    private var endRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Text(content.syncTitle)
                    .font(Typo.name)
                    .foregroundStyle(Tk.text)
                    .lineLimit(1)
                Spacer(minLength: 8)
                // The Switch says its own name and "On" / "Off".
                Switch(isOn: content.syncOn, label: content.syncTitle, onChange: { onSync($0) })
                    .disabled(content.isBusy)
            }
            Text(content.syncExplanation)
                .font(Typo.caption)
                .foregroundStyle(Tk.text3)
                .fixedSize(horizontal: false, vertical: true)
            if let title = content.makeAllTitle {
                TextButton(title: title, action: onMakeAll)
                    .disabled(content.isBusy)
            }
        }
        .padding(Sp.rowH)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One skill: its name (and a status word when something is wrong), its description, where it works, and one
/// switch, Use everywhere. A row with a problem shows "Needs a fix" and a Fix button instead of the switch.
private struct GlobalSkillRowView: View {
    let model: GlobalSkillRowModel
    let switchTitle: String
    let isBusy: Bool
    let onButton: (String, GlobalSkillButton) -> Void
    let onUse: (String, String) -> Void
    let onSwitch: (String, Bool) -> Void
    let onToggleDetails: (String) -> Void
    let onShowDetails: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .center, spacing: 8) {
                Text(model.name)
                    .font(Typo.name)
                    .foregroundStyle(Tk.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if !model.statusWord.isEmpty {
                    Pill(text: model.statusWord, tone: model.statusTone)
                        .fixedSize()
                }
                Spacer(minLength: 4)
                trailing
            }
            if !model.detail.isEmpty {
                Text(model.detail)
                    .font(Typo.caption)
                    .foregroundStyle(Tk.text2)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(model.worksIn)
                    .font(Typo.caption)
                    .foregroundStyle(Tk.text3)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                TextButton(title: model.detailsOpen ? "Hide details" : "Details") { onToggleDetails(model.id) }
            }
            if let problem = model.problemLine {
                Text(problem)
                    .font(Typo.caption)
                    .foregroundStyle(Tk.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let note = model.note {
                Text(note)
                    .font(Typo.caption)
                    .foregroundStyle(Tk.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if model.detailsOpen { details }
        }
        .padding(.horizontal, Sp.rowH)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The right end: the Use everywhere switch, or Fix for a row that needs one.
    @ViewBuilder
    private var trailing: some View {
        switch model.switchState {
        case .hidden:
            if let fix = model.fix {
                TextButton(title: fix.title) { fixTapped(fix) }
                    .disabled(isBusy)
            }
        case .off, .on, .lockedOn:
            let isOn = model.switchState != .off
            let locked = model.switchState == .lockedOn
            HStack(spacing: 8) {
                Text(switchTitle)
                    .font(Typo.caption)
                    .foregroundStyle(Tk.text2)
                    .lineLimit(1)
                Switch(isOn: isOn, label: model.name + ", " + switchTitle, onChange: { onSwitch(model.id, $0) })
                    .disabled(isBusy || locked)
                    .opacity(locked ? 0.5 : 1)
            }
            .fixedSize()
        }
    }

    /// A button with an action runs it; a button without one (Fix on two versions) opens Details, where the
    /// choice is.
    private func fixTapped(_ button: GlobalSkillButtonModel) {
        if let kind = button.kind {
            onButton(model.id, kind)
        } else {
            onShowDetails(model.id)
        }
    }

    /// The technical lines, each version with "Use this one", and every action the row has.
    private var details: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(model.detailLines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(Typo.caption)
                    .foregroundStyle(Tk.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(model.versions) { version in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(version.label)
                            .font(Typo.meta)
                            .foregroundStyle(Tk.text)
                            .lineLimit(1)
                        Text(version.detail)
                            .font(Typo.monoSmall)
                            .foregroundStyle(Tk.text3)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer(minLength: 4)
                    TextButton(title: "Use this one") { onUse(model.id, version.id) }
                        .disabled(isBusy)
                }
                .padding(.top, 2)
            }
            if !model.buttons.isEmpty {
                HStack(spacing: 14) {
                    ForEach(model.buttons) { button in
                        TextButton(title: button.title) {
                            if let kind = button.kind { onButton(model.id, kind) }
                        }
                        .disabled(isBusy)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.top, 2)
    }
}

// MARK: - The "Use your skills everywhere" card

struct GlobalSkillsCard: View {
    let model: GlobalSkillsCardModel
    let onToggle: (String) -> Void
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        ZStack {
            Tk.scrim
                .onTapGesture { onCancel() }
            card
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(model.title)
                    .font(Typo.title)
                    .foregroundStyle(Tk.text)
                    .fixedSize(horizontal: false, vertical: true)
                Text(model.warning)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text)
                    .fixedSize(horizontal: false, vertical: true)
                Text(model.tickRule)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            list
            Text(model.footer)
                .font(Typo.caption)
                .foregroundStyle(Tk.text3)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Spacer()
                Button("Cancel", action: onCancel)
                    .buttonStyle(KeelButtonStyle(kind: .secondary, large: true))
                Button(model.confirmLabel, action: onConfirm)
                    .buttonStyle(KeelButtonStyle(kind: .primary, large: true))
                    .disabled(!model.canConfirm)
            }
        }
        .padding(16)
        .frame(width: 332)
        .background(Tk.raise)
        .clipShape(RoundedRectangle(cornerRadius: Rad.sheet, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Rad.sheet, style: .continuous).stroke(Tk.line, lineWidth: 1))
        .shadow(color: Tk.shadow, radius: 24, x: 0, y: 12)   // floating surface
    }

    /// A short list is drawn as it is (the card grows to fit); only a long one scrolls.
    @ViewBuilder
    private var list: some View {
        if model.rows.count <= 6 {
            rows
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                rows
            }
            .frame(maxHeight: 340)
        }
    }

    /// One list of checkboxes: yours ticked, the rest unticked with their reason.
    private var rows: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(model.rows) { row in
                GlobalSkillsCardRow(model: row, onToggle: { onToggle(row.id) })
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One checkbox row. The whole row is the button (never a nested button).
private struct GlobalSkillsCardRow: View {
    let model: GlobalSkillsCardRowModel
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(alignment: .top, spacing: 8) {
                Checkbox(isOn: model.isOn)
                    .opacity(model.canTick ? 1 : 0.4)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.name)
                        .font(Typo.body)
                        .foregroundStyle(Tk.text)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if !model.detail.isEmpty {
                        Text(model.detail)
                            .font(Typo.meta)
                            .foregroundStyle(Tk.text3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Hit area rule: the whole row, including the empty space.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!model.canTick)
        // The technical line (where the link would point) is in the tooltip.
        .help(model.help)
        .accessibilityLabel(Text(model.name + (model.isOn ? ", ticked" : ", not ticked")))
    }
}
