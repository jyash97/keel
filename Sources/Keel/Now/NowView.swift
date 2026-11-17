// NowView.swift
// Layer: UI / Now. The "Now" tab: usage limits, agent sessions, and what needs a look (memory, cleanup).
// A plain one-line subtitle sits above the first block. Blocks with nothing to say are left out.
// Pure rendering: all text comes from NowViewModel; taps call its intent methods.
// Order: what is paused or slept first, then usage limits and sessions, then at most one question card
// ("Name your current setup" while an account's name was chosen by Keel; else the usage stats ask), then memory and cleanup.
// Look (from the design spec): every block is a heading over one raised row group; numbers lead
// each row; rings and bars are neutral until 70 % / 90 %; a state colour always has a word next to it.
import SwiftUI
import KeelCore

struct NowView: View {
    @ObservedObject var vm: NowViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: Sp.heading) {
            TabSubtitle(text: vm.subtitle)
            VStack(alignment: .leading, spacing: Sp.section) {
                // What needs you now comes first: a permission request, paused for memory, paused near a limit,
                // the lid check, slept while working. One Group (its children are still separate rows of this
                // stack) keeps the builder at ten children.
                Group {
                    askSection
                    memoryPauseSection
                    limitPauseSection
                    lidCheckSection
                    sleepNoticeSection
                }
                limitsSection
                sessionsSection
                // The questions Keel asks come after the sessions, one at a time: naming the setup first,
                // the usage stats question only when there is no naming card.
                nameCardSection
                if vm.nameCard == nil {
                    AnalyticsAskCard(vm: vm.analytics)
                }
                memorySection
                cleanupSection
            }
        }
    }

    // MARK: - Name your current setup

    /// One card at most, below the sessions: an account whose name Keel chose and the user has not decided.
    /// The id is the account only: when the email arrives and the prefill changes, the card follows it
    /// (NameSetupCard fills an empty field) without being rebuilt under the user's typing.
    @ViewBuilder
    private var nameCardSection: some View {
        if let card = vm.nameCard {
            RowGroup {
                NameSetupCard(model: card,
                              onSave: { vm.saveSetupName(card.key, name: $0) },
                              onDismiss: { vm.postponeSetupName(card.key) })
                    .padding(Sp.rowH)
            }
            .id(card.key)
        }
    }

    // MARK: - Lid check

    /// One card after a lid-closed period was checked (passed, didn't hold or couldn't tell). When it did not
    /// hold, it replaces the "your Mac slept" card below, which would only repeat it.
    @ViewBuilder
    private var lidCheckSection: some View {
        if let card = vm.lidCheckCard {
            LidCheckCard(model: card, onDismiss: { vm.dismissLidCheck() }, onSettings: { vm.openLidSettings() })
        }
    }

    // MARK: - Slept while working

    /// One card, only after the Mac slept while Agent Awake was on and a session was working.
    @ViewBuilder
    private var sleepNoticeSection: some View {
        if let notice = vm.sleepNotice {
            SleepNoticeCard(model: notice, onDismiss: { vm.dismissSleepNotice() }, onLidMode: { vm.openLidSettings() })
        }
    }

    // MARK: - Paused near a limit

    /// One row per pause (Session limits), only while something is paused. Resume removes the pause; the
    /// agent already ended its turn, so the line under the block says to send it a message.
    @ViewBuilder
    private var limitPauseSection: some View {
        let rows = vm.limitPauseRows
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: vm.limitPauseTitle)
                RowGroup {
                    DividedList(items: rows) { row in
                        LimitPauseRowView(model: row, onResume: { vm.resumePause(id: row.id) })
                    }
                }
                Text(vm.limitPauseHint)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text2)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Sp.heading)
            }
        }
    }

    // MARK: - Waiting for you

    /// One row per permission request an agent is waiting on (only with "Answer permission prompts in Keel").
    /// Allow is the one primary button; nothing here answers by itself and no key is bound to it.
    @ViewBuilder
    private var askSection: some View {
        let rows = vm.askRows
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: vm.askHeading)
                RowGroup {
                    DividedList(items: rows) { row in
                        AskRowView(model: row,
                                   onAllow: { vm.allowAsk(id: row.id) },
                                   onDeny: { vm.denyAsk(id: row.id) },
                                   onTerminal: { vm.answerAskInTerminal(id: row.id) })
                    }
                }
                Text(vm.askHint)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text2)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Sp.heading)
            }
        }
    }

    // MARK: - Paused for memory

    /// One row while Keel holds the working agents because memory is tight, only then. Resume now lets them
    /// go at once. They carry on by themselves when memory frees up, so the line under the block says how
    /// many are on hold and what a hold cannot do.
    @ViewBuilder
    private var memoryPauseSection: some View {
        if let row = vm.memoryPauseRow {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: vm.memoryPauseHeading)
                RowGroup {
                    LimitPauseRowView(model: row, onResume: { vm.resumeMemoryPause() })
                }
                Text(vm.memoryPauseHint)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text2)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Sp.heading)
            }
        }
    }

    // MARK: - Limits

    private var limitsSection: some View {
        let rows = vm.limitRows
        return VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "Usage limits")
            if !rows.isEmpty {
                RowGroup {
                    DividedList(items: rows) { LimitRowView(model: $0) }
                }
            }
            if let hint = vm.limitsHint {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(hint)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text2)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                    if vm.limitsHintNeedsTurnOn {
                        TextButton(title: vm.limitsHintButton, action: { vm.turnOnLimits() })
                    }
                    Spacer(minLength: 0)
                }
                .padding(.top, rows.isEmpty ? 0 : Sp.heading)
            }
        }
    }

    // MARK: - Sessions

    private var sessionsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "Sessions", trailing: vm.sessionSummary)
            if vm.hasSessions {
                RowGroup { sessionRows }
            } else {
                RowGroup {
                    EmptyNote(icon: "terminal", title: "No agents running",
                              subtitle: "Claude Code, Codex and other agents show up here.")
                }
            }
        }
    }

    @ViewBuilder
    private var sessionRows: some View {
        let active = vm.needsYouRows + vm.workingRows
        let idle = vm.idleRows
        DividedList(items: active) { row in
            SessionRowView(model: row, onJump: { vm.jump(pid: row.pid) })
        }
        if !idle.isEmpty {
            if !active.isEmpty { Hairline() }
            DisclosureRow(title: vm.idleDisclosureTitle, expanded: vm.idleExpanded, leading: .hollowDot) {
                vm.toggleIdleExpanded()
            }
            if vm.idleExpanded {
                Hairline()
                DividedList(items: idle) { row in
                    SessionRowView(model: row, onJump: { vm.jump(pid: row.pid) })
                }
            }
        }
    }

    // MARK: - Memory

    /// One line per memory issue (quiet for a while, left running by agents, fast growth); drawn only when
    /// there is at least one. Each line opens the Memory tab at its section.
    @ViewBuilder
    private var memorySection: some View {
        let rows = vm.memoryRows
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: "Memory")
                RowGroup {
                    DividedList(items: rows) { row in
                        MemoryNoteRowView(model: row, action: { vm.openMemory(target: row.target) })
                    }
                }
            }
        }
    }

    // MARK: - Cleanup

    /// One sentence with the amount first ("1.4 GB · 3 old worktrees you can remove") and a Review button
    /// that opens the Cleanup tab. Left out when a scan found nothing old.
    @ViewBuilder
    private var cleanupSection: some View {
        if let row = vm.worktreeRow {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: "Cleanup")
                RowGroup {
                    CleanupRowView(model: row, isPrimary: false, action: { vm.openWorkspace() })
                }
            }
        }
    }
}

// MARK: - Rows

/// "Your Mac slept while dunder · Claude Code was working": what happened, why, and what keeps the
/// Mac running with the lid closed. Shown once; Dismiss removes it. Nothing here changes a setting.
private struct SleepNoticeCard: View {
    let model: SleepNoticeCardModel
    let onDismiss: () -> Void
    let onLidMode: () -> Void

    var body: some View {
        RowGroup {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    IconTile(systemName: "moon.zzz")
                    VStack(alignment: .leading, spacing: 4) {
                        Text(model.title)
                            .font(Typo.name)
                            .foregroundStyle(Tk.text)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(model.body)
                            .font(Typo.meta)
                            .foregroundStyle(Tk.text2)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 8) {
                    if let lidButton = model.lidButton {
                        TextButton(title: lidButton, action: onLidMode)
                    }
                    Spacer(minLength: 0)
                    Button("Dismiss", action: onDismiss)
                        .buttonStyle(KeelButtonStyle(kind: .secondary))
                }
            }
            .padding(Sp.rowH)
        }
    }
}

/// "Lid check · Passed": what the lid-closed period did to the Mac. A dot and a word carry the verdict
/// (green Passed, amber Didn't hold, grey Couldn't tell); a failure adds the reason and, when the fix is in
/// Settings, a link to it. Shown once; Dismiss removes it.
private struct LidCheckCard: View {
    let model: LidCheckCardModel
    let onDismiss: () -> Void
    let onSettings: () -> Void

    var body: some View {
        RowGroup {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    IconTile(systemName: "laptopcomputer")
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text(model.title)
                                .font(Typo.name)
                                .foregroundStyle(Tk.text)
                            dot
                            Text(model.word)
                                .font(Typo.meta)
                                .foregroundStyle(wordColor)
                        }
                        .accessibilityElement(children: .combine)
                        Text(model.summary)
                            .font(Typo.meta)
                            .foregroundStyle(Tk.text2)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                        if let detail = model.detail {
                            Text(detail)
                                .font(Typo.meta)
                                .foregroundStyle(Tk.text2)
                                .lineSpacing(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 8) {
                    if let button = model.settingsButton {
                        TextButton(title: button, action: onSettings)
                    }
                    Spacer(minLength: 0)
                    Button("Dismiss", action: onDismiss)
                        .buttonStyle(KeelButtonStyle(kind: .secondary))
                }
            }
            .padding(Sp.rowH)
        }
    }

    @ViewBuilder
    private var dot: some View {
        switch model.verdict {
        case .passed: StatusDot(color: Tk.goodFill)
        case .failed: StatusDot(color: Tk.warnFill)
        case .inconclusive: HollowDot()
        }
    }

    private var wordColor: Color {
        switch model.verdict {
        case .passed: return Tk.goodText
        case .failed: return Tk.warnText
        case .inconclusive: return Tk.text3
        }
    }
}

/// A permission request: who asks and what for, the command in full (monospaced, a few lines), and three
/// choices. Allow is primary, Deny secondary, "Answer in terminal" a text button (it also jumps to the terminal).
private struct AskRowView: View {
    let model: AskRowModel
    let onAllow: () -> Void
    let onDeny: () -> Void
    let onTerminal: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                IconTile(systemName: "hand.raised")
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.who)
                        .font(Typo.name)
                        .foregroundStyle(Tk.text)
                        .lineLimit(1)
                    Text(model.action)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text2)
                        .fixedSize(horizontal: false, vertical: true)
                    if !model.detail.isEmpty {
                        Text(model.detail)
                            .font(model.monospaced ? Typo.monoSmall : Typo.meta)
                            .foregroundStyle(Tk.text)
                            .lineLimit(6)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                TextButton(title: AskText.answerInTerminal, action: onTerminal)
                Spacer(minLength: 0)
                Button(AskText.deny, action: onDeny)
                    .buttonStyle(KeelButtonStyle(kind: .secondary))
                Button(AskText.allow, action: onAllow)
                    .buttonStyle(KeelButtonStyle(kind: .primary))
            }
        }
        .padding(Sp.rowH)
        .accessibilityElement(children: .contain)
    }
}

/// A pause: icon tile, who and why, and a Resume button. Quiet like every other row; the words carry
/// the meaning ("5-hour at 91%, back at 2:00 pm"), there is no state colour.
private struct LimitPauseRowView: View {
    let model: LimitPauseRowModel
    let onResume: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            IconTile(systemName: "pause")
            VStack(alignment: .leading, spacing: 2) {
                Text(model.title)
                    .font(Typo.name)
                    .foregroundStyle(Tk.text)
                    .lineLimit(1)
                Text(model.detail)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text2)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button(model.action, action: onResume)
                .buttonStyle(KeelButtonStyle(kind: .secondary))
        }
        .padding(Sp.rowH)
    }
}

/// Ring, name, "41% of 5-hour \u{00B7} 58% of week" and "resets 2:00 pm". The number leads; the line turns
/// amber / red only from 70 % / 90 %, and the words say which window it is.
private struct LimitRowView: View {
    let model: LimitRowModel

    var body: some View {
        HStack(spacing: 12) {
            UsageRings(outer: model.weekFraction, inner: model.fiveFraction,
                       outerTone: model.weekTone, innerTone: model.fiveTone, size: 44)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    // The same badge as in the menu bar, so "[W] 86%" up there is this row.
                    AgentBadgeView(badge: model.badge)
                    if let color = model.colorIndex {
                        StatusDot(color: Tk.profileColor(color), size: 8)
                    }
                    Text(model.title)
                        .font(Typo.name)
                        .foregroundStyle(Tk.text)
                        .lineLimit(1)
                }
                if !model.usageLine.isEmpty {
                    Text(model.usageLine)
                        .font(Typo.label)
                        .foregroundStyle(Tk.textColor(model.usageTone))
                        .lineLimit(2)
                }
                if !model.subtitle.isEmpty {
                    Text(model.subtitle)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text3)
                        .lineLimit(2)
                }
                // After an early reset: words in a calm green, for 24 hours. No animation.
                if let note = model.resetNote {
                    Text(note)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.goodText)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(Sp.rowH)
    }
}

/// One session: state dot, "name · state word", a detail line, then a "Jump" label (needs you) or the
/// context bar. Needs-you rows sit on a soft amber background. Idle rows are quieter and hollow.
/// The WHOLE row is one button that jumps to the session's terminal. The "Jump" pill on needs-you
/// rows is only a drawn label (never a nested Button), so there is a single hit target per row.
private struct SessionRowView: View {
    let model: SessionRowModel
    let onJump: () -> Void

    var body: some View {
        Button(action: onJump) {
            HStack(spacing: 10) {
                dot
                VStack(alignment: .leading, spacing: 2) {
                    headline
                        .lineLimit(1)
                    HStack(alignment: .top, spacing: 5) {
                        // The account this session runs under (its name is already in the text).
                        if let color = model.accountColorIndex {
                            StatusDot(color: Tk.profileColor(color), size: 6)
                                .padding(.top, 5)
                        }
                        Text(model.subtitle)
                            .font(Typo.meta)
                            .foregroundStyle(model.dot == .idle ? Tk.text3 : Tk.text2)
                            // What a session asked for is never cut with "…": it wraps to 3 lines.
                            .lineLimit(model.dot == .needsYou ? 3 : 2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                trailing
            }
            .padding(.horizontal, Sp.rowH)
            .padding(.vertical, Sp.rowV)
            .background(model.dot == .needsYou ? Tk.warnSoft : Color.clear)
            // Hit area rule: the whole row, including the transparent gaps, is clickable.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Bring its terminal to the front")
        .accessibilityLabel(Text(accessibilityText))
        .accessibilityHint(Text("Brings its terminal to the front"))
    }

    /// What VoiceOver reads for the whole row: name, state word, what it asked for, context.
    private var accessibilityText: String {
        var parts = [model.name, model.statusWord, model.subtitle]
        if let context = model.contextText { parts.append(context) }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// "api · Needs you": the state word follows the name, in the state colour for "Needs you".
    private var headline: Text {
        let name = Text(model.name)
            .font(Typo.name)
            .foregroundColor(model.dot == .idle ? Tk.text2 : Tk.text)
        if model.dot == .needsYou {
            return name + Text(" · \(model.statusWord)").font(Typo.name).foregroundColor(Tk.warnText)
        }
        return name + Text(" · \(model.statusWord)").font(Typo.body).foregroundColor(Tk.text3)
    }

    @ViewBuilder
    private var dot: some View {
        switch model.dot {
        case .needsYou: StatusDot(color: Tk.warnFill)
        case .working: StatusDot(color: Tk.goodFill)
        case .idle: HollowDot()
        }
    }

    @ViewBuilder
    private var trailing: some View {
        if model.dot == .needsYou {
            // Looks like the primary compact button, but it is just a label: the row is the button.
            Text("Jump")
                .font(Typo.label)
                .foregroundStyle(Tk.primaryLabel)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(RoundedRectangle(cornerRadius: Rad.compact, style: .continuous).fill(Tk.text))
        } else if let context = model.contextText, let fraction = model.contextFraction {
            VStack(alignment: .trailing, spacing: 5) {
                Text(context)
                    .font(Typo.meta)
                    .foregroundStyle(model.contextTone == .neutral ? Tk.text2 : Tk.textColor(model.contextTone))
                MiniBar(fraction: fraction, tone: model.contextTone, width: 64)
            }
        }
    }
}

/// One memory issue: icon tile, a title with the amount, one line of why. The WHOLE row is one button
/// that opens the Memory tab at the matching section. The "Review" label is only drawn (never a
/// nested Button), so there is a single hit target per row.
private struct MemoryNoteRowView: View {
    let model: MemoryNoteRowModel
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                IconTile(systemName: model.icon)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.title)
                        .font(Typo.name)
                        .foregroundStyle(Tk.text)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(model.subtitle)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text3)
                        .lineLimit(2)
                }
                Spacer(minLength: 8)
                Text("Review")
                    .font(Typo.label)
                    .foregroundStyle(Tk.text2)
                    .lineLimit(1)
            }
            .padding(Sp.rowH)
            // Hit area rule: the whole row, including the transparent gaps, is clickable.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Open the Memory tab")
        .accessibilityLabel(Text(model.title + ", " + model.subtitle))
        .accessibilityHint(Text("Opens the Memory tab"))
    }
}

/// A cleanup suggestion: icon tile, title with the amount, one line of why, and the action.
private struct CleanupRowView: View {
    let model: CleanupRowModel
    let isPrimary: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            IconTile(systemName: model.icon)
            VStack(alignment: .leading, spacing: 2) {
                // The sentence may need two lines ("1.4 GB · 3 old worktrees you can remove"): never cut.
                Text(model.title)
                    .font(Typo.name)
                    .foregroundStyle(Tk.text)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(model.subtitle)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text3)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            Button(model.buttonLabel, action: action)
                .buttonStyle(KeelButtonStyle(kind: isPrimary ? .primary : .secondary))
        }
        .padding(Sp.rowH)
    }
}
