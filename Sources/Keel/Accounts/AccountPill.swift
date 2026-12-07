// AccountPill.swift
// Layer: UI (SwiftUI). The small pill in the panel header, right after "Keel": the colour dot and the
// name of the selected account ("Work"): the one the Now tab shows, and the one new terminals use once
// "New terminals use the selected account" is on. Clicking it opens the dropdown (AccountDropdown).
// The name is always written, so the colour is never the only signal. No animation: it changes
// colour on hover and swaps its chevron (down / up) instead of rotating it.
import AppKit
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
            HStack(alignment: .firstTextBaseline, spacing: Sp.dotGap) {
                // "● Work": the shared dot and words (8 pt dot, 6 pt gap, centred on the capital letters).
                DotLabel(textSize: Typo.labelSize) {
                    StatusDot(color: Tk.profileColor(model.colorIndex))
                } label: {
                    Text(model.label)
                        .font(Typo.label)
                        .foregroundStyle(Tk.text)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        // At least 40 pt when squeezed, so a few letters of the name are always readable (colour
                        // alone would break the colour-and-words rule); at most 84 pt. A name shorter than 40 pt
                        // keeps its own width, so the chevron is 6 pt after it and not after empty room.
                        .frame(minWidth: min(40, labelWidth), maxWidth: 84, alignment: .leading)
                }
                Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Tk.text2)
                    .frame(width: 10)
                    .centeredOnCapHeight(Typo.labelSize)
                    .accessibilityHidden(true)
            }
            // The pill keeps its room when the header is tight; the memory words are fixed-size anyway.
            .layoutPriority(1)
            // 10 pt sides: the dot sits as far from the capsule's round end as the chevron does from the other.
            .padding(.horizontal, 10)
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

    /// The name's own width in `Typo.label` (12 pt medium), rounded up.
    private var labelWidth: CGFloat {
        let font = NSFont.systemFont(ofSize: Typo.labelSize, weight: .medium)
        return ceil((model.label as NSString).size(withAttributes: [.font: font]).width)
    }
}
