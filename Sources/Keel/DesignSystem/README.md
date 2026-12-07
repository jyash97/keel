# DesignSystem (the shared UI parts)

This folder is Keel's own **component library and theme**: the colours, fonts, spacing, the buttons,
switches, bars, dots, cards and layout blocks that every screen is built from. It knows nothing about
agents, memory or worktrees: screens pass in plain values and closures. It is the only place that
decides what Keel looks like.

**Flow:** how the data moves, step by step: [Appearance](../../../docs/flows/appearance.md).

Written for a senior React/TypeScript developer who is new to Swift.

## What, why, how

**What is in it.**

- *Tokens* (`Tokens.swift`): `Tk` colours, `Typo` text styles, `Sp` spacing, `Rad` corner radii, and `.noteStyle()`
  (the quiet wrapping caption line: `Typo.meta`, `Tk.text3` or a stronger colour, 2 pt line spacing, never cut).
- *Motion* (`Motion.swift`): the timing tokens `Motion.open`, `close`, `press` and `fade`, the distances, and the
  pieces built on them: `Motion.animate(opening:)`, `.keelTransition(_:)`, `.pressFeedback(_:)` (see "Motion" below).
- *Controls*: `KeelButtonStyle`, `TextButton`, `IconButton`, `DisclosureRow`, `DisclosureChevron` (the one chevron
  every fold uses), `Checkbox`, `Switch`, `StepperControl` (pass `label:` so VoiceOver names the setting and its two
  buttons), `InlineMenu` (a setting written inside a sentence: "Pause at 90%" with a chevron, which opens a menu;
  entries are `InlineMenuEntry`) and `SegmentedChoice` (also the tab bar).
- *Layout*: `SectionHeader`, `RowGroup`, `Hairline`, `DividedList`, `IconTile`.
- *Indicators*: `StatusDot`, `HollowDot`, `DotLabel` (the one way to put a dot before words: an 8 pt dot, `Sp.dotGap` (6 pt)
  to the words, the dot centred on the capital letters of the first line; rows whose dot leads the row pass
  `spacing: Sp.leadGap`), `MiniBar`, `LimitMeter` (a fixed-width `MiniBar` with a 1.5 x 10 pt tick at the
  pause level), `Pill`, `AgentBadgeView`.
- *Daily usage chart* (`UsageBars.swift`): `UsageBars` (14 hand-drawn bars from a `UsageChartModel`, no Swift Charts; a bar whose number changes grows to its new height) and `EmptyUsageNote`.
- *Memory bar*: `OwnerBar`, `OwnerLegend`, `HatchedFill`, and the swatch shapes.
- *Feedback*: `EmptyNote`, `ConfirmCard`, `SurvivorCardView`, `Toast`, and `.floatingSheet()` (the look of a card
  that floats over the panel: raised, `Rad.sheet` corners, a 1 px line, the one big shadow).

In React terms: `Tokens.swift` is the theme (CSS variables / a Tailwind config), the rest are the
components of a small UI kit. A `ViewModel` is the "container component", these are the "presentational
components".

**Why.** Decisions (the design rules in `docs/ARCHITECTURE.md` and the file comments):

- *Quiet until it matters.* Graphite and white; colour only for meaning (green healthy, amber needs a
  look, red needs action) and **always paired with a word or number**. There is no brand accent colour;
  the primary button inverts the neutrals.
- *Tokens only.* No view uses a literal colour or size. Colours are dark and light **pairs**
  (`pair(dark, light)`), resolved from the appearance of the window they are drawn in. The App layer
  sets the popover's appearance from the Appearance setting, so changing it re-themes every view at once
  and no view has to know the theme.
- *The view model decides the tone.* A `Tone` (neutral, good, warn, crit) goes in; the design system
  maps it to a colour (`Tk.fill`, `Tk.swatch`). Bars are neutral until 70 % and red from 90 %.
- *Quiet motion.* Motion only says something: where a thing came from or went, that a press landed, that a
  state changed. Short (250 ms in, 150 ms out), one curve with no bounce, only position, scale and opacity, a
  plain fade with Reduce Motion, nothing that loops or runs on every refresh. Hover changes colour instantly.
  Only the floating surfaces (confirm card, toast) cast a shadow; rows and groups are flat.
- *Accessible by default.* Names, values and traits are set inside the components, so a screen only passes the
  words. `Switch(label:)` and `SegmentedChoice(label:)` take the row's title (VoiceOver reads it with On or Off, or
  the chosen segment as selected); `Checkbox` says Selected, Not selected or Some selected; `DisclosureRow` and
  `DetailsDisclosure` say Expanded or Collapsed; `SectionHeader`'s title is a heading; `ConfirmCard` is a modal
  card (its scrim is hidden, VoiceOver lands on its title, Esc cancels and Return confirms unless it is
  destructive). `.isToggle` is not used (macOS 14 only). Colours: dark `text3` is #9296A0, the off switch has a
  1 px outline and the chosen segment a 1 px line, `warnFill` is for icons, dots and bars only (never words).
- *Danger looks like danger, in words too.* A `ChoiceModel` with `isDestructive` (Cleanup's "Delete for good") has its
  words in `critText` (5.2:1 on the light track, 6.4:1 dark); chosen, its pill is `critSoft` over `raise` with a 1 px
  `critFill` outline (red words on it: 5.4:1 light, 4.8:1 dark; `segOn` would give 3.6:1 in dark) and a small
  `exclamationmark.triangle.fill` before the words, hidden from VoiceOver. Its `spoken` label says it in words
  ("Delete for good, permanent"). Both fields default off, so every other choice is unchanged. A `ConfirmCard` with
  `isPermanent` (from `ConfirmRequest.isPermanent`, with `isDestructive`) puts the same sign and `critText` on its
  title (6.2:1 light, 5.8:1 dark) beside the red button; a card that can be undone (the Trash) stays neutral.
- *Hit area rule.* Every button's `.contentShape` covers its whole visible, padded area, because SwiftUI
  ignores clicks on transparent parts. Buttons are never nested.
- *Dots, marks and words line up the same way everywhere.* A dot before words is a `DotLabel` (8 pt dot, 6 pt gap); any
  other small mark beside text (a checkbox, an icon, a meter, a chevron) sits in an `HStack(alignment:
  .firstTextBaseline)` with `.centeredOnCapHeight(size)`, so it is on the first line's capital letters and stays there
  when the text wraps. Gaps come from `Sp`, never a raw number. Small controls are never under 24 x 24 pt
  (`TextButton`, `DetailsDisclosure`, `InlineMenu` and `Switch` take a 24 pt minimum height).
- *Group by space first, then by shared background (a row group), and a hairline only as a last
  resort.* Text uses tabular digits so changing numbers do not jitter, with 11 points as the floor.
- *Shapes, not images.* Everything is drawn with SwiftUI shapes and `Canvas` (the stripes for
  Leftovers); there are no image files.
- *Corners are concentric.* An inner radius is the outer one minus the padding between them
  (`Rad`: 14 panel, 12 sheets, 10 groups, 8 buttons; pills are `Capsule()`).

**How a screen uses it.**

```
NowViewModel   -> LimitRowModel { title, fraction, tone ... }
NowView        -> SectionHeader(title:, trailing:)  RowGroup { MiniBar / LimitMeter / Pill / IconButton }
                   colours from Tk.*, text from Typo.*, spacing from Sp.*, radii from Rad.*
```

## Files in reading order

| File | What it is |
| --- | --- |
| `Motion.swift` | `Motion` (the timing tokens, distances, `reduceMotion`, `opening(reduceMotion:)`, `closing(reduceMotion:)`, `animate(opening:)`), `KeelTransition` with `.keelTransition(_:)`, and `PressFeedback` with `.pressFeedback(_:)`. |
| `Tokens.swift` | The colour helpers (private), then `Tk` (surfaces `bg`, `raise`, `raise2`, `raise3`, `pressed`, lines, scrim, text steps, good, warn and crit fills and soft backgrounds, owner colours, `fill(tone)`, `swatch(_:)`, `profileColor(_:)`), `Typo` (big 28, title 15, section 13, body 13, name 13, label 12, meta 12, caption 11, mono), `.noteStyle()`, `.centeredOnCapHeight(_:)` (sits a dot, checkbox, icon or bar on the middle of the capital letters of the text beside it, in an `HStack(alignment: .firstTextBaseline)`; `Typo.bodySize` / `labelSize` / `captionSize` name the sizes), `Sp` (panel 380 by 600, padding 16, rows 12 and 10, section 20, heading 10, and the in-line gaps `lineGap` 2, `dotGap` 6, `buttonGap` 8, `leadGap` 10, `tileGap` 12, `trackInset` 3) and `Rad` (the segment is the track minus `trackInset`, so the two stay concentric). |
| `Layout.swift` | `SectionHeader` (title, an optional coloured word after it, a quiet note on the right), `RowGroup` (the raised box), `Hairline`, `DividedList`, `IconTile`. |
| `KeelMark.swift` | `KeelMark`, the SwiftUI `Shape` of the Keel mark (all four parts, or one with `part:`), drawn from `KeelCore/Core/KeelMarkData` so it matches the menu bar image. |
| `Controls.swift` | The button style (with the press feedback) and the buttons (`IconButton`: stop and quit icons, the meaning is in the tooltip and the accessibility label), `DisclosureRow` (animates its own action), `DisclosureChevron` (turns from right to down; the Memory rows pass a smaller look), `Checkbox`, `Switch` (dims to 40% when disabled, so a switch that cannot be used looks it), `StepperControl` ("- 7 +"), `InlineMenu` (a setting inside a sentence; a menu of `InlineMenuEntry` choices, the label is the current one) and `DetailsDisclosure` (a closed "Details" fold; plain words stay on the screen, file names and commands go inside). |
| `Segmented.swift` | `SegmentedChoice` with two styles: `.bar` (the tab bar on the panel) and `.inset` (inside a row group), taking `ChoiceModel` values from `Store/Presentation.swift`. The selected pill slides to a new choice (`matchedGeometryEffect`), or crossfades with Reduce Motion. A danger choice (`isDestructive`) is red, and its chosen pill red with a warning sign; `spoken` replaces the title for VoiceOver. |
| `Indicators.swift` | Read-only value shapes: dots and `DotLabel` (a dot and its words), thin bars, `LimitMeter` (a fixed-width bar with a tick at the pause level), pills, and `AgentBadgeView` (filled square for Claude Code, outlined for Codex; drawn by `MenuBarIcon.badgeImage` in `App/`, so the panel and the menu bar match). |
| `OwnerBar.swift` | The by-owner memory bar and legend and the hatched fill for Leftovers. Owners keep distinct hues (indigo, blue, violet and teal for the 4 largest apps, orange for AI agents, grey for the rest, striped red for Leftovers), always next to the owner's name. |
| `Feedback.swift` | `EmptyNote`, `SurvivorCardView`, `ConfirmCard` (a sentence, then what will happen; `ConfirmCard.folded(lines)` puts the list behind a closed "Details" fold; destructive ones have a red button, permanent ones (`isPermanent`) a red title with a warning sign too), `Toast` (a plain one ignores hit testing; an error one, `isError` with `onDismiss`, starts with a small red mark, shows a small x and a click hides it), `.floatingSheet()`, and `.cardKeys(returnEnabled:onReturn:)` for cards drawn elsewhere (Tab stays inside, Return presses the main button through a hidden twin). `ConfirmCard` takes `cancelLabel` ("Not now") and `confirmEnabled` (false while the work runs), moves keyboard focus to its safest button when it opens (Cancel on a destructive card), keeps Tab inside (`.focusSection()`), and confirms a destructive action with Command-Delete ("⌘⌫" in its tooltip), never Return. |

## Motion

The tokens (all on one curve, cubic-bezier(0.22, 1, 0.36, 1): fast start, soft landing, no overshoot):

| Token | Time | For |
| --- | --- | --- |
| `Motion.open` | 250 ms | something opening or arriving (a fold, a row, a toast, a bar's new length) |
| `Motion.close` | 150 ms | something closing or leaving |
| `Motion.press` | 100 ms | a button press and release (`.pressFeedback`, scale 0.96) |
| `Motion.fade` | 150 ms | the Reduce Motion stand-in for any movement, and the tab switch crossfade |

Distances: `revealDistance` 4 pt (fold content, rows), `riseDistance` 6 pt (toast, confirm card); `pressScale` 0.96,
`leaveScale` 0.98.

How to use them:

- **A button.** Nothing to do: `KeelButtonStyle` already scales to 96 % while pressed. A new button style adds
  `.pressFeedback(configuration.isPressed)`.
- **A fold.** `DisclosureRow` and `DetailsDisclosure` animate themselves. A row of your own: put
  `DisclosureChevron(isOpen:)` in it, wrap the toggle in `Motion.animate(opening: !isOpen) { ... }`, and give the
  content `.keelTransition(.reveal)` (wrap several views in one `VStack` first).
- **Rows that come and go.** Give each row `.keelTransition(.listItem)` and put
  `.animation(Motion.opening(reduceMotion: reduceMotion), value: rowIds)` on a parent, where `rowIds` is the list of
  ids (not the rows themselves, so a refresh that only changes numbers does not animate). See `NowView.rowKey`.
- **A toast or a floating card.** `.keelTransition(.rise)`, with the `.animation(..., value:)` on its parent.
- **A bar.** `.animation(reduceMotion ? nil : Motion.open, value: ...)` on the fill only, keyed on what is drawn (see
  `MiniBar`, which keys on its fill length in half points, `MiniBar.animationStep`, so a size that moves by a few bytes
  on every refresh does not start a glide; `UsageBars` keys on each bar's share of the scale, so a rescale glides and
  "Last 14 days" does not).
- **Reduce Motion.** In a view: `@Environment(\.accessibilityReduceMotion) var reduceMotion` (not `private` in a
  view that uses the memberwise init) and the `opening(reduceMotion:)` / `closing(reduceMotion:)` helpers. In a
  button action: `Motion.animate` already reads `Motion.reduceMotion`, and with Reduce Motion it runs the change with
  no animation (a fold opens and closes at once, so nothing below it slides). `.keelTransition` and `.pressFeedback`
  pick the fallback themselves: with Reduce Motion `.keelTransition` fades in by itself (150 ms) and fades out only with
  the change's animation.
- **Rows that change on ordinary refreshes** (the Memory explorer's processes) get no transition: with no
  animation around the change, a leaving row would fade over the rows that moved up. `GroupRowView` animates its
  process rows only with `animatesRows: true` ("Left running by agents").

Do not: use a spring, a bounce or a raw duration; animate on every refresh; loop anything; animate hover.

## Permissions, safety and privacy

None. It draws what it is given. `ConfirmCard` is the visible half of the confirm gate: a destructive
action is reachable only through `AppModel.requestConfirm` (see `Store/`).

## Performance and memory

Everything is a small value type; no images are loaded and no animation timers exist (the transitions run once
when something changes, then stop). Fixed widths are
used instead of `GeometryReader` where possible (the owner bar). A bar animates only when its drawn length changes by
at least half a point (`MiniBar.animationStep`): the Memory rows' bars are shares of the biggest row, which moves a
little on every 2 s refresh, and a 250 ms glide on every row every 2 s kept the panel re-rendering a quarter of the
time.

## Limits and next steps

- The design system imports AppKit for `NSColor` pairs (`Tokens.swift`, `Indicators.swift`) and for the Reduce
  Motion setting read by button actions (`Motion.swift`); everything else is SwiftUI.
- A new component belongs here only if it knows nothing about Keel's data; otherwise it goes in the
  feature folder that uses it (for example `MemoryGroups.swift` is in `Memory/`).
- Check that needs a Mac (Light, Dark and Match system): [Manual tests](../../../docs/MANUAL_TESTS.md#settings-and-appearance); the motion
  and Reduce Motion: [Manual tests, Motion](../../../docs/MANUAL_TESTS.md#motion).

## Tests

There are no unit tests for views. The rules that choose tones and strings are tested in KeelCore
(for example `Tone.forPercent` is exercised through the Now tab by hand). By hand: set Settings > Appearance to Light and to Dark and read each screen in both themes; check keyboard focus
and the whole-area click of every button ([Manual tests](../../../docs/MANUAL_TESTS.md#settings-and-appearance)).
