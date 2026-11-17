// OnboardingView.swift
// Layer: UI / Onboarding. The first-launch introduction: the content of the normal menu bar panel the
// first time Keel opens. A header (mark, name, Skip), a thin six-part progress bar, then six short
// steps that advance by themselves every 5 seconds (about 30 s in all). While the pointer is over the panel or
// VoiceOver is running a step plays until it has arrived and then waits. Clicking a part of the bar jumps
// to that step. Along the bottom, under every step, the website's calm water with the boat rocking on it
// (OnboardingWater).
// The last step stays until Start. Back and Next are always shown. With Reduce motion on, nothing moves by
// itself: each step is shown whole and Next goes on.
//
// This is the one place in Keel that animates (docs/DECISIONS.md, "The first-launch introduction"). It is
// a TimelineView: on every frame the view asks OnboardingModel (KeelCore) what the state is at the
// current step-time and draws it, so every movement is a pure function of time with one easing curve.
// It stops redrawing a moment after the last step has settled, and nothing runs once the panel closes
// (the view tree is thrown away with it).
import SwiftUI
import KeelCore

struct OnboardingView: View {
    @ObservedObject var vm: OnboardingViewModel
    /// Which step, since when. Replaced only by a click; each frame works on `advanced(to:)` of it.
    @State private var playback: OnboardingPlayback
    /// True a moment after the last step finished moving: the timeline pauses and the last frame stays.
    @State private var idle = false
    /// The pointer is over the panel: the steps stop advancing (see `PauseHold`).
    @State private var hovering = false
    /// VoiceOver is running (read once when the introduction opens): the steps wait too.
    @State private var voiceOver: Bool
    /// Set while paused: from when, and for how long the clock may still run (a step finishes arriving, then holds).
    @State private var pause: PauseHold?

    /// A pause that began at `start` (real clock). The clock runs for `allowance` more seconds, then stands still.
    private struct PauseHold {
        let start: TimeInterval
        let allowance: TimeInterval
    }

    init(vm: OnboardingViewModel) {
        self.vm = vm
        _voiceOver = State(initialValue: vm.voiceOverRunning)
        _playback = State(initialValue: OnboardingPlayback(step: 0,
                                                           stepStart: Date().timeIntervalSinceReferenceDate,
                                                           reduceMotion: vm.reduceMotion))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            TimelineView(.animation(minimumInterval: nil, paused: idle || playback.reduceMotion)) { context in
                stepFrame(at: context.date.timeIntervalSinceReferenceDate)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Tk.bg)
        .onHover { hovering = $0 }
        // Runs on appear and whenever the pause flag flips (it hops to the main actor like PanelView does).
        .task(id: hovering || voiceOver) { await MainActor.run { pauseChanged(hovering || voiceOver) } }
        .task(id: playback) { await settleWhenDone() }
        .onAppear { vm.appeared() }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 6) {
            KeelMark()
                .fill(Tk.text)
                .frame(width: 15, height: 15)
                .accessibilityHidden(true)
            Text("Keel")
                .font(Typo.title)
                .foregroundStyle(Tk.text)
            Spacer(minLength: 0)
            TextButton(title: OnboardingModel.skipWord, action: {
                vm.skip(atStep: shownStep())
            })
        }
        .frame(height: 30)
        .padding(.top, 12)
        .padding(.horizontal, 16)
    }

    // MARK: - One frame

    /// The progress bar and the current step at real time `real`; while paused the clock stands still (or runs
    /// on only until the step has arrived).
    private func stepFrame(at real: TimeInterval) -> some View {
        let now = clockNow(real)
        let state = playback.advanced(to: now)
        let t = state.stepTime(at: now)
        return VStack(spacing: 0) {
            progressBar(state: state, now: now)
            OnboardingScene(vm: vm, step: state.step, t: t, isLast: state.isLast,
                            canGoBack: state.step > 0,
                            onBack: { go(to: shownStep() - 1) },
                            onNext: { go(to: shownStep() + 1) })
            // The website's calm water and boat along the bottom, under every step.
            OnboardingWater(time: now, moving: !state.reduceMotion)
        }
    }

    private func progressBar(state: OnboardingPlayback, now: TimeInterval) -> some View {
        HStack(spacing: 4) {
            ForEach(0..<OnboardingModel.stepCount, id: \.self) { segment in
                Button(action: { go(to: segment) }) {
                    ProgressSegment(fill: state.segmentFill(segment, at: now))
                        // Hit area rule: a 14 pt tall strip, not only the 2 pt line.
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Step \(segment + 1) of \(OnboardingModel.stepCount)")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }

    // MARK: - Pausing and moving

    private var realNow: TimeInterval { Date().timeIntervalSinceReferenceDate }

    /// The playback clock for real time `real`: the same while playing; while paused it runs only as far as
    /// the pause allows, so a step that is still arriving finishes arriving and then holds.
    private func clockNow(_ real: TimeInterval) -> TimeInterval {
        guard let pause = pause else { return real }
        return pause.start + min(real - pause.start, pause.allowance)
    }

    /// The step on screen right now (counted from 0).
    private func shownStep() -> Int {
        playback.advanced(to: clockNow(realNow)).step
    }

    /// A click on a progress segment, Back or Next: that step starts now. When paused it plays in and holds.
    private func go(to target: Int) {
        let real = realNow
        let moved = playback.jumped(to: target, at: real)
        playback = moved
        if pause != nil {
            pause = PauseHold(start: real, allowance: moved.holdAllowance(at: real))
        }
    }

    /// The pointer arrived or left, or VoiceOver is on. Leaving moves the step's start forward by the time the
    /// clock stood still, so the step goes on where it stopped.
    private func pauseChanged(_ paused: Bool) {
        let real = realNow
        if paused {
            guard pause == nil, !playback.reduceMotion else { return }
            pause = PauseHold(start: real, allowance: playback.holdAllowance(at: real))
        } else if let held = pause {
            let waited = max(real - held.start, 0)
            playback = playback.delayed(by: waited - min(waited, held.allowance))
            pause = nil
        }
    }

    // MARK: - Stopping the timeline

    /// Runs when the playback changes: waits for the last step to finish moving, then pauses the timeline
    /// so a panel left open on "You're set." costs nothing.
    private func settleWhenDone() async {
        await MainActor.run { idle = false }
        guard !playback.reduceMotion else { return }
        let stepsLeft = OnboardingModel.stepCount - 1 - playback.step
        let total = Double(stepsLeft + 1) * OnboardingModel.stepSeconds + 0.6
        let gone = Date().timeIntervalSinceReferenceDate - playback.stepStart
        let wait = max(total - gone, 0)
        try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
        if Task.isCancelled { return }
        await MainActor.run { idle = true }
    }
}

/// One part of the progress bar: a 2 pt track with a fill that grows from the left.
private struct ProgressSegment: View {
    let fill: Double

    var body: some View {
        Capsule()
            .fill(Tk.track)
            .frame(height: 2)
            .overlay(
                Capsule()
                    .fill(Tk.text)
                    .scaleEffect(x: CGFloat(max(fill, 0.0001)), y: 1, anchor: .leading)
            )
            .clipShape(Capsule())
    }
}
