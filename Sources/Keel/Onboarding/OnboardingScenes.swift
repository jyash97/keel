// OnboardingScenes.swift
// Layer: UI / Onboarding. The six steps of the introduction, each a pure drawing of "what is on screen
// at step-time t" (the numbers and words come from OnboardingModel in KeelCore). Nothing here keeps state
// or starts anything; the only live things are the Start / Next / Turn on buttons and the usage stats switch.
//
//   1 Meet Keel          the mark draws in, then six chips name what is coming
//   2 Your limits        a usage bar (the real 5-hour number, else a sample) with a marker at the pause line
//   3 Needs you          one example session row that turns to "Needs you", with Jump
//   4 Clean up           three example rows that tick to "Stopped"
//   5 A few more things  three one-line rows with an SF Symbol
//   6 You're set         the ready line, a "Show limits and status" row, the usage stats switch and Start
//
// Colour: neutral, plus amber for "needs you" and green for "done" (the same tokens as the rest of Keel).
// Steps 3 and 4 are labelled "Example" because their rows are made up: nothing on this Mac is stopped.
import SwiftUI
import KeelCore

/// The type sizes of the introduction that the app's own scale does not have (a 20 pt step title).
private enum Intro {
    static let title = Font.system(size: 20, weight: .semibold)
    static let sceneTop: CGFloat = 24
    /// Space between the words of a step and its picture.
    static let gap: CGFloat = 24
}

/// One step: the envelope (fade, rise), the content for the step and the bottom bar.
struct OnboardingScene: View {
    @ObservedObject var vm: OnboardingViewModel
    let step: Int
    /// Seconds into the step (`OnboardingModel.settled` when nothing moves).
    let t: TimeInterval
    let isLast: Bool
    /// Back and Next are always there (not only with Reduce motion): the steps move by themselves, but the
    /// person decides when to go on or back.
    let canGoBack: Bool
    let onBack: () -> Void
    let onNext: () -> Void

    var body: some View {
        let copy = vm.copy(step: step)
        return VStack(alignment: .leading, spacing: 0) {
            content(copy: copy)
            Spacer(minLength: 0)
            bottomBar
        }
        .padding(.horizontal, 20)
        .padding(.top, Intro.sceneTop)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .opacity(OnboardingModel.sceneOpacity(t, isLast: isLast))
        .offset(y: CGFloat(OnboardingModel.sceneOffset(t, isLast: isLast)))
        // Usage stats: the step on screen (the view model sends each step once per showing).
        // (`.task(id:)` runs on appear and whenever the step changes; it hops to the main actor like PanelView.)
        // Each step's title is also said to VoiceOver (the picture changes by itself).
        .task(id: step) {
            await MainActor.run {
                vm.stepShown(step)
                vm.announce(vm.copy(step: step).title)
            }
        }
    }

    @ViewBuilder
    private func content(copy: OnboardingModel.Copy) -> some View {
        switch step {
        case 0: MeetScene(copy: copy, t: t)
        case 1: LimitScene(copy: copy, t: t, reading: vm.limitReading, limit: vm.limit)
        case 2: NeedsScene(copy: copy, t: t)
        case 3: CleanScene(copy: copy, t: t)
        case 4: MoreScene(copy: copy, t: t)
        default: ReadyScene(copy: copy)
        }
    }

    /// The last step ends with the stats switch (when this build has one) and Start; the earlier steps end
    /// with Back and Next. Back is left out on the first step.
    @ViewBuilder
    private var bottomBar: some View {
        if isLast {
            let shown = OnboardingModel.readyBarReveal(t)
            VStack(alignment: .leading, spacing: 12) {
                connectRow
                if OnboardingModel.showsStatsSwitch(step: step, hasAnalytics: vm.showsStatsSwitch) {
                    statsSwitchRow
                }
                HStack {
                    backButton
                    Spacer(minLength: 0)
                    Button(action: { vm.start() }) { Text(OnboardingModel.startWord) }
                        .buttonStyle(KeelButtonStyle(kind: .primary))
                }
            }
            .opacity(shown)
            .offset(y: CGFloat(OnboardingModel.revealOffset(shown)))
        } else {
            HStack {
                backButton
                Spacer(minLength: 0)
                Button(action: onNext) { Text(OnboardingModel.nextWord) }
                    .buttonStyle(KeelButtonStyle(kind: .secondary))
            }
        }
    }

    /// "Back" (a quiet button); nothing on the first step.
    @ViewBuilder
    private var backButton: some View {
        if canGoBack {
            Button(action: onBack) { Text(OnboardingModel.backWord) }
                .buttonStyle(KeelButtonStyle(kind: .ghost))
        }
    }

    /// Above the stats switch: "Show limits and status" with Turn on (its confirm card comes first), or, once the
    /// current account is connected, a quiet line with a check. Nothing when there is no Claude Code profile.
    @ViewBuilder
    private var connectRow: some View {
        switch vm.connectRow {
        case .hidden:
            EmptyView()
        case .offer:
            HStack(spacing: 12) {
                Text(OnboardingModel.connectTitle)
                    .font(Typo.body)
                    .foregroundStyle(Tk.text)
                Spacer(minLength: 8)
                Button(action: { vm.connectClaude() }) { Text(OnboardingModel.connectWord) }
                    .buttonStyle(KeelButtonStyle(kind: .secondary))
            }
        case .connected(let account):
            HStack(spacing: 6) {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Tk.goodFill)
                    .accessibilityHidden(true)
                Text(OnboardingModel.connectedLine(account: account))
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text2)
                Spacer(minLength: 0)
            }
        }
    }

    /// "Share anonymous usage stats", off by default, with one quiet line. Start applies it.
    private var statsSwitchRow: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(vm.statsSwitchTitle)
                    .font(Typo.body)
                    .foregroundStyle(Tk.text)
                Text(vm.statsSwitchCaption)
                    .font(Typo.caption)
                    .foregroundStyle(Tk.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Switch(isOn: vm.statsSwitchOn, label: vm.statsSwitchTitle, onChange: { vm.setStatsSwitch($0) })
        }
    }
}

// MARK: - The words of each step

/// "01 / 06", the title and the sentence. Step 1 brings the label with the title and the sentence in
/// at different moments (`titleReveal`, `bodyReveal`); the other steps show them with the scene. A step
/// with no sentence (step 5) shows only the label and the title.
private struct StepText: View {
    let copy: OnboardingModel.Copy
    var titleReveal: Double = 1
    var bodyReveal: Double = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text(copy.eyebrow)
                    .font(Typo.monoSmall)
                    .foregroundStyle(Tk.text3)
                    .padding(.bottom, 8)
                Text(copy.title)
                    .font(Intro.title)
                    .tracking(-0.3)
                    .foregroundStyle(Tk.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .opacity(titleReveal)
            .offset(y: CGFloat(OnboardingModel.revealOffset(titleReveal)))
            if !copy.body.isEmpty {
                Text(copy.body)
                    .font(Typo.body)
                    .lineSpacing(4)
                    .foregroundStyle(Tk.text2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
                    .opacity(bodyReveal)
                    .offset(y: CGFloat(OnboardingModel.revealOffset(bodyReveal)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The small grey "Example" (or "Your usage now") label above a picture.
private struct PictureLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Typo.monoSmall)
            .foregroundStyle(Tk.text3)
            .padding(.bottom, 6)
    }
}

// MARK: - Step 1: Meet Keel

private struct MeetScene: View {
    let copy: OnboardingModel.Copy
    let t: TimeInterval

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            mark
                .frame(maxWidth: .infinity)
                .frame(height: 150)
            StepText(copy: copy,
                     titleReveal: OnboardingModel.reveal(t, at: OnboardingModel.Mark.titleAt),
                     bodyReveal: OnboardingModel.reveal(t, at: OnboardingModel.Mark.bodyAt))
            chips
                .padding(.top, Intro.gap)
        }
    }

    /// The mark drawing itself (outline of each part, then the fill) with a hairline waterline below it.
    private var mark: some View {
        let stroke = OnboardingModel.Mark.stroke(t)
        let strokeOpacity = OnboardingModel.Mark.strokeOpacity(t)
        let fill = OnboardingModel.Mark.fill(t)
        let waterline = OnboardingModel.Mark.waterline(t)
        return ZStack {
            ZStack {
                ForEach(0..<4, id: \.self) { index in
                    KeelMark(part: index)
                        .trim(from: 0, to: CGFloat(stroke))
                        .stroke(Tk.text, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                        .opacity(strokeOpacity)
                }
                KeelMark()
                    .fill(Tk.text)
                    .opacity(fill)
            }
            .frame(width: 80, height: 80)
            Rectangle()
                .fill(LinearGradient(colors: [Color.clear, Tk.text3, Color.clear],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(width: 200, height: 1)
                .scaleEffect(x: CGFloat(max(waterline, 0.0001)), y: 1)
                .offset(y: 4)
        }
        .accessibilityHidden(true)
    }

    /// Six chips in one row; when the panel is too narrow for that, two rows of three.
    private var chips: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                ForEach(0..<6, id: \.self) { index in chip(index) }
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    ForEach(0..<3, id: \.self) { index in chip(index) }
                }
                HStack(spacing: 6) {
                    ForEach(3..<6, id: \.self) { index in chip(index) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func chip(_ index: Int) -> some View {
        let shown = OnboardingModel.Chips.reveal(t, index: index)
        return Pill(text: OnboardingModel.Chips.words[index])
            .fixedSize()
            .opacity(shown)
            .offset(y: CGFloat(OnboardingModel.revealOffset(shown)))
    }
}

// MARK: - Step 2: your limits

private struct LimitScene: View {
    let copy: OnboardingModel.Copy
    let t: TimeInterval
    let reading: OnboardingModel.LimitReading
    let limit: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            StepText(copy: copy)
            VStack(alignment: .leading, spacing: 0) {
                PictureLabel(text: reading.label)
                meterCard
            }
            .padding(.top, Intro.gap)
        }
    }

    private var meterCard: some View {
        let marker = OnboardingModel.Meter.marker(t)
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(reading.title)
                    .font(Typo.name)
                    .foregroundStyle(Tk.text)
                Spacer(minLength: 0)
                Text(reading.percentText)
                    .font(Typo.section)
                    .foregroundStyle(Tk.text)
                    .opacity(OnboardingModel.Meter.number(t))
            }
            meter(marker: marker)
                .padding(.top, 12)
            HStack {
                Text("0%")
                Spacer(minLength: 0)
                Text(OnboardingModel.lineLabel(limit: limit))
                    .opacity(marker)
            }
            .font(Typo.monoSmall)
            .foregroundStyle(Tk.text3)
            .padding(.top, 8)
        }
        .padding(14)
        .background(Tk.raise)
        .clipShape(RoundedRectangle(cornerRadius: Rad.group, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(reading.title), \(reading.percentText). \(OnboardingModel.lineLabel(limit: limit))."))
    }

    /// A 6 pt bar with a tick at the pause line. Neutral: the number and the label carry the meaning.
    private func meter(marker: Double) -> some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let percent = OnboardingModel.Meter.fill(t, percent: reading.percent)
            let fill = width * CGFloat(min(max(percent, 0), 100) / 100)
            let tick = width * CGFloat(OnboardingModel.limit(from: limit)) / 100
            ZStack(alignment: .leading) {
                Capsule().fill(Tk.raise2)
                Capsule().fill(Tk.text2).frame(width: fill)
            }
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(Tk.warnFill)
                    .frame(width: 1.5, height: 14)
                    .offset(x: tick - 0.75)
                    .opacity(marker)
            }
        }
        .frame(height: 6)
    }
}

// MARK: - Step 3: an agent needs you

/// One example session row, drawn like the Now tab's: a dot, "api · Working" that becomes "api · Needs you"
/// on a soft amber background, and a Jump label (only drawn, like the real one: the row is the button there).
private struct NeedsScene: View {
    let copy: OnboardingModel.Copy
    let t: TimeInterval

    var body: some View {
        let shown = OnboardingModel.Needs.row(t)
        return VStack(alignment: .leading, spacing: 0) {
            StepText(copy: copy)
            VStack(alignment: .leading, spacing: 0) {
                PictureLabel(text: OnboardingModel.exampleLabel)
                RowGroup { sessionRow }
            }
            .padding(.top, Intro.gap)
            .opacity(shown)
            .offset(y: CGFloat(OnboardingModel.revealOffset(shown)))
        }
    }

    private var sessionRow: some View {
        let needs = OnboardingModel.Needs.needs(t)
        return HStack(spacing: 10) {
            ZStack {
                StatusDot(color: Tk.goodFill).opacity(1 - needs)
                StatusDot(color: Tk.warnFill).opacity(needs)
            }
            VStack(alignment: .leading, spacing: 2) {
                ZStack(alignment: .leading) {
                    headline(word: OnboardingModel.Needs.workingWord, needsYou: false).opacity(1 - needs)
                    headline(word: OnboardingModel.Needs.needsWord, needsYou: true).opacity(needs)
                }
                .lineLimit(1)
                ZStack(alignment: .leading) {
                    Text(OnboardingModel.Needs.workingDetail).opacity(1 - needs)
                    Text(OnboardingModel.Needs.needsDetail).opacity(needs)
                }
                .font(Typo.meta)
                .foregroundStyle(Tk.text2)
                .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(OnboardingModel.Needs.jumpWord)
                .font(Typo.label)
                .foregroundStyle(Tk.primaryLabel)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(RoundedRectangle(cornerRadius: Rad.compact, style: .continuous).fill(Tk.text))
                .opacity(needs)
        }
        .padding(.horizontal, Sp.rowH)
        .padding(.vertical, Sp.rowV)
        .background(Tk.warnSoft.opacity(needs))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(OnboardingModel.Needs.accessibilityText))
    }

    /// "api · Needs you": the state word follows the name, in amber for "Needs you" (same as the Now tab).
    private func headline(word: String, needsYou: Bool) -> Text {
        let name = Text(OnboardingModel.Needs.name)
            .font(Typo.name)
            .foregroundColor(Tk.text)
        if needsYou {
            return name + Text(" \u{00B7} \(word)").font(Typo.name).foregroundColor(Tk.warnText)
        }
        return name + Text(" \u{00B7} \(word)").font(Typo.body).foregroundColor(Tk.text3)
    }
}

// MARK: - Step 4: clean up

private struct CleanScene: View {
    let copy: OnboardingModel.Copy
    let t: TimeInterval

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            StepText(copy: copy)
            VStack(alignment: .leading, spacing: 0) {
                PictureLabel(text: OnboardingModel.exampleLabel)
                rows
                freed
                    .padding(.top, 12)
            }
            .padding(.top, Intro.gap)
        }
    }

    private var rows: some View {
        RowGroup {
            ForEach(Array(OnboardingModel.exampleRows.enumerated()), id: \.offset) { index, row in
                if index > 0 { Hairline() }
                ExampleRowView(row: row, stopped: OnboardingModel.rowStopped(t, row: index))
            }
        }
    }

    /// "Freed" and the running total, which cross-fades as each row stops.
    private var freed: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(OnboardingModel.freedLabel)
                .font(Typo.meta)
                .foregroundStyle(Tk.text3)
            Spacer(minLength: 0)
            ZStack(alignment: .trailing) {
                ForEach(Array(OnboardingModel.freedTexts.enumerated()), id: \.offset) { index, text in
                    Text(text)
                        .font(Typo.section)
                        .foregroundStyle(Tk.text)
                        .opacity(OnboardingModel.freedOpacity(t, index: index))
                }
            }
            .frame(width: 80, height: 18, alignment: .trailing)
        }
    }
}

/// One example row: a dot that turns into a green check, the name, and the size that turns into "Stopped".
private struct ExampleRowView: View {
    let row: OnboardingModel.ExampleRow
    /// 0 = still running, 1 = stopped.
    let stopped: Double

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(Tk.text3)
                    .frame(width: 8, height: 8)
                    .opacity(1 - stopped)
                CheckMark()
                    .stroke(Tk.goodFill, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                    .frame(width: 12, height: 12)
                    .opacity(stopped)
            }
            .frame(width: 14, height: 14)
            VStack(alignment: .leading, spacing: 0) {
                Text(row.name)
                    .font(Typo.name)
                    .foregroundStyle(stopped > 0.5 ? Tk.text3 : Tk.text)
                Text(row.detail)
                    .font(Typo.monoSmall)
                    .foregroundStyle(Tk.text3)
            }
            Spacer(minLength: 0)
            ZStack(alignment: .trailing) {
                Text(row.size)
                    .foregroundStyle(Tk.text2)
                    .opacity(1 - stopped)
                Text(OnboardingModel.stoppedWord)
                    .foregroundStyle(Tk.text3)
                    .opacity(stopped)
            }
            .font(Typo.meta)
            .frame(width: 64, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}

/// The check mark of a finished row (12 x 12).
private struct CheckMark: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width / 12
        let h = rect.height / 12
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + 2.5 * w, y: rect.minY + 6.2 * h))
        path.addLine(to: CGPoint(x: rect.minX + 4.8 * w, y: rect.minY + 8.5 * h))
        path.addLine(to: CGPoint(x: rect.minX + 9.5 * w, y: rect.minY + 3.5 * h))
        return path
    }
}

// MARK: - Step 5: a few more things

private struct MoreScene: View {
    let copy: OnboardingModel.Copy
    let t: TimeInterval

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            StepText(copy: copy)
            RowGroup {
                ForEach(Array(OnboardingModel.moreRows.enumerated()), id: \.offset) { index, row in
                    moreRow(row, shown: OnboardingModel.moreReveal(t, index: index))
                }
            }
            .padding(.top, Intro.gap)
        }
    }

    private func moreRow(_ row: OnboardingModel.MoreRow, shown: Double) -> some View {
        HStack(spacing: 12) {
            IconTile(systemName: row.symbol)
            Text(row.text)
                .font(Typo.body)
                .foregroundStyle(Tk.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(Sp.rowH)
        .opacity(shown)
        .offset(y: CGFloat(OnboardingModel.revealOffset(shown)))
    }
}

// MARK: - Step 6: you're set

/// Only the words: the stats switch and Start are the bottom bar of the scene.
private struct ReadyScene: View {
    let copy: OnboardingModel.Copy

    var body: some View {
        StepText(copy: copy)
    }
}
