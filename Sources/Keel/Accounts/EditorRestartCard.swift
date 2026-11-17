// EditorRestartCard.swift
// Layer: UI (SwiftUI). The small card that appears after a switch while VS Code, Cursor or Windsurf
// is running: "VS Code and Cursor keep their account until restarted", with one "Restart Cursor"
// button per editor. A button does not restart anything by itself: it opens the confirm card
// ("Cursor will quit and reopen; unsaved work prompts as usual") first.
// Same look as the "didn't stop" card, with a neutral border. It appears at once (only its buttons' press feedback moves).
import SwiftUI

struct EditorRestartCard: View {
    let model: EditorRestartModel
    let onRestart: (String) -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Text(model.text)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Dismiss", action: onDismiss)
                    .buttonStyle(KeelButtonStyle(kind: .ghost))
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(model.editors) { editor in
                    Button("Restart \(editor.name)") { onRestart(editor.id) }
                        .buttonStyle(KeelButtonStyle(kind: .secondary))
                }
            }
        }
        .padding(Sp.rowH)
        .frame(maxWidth: 340, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Rad.group, style: .continuous).fill(Tk.raise))
        .overlay(RoundedRectangle(cornerRadius: Rad.group, style: .continuous).stroke(Tk.line, lineWidth: 1))
        .shadow(color: Tk.shadow, radius: 16, x: 0, y: 8)   // floating surface
    }
}
