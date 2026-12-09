// SettingsView.swift
// Layer: UI / Settings. Settings by subject (owner's decision 6), then one folded "Advanced":
//   top          only things to act on: a problem no click caused (with Dismiss), the Tend migration note, "Keel X is
//                out" with Download, "Notifications are off for Keel" with its fix, and the one Codex step
//   Accounts     one row per account that opens in place, the Add form, the switch for new terminals (with two
//                accounts) (see Accounts/AccountsSettingsSection.swift)
//   Agents       "An agent needs you" (always, with Send test and an honest line), "An agent finishes", "A subagent may
//                be stuck" (with "Counts as stuck after", always shown), "Answer permission prompts in Keel"; then the
//                notifications that can wait: "Other notifications" and "Quiet hours" (with From and Until while on)
//   Usage limits "Pause agents at" Don't pause | At 90% | Different (the 5-hour and weekly pickers right under it for
//                Different), "Budget per session" while pausing, "At 100%, pause instead of using paid credits", what
//                is watched; then "Tell me when": paid credits, tokens fast (with "Fast use without plan limits" for an
//                API-key or cloud account), a usage limit resets early (with "Scheduled resets too" and the recent resets)
//   Memory       "Tell me when memory is" and "Pause agents when memory is" (the same three words; "Also freeze running
//                commands" while pausing), "Stop chats editors left behind"; then "Something left running holds memory",
//                "Counts as left running after" and "Something grows fast" (with "Counts as fast growth at" while on)
//   Mac          Open at login (off and unusable where it cannot work, with "Move to Applications"), and on a MacBook
//                the Agent Awake battery floor and lid-closed mode
//   Appearance   Theme, Menu bar shows, (two or more accounts in AI limits mode) Colour account badges
//   Backups      last backup, Back up now, Show in Finder (see Settings/BackupsSettingsSection.swift)
//   Advanced     (closed to start with, and it stays as left) terminals, Dock and Codex folders, update checks (only
//                with an update address), usage stats, "Run setup again"
//   then Support Keel, the version with Keel's own memory use, and Quit.
// Every number sits under its switch and shows only while the switch is on; a row that cannot apply on this Mac is
// left out; an error is drawn in red right under the control that caused it (SettingsViewModel.error(at:)).
// Each section carries `.id(SettingsSection.x.scrollId)`: other screens open Settings at one of them with
// `AppModel.openSettings(section:)` (Settings/SettingsSection.swift), and the panel scrolls there once.
// Pure rendering from SettingsViewModel and AccountsViewModel. Plain words on the main screen: file names,
// commands and variable names appear only under a named disclosure or inside Advanced.
import SwiftUI
import KeelCore

struct SettingsView: View {
    @ObservedObject var vm: SettingsViewModel
    @ObservedObject var accounts: AccountsViewModel
    @ObservedObject var updates: UpdatesViewModel
    @ObservedObject var analytics: AnalyticsViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: Sp.section) {
            titleRow
            topNotes
            accountsSection
                .id(SettingsSection.accounts.scrollId)
            agentsSection
                .id(SettingsSection.agents.scrollId)
            usageSection
                .id(SettingsSection.usage.scrollId)
            memorySection
                .id(SettingsSection.memory.scrollId)
            macSection
                .id(SettingsSection.mac.scrollId)
            // Grouped only to stay within the ten children a ViewBuilder block takes.
            Group {
                appearanceSection
                    .id(SettingsSection.appearance.scrollId)
                BackupsSettingsSection(vm: vm)
                advancedSection
                supportSection
                footerSection
            }
        }
        // Read again each time Settings shows: the person may have changed notifications in System Settings meanwhile.
        .onAppear { vm.settingsAppeared() }
        // An error that belonged to a control is not kept for next time.
        .onDisappear { vm.settingsDisappeared() }
    }

    // MARK: - Title and the top

    private var titleRow: some View {
        HStack(spacing: Sp.rowH) {
            Text("Settings")
                .font(Typo.title)
                .foregroundStyle(Tk.text)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Sp.buttonGap)
            Button("Done") { vm.close() }
                .buttonStyle(KeelButtonStyle(kind: .secondary))
        }
    }

    /// Only what asks for an action. Each draws nothing while there is nothing to say.
    @ViewBuilder
    private var topNotes: some View {
        if let error = vm.topErrorText { topError(error) }
        if let note = vm.migrationNote { quietNote(note) }
        // The update line stays at the top: it is where the "Keel is out" notification leads.
        UpdateBanner(vm: updates)
        if let title = vm.notificationBannerTitle { notificationBanner(title) }
        if let hint = vm.codexTrustHint { quietNote(hint) }
    }

    /// A problem no click in Settings caused (Keel could not read its settings file at launch), with Dismiss.
    private func topError(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Sp.buttonGap) {
            Text(text)
                .font(Typo.meta)
                .foregroundStyle(Tk.critText)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            TextButton(title: "Dismiss", action: { vm.dismissTopError() })
        }
        .padding(Sp.rowH)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Rad.group, style: .continuous).fill(Tk.critSoft))
    }

    /// A neutral note (not an error): what the Tend -> Keel folder migration did, or the one Codex step.
    private func quietNote(_ text: String) -> some View {
        Text(text)
            .noteStyle(Tk.text2)
            .padding(Sp.rowH)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Rad.group, style: .continuous).fill(Tk.raise))
    }

    /// "Notifications are off for Keel" (or not asked yet) with Open System Settings / Allow. Not drawn while all is well.
    private func notificationBanner(_ title: String) -> some View {
        RowGroup {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: Sp.lineGap) {
                    Text(title)
                        .font(Typo.name)
                        .foregroundStyle(Tk.text)
                        .fixedSize(horizontal: false, vertical: true)
                    if let caption = vm.notificationBannerCaption {
                        Text(caption).noteStyle()
                    }
                }
                Spacer(minLength: 8)
                if let action = vm.notificationBannerActionTitle {
                    Button(action) { vm.notificationBannerAction() }
                        .buttonStyle(KeelButtonStyle(kind: .secondary))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Sp.rowH)
        }
    }

    // MARK: - Shared pieces

    /// The red line under the control that caused it.
    private func controlError(_ text: String) -> some View {
        Text(text)
            .font(Typo.meta)
            .foregroundStyle(Tk.critText)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func footnote(_ text: String) -> some View {
        Text(text)
            .noteStyle()
            .padding(.top, Sp.heading)
    }

    /// A quiet heading for the second group of a section ("Tell me when").
    private func subHeading(_ text: String) -> some View {
        Text(text)
            .font(Typo.label)
            .foregroundStyle(Tk.text2)
            .accessibilityAddTraits(.isHeader)
            .padding(.top, Sp.section - 4)
            .padding(.bottom, Sp.heading)
    }

    /// A quiet hint with, when it names Show limits and status, a "Turn on" text button (the confirm card of the
    /// account row's switch opens).
    private func hintRow(_ hint: SettingsHintModel) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(hint.text)
                .noteStyle(Tk.text2)
            if hint.offersTurnOn {
                TextButton(title: vm.turnOnLabel, action: { vm.turnOnLimitsAndStatus(dir: hint.turnOnDir) })
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A title, caption and segmented choice without the row padding (for the pickers under a choice).
    private func compactChoice(title: String, caption: String?, choices: [ChoiceModel],
                               onSelect: @escaping (String) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: Sp.lineGap) {
                Text(title)
                    .font(Typo.body)
                    .foregroundStyle(Tk.text)
                if let caption = caption {
                    Text(caption).noteStyle()
                }
            }
            SegmentedChoice(choices: choices, style: .inset, fullWidth: true, label: title, onSelect: onSelect)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Accounts

    /// Settings > Accounts (the Accounts folder draws it). A click anywhere in it marks it as the place for an error
    /// that follows (its actions go through AccountsViewModel, not through this screen's view model).
    private var accountsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            AccountsSettingsSection(vm: accounts)
                .simultaneousGesture(TapGesture().onEnded { vm.noteUsed(.accounts) })
            if let error = vm.error(at: .accounts) {
                controlError(error)
                    .padding(.top, Sp.heading)
            }
        }
    }

    // MARK: - Agents

    private var agentsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: SettingsSection.agents.title)
            RowGroup {
                needsYouRow
                Hairline(inset: Sp.rowH)
                SettingRow(title: "An agent finishes",
                           caption: "When Claude Code or Codex ends a turn and waits for you.") {
                    Switch(isOn: vm.notifyFinishedOn, label: "An agent finishes", onChange: { vm.setNotifyFinished($0) })
                }
                Hairline(inset: Sp.rowH)
                SettingRow(title: vm.notifyStuckTitle, caption: vm.notifyStuckCaption) {
                    Switch(isOn: vm.notifyStuckOn, label: vm.notifyStuckTitle, onChange: { vm.setNotifyStuck($0) })
                }
                // Always shown, like "Counts as left running after": the Now tab's stuck line uses it too, with the
                // notification on or off.
                compactChoice(title: vm.stuckThresholdTitle, caption: vm.stuckThresholdCaption,
                              choices: vm.stuckChoices, onSelect: { vm.chooseStuck($0) })
                    .settingInset()
                Hairline(inset: Sp.rowH)
                SettingRow(title: vm.answerPromptsTitle, caption: vm.answerPromptsCaption) {
                    Switch(isOn: vm.answerPromptsOn, label: vm.answerPromptsTitle, onChange: { vm.setAnswerPrompts($0) })
                        .disabled(vm.answerPromptsBusy)
                }
                answerPromptsExtras
            }
            subHeading("Notifications that can wait")
            RowGroup {
                SettingRow(title: vm.laterTitle, caption: vm.laterCaption) {
                    Switch(isOn: vm.laterOn, label: vm.laterTitle, onChange: { vm.setLater($0) })
                }
                // Quiet hours only hold the notifications that can wait: with those off there is nothing to hold.
                if vm.laterOn {
                    Hairline(inset: Sp.rowH)
                    quietHoursRows
                }
            }
        }
    }

    /// "An agent needs you": no switch (it always notifies, right away with a sound), the test next to it, and the
    /// honest line under it, with "Turn on" when an account is not watched.
    private var needsYouRow: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingRow(title: vm.needsYouTitle, caption: vm.needsYouCaption) {
                Button("Send test") { vm.sendTestNotification() }
                    .buttonStyle(KeelButtonStyle(kind: .secondary))
                    .disabled(vm.testNotificationBusy)
                    .accessibilityLabel(vm.testNotificationTitle)
            }
            if let dir = vm.needsYouTurnOnDir {
                HStack(spacing: 0) {
                    TextButton(title: vm.turnOnLabel, action: { vm.turnOnLimitsAndStatus(dir: dir) })
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, Sp.rowH)
                .padding(.bottom, Sp.rowH - 4)
            }
        }
    }

    /// Under "Answer permission prompts in Keel": its error, "Turn on" when no agent can be reached, and what it does.
    @ViewBuilder
    private var answerPromptsExtras: some View {
        if let error = vm.error(at: .answerPrompts) {
            controlError(error).settingInset()
        }
        ForEach(vm.answerPromptsHints) { hint in
            hintRow(hint).settingInset()
        }
        if vm.answerPromptsOn {
            DetailsDisclosure(title: "About permission prompts") {
                Text(vm.answerPromptsDetail)
                    .noteStyle()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .settingInset()
        }
    }

    /// Quiet hours: the switch with the line that says what it holds, then From and Until while it is on.
    @ViewBuilder
    private var quietHoursRows: some View {
        SettingRow(title: vm.quietTitle,
                   caption: vm.quietOn ? vm.quietLine : "Notifications that can wait come at any hour.") {
            Switch(isOn: vm.quietOn, label: vm.quietTitle, onChange: { vm.setQuiet($0) })
        }
        if vm.quietOn {
            Hairline(inset: Sp.rowH)
            SettingRow(title: SettingsText.quietFromLabel, caption: nil) {
                StepperControl(label: "Quiet hours from", valueText: vm.quietFromText,
                               canDecrease: true, canIncrease: true,
                               onDecrease: { vm.stepQuietFrom(-1) }, onIncrease: { vm.stepQuietFrom(1) })
            }
            Hairline(inset: Sp.rowH)
            SettingRow(title: SettingsText.quietUntilLabel, caption: nil) {
                StepperControl(label: "Quiet hours until", valueText: vm.quietUntilText,
                               canDecrease: true, canIncrease: true,
                               onDecrease: { vm.stepQuietUntil(-1) }, onIncrease: { vm.stepQuietUntil(1) })
            }
        }
        if let held = vm.heldLine {
            Text(held)
                .noteStyle(Tk.text2)
                .settingInset()
        }
    }

    // MARK: - Usage limits

    private var usageSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: SettingsSection.usage.title)
            RowGroup {
                SettingBlock(title: vm.pauseAtTitle, caption: vm.pauseCaption) {
                    SegmentedChoice(choices: vm.limitsModeChoices, style: .inset, fullWidth: true,
                                    label: vm.pauseAtTitle, onSelect: { vm.chooseLimitsMode($0) })
                        .disabled(vm.sessionLimitsBusy)
                }
                if vm.showsLevelPickers {
                    levelPickers.settingInset()
                }
                if let error = vm.error(at: .pauseAt) {
                    controlError(error).settingInset()
                }
                if vm.showsBudgets {
                    Hairline(inset: Sp.rowH)
                    budgetBlock
                }
                Hairline(inset: Sp.rowH)
                SettingRow(title: vm.creditsTitle, caption: vm.creditsCaption) {
                    Switch(isOn: vm.pauseBeforeCreditsOn, label: vm.creditsTitle,
                           onChange: { vm.setPauseBeforeCredits($0) })
                        .disabled(vm.sessionLimitsBusy)
                }
                if let error = vm.error(at: .credits) {
                    controlError(error).settingInset()
                }
                if vm.showsLimitsStatus {
                    Hairline(inset: Sp.rowH)
                    watchBlock
                }
            }
            if vm.showsLimitsStatus {
                DetailsDisclosure(title: "How pausing works") {
                    pauseDetails
                }
                .padding(.top, 2)
            }
            subHeading("Tell me when")
            RowGroup {
                SettingRow(title: vm.notifyCreditsTitle, caption: vm.notifyCreditsCaption) {
                    Switch(isOn: vm.notifyCreditsOn, label: vm.notifyCreditsTitle, onChange: { vm.setNotifyCredits($0) })
                }
                Hairline(inset: Sp.rowH)
                SettingRow(title: vm.notifyBurnTitle, caption: vm.notifyBurnCaption) {
                    Switch(isOn: vm.notifyBurnOn, label: vm.notifyBurnTitle, onChange: { vm.setNotifyBurn($0) })
                }
                if vm.showsBurnFallback {
                    SettingBlock(title: vm.burnFallbackTitle, caption: vm.burnFallbackCaption) {
                        burnFallbackSteppers
                    }
                }
                Hairline(inset: Sp.rowH)
                SettingRow(title: "A usage limit resets early",
                           caption: "When Codex or Claude usage falls back before its window was due.") {
                    Switch(isOn: vm.notifyLimitResetOn, label: "A usage limit resets early",
                           onChange: { vm.setNotifyLimitReset($0) })
                }
                if vm.notifyLimitResetOn {
                    resetRows
                }
            }
            if vm.notifyLimitResetOn {
                footnote(vm.resetFootnote)
            }
        }
    }

    /// The 5-hour and weekly pickers (Different only), right under the choice.
    private var levelPickers: some View {
        VStack(alignment: .leading, spacing: 16) {
            compactChoice(title: "5-hour limit", caption: "Pause when your 5-hour usage reaches this.",
                          choices: vm.fiveHourChoices, onSelect: { vm.chooseFiveHourLimit($0) })
            compactChoice(title: "Weekly limit", caption: "Pause when your weekly usage reaches this.",
                          choices: vm.weeklyChoices, onSelect: { vm.chooseWeeklyLimit($0) })
        }
        .disabled(vm.sessionLimitsBusy)
    }

    /// "Budget per session": Claude Code always, Codex only when Codex is on this Mac.
    private var budgetBlock: some View {
        SettingBlock(title: vm.budgetTitle, caption: vm.budgetCaption) {
            VStack(alignment: .leading, spacing: 10) {
                if vm.showsCodexBudget {
                    Text("Claude Code")
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text2)
                }
                SegmentedChoice(choices: vm.claudeBudgetChoices, style: .inset, fullWidth: true,
                                label: "Claude Code budget per session", onSelect: { vm.chooseClaudeBudget($0) })
                if vm.showsCodexBudget {
                    Text("Codex")
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text2)
                    SegmentedChoice(choices: vm.codexBudgetChoices, style: .inset, fullWidth: true,
                                    label: "Codex budget per session", onSelect: { vm.chooseCodexBudget($0) })
                }
            }
            .disabled(vm.sessionLimitsBusy)
        }
    }

    /// What is watched, in plain words, and "Turn on" for an account that is not.
    private var watchBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(vm.watchLine)
                .noteStyle(Tk.text2)
            ForEach(vm.limitsHints) { hint in
                hintRow(hint)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Sp.rowH)
    }

    /// Everything technical about the pause: each folder and what the check does there, how to skip it once, and
    /// what happens without Keel.
    private var pauseDetails: some View {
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
            Text(vm.sessionLimitsFootnote)
                .noteStyle()
            Text(vm.sessionLimitsDetail)
                .noteStyle()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "Claude Code [- $15 an hour +]" and "Codex [- 1M tokens an hour +]".
    private var burnFallbackSteppers: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Text("Claude Code")
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text2)
                Spacer(minLength: 8)
                StepperControl(label: "Claude Code, fast above", valueText: vm.burnDollarsText,
                               canDecrease: vm.canDecreaseBurnDollars, canIncrease: vm.canIncreaseBurnDollars,
                               onDecrease: { vm.stepBurnDollars(-1) },
                               onIncrease: { vm.stepBurnDollars(1) })
            }
            if vm.showsCodexBurnFallback {
                HStack(spacing: 12) {
                    Text("Codex")
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text2)
                    Spacer(minLength: 8)
                    StepperControl(label: "Codex, fast above", valueText: vm.burnTokensText,
                                   canDecrease: vm.canDecreaseBurnTokens, canIncrease: vm.canIncreaseBurnTokens,
                                   onDecrease: { vm.stepBurnTokens(-1) },
                                   onIncrease: { vm.stepBurnTokens(1) })
                }
            }
        }
    }

    /// While "A usage limit resets early" is on: "Scheduled resets too" and the last resets Keel noticed.
    @ViewBuilder
    private var resetRows: some View {
        Hairline(inset: Sp.rowH)
        SettingRow(title: "Scheduled resets too", caption: "A reset at the time the window was due.") {
            Switch(isOn: vm.notifyScheduledResetOn, label: "Scheduled resets too",
                   onChange: { vm.setNotifyScheduledReset($0) })
        }
        if !vm.recentResetRows.isEmpty {
            Hairline(inset: Sp.rowH)
            recentResetsBlock
        }
    }

    /// "Recent resets" with a Clear button, then up to five lines.
    private var recentResetsBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: Sp.rowH) {
                Text("Recent resets")
                    .font(Typo.body)
                    .foregroundStyle(Tk.text)
                Spacer(minLength: 8)
                Button("Clear") { vm.clearResets() }
                    .buttonStyle(KeelButtonStyle(kind: .ghost))
            }
            ForEach(vm.recentResetRows) { row in
                Text(row.text)
                    .noteStyle(Tk.text2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Sp.rowH)
    }

    // MARK: - Memory

    private var memorySection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: SettingsSection.memory.title)
            RowGroup {
                SettingBlock(title: vm.warnTitle, caption: nil) {
                    SegmentedChoice(choices: vm.warnChoices, style: .inset, fullWidth: true, label: vm.warnTitle,
                                    onSelect: { vm.chooseWarn($0) })
                }
                Hairline(inset: Sp.rowH)
                SettingBlock(title: vm.memoryPauseTitle, caption: vm.memoryPauseCaption) {
                    SegmentedChoice(choices: vm.memoryPauseChoices, style: .inset, fullWidth: true,
                                    label: vm.memoryPauseTitle, onSelect: { vm.chooseMemoryPause($0) })
                        .disabled(vm.sessionLimitsBusy)
                }
                if let error = vm.error(at: .memoryPause) {
                    controlError(error).settingInset()
                }
                ForEach(vm.memoryPauseHints) { hint in
                    hintRow(hint).settingInset()
                }
                if vm.freezeCommandsVisible {
                    Hairline(inset: Sp.rowH)
                    SettingRow(title: vm.freezeCommandsTitle, caption: vm.freezeCommandsCaption) {
                        Switch(isOn: vm.freezeCommandsOn, label: vm.freezeCommandsTitle,
                               onChange: { vm.setFreezeCommands($0) })
                    }
                    if let error = vm.error(at: .freeze) {
                        controlError(error).settingInset()
                    }
                }
                Hairline(inset: Sp.rowH)
                SettingRow(title: vm.stopLeftBehindTitle, caption: vm.stopLeftBehindCaption) {
                    Switch(isOn: vm.stopLeftBehindOn, label: vm.stopLeftBehindTitle,
                           onChange: { vm.setStopLeftBehind($0) })
                }
            }
            if vm.freezeCommandsVisible {
                DetailsDisclosure(title: "How a memory pause works") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(vm.memoryPauseDetails.enumerated()), id: \.offset) { _, line in
                            Text(line).noteStyle()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.top, 2)
            }
            subHeading("Also tell me when")
            RowGroup {
                SettingRow(title: vm.notifyIdleTitle, caption: vm.notifyIdleCaption) {
                    Switch(isOn: vm.notifyIdleOn, label: vm.notifyIdleTitle, onChange: { vm.setNotifyIdle($0) })
                }
                // Always shown: the Memory tab's offer to stop uses it too, not only this notification.
                compactChoice(title: vm.idleTitle, caption: vm.idleCaption, choices: vm.idleChoices,
                              onSelect: { vm.chooseIdle($0) })
                    .settingInset()
                Hairline(inset: Sp.rowH)
                SettingRow(title: vm.leakTitle, caption: vm.leakAlertCaption) {
                    Switch(isOn: vm.notifyLeakOn, label: vm.leakTitle, onChange: { vm.setNotifyLeak($0) })
                }
                // The number sits under its switch and shows only while it is on (owner's decision 6).
                if vm.notifyLeakOn {
                    HStack(spacing: 12) {
                        Text(vm.leakThresholdTitle)
                            .font(Typo.body)
                            .foregroundStyle(Tk.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        StepperControl(label: vm.leakThresholdTitle, valueText: vm.leakThresholdText,
                                       canDecrease: vm.canDecreaseLeakThreshold,
                                       canIncrease: vm.canIncreaseLeakThreshold,
                                       onDecrease: { vm.stepLeakThreshold(-1) },
                                       onIncrease: { vm.stepLeakThreshold(1) })
                    }
                    .settingInset()
                }
            }
        }
    }

    // MARK: - Mac

    /// Open at login (its problem, approval and file right under it; off and unusable where it cannot work, with
    /// "Move to Applications"), then on a MacBook the Agent Awake battery floor and lid-closed mode.
    private var macSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: SettingsSection.mac.title)
            RowGroup {
                SettingRow(title: "Open at login", caption: vm.loginItemCaption) {
                    Switch(isOn: vm.loginItemOn, label: "Open at login", onChange: { vm.setLoginItem($0) })
                        .disabled(!vm.loginItemCanApply)
                }
                if let problem = vm.loginItemProblem {
                    controlError(problem).settingInset()
                }
                if vm.loginItemNeedsApproval {
                    HStack(spacing: 0) {
                        Button("Open Login Items") { vm.openLoginItemsSettings() }
                            .buttonStyle(KeelButtonStyle(kind: .secondary))
                        Spacer(minLength: 0)
                    }
                    .settingInset()
                }
                if let detail = vm.loginItemDetail {
                    DetailsDisclosure(title: "Login item file") {
                        Text(detail).noteStyle()
                    }
                    .settingInset()
                }
                if let note = vm.loginItemPlaceNote {
                    Hairline(inset: Sp.rowH)
                    placeBlock(note)
                }
                if vm.hasBattery {
                    batteryRows
                }
            }
            if vm.hasBattery && vm.lidModeOn {
                footnote(vm.lidFootnote)
                DetailsDisclosure(title: "Undo lid-closed mode by hand") {
                    Text(vm.lidUndoByHand).noteStyle()
                }
                .padding(.top, 2)
            }
        }
    }

    /// "Move Keel to Applications": why, with "Move to Applications" (the same card as at launch) and "Show in Finder".
    private func placeBlock(_ note: String) -> some View {
        SettingBlock(title: vm.loginItemPlaceTitle, caption: note) {
            HStack(spacing: 8) {
                if vm.showsMoveButton {
                    Button(vm.moveButtonTitle) { vm.moveToApplications() }
                        .buttonStyle(KeelButtonStyle(kind: .primary))
                }
                if vm.showsShowInFinder {
                    Button("Show in Finder") { vm.showAppInFinder() }
                        .buttonStyle(KeelButtonStyle(kind: .secondary))
                }
                Spacer(minLength: 0)
            }
        }
    }

    /// The battery floor and lid-closed mode (MacBooks only).
    @ViewBuilder
    private var batteryRows: some View {
        Hairline(inset: Sp.rowH)
        SettingRow(title: "Agent Awake stops below",
                   caption: "Agent Awake lets your Mac sleep at or below this battery level. A lid-closed run keeps the level it started with.") {
            StepperControl(label: "Agent Awake stops below", valueText: vm.batteryFloorText,
                           canDecrease: vm.canDecreaseBatteryFloor, canIncrease: vm.canIncreaseBatteryFloor,
                           onDecrease: { vm.stepBatteryFloor(-1) },
                           onIncrease: { vm.stepBatteryFloor(1) })
        }
        lidRows
    }

    /// Lid-closed mode: off by default. Turning it on the first time shows a warning card; Keel then offers to start
    /// it (the password prompt opens only from that click), and a watchdog always turns normal sleep back on.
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
                StepperControl(label: "Longest run", valueText: vm.lidHoursText,
                               canDecrease: vm.canDecreaseLidHours, canIncrease: vm.canIncreaseLidHours,
                               onDecrease: { vm.stepLidHours(-1) },
                               onIncrease: { vm.stepLidHours(1) })
            }
            Hairline(inset: Sp.rowH)
            HStack(spacing: 12) {
                Text(vm.lidStateLine)
                    .noteStyle(Tk.text2)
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
                        .noteStyle(Tk.text2)
                }
                if vm.lidModeOn {
                    Text(vm.lidCheckHint)
                        .noteStyle()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Sp.rowH)
        }
    }

    // MARK: - Appearance

    /// Match system (default), Light or Dark, and what the menu bar shows. Both take effect at once. With two or more
    /// accounts in AI limits mode, a switch for the account colours on the menu bar badges.
    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: SettingsSection.appearance.title)
            RowGroup {
                SettingBlock(title: "Theme", caption: vm.themeCaption) {
                    SegmentedChoice(choices: vm.appearanceChoices, style: .inset, fullWidth: true, label: "Theme",
                                    onSelect: { vm.chooseAppearance($0) })
                }
                Hairline(inset: Sp.rowH)
                SettingBlock(title: "Menu bar shows", caption: vm.menuBarCaption) {
                    SegmentedChoice(choices: vm.menuBarChoices, style: .inset, fullWidth: true, label: "Menu bar shows",
                                    onSelect: { vm.chooseMenuBar($0) })
                }
                if vm.colorAccountBadgesVisible {
                    Hairline(inset: Sp.rowH)
                    SettingRow(title: vm.colorAccountBadgesTitle, caption: vm.colorAccountBadgesCaption) {
                        Switch(isOn: vm.colorAccountBadgesOn, label: vm.colorAccountBadgesTitle,
                               onChange: { vm.setColorAccountBadges($0) })
                    }
                }
            }
        }
    }

    // MARK: - Advanced

    /// One disclosure at the bottom, closed to start with: the technical parts only (terminals and apps, Codex
    /// folders, update checks, usage stats, the introduction).
    private var advancedSection: some View {
        VStack(alignment: .leading, spacing: Sp.section) {
            RowGroup {
                DisclosureRow(title: "Advanced", expanded: vm.advancedOpen) { vm.toggleAdvanced() }
            }
            .id(SettingsSection.advanced.scrollId)
            if vm.advancedOpen {
                VStack(alignment: .leading, spacing: 0) {
                    AccountsAdvancedSection(vm: accounts)
                        .simultaneousGesture(TapGesture().onEnded { vm.noteUsed(.advancedAccounts) })
                    if let error = vm.error(at: .advancedAccounts) {
                        controlError(error)
                            .padding(.top, Sp.heading)
                    }
                }
                .id(SettingsSection.advancedAccounts.scrollId)
                UpdateCheckSection(vm: updates)
                AnalyticsSettingsSection(vm: analytics)
                introSection
            }
        }
    }

    /// "Run setup again": every step of the setup, as the menu bar icon's "Run setup again…" (one name for both).
    private var introSection: some View {
        RowGroup {
            SettingRow(title: "Setup", caption: SetupSteps.runAgainCaption) {
                Button(SetupSteps.runAgainWord) { vm.showIntroduction() }
                    .buttonStyle(KeelButtonStyle(kind: .secondary))
            }
        }
    }

    // MARK: - Support, version and Quit

    /// Keel is free; one quiet link for people who want to say thanks: a star on GitHub. Not drawn when the
    /// build's repository address is not https.
    @ViewBuilder
    private var supportSection: some View {
        if vm.showsSupport {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: "Support Keel")
                RowGroup {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(vm.supportLine)
                            .noteStyle(Tk.text2)
                        Button(vm.starTitle) { vm.openStar() }
                            .buttonStyle(KeelButtonStyle(kind: .secondary))
                            .accessibilityHint(Text("Opens Keel\u{2019}s GitHub page in your browser"))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Sp.rowH)
                }
            }
        }
    }

    private var footerSection: some View {
        RowGroup {
            HStack(spacing: Sp.rowH) {
                VStack(alignment: .leading, spacing: Sp.lineGap) {
                    Text(vm.versionText)
                        .font(Typo.metaText)
                        .foregroundStyle(Tk.text3)
                        .lineLimit(1)
                    // Keel's own memory and disk use.
                    Text(vm.selfUsageLine)
                        .font(Typo.captionText)
                        .foregroundStyle(Tk.text3)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(vm.selfUsageDetail)
                }
                Spacer(minLength: Sp.buttonGap)
                Button("Quit Keel") { vm.quit() }
                    .buttonStyle(KeelButtonStyle(kind: .secondary))
            }
            .padding(Sp.rowH)
        }
    }
}

private extension View {
    /// Something drawn inside a row group under a row (a picker, a hint, an error): the row's side padding, and the
    /// row's bottom padding below it.
    func settingInset() -> some View {
        padding(.horizontal, Sp.rowH)
            .padding(.bottom, Sp.rowH)
    }
}
