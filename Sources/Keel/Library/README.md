# Library (app side)

This folder is the Skills tab (the code, the folders and this README still say Library): the model extension that runs scans and saves lockfiles, the view
model, the code that turns a snapshot into rows, and the SwiftUI views. The engine that reads the
agent folders is in `Sources/KeelCore/Library/` (read its README first for the file formats, the
hash recipe and the rules).

**Flow:** how the data moves, step by step: [the Library](../../../docs/flows/library.md).

Written for a senior React/TypeScript developer who is new to Swift.

## What, why, how

**What.** A fourth tab, "Skills", written for someone who has never heard of skills. Top to bottom:

1. **Top.** "Skills" with a small Rescan and a **Snapshot** menu (**Save a snapshot** = the lockfile baseline Keel
   compares against, **Export…**, **Compare with a file…**); one always-visible line, "Instructions your agents can
   use, like 'how we write tests here'."; a compact summary line, "12 skills · 5 connected tools · 2 commands", with
   a **"2 need a look"** button when anything has a problem (it opens those sections and scrolls to the first); and
   **How skills work**, open on the first visit and collapsed after it (kept in UserDefaults,
   `skillsExplainerCollapsed.v1`, written when the tab goes off screen; `AppModel.skillsExplainerCollapsed` and
   `setSkillsExplainerCollapsed`). Three numbered lines and a small **Learn more** (the only place paths appear
   outside Details).
2. **One collapsible section per kind**, in this order: **Skills**, **Connected tools (MCP)**, **Commands**,
   **Sub-agents**, **Hooks**, **Plugins**, **Instruction files**. Each is one raised card whose header row shows the
   name, a **Needs a look** pill when something inside has a problem, one plain line on what the kind is
   ("Apps and services your agents can call."), the count and a chevron. Skills starts open and the others closed;
   the choice is remembered while Keel runs (`PanelUIState.librarySectionsOpen` / `librarySectionsClosed`, never
   saved to disk). A section with a problem opens itself unless you closed it. A section with nothing in it shows
   one line ("No connected tools found."). Long lists show their first 8 rows and **Show all N** (**Show fewer**
   after).
3. **Skills section.** One quiet line ("Use everywhere is on for 4 of 23 skills."), then one row per skill: name,
   description (one line), "Works in: Claude Code (Work), Codex" and the switch **Use everywhere**. A skill in a
   problem state shows **Needs a fix** and **Fix** instead of the switch; problem skills are listed first. Then
   **Show all N**, and ONE row at the end with **Keep every account up to date** (switch and one line) and
   **Use all mine everywhere…**. Under that, the closed **Skill files by tool** (every skill folder by tool and
   account, with the lockfile's Changed / New / Missing words and a Show in Finder button).
4. **The other sections** list their items grouped by tool and account ("Claude Code · Work"). When there is only
   one group it has no header; with several, each group opens and closes (a group with a finding stays open).
   **Security findings** are on the row they are about: the level as a word (Critical or Warning), the first reason
   and **Show me** (file, line and reason). There is no separate "Needs attention" list. **Instruction files** has
   one row per place (global files, a repo whose files differ) and a quiet "12 repos with one instruction file".
5. **Suggestions** (up to 8 local hints), **Details** (scan time, the saved snapshot's state, what a snapshot is,
   closed) and the scan's quiet notes.

The technical words (lockfile, hash, `~/.agents/skills`, link, ledger) are in a "Details" disclosure, a tooltip or
the "Learn more" sentence, never on the main screen. (The explainer's third line says "link" on purpose.)

**Why.** So you can see your whole agent setup in one place, notice when something changed, and
carry a known-good setup between Macs with a small JSON file.

**How (disk to screen).**

```
first open of the tab, or Rescan
   AppModel+Library      runs LibraryScanner on libraryQueue (background)
        |                 loads the saved cache + baseline lockfile first, so the tab fills at once
        v
   AppModel.librarySnapshot / libraryBaseline / libraryComparison   (@Published)
        |
   LibraryViewModel      reads those, owns the open/closed groups (PanelUIState), caches the content
        |
   LibraryContentBuilder snapshot -> LibraryContent (plain display models, capped lists)
        |
   LibraryView + LibraryRowViews + LibraryCompareCard           (SwiftUI, no KeelCore import)
```

In React terms: `AppModel+Library` is a Redux slice with its thunks, `LibraryViewModel` is a custom
hook that selects from the store and exposes callbacks, `LibraryContentBuilder` is a pure
`selectLibraryContent(state)` selector, and the views are dumb components that receive props.

## Files in reading order

| File | What it is | In React terms |
| --- | --- | --- |
| `AppModel+Library.swift` | Scan, save, export and compare intents. Runs on `libraryQueue` and publishes back on the main thread. Holds `LibraryCompareResult`, the restore of the saved copy and `releaseLibraryMemory()`. | thunks / sagas |
| `LibraryRows.swift` | The display models the views draw: summary (with the summary line), section, group, item row with its finding, suggestion, instruction row, compare card. Also the agent badges. | view-model types (props) |
| `LibraryContentBuilder.swift` | Pure function from snapshot + baseline + open sections and rows to `LibraryContent`: the summary line, the seven sections in order (counts, "Needs a look" counts, groups, rows with their findings, instruction rows), suggestions and notes. Builds nothing below a closed section or group. | a selector with `useMemo` |
| `LibraryViewModel.swift` | What the view reads, and the intents it calls (the Use everywhere switch, Show me, the explainer). Open state (sections, groups, "Show all", findings, a skill's Details) lives in `PanelUIState`. `content` and `globalSkills` are cached and rebuilt only when their inputs change. | `useLibrary()` |
| `LibraryRowViews.swift` | Section header (title, "Needs a look" pill, one plain line, count, chevron), group header, item row (with its finding), suggestion row, instruction row. | presentational components |
| `SkillsExplainerView.swift` | The "How skills work" box (three numbered lines, Learn more). | a collapsible panel |
| `LibraryCompareCard.swift` | The overlay that shows the result of Compare…. | a modal |
| `LibraryView.swift` | The tab: the top (title, summary line, explainer), the seven section cards (Skills with Skill files by tool inside), Suggestions, Details, notes. | the screen component |
| `AppModel+GlobalSkills.swift` | Use everywhere on (`makeSkillGlobal`) and off (`removeSkillFromGlobal`), Use this one, Find it, Link into Claude, Unlink from Claude (each plans, then shows one confirm card), Keep every account up to date, the "Use your skills everywhere" card (a draft), linking into a new account. Runs on `libraryQueue`. | thunks |
| `GlobalSkillsRows.swift` | The display models of the Skills section rows, the count of skills that need a fix and the card, and the builder that makes them from `GlobalSkillsState` (technical lines only for rows whose Details are open). | a selector plus prop types |
| `GlobalSkillsViews.swift` | `GlobalSkillsSection` (the inside of the Skills card: the count line, one row per skill with the switch and Details, and the one end row with the sync switch and Use all mine everywhere…) and `GlobalSkillsCard` (one checklist). | presentational components |

Shared pieces it uses: `PanelViewModel` creates `LibraryViewModel` like the other tabs;
`PanelView` switches on `PanelTab.library`; `PlatformActions.chooseSaveLocation` and `chooseFile`
(implemented in `PlatformServices`) open the Save and Open panels.

## Use everywhere (the code still says "global skills")

**What.** The switch on each row of "Your skills". On = Keel put a link to the skill in `~/.agents/skills` (which
Codex reads) and in every Claude account's skills folder, so every agent and every account can use it. Off = it
lives only where it was made. A row shows the name, the description (one line), **Works in:** (the tools and
accounts that can use it now, in words: "Claude Code (Work), Codex", "only Claude Code (Personal)"), the switch,
and a small **Details**. A **Needs a fix** word and a **Fix** button replace the switch when the skill is in a
problem state (two versions, a broken link, not in every Claude account yet); **Check first** marks a critical
finding (the switch still works; the confirm card is red). A skill you put in `~/.agents/skills` yourself shows the switch on, and it cannot be turned off: "You added this yourself, so Keel leaves it on." **Details** opens the technical lines (where it lives,
"linked from project dunder", "also in project B (same)", "loaded twice") and every other action: Stop using
everywhere (when the switch is replaced by Fix), Remove link, Find it, Link into Claude, Unlink from Claude, and,
for two versions, **Use this one** per version. A skill's Details open state is kept in `PanelUIState` (key
`skill:<name>`), which is how Fix on two versions can open it; the technical lines are built only for
a row whose Details are open. The list shows the first 10 rows, problems first; **Show all N** opens the rest
(Show me opens it too when the skill is past the tenth) and **Show fewer** folds it back.

Above the list: "Use everywhere is on for 4 of 23 skills." (on = shared, off = not) and **Use all mine
everywhere…**. Below it: **Keep every account up to date**, "Adds the skills you use everywhere to any Claude
account that lacks them, including accounts you add later." It does not turn Use everywhere on for a skill you have not chosen (see Sync below), which is why it is not
called "keep new skills available everywhere".

**Why.** One skill, one place, every agent. Nothing is moved: Keel adds links, so a skill keeps living in
its project (and its git history) and edits show everywhere at once.

**How.** After every Library scan, `AppModel+Library` also calls `GlobalSkillsService.refresh` on the
same queue: it reads `~/.agents/skills` and the ledger, builds the inventory, and, when the switch is on,
links the global skills into every Claude account that lacks them. The result is `AppModel.globalSkills`
and the section draws it. A button goes through `LibraryViewModel` to an `AppModel+GlobalSkills` intent,
which plans on `libraryQueue` (`GlobalSkillPlan.make`), shows **one confirm card** (a one-sentence message,
and every link the plan adds or removes in its list; a critical finding comes first and makes the card
red), and only on Confirm runs exactly that plan (`GlobalSkillsService.run`), re-reads, and publishes on the
main thread with one toast ("Now available everywhere: 9 skills. Skipped 1 (two different 'deploy' skills).",
or "No longer shared: test-writer. The original stays where it is."). Nothing changes while a scan runs. A scan that links something (only
what you already approved) says so in one toast.

**Use all mine everywhere….** Opens a card ("Use your skills everywhere") with one checklist: your skills ticked, the others unticked with a
plain reason ("Changed by someone else", "Could not tell who changed it"), and, unticked, the skills that
need a choice first ("Choose one version in the list first", cannot be ticked) or have a critical finding
("Critical finding: …", can be ticked). "Yours" means the newest commit that touched the skill folder has
your git email (`git config user.email`, global or system scope only), or the folder was never committed;
skills in your Claude or Codex folders count as yours. The card's button ("Use 3 skills everywhere…") plans, then
opens the confirm card; the checklist card steps aside while the confirm is up (`LibraryViewModel.globalSkillsCard`
returns nil while `AppModel.confirm` is set) and comes back with the same ticks if you cancel. So there are
two steps, but only one card is ever on screen: the plan (every link) can only be worked out after the ticks,
so the confirm cannot be merged into the checklist without skipping `requestConfirm`.

**Every change** shows one confirm card that lists every link Keel will add or remove; a skill with a
critical finding makes that card red and names the finding.

**Sync.** Keep every account up to date links only entries Keel made, or that you linked into Claude once ("Link into
Claude" in Details, or Fix). Other folders in ~/.agents/skills show "Needs a fix: not available in every
Claude account yet". An entry with a critical finding is never linked automatically. Keel removes its own
Claude links whose global entry is gone.

**Limits.**

- Claude Code prefers a personal skill over a project skill of the same name. Once Use everywhere is on, a
  project or a git worktree with its own copy runs the shared version in Claude Code, and Codex lists
  both. To try an edit in a worktree, turn Use everywhere off first.
- Only Claude accounts added in Keel get links; a Claude folder Keel found but you did not add gets none
  until you add it.
- Names are compared without case (APFS); `Deploy` and `deploy` with different content are two versions.

**Add account.** The "Copy from" list has no Skills row. Under it, one line says what happens: "Skills you use
everywhere (12) are added to the new account automatically." (switch on) or "Turn on Keep every account up to
date in Skills to add shared skills to new accounts." (switch off). With the switch on the new account gets its links right after its folders are made
(`AppModel.linkGlobalSkills(intoNewAccount:)`, also when a found folder is added as an account). The findings
that decide what may be linked come from the Library state when it is loaded, else from the saved scan on disk
(the state is dropped when the panel closes); with neither, nothing is linked right away and the next scan
links what sync may link. Keel's git calls run with `GIT_NO_LAZY_FETCH=1` and `GIT_TERMINAL_PROMPT=0`.

**Safety.** Links only; the confirm card shows the full link list; all file work runs on `libraryQueue`
(the one writer of the ledger) and results are published on the main thread; no network (git, when the
the pick card opens, runs read-only through the safe config). A skill with a critical finding is never shared
without the red confirm. Undo: turn **Use everywhere** off.

## Where each agent keeps its files

The table is the same as in the KeelCore README. It is repeated here because it explains what the
tab can and cannot show.

| Tool | Where Keel looks (read only) |
| --- | --- |
| Claude Code, every profile folder | `skills/`, `commands/`, `agents/`, `plugins/installed_plugins.json` and the plugins it names, `settings.json` hooks and enabled plugins, `CLAUDE.md`, and the MCP entries of `~/.claude.json` |
| Codex (`$CODEX_HOME` or `~/.codex`, every account's Codex folder, the Codex folders found on disk, and folders of running Codex sessions) | `config.toml` MCP servers, `prompts/`, `skills/`, `AGENTS.md` |
| Gemini CLI (`~/.gemini`) | `settings.json` MCP servers, `extensions/`, `commands/`, `GEMINI.md` |
| Cursor (`~/.cursor`) | `mcp.json` |
| Repos the Workspace scan found | `CLAUDE.md`, `.claude/CLAUDE.md`, `AGENTS.md`, `GEMINI.md`, `.mcp.json`, `.claude/skills/` |

## What the tab shows

- **Header.** "Skills" and its one-line subtitle, a small **Rescan** (or "Scanning…") and a **More** menu (a
  SwiftUI `Menu`): **Save a snapshot** (writes the lockfile; asks first only when it would replace a different
  one; needs a finished scan with something installed, or a saved snapshot to replace), **Export…** (needs
  something installed) and **Compare with a file…** (only needs a finished scan). Until the first result arrives
  the tab says "Reading your agent folders".
- **How skills work.** See above; the collapsed choice is the only thing here that survives a restart.
- **Needs a look.** A skill that needs a fix (two versions, a broken link, not in every account) and an item with a
  Warning or Critical finding both count: once on the section's pill, and in the summary line at the top. The
  button there opens every section with a problem and scrolls to the first (`LibraryViewModel.showProblems`, through
  `AppModel.scrollTarget` = `library:<section id>`). Note-level findings are only in the item's tooltip.
- **Skills.** See above.
- **Skill files by tool.** Closed by default, at the end of the Skills section (it stays open while a skill folder
  has a finding). It is split into groups such as "Claude Code · Work". Rows are built only for an open section and
  group: the first 8, then "Show all N" (at most 200 per group, "Show fewer" to go back). A row has no hash: the
  hash, the path and the notes are in its tooltip.
- **Suggestions.** Up to 8 local, text-only hints. Keel never changes agent files because of one.
- **Other sections.** Connected tools, Commands, Sub-agents, Hooks and Plugins, closed by default, built like
  Skill files by tool. Keel's own hooks (status line, limits, questions) are not the person's: they are left out of the
  Hooks rows, its count and the summary line, and one quiet line says how many there are
  (`LibraryContentBuilder.keelItemsNote`, `LibrarySectionModel.note`).
- **Which Claude folders.** `AppModel.libraryClaudeProfiles`: every folder Keel knows except one the person chose to
  Ignore (Keel leaves it alone, so its old copies never make "two versions" or a link target). An account's folder is
  named by the account (`AccountText.displayName`), a folder that is part of an account by both ("Personal ·
  .claude-max"), so the groups read like the Now tab.
- **Instruction files.** Closed by default. One row per place: the global files and each
  extra profile or Codex home, and each repo whose files can be compared (in sync or different). It shows
  the files with their total size and last edit, whether they agree, and which tools read them. The many
  repos that have a single instruction file are folded into one quiet line, "12 repos with one instruction
  file" (no status word; the repo names are in the tooltip).
- **Details.** Closed by default, at the bottom: when it was scanned, "No lockfile yet" or "Lockfile saved
  2 d ago · 1 changed · 2 new" (a count of zero is left out; "no changes" when all are zero) and one sentence on
  what a snapshot is.
- **Compare with a file….** Lists missing, changed and new items against a file you pick, capped at 15 lines.
  When nothing differs the card says "Everything in that file matches what is installed here."

Every status is a word as well as a colour: Changed, New, Missing, Warning, Critical, Check first, Needs a fix.
An item that matches the snapshot ("Same") shows no status word at all. Items from a project show
"Project ~/code/app" (the whole path, so two repos with the same folder name stay apart). The
profile label is only for display: renaming it in Settings keeps the lockfile matching.

## Permissions and safety

- No new macOS permission is needed. Export… and Compare… use the normal Save and Open panels, and you choose the file.
- The scan is read only. The tab never installs, edits, copies or deletes anything in an agent folder.
- The one thing it writes into agent folders is symbolic links for Global skills: directly inside
  `~/.agents/skills` and `<claudeDir>/skills`, each recorded in the ledger. Skills are never moved,
  copied, edited or deleted, and Keel removes only links that are in the ledger and unchanged.
- Keel otherwise writes only to `~/Library/Application Support/Keel/library/` (the cache and the baseline
  lockfile), the ledger `~/Library/Application Support/Keel/skill-links.json`, and the file you pick in Export….
- No network. No prompts or transcripts are read or stored.
- Replacing a baseline that differs from what is installed asks first (the same confirm card as
  other destructive actions). Saving the first baseline does not.
- The lockfile holds names, `~` paths, hashes, versions and masked command lines. It never holds file
  text, environment values or an absolute home path.
- Views do not import `KeelCore` and do not touch `AppModel`. Only `LibraryViewModel`,
  `LibraryContentBuilder`, `GlobalSkillsContentBuilder`, `AppModel+Library` and `AppModel+GlobalSkills` do.
- The Use everywhere switch, Fix, the confirm cards and every analytics call are the same intents and the same
  `track(...)` calls as the old buttons (`globalSkillsCardShown` when the pick card opens, `globalSkillsSynced`
  after links are made).
- The More menu items go through the same intents as the old buttons (`requestSaveLockfile`, `exportLockfile`,
  `compareLockfile`), so the confirm card and the usage events (`libraryExported`, `libraryCompared`,
  `libraryScanned`, `globalSkillsCardShown`, `globalSkillsSynced`) fire at the same actions as before.

## Performance and memory

- The scan runs on a background queue; the main thread only receives the finished snapshot. After a scan,
  `LibraryScanner.returnFreedMemoryToSystem()` (`malloc_zone_pressure_relief`) runs once on that queue.
- **The content is cached.** The panel redraws every 2 s while it is open, so `LibraryViewModel.content`
  and `.globalSkills` are rebuilt only when their inputs change: the scan time and sizes of the snapshot,
  the lockfile's time and size, the comparison counts, the open set, the busy flags (and the minute, for
  "edited 3 d ago"). Between those it returns the same value.
- **Nothing is built below a closed list.** Closed lists build no groups and no rows. While the other lists
  is closed none of its lists is worked out, not even a count; closed instruction files build no rows (only a
  count). A skill row's technical lines are built only while its Details are open.
- **The state is dropped when the panel closes.** `AppModel.panelDidClose()` calls `releaseLibraryMemory()`
  (in `AppModel+Library.swift`): the snapshot, the lockfile baseline and comparison, the compare result, the
  shared-skills state, the open card and the "Show all" choice are emptied (the "How skills work" choice is in
  UserDefaults, not here), `libraryStarted` is reset, and
  `LibraryScanner.dropCaches()` and `GlobalSkillsService.dropCaches()` run on `libraryQueue` (file hashes,
  `~/.claude.json` servers, findings). While a scan or a change runs it does nothing; the code that finishes
  a scan or a change calls `releaseLibraryMemoryIfPanelClosed()`, and a scan that ends after the panel closed
  drops its result. A closed panel also starts no Library scan (a Workspace scan no longer triggers one).
- **The next open starts from disk.** `LibraryViewModel.init` calls `startLibraryIfNeeded()` when the panel
  opens on the Library tab (selecting the tab does the same). It loads `last-scan.json` and the saved
  lockfile; when the saved scan is younger than 6 hours (`libraryRestoreMaxAge`) that is the whole
  answer (the shared skills are read against it, nothing is hashed again); otherwise it shows the saved copy
  and scans. Rescan always scans. `libraryScanned` is sent only for a real scan.
- Unchanged files are not read again while the caches live (the hasher caches by path, size and modification
  time), an unchanged `~/.claude.json` is not read at all, and unchanged items keep their security findings
  (see the KeelCore README). After a close the caches are gone, so the first scan reads everything once.
- `~/.claude.json` is read inside an `autoreleasepool` and its Data is released as soon as the servers are
  sliced out; the whole-tree fallback parse runs only for files up to 2 MB.
- The snapshot is plain structs; nothing keeps a file's text.
- No timer or display link while the tab is open: the only motion is a fold opening or closing (a few hundred ms, then
  nothing runs).

## Limits and next steps

- Rescan is manual. A folder watcher would need a debounce and one more queue.
- The comparison key is `kind + agent + profileKey + source + name`; renamed skill folders show as
  missing + new.
- Only repos the Workspace scan found are inspected. They come from `WorktreeReport.repoPaths`, so a
  repo with no extra worktrees counts too; until the first Workspace scan has finished, the repo list
  is empty.
- Long lists are capped in the UI (200 per group, 40 instruction rows, 12 attention rows, 10 skill rows until
  "Show all").
- Global skills are refreshed with each Library scan, not on their own timer: a skill added to
  `~/.agents/skills` by hand shows after Rescan. The pick card lists every skill (no cap), so a very
  long list scrolls.

Not in this version:

- Installing or copying skills between profiles (skills are shared as links; see Global skills).
- The full export and import bundle.
- The MCP context-size estimate.
- The config history timeline.

## How to test

The logic is in KeelCore and is covered by `swift test` (see the KeelCore README). For the screen, build and open the panel with `./scripts/run-dev.sh` and follow the Skills list in [Manual tests](../../../docs/MANUAL_TESTS.md#skills-tab).
