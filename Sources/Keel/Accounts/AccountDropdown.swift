// AccountDropdown.swift
// Layer: UI (SwiftUI overlay). The list that opens under the header pill. It floats over the panel
// like the confirm card (a card with a border and one shadow), but it is not a popover: it lives
// inside the panel, so Esc and a click outside close it. It appears and disappears instantly.
//
// Shown only with two or more accounts (`AppModel.showsAccountUI`: with one there is no pill to open it).
// One row per account: colour dot, name ("Always kept" on ~/.claude's), "Current" on the active one and one plain
// status line ("Claude
// signed in · Codex signed in"). A sign-in Keel knows is missing gets its own amber line under the row, with a warning
// symbol and the words ("Claude not signed in · Sign in"); clicking that line starts the sign-in in a terminal opened
// as the account. Clicking the row switches. The terminal icon at the end opens a new
// terminal as that account WITHOUT switching. For any account but Default, with two or more accounts, a trash icon (shown on hover, always there
// for VoiceOver) and the row's right-click menu remove the account from Keel's list, after the confirm card; its
// folders stay. The row is one button and each icon another (never nested).
// The footer opens Settings, where the accounts are.
import SwiftUI
import KeelCore

struct AccountDropdown: View {
    let rows: [AccountRowModel]
    /// How switching works: its summary is the quiet line under the list, its detail the help text.
    let switching: SwitchingHelpModel
    let onSelect: (String) -> Void
    let onTerminal: (String) -> Void
    /// "Copy command for another terminal" (Warp, Ghostty and others Keel cannot open): the account's setup line.
    var onCopyCommand: (String) -> Void = { _ in }
    /// A row's "not signed in" line: account id, and true for Codex. Starts that sign-in.
    let onSignIn: (String, Bool) -> Void
    /// Remove from Keel (the list only), after the confirm card. Offered while there are two or more accounts,
    /// never for the Default account (~/.claude).
    let onRemove: (String) -> Void
    let onManage: () -> Void
    /// "Turn on" under the summary while new terminals do not follow the switch.
    let onTurnOnTerminals: () -> Void
    let onClose: () -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            // A click anywhere else closes the list (clear, so the panel is not dimmed for a quick switch).
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { onClose() }
            card
                .padding(.leading, 12)
                .padding(.top, 46)
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            list
            // With one account there is nothing to switch to: no "Pick an account here" line, and no "Turn on" that
            // would edit a shell file for nothing.
            if rows.count > 1 {
                Hairline()
                switchingLine
            }
            Hairline()
            manageButton
        }
        .frame(width: 340)
        .floatingSheet()
    }

    /// Up to five accounts are drawn in full; more scroll inside a fixed-height box.
    private var list: some View {
        Group {
            if rows.count <= 5 {
                rowList
            } else {
                ScrollView(.vertical, showsIndicators: false) { rowList }
                    .frame(height: 300)
            }
        }
    }

    private var rowList: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                if index > 0 { Hairline(inset: Sp.rowH) }
                AccountDropdownRow(model: row, canRemove: rows.count > 1 && !row.isDefault,
                                   onSelect: { onSelect(row.id) },
                                   onTerminal: { onTerminal(row.id) },
                                   onSignIn: { onSignIn(row.id, $0) },
                                   onRemove: { onRemove(row.id) },
                                   onCopyCommand: { onCopyCommand(row.id) })
            }
        }
    }

    /// The same words as the "How switching works" part of the Add account card (one function builds both).
    private var switchingLine: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(switching.summary)
                .font(Typo.caption)
                .foregroundStyle(Tk.text3)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            if switching.offersTurnOn {
                TextButton(title: AccountText.turnOn, action: onTurnOnTerminals)
            }
        }
        .padding(.horizontal, Sp.rowH)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(switching.detail.joined(separator: "\n"))
    }

    private var manageButton: some View {
        Button(action: onManage) {
            HStack {
                Text("Manage accounts\u{2026}")
                    .font(Typo.label)
                    .foregroundStyle(Tk.text2)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Sp.rowH)
            .frame(height: 36)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Hit area rule: the whole footer row.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct AccountDropdownRow: View {
    let model: AccountRowModel
    let canRemove: Bool
    let onSelect: () -> Void
    let onTerminal: () -> Void
    /// True for the Codex sign-in.
    let onSignIn: (Bool) -> Void
    let onRemove: () -> Void
    let onCopyCommand: () -> Void
    @State private var hovering = false

    init(model: AccountRowModel, canRemove: Bool, onSelect: @escaping () -> Void, onTerminal: @escaping () -> Void,
         onSignIn: @escaping (Bool) -> Void, onRemove: @escaping () -> Void,
         onCopyCommand: @escaping () -> Void = {}) {
        self.model = model
        self.canRemove = canRemove
        self.onSelect = onSelect
        self.onTerminal = onTerminal
        self.onSignIn = onSignIn
        self.onRemove = onRemove
        self.onCopyCommand = onCopyCommand
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            mainRow
            ForEach(model.signIns) { line in
                signInLine(line)
            }
        }
        .background(hovering ? Tk.raise2 : Color.clear)
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Open terminal as \(model.label)", action: onTerminal)
            Button("Copy command for another terminal", action: onCopyCommand)
            if canRemove {
                Divider()
                Button("Remove \(model.label) from Keel\u{2026}", action: onRemove)
            }
        }
    }

    /// "Claude not signed in \u{00B7} Sign in": amber words with a warning symbol (never colour alone), one button that
    /// starts that sign-in. Under the row's button, not inside it (buttons are never nested); the symbol sits in the
    /// dot's column.
    private func signInLine(_ line: AccountRowSignInModel) -> some View {
        Button(action: { onSignIn(line.codex) }) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "exclamationmark.triangle")
                    .font(Typo.caption)
                    .foregroundStyle(Tk.textColor(.warn))
                    .accessibilityHidden(true)
                Text(line.text)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.textColor(.warn))
                Text("\u{00B7}")
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text3)
                Text(SignInText.button)
                    .font(Typo.label)
                    .foregroundStyle(Tk.text2)
                Spacer(minLength: 0)
            }
            .padding(.leading, Sp.rowH)
            .padding(.trailing, 6)
            .padding(.bottom, Sp.rowV)
            // Hit area rule: the whole line, never under 24 pt high.
            .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(line.help)
        .accessibilityLabel(Text(line.text + ". " + line.help))
    }

    private var mainRow: some View {
        HStack(spacing: 4) {
            Button(action: onSelect) {
                HStack(spacing: 0) {
                    // The dot leads the row (10 pt to the name, like a session row) and sits on the name's capital
                    // letters, whatever the status line under it does.
                    DotLabel(textSize: Typo.bodySize, spacing: Sp.leadGap) {
                        StatusDot(color: Tk.profileColor(model.colorIndex))
                    } label: {
                        VStack(alignment: .leading, spacing: Sp.lineGap) {
                            HStack(alignment: .firstTextBaseline, spacing: Sp.dotGap) {
                                Text(model.label)
                                    .font(Typo.name)
                                    .foregroundStyle(Tk.text)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                if model.isDefault { AlwaysKeptTag() }
                                if model.isCurrent { Pill(text: "Current").fixedSize() }
                            }
                            if !model.statusLine.isEmpty {
                                Text(model.statusLine)
                                    .font(Typo.meta)
                                    .foregroundStyle(Tk.text3)
                                    .lineLimit(2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.leading, Sp.rowH)
                .padding(.top, Sp.rowV)
                // A sign-in line follows close under the row (it carries the row's bottom padding itself).
                .padding(.bottom, model.signIns.isEmpty ? Sp.rowV : 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                // Hit area rule: the whole row, including the empty space.
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.isCurrent ? "\(model.label), current account" : "Switch to \(model.label)")
            IconButton(systemName: "terminal", help: "Open a new terminal window as \(model.label)",
                       isDestructive: false, action: onTerminal)
                .padding(.trailing, canRemove ? 0 : 6)
            if canRemove {
                // Shown on hover so the list stays calm; still there (and read) for the keyboard and VoiceOver.
                IconButton(systemName: "trash", help: "Remove \(model.label) from Keel (its folders stay)",
                           isDestructive: true, action: onRemove)
                    .opacity(hovering ? 1 : 0)
                    .padding(.trailing, 6)
            }
        }
    }
}
