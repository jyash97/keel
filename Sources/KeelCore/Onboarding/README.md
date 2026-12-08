# Onboarding (KeelCore side)

The **rules of the setup**: four screens the person moves through at their own pace (1 goals, 2 "Back up your settings
first", 3 "Here's what changes", 4 "You're set."), plus the folders step when needed, five goals, what each goal
changes, the words of each result, and which steps the person has already been through (`SetupSteps.swift`, so an update
shows only a step that is new). The views and the work are in `Sources/Keel/Onboarding/` (read that README). No file here
imports SwiftUI or AppKit.

**Flow:** how the data moves, step by step: [migration and the introduction](../../../docs/flows/migration.md).

Written for a senior React/TypeScript developer who is new to Swift.

## The idea

The old six-step, auto-advancing tour showed features but turned almost nothing on. The setup replaces it with a short
goal-based choice: pick what helps, read one list of what will change, press **Turn on**, see the real result of each
thing. Everything that can be decided without touching the Mac is decided here as a pure function, so it is tested;
the app only reads facts from the Mac (`OnboardingFacts`) and does the work.

## The screens

| # | Title | Content |
|---|---|---|
| 1 | What do you want Keel to do? | "Pick what helps. You can change any of it later." What Keel found in one line, five goal rows (a checkbox, a title, a quiet line), the primary button "Set up N things" (or "Continue" with none ticked). |
| (2) | Keel found more Claude folders | Only when there is a Claude folder or an account besides ~/.claude (see below); the eyebrows then count "of 5". "Your Claude folders" when every other folder is an account. |
| (terminals) | Should new terminals use the account you pick? | Only with two or more accounts (counting the folders step's choices), zsh, bash or fish, and the shell hook not on (`SetupSteps.applies`, `accountsAfterChoices`). What it means, the exact lines and file (`OnboardingTerminals.blockLines`, `fileLine`), how it comes out again, Not now / Turn on (Settings' connect path; the problem under the buttons). |
| (tabtitles) | Name terminal tabs by account? | Only with two or more accounts (counting the folders step's choices) and "Show the account in terminal tab titles" off. Tagged Optional: drawn tabs with the person's account names (`OnboardingTabTitles.previewTitles`), three lines, where to change it later, Not now / Turn on (the setting; Keel's own files only). |
| 2 | Back up your settings first | Recommended. What is in the backup (from `BackupRules.plan`) and what never is, where it is kept, Skip / Back up now (then Continue). Always shown. |
| (statusline) | Turn on Keel's status line | Never in the first setup. An account's status line off, replaced or missing its script (`OnboardingStatusLine.rows`; ignored folders and project overrides never count): one row each with its state, the drawn status line (`StatusLinePreview`), Not now / Turn on for N accounts (the usual card, then `connectProfile` per folder). |
| 3 | Here's what changes | One plain bullet per change, the drawn status line (`StatusLinePreview`) when "Show limits and status" is turned on, a Details fold with the exact files, Back / Turn on. **Skipped** when no ticked goal edits a file (`OnboardingModel.skipsChangesScreen`). |
| 4 | You're set. | One row per goal with its real result (a check and words, or the cause and "Try again"), the Codex `/hooks` note when it applies, Open at login (on by default), "Share anonymous usage stats" (off), one line of tab hints, "Keel is free and needs no sign-up.", Open Keel. |

The eyebrow is "1 of 4" ... "4 of 4", also when the consent screen was skipped ("1 of 5" ... "5 of 5" with the folders
step). The order is `OnboardingModel.setupOrder` (`order(showsFolders:)` for the full setup); Back on the consent screen
goes past the backup step to the choices (`previous(before:in:)`, `screen(before:foldersShown:)`). Analytics numbers stay
fixed per screen (`number`): 1 goals, 2 changes, 3 done, 4 folders, 5 backup, 6 terminals, 7 statusline, 8 tabtitles. The order is
goals, folders, terminals, tabtitles, backup, statusline, changes, done; Back never lands on the backup, terminals, tab titles or status line
step (`passedOverByBack`), and Esc on each of them is its own Skip / Not now. The terminals step follows the folders
step's choices while the person is on screen 1 or the folders step, and is fixed once they go past it.

## Steps remembered one by one

Every step has a fixed id (`Screen.id`: "goals", "folders", "backup", "changes", "done", "terminals", "statusline", "tabtitles"), and `Config.setupStepsSeen`
lists the ones the person got past (`SetupSteps.seen(after:steps:seen:)`): Continue, the step's own Skip, the setup going
on without it (the consent screen when nothing edits a file), Open Keel, or "Skip for now" (every step of the run).
**Later** marks nothing. Ids this version does not know are kept.

| Run (`SetupRun`) | Steps | When |
|---|---|---|
| `first` | every step that applies (`SetupSteps.applies`) | until `Config.onboardingDone`; the panel opens by itself once |
| `replay` | every step that applies, nothing ticked | Run setup again (Settings > Advanced, the menu bar icon's menu) |
| `newSteps` | `SetupSteps.stepsToShow(seen:applying:)`: unseen and applying, in the setup's order (screen 1 brings the consent screen and "You're set." with it; without screen 1 the consent screen is left out, as nothing is ticked) | after an update, when the person clicks the menu bar icon; eyebrow "New in Keel · 1 of 2", Later |

Files from before the list get one (`SetupSteps.migratedSeen`): a finished setup counts Keel 1.0.0's steps (goals,
changes, done) as seen, and "folders" too when the old one-time folders review was closed (`foldersReviewed`, read only
for this). So an update from 1.0.0 shows the folders step (when it applies) and the backup step, nothing else. A run of
new steps without "You're set." ends with "All set." (`SetupSteps.allSetLine`).

### Adding a setup step later (the whole recipe)

1. **The case and its id.** Add the case at the END of `OnboardingModel.Screen` (its raw value is its analytics number
   minus one, so no other number moves), its id in `Screen.id` (never renamed or reused), and its place in
   `OnboardingModel.setupOrder`. `SetupStepsTests.testEveryStepHasAFixedIdAndAPlaceInTheSetup` fails until both are there.
2. **Its "applies" rule.** One line in `SetupSteps.applies` (the compiler asks for it); a fact it needs goes into
   `SetupStepFacts` and is filled in `AppModel.onboardingStepFacts()`.
3. **Its view.** A screen in `Sources/Keel/Onboarding/OnboardingScenes.swift` that calls `vm.screenShown(.yours)` and
   announces its title, with a primary button whose intent (in the view model) ends with `app.skipOnboardingStep()`: on
   to the next step, marked seen. Its line in `OnboardingView`'s switch, and its Esc in `OnboardingModel.escape` (both
   switches, so the compiler asks for them).

Nothing else: the seen list, "New in Keel · 1 of 1" for people who update, Later, Run setup again, the eyebrows, Back
and the analytics number all follow from these.

## The goals

| Goal (id) | Row | Does (app side) | Ticked at first |
|---|---|---|---|
| `limits` | Don't run out of usage | Show limits and status on every Claude Code folder found, and Session limits at the 90% preset | yes (when an agent was found) |
| `needs_you` | Know when an agent needs me | the macOS notification question, and Show limits and status (Claude's "needs you" comes through its hooks) | yes (when an agent was found) |
| `memory` | Keep my Mac fast | Pause agents when memory is "Very tight", and the memory alert at "Very tight" | when the Mac has 16 GB or less |
| `disk` | Free up disk space | the first worktree scan, in the background | no |
| `awake` | Keep the Mac awake on long runs | Agent Awake on | no |

While neither Claude Code nor Codex was found, only memory, disk and awake are offered (`OnboardingGoals.offered`). A goal
that is already on changes nothing and is reported as already on. A replay ("Run setup again") ticks nothing at first, and a run of new steps without screen 1 ticks nothing at all.

## Files

| File | What it is |
|---|---|
| `SetupSteps.swift` | The remembered steps: `SetupStepFacts` and `applies` (which steps apply now), `stepsToShow` (a run after an update), `SetupStepEnd` and `seen(after:)` (what each way out marks), `migratedSeen` (files from before the list), and the words "Later", "New in Keel · 1 of 2", "All set.", "Run setup again". |
| `OnboardingModel.swift` | The screens (`Screen`, each with its fixed `id`) and their order (`setupOrder`), the eyebrow, where Back and next go, Esc on each step (`escape`), the fixed words, the rule "show the stats switch on the last screen only", the rule "skip screen 2", and `boatSettle(at:)`, the boat's one-time settle (once in `boatSettleSeconds`, then exactly still; the only motion in Keel that runs for seconds). |
| `OnboardingGoals.swift` | `OnboardingGoal` (id, title, caption), `OnboardingFound` and `OnboardingFacts` (what the app reads), `OnboardingGoals` (offered, default ticks by memory size, the found line, the primary button's count, `plan(goals:facts:)`, `codexTrustNote`, the words of each result), `OnboardingPlan`, `OnboardingChange`, `OnboardingDetailGroup`, `OnboardingGoalResult`. |
| `OnboardingBackup.swift` | The backup step: its words, `inItLines` ("What's in the backup", built from `BackupRules.plan`: one line per Claude folder, ~/.claude.json, one per Codex folder), `neverLines` (sign-ins, conversations, secret values with `BackupFilters.placeholder`'s words, shell files), the button and result words, and `OnboardingBackupState` (not started, running, done, failed). |
| `OnboardingFlowState.swift` | The value the app keeps while the setup runs: the screen, the backup step's state, what the person ticked by hand, what is being set up, the results, the Open at login switch, the kind of run (`SetupRun`: first, replay, newSteps) and its steps, and the folders step (picks, logins, the shell's CLAUDE_CONFIG_DIR folder, ~/.claude's name, the rows seen when Continue was pressed, whether the account list changed). |
| `OnboardingTabTitles.swift` | The tab titles step: the words (title, the Optional tag, three lines, where to change it later) and the drawn tabs' titles (`previewTitles`). |
| `OnboardingTerminals.swift` | The terminals step: `OnboardingTerminalsState` (not started, working, failed), the words, the file line, the exact lines (`blockLines`, the same as `ShellHookRules.insert` / `fishFileContent`) and the undo line. |
| `OnboardingStatusLine.swift` | The status line step: `StatusLineFolderState` (on, off, replaced, script missing), `OnboardingStatusLineFolder`, `rows` (one per account; ignored folders and project overrides never count), `OnboardingStatusLineState`, the words. |
| `StatusLinePreview.swift` | The drawn status line's sample (`sample(account:)`, which must match `KeelScripts.statusLine`'s output; a test runs the real script against it), the prompt line and the caption. |
| `OnboardingSignIn.swift` | "Not signed in to Claude yet", "Codex: not signed in yet" (only from states Keel already has; unknown says nothing) and the hint under such a row. |
| `OnboardingFolders.swift` | The folders step: `ClaudeFolderChoice` (Separate account, Part of <account> (`partOf`, raw value "same" as before), Ignore), `OnboardingFolderLogin`, `OnboardingFolder`, the rules (`showsStep`, `stepTitle`, `login`, `mayAskClaude`, `defaultChoice`, `looksLikeCopy`, `shellConfigDir`), the accounts on the step (`OnboardingAccountRow`, `accountRows`, `accountDefaultChoice`, `OnboardingAccountChange`, `accountChanges`, the card's words), and `ClaudeFolderLinks` (`Config.linkedFolders`, shared with Settings > Other Claude folders and the Now tab; the role of a folder is `FolderRoles` in Accounts). |

## Rules worth knowing

- **The folders step** shows only while there is a Claude folder or an account besides ~/.claude (else eyebrows "of 4").
  A found folder's choice ticked at first (`OnboardingFolders.defaultChoice`): the folder the user's shell sets
  CLAUDE_CONFIG_DIR to -> Separate account; a copy-like name (backup, bak, old, copy, archive, tmp) -> Ignore; the same
  login as ~/.claude -> Part of ~/.claude's account (one login is one account); a different login -> Separate account;
  anything Keel cannot tell -> Ignore (nothing is created on a guess). A choice made before (a link, an Ignore) stays as
  it is. A replay adds nothing by itself. Ignored folders never get "Show limits and status". Ignore is stored (`Config.ignoredFolders`), so
  Settings can tell it from "not chosen yet". ~/.claude's row carries "Always kept" and `AccountText.alwaysKeptLine`.
- **Accounts on the folders step.** Every account besides ~/.claude's has a row with the same three choices, for what it
  is now: Separate account (ticked at first: it stays), Part of <account> (ticked at first only when Keel thinks it shares
  a login with that account, `AccountRules.partOfSuggestions`, with "Signed in as the same login as Work" on the row; else
  "Part of" means ~/.claude's account) and Ignore (taken off Keel's list, as Settings' Remove). `accountChanges` lists what
  Continue does: every Part of first (following a chain to its end; dropped when its account is itself leaving the list),
  then every Ignore. The app applies them behind one confirm card. ~/.claude's account is never changed. This replaced the
  one-time folders review for upgrades from 1.0.0 (`foldersReviewed`).
- **Ticks are defaults plus overrides.** `OnboardingFlowState.selection` is the default for this Mac (none on a replay)
  changed by what the person clicked, then cut down to the goals offered. So a Claude folder found a second after the panel
  opened simply appears ticked; a goal the person unticked stays unticked.
- **The plan decides screen 2.** `plan(...).editsFiles` is true when a change edits a Claude Code settings file or a Codex
  `hooks.json`: connecting Claude Code, the 90% pause, the memory pause (both need the pause check in those files). The
  notification question, the scan and Agent Awake edit no file. With no agent found the memory pause only sets Keel's own setting.
- **Show limits and status** is needed by limits, "needs you" and the memory pause (the pause check lives in a connected
  settings file), so any of them lists it, for the folders that do not have it yet.
- **The Codex note** ("One more step for Codex: in a Codex session, type /hooks and choose Trust for Keel.") appears
  when Codex was found and a pause goal (limits or memory) worked.
- **Words:** sentence case, plain, no exclamation marks, nothing claimed that is not done. A failure is the cause in words
  plus "Try again"; the notification "no" has no retry (macOS asks once) and points to System Settings > Notifications (macOS, not Keel).
- **Usage stats** carry only fixed ids: `onboarding_goals_chosen` (ids), `onboarding_applied` (`id:ok` or `id:failed`),
  `notification_permission_result` (granted or denied); never the words of a result.
- **The boat** starts 2.6 pt low and tilted, rocks, and is exactly at rest after 3 s; there is no loop. With Reduce motion
  it is a still picture.

## Tests

`OnboardingFoldersTests`: the folders step's defaults, words, eyebrows, flow picks, the accounts' rows (Separate, or
Part of with its reason on a shared login) and the changes Continue makes, and `Config.linkedFolders`.
`OnboardingBackupTests`: the backup step's place (order, eyebrows with and without the folders step, Back, analytics
number), its words, the list for one Claude folder with and without Codex (and that it is the plan's), "Never in it" against
`BackupRules.isLeftOut`, the filters and the shell fingerprints, and the button and result words.
`OnboardingNewStepsTests`: the terminals step's rule (one account, two, the hook on, another shell, a folder chosen Separate
account), the status line step's rule (all on, one off, the first setup, a project override only, an ignored folder, a
folder that is part of an account) and rows, the order, numbers, Back and Esc, the eyebrows, the upgrades (two accounts:
"New in Keel · 1 of 1"; from 1.0.0 with Personal's status line off: folders, terminals, backup, statusline), the words,
the sign-in lines, and the drawn status line against the real script.
`SetupStepsTests`: the fixed ids and the order, an update from 1.0.0 (folders when it applies, and backup), a file with
`foldersReviewed` (backup only), a fresh install (every step that applies), nothing new, what Continue, Skip, Skip for now
and Later mark, unknown ids kept, a run of only some steps (no goal ticked, Back and next), Esc per step, the eyebrow
"New in Keel · 1 of 2" and the words.
`OnboardingModelTests`: the screens and words, the boat, the goals' titles and captions, what is offered, defaults by
memory size (16 GB is low), the found line, the count text, each goal's changes and the consent rule, the Codex note, the
result words, and the flow state (ticks, replay, merging a retry). `swift test --filter OnboardingModelTests`.
