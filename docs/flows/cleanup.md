# Flow: Cleanup (old worktrees): scan, then remove

```
 scan (on demand: "Find old copies", "Check again", launch refresh from the cache)      (worktreeQueue)
   WorktreeService.scan → RepoDiscovery.discover (repos + leftover `.keel-deleting-` folders)
   per repo: git worktree list, one inspect per worktree → [Worktree] (stale / protected / in use)
   leftovers of an interrupted delete: DeletingFolders.deleteInBackground (its own queue, exact name pattern only)
        │
        ▼ main: finishScan → worktrees, sizes (sizeQueue, one at a time), saveWorkspaceCache

 "Move N to Trash" (or "Delete N") in the sticky WorkspaceActionBar (WorkspaceViewModel.requestTrash → confirm card → AppModel.trashWorktrees)
   while a scan runs: rows leave the list now, kept in removalAfterScan; finishScan leaves them out of its
                    result, then calls trashWorktrees(rows) and the steps below run as usual
   main, at once:   isWorkspaceBusy = true, sizing cancelled, workspaceActionNote = "Removing N worktrees…"
                    removeRowsNow: rows leave worktrees.worktrees, their ticks leave PanelUIState
   actionQueue:     WorktreeActions.removeWorktrees(list, knownPaths, mode)       (mode = what the card said; config.worktreeRemoval, the Trash unless worktreeRemovalChosen)
                      per worktree, SAME checks in both modes: eligible, nothing open in it, HEAD unchanged,
                      status clean, no commits only here (unless merged), nothing nested inside
                      .deleteNow: rename to <parent>/.<name>.keel-deleting-<8 hex>   (atomic, instant)
                      .trash:     FileManager.trashItem   (the default)
                      then WorktreeRecords.remove per removed worktree, then git branch -d (merged only)
        │
        ├─▶ main: putBack(skipped rows, old data + old ticks), a record git kept shows as "deleted folder still
        │         listed", finishWorkspaceAction (busy off, note off, saveWorkspaceCache, sizing resumes), toast
        │         "Deleted 3 worktrees · 4.2 GB freed." or "Moved 3 worktrees to the Trash. Empty the Trash…"
        │         (no scanWorkspace: the list is already right; "Check again" scans everything)
        └─▶ DeletingFolders.deleteInBackground(outcome.pendingDeletions)   (queue app.keel.deleting)
              DeletingFolders.refusal guard → /bin/rm -rf -- <renamed folder>  (chmod u+w and one retry on failure)
```

The other actions use the same pattern: `trashNodeModules` (always the Trash: the rows show no node_modules and a
smaller size at once, a worktree it left alone gets its old numbers back), `removeProtectedWorktrees` (always the
Trash; skipped worktrees come back, un-ticked) and `pruneWorktreeRecords` (rows leave at once, records git kept
come back). Every one starts with `canStartWorkspaceAction` (refuses during a scan or another action).

Main queue: nothing in this path does disk or git work. The list edits are in-memory; `ProcessScanner`, git,
the rename, `rm` and the cache encoding run on `actionQueue`, `app.keel.deleting` and `worktreeQueue`.
