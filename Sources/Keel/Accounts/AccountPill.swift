// AccountPill.swift
// Layer: UI (SwiftUI). The small pill in the panel header, right after "Keel": the colour dot and the
// name of the account new terminals use ("Work"). Clicking it opens the dropdown (AccountDropdown).
// The name is always written, so the colour is never the only signal. No animation: it changes
// colour on hover and swaps its chevron (down / up) instead of rotating it.
import SwiftUI

struct AccountPill: View {
    let model: AccountPillModel
    let isOpen: Bool
    let onTap: () -> Void
    @State private var hovering = false

    // Explicit init: a private @State would make the memberwise init private (PanelView is another file).
    init(model: AccountPillModel, isOpen: Bool, onTap: @escaping () -> Void) {
        self.model = model
        self.isOpen = isOpen
        self.onTap = onTap
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 6) {
                StatusDot(color: Tk.profileColor(model.colorIndex), size: 8)
                Text(model.label)
                    .font(Typo.label)
                    .foregroundStyle(Tk.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    // At least 40 pt, so a few letters of the name are always readable (colour alone
                    // would break the colour-and-words rule); at most 84 pt.
                    .frame(minWidth: 40, maxWidth: 84, alignment: .leading)
                Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Tk.text2)
            }
            // The pill keeps its room when the header is tight; the memory words are fixed-size anyway.
            .layoutPriority(1)
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(Capsule().fill(isOpen || hovering ? Tk.raise3 : Tk.raise2))
            // Hit area rule: the whole capsule is clickable.
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Account: \(model.label). Click to switch.")
        .accessibilityLabel("Account \(model.label). Switch account.")
    }
}
