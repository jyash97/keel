# Onboarding (app side)

The **first-launch setup**: the first time the menu bar panel opens (new installs and people upgrading from Tend), its
content is a short setup the person moves through at their own pace, instead of the tabs. Nothing advances by itself.
The rules, words and tests are in `Sources/KeelCore/Onboarding/` (read that README); this folder is the SwiftUI that draws
them, the view model, and the work (`AppModel+Onboarding.swift`).

**Flow:** how the data moves, step by step: [migration and the introduction](../../../docs/flows/migration.md).

Written for a senior React/TypeScript developer who is new to Swift.

## Files

| File | What it is |
|---|---|
| `OnboardingView.swift` | The header (Keel mark, "Skip for now") and the switch between the screens. |
| `OnboardingScenes.swift` | The screens: `GoalsScreen`, `FoldersScreen` (only with Claude folders besides ~/.claude), `BackupScreen`, `ChangesScreen`, `DoneScreen`, with the goal rows, the folder rows and the Default account's name block, the bullets, Details, the result rows and the switches. Built from design-system pieces (`Checkbox`, `RowGroup`, `DividedList`, `DetailsDisclosure`, `Switch`, the button style). |
| `OnboardingViewModel.swift` | What the screens read (found line, goal rows, the backup step's lists and result, bullets, exact files, result rows, switches) and their intents; thin: it calls AppModel. |
| `AppModel+Onboarding.swift` | `showsOnboarding`, what Keel found, the plan, the screen moves, the backup step (`onboardingBackupFolders`, `startOnboardingBackup`), **`applyOnboardingGoals(_:)`**, Skip / Open Keel (`completeOnboarding`, `finishOnboarding`), `restartOnboarding()` (Settings > Advanced > "Play introduction") and the migration notice that waits until the setup is done. |
| `OnboardingWater.swift`, `KeelBoat.swift` | The website's still water and boat along the bottom of the first and last screens; the boat settles once. |
| `OnboardingBackupPicture.swift` | The backup step's small picture (`BackupTossPicture`): two round characters of Keel's own toss paper sheets into a box marked "On this Mac"; the lid closes when the backup is done. Decoration only (hidden from VoiceOver). |

## The folders step (between screen 1 and the backup step, only when needed)

When Keel found Claude folders besides ~/.claude that are not accounts yet (`OnboardingFolders.showsStep`), "Set up N things"
(or "Continue" with nothing ticked) leads to **Keel found more Claude folders** (eyebrows then read "of 5"). One row per folder:
~/.claude first ("Keel found your Claude Code folder: ~/.claude", the "Always kept" tag, name chips, the name field
(starting with the name from its login, never "Default") and "Keel always keeps this folder: you can rename it, not remove
it. Keel never moves or deletes anything in it."), then each other folder with its path, who it is signed in to ("Checking..." until `checkOnboardingFolders` is
back: the `.claude.json` email, and `claude auth status` only where `OnboardingFolders.mayAskClaude` allows it (a known Claude
Code 2.1.317 or later and no session running in that folder, the rule of Keel's own checks in Settings), on
`accountCheckQueue`; the step never waits), its running sessions and **Separate account / Part of <~/.claude's account> / Ignore** with a
line saying what the chosen one means. A folder the user's own shell sets CLAUDE_CONFIG_DIR to says so and starts as
Separate account; a name like ~/.claude-backup starts as Ignore (KeelCore `OnboardingFolders.defaultChoice` explains every
default). **Back** / **Continue**; nothing is written on this screen. The choices and the Default name are applied when the
setup moves on to the last screen (`applyOnboardingFolderChoices` -> `applyClaudeFolderChoice` in
Accounts/AppModel+AddAccount.swift): Separate = `addFoundProfile`, Part of = `Config.linkedFolders`, Ignore =
`Config.ignoredFolders`. **Continue** goes on to the backup step. Only
the rows on screen when Continue was pressed count (`OnboardingFlowState.foldersSeen`): a folder Keel finds later is left
alone. Only ~/.claude, accounts and seen folders chosen Separate or Part of get "Show limits and status"
(`onboardingSetUpFolders`), and every screen names them by account, once each (`onboardingFolderName`: a "Part of" folder
is its account). The "Part of" segment follows the name typed for ~/.claude's row. When the choices or the name changed the account list and
no goal was set up, the last screen says "Keel's account list is updated. Nothing else was changed." With only ~/.claude,
screen 1 shows the same name block under the found line instead.

## The folders review (once, for upgrades from Keel 1.0.0)

`startFoldersReviewIfDue` (AppModel+Onboarding, called when Keel has read the logins) shows the folders step alone
(`onboardingFlow.isReview`, memory only) when the setup was done on an older Keel (`Config.foldersReviewed` false) and two
accounts share one Claude login (`AppModel.partOfSuggestions`). Never with the panel open (it shows on the next open). The
screen: "One login, one account", ~/.claude's name block, one row per such account with **Count <account> as part of
<account>** (the same confirm card as Settings; only Keel's list changes), then **Done** (`finishFoldersReview`: the typed
name is applied and `foldersReviewed` is saved). No eyebrow, no Skip, no Back, and no setup analytics. With nothing to
review it is marked done at once. The setup itself also marks it done (its folders step asks about every folder).

## The backup step (always, before the consent screen)

**Back up your settings first** (eyebrow "2 of 4", "3 of 5" after the folders step), tagged **Recommended**, with a small picture
above it (`OnboardingBackupPicture.swift`). It says what is in the backup and what never is (KeelCore `OnboardingBackup`; the
list comes from `BackupRules.plan`, so it cannot drift from what is saved) and where it is kept. The folders are
`onboardingBackupFolders()`: the Claude folders the setup will use (`onboardingSetUpFolders`: ~/.claude, the accounts, the
folders seen and not ignored on the folders step) and every Codex folder Keel knows, each only when it exists; the list and the
backup use this one value. **Back up now** calls `backUpNow(folders:done:)` (Settings/BackupsActions.swift): off the main thread
on the backup queue, the serial queue the first-launch backup runs on, so the two never overlap; a `.manual` backup (kept until
the person deletes it), or the newest backup when it already holds those folders unchanged
(`BackupService.backUpUnlessHeld`, usually the first-launch one). The button reads "Backing up…" and is disabled meanwhile;
then "Backed up: N files · 3:40 pm" with **Show in Finder** (that backup's folder; the setup stays open) and the button reads
**Continue**; a failure shows "Couldn't back up: <reason>." in red and the button tries again. **Skip** (Esc) goes on without
one; Keel still backs up by itself before its first change to a file. The state is `onboardingFlow.backup` (memory only); a
result that comes back after the setup closed is dropped. **Back** on the consent screen skips over this step (it holds no
choice and has no Back of its own): `OnboardingModel.screen(before:foldersShown:)`.

## The other screens

1. **What do you want Keel to do?** (eyebrow "1 of 4") What Keel found in one line ("Found Claude Code (Work, Personal) and Codex ·
   2 agents running", or "Keel didn't find Claude Code or Codex yet. They'll show up when you start one."), then goal rows. The
   whole row is a button (a `Checkbox`, the title in `Typo.name`, the line in `Typo.caption`). The primary button reads "Set up N
   things" and follows the ticks; with none it reads "Continue" (a step always comes next: the folders step or the backup step).
2. **Here's what changes** (eyebrow "3 of 4") One plain bullet per change, a closed **Details** with the exact files (the lines the confirm cards
   already build: `AccountText.connectClaudeDetails` per Claude Code folder, `guardInstallDetails()` for the pause check),
   **Back** and **Turn on**. Skipped when no ticked goal edits a file (then "Set up N things" applies at once).
3. **You're set.** (eyebrow "4 of 4", also when the consent screen was skipped) One row per goal with its real result, the Codex /hooks note, **Open at login**, **Share anonymous usage
   stats** (build with a key only), a line of tab hints, "Keel is free and needs no sign-up." and **Open Keel**. At the
   bottom, one line ("If Keel helps, a star on GitHub helps other people find it.") and **Star on GitHub** (the
   repository from `KEEL_REPO_URL`, Keel's own by default) open the browser and leave the setup open
   (`openSupportPage(..., closesPanel: false)`, usage stats `support_clicked` with `link` star). Keel asks for nothing else.

Every screen's content is in `IntroScroll` (OnboardingScenes.swift): it scrolls, so nothing is clipped at 380 × 600 (the
Codex note or a failed row with Try again only make the last screen taller), and while more content is below the visible part a
28 pt fade into the background sits at the bottom edge; it goes once the end is in view, so the last goal row is never
covered. Text beside a switch or a button takes the width that is left (no Spacer) and its row is as tall as the words
need at that width, so a caption such as "Keel starts when you log in, so limits are always in view." is never cut.

Keyboard: Return is the primary button on the first, backup and last screens and the folders step (not on the consent
screen: it takes a click). Esc is Skip on screen 1, the step's Skip on the backup step, and Back on the folders step and the
consent screen (StatusItemController's Esc monitor; on the last screen it finishes the setup). Every row and button has an accessibility label; the goal rows say "Selected" or "Not
selected"; each screen's title is announced to VoiceOver.

## The batch intent and the confirm cards

There are no confirm cards in the setup. Screen 2 is the one consent for all of them, and **Turn on** (or "Set up N things"
when no goal edits a file) is the confirmation. `applyOnboardingGoals(_:)` does what the cards' `onConfirm` closures do, by
calling the same "do it" code, in this order (the file edits run on `actionQueue`, one after another; a `DispatchGroup`
waits for all of them and the results come back to the main thread):

| Goal | The card it replaces | What the batch calls |
|---|---|---|
| Don't run out of usage | Show limits and status (`requestToggleClaudeConnection`); Pause agents near a limit (`requestSessionLimits(on:applyingPreset:)` -> `turnOnSessionLimits`) | `config.sessionLimits.enabled = true` + `applyNearLimitPreset()`, then one `reconcileGuards(completion:)`, then `connectProfile(_:toast:completion:)` for every Claude Code folder not connected (its guard goes in with it because the settings are already on) |
| Know when an agent needs me | Show limits and status; the macOS question that used to be asked at launch | `connectProfile` as above, and `platform.requestNotificationPermission` |
| Keep my Mac fast | Pause agents when memory is tight (`requestMemoryPause` -> `turnOnMemoryPause`) | `config.pauseOnMemory = .veryTight` (and `warnAt = .critical` unless alerts are off), then the same single `reconcileGuards` |
| Free up disk space | none (the scan is a button on Cleanup) | `scanWorkspace(trigger: .auto)` on the worktree queue |
| Keep the Mac awake on long runs | the footer switch | `setAwake(true, source: .onboarding)` |

`turnOnSessionLimits` and `turnOnMemoryPause` are private to their files and ask the guard to be reconciled each; the batch
mirrors their config lines and reconciles once for both. Results are worded in KeelCore (`OnboardingGoals.success` and
`failure`) and stored in `AppModel.onboardingFlow.results`.

## Where the state lives

`AppModel.onboardingFlow` (an `OnboardingFlowState`) holds the screen, the ticks, what is being set up and the results. It is
in the store, not in the views, because the panel's views and the view model are rebuilt every time the panel opens: the
macOS notification question can close the panel, and the person finds the setup where they left it. Skip and Open Keel reset
it. It is not saved: quitting mid-setup starts again at screen 1 (nothing was marked done); quitting during a replay opens the
normal panel next time (a replay never writes `Config.onboardingDone`).

## Notifications

`AppModel.start()` no longer asks for notification permission. It calls `Notifier.prepare()` (the delegate and the button
sets, which every launch needs). macOS is asked from goal "Know when an agent needs me" (`Notifier.requestAuthorization`), or the first
time Keel has a notification to send on a Mac that was never asked (`Notifier.deliver` checks the status first, and asks only when
it is still undecided, then sends the banner if the answer is yes). Macs that already answered, including everyone who was asked
at launch by an earlier version, are never asked again. `notification_permission_result` is sent only when macOS was really asked.

## Skip, Open Keel and "Play introduction"

- **Skip for now** (header, every screen but the last) writes nothing, marks the setup seen (`Config.onboardingDone`), leaves the
  usage-stats consent undecided and sends `onboarding_skipped` (`at_step`: `OnboardingModel.number`, 1 to 3, 4 the folders step,
  5 the backup step). It is not shown on the last screen: the setup is done.
- **Open Keel** applies Open at login as the switch shows (the existing login item path, with its "Keel is not in your
  Applications folder" note; a failure, or a copy that cannot open at login from where it is, comes back as the first toast)
  and the stats switch as the person left it, then marks the setup seen and sends `onboarding_completed`. Where Open at
  login cannot work at all (the disk image, a copy macOS moved, no Keel.app: `LoginItemText.cannotTurnOn`) the switch is
  off and dimmed, its place note says what to do, and Open Keel leaves the login item as it was
  (`OnboardingViewModel.openAtLoginCanApply`).
- **Play introduction** (Settings > Advanced) shows the screens again. Nothing is ticked, Open at login shows what it is now, and
  nothing is applied until the person ticks goals and presses the button. The replay lives in memory only
  (`onboardingFlow.isReplay`, read by `showsOnboarding`): `Config.onboardingDone` stays true, so quitting Keel during a replay
  does not bring back a first-run setup with its defaults ticked and Open at login on.

## How it fits

- `AppDelegate` opens the panel by itself once (`introductionOpened.v1` in UserDefaults), so the person sees the setup without
  having to find the menu bar item.
- What Keel found is read live (`profiles`, `discoveredCodexHomes`, `codexLimits`, `sessions`): if the panel opens before the first
  scan, the line and the goal rows fill in a moment later and the ticks follow.
- The panel's content is the setup, so Settings and the tabs are not reachable (Command-, does nothing) until Skip or Open Keel.
- The boat settles once on screen 1 (`OnboardingWaterStrip`, a TimelineView that stops itself after 3 seconds). The backup step's
  picture is the one loop in Keel (owner's request): a 3 s toss loop at 30 frames a second while that step waits, in a
  TimelineView that stops with the view and pauses once the box has closed; a still picture with Reduce motion. Moving between screens crossfades with a 4 pt drop (`OnboardingView`, DesignSystem/Motion.swift;
  a plain fade with Reduce motion). Recorded in docs/DECISIONS.md.

## The water and the boat

Along the bottom of the first and last screens sits the website's calm water (`OnboardingWater.swift`): a soft blue glow fading with depth,
four thin still wave lines, and the website's boat (coral hull, cream sails, navy outline, outboard motor) on the surface, its
hull and keel faintly visible under the water. The strip is 92 pt high. The boat's shapes are the website's SVG paths converted
one to one into native `Path`s (`KeelBoat.swift`, viewBox 200 × 172, waterline at y = 110), drawn at half size. On screen 1 the
boat starts a little low and tilted and settles once (`OnboardingModel.boatSettle`); on the last screen and with Reduce motion it is a
still picture. Its colours are the website's palette for dark and light (`BoatColors`), the one place outside `Tokens.swift` that
holds colour values.
