// BackupsSettingsSection.swift
// Layer: UI / Settings. Settings > Backups: one row with when the last backup was made, what a backup holds and how
// to restore by hand, then "Back up now" and "Show in Finder". No Restore button on purpose (see BackupsActions).
// Pure rendering of SettingsViewModel.
import SwiftUI

struct BackupsSettingsSection: View {
    @ObservedObject var vm: SettingsViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: vm.backupsSectionTitle)
            RowGroup {
                SettingBlock(title: vm.backupsTitle, caption: vm.backupsCaption) {
                    HStack(spacing: 8) {
                        Button(vm.backUpNowTitle) { vm.backUpNow() }
                            .buttonStyle(KeelButtonStyle(kind: .secondary))
                            .disabled(vm.backupBusy)
                        Button(vm.showBackupsTitle) { vm.showBackupsInFinder() }
                            .buttonStyle(KeelButtonStyle(kind: .secondary))
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }
}
