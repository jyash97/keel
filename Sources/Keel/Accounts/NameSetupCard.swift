// NameSetupCard.swift
// Layer: UI (SwiftUI). The "Name your current setup" card. Pure rendering of NameSetupCardModel: one
// sentence, name chips, a text field and Save / Later.
//
// The field is the only state here (@State, started from the model's prefill). A chip fills the field
// and the user can still edit it. "Save" is off while the field is empty. The card draws no
// background of its own: the Now tab puts it in a row group, "Found on this Mac" draws it inside the row.
// Every button is a KeelButtonStyle button or has its own .contentShape. Only the press feedback moves.
import SwiftUI

struct NameSetupCard: View {
    let model: NameSetupCardModel
    let onSave: (String) -> Void
    let onDismiss: () -> Void

    @State private var name: String

    // Explicit init: a private @State would make the memberwise init private (other files create this view).
    init(model: NameSetupCardModel, onSave: @escaping (String) -> Void, onDismiss: @escaping () -> Void) {
        self.model = model
        self.onSave = onSave
        self.onDismiss = onDismiss
        _name = State(initialValue: model.prefill)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(model.title)
                .font(Typo.name)
                .foregroundStyle(Tk.text)
                .fixedSize(horizontal: false, vertical: true)
            Text(model.explanation)
                .font(Typo.meta)
                .foregroundStyle(Tk.text3)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            if !model.chips.isEmpty { chipGrid }
            field
            buttons
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // The email can arrive after the card is drawn and change the prefill: an empty field takes it,
        // a field the user has typed in is left alone.
        .task(id: model.prefill) {
            await MainActor.run {
                if name.isEmpty { name = model.prefill }
            }
        }
    }

    // MARK: - Pieces

    /// Two columns, so up to four chips stay inside the card whatever their length.
    private var chipGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)],
                  alignment: .leading, spacing: 6) {
            ForEach(model.chips, id: \.self) { chip in
                NameChip(title: chip, isChosen: isChosen(chip), action: { name = chip })
            }
        }
    }

    private var field: some View {
        TextField("Name", text: $name)
            .textFieldStyle(.plain)
            .font(Typo.body)
            .foregroundStyle(Tk.text)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: Rad.compact, style: .continuous).fill(Tk.bg))
            .onSubmit { save() }
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            Button(model.saveLabel) { save() }
                .buttonStyle(KeelButtonStyle(kind: .primary))
                .disabled(trimmed.isEmpty)
            Spacer(minLength: 4)
            Button(model.dismissLabel, action: onDismiss)
                .buttonStyle(KeelButtonStyle(kind: .ghost))
        }
    }

    // MARK: - Helpers

    private var trimmed: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func isChosen(_ chip: String) -> Bool {
        trimmed.lowercased() == chip.lowercased()
    }

    private func save() {
        if trimmed.isEmpty { return }
        onSave(name)
    }
}

/// One name chip. A chosen chip is a step lighter and carries a tick, so it is not colour only.
private struct NameChip: View {
    let title: String
    let isChosen: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if isChosen {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Tk.text)
                }
                Text(title)
                    .font(Typo.label)
                    .foregroundStyle(Tk.text)
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(minHeight: 28)
            .background(RoundedRectangle(cornerRadius: Rad.compact, style: .continuous)
                .fill(isChosen ? Tk.raise3 : Tk.raise2))
            // Hit area rule: the whole chip.
            .contentShape(RoundedRectangle(cornerRadius: Rad.compact, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Use the name \(title)"))
    }
}
