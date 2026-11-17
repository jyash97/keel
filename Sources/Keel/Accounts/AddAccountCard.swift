// AddAccountCard.swift
// Layer: UI (SwiftUI overlay). The card that explains Add account before anything is created. It dims
// the panel like the confirm card and says one sentence, with one checkbox: "Copy my commands and instructions
// from <account>" (ticked to start with; it ticks and unticks every copy row together).
//
// Everything else is folded under "Details" (closed to start with): what happens, the individual copy
// rows (a row with nothing is not drawn; skills are not offered), that the copy happens once, what happens
// to global skills, what is never copied, and "How switching works". Nothing is removed, only folded.
// Pure rendering of AddAccountCardModel; taps go to AccountsViewModel. The card itself appears at once; its
// "Details" disclosures open like every DetailsDisclosure (the chevron turns, the lines fade in).
import SwiftUI

struct AddAccountCard: View {
    let model: AddAccountCardModel
    /// A row's id, or `AddAccountCardModel.allRowsId` for the one checkbox.
    let onToggle: (String) -> Void
    let onCancel: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        ZStack {
            Tk.scrim
                .onTapGesture { if !model.isBusy { onCancel() } }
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
                Text(model.sentence)
                    .font(Typo.body)
                    .foregroundStyle(Tk.text2)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let label = model.copyLabel { copyAllRow(label) }
            DetailsDisclosure {
                ScrollView(.vertical, showsIndicators: false) {
                    detailBlocks
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 300)
            }
            HStack(spacing: 8) {
                Spacer()
                Button("Cancel", action: onCancel)
                    .buttonStyle(KeelButtonStyle(kind: .secondary, large: true))
                    .disabled(model.isBusy)
                Button(model.confirmLabel, action: onConfirm)
                    .buttonStyle(KeelButtonStyle(kind: .primary, large: true))
                    .disabled(model.isBusy)
            }
        }
        .padding(16)
        .frame(width: 332)
        .background(Tk.raise)
        .clipShape(RoundedRectangle(cornerRadius: Rad.sheet, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Rad.sheet, style: .continuous).stroke(Tk.line, lineWidth: 1))
        .shadow(color: Tk.shadow, radius: 24, x: 0, y: 12)   // floating surface
    }

    // MARK: - The one checkbox

    /// "Copy my commands and instructions from Work". The whole row is the button.
    private func copyAllRow(_ label: String) -> some View {
        Button { onToggle(AddAccountCardModel.allRowsId) } label: {
            HStack(alignment: .top, spacing: 8) {
                Checkbox(isOn: model.copyAllOn, isMixed: model.copyMixed)
                    .padding(.top, 1)
                Text(label)
                    .font(Typo.body)
                    .foregroundStyle(Tk.text)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Hit area rule: the whole row, including the empty space.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.isBusy)
        .accessibilityLabel(Text(label + (model.copyAllOn ? ", ticked" : (model.copyMixed ? ", partly ticked" : ", not ticked"))))
    }

    // MARK: - Inside "Details"

    private var detailBlocks: some View {
        VStack(alignment: .leading, spacing: 12) {
            stepList
            if !model.copyRows.isEmpty { copyBlock }
            if let line = model.globalSkillsLine { skillsBlock(line) }
            neverCopiedBlock
            DetailsDisclosure(title: "How switching works") {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(model.switching.detail.enumerated()), id: \.offset) { _, line in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("\u{2022}").foregroundStyle(Tk.text3)
                            Text(line)
                                .foregroundStyle(Tk.text2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .font(Typo.meta)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Rad.button, style: .continuous).fill(Tk.bg))
            }
        }
    }

    private var stepList: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("What happens")
                .font(Typo.label)
                .foregroundStyle(Tk.text)
            ForEach(Array(model.steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(index + 1).")
                        .foregroundStyle(Tk.text3)
                        .frame(width: 16, alignment: .trailing)
                    Text(step)
                        .foregroundStyle(Tk.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(Typo.meta)
            }
        }
    }

    /// The individual rows behind the one checkbox.
    private var copyBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(model.copyHeading ?? "Copy")
                .font(Typo.label)
                .foregroundStyle(Tk.text)
            ForEach(model.copyRows) { row in
                CopyChoiceRow(model: row, isEnabled: !model.isBusy, onToggle: { onToggle(row.id) })
            }
            if let once = model.copyOnceNote {
                Text(once)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
            }
        }
    }

    /// Skills are not a "Copy from" row any more: one quiet line says what happens to them.
    private func skillsBlock(_ line: String) -> some View {
        Text(line)
            .font(Typo.meta)
            .foregroundStyle(Tk.text2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Always listed, with or without copy rows.
    private var neverCopiedBlock: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(model.neverCopied)
                .font(Typo.meta)
                .foregroundStyle(Tk.text2)
                .fixedSize(horizontal: false, vertical: true)
            Text(model.neverCopiedDetail)
                .font(Typo.caption)
                .foregroundStyle(Tk.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// One checkbox row. The whole row is the button (never a nested button).
private struct CopyChoiceRow: View {
    let model: AddAccountCopyRowModel
    let isEnabled: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(alignment: .top, spacing: 8) {
                Checkbox(isOn: model.isOn)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.title)
                        .font(Typo.body)
                        .foregroundStyle(Tk.text)
                        .fixedSize(horizontal: false, vertical: true)
                    if let note = model.note {
                        Text(note)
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
        .disabled(!isEnabled)
        .accessibilityLabel(Text(model.title + (model.isOn ? ", ticked" : ", not ticked")))
    }
}
