# Flow: the Library (Skills tab)

On screen this is the **Skills** tab. In code it is `PanelTab.library` and the `Library` folders.

```
 selectedTab becomes .library (first time)  or  Rescan                      (main thread)
        │   AppModel.libraryTabChanged → startLibraryIfNeeded → scanLibrary
        ▼
 libraryQueue (serial, .utility)                                             (background)
   load baseline lockfile (LockfileStore) + saved snapshot (LibraryCacheStore) → publish to main at once
   libraryContext(): Claude profiles, extra Codex homes, every repo of the Workspace scan
                     (WorktreeReport.repoPaths, then any worktree's repo)
   LibraryScanner.scan(context)           (keeps ClaudeJSONCache and FindingsCache between scans)
     LibraryReaders per tool (read only, missing places ignored)  → LibraryCollector
       ~/.claude.json: stat → cache hit, or one plain read + ClaudeJSONSlicer (only the mcpServers
       objects), servers masked before they are kept; a half-written file falls back to the last read
       Claude plugins: plugins/installed_plugins.json (else a search of plugins/)
       per item: LibraryFileWalker (list files, no symlinks followed) → LibraryHasher (sha256, cached
       by path+size+mtime) + SecurityScanRules (text only, level by context: Run / Ask / Tell / Docs,
       cached per item hash) → LibraryItem (identity: kind+agent+profileKey+source+name) + SecurityFinding
     instruction files → InstructionRules (drift, readers); SuggestionRules (at most 8)
   LibraryCacheStore.save
        │
        ▼ DispatchQueue.main.async
 AppModel.librarySnapshot, libraryComparison = LockfileRules.compare(installed, baseline)
        │
        ▼
 LibraryViewModel.content = LibraryContentBuilder.build(...)   (pure: wording, order, caps)
        │
        ▼ LibraryView (SwiftUI; never imports KeelCore, never touches AppModel)
```

Save lockfile writes the baseline (a confirm card only when it would replace one that differs). Export… and Compare… ask `PlatformActions` for a file, then `AppModel+Library` writes or reads on `libraryQueue`; Compare… result is `AppModel.libraryCompare`, shown by `LibraryCompareCard`. Library only reads agent folders; it never writes into them, with one exception (global skills, below). See `Sources/KeelCore/Library/README.md` and `Sources/Keel/Library/README.md`.

**Global skills ("Use everywhere").** The same scan, on `libraryQueue`, ends with `GlobalSkillsService.refresh`: it prunes the ledger (`~/Library/Application Support/Keel/skill-links.json`, 0600), reads `~/.agents/skills` and builds the inventory (`SkillInventoryRules.build`: groups the same skill across sources, flags two different skills with one name, a skill also in a Codex home, a broken link). With "Keep every account up to date" on (`keepInSync` in the ledger), it links any missing global skill into every Claude account. A control (the Use everywhere switch, "Use all mine everywhere…", "Use this one", Fix, Link into Claude, Unlink from Claude) builds a plan first (`GlobalSkillPlan.make`, pure, from a `GlobalSkillIntent` such as `makeGlobal` or `removeFromGlobal`; `state` is a closure that asks the disk), the person confirms where needed, and `GlobalSkillsService.run` re-checks every action against the disk and makes or removes symlinks only: it never overwrites a real file or folder, never copies, and removes only ledger links that still point where the ledger says. Project skills stay in place and are linked, not moved. Nothing is written to AGENTS.md or CLAUDE.md. Add account links the global skills into the new account right after it is created (also on `libraryQueue`, the only ledger writer). Results come back through `AppModel.globalSkills` and `LibraryViewModel.globalSkills` (`GlobalSkillsContentBuilder`), shown by `GlobalSkillsSection` (inside the Skills section card) and the "Use your skills everywhere" card `GlobalSkillsCard`. The screen is one collapsible section per kind, built by `LibraryContentBuilder` (open state in `PanelUIState.librarySectionsOpen` / `librarySectionsClosed`; a security finding is shown on its own row and counted in the section's "Needs a look"). `GlobalSkillsOwner.swift` is the pure owner rule (whose a skill is, from the git email scope and the author of the newest commit that touched it); `GlobalSkillsService.owners(of:)` runs read-only git (`Shell.git`, safe config, no network) for it, and only when that card opens.
