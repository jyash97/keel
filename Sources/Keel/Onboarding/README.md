# Onboarding (app side)

The **first-launch introduction**: the first time the menu bar panel opens (new installs and people
upgrading from Tend), its content is a six-step introduction (about 30 seconds, 5 per step) instead of the tabs. The model (timings,
easing, copy, playback) is in `Sources/KeelCore/Onboarding/` (read that README); this folder is the
SwiftUI that draws it and the glue to the rest of the app.

**Flow:** how the data moves, step by step: [migration and the introduction](../../../docs/flows/migration.md).

Written for a senior React/TypeScript developer who is new to Swift.

## Files

| File | What it is |
|---|---|
| `OnboardingView.swift` | The header (mark, "Keel", Skip), the six-segment progress bar (click to jump), and a `TimelineView` that redraws each frame from `OnboardingModel`. Pauses the timeline once the last step has settled. |
| `OnboardingScenes.swift` | The six scenes (Meet, Limit, Needs you, Clean up, More, Ready) and the bottom bar (the stats switch and Start on the last step; Back and Next on every step), and each step's title is announced to VoiceOver. Each picture is built from design-system pieces (`Pill`, `RowGroup`, `StatusDot`, `IconTile`, `Switch`, the button style). |
| `OnboardingViewModel.swift` | What the scenes need from the app: the real session-limit threshold, the real 5-hour usage for step 2 (the first entry of `usageProviders` that has one, else the sample); Skip / Start / Turn on and the stats switch. |
| `AppModel+Onboarding.swift` | `showsOnboarding`, `onboardingProfile`, `completeOnboarding()`, `restartOnboarding()` (Settings > Advanced > "Show the introduction again"), and the migration notice that waits until the introduction is done. |

## The steps

1. **Meet Keel.** The mark draws in, then six chips (Limits, Alerts, Cleanup, Awake, Accounts, Skills).
2. **Your limits, always in view.** A usage bar with a marker at the pause line. Real numbers: the Session limits percent and, when Keel has read one, the 5-hour usage ("Your usage now"); otherwise a sample labelled "Example".
3. **Know when an agent needs you.** An example session row, "api", that turns to "Needs you" with Jump.
4. **Clean up after agents.** Three example rows that tick to "Stopped".
5. **And a few more things.** Three one-line rows with a symbol: Agent Awake, accounts, skills.
6. **You're set.** The ready line, a compact "Show my Claude limits" row, the stats switch (when this build has one) and Start.

The row on step 6 is how a person connects Claude Code during the tour: **Turn on** calls `AppModel.requestToggleClaudeConnection(profile:)` for `onboardingProfile` (the active account's profile), which opens the usual confirm card (`ConfirmCard.folded`) and, on confirm, the shared connect code (which sends `account_connect_shown` and `account_connected`). Once connected it reads "Limits are on for <account>"; with no Claude Code profile it is not shown.

## Usage stats on the last step

In a build with a PostHog key, the last step (6) has a switch above Start, off by default, with the caption "Off by default. No names, paths or code. You can change it in Settings." Start with it on gives consent (`analytics_opted_in`, source `onboarding`), Start with it off declines, Skip leaves the consent undecided (the Now card asks later). The introduction also raises `onboarding_started`, `onboarding_step_viewed` (steps 1 to 6), `onboarding_skipped` (`at_step` 1 to 6) and `onboarding_completed`; they are held in memory until the person decides. The decision is `AppModel.completeOnboarding(statsOn:skippedAtStep:)`.

## How it fits

- The flag is `Config.onboardingDone` (default false; an old config file without it decodes as false, so
  upgraders see it once too). Skip and Start both set it.
- `AppDelegate` opens the panel by itself once (`introductionOpened.v1` in UserDefaults), so the person
  sees it without having to find the menu bar item. After that it only shows when they open the panel,
  until Skip or Start.
- The panel's view tree is rebuilt on every open and discarded on close, so the `@State` here starts fresh
  and nothing keeps running after the panel closes.
- It animates, which nothing else in Keel does: recorded as an exception in docs/DECISIONS.md.

## The water and the boat

Along the bottom of every step sits the website's calm water (`OnboardingWater.swift`): a soft blue glow
fading with depth, four thin wave lines drifting at 7, 9, 10 and 13 seconds per loop, and the website's boat
(coral hull, cream sails, navy outline, outboard motor) rocking on the surface, its hull and keel faintly
visible under the water. The boat's shapes are the website's SVG paths converted one to one into native
`Path`s (`KeelBoat.swift`, viewBox 200 × 172, waterline at y = 110), drawn at half size. Everything is a
function of the TimelineView's time inside a `Canvas`, so it stops when the introduction's timeline pauses and
is gone when the panel closes; with Reduce motion it is a still picture. Its colours are the website's palette
for dark and light (`BoatColors`), the one place outside `Tokens.swift` that holds colour values.
