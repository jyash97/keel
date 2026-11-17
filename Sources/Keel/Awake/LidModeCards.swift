// LidModeCards.swift
// Layer: UI / Awake. The warning card for leftover state: sleep is turned off on this Mac and no
// Keel watchdog is managing it (for example after a crash, or a restart in the middle of a run).
// It floats above the footer on every tab, like the "didn't stop" card, and offers one button that
// asks for the admin password once and runs only the constant restore command (sleep back on, and the
// startup file of a run removed). When a Keel run did not end normally the card is firm: it has no
// "Not now" button, because sleep stays off until it is restored.
// Pure rendering: the text and the taps come from PanelViewModel. Buttons use KeelButtonStyle, which
// gives each one its full-shape contentShape (and the shared press feedback). Nothing else animates.
import SwiftUI

struct LidLeftoverCard: View {
    let message: String
    let buttonLabel: String
    let isBusy: Bool
    let canDismiss: Bool
    let onRestore: () -> Void
    let onDismiss: () -> Void

    init(message: String, buttonLabel: String, isBusy: Bool, canDismiss: Bool,
         onRestore: @escaping () -> Void, onDismiss: @escaping () -> Void) {
        self.message = message
        self.buttonLabel = buttonLabel
        self.isBusy = isBusy
        self.canDismiss = canDismiss
        self.onRestore = onRestore
        self.onDismiss = onDismiss
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(message)
                .font(Typo.name)
                .foregroundStyle(Tk.text)
                .fixedSize(horizontal: false, vertical: true)
            Text("Restoring asks for your password once.")
                .font(Typo.meta)
                .foregroundStyle(Tk.text2)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button(buttonLabel, action: onRestore)
                    .buttonStyle(KeelButtonStyle(kind: .primary))
                    .disabled(isBusy)
                if canDismiss {
                    Button("Not now", action: onDismiss)
                        .buttonStyle(KeelButtonStyle(kind: .ghost))
                }
            }
        }
        .padding(Sp.rowH)
        .frame(maxWidth: 340, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Rad.group, style: .continuous).fill(Tk.raise))
        .overlay(RoundedRectangle(cornerRadius: Rad.group, style: .continuous).stroke(Tk.warnFill.opacity(0.5), lineWidth: 1))
        .shadow(color: Tk.shadow, radius: 16, x: 0, y: 8)   // floating surface
    }
}
