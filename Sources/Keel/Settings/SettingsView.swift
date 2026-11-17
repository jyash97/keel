// SettingsView.swift
// Layer: UI / Settings. Settings is five short sections, then one folded "Advanced":
//   top        "Keel X is out" with Download, only when an update exists (Updates/UpdatesSettingsSection.swift)
//   Accounts   one row per account that opens in place, the Add form, one switch for new terminals
//              (see Accounts/AccountsSettingsSection.swift)
//   Notifications   a list of switches
//   Limits     "Pause agents near a limit": Off / At 90% / Custom, and one plain status line; under it
//              "Pause agents when memory is tight": Off / When very tight / As soon as it gets tight
//   Mac        Open at login, "Let the Mac sleep below" (the Agent Awake battery floor), lid-closed mode
//   Appearance Theme and what the menu bar shows
//   Advanced   (closed to start with, and it stays as left) memory thresholds, terminal and Dock details, Codex
//              folders, update checks, usage stats (see Analytics/AnalyticsSettingsSection.swift), recent
//              limit resets, "Play introduction". (The scan folders, "Counts as old after" and the removal
//              mode are on the Cleanup tab.)
//   then Support Keel (only when the build has its links), the version, Keel's own memory use and Quit.
// Each section carries `.id(SettingsSection.x.scrollId)`: other screens open Settings at one of them with
// `AppModel.openSettings(section:)` (Settings/SettingsSection.swift), and the panel scrolls there once.
// Pure rendering from SettingsViewModel and AccountsViewModel. Plain words on the main screen: file names,
// commands and variable names appear only under a "Details" disclosure or inside Advanced. Headings over
// raised row groups, quiet captions, no hairlines unless two rows need telling apart.
import SwiftUI

struct SettingsView: View {
    @ObservedObject var vm: SettingsViewModel
    @ObservedObject var accounts: AccountsViewModel
    @ObservedObject var updates: UpdatesViewModel
    @ObservedObject var analytics: AnalyticsViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: Sp.section) {
            titleRow
            if let error = vm.errorText { errorNote(error) }
            if let note = vm.migrationNote { quietNote(note) }
            // The update line stays at the top: it is where the "Keel is out" notification leads.
            UpdateBanner(vm: updates)
            AccountsSettingsSection(vm: accounts)
                .id(SettingsSection.accounts.scrollId)
            notificationsSection
                .id(SettingsSection.notifications.scrollId)
            limitsSection
                .id(SettingsSection.limits.scrollId)
            macSection
                .id(SettingsSection.mac.scrollId)
            // Grouped only to stay within the ten children a ViewBuilder block takes.
            Group {
                appearanceSection
                    .id(SettingsSection.appearance.scrollId)
                advancedSection
                supportSection
                footerSection
            }
        }
    }

    // MARK: - Title and notes

    private var titleRow: some View {
        HStack {
            Text("Settings")
                .font(Typo.title)
                .foregroundStyle(Tk.text)
            Spacer()
            Button("Done") { vm.close() }
                .buttonStyle(KeelButtonStyle(kind: .secondary))
        }
    }

    private func errorNote(_ text: String) -> some View {
        Text(text)
            .font(Typo.meta)
            .foregroundStyle(Tk.critText)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(Sp.rowH)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Rad.group, style: .continuous).fill(Tk.critSoft))
    }

    /// A neutral note (not an error): what the Tend -> Keel folder migration did or could not do.
    private func quietNote(_ text: String) -> some View {
        Text(text)
            .font(Typo.meta)
            .foregroundStyle(Tk.text2)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(Sp.rowH)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Rad.group, style: .continuous).fill(Tk.raise))
    }

    private func footnote(_ text: String) -> some View {
        Text(text)
            .font(Typo.meta)
            .foregroundStyle(Tk.text3)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, Sp.heading)
    }

    // MARK: - Notifications

    /// One list of switches and the memory alert choice. "An agent needs me" always notifies (there is no switch for
    /// it in the config), so a quiet line says so.
    private var notificationsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "Notifications")
            RowGroup {
                SettingRow(title: "An agent finishes",
                           caption: "When Claude Code or Codex ends a turn and waits for you.") {
                    Switch(isOn: vm.notifyFinishedOn, label: "An agent finishes", onChange: { vm.setNotifyFinished($0) })
                }
                Hairline(inset: Sp.rowH)
                SettingRow(title: "Usage limits reset early",
                           caption: "When Codex or Claude usage falls back before its window was due.") {
                    Switch(isOn: vm.notifyLimitResetOn, label: "Usage limits reset early", onChange: { vm.setNotifyLimitReset($0) })
                }
                if vm.notifyLimitResetOn {
                    Hairline(inset: Sp.rowH)
                    SettingRow(title: "Scheduled resets too",
                               caption: "A reset at the time the window was due.") {
                        Switch(isOn: vm.notifyScheduledResetOn, label: "Scheduled resets too", onChange: { vm.setNotifyScheduledReset($0) })
                    }
                }
                Hairline(inset: Sp.rowH)
                SettingRow(title: "Something stays quiet for a while",
                           caption: "When quiet processes or idle agent sessions hold a lot of memory.") {
                    Switch(isOn: vm.notifyIdleOn, label: "Something stays quiet for a while", onChange: { vm.setNotifyIdle($0) })
                }
                Hairline(inset: Sp.rowH)
                SettingRow(title: vm.answerPromptsTitle, caption: vm.answerPromptsCaption) {
                    Switch(isOn: vm.answerPromptsOn, label: vm.answerPromptsTitle, onChange: { vm.setAnswerPrompts($0) })
                        .disabled(vm.answerPromptsBusy)
                }
                Hairline(inset: Sp.rowH)
                SettingBlock(title: "Memory alert", caption: "Tell me when memory gets tight.") {
                    SegmentedChoice(choices: vm.warnChoices, style: .inset, fullWidth: true, label: "Memory alert",
                                    onSelect: { vm.chooseWarn($0) })
                }
            }
            ForEach(vm.answerPromptsHints) { hint in
                hintRow(hint)
                    .padding(.top, Sp.heading)
            }
            if vm.answerPromptsOn {
                DetailsDisclosure {
                    Text(vm.answerPromptsDetail)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text3)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.top, 2)
            }
            if let note = vm.notificationsOffNote {
                Text(note)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text2)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Sp.heading)
            }
            footnote(vm.alwaysNotifiesNote)
        }
    }

    // MARK: - Limits

    /// "Pause agents near a limit": Off, At 90% or Custom. Turning it on asks first (a one-sentence card
    /// with the files under "Details"). Custom shows the 5-hour and weekly pickers and the two budgets.
    private var limitsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "Limits")
            RowGroup {
                SettingBlock(title: "Pause agents near a limit", caption: vm.sessionLimitsCaption) {
                    SegmentedChoice(choices: vm.limitsModeChoices, style: .inset, fullWidth: true,
                                    onSelect: { vm.chooseLimitsMode($0) })
                        .disabled(vm.sessionLimitsBusy)
                }
                if vm.showsLimitsStatus {
                    Hairline(inset: Sp.rowH)
                    limitsStatusBlock
                }
                if vm.showsCustomLimits {
                    Hairline(inset: Sp.rowH)
                    SettingBlock(title: "5-hour limit", caption: "Pause when your 5-hour usage reaches this.") {
                        SegmentedChoice(choices: vm.fiveHourChoices, style: .inset, fullWidth: true,
                                        onSelect: { vm.chooseFiveHourLimit($0) })
                    }
                    Hairline(inset: Sp.rowH)
                    SettingBlock(title: "Weekly limit", caption: "Pause when your weekly usage reaches this.") {
                        SegmentedChoice(choices: vm.weeklyChoices, style: .inset, fullWidth: true,
                                        onSelect: { vm.chooseWeeklyLimit($0) })
                    }
                    Hairline(inset: Sp.rowH)
                    SettingBlock(title: "Claude Code, per conversation",
                                 caption: "Pause one conversation when its estimated cost reaches this.") {
                        SegmentedChoice(choices: vm.claudeBudgetChoices, style: .inset, fullWidth: true,
                                        onSelect: { vm.chooseClaudeBudget($0) })
                    }
                    Hairline(inset: Sp.rowH)
                    SettingBlock(title: "Codex, per conversation",
                                 caption: "Pause one conversation when it has used this many tokens.") {
                        SegmentedChoice(choices: vm.codexBudgetChoices, style: .inset, fullWidth: true,
                                        onSelect: { vm.chooseCodexBudget($0) })
                    }
                }
            }
            footnote(vm.sessionLimitsFootnote)
            memoryPauseGroup
        }
    }

    /// "Pause agents when memory is tight": Off / When very tight / As soon as it gets tight, right under the limits
    /// choice. Choosing a level the first time asks first (the same card as Pause agents near a limit). The scope,
    /// the limit of the pause and what freezing means are one tap away under Details.
    private var memoryPauseGroup: some View {
        VStack(alignment: .leading, spacing: 0) {
            RowGroup {
                SettingBlock(title: vm.memoryPauseTitle, caption: vm.memoryPauseCaption) {
                    SegmentedChoice(choices: vm.memoryPauseChoices, style: .inset, fullWidth: true,
                                    label: vm.memoryPauseTitle, onSelect: { vm.chooseMemoryPause($0) })
                        .disabled(vm.sessionLimitsBusy)
                }
                if vm.freezeCommandsVisible {
                    Hairline(inset: Sp.rowH)
                    SettingRow(title: vm.freezeCommandsTitle, caption: vm.freezeCommandsCaption) {
                        Switch(isOn: vm.freezeCommandsOn, label: vm.freezeCommandsTitle, onChange: { vm.setFreezeCommands($0) })
                    }
                }
            }
            ForEach(vm.memoryPauseHints) { hint in
                hintRow(hint)
                    .padding(.top, Sp.heading)
            }
            DetailsDisclosure {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(vm.memoryPauseDetails.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(Typo.meta)
                            .foregroundStyle(Tk.text3)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, 2)
        }
        .padding(.top, Sp.section)
    }

    /// A quiet hint with, when it names Show limits and status, a "Turn on" text button (the confirm card of the
    /// account row's switch opens).
    private func hintRow(_ hint: SettingsHintModel) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(hint.text)
                .font(Typo.meta)
                .foregroundStyle(Tk.text2)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            if hint.offersTurnOn {
                TextButton(title: vm.turnOnLabel, action: { vm.turnOnLimitsAndStatus(dir: hint.turnOnDir) })
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// One plain status line ("On for 2 accounts"), what to do if something needs the user, and Details
    /// with the old per-folder guard list.
    private var limitsStatusBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(vm.limitsStatusLine)
                .font(Typo.body)
                .foregroundStyle(Tk.text)
            ForEach(vm.limitsHints) { hint in
                hintRow(hint)
            }
            DetailsDisclosure {
                guardDetails
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Sp.rowH)
    }

    /// Every Claude Code profile and Codex folder, its folder and what the guard is doing there.
    private var guardDetails: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(vm.guardRows) { row in
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.name + " \u{00B7} " + row.path)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text2)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(row.status)
                        .font(Typo.meta)
                        .foregroundStyle(row.isOn ? Tk.text2 : Tk.text3)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Text(vm.guardSkipLine)
                .font(Typo.meta)
                .foregroundStyle(Tk.text3)
                .fixedSize(horizontal: false, vertical: true)
            Text(vm.sessionLimitsDetail)
                .font(Typo.meta)
                .foregroundStyle(Tk.text3)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Mac

    /// Open at login (with the notes that matter), the Agent Awake battery floor and lid-closed mode.
    private var macSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "Mac")
            RowGroup {
                SettingRow(title: "Open at login", caption: vm.loginItemCaption) {
                    Switch(isOn: vm.loginItemOn, label: "Open at login", onChange: { vm.setLoginItem($0) })
                }
                if let detail = vm.loginItemDetail {
                    DetailsDisclosure {
                        Text(detail)
                            .font(Typo.meta)
                            .foregroundStyle(Tk.text3)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, Sp.rowH)
                    .padding(.bottom, Sp.rowH)
                }
                if vm.loginItemNeedsApproval {
                    Hairline(inset: Sp.rowH)
                    SettingBlock(title: vm.loginItemApprovalLine, caption: nil) {
                        Button("Open Login Items") { vm.openLoginItemsSettings() }
                            .buttonStyle(KeelButtonStyle(kind: .secondary))
                    }
                }
                if let note = vm.loginItemPlaceNote {
                    Hairline(inset: Sp.rowH)
                    SettingBlock(title: "Keel is not in Applications", caption: note) {
                        HStack(spacing: 8) {
                            Button("Show in Finder") { vm.showAppInFinder() }
                                .buttonStyle(KeelButtonStyle(kind: .secondary))
                            Button("Open Applications") { vm.openApplicationsFolder() }
                                .buttonStyle(KeelButtonStyle(kind: .secondary))
                            Spacer(minLength: 0)
                        }
                    }
                }
                Hairline(inset: Sp.rowH)
                SettingRow(title: "Let the Mac sleep below",
                           caption: "Agent Awake lets your Mac sleep at or below this battery level. A lid-closed run keeps the level it started with.") {
                    StepperControl(valueText: vm.batteryFloorText,
                                   canDecrease: vm.canDecreaseBatteryFloor, canIncrease: vm.canIncreaseBatteryFloor,
                                   onDecrease: { vm.stepBatteryFloor(-1) },
                                   onIncrease: { vm.stepBatteryFloor(1) })
                }
                if vm.showsLidMode { lidRows }
            }
            if vm.showsLidMode {
                footnote("Closing the lid puts a MacBook to sleep unless lid-closed mode is running, or it has power, an external display and a keyboard or mouse attached.")
                DetailsDisclosure {
                    Text(vm.lidUndoByHand)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text3)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 2)
            }
        }
    }

    /// Lid-closed mode: off by default. Turning it on the first time shows a warning card; Keel then
    /// asks for the admin password when a run starts, and a watchdog always turns normal sleep back on.
    /// The longest run and the state line show while it is on; the restore button while a run is active.
    @ViewBuilder
    private var lidRows: some View {
        Hairline(inset: Sp.rowH)
        SettingRow(title: "Keep running with the lid closed",
                   caption: "Asks for your password when a run starts. Works with Agent Awake. Use it on a desk with airflow, never in a bag.") {
            Switch(isOn: vm.lidModeOn, label: "Keep running with the lid closed", onChange: { vm.setLidMode($0) })
        }
        if vm.lidModeOn {
            Hairline(inset: Sp.rowH)
            SettingRow(title: "Longest run", caption: "Normal sleep comes back after this long.") {
                StepperControl(valueText: vm.lidHoursText,
                               canDecrease: vm.canDecreaseLidHours, canIncrease: vm.canIncreaseLidHours,
                               onDecrease: { vm.stepLidHours(-1) },
                               onIncrease: { vm.stepLidHours(1) })
            }
            Hairline(inset: Sp.rowH)
            HStack(spacing: 12) {
                Text(vm.lidStateLine)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text2)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if vm.lidCanRestoreNow {
                    Button("Restore normal sleep now") { vm.restoreSleepNow() }
                        .buttonStyle(KeelButtonStyle(kind: .secondary))
                }
            }
            .padding(Sp.rowH)
        }
        // The lid check: the last result (also while the setting is off) and how to test it.
        if vm.lidModeOn || vm.lidCheckLine != nil {
            Hairline(inset: Sp.rowH)
            VStack(alignment: .leading, spacing: 4) {
                if let line = vm.lidCheckLine {
                    Text(line)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text2)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if vm.lidModeOn {
                    Text(vm.lidCheckHint)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text3)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Sp.rowH)
        }
    }

    // MARK: - Appearance

    /// Match system (default), Light or Dark, and what the menu bar shows. Both take effect at once.
    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "Appearance")
            RowGroup {
                SettingBlock(title: "Theme", caption: "Applies right away. The menu bar icon always follows the menu bar.") {
                    SegmentedChoice(choices: vm.appearanceChoices, style: .inset, fullWidth: true,
                                    onSelect: { vm.chooseAppearance($0) })
                }
                Hairline(inset: Sp.rowH)
                SettingBlock(title: "Menu bar shows", caption: "Memory draws three blocks that fill as memory is used.") {
                    SegmentedChoice(choices: vm.menuBarChoices, style: .inset, fullWidth: true,
                                    onSelect: { vm.chooseMenuBar($0) })
                }
            }
        }
    }

    // MARK: - Advanced

    /// One disclosure at the bottom, closed to start with. Everything that most people never need lives
    /// inside: no setting is gone, it is only folded.
    private var advancedSection: some View {
        VStack(alignment: .leading, spacing: Sp.section) {
            RowGroup {
                DisclosureRow(title: "Advanced", expanded: vm.advancedOpen) { vm.toggleAdvanced() }
            }
            .id(SettingsSection.advanced.scrollId)
            if vm.advancedOpen {
                memorySection
                AccountsAdvancedSection(vm: accounts)
                    .id(SettingsSection.advancedAccounts.scrollId)
                UpdateCheckSection(vm: updates)
                resetsSection
                AnalyticsSettingsSection(vm: analytics)
                introSection
            }
        }
    }

    /// The fast-growth alert and how long something must stay quiet before Keel offers to stop it. (The memory
    /// alert level is under Notifications; the old-worktree age and the removal mode are on the Cleanup tab.)
    private var memorySection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "Memory")
            RowGroup {
                SettingRow(title: "Fast-growth alert", caption: vm.leakAlertCaption) {
                    StepperControl(valueText: vm.leakThresholdText,
                                   canDecrease: vm.canDecreaseLeakThreshold, canIncrease: vm.canIncreaseLeakThreshold,
                                   onDecrease: { vm.stepLeakThreshold(-1) },
                                   onIncrease: { vm.stepLeakThreshold(1) })
                }
                Hairline(inset: Sp.rowH)
                SettingBlock(title: "Offer to stop after quiet for",
                             caption: "How long something an agent left running stays quiet before Keel offers to stop it.") {
                    SegmentedChoice(choices: vm.idleChoices, style: .inset, fullWidth: true,
                                    label: "Offer to stop after quiet for", onSelect: { vm.chooseIdle($0) })
                }
            }
        }
    }

    /// The last five usage-limit resets Keel noticed, and Clear. Detection runs whatever the notification
    /// switches say; they only decide what is announced.
    private var resetsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "Usage limit resets")
            RowGroup {
                recentResetsBlock
            }
            footnote(vm.resetFootnote)
        }
    }

    /// "Recent resets" with a Clear button, then up to five lines (or one quiet line when there are none).
    private var recentResetsBlock: some View {
        let rows = vm.recentResetRows
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Recent resets")
                    .font(Typo.body)
                    .foregroundStyle(Tk.text)
                Spacer(minLength: 8)
                if !rows.isEmpty {
                    Button("Clear") { vm.clearResets() }
                        .buttonStyle(KeelButtonStyle(kind: .ghost))
                }
            }
            if rows.isEmpty {
                Text("None noticed yet")
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text3)
            } else {
                ForEach(rows) { row in
                    Text(row.text)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text2)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Sp.rowH)
    }

    private var introSection: some View {
        RowGroup {
            SettingRow(title: "Show the introduction again", caption: nil) {
                Button("Play introduction") { vm.showIntroduction() }
                    .buttonStyle(KeelButtonStyle(kind: .secondary))
            }
        }
    }

    // MARK: - Support, version and Quit

    /// Keel is free; two quiet links for people who want to say thanks. Not drawn when the build has
    /// neither address, and each button is drawn only when its own address is there.
    @ViewBuilder
    private var supportSection: some View {
        if vm.showsSupport {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: "Support Keel")
                RowGroup {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(vm.supportLine)
                            .font(Typo.meta)
                            .foregroundStyle(Tk.text2)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 8) {
                            if vm.showsSponsorButton {
                                Button(vm.sponsorTitle) { vm.openSponsor() }
                                    .buttonStyle(KeelButtonStyle(kind: .secondary))
                            }
                            if vm.showsCoffeeButton {
                                Button(vm.coffeeTitle) { vm.openCoffee() }
                                    .buttonStyle(KeelButtonStyle(kind: .secondary))
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Sp.rowH)
                }
            }
        }
    }

    private var footerSection: some View {
        RowGroup {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(vm.versionText)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text3)
                    // Keel's own memory and disk use (it used to be a strip under every tab).
                    Text(vm.selfUsageLine)
                        .font(Typo.caption)
                        .foregroundStyle(Tk.text3)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(vm.selfUsageDetail)
                }
                Spacer()
                Button("Quit Keel") { vm.quit() }
                    .buttonStyle(KeelButtonStyle(kind: .secondary))
            }
            .padding(Sp.rowH)
        }
    }
}
