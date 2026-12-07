// NewAccountCard.swift
// Layer: UI (SwiftUI) and its display model. The card under the account list after Add account: what is left to do
// (Claude, and Codex when the account has a Codex folder of its own), the buttons that do it, what can go wrong at the
// sign-in, and the "Show limits and status" switch. It follows the real state: once Claude Code says the account is
// signed in, the Claude line says "signed in as w@acme.com" and the title says "Work is ready"; when it is signed in to
// the same Claude account as another one, the line says so and the button becomes "Sign in again".
//
// Every sign-in button opens a terminal Keel sets to this account (AppModel.openTerminal); "Copy sign-in command" is the
// way for any other terminal app, or when macOS did not let Keel open Terminal. The model is built by
// `AppModel.newAccountSteps(for:)` (NewAccountSignIn.swift); the wording lives in KeelCore (ClaudeLoginText.swift).
// Pure rendering: every tap goes out through a closure.
import SwiftUI
import KeelCore

/// One line of the card's checklist.
struct NewAccountStepModel: Identifiable, Equatable {
    /// "claude" or "codex".
    var id: String
    var state: SignInStepState
    var text: String
}

/// Everything the card draws.
struct NewAccountStepsModel: Equatable {
    /// What the Claude button does.
    enum ClaudeAction: Equatable {
        /// "Sign in to Claude": a terminal as this account runs the sign-in.
        case signIn
        /// "Sign in again": the same Claude account as another one; a terminal signs out, then in.
        case signInAgain
        /// Claude Code is older than a sign-in per account: "Update Claude Code" instead (a terminal runs `claude update`).
        case update
    }

    var accountId: String
    /// "Next: sign in to Work", or "Work is ready".
    var title: String
    var steps: [NewAccountStepModel]
    /// nil once Claude is signed in (nothing left to press).
    var claudeAction: ClaudeAction?
    /// The sentence that goes with `.update`; nil otherwise.
    var updateNote: String?
    /// "Sign in to Codex" is offered: the account has a Codex folder of its own and Codex is not signed in.
    var offersCodexSignIn: Bool
    /// Quiet lines under the buttons: where the sign-in happens, which browser account, a credential variable.
    var notes: [String]
    /// "Show limits and status" is on for the account.
    var hooksConnected: Bool
}

struct NewAccountCard: View {
    let model: NewAccountStepsModel
    let onClaude: (NewAccountStepsModel.ClaudeAction) -> Void
    let onCodex: () -> Void
    let onCopyClaude: () -> Void
    let onCopyCodex: () -> Void
    let onToggleHooks: () -> Void
    let onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(model.title)
                    .font(Typo.name)
                    .foregroundStyle(Tk.text)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button("Done", action: onDone)
                    .buttonStyle(KeelButtonStyle(kind: .ghost))
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(model.steps) { step in
                    stepLine(step)
                }
            }
            if let note = model.updateNote {
                Text(note)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.warnText)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            buttons
            if !model.notes.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(model.notes.enumerated()), id: \.offset) { item in
                        Text(item.element)
                            .font(Typo.meta)
                            .foregroundStyle(Tk.text3)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            limitsSwitch
        }
        .padding(Sp.rowH)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Rad.group, style: .continuous).fill(Tk.raise))
    }

    /// The buttons that are left: the Claude one, Codex, and the copy fallbacks (ghost, so they stay quiet).
    private var buttons: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if let action = model.claudeAction {
                    Button(claudeTitle(action)) { onClaude(action) }
                        .buttonStyle(KeelButtonStyle(kind: .primary))
                }
                if model.offersCodexSignIn {
                    Button("Sign in to Codex", action: onCodex)
                        .buttonStyle(KeelButtonStyle(kind: model.claudeAction == nil ? .primary : .secondary))
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                if let action = model.claudeAction, action != .update {
                    Button(AccountText.copySignInCommand, action: onCopyClaude)
                        .buttonStyle(KeelButtonStyle(kind: .ghost))
                        .help("For any terminal app: the command sets this account's folder itself.")
                }
                if model.offersCodexSignIn {
                    Button(AccountText.copyCodexSignInCommand, action: onCopyCodex)
                        .buttonStyle(KeelButtonStyle(kind: .ghost))
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func claudeTitle(_ action: NewAccountStepsModel.ClaudeAction) -> String {
        switch action {
        case .signIn: return "Sign in to Claude"
        case .signInAgain: return AccountText.signInAgainShort
        case .update: return AccountText.updateClaudeButton
        }
    }

    /// An icon and the line. The icon is not the only signal: the words say the same ("signed in", "not signed in yet").
    private func stepLine(_ step: NewAccountStepModel) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Sp.leadGap) {
            Image(systemName: icon(step.state))
                .font(.system(size: 12))
                .foregroundStyle(color(step.state))
                .frame(width: 16, height: 16)
                .centeredOnCapHeight(Typo.labelSize)
                .accessibilityHidden(true)
            Text(step.text)
                .font(Typo.meta)
                .foregroundStyle(step.state == .problem ? Tk.warnText : Tk.text2)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private func icon(_ state: SignInStepState) -> String {
        switch state {
        case .todo: return "circle"
        case .checking: return "ellipsis.circle"
        case .done: return "checkmark.circle.fill"
        case .problem: return "exclamationmark.triangle"
        }
    }

    private func color(_ state: SignInStepState) -> Color {
        switch state {
        case .todo, .checking: return Tk.text3
        case .done: return Tk.goodText
        case .problem: return Tk.warnText
        }
    }

    /// The same switch and caption as the account's row; it still opens the confirm card.
    private var limitsSwitch: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(AccountText.limitsSwitchTitle)
                    .font(Typo.body)
                    .foregroundStyle(Tk.text)
                Text(AccountText.limitsSwitchCaption)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text3)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Switch(isOn: model.hooksConnected, label: AccountText.limitsSwitchTitle, onChange: { _ in onToggleHooks() })
        }
    }
}
