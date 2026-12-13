# App (the macOS glue)

This folder is the only place in the `Keel` target that talks to the operating system directly:
the program entry point, the menu bar item and its popover, the notification centre, AppleScript for
Terminal and iTerm2, Finder and file dialogs, the login item, light or dark appearance, and sleep and
wake. Everything here is AppKit, `UserNotifications` or `ServiceManagement`. The rest of the app
(`AppModel`, the view models, the views) never imports AppKit directly for these jobs; it asks
`PlatformActions`, a protocol declared in `Store/Presentation.swift`, and `PlatformServices` here
implements it.

**Flow:** how the data moves, step by step: [Appearance](../../../docs/flows/appearance.md).

Written for a senior React/TypeScript developer who is new to Swift.

## What, why, how

**What it does.**

- Starts the program as a menu bar app with no Dock icon (`main.swift`).
- Creates the `AppModel` and the menu bar item, and wires the notification buttons (`AppDelegate`).
- Draws the menu bar item and runs the popover (`StatusItemController`, `MenuBarIcon`).
- Implements everything the model asks of the system (`PlatformServices`, `Notifier`,
  `TerminalLauncher`, `TerminalTitleReader`, `LoginItem`, `Activation`, `AppearanceResolver`).

**Why.** Decisions (from `docs/ARCHITECTURE.md` and the code comments):

- *One door to the OS.* View models stay testable (they get a fake `PlatformActions`) and the AppKit
  details, which change between macOS versions, are in one folder. Example: `Activation` wraps the
  `activate(ignoringOtherApps:)` deprecation of macOS 14 once, so no other file needs `#available`.
- *The panel is built when opened and thrown away when closed.* `StatusItemController` creates the
  SwiftUI tree in `showPopover` and sets `contentViewController = nil` on close, so a closed panel costs
  almost nothing. `popoverDidClose` also cancels an open confirm card: a question must not outlive the
  panel.
- *The menu bar button is written only when it changes.* `render` sets the picture, tooltip and spoken value only
  when they differ from what the button has, and the appearance watch redraws only when light/dark really changed.
  With a second display AppKit redraws a copy of the item on each menu bar after every write, and sets each copy's
  appearance on the button while it does: re-rendering on those notices was a loop that held the main thread at
  about 90% CPU (1.0.3, found with a sample in Activity Monitor).
- *The panel closes like a menu.* A clear click in another app, Esc, the menu bar icon, a Space switch
  and anything that brings another app forward (Jump, Show in Finder, Open in Terminal call
  `closeForHandOff`) close it. Moving the pointer never does. Focus is handed back to the app the user
  was using. These monitors need no extra permission (a global mouse-click monitor only sees events sent
  to other apps).
- *AppleScript never blocks the UI and never surprises the user.* Scripts run through
  `/usr/bin/osascript` on a serial background queue with a timeout; the first one for an app gets 120
  seconds because the user may take a while to answer macOS's Automation prompt. A background read of
  tab titles (`TerminalTitleReader`) is allowed only after a Jump or Open terminal has been granted
  (`TerminalLauncher.automationGranted`), so it can never be what raises that prompt, and it never
  launches an app that is not running.
- *The one admin prompt is isolated.* `PrivilegedRunner` runs `do shell script ... with administrator
  privileges` in a child `/usr/bin/osascript` process (NSAppleScript is main-thread only, and on the main
  thread it would freeze the panel while the dialog is open). The child gets a clean environment (a fixed
  PATH, HOME, TMPDIR and the text-encoding hint), because the root shell it starts inherits its parent's
  environment. There is no queue and no timer: the wait for the password is open-ended and holds
  nothing; `cancel()` ends the child, which closes the dialog. It finishes exactly once on the main
  thread, runs one command at a time (a second answers `.busy`), maps osascript's stderr to `.cancelled`
  (-128), `.busy` (the script exited 5: a watchdog is running) or `.failed(code:message:)` with a fixed
  message, and is called only with a string built by `LidModeCommand` (or the constant restore command).
  The custom prompt text is tried first; if osascript reports a syntax error (-2740 or -2741), it runs
  again without the `with prompt` clause.
- *Notifications are quiet and de-duplicated, but never silently swallowed.* `Notifier` keeps a per-id cooldown, gives each
  event a fresh identifier (macOS may swap a reused one in without a banner) and removes the older banner of the same
  id instead of stacking, logs every request macOS refuses, and does nothing at all when run as a bare executable
  (`swift run`) because notifications need a real `.app` with a bundle id. The "limits were reset early"
  notice needs nothing new here: it is a plain `notify` with the id `limitreset:<provider>:<folder>:<time>`, and
  its click arrives in `onOpen`, which opens the panel on the Now tab.
- *The menu bar icon follows the menu bar, the panel follows the setting.* `AppearanceResolver` turns the
  Appearance setting into an `NSAppearance` for the popover and the folder picker; the icon is not
  themed by it because macOS tints the menu bar by wallpaper.
- *The icon has a shape as well as a colour.* A plain amber dot means warning; a red disc with a cut-out
  "!" means critical. Only the account in use has badges (its Claude and its Codex, owner's decision 3); the
  amber dot is how another account that needs you shows.
- *Account colours on the badges, never on the numbers.* With two or more accounts, the active account's filled
  badge takes its account's colour (`MenuBarUsage.colorIndex`, decided in `AppModel+MenuBar.swift`; drawn with
  `MenuBarIcon.accountColor`, the same blue / purple / pink as `Tk.profile`, picked by the menu bar's appearance). The
  letter stays cut out, so colour is never the only signal; Codex stays ink; the numbers keep ink, amber and red. A
  coloured badge makes the image explicit-colour, like a warning does. Settings > Appearance can turn it off.

**How.**

```
main.swift      NSApplication, AppDelegate, .accessory policy (menu bar only), run
AppDelegate     AppModel(platform: PlatformServices) ; StatusItemController(model) ; wire callbacks:
                  reopenPanel, closePanelHandler, currentAppearance,
                  onReviewLeftovers / onReviewIdle / onReviewSleep / onNotificationOpen
                model.start()   ...  applicationWillTerminate -> model.shutdown()
StatusItemController
   subscribes to model.menuBar (MenuBarState) -> MenuBarIcon -> status item image and tooltip
   subscribes to config.appearance -> applyTheme
   click -> showPopover (NSHostingController(PanelView(PanelViewModel))) -> model.panelDidOpen()
   close -> popoverDidClose -> free the view tree, cancelConfirm, hand focus back, model.panelDidClose()
   right-click menu: Open, Settings, account switch and terminals, Quit; installs Cmd-Q and edit shortcuts
PlatformServices (implements PlatformActions)
   folder and file pickers, Finder, openFolderInTerminal (NSWorkspace, no Automation permission),
   quit an app (bundleIdentifier(atPath:), runningAppPid(bundleId:bundlePath:) for the Memory tab's choice of the main process, then askToQuit / isRunning / forceQuit by that exact pid only, answering sent / notFound / refused; terminate() only asks, forceTerminate() only after the Memory tab's check and confirm), hasExternalDisplay, sleep and wake observers, clipboard,
   login item, notify* / notificationStatus / sendTestNotification / openNotificationSettings (-> Notifier), terminalTabTitles (-> TerminalTitleReader), jump(to:pid:)
   (-> TerminalLauncher.jump), the Cleanup tab's blocked-folder card: openFilesAndFoldersSettings, ownBundleIdentifier,
   resetFolderAccess (`/usr/bin/tccutil reset <service> <own bundle id>` through Shell.run, background queue)
```

In React terms: `main.swift` and `AppDelegate` are the `index.tsx` that mounts the app and injects the
side-effect adapters, `PlatformServices` is the adapter object (like an injected `api` / `electron`
bridge), and `StatusItemController` is the host that mounts and unmounts the React root when the
window opens and closes.

## Files in reading order

| File | What it is |
| --- | --- |
| `main.swift` | The entry point. |
| `AppDelegate.swift` | Creates the model and the controller, sets the callbacks the platform layer needs, starts the model, shuts it down on quit. When another copy of Keel already runs (the disk image's, one in Downloads), it first asks that one to quit (`terminate()`, like Cmd-Q) and starts once it is gone (at most 15 s; only the later copy asks, so two copies never ask each other). Opening Keel again while it runs (a double-click in Applications, Spotlight) shows the panel (`applicationShouldHandleReopen`): a menu bar app has no window to bring back. Run from a disk image or Downloads, the launch puts up "Move Keel to Applications?" and opens the panel (`offerAppMoveIfDue`, once per copy); a copy started by that move (`AppMoveRules.movedArgument`) says "Keel is in Applications now." |
| `AppMover.swift` | The file work of "Move Keel to Applications?" (decision 7). Finds the person's own copy of a translocated app (Security's `SecTranslocateCreateOriginalPathForURL`, looked up with `dlsym`), checks whether Applications (or an existing ~/Applications) can be written, then: from Downloads a plain move (one `rename(2)` of the bundle the person opened; another disk falls back to a copy and the download stays), from a disk image a `ditto` copy into a hidden name, checked (same app id and versions, its program, a signature that checks out whenever this copy's does), then renamed into place. An older Keel there goes to the Trash only after Replace, and comes back from the Trash if anything fails. The download quarantine comes off the copy in Applications (`xattr -d -r com.apple.quarantine`) so macOS does not translocate it again. `open` starts the copy as a new instance with `--keel-moved-to-applications`; this copy then quits. Runs on the action queue. |
| `StatusItemController.swift` | The menu bar item and popover: rendering, right-click menu (Use account and Open terminal as only with two or more accounts, `showsAccountUI`; Settings…; Run setup again…), `showPopover` (from the menu bar icon it first starts the setup steps that are new after an update, `startNewSetupStepsIfDue`) / `popoverDidClose`, closing like a menu (outside clicks, Esc, Space switch, activation flap grace period, focus hand-back), `closeForHandOff`. Esc peels one layer: confirm card, the Move to Applications card (Not now), a text field (it gets Esc to undo the typing, then focus leaves it), the setup (`AppModel.escapeOnboarding`, from `OnboardingModel.escape`: Skip on the first screen (Later after an update), Back on the folders and consent screens (Later where there is no Back), the step's Skip on the backup step, on the last screen Esc goes to the screen's hidden twin of Open Keel), other cards, account dropdown, Settings back to the tabs, then the panel. The hidden main menu also carries Command-, (Settings) and Command-1 to 4 (the tabs). The item is named "Keel" for VoiceOver and its accessibility value is refreshed with every menu bar state (`MenuBarIcon.accessibilitySummary`). |
| `MenuBarIcon.swift` | Draws the item (and writes its spoken summary, `accessibilitySummary(for:)`): the "AI limits" badges with percentages (the Keel mark when no limit is known yet; the "C" and "X" letters are strokes, `BadgeSymbol`, centred in a 14 x 14 box), or the three memory blocks; template image normally, explicit colours when a number passes 70 % or 90 %, something needs attention, or a badge has its account colour (`accountColor`, `accountHexDark` / `accountHexLight`: keep them equal to `Tk.profile`). |
| `PlatformServices.swift` | The `PlatformActions` implementation (see above) and the sleep and wake observers on the workspace notification centre. |
| `PrivilegedRunner.swift` | The admin password prompt: `run(command:prompt:completion:)` and `cancel()` for lid-closed mode (a child `osascript` with a clean environment), `AdminError` results (cancelled, busy, failed), no password handling of its own. |
| `Notifier.swift` | `NotificationCooldown` (the cooldown constants), then `UNUserNotificationCenter` wrapper: `prepare()` at launch (the delegate and the button sets; it asks for nothing), `requestAuthorization` (asks macOS only while the answer is still undecided: from the first-launch setup's "Know when an agent needs me" goal, or from `deliver` the first time a banner is to be sent on a Mac never asked; `NotificationPermission`, `onPermissionAsked`), the categories `KEEL_LEFTOVERS`, `KEEL_IDLE` and `KEEL_SLEPT` with a "Review" button each (actions `KEEL_REVIEW_LEFTOVERS`, `KEEL_REVIEW_IDLE`, `KEEL_REVIEW_SLEPT`) and `KEEL_LIMITPAUSE` (ids `limitpause:<target>`) with a "Resume" button (`KEEL_RESUME_LIMITPAUSE`, `onResumeLimitPause`, which calls `AppModel.resumeLimitPause(id:)` without opening the panel), `notify` with cooldown, then `post` (a fresh identifier `<id>#e<serial>` per event, `NotificationIds`; the interruption level, sound and relevance from the id, `NotificationUrgency`, from KeelCore `NoticeLevels`: Right away, time-sensitive with sound, for `needs:`, `ask:`, `limitpause:`, `test:`, `pressure-critical` and `lid-leftover`; everything else is Later, a silent normal banner, and most Later notices reach the Notifier as one hourly summary from `AppModel.notice`), `deliver` (keeps the settings it reads as `lastStatus`, so the "Keel couldn't notify you" line is current; asks first when never asked and adds after a yes; off: logged and dropped), `add` (only while still the latest request of its id; errors go to the unified log, subsystem `app.keel.mac`, category `notifications`, and a time-sensitive request is retried once as active; once in, older banners of the id are removed), `remove(id:)`, `checkStatus` (`NotificationStatus`: on, banners off, off, not asked, unavailable; kept as `lastStatus`), `sendTest` (the Settings test, `NotificationTestResult`), and the delegate: clicks are routed by the id without the suffix (`NotificationIds.base`; a body click of any other notification goes to `onOpen`), `willPresent` shows `[.banner, .sound, .list]` even while the panel is open. |
| `TerminalLauncher.swift` | Jump, as KeelCore's `JumpTargetRules` decided (`jump(to:pid:)`): a terminal tab (activate the app, then select, un-minimise and raise the tab in Terminal or iTerm2), another terminal or an app (yield on macOS 14+, then activate), an editor window (`NSWorkspace.open` of the session's folder with that editor, not added to Recent Items; just the app when the folder is gone), Open terminal for an account (a new window with the account's environment typed in), the Automation grant bookkeeping, the AppleScript runner with its timeouts. |
| `TerminalTitleReader.swift` | One AppleScript per host to read every tab's title and terminal device, under the rules above. |
| `Activation.swift` | Bring Keel or another app to the front, wrapping the macOS 14 API change. |
| `LoginItem.swift` | Open at login; reports enabled, needs approval, launch agent or off. It reads the app's signature once (team id): an ad-hoc build opens through the launch agent (`LoginAgentFile`, `open -b app.keel.mac`) and drops its own `SMAppService` record so Keel opens once (an agent switched off in System Settings, `SMAppService.statusForLegacyPlist` says needs approval, reads as needs approval, not on); a Developer ID build uses `SMAppService`, reads the status back after `register()` and writes the launch agent only when macOS did not take the item. Never from a translocated copy or a disk image, and a login item waiting for approval is left to the user. `disable()` removes both; `heal(...)` is the launch repair (decided by `LoginItemRules.selfHeal`); `openSystemSettings()` opens Login Items. |
| `AppearanceResolver.swift` | Appearance setting to `NSAppearance`. |

## Permissions, safety and privacy

- **Automation** (Terminal, iTerm2): asked by macOS the first time a Jump or Open terminal runs a
  script, naming Keel. Declined means the app is still brought forward, only the exact tab is not
  selected.
- **Notifications** (alerts and sound): asked from the setup's "Know when an agent needs me", Allow in Settings > Alerts and prompts, or the first time Keel has something to say, never at launch. Settings shows the status (on, off, banners off, not asked) and a test button. Time-sensitive delivery would need the `com.apple.developer.usernotifications.time-sensitive` entitlement and a provisioning profile, which the builds do not have (see `Resources/Keel.entitlements`); macOS then delivers those as active.
- **Login item**: macOS may require approval in System Settings.
- No accessibility permission, no screen recording, no full disk access. Opening a folder in Terminal
  uses a plain "open with" and needs no Automation.
- Tab titles pass through `TerminalTitleReader` to the caller and are kept nowhere here.

## Performance and memory

- The closed panel holds no SwiftUI tree. The status item redraws only when `MenuBarState` changes.
- The outside-click, Esc and Space monitors exist only while the panel is open.
- The notifier's cooldown map is trimmed when it passes 100 entries.

## Limits and next steps

- This folder is not covered by unit tests (it is AppKit). A fake `PlatformActions` could be used to
  test the model more; the model already depends only on the protocol.
- Only Terminal and iTerm2 can be asked for tab titles and for the exact tab to select.
- `swift run` (a bare executable) works for development but has no notifications, and open at login may
  fail; build the `.app` (see the README) to test those.
- Checks that need a Mac (focus hand-back, the right-click menu, the icon on a notch Mac): [Manual tests](../../../docs/MANUAL_TESTS.md#panel-and-menu-bar).

## Usage stats hooks

`Notifier` reports every notification it really shows and every click by id only (`onShown`, `onClicked`; the model turns the id into a kind such as `needs_you`, never the text). `StatusItemController` and `PlatformServices` say where the panel was opened from (menu bar, notification, link). `AppDelegate` finds out how Keel was launched (the `keyAELaunchedAsLogInItem` Apple event, or a `keel://` link) and calls `trackLaunch` 1.5 seconds after launch, so a link is seen first. `applicationWillTerminate` ends in `AppModel.shutdown`, which flushes usage stats (at most 2 seconds, only with consent). See `Sources/Keel/Analytics/README.md`.

## URL schemes

`Info.plist` (from `scripts/build-app.sh`) registers the URL schemes `keel` and `tend` (`CFBundleURLTypes`; `tend` is the old name, kept so links already sent out work). `AppDelegate.application(_:open:)` shows the panel for any such link and reads nothing from it; a link that arrives before the menu bar item exists is remembered and the panel opens after `model.start()`. Any query on the link is ignored. `PlatformServices.openURL` opens https addresses in the browser (Download, Support Keel). A click on an `update:` notification opens Settings.

## Tests

None for the AppKit code itself. The pure parts of `Notifier.swift` (`NotificationIds`, `NotificationUrgency`) are
tested in `Tests/KeelTests/NotificationDeliveryTests.swift`, and where a banner click leads in
`NotificationTargetTests`; what VoiceOver says for the menu bar item (`MenuBarIcon.accessibilitySummary`) in
`Tests/KeelTests/MenuBarAccessibilityTests.swift`; which badges take an account colour (`MenuBarUsage.badgeColorIndex`) and
the palette lookup (`MenuBarIcon.accountColor`) in `Tests/KeelTests/MenuBarBadgeColorTests.swift`. The pure parts the rest feeds are tested in KeelCore (for example `TerminalTabListTests`
for the tab list format and `TerminalTitleCleaningTests`).

```
swift test --filter NotificationIdsTests
swift test --filter NotificationTargetTests
swift test --filter MenuBarAccessibilityTests
swift test --filter TerminalTabListTests
swift test --filter TerminalTitleCleaningTests
```

By hand: [Manual tests](../../../docs/MANUAL_TESTS.md#panel-and-menu-bar) and [Manual tests](../../../docs/MANUAL_TESTS.md#claude-code-sessions-and-connect).
