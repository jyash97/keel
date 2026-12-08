// NowAccountCard.swift
// Layer: UI / Now. One account card of the "Now" tab (AccountCardView): the header with the menu bar's badge, the
// pause note, the two meter lines (MeterRowView) and the plan line (PlanLineView), the shared pause-level and budget
// menus, the daily usage chart and, under a hairline, the account's own sessions (SessionList, NowRows.swift).
// Rendering only: every word comes from AccountCardModel (NowModels.swift); taps call NowViewModel's intents.
import SwiftUI
import KeelCore

// MARK: - Account card

/// One account: a header (badge, colour dot with two or more accounts, name; Paused and Resume while its limit pause
/// holds), the two meter
/// lines, one line of controls (pause level and budget, written as a sentence; only on the first card of each tool,
/// because every account shares them), the daily usage and, under a hairline, the account's own sessions. A Claude
/// account whose limits are not connected shows its hint and a "Turn on" button instead of meters and controls. When
/// Keel's status line does not run for the account, an amber hint says where and why, with "How to fix". An account Keel
/// knows is not signed in says so under the header, with "Sign in", instead of the hint.
struct AccountCardView: View {
    let model: AccountCardModel
    let vm: NowViewModel

    var body: some View {
        RowGroup {
            VStack(alignment: .leading, spacing: 0) {
                header
                // Keel knows this account is not signed in: said first, with the button that starts the sign-in.
                if let line = model.signIn { signInBlock(line) }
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
                // Its sessions that need you are in "Waiting for you" at the top: a count says so.
                if let note = model.waitingNote {
                    Hairline()
                    Text(note)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.warnText)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, Sp.rowH)
                        .padding(.vertical, Sp.rowV)
                }
                if !model.activeRows.isEmpty || !model.idleRows.isEmpty {
                    Hairline()
                    SessionList(active: model.activeRows, idle: model.idleRows, idleKey: model.id,
                                idleOpen: model.idleOpen, idleTitle: model.idleTitle, vm: vm)
                }
                // This account has no session; another one's run folded under "Other accounts": say where.
                if let line = model.sessionsElsewhere {
                    Hairline()
                    Text(line)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, Sp.rowH)
                        .padding(.vertical, Sp.rowV)
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: Sp.buttonGap) {
            // The same badge as in the menu bar, so "[W] 86%" up there is this card.
            AgentBadgeView(badge: model.badge)
            if let color = model.colorIndex {
                // "● Work": the account's dot and its name, like the header pill.
                DotLabel(textSize: Typo.bodySize) {
                    StatusDot(color: Tk.profileColor(color))
                } label: {
                    name
                }
            } else {
                name
            }
            Spacer(minLength: Sp.buttonGap)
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

    private var name: some View {
        Text(model.name)
            .font(Typo.name)
            .foregroundStyle(Tk.text)
            .lineLimit(1)
            .truncationMode(.tail)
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
                hintBlock(hint)
            }
            if model.showsControls { controls }
        }
        .padding(.horizontal, Sp.rowH)
        .padding(.bottom, Sp.rowV)
    }

    /// "Personal isn't signed in to Claude yet." and Sign in, at the top of the card: amber words with a warning symbol
    /// (the words say it all; the symbol is hidden from VoiceOver), like the status line hint.
    private func signInBlock(_ line: CardSignInModel) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle")
                .font(Typo.caption)
                .foregroundStyle(Tk.textColor(.warn))
                .accessibilityHidden(true)
            Text(line.text)
                .font(Typo.meta)
                .foregroundStyle(Tk.textColor(.warn))
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            TextButton(title: SignInText.button, action: { vm.signIn(line) })
                .help(line.help)
                .accessibilityLabel(Text(line.help))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Sp.rowH)
        .padding(.bottom, 8)
    }

    /// The hint under the meters, with its button ("Turn on", "Turn on again"). When Keel's status line is not running,
    /// the words are amber with a warning symbol (the words say it all; the symbol is hidden from VoiceOver), and
    /// "How to fix" unfolds one sentence on what to do.
    private func hintBlock(_ hint: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if model.hintIsWarning {
                    Image(systemName: "exclamationmark.triangle")
                        .font(Typo.caption)
                        .foregroundStyle(Tk.textColor(.warn))
                        .accessibilityHidden(true)
                }
                Text(hint)
                    .font(Typo.meta)
                    .foregroundStyle(model.hintIsWarning ? Tk.textColor(.warn) : Tk.text2)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                if let title = model.turnOnTitle {
                    TextButton(title: title, action: { vm.turnOnLimits(claudeDir: model.claudeDir) })
                }
                Spacer(minLength: 0)
            }
            if let detail = model.hintDetail {
                TextButton(title: model.hintDetailOpen ? StatusLineText.hideFix : StatusLineText.howToFix,
                           action: { vm.toggleOpen("fix:" + model.id) })
                if model.hintDetailOpen {
                    Text(detail)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text2)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
        }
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
struct PlanLineView: View {
    let model: PlanLineModel

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Sp.dotGap) {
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
struct MeterRowView: View {
    let model: AccountMeterModel

    var body: some View {
        // On one baseline: the 13 pt number and the 12 pt words would sit half a point apart if centred; the meter
        // sits on the middle of their capital letters.
        HStack(alignment: .firstTextBaseline, spacing: Sp.buttonGap) {
            Text(model.percentText)
                .font(Typo.name)
                .foregroundStyle(model.tone == .neutral ? Tk.text : Tk.textColor(model.tone))
                .lineLimit(1)
                .frame(width: 40, alignment: .trailing)
            Text(model.window)
                .font(Typo.meta)
                .foregroundStyle(Tk.text2)
                .lineLimit(1)
                .frame(width: 44, alignment: .leading)
            LimitMeter(fraction: model.fraction, tone: model.tone, pauseAt: model.pauseAt, width: 120)
                .centeredOnCapHeight(Typo.labelSize)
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
