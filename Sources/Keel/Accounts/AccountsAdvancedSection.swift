// AccountsAdvancedSection.swift
// Layer: UI (SwiftUI). The account parts of Settings > Advanced: Apps opened from the Dock, which terminal
// app to open, the exact shell line with Copy line, "Show the account in terminal tab titles" (TabTitleRules), and
// each account's Codex folder. SettingsView draws it inside the Advanced disclosure. Pure rendering of
// AccountsSettingsModel (AccountRows.swift). With one account the switching parts (the Dock switch, the shell line,
// the tab titles switch, the footnote) are left out unless they are on: there is nothing to switch between.
import SwiftUI
import KeelCore

/// The account parts of Settings > Advanced: Apps opened from the Dock, the terminal app, the exact shell
/// line (with Copy line) and each account's Codex folder. SettingsView draws it inside the Advanced
/// disclosure; nothing here is shown until that is open.
struct AccountsAdvancedSection: View {
    @ObservedObject var vm: AccountsViewModel

    var body: some View {
        let model = vm.settings
        VStack(alignment: .leading, spacing: Sp.section) {
            terminalsBlock(model)
            if !model.codexFolders.isEmpty { codexBlock(model.codexFolders) }
        }
    }

    private func terminalsBlock(_ model: AccountsSettingsModel) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "Terminals and apps")
            RowGroup {
                if model.showsTerminalsSwitch || model.appsFollowSwitch {
                    SettingRow(title: "Apps opened from the Dock use the selected account too",
                               caption: model.appsFollowCaption) {
                        Switch(isOn: model.appsFollowSwitch, label: "Apps opened from the Dock use the selected account too", onChange: { vm.setAppsFollowSwitch($0) })
                    }
                    Hairline(inset: Sp.rowH)
                }
                SettingBlock(title: "Open terminal in",
                             caption: "Automatic uses iTerm2 only when most of your sessions run there. The first time, macOS asks if Keel may control the terminal.") {
                    SegmentedChoice(choices: model.terminalChoices, style: .inset, fullWidth: true,
                                    onSelect: { vm.chooseTerminal($0) })
                }
                if model.showsTerminalsSwitch {
                    Hairline(inset: Sp.rowH)
                    shellLine(model.hook)
                }
                if let keep = model.keepConfigDir {
                    Hairline(inset: Sp.rowH)
                    SettingRow(title: keep.title, caption: keep.caption) {
                        Switch(isOn: keep.isOn, label: keep.title, onChange: { vm.setKeepConfigDir($0) })
                    }
                }
                if model.showsTerminalsSwitch || vm.accountInTabTitles {
                    Hairline(inset: Sp.rowH)
                    SettingRow(title: TabTitleText.settingTitle, caption: TabTitleText.settingCaption) {
                        Switch(isOn: vm.accountInTabTitles, label: TabTitleText.settingTitle,
                               onChange: { vm.setAccountInTabTitles($0) })
                    }
                }
            }
            if model.showsTerminalsSwitch {
                Text("The selected account is the one new terminals use. Switching never touches a sign-in: Keel only sets CLAUDE_CONFIG_DIR and CODEX_HOME.")
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text3)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Sp.heading)
            }
        }
    }

    /// The exact line the "New terminals use the selected account" switch adds, for people who prefer to add it by hand.
    private func shellLine(_ hook: ShellHookModel) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("New terminals: " + hook.statusWord)
                .font(Typo.body)
                .foregroundStyle(Tk.text)
            Text(hook.files.isEmpty ? "Or add this line yourself"
                                    : "Or add this line yourself to " + hook.files.joined(separator: ", "))
                .font(Typo.meta)
                .foregroundStyle(Tk.text3)
                .fixedSize(horizontal: false, vertical: true)
            Text(hook.line)
                .font(Typo.monoSmall)
                .foregroundStyle(Tk.text2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Rad.button, style: .continuous).fill(Tk.bg))
            HStack {
                Button("Copy line") { vm.copyHookLine() }
                    .buttonStyle(KeelButtonStyle(kind: .ghost))
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Sp.rowH)
    }

    private func codexBlock(_ folders: [AccountCodexFolderModel]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "Codex folder per account")
            RowGroup {
                DividedList(items: folders, inset: Sp.rowH) { folder in
                    CodexFolderRow(model: folder, onChoose: { vm.chooseCodexHome(folder.id, path: $0) })
                }
            }
        }
    }
}

/// One account's Codex folder with a Change button that opens the list of folders to pick from.
private struct CodexFolderRow: View {
    let model: AccountCodexFolderModel
    let onChoose: (String) -> Void
    @State private var open = false

    // Explicit init: a private @State would make the memberwise init private.
    init(model: AccountCodexFolderModel, onChoose: @escaping (String) -> Void) {
        self.model = model
        self.onChoose = onChoose
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.label)
                        .font(Typo.body)
                        .foregroundStyle(Tk.text)
                        .lineLimit(1)
                    Text(model.path)
                        .font(Typo.monoSmall)
                        .foregroundStyle(Tk.text3)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 4)
                Button(open ? "Done" : "Change") { open.toggle() }
                    .buttonStyle(KeelButtonStyle(kind: .ghost))
            }
            if open {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(model.choices) { choice in
                        Button {
                            onChoose(choice.id)
                            open = false
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(choice.isSelected ? Tk.text : Color.clear)
                                    .frame(width: 12)
                                Text(choice.title)
                                    .font(Typo.meta)
                                    .foregroundStyle(Tk.text)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 10)
                            .frame(height: 28)
                            // Hit area rule: the whole row.
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .background(RoundedRectangle(cornerRadius: Rad.button, style: .continuous).fill(Tk.bg))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Sp.rowH)
    }
}
