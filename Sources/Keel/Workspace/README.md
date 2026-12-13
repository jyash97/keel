# Workspace (app side)

This folder is the Workspace tab on screen (called **Cleanup** on the tab bar; the enum case and the analytics
tab id stay `workspace`): the model extension that scans and cleans, the view model
that holds the checkboxes and builds the labels and confirm cards, and the SwiftUI view. The engine
(git, rules, the delete and the Trash, the cache file) is in `Sources/KeelCore/Workspace/`; read its README for how a
worktree is judged old ("stale" in code) or kept safe ("protected" in code) and for the safety rules.

Written for a senior React/TypeScript developer who is new to Swift.

## What, why, how

**What the user sees** (third tab, "Cleanup"). Under the tab bar a line says what the tab is for: "Old copies
of your projects that agents made (git worktrees), and the space they use." (`PanelTab.subtitle`, drawn by
`TabSubtitle`). Four states, chosen by `WorkspaceViewModel.phase`:

- **No folders chosen yet** (no scan folder is set and no default folder exists): a note ("Choose the folders where you
  keep code. ...") with an add-a-folder button.
- **Find old copies of your projects** (never scanned): a "Find old copies" button. "Looking only reads; nothing
  is changed."
- **Looking...**: "Going through your project folders. This can take a minute."
- **Scanned**: "4.2 GB in 6 old worktrees" (or "Measuring sizes..." while the sizes arrive), a line like
  "12 worktrees in 4 repos · scanned 2 min ago", the **Old worktrees** list with a checkbox per row (all
  ticked, reasons like "Merged and untouched for 14 days") under a "Select all" box with "9 of 12 selected"
  (a dash when some are ticked; a click ticks all, or clears all when all are ticked), two quiet lines on what the
  buttons do, a collapsed row "Kept safe: 3 — they have unsaved work"
  (lock icon; each row says why it is kept, for example "Has changes you haven't saved — kept", and has Show in
  Finder and Open in Terminal; ticking one brings the red "Remove N anyway · size" button into the sticky bar),
  and "N deleted copies are still listed by git" with a "Tidy up" button. Nothing old: "Nothing to clean up"
  with the reason, and the Old worktrees list is left out.
- **Blocked folders** (any scanned state, above the results): when the scan could not read a scan folder (or a
  protected place under one, like `~/Desktop` under `~`) because macOS said no, one warning card per place
  (`BlockedFolderCardModel`, several scan folders in one place share a card): "macOS isn't letting Keel read
  Desktop" (Documents, Downloads, iCloud Drive, a volume's name, or `~/folder` for a plain unreadable folder) and
  "Keel can't look for worktrees there, so anything in it is missing from this list. If you pressed Don't Allow, ask
  again, or turn Keel on in System Settings." Buttons: **Ask again** (only with a privacy service to reset and an
  app bundle id, so not under `swift run`), **Open System Settings**, and for each scan folder in that place a quiet
  **Remove folder**. The heading then reads "Nothing found in the folders Keel could read", never "Nothing to clean up".

**The sticky action bar.** The removal buttons are not in the scrolling list: `WorkspaceActionBar` (in
`WorkspaceView.swift`) is pinned under it, so "Move to Trash" is never hidden below the rows. `PanelView` draws it
between the scrolling content and the Agent Awake footer, only for the Cleanup tab (outside the `ScrollView`, so it
never covers the last rows). Top to bottom: "Removing 3 worktrees…" (only while an action runs), the choice
one row: the full-width main button "Move 3 to Trash · 2.1 GB" (or, red, "Delete 3 · 2.1 GB" when Delete for good
is chosen) and a "…" Options menu beside it with Move to Trash | Delete for good (the Trash is the default; a stored
mode counts only once the person picked one, `Config.worktreeRemovalChosen`; the confirm card for Delete for good has
a red title and button), Delete merged PR branches (git branch -d) and "Remove node_modules · 1.4 GB". One quiet line
under the row says what the button does with those choices ("Moves to the Trash · branches stay",
`WorkspaceViewModel.removalSummary`; red when it deletes for good), so nothing in the menu is hidden. The bar is kept
to one row so the list gets the height. It has the panel's raised colour and a top hairline, and it is hidden when
there is nothing to remove (`WorkspaceViewModel.showsActionBar`: a finished scan with old worktrees, or with
kept-safe ones ticked); the "Removing…" line then shows in the list instead. Ticked kept-safe worktrees get their red
"Remove N anyway · size" button in the bar too, so it never scrolls out of view: in the main button's place when no
old worktree is ticked (the line under it then reads "Saves unsaved work first · moves to the Trash · branches stay",
`ProtectedRemovalPlan.barSummary`), or as its own row with that line above the main row when both are ticked.

Every confirm card is one sentence ("Delete 6 old worktrees permanently?") with a Details list under it; the list is
open when it has 5 lines or fewer (`ConfirmRequest.listDetails`) and behind a closed Details link above that.

The Now tab also shows a one-line cleanup row ("1.4 GB · 3 old worktrees you can remove", built in
`NowViewModel`) that links here. It is left out when a scan found nothing old, unless a scan folder could not be
read: then it is "Keel can't read Desktop" · "Old copies there are missing from Cleanup" with **Fix**, which opens
this tab.

**Why.** To get disk space back from forgotten worktrees without ever risking unsaved work. Decisions
(from `docs/DECISIONS.md`) that shape this side:

- *Nothing destructive without a list*: every button opens a confirm card (`requestConfirm`) listing
  each worktree, its size, and the branch that will be deleted. The list captured for the card is the
  list acted on.
- *A size is only named when every item has been measured*; otherwise the card says "measuring".
- *Selections survive the panel closing* (`PanelUIState`): the panel's view tree and view models are
  thrown away on every close, and an un-ticked worktree must not silently tick itself again and re-arm
  "Delete 69".
- *Kept-safe ("protected") worktrees are explicit opt-in*: never pre-selected, never in "Select all", a separate red
  button.
- *The last scan is cached* and shown at launch, then refreshed in the background.
- *Quiet motion* (DesignSystem/Motion.swift): removed rows fade and shrink out, the main button's words crossfade,
  the folds open with a turning chevron; nothing moves while sizes come in. The whole row is clickable (design rules).

**How (click to screen).**

```
WorkspaceView (SwiftUI)  --taps-->  WorkspaceViewModel  --intents-->  AppModel (+Workspace)
                                      |  selection in PanelUIState         |
                                      |  confirm card: app.requestConfirm  |
                                      v                                    v
                                  labels, rows                  worktreeQueue: WorktreeService.scan
                                                                sizeQueue:     WorktreeSizer (1 at a time)
                                                                actionQueue:   WorktreeActions / ProtectedWorktreeRemover
                                                                         |  DispatchQueue.main.async
                                                                         v
                                              @Published worktrees, isScanning..., isSizing..., isWorkspaceBusy
```

1. **Launch.** `restoreWorkspaceFromCache()` reads `workspace-cache.json` on `worktreeQueue`, publishes it
   (so the tab is not empty), seeds the size cache from it, and 5 seconds later starts a background
   scan without re-measuring.
2. **Scan** (`scanWorkspace(remeasure:)`): only on demand (the "Find old copies" / "Check again" button, after an action, or
   the launch refresh). One scan at a time; a scan requested while another runs sets
   `rescanAfterCurrentScan`. The user's "Check again" clears remembered sizes; an action's follow-up scan keeps
   sizes for worktrees still at the same commit.
3. **`finishScan`** prunes selection ids of worktrees that are gone, reuses cached sizes, publishes,
   saves the cache, starts **sizing** (one worktree at a time, cancellable with a `CancelToken`,
   published progressively), and tells the Library that repos may have changed
   (`workspaceReposMayHaveChanged`).
4. **Blocked folders** (`AppModel+FolderAccess.swift`). `blockedScanFolders` is `worktrees.blocked` limited to scan
   folders still in the list. **Ask again** calls `PlatformActions.resetFolderAccess(service:)`: `/usr/bin/tccutil
   reset <service> <Bundle.main.bundleIdentifier>` with an argument array (no shell, no admin rights: it resets a
   user-level service for Keel's own app) on a background queue, greying the button (`isResettingFolderAccess`).
   On success a scan starts at once (after a running clean-up action if one runs); its first read of the folder
   brings back macOS's prompt, and Allow lets that same scan find the repos. On failure a red toast says why
   ("Keel couldn't ask macOS again: …") and System Settings opens 1.5 s later. **Open System Settings** opens Files
   and Folders (`FolderAccessRules.settingsAddress`), closes the panel and sets `rescanWhenActiveAgain`: the next
   time Keel becomes the active app (`AppDelegate`'s didBecomeActive observer) it scans once. **Remove folder** is
   `removeScanFolder` plus dropping that folder's blocked entries at once. A build signed ad hoc is a new identity
   to macOS after each rebuild, so it may be asked as a new app. No notification is sent for any of this.
5. **Actions** (`trashWorktrees`, `removeProtectedWorktrees`, `trashNodeModules`, `pruneWorktreeRecords`)
   are optimistic. On the main queue, at once: `isWorkspaceBusy`, sizing cancelled, `workspaceActionNote`
   ("Removing 3 worktrees…", drawn as one quiet line), and the chosen rows leave `worktrees.worktrees` with their
   ticks (`removeRowsNow`). Then the work runs on `actionQueue`. When it ends (main queue): worktrees an action
   skipped (the safety re-check failed) are put back with their old data and ticks (`putBack`), a worktree whose
   git record could not be removed (old or protected) shows as "deleted folder still listed" (`deletedCopy`), the busy flag and note clear, the
   cache is saved, sizing resumes, and the toast says what really happened (skipped items and the first reason
   are included). **No full scan follows**: "Check again" still scans everything. For `trashWorktrees` in
   delete mode the folders were only renamed on `actionQueue`; the `rm -rf` runs afterwards on the
   `DeletingFolders` queue, after the toast. Every action starts with `canStartWorkspaceAction`: while a scan
   runs it refuses with the toast "Wait for the scan to finish.", and while another action runs it does
   nothing. The exception is removing old worktrees, the common one: confirmed while a scan runs (for
   example the one that starts a few seconds after the tab opens), the rows leave the list at once and are
   kept in `removalAfterScan` (with the Delete or Trash choice the card confirmed, which is then locked until the removal ends); `finishScan` leaves them out of its result and then starts the removal of
   the rows as confirmed (ones that scan no longer finds are dropped), with the same safety re-checks; a
   rescan asked for meanwhile runs when the removal ends (`finishWorkspaceAction`). The view model greys the buttons too, but this check is the rule; the rest of the tab stays usable.

In React terms: `AppModel+Workspace` is the slice with its thunks (`scanWorkspace`,
`trashWorktrees` ...), `WorkspaceViewModel` is a `useWorkspace()` hook returning ready-to-render props
and handlers, `PanelUIState` is state lifted out of the component tree so it survives unmounting, and
`WorkspaceView` is a dumb component.

## Files in reading order

| File | What it is |
| --- | --- |
| `AppModel+Workspace.swift` | The store side: `scanRoots` (the user's list or the default folders that exist), the cache restore and save, `scanWorkspace`, `finishScan`, progressive sizing, the optimistic list helpers (`removeRowsNow`, `putBack`, `finishWorkspaceAction`), the four actions with their toasts, `openFolderInTerminal`. |
| `WorkspaceViewModel.swift` | `Phase`, the row models (`WorktreeRowModel`, `ProtectedRowModel`), every label and number ("Delete 3 · 2.1 GB"), the selection (stored in `PanelUIState`), and the plain-language reasons (from `WorkspaceText`), the intents that build confirm cards (`requestTrash`, `requestTrashNodeModules`, `requestRemoveProtected`, `requestPrune`). The buttons are disabled while a scan or an action runs, so a scan cannot publish an older list over an action's result. `actionNote` is the "Removing N worktrees…" line. |
| `AppModel+FolderAccess.swift` | The blocked-folder card's intents: `blockedScanFolders`, `canAskFolderAccessAgain`, `askFolderAccessAgain(kind:)` (tccutil reset, then scan), `openFilesAndFoldersSettings`, `rescanIfFolderAccessMayHaveChanged` (called when Keel becomes active), `removeBlockedScanFolder`. |
| `WorkspaceView.swift` | Rendering only: the four phases, the closed "Folders and age" section under the results (`foldersAndAge`: the scan folders with Remove and "Add a folder…", and "Counts as old after"), the big number, the old worktrees list, the kept-safe disclosure, `WorkspaceActionBar` (the sticky one-row bar: the main button, the "…" Options menu with the removal choice, the branch choice and Remove node_modules, the line saying what the button does, and the "Removing…" line), the footnote ("Old worktrees are deleted for good. node_modules folders go to the Trash.", or the Trash wording). |

Shared pieces it uses: `PanelUIState` and `ConfirmRequest` (Store), `ConfirmCard`, `EmptyNote`,
`SectionHeader`, `RowGroup`, `Checkbox`, `TabSubtitle` (Panel), `TextButton` (DesignSystem), `PanelViewModel` (creates the
`WorkspaceViewModel`), and `PlatformActions.revealInFinder` / `openFolderInTerminal` / `openFilesAndFoldersSettings` /
`resetFolderAccess` / `ownBundleIdentifier` (App).

## Permissions, safety and privacy

- A scan only reads (git read-only commands with repo-configured programs switched off; see the
  KeelCore README). Reading `~/Documents`, `~/Desktop` and `~/Downloads` is never done unless you add
  those folders yourself (**Add a folder…** under "Folders and age" on this tab).
- `tccutil` runs only when you press **Ask again** on a blocked-folder card, only for Keel's own bundle id
  (read in the platform layer, never passed in) and only for the five services in
  `FolderAccessRules.resettableServices`. Which folders were blocked is never written to the cache.
- Old worktrees go to the Trash by default (after the safety re-checks; the "Move to Trash | Delete for good" choice in the bar at the bottom of this tab can delete them for good instead);
  `node_modules` and kept-safe worktrees always go to the Trash. Branches stay unless "Delete merged PR branches" (the
  tick box above the main button, `Config.deleteMergedBranches`, off by default) is ticked; then merged ones are
  removed only with `git branch -d`, never the default branch. The choice travels with the confirmed removal.
- "Open in Terminal" uses `NSWorkspace` to open the folder in Terminal.app, which needs no Automation
  permission. Show in Finder opens Finder. Both close the panel because another app comes forward.
- The workspace cache stores paths, names, commit ids, flags and sizes (0600), no file contents.

## Performance and memory

- No timer. Nothing runs until a scan is asked for, apart from the one launch refresh.
- Sizing is one worktree at a time inside an `autoreleasepool`, on its own utility queue, and stops
  when an action or a new scan begins.
- Only old, kept-safe and in-use worktrees are measured; prunable records have no folder to measure.
- `worktreeSizeCache` holds one small entry per measured worktree and is cleared of paths that are gone.

## Limits and next steps

- Scans are manual; the tab does not refresh itself while open. After an action the list is edited, not scanned:
  a worktree's "merged" or "stale" state is not recomputed until the next scan.
- No undo for a deleted worktree (the Trash setting keeps one).
- A worktree open only in an editor (no shell inside it) is not seen as "in use".
- The toast reports at most the first skipped reason; the confirm cards are the full record.
- A kept-safe worktree that is skipped after its changes were stashed comes back in the list as the scan saw it
  (still "unsaved") until the next scan.
- Checks that need a Mac (a cold scan, an unplugged drive, removing a kept-safe worktree): [Manual tests](../../../docs/MANUAL_TESTS.md#cleanup-tab).

## Tests

The view model and store have no unit tests (they need AppKit and a live `AppModel`); the rules they call
do. See `Sources/KeelCore/Workspace/README.md` for the list: `StaleRulesTests`,
`ProtectedRemovalPlanTests`, `WorktreeRecordsGitTests`, `WorkspaceCacheTests` and the rest.

```
swift test --filter StaleRulesTests
swift test --filter ProtectedRemovalPlanTests
swift test --filter WorkspaceCacheTests
```

By hand: [Manual tests](../../../docs/MANUAL_TESTS.md#cleanup-tab).
