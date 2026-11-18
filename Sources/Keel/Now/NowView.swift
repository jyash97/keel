// NowView.swift
// Layer: UI / Now. The "Now" tab: what needs you, one card per account, other sessions, a question card and
// at most two "Worth a look" lines. A plain one-line subtitle sits above the first block. Blocks with nothing
// to say are left out.
// Pure rendering: all text comes from NowViewModel; taps call its intent methods.
// Order: what needs you first (permission requests, paused for memory, then ONE notice slot: the lid check wins
// over "your Mac slept"), then "Your accounts" (one card each: meters, pause level and budget, daily usage and the
// account's own sessions), "Other sessions" (no known account), at most one question card (the usage stats
// question), and "Worth a look" (memory and cleanup, amount first).
// Look (from the design spec): every block is a heading over one raised row group; numbers lead each row; bars
// are neutral until 70 % / 90 %; a state colour always has a word next to it; no GeometryReader.
// Motion (DesignSystem/Motion.swift): only when the rows themselves change (a session starts, ends or changes
// list, a question arrives or is answered) does the tab animate: rows arrive with a 4 pt drop and fade, and leave
// with a quick fade and shrink. A session's state word and dot crossfade when the state changes, and so does its
// "using tokens fast" line when it arrives, turns red or leaves. The numbers that
// change on every refresh never animate (the bars glide on their own, see MiniBar). Reduce Motion: fades only.
import SwiftUI
import KeelCore

struct NowView: View {
    @ObservedObject var vm: NowViewModel
    // Not private: a private property could make the memberwise init private.
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    var body: some View {
        let accounts = vm.accounts
        let asks = vm.askRows
        VStack(alignment: .leading, spacing: Sp.heading) {
            TabSubtitle(text: vm.subtitle)
            VStack(alignment: .leading, spacing: Sp.section) {
                // What needs you now comes first. One Group (its children are still separate rows of this
                // stack) keeps the builder small.
                Group {
                    askSection(asks)
                    memoryPauseSection
                    noticeSection
                }
                accountsSection(accounts)
                otherSessionsSection(accounts)
                // At most one question card: the usage stats question (it hides itself once decided).
                AnalyticsAskCard(vm: vm.analytics)
                worthALookSection
            }
        }
        // Animate a refresh only when the rows change (see `rowKey`), never for the numbers of an ordinary refresh.
        .animation(Motion.opening(reduceMotion: reduceMotion), value: rowKey(accounts, asks: asks))
    }

    /// The questions, the memory hold and the session rows on the tab, in order, each tagged with its list ("a" active, "i" idle). It
    /// changes when a row arrives, leaves or moves to another list, and not when only a number or a word changes.
    private func rowKey(_ accounts: NowAccountsModel, asks: [AskRowModel]) -> [String] {
        var key = asks.map { "ask:" + $0.id }
        // The memory hold block arrives and leaves like the other blocks.
        if vm.memoryPauseRow != nil { key.append("pause") }
        for card in accounts.cards {
            key.append("card:" + card.id)
            key += card.activeRows.map { row -> String in "a:\(row.id)" }
            key += card.idleRows.map { row -> String in "i:\(row.id)" }
        }
        key += accounts.otherActive.map { row -> String in "a:\(row.id)" }
        key += accounts.otherIdle.map { row -> String in "i:\(row.id)" }
        return key
    }

    // MARK: - Notices (one slot)

    /// One card at most: the lid check (passed, didn't hold, couldn't tell) wins over "your Mac slept while an agent
    /// was working", which would only repeat it.
    @ViewBuilder
    private var noticeSection: some View {
        if let card = vm.lidCheckCard {
            LidCheckCard(model: card, onDismiss: { vm.dismissLidCheck() }, onSettings: { vm.openLidSettings() })
        } else if let notice = vm.sleepNotice {
            SleepNoticeCard(model: notice, onDismiss: { vm.dismissSleepNotice() }, onLidMode: { vm.openLidSettings() })
        }
    }

    // MARK: - Waiting for you

    /// One row per permission request an agent is waiting on (only with "Answer permission prompts in Keel").
    /// Allow is the one primary button; nothing here answers by itself and no key is bound to it.
    /// The block arrives with a small drop and fade; an answered row fades out (the body's row animation).
    @ViewBuilder
    private func askSection(_ rows: [AskRowModel]) -> some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: vm.askHeading)
                RowGroup {
                    DividedList(items: rows) { row in
                        AskRowView(model: row,
                                   onAllow: { vm.allowAsk(id: row.id) },
                                   onDeny: { vm.denyAsk(id: row.id) },
                                   onTerminal: { vm.answerAskInTerminal(id: row.id) })
                            .keelTransition(.listItem)
                    }
                }
                Text(vm.askHint)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text2)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Sp.heading)
            }
            .keelTransition(.reveal)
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
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Sp.heading)
            }
            .keelTransition(.reveal)
        }
    }

    // MARK: - Your accounts

    /// One card per account. With no card and no session at all the first-run guidance shows instead; with only
    /// sessions that belong to no account, the "Other sessions" block alone is drawn.
    @ViewBuilder
    private func accountsSection(_ accounts: NowAccountsModel) -> some View {
        if !accounts.cards.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: "Your accounts", trailing: accounts.summary)
                VStack(alignment: .leading, spacing: Sp.heading) {
                    ForEach(accounts.cards) { card in
                        AccountCardView(model: card, vm: vm)
                            .keelTransition(.listItem)
                    }
                }
            }
        } else if !accounts.hasSessions {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: "Your accounts")
                RowGroup {
                    EmptyNote(icon: "terminal", title: "No agents running",
                              subtitle: "Start Claude Code or Codex in a terminal and it shows up here.")
                }
            }
        }
    }

    // MARK: - Other sessions

    @ViewBuilder
    private func otherSessionsSection(_ accounts: NowAccountsModel) -> some View {
        if !accounts.otherActive.isEmpty || !accounts.otherIdle.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: "Other sessions", trailing: accounts.cards.isEmpty ? accounts.summary : nil)
                RowGroup {
                    SessionList(active: accounts.otherActive, idle: accounts.otherIdle, idleKey: "other",
                                idleOpen: accounts.otherIdleOpen, idleTitle: accounts.otherIdleTitle, vm: vm)
                }
            }
            .keelTransition(.reveal)
        }
    }

    // MARK: - Worth a look

    /// At most two lines, amount first, each opening the tab that explains it (Memory or Cleanup).
    @ViewBuilder
    private var worthALookSection: some View {
        let rows = vm.worthALookRows
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: "Worth a look")
                RowGroup {
                    DividedList(items: rows) { row in
                        WorthLookRowView(model: row, action: { vm.open(row) })
                    }
                }
            }
        }
    }
}

// MARK: - Account card

/// One account: a header (badge, colour dot, name; Paused and Resume while its limit pause holds), the two meter
/// lines, one line of controls (pause level and budget, written as a sentence; only on the first card of each tool,
/// because every account shares them), the daily usage and, under a hairline, the account's own sessions. A Claude
/// account whose limits are not connected shows its hint and a "Turn on" button instead of meters and controls.
private struct AccountCardView: View {
    let model: AccountCardModel
    let vm: NowViewModel

    var body: some View {
        RowGroup {
            VStack(alignment: .leading, spacing: 0) {
                header
                if let note = model.pauseNote {
                    Text(note)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, Sp.rowH)
                        .padding(.bottom, 8)
                }
                limitsBlock
                if model.showsUsage { usageBlock }
                if !model.activeRows.isEmpty || !model.idleRows.isEmpty {
                    Hairline()
                    SessionList(active: model.activeRows, idle: model.idleRows, idleKey: model.id,
                                idleOpen: model.idleOpen, idleTitle: model.idleTitle, vm: vm)
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            // The same badge as in the menu bar, so "[W] 86%" up there is this card.
            AgentBadgeView(badge: model.badge)
            if let color = model.colorIndex {
                StatusDot(color: Tk.profileColor(color), size: 8)
            }
            Text(model.name)
                .font(Typo.name)
                .foregroundStyle(Tk.text)
                .lineLimit(1)
            Spacer(minLength: 8)
            if let pauseId = model.pauseId {
                Pill(text: "Paused", tone: .warn)
                Button("Resume") { vm.resumePause(id: pauseId) }
                    .buttonStyle(KeelButtonStyle(kind: .secondary))
                    .help("Let this account's agents carry on. Then send the agent a message to continue.")
                    .accessibilityLabel(Text("Resume \(model.name)"))
            }
        }
        .padding(.horizontal, Sp.rowH)
        .padding(.top, Sp.rowV)
        .padding(.bottom, 8)
        .accessibilityElement(children: .contain)
    }

    // MARK: Meters and controls

    private var limitsBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !model.meters.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(model.meters) { meter in
                        MeterRowView(model: meter)
                    }
                    // Near a limit, on usage credits, or stopped: one line under the meters, words and colour.
                    if let plan = model.plan {
                        PlanLineView(model: plan)
                    }
                }
            } else if let plan = model.plan {
                PlanLineView(model: plan)
            }
            if let note = model.staleNote {
                Text(note)
                    .font(Typo.caption)
                    .foregroundStyle(Tk.text3)
            }
            // After an early reset: words in a calm green, for 24 hours. No animation.
            if let note = model.resetNote {
                Text(note)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.goodText)
                    .lineLimit(1)
            }
            if let hint = model.hint {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(hint)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text2)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                    if model.offersTurnOn {
                        TextButton(title: vm.turnOnLabel, action: { vm.turnOnLimits() })
                    }
                    Spacer(minLength: 0)
                }
            }
            if model.showsControls { controls }
        }
        .padding(.horizontal, Sp.rowH)
        .padding(.bottom, Sp.rowV)
    }

    /// "Pause at 90% \u{00B7} Budget $5 a chat": two menus written as one sentence. They change the settings for
    /// EVERY account (the tooltips say so). When the line is too wide it breaks into two.
    private var controls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                pauseMenu
                Text("\u{00B7}").font(Typo.meta).foregroundStyle(Tk.text3)
                budgetMenu
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: 0) {
                pauseMenu
                budgetMenu
            }
        }
    }

    private var pauseMenu: some View {
        InlineMenu(title: model.pauseLabel, accessibilityLabel: "Pause agents at",
                   help: "Applies to all accounts. Agents stop before their next step when the 5-hour or weekly limit reaches this level.",
                   entries: model.pauseEntries, onSelect: { vm.choosePauseAt($0) })
            .disabled(vm.limitControlsBusy)
    }

    private var budgetMenu: some View {
        InlineMenu(title: model.budgetLabel, accessibilityLabel: "Budget per conversation",
                   help: model.isCodex
                       ? "Applies to all accounts. A Codex conversation stops when it has used this many tokens."
                       : "Applies to all accounts. A Claude Code conversation stops when it has cost this much.",
                   entries: model.budgetEntries, onSelect: { vm.chooseBudget($0, codex: model.isCodex) })
            .disabled(vm.limitControlsBusy)
    }

    // MARK: Daily usage

    /// The headline over the compact chart, with "Last 14 days" to open the longer one. No data yet: one quiet note.
    private var usageBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let chart = model.usage {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    // The headline already has words; the colour (from 70 % pace) only backs them up.
                    Text(chart.headline)
                        .font(Typo.meta)
                        .foregroundStyle(chart.paceTone == .neutral ? Tk.text2 : Tk.textColor(chart.paceTone))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    TextButton(title: model.usageExpanded ? "Show less" : "Last 14 days",
                               action: { vm.toggleOpen("usage:" + model.id) })
                }
                UsageBars(model: chart, compact: !model.usageExpanded, showsLegend: false)
            } else {
                EmptyUsageNote()
            }
        }
        .padding(.horizontal, Sp.rowH)
        .padding(.bottom, Sp.rowV)
    }
}

/// "On usage credits · ≈ $4.20 since the 5-hour limit · resets 3:45 pm": the account's plan line under its meters. Amber
/// near a limit and on credits (then with a small credit symbol), red when work stopped; the words always say which.
private struct PlanLineView: View {
    let model: PlanLineModel

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            if model.showsCreditsSymbol {
                Image(systemName: "creditcard")
                    .font(Typo.caption)
                    .foregroundStyle(Tk.textColor(model.tone))
                    .accessibilityHidden(true)
            }
            Text(model.text)
                .font(Typo.meta)
                .foregroundStyle(Tk.textColor(model.tone))
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// "41%" "5-hour" [bar with a tick at the pause level] "resets 2:00 pm". The number leads; it turns amber / red only
/// from 70 % / 90 %, and the window's name is always next to it. One VoiceOver element reads the whole line.
private struct MeterRowView: View {
    let model: AccountMeterModel

    var body: some View {
        HStack(spacing: 8) {
            Text(model.percentText)
                .font(Typo.name)
                .foregroundStyle(model.tone == .neutral ? Tk.text : Tk.textColor(model.tone))
                .frame(width: 40, alignment: .trailing)
            Text(model.window)
                .font(Typo.meta)
                .foregroundStyle(Tk.text2)
                .frame(width: 44, alignment: .leading)
            LimitMeter(fraction: model.fraction, tone: model.tone, pauseAt: model.pauseAt, width: 120)
            Text(model.resetText)
                .font(Typo.meta)
                .foregroundStyle(Tk.text3)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(model.spoken))
    }
}

// MARK: - Sessions

/// A list of session rows (needs you and working first) and, when there are idle ones, a fold "3 idle".
private struct SessionList: View {
    let active: [SessionRowModel]
    let idle: [SessionRowModel]
    /// The fold's key in `PanelUIState.nowOpen` after "idle:" (the card id, or "other").
    let idleKey: String
    let idleOpen: Bool
    let idleTitle: String
    let vm: NowViewModel

    var body: some View {
        VStack(spacing: 0) {
            DividedList(items: active) { row in
                SessionRowView(model: row, vm: vm)
                    .keelTransition(.listItem)
            }
            if !idle.isEmpty {
                if !active.isEmpty { Hairline() }
                DisclosureRow(title: idleTitle, expanded: idleOpen, leading: .hollowDot) {
                    vm.toggleOpen("idle:" + idleKey)
                }
                if idleOpen {
                    VStack(spacing: 0) {
                        Hairline()
                        DividedList(items: idle) { row in
                            SessionRowView(model: row, vm: vm)
                                .keelTransition(.listItem)
                        }
                    }
                    .keelTransition(.reveal)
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

/// A permission request: who asks and what for, the command in full (monospaced, never clipped), and three
/// choices. Allow is primary, Deny secondary, "Answer in terminal" a text button (it also jumps to the terminal).
/// Allow is there only when ALL of it is on screen (KeelCore `AskRules.visibility(detail:)`): a command cut at 300
/// characters or with more lines than shown, or with hidden characters (shown as "<U+202E>" markers), gets a line
/// that says why and only Deny and "Answer in terminal". `answerAsk` refuses such an Allow as well.
private struct AskRowView: View {
    let model: AskRowModel
    let onAllow: () -> Void
    let onDeny: () -> Void
    let onTerminal: () -> Void

    private var visibility: AskVisibility { AskRules.visibility(detail: model.detail) }
    private var canAllow: Bool { visibility == .whole }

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
                            // With Allow every line is shown (at most 300 characters and 8 lines); without it the
                            // start is enough.
                            .lineLimit(canAllow ? nil : AskRules.maxLinesInKeel)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let caption = AskRules.caption(for: visibility, isCommand: model.monospaced) {
                        Text(caption)
                            .font(Typo.meta)
                            .foregroundStyle(Tk.text2)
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
                if canAllow {
                    Button(AskText.allow, action: onAllow)
                        .buttonStyle(KeelButtonStyle(kind: .primary))
                }
            }
        }
        .padding(Sp.rowH)
        .accessibilityElement(children: .contain)
    }
}

/// The memory pause: icon tile, who and why, and a Resume now button. Quiet like every other row; the words carry
/// the meaning ("Agents paused" over "Memory is very tight. They carry on…"), there is no state colour. The title is
/// short so it never truncates beside the button at 380 pt; the line under it wraps to at most three lines.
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
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button(model.action, action: onResume)
                .buttonStyle(KeelButtonStyle(kind: .secondary))
                // Resume now keeps its full width; the words beside it wrap instead.
                .fixedSize()
        }
        .padding(Sp.rowH)
    }
}

/// One session: state dot, "name \u{00B7} state word", a branch-and-age line, and a trailing column (84 pt) with what the
/// conversation has used against its budget, the context bar, or Jump (needs you) / Resume (budget pause).
/// There are no nested buttons: the left part is one button that jumps to the session's terminal; Jump and Resume
/// are their own buttons beside it. Needs-you rows sit on a soft amber background. Idle rows are quieter and hollow.
private struct SessionRowView: View {
    let model: SessionRowModel
    let vm: NowViewModel

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Button(action: { vm.jump(pid: model.pid) }) {
                HStack(spacing: 10) {
                    dot
                    VStack(alignment: .leading, spacing: 2) {
                        headline
                            .lineLimit(1)
                        Text(model.subtitle)
                            .font(Typo.meta)
                            .foregroundStyle(model.dot == .idle ? Tk.text3 : Tk.text2)
                            // What a session asked for is never cut with "\u{2026}": it wraps to 3 lines.
                            .lineLimit(model.dot == .needsYou ? 3 : 2)
                            .fixedSize(horizontal: false, vertical: true)
                        // One extra line at most: a stuck subagent, else using tokens fast, else the subagents at work.
                        // Words as well as colour: "may be stuck", "fast" and "runs out" are in the text itself.
                        if let line = model.extraLine {
                            Text(line.text)
                                .font(Typo.meta)
                                .foregroundStyle(line.tone == .neutral ? Tk.text3 : Tk.textColor(line.tone))
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.leading, Sp.rowH)
                .padding(.vertical, Sp.rowV)
                .frame(maxWidth: .infinity, alignment: .leading)
                // Hit area rule: the whole padded area, including the transparent gaps, is clickable.
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(model.help)
            .accessibilityLabel(Text(accessibilityText))
            .accessibilityHint(Text("Brings its terminal to the front"))

            if hasTrailing {
                trailing
                    .frame(width: 84, alignment: .trailing)
                    .padding(.trailing, Sp.rowH)
            }
        }
        .background(model.dot == .needsYou ? Tk.warnSoft : Color.clear)
        // A state change (Working, Needs you, a subagent that may be stuck) crossfades the dot, the word, the colour
        // and the amber background in 150 ms instead of snapping. Nothing else on the row animates.
        .animation(Motion.fade, value: model.dot)
        .animation(Motion.fade, value: model.subagentStuck)
        // The burn line arrives, turns red or leaves the same way (150 ms crossfade).
        .animation(Motion.fade, value: model.burnTone)
        .accessibilityElement(children: .contain)
    }

    private var hasTrailing: Bool {
        model.dot == .needsYou || model.budgetPauseId != nil || model.amountText != nil || model.contextText != nil
    }

    /// What VoiceOver reads for the jump button: name, state word, what it asked for, amount, context.
    private var accessibilityText: String {
        var parts = [model.name, model.statusWord, model.subtitle]
        if let line = model.extraLine?.text { parts.append(line) }
        parts.append(contentsOf: model.subagentDetails)
        if let amount = model.amountText { parts.append(amount) }
        if let context = model.contextText { parts.append(context) }
        if model.budgetPauseId != nil { parts.append("Paused for its budget") }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// "api \u{00B7} Needs you": the state word follows the name, in the state colour for "Needs you".
    private var headline: Text {
        let name = Text(model.name)
            .font(Typo.name)
            .foregroundColor(model.dot == .idle ? Tk.text2 : Tk.text)
        if model.dot == .needsYou {
            return name + Text(" \u{00B7} \(model.statusWord)").font(Typo.name).foregroundColor(Tk.warnText)
        }
        return name + Text(" \u{00B7} \(model.statusWord)").font(Typo.body).foregroundColor(Tk.text3)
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
        VStack(alignment: .trailing, spacing: 4) {
            if model.dot == .needsYou {
                Button("Jump") { vm.jump(pid: model.pid) }
                    .buttonStyle(KeelButtonStyle(kind: model.jumpIsPrimary ? .primary : .secondary))
                    .accessibilityLabel(Text("Jump to \(model.name)"))
            } else if let pauseId = model.budgetPauseId {
                Pill(text: "Paused", tone: .warn)
                Button("Resume") { vm.resumePause(id: pauseId) }
                    .buttonStyle(KeelButtonStyle(kind: .secondary))
                    .help("Let this conversation carry on. Then send the agent a message to continue.")
                    .accessibilityLabel(Text("Resume \(model.name)"))
            } else if let amount = model.amountText {
                Text(amount)
                    .font(Typo.meta)
                    .foregroundStyle(model.amountTone == .neutral ? Tk.text2 : Tk.textColor(model.amountTone))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if let fraction = model.amountFraction {
                    MiniBar(fraction: fraction, tone: model.amountTone, width: 64)
                }
            }
            if model.dot != .needsYou, let context = model.contextText {
                Text(context)
                    .font(Typo.caption)
                    .foregroundStyle(model.contextTone == .neutral ? Tk.text3 : Tk.textColor(model.contextTone))
                    .lineLimit(1)
            }
        }
    }
}

/// One "Worth a look" line: icon tile, the amount and what it is, one line of why. The WHOLE row is one button
/// that opens the Memory or Cleanup tab. "Review" is only drawn (never a nested Button), so there is a single hit
/// target per row.
private struct WorthLookRowView: View {
    let model: WorthLookRowModel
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
                Text(model.button)
                    .font(Typo.label)
                    .foregroundStyle(Tk.text2)
                    .lineLimit(1)
            }
            .padding(Sp.rowH)
            // Hit area rule: the whole row, including the transparent gaps, is clickable.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(model.action == .cleanup ? "Open the Cleanup tab" : "Open the Memory tab")
        .accessibilityLabel(Text(model.title + ", " + model.subtitle))
        .accessibilityHint(Text(model.action == .cleanup ? "Opens the Cleanup tab" : "Opens the Memory tab"))
    }
}
