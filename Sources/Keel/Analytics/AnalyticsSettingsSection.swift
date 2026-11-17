// AnalyticsSettingsSection.swift
// Layer: UI / Analytics. Settings > Advanced > Usage stats: the switch (off unless the user opted in), one plain line,
// and a "What's sent" row that opens the exact list of event names with one short line each. Pure rendering
// of AnalyticsViewModel. Drawn only in a build with a PostHog key. "What's sent" opens like every fold
// (DisclosureRow: the chevron turns, the list fades in).
import SwiftUI

struct AnalyticsSettingsSection: View {
    @ObservedObject var vm: AnalyticsViewModel

    var body: some View {
        if vm.available {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: "Usage stats")
                RowGroup {
                    SettingRow(title: vm.switchTitle, caption: vm.line) {
                        Switch(isOn: vm.isOn, label: vm.switchTitle, onChange: { vm.setOn($0) })
                    }
                    Hairline(inset: Sp.rowH)
                    DisclosureRow(title: vm.whatsSentTitle, expanded: vm.whatsSentExpanded,
                                  trailing: vm.whatsSentCount) { vm.toggleWhatsSent() }
                    if vm.whatsSentExpanded {
                        Hairline(inset: Sp.rowH)
                        sentList
                    }
                }
            }
        }
    }

    /// The intro, the "current run" note and one line per event: its name in the mono face, then what it means.
    private var sentList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(vm.whatsSentIntro)
                .font(Typo.meta)
                .foregroundStyle(Tk.text2)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            if let note = vm.heldNote {
                Text(note)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text2)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(vm.sentLines) { row in
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.name)
                        .font(Typo.mono)
                        .foregroundStyle(Tk.text)
                    Text(row.line)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text3)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Sp.rowH)
    }
}
