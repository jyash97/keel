// AccountSettingsRow.swift
// Layer: UI (SwiftUI). One account's row in Settings > Accounts: dot, name and status line; opened in
// place it holds the rename field with the three colour dots, the "Show limits and status" switch,
// Open terminal, Sign in to Codex and Remove. Pure rendering of AccountSettingsRowModel (AccountRows.swift).
// ~/.claude's account is never removed: its name carries the "Always kept" tag and its row has a quiet note in
// Remove's place, not a greyed-out button. With one account the row has no dot, no "Current"/"Use" and no colour dots
// (there is nothing to pick between). Esc in the name field puts the name back; it never saves half a name.
import SwiftUI
import KeelCore

struct AccountSettingsRow: View {
    let model: AccountSettingsRowModel
    let onToggle: () -> Void
    /// Returns false when the name was refused (empty, or another account has it): the field goes back.
    let onRename: (String) -> Bool
    let onColor: (Int) -> Void
    let onMakeActive: () -> Void
    let onOpenTerminal: () -> Void
    let onLoginToCodex: () -> Void
    /// "Sign in" next to "Not signed in" (what Claude Code itself said about this account).
    let onSignInToClaude: () -> Void
    let onToggleHooks: () -> Void
    let onRemove: () -> Void
    /// Shown instead of Remove (the Default account: `AccountText.defaultFolderNote`); nil shows Remove.
    let removeNote: String?

    /// Text typed in the name field; saved on Return, when the field loses focus and when the row closes.
    @State private var draft: String
    /// The name the field started from (the account's label as last seen). Only a real edit, a draft that
    /// differs from it, is saved, so a stale field can never rename an account back.
    @State private var draftBase: String
    @FocusState private var labelFocused: Bool

    init(model: AccountSettingsRowModel,
         onToggle: @escaping () -> Void,
         onRename: @escaping (String) -> Bool,
         onColor: @escaping (Int) -> Void,
         onMakeActive: @escaping () -> Void,
         onOpenTerminal: @escaping () -> Void,
         onLoginToCodex: @escaping () -> Void,
         onSignInToClaude: @escaping () -> Void,
         onToggleHooks: @escaping () -> Void,
         onRemove: @escaping () -> Void,
         removeNote: String? = nil) {
        self.model = model
        self.onToggle = onToggle
        self.onRename = onRename
        self.onColor = onColor
        self.onMakeActive = onMakeActive
        self.onOpenTerminal = onOpenTerminal
        self.onLoginToCodex = onLoginToCodex
        self.onSignInToClaude = onSignInToClaude
        self.onToggleHooks = onToggleHooks
        self.onRemove = onRemove
        self.removeNote = removeNote
        _draft = State(initialValue: model.label)
        _draftBase = State(initialValue: model.label)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if model.isExpanded { openPart }
        }
        .padding(Sp.rowH)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Pieces

    /// Dot, name and status open the row; "Current" or "Use" sits beside them (two or more accounts), and the chevron
    /// opens it too. The row is two plain buttons and one control, never a button inside a button.
    private var header: some View {
        HStack(spacing: 8) {
            Button(action: onToggle) {
                HStack(spacing: 0) {
                    if model.showsAccountChoice {
                        // The house 8 pt account dot (as in the header pill and the dropdown), leading the row 10 pt
                        // before the name and sitting on its capital letters.
                        DotLabel(textSize: Typo.bodySize, spacing: Sp.leadGap) {
                            StatusDot(color: Tk.profileColor(model.colorIndex))
                        } label: {
                            nameAndStatus
                        }
                    } else {
                        nameAndStatus
                    }
                    Spacer(minLength: 4)
                }
                // Hit area rule: the whole left part of the row.
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(spokenName))
            .accessibilityHint(Text(model.isExpanded ? "Closes the details" : "Opens the details"))
            if model.showsAccountChoice {
                if model.isCurrent {
                    Pill(text: "Current")
                } else {
                    Button("Use", action: onMakeActive)
                        .buttonStyle(KeelButtonStyle(kind: .secondary))
                        .accessibilityLabel(Text("Use " + model.label))
                }
            }
            Button(action: onToggle) {
                DisclosureChevron(isOpen: model.isExpanded, width: 24)
                    .frame(height: 28)
                    // Hit area rule: the whole 24 x 28 box.
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
        }
    }

    /// What VoiceOver reads for the row: the name, "Always kept" for ~/.claude's account, and the status line.
    private var spokenName: String {
        var parts = [model.label]
        if model.isAlwaysKept { parts.append(AccountText.alwaysKeptTag) }
        parts.append(model.statusLine)
        return parts.joined(separator: ", ")
    }

    /// The name (with "Always kept" for ~/.claude's account) over the status line.
    private var nameAndStatus: some View {
        VStack(alignment: .leading, spacing: Sp.lineGap) {
            HStack(alignment: .firstTextBaseline, spacing: Sp.dotGap) {
                Text(model.label)
                    .font(Typo.name)
                    .foregroundStyle(Tk.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if model.isAlwaysKept { AlwaysKeptTag() }
            }
            Text(model.statusLine)
                .font(Typo.meta)
                .foregroundStyle(Tk.text3)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// What the open row holds, indented under the name.
    private var openPart: some View {
        VStack(alignment: .leading, spacing: 12) {
            nameRow
            if let line = model.signedInLine {
                Text(line)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text3)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if let login = model.claudeLoginLine {
                // What Claude Code itself says about this account's sign-in (claude auth status).
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(login)
                        .font(Typo.meta)
                        .foregroundStyle(model.offersClaudeSignIn ? Tk.warnText : Tk.text3)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    if model.offersClaudeSignIn {
                        Text("\u{00B7}")
                            .font(Typo.meta)
                            .foregroundStyle(Tk.text3)
                            .accessibilityHidden(true)
                        Button(AccountText.signInButton, action: onSignInToClaude)
                            .buttonStyle(KeelButtonStyle(kind: .ghost))
                            .accessibilityLabel(Text("Sign in to Claude as " + model.label))
                    }
                    Spacer(minLength: 0)
                }
            }
            if model.claudeNeedsSignIn {
                // Never "open a terminal and type /login": a terminal the user opened runs as whatever account its
                // shell set, and /login there would replace THAT account's sign-in.
                Text(AccountText.signInHint(label: model.label))
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text3)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            limitsSwitch
            actions
        }
        // Under the name: the 8 pt dot and its 10 pt gap (no indent when the row has no dot).
        .padding(.leading, model.showsAccountChoice ? 8 + Sp.leadGap : 0)
    }

    /// The only place an account is renamed: the field and the three colour dots.
    private var nameRow: some View {
        HStack(spacing: 10) {
            TextField("Name", text: $draft)
                .textFieldStyle(.plain)
                .font(Typo.body)
                .foregroundStyle(Tk.text)
                .focused($labelFocused)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(RoundedRectangle(cornerRadius: Rad.compact, style: .continuous).fill(Tk.bg))
                .onSubmit { commitName() }
                // Esc cancels the typing: the name goes back and the field lets go, so nothing half-typed is saved.
                .onExitCommand {
                    draft = draftBase
                    labelFocused = false
                }
                // Focus left the field (a click elsewhere, or the panel closing): keep what was typed.
                // The work hops to the main actor: renaming changes published state, and with older
                // SDKs this task runs off the main thread.
                .task(id: labelFocused) {
                    await MainActor.run {
                        if !labelFocused { commitName() }
                    }
                }
                // The name can change while the field is on screen: the field follows it when it holds
                // no edit of its own, and the base moves with it (an edit in progress is kept, never
                // saved over the new name unless it differs from it).
                .task(id: model.label) {
                    await MainActor.run {
                        if draft == draftBase { draft = model.label }
                        draftBase = model.label
                    }
                }
                .onDisappear { commitName() }
            // The colour only tells accounts apart: with one account there is nothing to tell apart.
            if model.showsAccountChoice { colorPicker }
        }
    }

    /// Saves a real edit (the draft differs from the name the field started from). A refused name goes back.
    private func commitName() {
        guard draft != draftBase else { return }
        if onRename(draft) {
            draftBase = draft
        } else {
            draft = draftBase
        }
    }

    /// "Show limits and status": the old Connect / Disconnect of Keel's Claude hooks. It opens a confirm
    /// card; the switch only changes once that card is accepted.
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

    private var actions: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button("Open terminal", action: onOpenTerminal)
                    .buttonStyle(KeelButtonStyle(kind: .secondary))
                if model.showsCodexSignIn {
                    Button("Sign in to Codex", action: onLoginToCodex)
                        .buttonStyle(KeelButtonStyle(kind: .secondary))
                }
                Spacer(minLength: 4)
                if removeNote == nil {
                    Button("Remove", action: onRemove)
                        .buttonStyle(KeelButtonStyle(kind: .ghost))
                        .disabled(!model.canRemove)
                }
            }
            if let note = removeNote {
                // A lock and why, where Remove would be: a disabled button with no reason looks broken.
                HStack(alignment: .firstTextBaseline, spacing: Sp.dotGap) {
                    Image(systemName: "lock")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Tk.text3)
                        .centeredOnCapHeight(Typo.labelSize)
                        .accessibilityHidden(true)
                    Text(note)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text3)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// Three 8 pt colour dots; the selected one gets a 2 pt ring (colour is only ever a dot or a ring). Each dot is
    /// a 24 x 24 target (the hit-area floor), so the dots sit 24 pt apart.
    private var colorPicker: some View {
        HStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { index in
                Button { onColor(index) } label: {
                    Circle()
                        .fill(Tk.profileColor(index))
                        .frame(width: 8, height: 8)
                        .padding(3)
                        .overlay(
                            Circle().stroke(Tk.text2, lineWidth: model.colorIndex == index ? 2 : 0)
                        )
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(colorLabel(index))
                .accessibilityLabel(colorLabel(index))
            }
        }
    }

    /// The three profile colours in words (Tk.profile: blue, purple, pink), so the dots are not colour
    /// only: "Colour: blue" or "Colour: blue, selected".
    private func colorLabel(_ index: Int) -> String {
        let names = ["blue", "purple", "pink"]
        var text = "Colour: " + (index >= 0 && index < names.count ? names[index] : "grey")
        if model.colorIndex == index { text += ", selected" }
        return text
    }
}

/// "Always kept" after ~/.claude's account name (Settings row, the dropdown, the setup): a lock and the words, so it is
/// not colour only. The help text is the one sentence that explains it.
struct AlwaysKeptTag: View {
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "lock.fill")
                .font(.system(size: 8, weight: .semibold))
                .accessibilityHidden(true)
            Text(AccountText.alwaysKeptTag)
                .font(Typo.caption)
                .lineLimit(1)
        }
        .foregroundStyle(Tk.text2)
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(Capsule().fill(Tk.raise2))
        .fixedSize()
        .help(AccountText.alwaysKeptLine)
    }
}
