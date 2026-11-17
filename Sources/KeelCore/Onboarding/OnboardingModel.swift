// OnboardingModel.swift
// Layer: KeelCore / Onboarding / rules (pure: numbers and words, no drawing, no clock of its own).
// The first-launch introduction: six short steps inside the menu bar panel, 5 seconds each (about 30 s in
// all), that advance by themselves (and wait while the pointer is over the panel or VoiceOver is running). This file is everything about them that can be tested:
//
//   - the words of each step (the pause line in step 2 is the person's real Session limits value);
//   - the timing of each step: when the mark draws, when a chip, a row or the meter arrives, when an
//     example row ticks to "Stopped";
//   - the numbers the pictures use (the 5-hour usage shown in step 2: the real one, else a sample);
//   - the progress bar (segment fill) and the playback state (which step, jumping, Next);
//   - the one easing curve every movement uses.
//
// The view (Sources/Keel/Onboarding) asks "what is the state at step-time t?" on every frame and draws
// it. Because the answer is a pure function of time, the same code serves the real playback, the
// reduce-motion version (t = `settled`: everything already in its final place) and the tests.
//
// For a React/TypeScript reader: a timeline keyed by `t`, like a Framer Motion sequence or a CSS
// @keyframes block, but written as functions so it can be unit tested.
import Foundation

public enum OnboardingModel {

    // MARK: - Shape of the whole thing

    /// 1 Meet Keel, 2 Limits, 3 Needs you, 4 Clean up, 5 More, 6 You're set.
    public static let stepCount = 6
    /// Each step lasts this long before the next one starts by itself.
    public static let stepSeconds: TimeInterval = 5.0
    /// The whole tour when nobody clicks: 6 x 5 s = 30 s.
    public static var totalSeconds: TimeInterval { Double(stepCount) * stepSeconds }
    /// A step-time that means "everything is shown, nothing is moving": Reduce motion, and the last step
    /// after it ended. Any `t` this large gives the final state of every function below.
    public static let settled: TimeInterval = 1000

    /// True for the last step (counted from 0); anything past the end counts as the last one.
    public static func isLast(step: Int) -> Bool {
        step >= stepCount - 1
    }

    /// The "Share anonymous usage stats" switch goes above Start, on the last step only, and only in a
    /// build that has usage stats at all.
    public static func showsStatsSwitch(step: Int, hasAnalytics: Bool) -> Bool {
        hasAnalytics && isLast(step: step)
    }

    // MARK: - One easing for all movement

    /// cubic-bezier(.2, .8, .2, 1): quick start, long soft landing, no overshoot (no bounce).
    public static func ease(_ x: Double) -> Double {
        if x <= 0 { return 0 }
        if x >= 1 { return 1 }
        // Find the curve parameter whose x equals the given x (x(t) rises steadily), then read y.
        var low = 0.0
        var high = 1.0
        for _ in 0..<40 {
            let mid = (low + high) / 2
            if bezier(mid, 0.2, 0.2) < x { low = mid } else { high = mid }
        }
        return bezier((low + high) / 2, 0.8, 1)
    }

    /// One coordinate of a cubic Bezier from 0 to 1 with control values `a` and `b`.
    static func bezier(_ t: Double, _ a: Double, _ b: Double) -> Double {
        let u = 1 - t
        return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t
    }

    /// 0 before `start`, 1 after `start + duration`, eased in between.
    public static func progress(_ t: TimeInterval, start: TimeInterval, duration: TimeInterval) -> Double {
        guard duration > 0 else { return t >= start ? 1 : 0 }
        return ease(min(max((t - start) / duration, 0), 1))
    }

    /// The same without easing (the progress bar fills at a constant speed).
    public static func linear(_ t: TimeInterval, start: TimeInterval, duration: TimeInterval) -> Double {
        guard duration > 0 else { return t >= start ? 1 : 0 }
        return min(max((t - start) / duration, 0), 1)
    }

    // MARK: - A step comes in and goes out

    /// A step fades in over 0.42 s while rising 6 pt, and (except the last) fades out over 0.28 s while
    /// moving up 4 pt, so the next one starts on a clear panel.
    public static let enterSeconds: TimeInterval = 0.42
    public static let exitSeconds: TimeInterval = 0.28
    public static let risePoints: Double = 6
    public static let exitPoints: Double = 4

    public static func sceneOpacity(_ t: TimeInterval, isLast: Bool) -> Double {
        if t >= settled { return 1 }
        let enter = progress(t, start: 0, duration: enterSeconds)
        if isLast { return enter }
        let exit = progress(t, start: stepSeconds - exitSeconds, duration: exitSeconds)
        return enter * (1 - exit)
    }

    /// Vertical offset in points (positive = lower on screen).
    public static func sceneOffset(_ t: TimeInterval, isLast: Bool) -> Double {
        if t >= settled { return 0 }
        let enter = progress(t, start: 0, duration: enterSeconds)
        var offset = (1 - enter) * risePoints
        if !isLast {
            offset -= progress(t, start: stepSeconds - exitSeconds, duration: exitSeconds) * exitPoints
        }
        return offset
    }

    /// A smaller piece (a line of text, a row) that arrives `start` seconds into the step: 0 ... 1.
    public static func reveal(_ t: TimeInterval, at start: TimeInterval) -> Double {
        progress(t, start: start, duration: enterSeconds)
    }

    /// The 5 pt rise that goes with a reveal.
    public static func revealOffset(_ revealed: Double) -> Double {
        (1 - revealed) * 5
    }

    // MARK: - Step 1: Meet Keel (the mark draws in, then six chips name what is coming)

    public enum Mark {
        /// The outline of the four parts is drawn from 0.2 s to 1.2 s.
        public static let strokeStart: TimeInterval = 0.2
        public static let strokeDuration: TimeInterval = 1.0
        /// The fill fades in over the last part of the drawing, from 1.08 s.
        public static let fillStart: TimeInterval = 1.08
        public static let fillDuration: TimeInterval = 0.45
        /// The outline goes away while the fill arrives (the fill is the same shape).
        public static let strokeFadeStart: TimeInterval = 1.33
        public static let strokeFadeDuration: TimeInterval = 0.2
        /// The hairline waterline under the mark extends from the middle.
        public static let waterlineStart: TimeInterval = 0.4
        public static let waterlineDuration: TimeInterval = 0.9
        /// The label and the title arrive at 0.8 s, the sentence at 1.1 s.
        public static let titleAt: TimeInterval = 0.8
        public static let bodyAt: TimeInterval = 1.1

        /// How much of each outline is drawn (the trim end): 0 ... 1.
        public static func stroke(_ t: TimeInterval) -> Double {
            OnboardingModel.progress(t, start: strokeStart, duration: strokeDuration)
        }

        public static func strokeOpacity(_ t: TimeInterval) -> Double {
            1 - OnboardingModel.linear(t, start: strokeFadeStart, duration: strokeFadeDuration)
        }

        public static func fill(_ t: TimeInterval) -> Double {
            OnboardingModel.progress(t, start: fillStart, duration: fillDuration)
        }

        /// Length of the waterline, 0 ... 1 of its full width.
        public static func waterline(_ t: TimeInterval) -> Double {
            OnboardingModel.progress(t, start: waterlineStart, duration: waterlineDuration)
        }
    }

    /// The six small chips under the sentence: what the next steps are about, in the order of the tour
    /// (Limits and Alerts, then Cleanup, then Awake, Accounts and Skills, which step 5 covers in one line each).
    public enum Chips {
        public static let words = ["Limits", "Alerts", "Cleanup", "Awake", "Accounts", "Skills"]
        /// The first chip arrives at 1.35 s, the others 0.1 s apart (the last one is in by 2.27 s).
        public static let firstAt: TimeInterval = 1.35
        public static let gap: TimeInterval = 0.1

        public static func arrivesAt(index: Int) -> TimeInterval {
            firstAt + Double(index) * gap
        }

        /// 0 ... 1: how far chip `index` has arrived.
        public static func reveal(_ t: TimeInterval, index: Int) -> Double {
            OnboardingModel.reveal(t, at: arrivesAt(index: index))
        }
    }

    // MARK: - Step 2: your limits (a usage bar with the pause line)

    public static let defaultLimit = 90

    /// The pause line shown: the user's Session limits value when it is a usable percent, else 90.
    public static func limit(from setting: Int) -> Int {
        (1...100).contains(setting) ? setting : defaultLimit
    }

    /// "pause at 90%": the label of the marker on the bar.
    public static func lineLabel(limit: Int) -> String {
        "pause at \(self.limit(from: limit))%"
    }

    /// The 5-hour usage the bar shows when Keel has not read any yet (a fresh install).
    public static let sampleLimitPercent: Double = 62

    /// What the bar in step 2 shows: whose 5-hour usage, how much, and the small label above it.
    public struct LimitReading: Equatable {
        /// "Claude \u{00B7} 5-hour limit" or "Codex \u{00B7} 5-hour limit".
        public let title: String
        /// "Example" for the sample, "Your usage now" for a real number.
        public let label: String
        /// 0 ... 100.
        public let percent: Double
        public let isSample: Bool

        /// "62%".
        public var percentText: String { "\(Int(percent.rounded()))%" }
    }

    /// The real reading (tool name and percent of the 5-hour window, as the menu bar shows them), or the
    /// sample when there is none: nil, an empty name or a number that is not finite.
    public static func limitReading(provider: String?, percent: Double?) -> LimitReading {
        if let provider = provider, !provider.isEmpty, let percent = percent, percent.isFinite {
            return LimitReading(title: "\(provider) \u{00B7} 5-hour limit", label: "Your usage now",
                                percent: min(max(percent, 0), 100), isSample: false)
        }
        return LimitReading(title: "Claude \u{00B7} 5-hour limit", label: exampleLabel,
                            percent: sampleLimitPercent, isSample: true)
    }

    public enum Meter {
        /// The bar fills (ease-out) over 1 s from 0.3 s; the percent number arrives with it.
        public static let fillStart: TimeInterval = 0.3
        public static let fillDuration: TimeInterval = 1.0
        /// The pause marker and its label arrive at 1.0 s, as the bar nears its end.
        public static let markerAt: TimeInterval = 1.0

        /// How full the bar is at `t`, in percent (0 ... `percent`).
        public static func fill(_ t: TimeInterval, percent: Double) -> Double {
            min(max(percent, 0), 100) * OnboardingModel.progress(t, start: fillStart, duration: fillDuration)
        }

        /// 0 ... 1: the marker and its label.
        public static func marker(_ t: TimeInterval) -> Double {
            OnboardingModel.reveal(t, at: markerAt)
        }

        /// 0 ... 1: the percent number.
        public static func number(_ t: TimeInterval) -> Double {
            OnboardingModel.reveal(t, at: fillStart)
        }
    }

    // MARK: - Step 3: an agent needs you

    /// One made-up session row that turns from "Working" to "Needs you", with a Jump button. The panel
    /// labels it "Example": nothing on this Mac is involved.
    public enum Needs {
        public static let name = "api"
        public static let workingWord = "Working"
        public static let needsWord = "Needs you"
        public static let jumpWord = "Jump"
        public static let workingDetail = "Claude Code \u{00B7} Terminal \u{00B7} 12 min"
        public static let needsDetail = "Waiting for approval to run a command"
        /// The row arrives at 0.3 s.
        public static let rowAt: TimeInterval = 0.3
        /// "Working" becomes "Needs you" (amber dot, soft amber row, Jump) from 1.0 s, over 0.3 s.
        public static let switchAt: TimeInterval = 1.0
        public static let switchSeconds: TimeInterval = 0.3

        public static func row(_ t: TimeInterval) -> Double {
            OnboardingModel.reveal(t, at: rowAt)
        }

        /// 0 = Working, 1 = Needs you.
        public static func needs(_ t: TimeInterval) -> Double {
            OnboardingModel.progress(t, start: switchAt, duration: switchSeconds)
        }

        /// What VoiceOver reads for the picture (the colour change is not the only signal).
        public static let accessibilityText = "Example: api, Needs you, waiting for approval to run a command. Jump."
    }

    // MARK: - Step 4: three idle things stop

    /// An example row. These are examples: the panel labels them so, and nothing on this Mac is stopped.
    public struct ExampleRow: Equatable {
        public let name: String
        public let detail: String
        public let size: String
        public let gigabytes: Double
    }

    public static let exampleRows: [ExampleRow] = [
        ExampleRow(name: "next-server", detail: ":3241 \u{00B7} quiet 3 h", size: "3.2 GB", gigabytes: 3.2),
        ExampleRow(name: "vite", detail: ":5173 \u{00B7} quiet 3 h", size: "3.1 GB", gigabytes: 3.1),
        ExampleRow(name: "Codex helper", detail: "no session \u{00B7} 6 h", size: "6.5 GB", gigabytes: 6.5)
    ]

    public static let exampleLabel = "Example"
    public static let stoppedWord = "Stopped"
    public static let freedLabel = "Freed"

    /// The first row ticks to "Stopped" 0.7 s into the step; the next two follow 0.35 s apart.
    public static let firstStopAt: TimeInterval = 0.7
    public static let stopGap: TimeInterval = 0.35
    /// A tick, and the "Freed" total changing, take this long.
    public static let tickSeconds: TimeInterval = 0.2

    public static func stopTime(row: Int) -> TimeInterval {
        firstStopAt + Double(row) * stopGap
    }

    /// 0 ... 1: how far row `row` has turned into "Stopped".
    public static func rowStopped(_ t: TimeInterval, row: Int) -> Double {
        progress(t, start: stopTime(row: row), duration: tickSeconds)
    }

    /// How many rows are stopped at step-time `t`.
    public static func stoppedCount(_ t: TimeInterval) -> Int {
        (0..<exampleRows.count).filter { t >= stopTime(row: $0) }.count
    }

    /// "0 GB", "3.2 GB", "6.3 GB", "12.8 GB": the total of the first `stopped` rows.
    public static func freedText(stopped: Int) -> String {
        let count = min(max(stopped, 0), exampleRows.count)
        if count == 0 { return "0 GB" }
        let total = exampleRows.prefix(count).reduce(0.0) { $0 + $1.gigabytes }
        return String(format: "%.1f GB", total)
    }

    /// The four possible totals, in order.
    public static var freedTexts: [String] {
        (0...exampleRows.count).map { freedText(stopped: $0) }
    }

    /// Opacity of the total number `index` (0 ... 3); the numbers cross-fade as rows stop.
    public static func freedOpacity(_ t: TimeInterval, index: Int) -> Double {
        let arrives = index == 0 ? 1 : progress(t, start: stopTime(row: index - 1), duration: tickSeconds)
        let leaves = index >= exampleRows.count ? 0 : progress(t, start: stopTime(row: index), duration: tickSeconds)
        return arrives * (1 - leaves)
    }

    // MARK: - Step 5: a few more things (three rows, one line each)

    public struct MoreRow: Equatable {
        /// An SF Symbol name.
        public let symbol: String
        public let text: String
    }

    public static let moreRows: [MoreRow] = [
        MoreRow(symbol: "laptopcomputer", text: "Agent Awake keeps your Mac awake while agents work"),
        MoreRow(symbol: "person.2", text: "Switch between Claude and Codex accounts"),
        MoreRow(symbol: "square.stack.3d.up", text: "Use the same skills in Claude Code and Codex")
    ]

    /// The rows arrive at 0.3 s, 0.55 s and 0.8 s.
    public static func moreReveal(_ t: TimeInterval, index: Int) -> Double {
        reveal(t, at: 0.3 + 0.25 * Double(index))
    }

    // MARK: - Step 6: you're set

    public static let startWord = "Start"
    public static let skipWord = "Skip"
    public static let nextWord = "Next"
    public static let backWord = "Back"

    /// While the pointer is over the panel or VoiceOver runs, a step plays until it has fully arrived and then
    /// holds there (just before it would start to leave). Seconds into the step.
    public static var holdSeconds: TimeInterval { stepSeconds - exitSeconds - 0.1 }

    /// The sentence under "You're set."
    public static let readyLine = "Keel is free. Every feature is on, with no account."

    /// The compact row above the stats switch: turn on Claude Code's limits and status for the current account.
    public enum ConnectRow: Equatable {
        /// No Claude Code profile on this Mac: nothing to turn on, so no row.
        case hidden
        /// "Show limits and status" with a "Turn on" button (it opens the usual confirm card).
        case offer
        /// A quiet line with a check: "Limits are on for Work".
        case connected(account: String)
    }

    public static let connectTitle = "Show limits and status"
    public static let connectWord = "Turn on"

    /// "Limits are on for Work" (or "Limits are on" when the account has no name).
    public static func connectedLine(account: String) -> String {
        let name = account.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "Limits are on" : "Limits are on for \(name)"
    }

    /// - found: a Claude Code profile exists for the current account (its folder exists or an account names it).
    /// - connected: Keel is already connected to it.
    public static func connectRow(found: Bool, connected: Bool, account: String) -> ConnectRow {
        if connected { return .connected(account: account) }
        return found ? .offer : .hidden
    }

    /// The stats switch (when there is one) and Start arrive together at 0.45 s.
    public static func readyBarReveal(_ t: TimeInterval) -> Double {
        reveal(t, at: 0.45)
    }

    // MARK: - The words of each step

    public struct Copy: Equatable {
        public let eyebrow: String
        public let title: String
        /// One sentence. Empty for step 5, whose three rows are the content.
        public let body: String
    }

    /// - limit: the user's Session limits percent (`SessionLimitSettings.fiveHourPercent`; 0 or nothing
    ///   usable means 90). Step 2 names it.
    public static func copy(step: Int, limit: Int) -> Copy {
        let index = min(max(step, 0), stepCount - 1)
        let eyebrow = "0\(index + 1) / 0\(stepCount)"
        switch index {
        case 0:
            return Copy(eyebrow: eyebrow, title: "Meet Keel.",
                        body: "It lives in your menu bar and keeps your Mac calm while Claude Code and Codex work.")
        case 1:
            // Session limits only offers 80 to 95; a line at 100 (not offered, but tolerated) cannot be "not 100%".
            let line = self.limit(from: limit)
            let pause = line >= 100 ? "Keel can pause agents just before 100%." : "Keel can pause agents at \(line)%, not 100%."
            return Copy(eyebrow: eyebrow, title: "Your limits, always in view.",
                        body: "See Claude and Codex usage in the menu bar. \(pause)")
        case 2:
            return Copy(eyebrow: eyebrow, title: "Know when an agent needs you.",
                        body: "Get a nudge when an agent is waiting, and jump straight to its terminal.")
        case 3:
            return Copy(eyebrow: eyebrow, title: "Clean up after agents.",
                        body: "Stop leftover processes and old worktrees in one click. You always see the list first.")
        case 4:
            return Copy(eyebrow: eyebrow, title: "And a few more things.", body: "")
        default:
            return Copy(eyebrow: eyebrow, title: "You're set.", body: readyLine)
        }
    }

    // MARK: - The progress bar

    /// Fill of progress segment `segment` while step `step` is at step-time `t`: earlier segments are
    /// full, later ones empty, the current one fills at a constant speed over the step.
    public static func segmentFill(segment: Int, step: Int, stepTime t: TimeInterval) -> Double {
        if segment < step { return 1 }
        if segment > step { return 0 }
        if t >= settled { return 1 }
        return linear(t, start: 0, duration: stepSeconds)
    }
}

/// Where the introduction is: which step, since when. Immutable; the view keeps one and replaces it
/// when the user clicks. Between clicks the state of a frame is `advanced(to:)` of it, so nothing has to
/// be written on every frame.
public struct OnboardingPlayback: Equatable {
    public let step: Int
    /// When the current step started, in the caller's clock (seconds; any clock that never goes back).
    public let stepStart: TimeInterval
    /// With Reduce motion on, nothing advances by itself and every step is shown whole.
    public let reduceMotion: Bool

    public init(step: Int = 0, stepStart: TimeInterval, reduceMotion: Bool) {
        self.step = min(max(step, 0), OnboardingModel.stepCount - 1)
        self.stepStart = stepStart
        self.reduceMotion = reduceMotion
    }

    public var isLast: Bool { step == OnboardingModel.stepCount - 1 }

    /// The state at `now`: whole steps that have passed are skipped (the last step stays).
    public func advanced(to now: TimeInterval) -> OnboardingPlayback {
        if reduceMotion || isLast { return self }
        let passed = Int(max(now - stepStart, 0) / OnboardingModel.stepSeconds)
        if passed == 0 { return self }
        let target = min(step + passed, OnboardingModel.stepCount - 1)
        let moved = Double(target - step)
        return OnboardingPlayback(step: target, stepStart: stepStart + moved * OnboardingModel.stepSeconds,
                                  reduceMotion: reduceMotion)
    }

    /// Seconds into the current step at `now` (call on the `advanced` state). `settled` with Reduce motion.
    public func stepTime(at now: TimeInterval) -> TimeInterval {
        if reduceMotion { return OnboardingModel.settled }
        return max(now - stepStart, 0)
    }

    /// The same step after the playback stood still for `seconds` (the pointer was over the panel, or VoiceOver
    /// is running): the step's clock moves forward by the wait, so the step resumes where it stopped.
    public func delayed(by seconds: TimeInterval) -> OnboardingPlayback {
        OnboardingPlayback(step: step, stepStart: stepStart + max(seconds, 0), reduceMotion: reduceMotion)
    }

    /// A click on a progress segment: that step starts now.
    public func jumped(to target: Int, at now: TimeInterval) -> OnboardingPlayback {
        return OnboardingPlayback(step: target, stepStart: now, reduceMotion: reduceMotion)
    }

    /// The Next button (Reduce motion): the following step, shown whole.
    public func next(at now: TimeInterval) -> OnboardingPlayback {
        jumped(to: advanced(to: now).step + 1, at: now)
    }

    /// The Back button: the step before, starting now (the first step stays the first).
    public func previous(at now: TimeInterval) -> OnboardingPlayback {
        jumped(to: advanced(to: now).step - 1, at: now)
    }

    /// How much longer the clock may run once the playback is asked to pause at `now`: until the current step
    /// has fully arrived (`holdSeconds`); if it is already leaving, until the next step has. Infinite on the
    /// last step, which never leaves.
    public func holdAllowance(at now: TimeInterval) -> TimeInterval {
        let state = advanced(to: now)
        if state.isLast || state.reduceMotion { return .infinity }
        let t = state.stepTime(at: now)
        let hold = OnboardingModel.holdSeconds
        return t <= hold ? hold - t : (OnboardingModel.stepSeconds - t) + hold
    }

    /// Fill of progress segment `segment` at `now`.
    public func segmentFill(_ segment: Int, at now: TimeInterval) -> Double {
        let state = advanced(to: now)
        return OnboardingModel.segmentFill(segment: segment, step: state.step, stepTime: state.stepTime(at: now))
    }
}
