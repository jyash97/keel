// AccountsSettingsSection.swift
// Layer: UI (SwiftUI). Settings > Accounts, the first block of the Settings screen. One account's row is
// AccountSettingsRow.swift; the account parts of Settings > Advanced are AccountsAdvancedSection.swift.
//
// Accounts: one row per account (colour dot, name, "Claude signed in · Codex signed in", and "Current"
// or "Use"). A click on the row opens it in place (one at a time): rename, colour, the "Show limits and
// status" switch (the old Connect / Disconnect of the Claude hooks, still behind its confirm card), Open
// terminal, Sign in to Codex (only when Codex is not signed in) and Remove. Below the list: the shared-login
// warning (with "Sign in again in <account>"), one calm note when a variable or apiKeyHelper makes accounts use one
// sign-in, a quiet line when Claude Code is too old for separate sign-ins, the "Next: sign in" card after Add, one
// line for Claude folders found on this Mac, the Add form, and the one switch "New terminals use the selected account".
//
// Pure rendering of AccountsSettingsModel (AccountRows.swift); every action goes to AccountsViewModel.
// Every button is a KeelButtonStyle button or has its own .contentShape. Only the shared folds and the press
// feedback move (DesignSystem/Motion.swift).
import SwiftUI
import KeelCore

struct AccountsSettingsSection: View {
    @ObservedObject var vm: AccountsViewModel
    /// The text typed in the "Add account" field.
    @State private var newName = ""

    // Explicit init: a private @State would make the memberwise init private (SettingsView is another file).
    init(vm: AccountsViewModel) {
        self.vm = vm
    }

    var body: some View {
        let model = vm.settings
        VStack(alignment: .leading, spacing: Sp.section) {
            accountsBlock(model)
            terminalsSwitch(model.hook)
        }
    }

    // MARK: - Accounts

    private func accountsBlock(_ model: AccountsSettingsModel) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "Accounts")
            RowGroup {
                DividedList(items: model.rows, inset: Sp.rowH) { row in
                    AccountSettingsRow(model: row,
                                       onToggle: { vm.toggleExpanded(row.id) },
                                       onRename: { vm.rename(row.id, to: $0) },
                                       onColor: { vm.setColor(row.id, index: $0) },
                                       onMakeActive: { vm.makeActive(row.id) },
                                       // Not signed in yet: the row says "open a terminal, type claude, then
                                       // /login", so the window shows which folder it uses first.
                                       onOpenTerminal: {
                                           if row.claudeNeedsSignIn {
                                               vm.signInToClaude(row.id)
                                           } else {
                                               vm.openTerminal(row.id)
                                           }
                                       },
                                       onLoginToCodex: { vm.loginToCodex(row.id) },
                                       onSignInToClaude: { vm.signInToClaude(row.id) },
                                       onToggleHooks: { vm.toggleClaudeHooks(row.id) },
                                       onRemove: { vm.remove(row.id) })
                }
            }
            ForEach(model.sharedLoginWarnings) { warning in
                warningCard(warning.text, fixes: warning.fixes)
                    .padding(.top, Sp.heading)
            }
            if let note = model.overrideNote {
                quietNote(note, icon: "key")
                    .padding(.top, Sp.heading)
            }
            if let note = model.versionNote {
                quietNote(note, icon: "arrow.up.circle")
                    .padding(.top, Sp.heading)
            }
            if let card = model.newAccount {
                nextSteps(card)
                    .padding(.top, Sp.heading)
            }
            if let title = model.foundTitle {
                foundGroup(title: title, model: model)
                    .padding(.top, Sp.heading)
            }
            addForm(model)
                .padding(.top, Sp.heading)
        }
    }

    /// Two accounts that report the same Claude email. Calm: an icon, the sentence and one button per account that
    /// should sign in again (a terminal opens as that account and runs claude auth logout, then claude auth login).
    private func warningCard(_ text: String, fixes: [SharedLoginFixModel]) -> some View {
        // The sign sits on the first line's capital letters, however the sentence wraps.
        HStack(alignment: .firstTextBaseline, spacing: Sp.leadGap) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 13))
                .foregroundStyle(Tk.warnText)
                .frame(width: 16, height: 16)
                .centeredOnCapHeight(Typo.labelSize)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text(text)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text2)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                if !fixes.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(fixes) { fix in
                            Button(fix.title) { vm.signInAgain(fix.id) }
                                .buttonStyle(KeelButtonStyle(kind: .secondary))
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(Sp.rowH)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Rad.group, style: .continuous).fill(Tk.warnSoft))
    }

    /// A quiet line under the accounts: an icon and one or two sentences, no colour of its own.
    private func quietNote(_ text: String, icon: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Sp.leadGap) {
            Image(systemName: icon)
                .font(.system(size: 12))
                .foregroundStyle(Tk.text3)
                .frame(width: 16, height: 16)
                .centeredOnCapHeight(Typo.labelSize)
                .accessibilityHidden(true)
            Text(text)
                .font(Typo.meta)
                .foregroundStyle(Tk.text3)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Sp.rowH)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// After Add: sign in (two buttons), the "Show limits and status" switch with its one sentence (the
    /// switch still opens the confirm card), and Done.
    private func nextSteps(_ card: NewAccountCardModel) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Next: sign in to \(card.label)")
                    .font(Typo.name)
                    .foregroundStyle(Tk.text)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button("Done") { vm.dismissNewAccount() }
                    .buttonStyle(KeelButtonStyle(kind: .ghost))
            }
            HStack(spacing: 8) {
                Button("Sign in to Claude") { vm.signInToClaude(card.accountId) }
                    .buttonStyle(KeelButtonStyle(kind: .primary))
                if card.hasCodex {
                    Button("Sign in to Codex") { vm.loginToCodex(card.accountId) }
                        .buttonStyle(KeelButtonStyle(kind: .secondary))
                }
                Spacer(minLength: 0)
            }
            Text("A new terminal window opens and shows which folder it uses. For Claude, type claude, then /login.")
                .font(Typo.meta)
                .foregroundStyle(Tk.text3)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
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
                Switch(isOn: card.hooksConnected, label: AccountText.limitsSwitchTitle, onChange: { _ in vm.toggleClaudeHooks(card.accountId) })
            }
        }
        .padding(Sp.rowH)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Rad.group, style: .continuous).fill(Tk.raise))
    }

    /// "Found 2 more Claude accounts on this Mac · Add": one line that opens the list.
    private func foundGroup(title: String, model: AccountsSettingsModel) -> some View {
        RowGroup {
            DisclosureRow(title: title, expanded: model.foundExpanded, trailing: "Add") { vm.toggleFound() }
            if model.foundExpanded {
                Hairline(inset: Sp.rowH)
                DividedList(items: model.found, inset: Sp.rowH) { item in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Text(item.label)
                                .font(Typo.name)
                                .foregroundStyle(Tk.text)
                                .lineLimit(1)
                                .help(item.id)
                            Spacer(minLength: 4)
                            if item.hooksConnected {
                                Button("Stop showing limits") { vm.toggleFoundHooks(item.id) }
                                    .buttonStyle(KeelButtonStyle(kind: .ghost))
                                    .help("Take Keel out of this account's Claude settings")
                            }
                            if item.nameCard == nil {
                                // Opens the naming card; the folder is added only when the name is saved.
                                Button("Add") { vm.addFound(item.id) }
                                    .buttonStyle(KeelButtonStyle(kind: .secondary))
                            }
                        }
                        if let card = item.nameCard {
                            NameSetupCard(model: card,
                                          onSave: { vm.saveFoundName(item.id, name: $0) },
                                          onDismiss: { vm.cancelFoundNaming() })
                                .id(card.key)
                        }
                    }
                    .padding(Sp.rowH)
                }
            }
        }
    }

    private func addForm(_ model: AccountsSettingsModel) -> some View {
        RowGroup {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    TextField("New account name, for example Client X", text: $newName)
                        .textFieldStyle(.plain)
                        .font(Typo.body)
                        .foregroundStyle(Tk.text)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(RoundedRectangle(cornerRadius: Rad.compact, style: .continuous).fill(Tk.bg))
                        .onSubmit { if model.addingCaption == nil { submitNewAccount() } }
                    Button("Add") { submitNewAccount() }
                        .buttonStyle(KeelButtonStyle(kind: .secondary))
                        .disabled(model.addingCaption != nil)
                }
                if let caption = model.addingCaption {
                    Text(caption)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text3)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(Sp.rowH)
        }
    }

    private func submitNewAccount() {
        if vm.add(name: newName) { newName = "" }
    }

    // MARK: - New terminals

    /// The one switch below the list. It still goes through the confirm card (the state only changes after
    /// the card's button), so a tap never edits a file by itself.
    private func terminalsSwitch(_ hook: ShellHookModel) -> some View {
        RowGroup {
            VStack(alignment: .leading, spacing: 0) {
                SettingRow(title: "New terminals use the selected account",
                           caption: "Every new terminal starts with the account you pick. Terminals that are already open keep theirs.") {
                    Switch(isOn: hook.isOn, label: "New terminals use the selected account", onChange: { _ in vm.toggleHook() })
                        .disabled(!hook.canToggle)
                }
                if let note = hook.note {
                    Text(note)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.warnText)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Sp.rowH)
                        .padding(.bottom, Sp.rowH)
                }
            }
        }
    }
}
