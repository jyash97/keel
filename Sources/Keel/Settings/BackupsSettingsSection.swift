// BackupsSettingsSection.swift
// Layer: UI / Settings. Settings > Backups: when the last backup was made, what a backup holds and how to restore by
// hand, then "Back up now" and "Show in Finder". The section heading names it, so the row has no second title (ux-4
// F12). No Restore button on purpose (see BackupsActions). Pure rendering of SettingsViewModel.
import SwiftUI

struct BackupsSettingsSection: View {
    @ObservedObject var vm: SettingsViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: vm.backupsSectionTitle)
            RowGroup {
                VStack(alignment: .leading, spacing: 10) {
                    Text(vm.backupsCaption)
                        .noteStyle(Tk.text2)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Button(vm.backUpNowTitle) { vm.backUpNow() }
                            .buttonStyle(KeelButtonStyle(kind: .secondary))
                            .disabled(vm.backupBusy)
                        Button(vm.showBackupsTitle) { vm.showBackupsInFinder() }
                            .buttonStyle(KeelButtonStyle(kind: .secondary))
                        Spacer(minLength: 0)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Sp.rowH)
            }
        }
    }
}
