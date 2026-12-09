// UpdatesSettingsSection.swift
// Layer: UI / Updates. Two small pieces of Settings, both pure rendering of UpdatesViewModel:
//   UpdateBanner      "Keel X is out" with Update now (Keel replaces itself and restarts, when this copy is
//                     Developer ID signed and installed) and Download (opens the browser); while Update now works,
//                     the buttons give way to "Downloading… 42%". It sits at the very top of Settings and draws
//                     nothing at all when no newer version was found.
//   UpdateCheckSection  the "Check for updates" switch and "Check now" (with what it found under it), inside
//                     Settings > Advanced. Not drawn in a build without an update address: it could never check
//                     there (ux-4 F6).
// The button is a KeelButtonStyle button (its press feedback is the only motion here).
import SwiftUI
import KeelCore

struct UpdateBanner: View {
    @ObservedObject var vm: UpdatesViewModel

    var body: some View {
        if let headline = vm.updateHeadline {
            RowGroup {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(headline)
                            .font(Typo.nameText)
                            .foregroundStyle(Tk.text)
                            .fixedSize(horizontal: false, vertical: true)
                        if let notes = vm.updateNotes {
                            Text(notes)
                                .font(Typo.metaText)
                                .foregroundStyle(Tk.text3)
                                .lineSpacing(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if let line = vm.installLine {
                            Text(line)
                                .font(Typo.captionText)
                                .foregroundStyle(vm.installLineIsProblem ? Tk.warnText : Tk.text3)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 4)
                                .accessibilityAddTraits(.updatesFrequently)
                        }
                    }
                    Spacer(minLength: 8)
                    if !vm.isInstalling {
                        VStack(alignment: .trailing, spacing: 6) {
                            if vm.canUpdateInPlace {
                                Button(UpdateInstallText.updateNow) { vm.installUpdate() }
                                    .buttonStyle(KeelButtonStyle(kind: .primary))
                                TextButton(title: UpdateInstallText.download, action: { vm.downloadUpdate() })
                            } else {
                                Button(UpdateInstallText.download) { vm.downloadUpdate() }
                                    .buttonStyle(KeelButtonStyle(kind: .secondary))
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Sp.rowH)
            }
        }
    }
}

struct UpdateCheckSection: View {
    @ObservedObject var vm: UpdatesViewModel

    var body: some View {
        if vm.showsCheckSection {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: "Updates")
                RowGroup {
                    SettingRow(title: "Check for updates", caption: vm.checkForUpdatesCaption) {
                        Switch(isOn: vm.checkForUpdatesOn, label: "Check for updates", onChange: { vm.setCheckForUpdates($0) })
                    }
                    SettingRow(title: vm.currentVersionCaption, caption: nil) {
                        Button(vm.isCheckingByHand ? "Checking…" : "Check now") { vm.checkNow() }
                            .buttonStyle(KeelButtonStyle(kind: .secondary))
                            .disabled(vm.isCheckingByHand)
                    }
                    if let status = vm.checkStatusLine, !vm.isCheckingByHand {
                        Text(status)
                            .font(Typo.captionText)
                            .foregroundStyle(vm.checkStatusIsProblem ? Tk.warnText : Tk.text3)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, Sp.rowH)
                            .padding(.bottom, Sp.rowH - 4)
                            .accessibilityAddTraits(.updatesFrequently)
                    }
                }
            }
        }
    }
}
