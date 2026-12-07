# Workspace (KeelCore side)

This folder is the engine of the **Workspace** tab: it finds the git repositories in your scan
folders, lists their linked worktrees, decides which are stale and which are protected, measures how
much disk they use, and carries out the clean-ups (delete old worktrees or move them to the Trash, remove protected work safely,
prune the records of folders that are already gone). It has no UI. The screen and the store are in
`Sources/Keel/Workspace/` (read that README for the states and the buttons).

Written for a senior React/TypeScript developer who is new to Swift. No file here imports SwiftUI or
AppKit.

## What, why, how

**What the user sees** (the tab is called Cleanup). One big number ("14.2 GB in 5 old worktrees"), a list of
**old worktrees** (what the engine calls stale) with checkboxes (all ticked) and plain reasons ("Merged and
untouched for 14 days"), a button that names the action and the amount ("Move 5 to Trash · 14.2 GB", or "Delete 5 · 14.2 GB" with Delete for good), a
second button for `node_modules` only ("Remove node_modules · 1.1 GB"), a collapsed row "Kept safe: 3 — they
have unsaved work" (the engine's protected group), and "N deleted copies are still listed by git" with a
"Tidy up" button. The plain wording lives in `WorkspaceText.swift` and `StaleRules.staleReason`;
the stored `protectionReason` strings stay technical because the rules and the cache depend on them. Old worktrees go to the Trash
by default (the Cleanup tab's "Move to Trash | Delete for good" choice can delete them for good instead); `node_modules` and kept-safe worktrees go to the Trash.

**Why.** Agents and humans create a git worktree per task and forget them. Each can hold gigabytes.
Decisions from `docs/DECISIONS.md` that live here:

- *Old worktrees can be deleted for good, behind the re-checks* (a choice; the Trash is the default, see
  `docs/DECISIONS.md`, "Permanent delete for old worktrees"). With Delete for good chosen the folder is renamed to `.<name>.keel-deleting-<8 hex>` in its own
  parent (instant), git's record (and, when ticked, the merged branch) are handled, then `/bin/rm -rf --` runs on that hidden
  folder in the background (`DeletingFolders`, behind a path guard). `node_modules` and protected worktrees still
  use `FileManager.trashItem`, and so do old worktrees with "Move to Trash" (the default) on the Cleanup tab. Branches only when "Delete merged PR branches" is ticked, and only with `git branch -d`.
- *Git never runs repo-configured programs* (`core.fsmonitor=false`, `core.hooksPath=/dev/null`,
  `log.showSignature=false`, `submodule.recurse=false` from `Shell.safeGitConfig`; `status` always
  with `--ignore-submodules=all`); repos with repo-local filters are not inspected (`GitFilterRules`).
- *Never delete a branch with unique commits; never the default branch.* Protected worktrees are
  removable only on explicit selection: stash first, rescue branch for a detached HEAD, skip on any
  failure (`ProtectedRemovalPlan`, `ProtectedWorktreeRemover`).
- *Prune removes only the records the user confirmed*, one `git worktree remove <path>` each, never
  the repo-wide `git worktree prune`, which could drop worktrees on an unplugged drive (`WorktreeRecords`).
- *The last scan is cached on disk* (`workspace-cache.json`, tolerant decoding) so updates do not
  forget it, and it is refreshed in the background (`WorkspaceCacheStore`).
- *Nothing destructive without a list*: the list on the confirm card is exactly the list acted on.

**How (disk to screen).**

```
scan (on demand: first Scan, Rescan, after an action, ~5 s after launch from the cache)
  RepoDiscovery.discover(roots)          breadth-first walk, depth 4; a folder with a .git DIRECTORY is a repo;
                                         hidden folders are skipped, but Keel's own `.<name>.keel-deleting-<8 hex>`
                                         leftovers are collected and deleted in the background
  ProcessScanner.userCwdOwners()         one libproc pass: which folders are open in some process
  per repo, WorktreeService.inspectRepo:
     git worktree list --porcelain        -> WorktreePorcelainParser -> [RawWorktree]
     default branch: origin/HEAD, else main / master (local, then remote)
     per worktree:
        folder gone (prunable)            -> only "prune record" applies; no more git commands
        filters / submodules check        GitFilterRules (git config --show-scope ...)
        merged?     git merge-base --is-ancestor HEAD <default>
        dirty?      git status --porcelain --untracked-files=normal --ignore-submodules=all
                    (skipped when the repo has own filters; untracked files always count, whatever
                    status.showUntrackedFiles says)
        unpushed?   git rev-list --count HEAD --not --remotes
        activity    newest of last commit time, mtime of the worktree's private index and HEAD
        in use?     some process has its cwd inside it
        StaleRules.protectionReason / isStale
                                         a folder it cannot list for lack of permission (macOS privacy after
                                         "Don't Allow", or chmod) -> BlockedFolder, when it is a scan folder or a
                                         protected place itself (FolderAccessRules.shouldReport)
  -> WorktreeReport (worktrees, repoCount, repoPaths, scannedAt, blocked)
sizes, one worktree at a time on its own queue: WorktreeSizer.measure (disk allocation, node_modules part)
cache: WorkspaceCacheStore.save after the scan and after sizing
```

In React terms: `WorktreeService` is the data loader (all `git` is read-only here), `StaleRules` is a
pure selector, the actions are mutations that each re-check their input first (like re-fetching
before a destructive `DELETE`), and `WorkspaceCacheStore` is a persisted query cache.

## Files in reading order

| File | What it is |
| --- | --- |
| `WorktreeModels.swift` | `RawWorktree` (as git printed it), `Worktree` (analysed, `Codable`: merged, dirty, locked, prunable, in use and by whom, local-only commits, last activity, protection and stale reasons, sizes, `repoHasOwnFilters`, `hasSubmodules`), `WorktreeReport` (`stale`, `repoPaths`). Decoding is tolerant so an older cache file still loads. |
| `WorktreePorcelainParser.swift` | Pure: the text of `git worktree list --porcelain` to `[RawWorktree]` (path, HEAD, branch, detached, locked, prunable). |
| `RepoDiscovery.swift` | Breadth-first walk, depth 4, skipping `node_modules`, `Library`, `build`, `dist`, `Pods`, `vendor`, `target`, `.build`, hidden folders and symlinks. A `.git` directory marks a repo (not searched further); a `.git` file is a linked worktree and is skipped (its main repo lists it). `discover` also returns the leftovers of an interrupted delete (exact `.keel-deleting-` names), which are never repos, and `blocked`: folders it could not list because permission was denied (`FolderAccessRules.isPermissionDenied`: Cocoa 257, POSIX EPERM or EACCES), one per folder, only scan folders and protected places themselves (`home:` is a parameter for tests). |
| `BlockedFolders.swift` | Pure: `ProtectedFolderKind.of(path:home:)` (`.desktop`, `.documents`, `.downloads`, `.removableVolume` for `/Volumes/<name>` other than the startup disk, `.networkVolume` when the caller says the volume is not local, `.iCloudDrive` for `~/Library/Mobile Documents`, `.other`), `location(of:home:)`, `tccService` (SystemPolicyDesktopFolder, ...DocumentsFolder, ...DownloadsFolder, ...RemovableVolumes, ...NetworkVolumes; nil otherwise); `BlockedFolder` (path, the scan folder it was under, kind); `FolderAccessRules`: `isPermissionDenied`, `shouldReport`, `deduplicated`, `resetArguments(service:bundleId:)` (`["reset", service, id]` only for those five services and a plain, non-empty bundle id), `canAskAgain`, `resetFailureText`, `settingsAddress` (Files and Folders). |
| `GitFilterRules.swift` | Pure: asks git where `filter.*` settings come from; `system` and `global` scopes are yours, `local`, `worktree`, `command` or unreadable count as the repo's own. Also the fixed arguments for `status` and for listing submodule paths. |
| `StaleRules.swift` | Pure: `protectionReason` (uncommitted changes, locked, commits not pushed), `isStale` (not protected, not in use, not prunable, and merged and idle for 1 day, or idle for the configured days), `staleReason` ("Merged and untouched for 14 days"), `branchToDelete` (only merged branches; never the default branch or `main`, `master`, `develop`, `development`, `trunk`), `activityText`. |
| `WorkspaceText.swift` | Pure plain-language text for the Cleanup tab: `bigSuffix` (" in 6 old worktrees"), `keptReason` ("Has changes you haven't saved — kept"), `keptTitle` ("Kept safe: 3 — they have unsaved work"), and the blocked-folder card's words (`blockedName`, `blockedTitle` "macOS isn't letting Keel read Desktop", `blockedBody`, `blockedShortLine` "Keel can't read Desktop", `nothingFoundReadable`). Computed from `Worktree` fields at display time; tested in `WorkspaceTextTests`. |
| `WorktreeService.swift` | Runs the scan above through the `WorktreeScanning` protocol. A check that fails is "could not inspect" (protected), never "dirty". |
| `WorktreeSizer.swift` | Walks a folder with `FileManager.enumerator` inside an `autoreleasepool` per entry and returns total and `node_modules` bytes. Also used by `SelfUsage`. |
| `WorktreeRecords.swift` | `remove` (one `git worktree remove <path>`, never `--force`, only when the folder is really gone), `prune` (skips drives that are not connected under `/Volumes`, locked records, folders that came back; a detached worktree whose commit is not in the default branch first gets a rescue branch), `createRescueBranch`. |
| `WorktreeActions.swift` | `removeWorktrees(mode:)` (eligibility, no process inside, same HEAD and clean status as at scan time, nothing nested; then rename to a hidden sibling (`.deleteNow`, "Delete for good") or Trash (`.trash`, the default); then the git records of exactly those folders, then `git branch -d`), `finishDeleting`, `trashWorktrees` (the Trash mode), `WorktreeRemovalMode`, `trashNodeModules` (outermost `node_modules` folders only, always the Trash; the same `WorktreeIdentity` check first, and each folder must be a real folder below the confirmed worktree, reached through no link), `pruneRecords`. |
| `DeletingFolders.swift` | The delete-for-good parts: names (`hiddenName`, `isLeftoverName`), the path guard (`refusal`), `delete` (`/bin/rm -rf -- <path>`, chmod and one retry), `deleteInBackground` (own queue, never twice for one path), `leftovers(in:)`. |
| `ProtectedRemovalPlan.swift` | Pure: which protected worktrees can be ticked (`blockedReason`: in use, main checkout, own filters, submodules, folder gone), the ordered steps (rescue branch, unlock, stash), the risks, the confirm texts and button label. |
| `ProtectedWorktreeRemover.swift` | Runs the plan: re-check, rescue branch, unlock, `git stash push --include-untracked`, verify clean, Trash, then remove the record. Any failure skips that worktree (and re-locks it). The branch is never deleted. |
| `WorkspaceCacheStore.swift` | `workspace-cache.json` (0600, versioned, atomic). Stores paths, names, commit ids, flags and sizes, never file contents; nothing from the cache is trusted for an action. `WorktreeReport.blocked` is not stored (macOS's answer can change at any time; the refresh after launch finds it again). |

## Permissions, safety and privacy

- Git is read-only during a scan. `GIT_OPTIONAL_LOCKS=0` is set by `Shell`, so a scan never writes the
  index. `status` is skipped in a repo that defines its own filters, and a worktree with checked-out
  submodules is protected ("has submodules").
- Old worktrees with Delete for good chosen are renamed to `.<name>.keel-deleting-<8 hex>` first, then
  `/bin/rm -rf -- <path>` only when `DeletingFolders.refusal` finds nothing wrong (absolute and clean path, not
  `/` or home, Keel's exact name, the parent it was renamed in, not a link). Files git ignores go too. With
  Move to Trash (the default), folders go to the Trash and the user empties it.
- A scan deletes the hidden folders an interrupted delete left (exact pattern only), in the folders it walks and
  next to the worktrees it lists. This is the one thing a scan writes.
- Before removing a folder, Keel re-checks it: stale and unprotected, no process of yours has its
  working directory inside, the folder itself confirms it is a linked worktree of this repo
  (`WorktreeIdentity`: `git rev-parse --show-toplevel --git-dir --git-common-dir` inside it must name exactly
  this folder, one of the repo's `worktrees/` folders and the repo's common git folder, so a stale or crafted
  `.git/worktrees/*/gitdir` can never point a removal at another repo or a subfolder), `HEAD` is the commit seen by the scan, `git status --porcelain` is empty, no
  commits only here (unless merged), not locked since the scan and nothing nested (both read from a fresh
  `git worktree list --porcelain`, `WorktreeNesting.liveList`; if git cannot list, the worktree is skipped).
  Otherwise it is skipped with a reason and left untouched.
- Protected worktrees are never pre-selected and never in "Select all". Order: not in use, confirmed as a
  worktree of this repo (`WorktreeIdentity`) and HEAD unchanged, not locked since the scan (a lock the card listed is
  undone by the unlock step), nothing nested, rescue branch (detached only), `git worktree unlock`, stash, verify
  clean, Trash, remove the record (one git refuses comes back in `keptRecordPaths`, as for old worktrees). If
  unlock or stash fails the worktree is skipped (re-locked) and nothing is deleted.
- No network. The scan reads only inside the scan folders (default: `code`, `Code`, `dev`,
  `Developer`, `projects`, `Projects`, `src`, `work`, `repos`, `github`, `git` under home; never
  Documents, Desktop or Downloads, which trigger macOS privacy prompts).
- A scan folder macOS keeps Keel out of (after "Don't Allow") is no longer skipped in silence: it comes back in
  `WorktreeReport.blocked` and the Cleanup tab shows a card. This side never runs `tccutil`; it only builds the
  arguments (`FolderAccessRules.resetArguments`) the app layer runs when the person presses Ask again.

## Performance and memory

- A scan runs only on demand, on `worktreeQueue`. Sizing walks one worktree at a time on `sizeQueue`
  and can be cancelled; a worktree at the same commit keeps its size across scans.
- Each git call goes through `Shell.git` with a 20 s timeout. A slow repo shows as "could not inspect
  (git timed out)" rather than blocking the scan.
- The cache is one small JSON file.

## Limits and next steps

- "In use" means some process of yours has its working directory inside; an editor with the folder
  open but no shell inside is not detected.
- Worktrees with checked-out submodules are never removed by Keel and are not inspected inside the
  submodule; inspecting each one (its own filter check and status) could come later.
- Repo-local filters that you installed on purpose (`git lfs install --local`, git-crypt) look the
  same as a downloaded repo's and also block; that fails safe.
- With the Trash setting, moving to the Trash does not free disk space until the Trash is emptied; Keel says so.
  Deleting has no undo.
- `WorktreeService` has no per-repo scan, so after an action the app edits its list instead of re-reading git.
- Checks that need a Mac (an unplugged drive, an old git): [Manual tests](../../../docs/MANUAL_TESTS.md#cleanup-tab).

## Tests

`WorktreePorcelainParserTests` and `StaleRulesTests` (`WorktreeTests.swift`); `ProtectedRemovalPlanTests`,
`DetachedRescueTests`, `CouldNotInspectTests`, `RepoFilterBlockTests`, `BranchDeletionTests`,
`GitFilterRulesTests`, `StaleRulesExtraTests` (`ProtectedRemovalTests.swift`); `WorktreeRecordsRuleTests`
and `WorktreeRecordsGitTests` (`WorktreeRecordsTests.swift`, the latter uses real temporary git repos);
`WorkspaceCacheTests`; `WorktreeActionsTests.swift` (real git and folders): `WorktreeActionsTests` (Trash),
`WorktreeDeleteNowTests` (rename, record, branch, skipped cases), `DeletingFoldersTests` (names, guard, leftovers,
sweep by a scan) and `WorktreeRemovalSettingTests` (the config key); `BlockedFoldersTests.swift`:
`ProtectedFolderKindTests`, `FolderAccessRulesTests`, `BlockedFolderTextTests`, `BlockedFolderReportTests` (never
cached) and `RepoDiscoveryBlockedTests` (real `chmod 000` folders; skipped as root).

```
swift test --filter WorktreePorcelainParserTests
swift test --filter StaleRulesTests
swift test --filter ProtectedRemovalPlanTests
swift test --filter GitFilterRulesTests
swift test --filter WorktreeRecordsGitTests
swift test --filter WorkspaceCacheTests
swift test --filter WorktreeDeleteNowTests
swift test --filter DeletingFoldersTests
swift test --filter RepoDiscoveryBlockedTests
```

`WorktreeService` (the scan) has no unit test and is exercised by hand; `WorktreeActions` and
`ProtectedWorktreeRemover` run against real git repos in a temp folder (`GitFixture`) in the tests above.
