// OnboardingScenes.swift
// Layer: UI / Onboarding. The three screens of the first-launch setup, drawn from OnboardingViewModel. Nothing
// here keeps state, starts work or moves by itself; the live things are the goal rows (whole row is a button),
// the primary buttons, Back, Try again and the two switches.
//
//   GoalsScreen    "What do you want Keel to do?"  eyebrow 1 of 3, what Keel found, five goal rows, "Set up N things"
//   ChangesScreen  "Here's what changes"           one bullet per change, Details (exact files), Back / Turn on
//   DoneScreen     "You're set."                   one row per goal with its result, Open at login, usage stats, Open Keel
//
// Keyboard: Return is the primary button on screens 1 and 3 (it only sets up or closes, nothing destructive; on screen 2
// Return is deliberately NOT "Turn on": that screen is the consent, so it takes a click). Esc is Skip on screen 1
// and Back on screen 2.
// Colour: neutral, amber for a problem (always with its cause in words) and green for a check.
import SwiftUI
import KeelCore

/// The one type size the app's scale does not have (a 20 pt screen title).
private enum Intro {
    static let title = Font.system(size: 20, weight: .semibold)
    static let side: CGFloat = 20
}

// MARK: - Pieces

/// "1 of 3", the title and (optionally) one sentence.
private struct ScreenHeading: View {
    let eyebrow: String
    let title: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(eyebrow)
                .font(Typo.monoSmall)
                .foregroundStyle(Tk.text3)
                .padding(.bottom, 6)
                .accessibilityLabel(Text("Step \(eyebrow)"))
            Text(title)
                .font(Intro.title)
                .tracking(-0.3)
                .foregroundStyle(Tk.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let subtitle = subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(Typo.body)
                    .lineSpacing(3)
                    .foregroundStyle(Tk.text2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The raised box the bullets and the switches sit in.
private struct SoftBox<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Tk.raise)
            .clipShape(RoundedRectangle(cornerRadius: Rad.group, style: .continuous))
    }
}

// MARK: - Screen 1: goals

struct GoalsScreen: View {
    @ObservedObject var vm: OnboardingViewModel

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    ScreenHeading(eyebrow: vm.eyebrow, title: OnboardingModel.goalsTitle,
                                  subtitle: OnboardingModel.goalsSubtitle)
                    Text(vm.foundLine)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 14)
                    RowGroup {
                        DividedList(items: vm.goalRows, inset: Sp.rowH) { row in
                            GoalRowView(row: row, onTap: { vm.toggle(row.goal) })
                        }
                    }
                    .padding(.top, 10)
                }
                .padding(.horizontal, Intro.side)
                .padding(.top, 16)
                .padding(.bottom, 8)
            }
            Button(action: { vm.continueFromGoals() }) { Text(vm.primaryTitle) }
                .buttonStyle(KeelButtonStyle(kind: .primary, fullWidth: true))
                .keyboardShortcut(.defaultAction)
                .padding(.horizontal, Intro.side)
                .padding(.vertical, 12)
            OnboardingWaterStrip(settles: true, reduceMotion: vm.reduceMotion)
        }
        // Usage stats and VoiceOver: this screen appeared (the view is made new for each screen).
        .task {
            await MainActor.run {
                vm.screenShown(.goals)
                vm.announce(vm.title(of: .goals))
            }
        }
    }
}

/// One goal: a checkbox, the title and a quiet line. The whole row is the button.
private struct GoalRowView: View {
    let row: OnboardingGoalRow
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .top, spacing: 12) {
                Checkbox(isOn: row.isOn)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.title)
                        .font(Typo.name)
                        .foregroundStyle(Tk.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(row.caption)
                        .font(Typo.caption)
                        .foregroundStyle(Tk.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Sp.rowH)
            .padding(.vertical, Sp.rowV)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Hit area rule: the whole row, not only the words.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(row.accessibilityLabel))
        .accessibilityValue(Text(row.isOn ? "Selected" : "Not selected"))
    }
}

// MARK: - Screen 2: what changes

struct ChangesScreen: View {
    @ObservedObject var vm: OnboardingViewModel

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    ScreenHeading(eyebrow: vm.eyebrow, title: OnboardingModel.changesTitle,
                                  subtitle: OnboardingModel.changesSubtitle)
                    SoftBox {
                        ForEach(Array(vm.changeBullets.enumerated()), id: \.offset) { _, text in
                            HStack(alignment: .top, spacing: 10) {
                                Circle()
                                    .fill(Tk.text3)
                                    .frame(width: 5, height: 5)
                                    .padding(.top, 6)
                                    .accessibilityHidden(true)
                                Text(text)
                                    .font(Typo.body)
                                    .foregroundStyle(Tk.text)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(.top, 16)
                    DetailsDisclosure(title: OnboardingModel.detailsWord) { details }
                        .padding(.top, 12)
                }
                .padding(.horizontal, Intro.side)
                .padding(.top, 16)
                .padding(.bottom, 8)
            }
            HStack {
                // Esc is Back here. Return is not "Turn on": this screen is the consent, so it takes a click.
                Button(action: { vm.back() }) { Text(OnboardingModel.backWord) }
                    .buttonStyle(KeelButtonStyle(kind: .ghost))
                    .keyboardShortcut(.cancelAction)
                Spacer(minLength: 0)
                Button(action: { vm.turnOn() }) { Text(OnboardingModel.turnOnWord) }
                    .buttonStyle(KeelButtonStyle(kind: .primary, large: true))
            }
            .padding(.horizontal, Intro.side)
            .padding(.vertical, 16)
        }
        .task {
            await MainActor.run {
                vm.screenShown(.changes)
                vm.announce(vm.title(of: .changes))
            }
        }
    }

    /// The exact files, from the lines the confirm cards of each feature build.
    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(OnboardingModel.changesDetailsNote)
                .font(Typo.caption)
                .foregroundStyle(Tk.text3)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(Array(vm.detailGroups.enumerated()), id: \.offset) { _, group in
                VStack(alignment: .leading, spacing: 3) {
                    if !group.title.isEmpty {
                        Text(group.title)
                            .font(Typo.label)
                            .foregroundStyle(Tk.text2)
                    }
                    ForEach(Array(group.lines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(Typo.caption)
                            .foregroundStyle(Tk.text3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}

// MARK: - Screen 3: you're set

struct DoneScreen: View {
    @ObservedObject var vm: OnboardingViewModel

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    ScreenHeading(eyebrow: vm.eyebrow, title: OnboardingModel.doneTitle, subtitle: vm.doneSubtitle)
                    results
                    if let note = vm.codexNote { codexNote(note) }
                    switches
                        .padding(.top, 14)
                    Text(OnboardingModel.tabHints)
                        .font(Typo.caption)
                        .foregroundStyle(Tk.text3)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 14)
                    Text(OnboardingModel.freeLine)
                        .font(Typo.caption)
                        .foregroundStyle(Tk.text3)
                        .padding(.top, 4)
                }
                .padding(.horizontal, Intro.side)
                .padding(.top, 16)
                .padding(.bottom, 8)
            }
            Button(action: { vm.openKeel() }) { Text(OnboardingModel.openKeelWord) }
                .buttonStyle(KeelButtonStyle(kind: .primary, fullWidth: true))
                .keyboardShortcut(.defaultAction)
                .padding(.horizontal, Intro.side)
                .padding(.vertical, 12)
            OnboardingWaterStrip(settles: false, reduceMotion: true)
        }
        .task {
            await MainActor.run {
                vm.screenShown(.done)
                vm.announce(vm.title(of: .done))
            }
        }
    }

    /// One row per goal that was set up: a check and what is on, or the cause and "Try again".
    @ViewBuilder
    private var results: some View {
        let rows = vm.doneRows
        if !rows.isEmpty {
            RowGroup {
                DividedList(items: rows, inset: Sp.rowH) { row in
                    DoneRowView(row: row, onRetry: { vm.tryAgain(row.goal) })
                }
            }
            .padding(.top, 16)
        }
    }

    /// "One more step for Codex: in a Codex session, type /hooks and choose Trust for Keel."
    private func codexNote(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "arrow.right.circle")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Tk.warnText)
                .padding(.top, 1)
                .accessibilityHidden(true)
            Text(text)
                .font(Typo.meta)
                .foregroundStyle(Tk.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(Sp.rowH)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Tk.warnSoft)
        .clipShape(RoundedRectangle(cornerRadius: Rad.group, style: .continuous))
        .padding(.top, 10)
        .accessibilityElement(children: .combine)
    }

    /// Open at login (on by default; the existing login item path decides what really happens) and, in a build with a
    /// PostHog key, "Share anonymous usage stats" (off by default). Both are applied by Open Keel.
    private var switches: some View {
        RowGroup {
            VStack(alignment: .leading, spacing: 6) {
                switchRow(title: OnboardingModel.openAtLoginTitle, caption: OnboardingModel.openAtLoginCaption,
                          isOn: vm.openAtLoginOn, onChange: { vm.setOpenAtLogin($0) })
                if let note = vm.openAtLoginNote {
                    Text(note)
                        .font(Typo.caption)
                        .foregroundStyle(Tk.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, Sp.rowH)
            .padding(.vertical, Sp.rowV)
            if vm.showsStatsSwitch {
                Hairline(inset: Sp.rowH)
                switchRow(title: vm.statsSwitchTitle, caption: vm.statsSwitchCaption,
                          isOn: vm.statsSwitchOn, onChange: { vm.setStatsSwitch($0) })
                    .padding(.horizontal, Sp.rowH)
                    .padding(.vertical, Sp.rowV)
            }
        }
    }

    private func switchRow(title: String, caption: String, isOn: Bool, onChange: @escaping (Bool) -> Void) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Typo.body)
                    .foregroundStyle(Tk.text)
                Text(caption)
                    .font(Typo.caption)
                    .foregroundStyle(Tk.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Switch(isOn: isOn, label: title, onChange: onChange)
        }
    }
}

/// One result: a check (or a warning, or an empty circle while it is being set up), the goal and its words.
private struct DoneRowView: View {
    let row: OnboardingDoneRow
    let onRetry: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            icon
                .frame(width: 14, height: 16)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title)
                    .font(Typo.name)
                    .foregroundStyle(Tk.text)
                    .fixedSize(horizontal: false, vertical: true)
                Text(row.text)
                    .font(Typo.caption)
                    .foregroundStyle(row.state == .failed ? Tk.warnText : Tk.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text(row.accessibilityLabel))
            Spacer(minLength: 8)
            if row.state == .failed && row.canRetry {
                Button(action: onRetry) { Text(OnboardingModel.tryAgainWord) }
                    .buttonStyle(KeelButtonStyle(kind: .secondary))
                    .accessibilityLabel(Text("\(OnboardingModel.tryAgainWord): \(row.title)"))
            }
        }
        .padding(.horizontal, Sp.rowH)
        .padding(.vertical, Sp.rowV)
    }

    @ViewBuilder
    private var icon: some View {
        switch row.state {
        case .working:
            HollowDot(size: 10)
        case .done:
            Image(systemName: "checkmark")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Tk.goodFill)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Tk.warnFill)
        }
    }
}
