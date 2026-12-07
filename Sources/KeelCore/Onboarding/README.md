# Onboarding (KeelCore side)

The **rules of the first-launch setup**: four screens the person moves through at their own pace (1 goals,
2 "Back up your settings first", 3 "Here's what changes", 4 "You're set."), plus the folders step when needed, five goals, what each goal changes, and the words of each result. The
views and the work are in `Sources/Keel/Onboarding/` (read that README). No file here imports SwiftUI or AppKit.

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
| (2) | Keel found more Claude folders | Only when needed (see below); the eyebrows then count "of 5". |
| 2 | Back up your settings first | Recommended. What is in the backup (from `BackupRules.plan`) and what never is, where it is kept, Skip / Back up now (then Continue). Always shown. |
| 3 | Here's what changes | One plain bullet per change, a Details fold with the exact files, Back / Turn on. **Skipped** when no ticked goal edits a file (`OnboardingModel.skipsChangesScreen`). |
| 4 | You're set. | One row per goal with its real result (a check and words, or the cause and "Try again"), the Codex `/hooks` note when it applies, Open at login (on by default), "Share anonymous usage stats" (off), one line of tab hints, "Keel is free and needs no sign-up.", Open Keel. |

The eyebrow is "1 of 4" ... "4 of 4", also when the consent screen was skipped ("1 of 5" ... "5 of 5" with the folders
step). The order is `OnboardingModel.order(showsFolders:)`; Back on the consent screen goes past the backup step to the
choices (`screen(before:foldersShown:)`). Analytics numbers stay fixed per screen (`number`): 1 goals, 2 changes, 3 done,
4 folders, 5 backup.

## The goals

| Goal (id) | Row | Does (app side) | Ticked at first |
|---|---|---|---|
| `limits` | Don't run out of usage | Show limits and status on every Claude Code folder found, and Session limits at the 90% preset | yes (when an agent was found) |
| `needs_you` | Know when an agent needs me | the macOS notification question, and Show limits and status (Claude's "needs you" comes through its hooks) | yes (when an agent was found) |
| `memory` | Keep my Mac fast | Pause agents when memory is "Very tight", and the memory alert at "Very tight" | when the Mac has 16 GB or less |
| `disk` | Free up disk space | the first worktree scan, in the background | no |
| `awake` | Keep the Mac awake on long runs | Agent Awake on | no |

While neither Claude Code nor Codex was found, only memory, disk and awake are offered (`OnboardingGoals.offered`). A goal
that is already on changes nothing and is reported as already on. A replay ("Play introduction") ticks nothing at first.

## Files

| File | What it is |
|---|---|
| `OnboardingModel.swift` | The screens (`Screen`) and their order, the eyebrow, where Back goes, the fixed words, the rule "show the stats switch on the last screen only", the rule "skip screen 2", and `boatSettle(at:)`, the boat's one-time settle (once in `boatSettleSeconds`, then exactly still; the only motion in Keel that runs for seconds). |
| `OnboardingGoals.swift` | `OnboardingGoal` (id, title, caption), `OnboardingFound` and `OnboardingFacts` (what the app reads), `OnboardingGoals` (offered, default ticks by memory size, the found line, the primary button's count, `plan(goals:facts:)`, `codexTrustNote`, the words of each result), `OnboardingPlan`, `OnboardingChange`, `OnboardingDetailGroup`, `OnboardingGoalResult`. |
| `OnboardingBackup.swift` | The backup step: its words, `inItLines` ("What's in the backup", built from `BackupRules.plan`: one line per Claude folder, ~/.claude.json, one per Codex folder), `neverLines` (sign-ins, conversations, secret values with `BackupFilters.placeholder`'s words, shell files), the button and result words, and `OnboardingBackupState` (not started, running, done, failed). |
| `OnboardingFlowState.swift` | The value the app keeps while the setup runs: the screen, the backup step's state, what the person ticked by hand, what is being set up, the results, the Open at login switch, whether it is a replay or the one-time folders review (`isReview`: the folders step alone), and the folders step (picks, logins, the shell's CLAUDE_CONFIG_DIR folder, ~/.claude's name, the rows seen when Continue was pressed (on the review: its rows), whether the account list changed). |
| `OnboardingFolders.swift` | The folders step: `ClaudeFolderChoice` (Separate account, Part of <account> (`partOf`, raw value "same" as before), Ignore), `OnboardingFolderLogin`, `OnboardingFolder`, the rules (`showsStep`, `login`, `mayAskClaude`, `defaultChoice`, `looksLikeCopy`, `shellConfigDir`) and words (also the review's: "One login, one account"), and `ClaudeFolderLinks` (`Config.linkedFolders`, shared with Settings > Other Claude folders and the Now tab; the role of a folder is `FolderRoles` in Accounts). |

## Rules worth knowing

- **The folders step** shows only while a Claude folder besides ~/.claude is not an account (eyebrows "of 4"). The choice
  ticked at first (`OnboardingFolders.defaultChoice`): the folder the user's shell sets CLAUDE_CONFIG_DIR to -> Separate
  account; a copy-like name (backup, bak, old, copy, archive, tmp) -> Ignore; the same login as ~/.claude -> Part of
  ~/.claude's account (one login is one account);
  a different login -> Separate account; anything Keel cannot tell -> Ignore (nothing is created on a guess). A replay adds
  nothing by itself. Ignored folders never get "Show limits and status". Ignore is stored (`Config.ignoredFolders`), so
  Settings can tell it from "not chosen yet". ~/.claude's row carries "Always kept" and `AccountText.alwaysKeptLine`.
- **The folders review (upgrades from Keel 1.0.0).** 1.0.0 made every Claude folder an account, so two folders of one
  login became two accounts. Once, after the setup was done on an older Keel (`Config.foldersReviewed` false) and Keel
  has read the logins, the panel shows the folders step alone when accounts share a login: ~/.claude's name and, for
  each such account, "Count <account> as part of <account>" (its own confirm card), then Done. With nothing to review it
  is marked done without showing.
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

`OnboardingFoldersTests`: the folders step's defaults, words, eyebrows, flow picks and `Config.linkedFolders`.
`OnboardingBackupTests`: the backup step's place (order, eyebrows with and without the folders step, Back, analytics
number), its words, the list for one Claude folder with and without Codex (and that it is the plan's), "Never in it" against
`BackupRules.isLeftOut`, the filters and the shell fingerprints, and the button and result words.
`OnboardingModelTests`: the screens and words, the boat, the goals' titles and captions, what is offered, defaults by
memory size (16 GB is low), the found line, the count text, each goal's changes and the consent rule, the Codex note, the
result words, and the flow state (ticks, replay, merging a retry). `swift test --filter OnboardingModelTests`.
