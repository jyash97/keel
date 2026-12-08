// NowRows.swift
// Layer: UI / Now. The rows and small cards of the "Now" tab: the session list and its rows, the permission request
// row, the memory pause row, the "Worth a look" row and the two one-time notice cards (slept while working, lid
// check). Rendering only: every word comes from the models in NowModels.swift; taps call the closures or
// NowViewModel's intents. Motion and colour rules are the ones in NowView.swift's header.
import SwiftUI
import KeelCore

// MARK: - Sessions

/// A list of session rows (needs you and working first) and, when there are idle ones, a fold "3 idle".
struct SessionList: View {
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
struct SleepNoticeCard: View {
    let model: SleepNoticeCardModel
    let onDismiss: () -> Void
    let onLidMode: () -> Void

    var body: some View {
        RowGroup {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: Sp.tileGap) {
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
struct LidCheckCard: View {
    let model: LidCheckCardModel
    let onDismiss: () -> Void
    let onSettings: () -> Void

    var body: some View {
        RowGroup {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: Sp.tileGap) {
                    IconTile(systemName: "laptopcomputer")
                    VStack(alignment: .leading, spacing: 4) {
                        // "Lid check  ● Passed": the dot belongs to the verdict word (6 pt), the pair stands 8 pt
                        // from the title, all on one baseline.
                        HStack(alignment: .firstTextBaseline, spacing: Sp.buttonGap) {
                            Text(model.title)
                                .font(Typo.name)
                                .foregroundStyle(Tk.text)
                            DotLabel(textSize: Typo.labelSize) {
                                dot
                            } label: {
                                Text(model.word)
                                    .font(Typo.meta)
                                    .foregroundStyle(wordColor)
                            }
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
/// choices. Allow is primary, Deny secondary, "Answer in Cursor" / "Answer in iTerm2" (the app the agent runs in, from
/// the model; "Answer in terminal" when no session matched) a text button (it also jumps there).
/// Allow is there only when ALL of it is on screen (KeelCore `AskRules.visibility(of:)`, carried in the model): a
/// command cut at 300 characters or with more lines than shown, hidden characters (shown as "<U+202E>" markers), or a
/// request Keel shows only in part (a file edit, a web fetch, an MCP tool: decision 10) gets a line that says why, and
/// then "Answer in terminal" is the primary button, with Deny. `answerAsk` refuses such an Allow as well.
struct AskRowView: View {
    let model: AskRowModel
    let onAllow: () -> Void
    let onDeny: () -> Void
    let onTerminal: () -> Void

    private var visibility: AskVisibility { model.visibility }
    private var canAllow: Bool { visibility == .whole }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: Sp.tileGap) {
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
                    if let caption = model.caption {
                        Text(caption)
                            .font(Typo.meta)
                            .foregroundStyle(Tk.text2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                if canAllow {
                    TextButton(title: model.answerLabel, action: onTerminal)
                }
                Spacer(minLength: 0)
                Button(AskText.deny, action: onDeny)
                    .buttonStyle(KeelButtonStyle(kind: .secondary))
                if canAllow {
                    Button(AskText.allow, action: onAllow)
                        .buttonStyle(KeelButtonStyle(kind: .primary))
                } else {
                    // Keel can't show all of it, so the answer belongs where all of it is (decision 10).
                    Button(model.answerLabel, action: onTerminal)
                        .buttonStyle(KeelButtonStyle(kind: .primary))
                }
            }
        }
        .padding(Sp.rowH)
        .accessibilityElement(children: .contain)
    }
}

/// One line about what keeps Keel from telling the person an agent needs them: a warning symbol, what is wrong in one
/// short title, why in one sentence, the fix as a text button, and (for the notifications line only) a close button.
/// Amber words, as every warning in Keel: the symbol is hidden from VoiceOver, the words say it all.
struct NoticeLineView: View {
    let model: NowNoticeLineModel
    let onAction: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle")
                .font(Typo.caption)
                .foregroundStyle(Tk.textColor(.warn))
                .padding(.top, 2)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(model.title)
                    .font(Typo.name)
                    .foregroundStyle(Tk.textColor(.warn))
                    .fixedSize(horizontal: false, vertical: true)
                Text(model.message)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text2)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                if let title = model.buttonTitle {
                    TextButton(title: title, action: onAction)
                }
            }
            Spacer(minLength: 0)
            if model.canDismiss {
                IconButton(systemName: "xmark", help: "Don't show this again", isDestructive: false, action: onDismiss)
            }
        }
        .padding(Sp.rowH)
        .accessibilityElement(children: .contain)
    }
}

/// The memory pause: icon tile, who and why, and a Resume now button. Quiet like every other row; the words carry
/// the meaning ("Agents paused" over "Memory is very tight. They carry on…"), there is no state colour. The title is
/// short so it never truncates beside the button at 380 pt; the line under it wraps to at most three lines.
struct LimitPauseRowView: View {
    let model: LimitPauseRowModel
    let onResume: () -> Void

    var body: some View {
        HStack(spacing: Sp.tileGap) {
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

/// One session: state dot, "name \u{00B7} state word", a branch-and-age line, and a trailing column (at least 84 pt) with
/// what the conversation has used against its budget, the context bar, or the jump button (needs you: "Jump", "Open
/// Cursor", "Switch to Warp") / Resume (budget pause). There are no nested buttons: the left part is one button that
/// jumps to the session (KeelCore `JumpTargetRules`); the jump button and Resume are their own buttons beside it. A
/// session with nothing to jump to (its app let go of it) is not a button at all: it says so on a line of its own, and
/// the tooltip says why. Needs-you rows sit on a soft amber background. Idle rows are quieter and hollow.
struct SessionRowView: View {
    let model: SessionRowModel
    let vm: NowViewModel

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            if model.canJump {
                Button(action: { vm.jump(pid: model.pid) }) {
                    leading
                }
                .buttonStyle(.plain)
                .help(model.help)
                .accessibilityLabel(Text(accessibilityText))
                .accessibilityHint(Text(model.jumpHint))
            } else {
                leading
                    .help(model.help)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(accessibilityText))
            }

            if hasTrailing {
                trailing
                    .frame(minWidth: 84, alignment: .trailing)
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

    /// The dot, the name and state word, the subtitle and the extra lines: the jump button's content, or the plain row.
    private var leading: some View {
        HStack(spacing: 0) {
            // The dot is the row's leading column (10 pt to the text, like the "3 idle" fold) and sits on the
            // name's capital letters, so it stays beside the first line when the row wraps to three.
            DotLabel(textSize: Typo.bodySize, spacing: Sp.leadGap) {
                dot
            } label: {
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
                    // Nothing to jump to: "Detached from Cursor · nothing to jump to". Quiet; the tooltip says why.
                    if let line = model.noTargetLine {
                        Text(line)
                            .font(Typo.meta)
                            .foregroundStyle(Tk.text3)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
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

    private var hasTrailing: Bool {
        if model.dot == .needsYou && model.jumpLabel != nil { return true }
        return model.budgetPauseId != nil || model.amountText != nil
            || (model.dot != .needsYou && model.contextText != nil)
    }

    /// What VoiceOver reads for the jump button: name, state word, what it asked for, amount, context.
    private var accessibilityText: String {
        var parts = [model.name, model.statusWord, model.subtitle]
        if let line = model.extraLine?.text { parts.append(line) }
        if let line = model.noTargetLine { parts.append(line) }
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
            if model.dot == .needsYou, let label = model.jumpLabel {
                Button(label) { vm.jump(pid: model.pid) }
                    .buttonStyle(KeelButtonStyle(kind: model.jumpIsPrimary ? .primary : .secondary))
                    // "Open Cursor" and "Switch to Warp" keep their full width; the words beside them wrap instead.
                    .fixedSize()
                    .help(model.help)
                    .accessibilityLabel(Text(model.jumpSpoken ?? label))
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
struct WorthLookRowView: View {
    let model: WorthLookRowModel
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Sp.tileGap) {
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
