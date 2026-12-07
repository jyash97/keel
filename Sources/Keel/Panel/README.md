# Panel (the shell around the tabs)

This folder is the **window you see when you click the menu bar icon**: the header (name, account
pill, memory state words, Settings button), the tab bar, the scrollable content area that
shows one screen at a time, the Cleanup tab's sticky action bar, the Agent Awake footer, the update line, and every
overlay (confirm card, survivor card, lid-closed leftover card, account dropdown, Add account card, editor restart
card, Library compare card, Make all skills global card, toast). It owns no
feature logic: it creates the view model of each screen and decides which one to show.

Written for a senior React/TypeScript developer who is new to Swift.

## What, why, how

**What the user sees.** A fixed-size popover (`Sp.panelWidth` by `Sp.panelHeight`, 380 by 600 points):

```
Keel  [account pill]            (dot) Memory is fine   [settings]
[ Now | Memory | Cleanup | Skills ]
---------------------------------------------------------------
 scrollable screen (NowView / MemoryView / WorkspaceView / LibraryView, or Settings)
---------------------------------------------------------------
 Keeping your Mac awake while agents work · stops at 25% battery   (switch)
 Update available   Details                    (only when a newer version is out)
 overlays on top: confirm card, "N didn't stop" card, account dropdown, toast ...
```

- The **memory state** is a dot and plain words ("Memory is fine", "Memory is getting tight", "Memory is very
  tight"), short so the account pill keeps room for its name. Colour is never the only signal.
- The **tab names** are Now, Memory, Cleanup and Skills. Only the visible titles changed: the `PanelTab` cases
  (`now`, `memory`, `workspace`, `library`), their raw values and the analytics tab ids are the same as before.
  Under the tab bar every tab but Skills shows a one-line subtitle (`PanelTab.subtitle`, drawn by
  `TabSubtitle.swift`) in the quiet text colour.
- The **Agent Awake footer** is one short line ("Keeping your Mac awake while agents work · stops at 25%
  battery" or "Agent Awake is off") and a switch; the lid explanation is the row's tooltip.
- The theme is chosen only in Settings > Appearance; the header has no theme control.
- Clicking Settings swaps the content for the Settings screen (the tab bar then shows no tab selected).
- Keel's own cost ("Keel uses 31 MB memory · 4.2 MB on disk") is no longer a strip under every tab: it sits in the
  Settings footer, next to the version (`SettingsViewModel.selfUsageLine`).

**Why.** Decisions:

- *Views never hold `AppModel`.* `PanelView` talks only to `PanelViewModel`, which creates the screen
  view models (`NowViewModel`, `MemoryViewModel`, `WorkspaceViewModel`, `LibraryViewModel`,
  `SettingsViewModel`, `AccountsViewModel`). Everything in the panel is destroyed when the popover
  closes and rebuilt when it opens, to keep Keel small; state that must survive is in `PanelUIState`
  (see `Store/`).
- *The panel starts from Now after a long absence.* `panelDidClose` records the time and the screen;
  `panelDidOpen` calls `AppModel.showNowIfPanelWasAwayLong`, which, when the panel was closed for more than 5
  minutes, shows the Now tab and closes Settings, unless something chose another screen in between (a
  notification action, a menu item, a link with a scroll target).
- *Tab subtitles are for newcomers.* `TabSubtitle` draws the line for the first 5 visits of each tab (KeelCore
  `TabSubtitleVisits`, a counter per text in UserDefaults); afterwards the same line is only the tab's tooltip
  (`PanelViewModel.tabChoices`).
- *The toast and cards clear the Cleanup bar.* `PanelView` measures `WorkspaceActionBar` (a preference key) and
  adds its height to the overlay's bottom padding while `PanelViewModel.cleanupBarVisible`.
- *The Agent Awake footer is one line and a switch;* the lid note is its tooltip (`awakeHelp`).
- *Quiet motion* (DesignSystem/Motion.swift): a tab switch crossfades the content only (150 ms), the toast rises and
  fades, the confirm card fades in while it rises. The popover itself, the header and the footer never move. A scroll to a
  section uses `proxy.scrollTo` without `withAnimation` (an instant jump).
- *Every button's hit area covers its whole visible shape* (`.contentShape`), e.g. the 30 by 30 header
  icons.
- *Overlays are driven by store state.* Whatever sets `app.confirm`, `app.survivorCard`, `app.toast`
  and so on makes its overlay appear; the panel only renders them. A plain toast ignores hit testing so it
  never blocks a click.
- *One place for "scroll to a section".* A notification action or a Now tab line sets
  `app.scrollTarget` (`"leftovers"`, `"idle"`, `"overview"`, `"docker"`; `"docker"` also opens the Memory
  tab's folded "What's using memory" row; `"library:..."` for a Skills section; `"settings:..."` for a Settings
  section, see `SettingsSection`); `pendingScrollTarget` exposes it only while the screen it belongs to is
  showing; `PanelView` scrolls once and calls `didScroll()` to clear it.
- *A new screen starts at its top* (fresh-7 P1). One `ScrollView` holds every tab and Settings, so it used to keep the
  old offset (Settings opened part way down). A zero-height mark (`panel-top`) is the first thing in the content, and
  one `.task(id:)` keyed on the screen and the link target either scrolls to the target or, for a screen other than the
  last one scrolled, to that mark (one task, so the two cannot race).
- *Keys on cards* (ux-6 #2). The confirm card moves keyboard focus to its safest button, keeps Tab inside itself
  (`.focusSection()`) and confirms a destructive action with Command-Delete, never Return. The Add account, Compare and
  Use everywhere cards (other folders) get `cardKeys`: Tab stays inside, Return presses the main button. While any of
  them is up the setup behind takes no keys (`modalCardShown`), so Return is the card's. Esc stays with
  `StatusItemController`.
- *Move Keel to Applications?* (decision 7) is drawn with `ConfirmCard` ("Not now" instead of Cancel, "Moving…" while
  it works), never at the same time as the confirm card. The Agent Awake footer carries "Start lid-closed mode" while a
  lid-closed run could start (`lidOfferTitle`), and the soft "startup file left" card sits beside the leftover card.

**How.**

```
AppModel (@Published) --ChangeForwarder--> PanelViewModel (objectWillChange) --> PanelView
PanelViewModel: tabs / selectedTab / showingSettings, header strings (AppModel+Header),
                awake line, lid leftover card, overlays (toast, confirm, survivorCard, library compare,
                global skills card), children (lazy): now, memory, workspace, library, settings, accounts,
                updates, analytics, onboarding
PanelView.screen:  showingSettings ? SettingsView : switch selectedTab { now, memory, workspace, library }
intents: select(tab), toggleSettings, setAwake, acceptConfirm / cancelConfirm, forceQuit,
         dismissSurvivors, closeLibraryCompare, didScroll
```

In React terms: `PanelView` is the root layout component, `PanelViewModel` is the root hook that
instantiates the child hooks and exposes the shell's props, and `screen` is a router outlet.

## Files in reading order

| File | What it is |
| --- | --- |
| `TabSubtitle.swift` | The one-line subtitle under the tab bar (`Typo.meta`, `Tk.text3`, wraps). The text comes from `PanelTab.subtitle`; each screen view draws it at the top of its body. |
| `AppModel+Header.swift` | Computed strings on `AppModel` for the header: `headerStatusText`, `headerStatusTone`, `headerDetailText` ("62.1 of 64 GB used", also used in the menu bar tooltip), `Pressure.plainWord` (the Memory tab heading), and `showNowIfPanelWasAwayLong` (back to the Now tab after 5 minutes away). Kept in the store so `PanelView` does no formatting. |
| `PanelViewModel.swift` | The shell's view model: tabs and selection (`tabChoices`, `select`), header and footer values, the overlay values and their intents, and the scroll target. It creates each screen view model the first time that screen is shown (lazy) and forwards store changes with `ChangeForwarder`. |
| `PanelView.swift` | The layout: `header`, `TabBar` (a full-width `SegmentedChoice`), `content` (a hidden-indicator `ScrollView` with a `ScrollViewReader`), the Cleanup action bar, the footer (`AwakeFooter` from `Awake/` and `UpdateFooterStrip`), and `overlays`. |
| Header and tour | The header has the Keel mark before the title; while `PanelViewModel.showsOnboarding` is true the body shows `OnboardingView` (in `Onboarding/`) in place of the tabs and footer. |

## Permissions, safety and privacy

None of its own. It shows what the store already holds. Overlays are the confirm gate for destructive
actions (see `ConfirmRequest` in `Store/`).

## Performance and memory

The whole view tree is released on close. Content is one screen at a time (a `switch`, not a stack of
hidden tabs), so only the visible tab is built, and each screen's view model is made the first time its screen is
shown (lazy).

## Limits and next steps

- The size is fixed; a very long account name is cut with "..." before the memory words are.
- The header of the popover is `PanelView.header`, but the status item itself (menu bar icon, popover
  creation, open and close) is in `Sources/Keel/App/`.
- Checks that need a Mac (Settings toggles, a notification action): [Manual tests](../../../docs/MANUAL_TESTS.md#panel-and-menu-bar).

## Updates

`PanelViewModel` creates the `UpdatesViewModel`. Under the Agent Awake footer the panel can show one quiet line (`UpdateFooterStrip`): "Update available" (Details, which opens Settings). It is absent when no newer version is known.

## Tests

The panel has no unit tests (SwiftUI and a live `AppModel`). Formatting helpers used for the header
are covered by `FmtTests`.

```
swift test --filter FmtTests
```

By hand: [Manual tests](../../../docs/MANUAL_TESTS.md#panel-and-menu-bar).
