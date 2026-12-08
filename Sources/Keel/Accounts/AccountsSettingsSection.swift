// AccountsSettingsSection.swift
// Layer: UI (SwiftUI). Settings > Accounts, the first block of the Settings screen. One account's row is
// AccountSettingsRow.swift; the account parts of Settings > Advanced are AccountsAdvancedSection.swift.
//
// Accounts: one row per account (colour dot, name, "Claude signed in · Codex signed in", and "Current"
// or "Use"). A click on the row opens it in place (one at a time): rename, colour, the "Show limits and
// status" switch (the old Connect / Disconnect of the Claude hooks, still behind its confirm card), Open
// terminal, Sign in to Codex (only when Codex is not signed in) and Remove. Below the list: the shared-login
// warning (with "Count <account> as part of <account>" and "Sign in again in <account>"), one calm note when a
// variable or apiKeyHelper makes accounts use one sign-in, a quiet line when Claude Code is too old for separate
// sign-ins, the new-account card after Add (NewAccountCard.swift: what is left to sign in, Copy sign-in command,
// Update Claude Code), one line for the other Claude folders on this Mac (each with Separate account / Part of
// <account> / Ignore, as in the setup; none selected while nobody chose), the Add form, and the one switch "New
// terminals use the selected account". ~/.claude's row carries "Always kept" and a quiet note instead of Remove.
//
// One account: no "Current"/"Use", no colour dots and no terminals switch (unless it is on). The Add form then asks
// for the current account's name too, so adding the second account names both.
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
    /// The current account's name as typed in the Add form while there is one account; nil = not edited (the field
    /// shows the account's name).
    @State private var currentName: String? = nil

    // Explicit init: a private @State would make the memberwise init private (SettingsView is another file).
    init(vm: AccountsViewModel) {
        self.vm = vm
    }

    var body: some View {
        let model = vm.settings
        VStack(alignment: .leading, spacing: Sp.section) {
            accountsBlock(model)
            // With one account there is nothing for new terminals to follow: the switch shows once a second account
            // exists, or while it is on (so it can be turned off) or has something to say (a damaged block).
            if model.showsTerminalsSwitch {
                terminalsSwitch(model.hook)
            }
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
                                       // Not signed in yet: the terminal starts the sign-in itself, and only when
                                       // its CLAUDE_CONFIG_DIR really is this account's (TerminalCommandRules).
                                       // While Claude Code is too old for a sign-in per account, a plain terminal
                                       // (the sign-in would only bring the "update first" toast).
                                       onOpenTerminal: {
                                           if row.claudeNeedsSignIn && !vm.claudeNeedsUpdate {
                                               vm.signInToClaude(row.id)
                                           } else {
                                               vm.openTerminal(row.id)
                                           }
                                       },
                                       onLoginToCodex: { vm.loginToCodex(row.id) },
                                       onSignInToClaude: { vm.signInToClaude(row.id) },
                                       onToggleHooks: { vm.toggleClaudeHooks(row.id) },
                                       onRemove: { vm.remove(row.id) },
                                       removeNote: vm.removeNote(for: row.id))
                }
            }
            ForEach(model.sharedLoginWarnings) { warning in
                warningCard(warning.text, merges: warning.merges, fixes: warning.fixes, keepKey: warning.keepKey)
                    .padding(.top, Sp.heading)
            }
            ForEach(model.keptSameLogins) { kept in
                HStack(spacing: 8) {
                    Text(kept.text)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text3)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    TextButton(title: "Warn me again", action: { vm.warnSameLoginAgain(kept.id) })
                }
                .padding(.horizontal, Sp.rowH)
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
                NewAccountCard(model: card,
                               onClaude: { action in
                                   switch action {
                                   case .signIn: vm.signInToClaude(card.accountId)
                                   case .signInAgain: vm.signInAgain(card.accountId)
                                   case .update: vm.updateClaudeCode()
                                   }
                               },
                               onCodex: { vm.loginToCodex(card.accountId) },
                               onCopyClaude: { vm.copySignInCommand(card.accountId, codex: false) },
                               onCopyCodex: { vm.copySignInCommand(card.accountId, codex: true) },
                               onToggleHooks: { vm.toggleClaudeHooks(card.accountId) },
                               onDone: { vm.dismissNewAccount() })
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

    /// Two accounts that report the same Claude email. Calm: an icon, the sentence, "Count <account> as part of
    /// <account>" (one login is one account; a confirm card first, only Keel's list changes) and one button per account
    /// that should sign in again (a terminal opens as that account and runs claude auth logout, then claude auth login).
    private func warningCard(_ text: String, merges: [SharedLoginFixModel], fixes: [SharedLoginFixModel],
                             keepKey: String) -> some View {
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
                // Most often the second folder was signed in by mistake, so Sign in again comes first.
                HStack(spacing: 8) {
                    ForEach(fixes) { fix in
                        Button(fix.title) { vm.signInAgain(fix.id) }
                            .buttonStyle(KeelButtonStyle(kind: .secondary))
                    }
                    // Kept on one login on purpose: the warning goes from Settings, the Now tab and the menu bar.
                    if !keepKey.isEmpty {
                        Button("Keep both") { vm.keepSameLogin(keepKey) }
                            .buttonStyle(KeelButtonStyle(kind: .ghost))
                    }
                    Spacer(minLength: 0)
                }
                // One button per line: the titles name two accounts and would not fit side by side.
                ForEach(merges) { merge in
                    Button(merge.title) { vm.countAsPartOf(merge.id) }
                        .buttonStyle(KeelButtonStyle(kind: .ghost))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(Sp.rowH)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Rad.group, style: .continuous).fill(Tk.warnSoft))
    }

    /// Above the naming card of a found folder that was last signed in as the same Claude account as a listed one: the
    /// sentence and "Part of <that account>" (the choice that fits such a folder: one login, one account).
    private func sameLoginNote(_ text: String, sameAsTitle: String?, onSameAs: @escaping () -> Void) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Sp.leadGap) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 12))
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
                if let title = sameAsTitle {
                    Button(title, action: onSameAs)
                        .buttonStyle(KeelButtonStyle(kind: .secondary))
                }
            }
            Spacer(minLength: 0)
        }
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

    /// "Other Claude folders on this Mac · 2 to choose": one line that opens the list. Each folder has the setup's
    /// three choices: Separate account (opens the naming card), Part of <account> and Ignore.
    private func foundGroup(title: String, model: AccountsSettingsModel) -> some View {
        RowGroup {
            DisclosureRow(title: title, expanded: model.foundExpanded, trailing: "Choose") { vm.toggleFound() }
            if model.foundExpanded {
                Hairline(inset: Sp.rowH)
                DividedList(items: model.found, inset: Sp.rowH) { item in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: Sp.lineGap) {
                                Text(item.label)
                                    .font(Typo.name)
                                    .foregroundStyle(Tk.text)
                                    .lineLimit(1)
                                Text(item.path)
                                    .font(Typo.monoSmall)
                                    .foregroundStyle(Tk.text3)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            .help(item.id)
                            Spacer(minLength: 4)
                            if item.hooksConnected {
                                Button("Stop showing limits") { vm.toggleFoundHooks(item.id) }
                                    .buttonStyle(KeelButtonStyle(kind: .ghost))
                                    .help("Take Keel out of this account's Claude settings")
                            }
                        }
                        if item.nameCard == nil {
                            // "Separate account" opens the naming card; the folder is added only when the name is saved.
                            SegmentedChoice(choices: vm.foundChoices(item.id), style: .inset,
                                            label: "How Keel uses \(item.label)",
                                            onSelect: { vm.chooseFound(item.id, choiceId: $0) })
                            Text(vm.foundChoiceCaption(item.id, label: item.label))
                                .font(Typo.meta)
                                .foregroundStyle(Tk.text3)
                                .lineSpacing(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if let card = item.nameCard {
                            if let line = item.lastSignedInAs {
                                Text(line)
                                    .font(Typo.meta)
                                    .foregroundStyle(Tk.text3)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            if let warning = item.sameLoginWarning {
                                sameLoginNote(warning, sameAsTitle: item.partOfTitle,
                                              onSameAs: {
                                                  if let target = item.partOfAccountId {
                                                      vm.useFoundAsPartOf(item.id, accountId: target)
                                                  }
                                              })
                            }
                            NameSetupCard(model: card,
                                          onSave: { vm.saveFoundName(item.id, name: $0, currentName: $1) },
                                          onDismiss: { vm.cancelFoundNaming() })
                                .id(card.key)
                        }
                    }
                    .padding(Sp.rowH)
                }
            }
        }
    }

    /// The Add form. While there is one account it names both: a field for the current account (it starts with its
    /// name) above the new one, and one line about what a second account is for.
    private func addForm(_ model: AccountsSettingsModel) -> some View {
        RowGroup {
            VStack(alignment: .leading, spacing: 8) {
                if let current = model.currentName {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(AccountText.currentNameLabel)
                            .font(Typo.meta)
                            .foregroundStyle(Tk.text3)
                        nameField(AccountText.currentNameLabel,
                                  text: Binding(get: { currentName ?? current }, set: { currentName = $0 }),
                                  onEscape: { currentName = nil },
                                  onSubmit: { if model.addingCaption == nil { submitNewAccount(model) } })
                    }
                    Text(AccountText.newNameLabel)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text3)
                }
                HStack(spacing: 8) {
                    nameField(AccountText.newNamePlaceholder, text: $newName, onEscape: { newName = "" },
                              onSubmit: { if model.addingCaption == nil { submitNewAccount(model) } })
                    Button("Add") { submitNewAccount(model) }
                        .buttonStyle(KeelButtonStyle(kind: .secondary))
                        .disabled(model.addingCaption != nil)
                }
                if let caption = model.addingCaption ?? model.addCaption {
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

    /// One field of the Add form. Esc clears what was typed (macOS: Esc in a field undoes the typing).
    private func nameField(_ placeholder: String, text: Binding<String>, onEscape: @escaping () -> Void,
                           onSubmit: @escaping () -> Void) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.plain)
            .font(Typo.body)
            .foregroundStyle(Tk.text)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: Rad.compact, style: .continuous).fill(Tk.bg))
            .accessibilityLabel(Text(placeholder))
            .onSubmit(onSubmit)
            .onExitCommand(perform: onEscape)
    }

    private func submitNewAccount(_ model: AccountsSettingsModel) {
        // The current account's field counts only while it is shown (one account) and was edited.
        let current = model.currentName == nil ? nil : currentName
        if vm.add(name: newName, currentName: current) {
            newName = ""
            currentName = nil
        }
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
