# Onboarding (KeelCore side)

The **model of the first-launch introduction**: six short steps (Meet Keel, Limits, Needs you, Clean up, A few
more things, You're set) as pure functions of time, about 30 seconds in all. The view is in
`Sources/Keel/Onboarding/` (read that README). No file here imports SwiftUI or AppKit.

**Flow:** how the data moves, step by step: [migration and the introduction](../../../docs/flows/migration.md).

Written for a senior React/TypeScript developer who is new to Swift.

## The idea

The introduction animates, which nothing else in Keel does (docs/DECISIONS.md, "The first-launch
introduction"). To keep that safe and testable, nothing is a stored animation: every value on screen
(a stroke length, a chip, the bar, a row's tick, a fade) is a function of `t`, the seconds since the current
step began. The view asks the model once per frame and draws the answer. There is **one easing**,
`ease` (cubic-bezier .2, .8, .2, 1, found by bisection), used by every movement except the linear
progress bar.

## The six steps

Each step is one title (6 words or fewer), one sentence (18 words or fewer, none for step 5) and one small
picture. Plain words, sentence case, no exclamation marks.

| # | Title | Picture | Real numbers |
|---|---|---|---|
| 1 | Meet Keel. | The mark draws in; six chips (`Chips.words`: Limits, Alerts, Cleanup, Awake, Accounts, Skills) arrive one by one | none |
| 2 | Your limits, always in view. | A 5-hour usage bar with a marker at the pause line (`Meter`, `LimitReading`) | the Session limits percent (the sentence and the marker), and the real 5-hour usage when Keel has read one; otherwise a sample (62%) labelled "Example" |
| 3 | Know when an agent needs you. | One session row, "api" going from Working to Needs you, with Jump (`Needs`) | none (labelled "Example") |
| 4 | Clean up after agents. | Three example rows that tick to "Stopped", with the "Freed" total (`exampleRows`) | none (labelled "Example") |
| 5 | And a few more things. | Three one-line rows with an SF Symbol (`moreRows`: Agent Awake, accounts, skills); no sentence | none |
| 6 | You're set. | The ready line, the "Show my Claude limits" row, then (in a build with usage stats) the "Share anonymous usage stats" switch above Start | the current account's name and connect state |

## Files

| File | What it is |
|---|---|
| `OnboardingModel.swift` | Timings and easing; the motion of each step (`Mark`, `Chips`, `Meter`, `Needs`, the Clean up and More helpers); the copy (`copy(step:limit:)`); `limitReading` (real or sample 5-hour usage); `showsStatsSwitch`; `OnboardingPlayback`, the immutable "which step, since when" value that advances itself. |

## Rules worth knowing

- **Steps are 5 s** (`stepSeconds`, six of them, `totalSeconds` 30) and advance by themselves; the last one
  does not close the panel. Every piece of a step must be in before the step starts to fade out (at 4.72 s);
  a test checks it, so a new piece cannot be added too late.
- `OnboardingPlayback` is immutable. The view keeps one in `@State`, replaced only by a click;
  `advanced(to:)` derives the current step for each frame, so a frame never mutates state.
- `settled` (1000 s) stands for "show the static final state": reduce-motion and the last step after
  it has finished use it.
- **Reduce motion**: nothing moves by itself; each step is shown whole and Next goes on. Back and Next are shown always (`previous(at:)`, `next(at:)`).
- **Pausing**: while the pointer is over the panel or VoiceOver runs, the view stops the clock once the step has fully arrived (`holdAllowance(at:)`, `holdSeconds`) and, when the wait ends, moves the step forward by the time it stood still (`delayed(by:)`).
- Steps 3 and 4 are labelled "Example" (the rows are made up, never the user's processes or sessions).
  Step 2 says "Your usage now" for a real number and "Example" for the sample.
- The stats switch is on the last step only (`showsStatsSwitch(step:hasAnalytics:)`), and Skip on any step
  leaves the consent undecided. Analytics counts the steps 1 to 6 (`onboarding_step_viewed`, `at_step`).
- Step 6 also carries one compact row above the stats switch (`ConnectRow`): "Show my Claude limits" with a
  **Turn on** button while the current account is not connected, "Limits are on for <account>" with a check
  once it is, nothing when there is no Claude Code profile. Turn on goes through the same confirm card as
  Settings > Accounts, so nothing is written without it.
- The stop gap on step 4 is 0.35 s per row, the bar on step 2 fills in 1 s.
