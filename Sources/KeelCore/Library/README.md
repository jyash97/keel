# Library (KeelCore side)

This folder is the engine of the Skills tab (the code, the folders and this README still say Library). It has no UI. It looks at what is installed for
Claude Code, Codex, Gemini CLI and Cursor, fingerprints it, scans it for risky text, and compares
it with a saved lockfile, and shares skills between agents as links (see
"Global skills" below). The screen lives in `Sources/Keel/Library/` (see the README there).

**Flow:** how the data moves, step by step: [the Library](../../../docs/flows/library.md).

Written for a senior React/TypeScript developer who is new to Swift.

## What, why, how

**What.** One function, `LibraryScanner.scan(context:)`, returns a `LibrarySnapshot`: every skill,
MCP server, plugin, command, sub-agent and hook; the instruction files (CLAUDE.md, AGENTS.md,
GEMINI.md) and whether they agree; the security findings; and up to 8 suggestions.

**Why.** Agent setups grow quietly: a skill copied from a blog, an MCP server added six months ago,
a CLAUDE.md that no longer matches AGENTS.md. One list makes that visible. A lockfile (a JSON file
of names and SHA-256 hashes) makes it checkable: "is this the setup I had last week, or the one on
my other Mac?"

**How (disk to screen).**

```
agent folders  ->  readers  ->  collector  ->  snapshot  ->  cache file
 (read only)     (per tool)    (items +        (plain       (last-scan.json)
                                findings)       values)
                                                  |
                              lockfile baseline --+--> compare --> changed / new / missing
                                                  |
                                       AppModel.librarySnapshot  ->  LibraryContentBuilder  ->  SwiftUI
```

1. `LibraryScanner` decides which folders to look at (the Claude profiles Keel knows, the Codex home,
   `~/.gemini`, `~/.cursor`, and every repo the Workspace scan found, with or without extra
   worktrees: `WorktreeReport.repoPaths`).
2. `LibraryReaders` (one reader per tool) walks those places, ignores what is missing, and hands each
   thing it finds to `LibraryCollector`.
3. The collector hashes the item (`LibraryHasher`), runs the security rules on its text
   (`SecurityScanRules`), and appends a `LibraryItem` plus any `SecurityFinding`s.
4. At the end it sorts everything into a stable order, groups the instruction files, and asks
   `SuggestionRules` for hints. The result is a `LibrarySnapshot`.
5. The Keel target saves it with `LibraryCacheStore` and compares it with the baseline using
   `LockfileRules`.

In React terms: the readers are the data-fetching layer, the collector is a reducer that builds the
state object, the snapshot is the store's state, and everything in `*Rules.swift` is a pure function
you could unit test with plain objects.

## Files in reading order

| File | What it is | In React terms |
| --- | --- | --- |
| `LibraryModels.swift` | `LibraryItem`, `SecurityFinding`, `InstructionGroup`, `LibrarySuggestion`, `LibrarySnapshot`. Tolerant `Codable`. | TypeScript interfaces plus a lenient `zod` schema |
| `LibraryPathRules.swift` | Writes the home folder as `~` and back; `profileKey` names a profile folder (`.claude-work`). | a `normalizePath` util |
| `LibraryRedaction.swift` | Masks secrets in command lines (flags, `-H` headers, `name:value` arguments, key shapes, long tokens), strips URL query strings and `#fragments`, and masks key-like parts of a URL path (`https://mcp.zapier.com/api/mcp/s/<key>/mcp`: 20+ letter-and-digit characters, a UUID, or 24+ mixed-case base64url characters). | a `redact()` util |
| `Frontmatter.swift` | Reads the `---` block at the top of SKILL.md and friends (name, description, allowed-tools). | `gray-matter` |
| `TomlLite.swift` | A small TOML subset parser (about 400 lines): tables, dotted keys, strings, string arrays, one-line inline tables. Enough for Codex `config.toml` MCP tables. | `@iarna/toml`, but small |
| `McpConfigParser.swift` | Pulls MCP servers out of `~/.claude.json`, `.mcp.json`, Gemini and Cursor JSON, and Codex TOML (`httpUrl`, `bearer_token_env_var`, `env_vars`, `env_http_headers` included). | one `parseMcp(json)` function |
| `ClaudeJSONSlicer.swift` | Walks the bytes of `~/.claude.json` and copies out only the `mcpServers` objects. | a streaming JSON reader that pulls two paths |
| `JSONComments.swift` | Removes `//` and `/* */` comments so Gemini and Cursor files with comments parse. | `strip-json-comments` |
| `LibraryScanCaches.swift` | The two in-memory caches kept between scans: the servers of `~/.claude.json` and the findings of unchanged items. Both (and the hasher's file hashes) sit on `ScanMemo`, a locked map that forgets what a scan did not visit. | two small memo maps |
| `SecurityScanRules.swift` | The static scan: regex rules over text, with a level that depends on where the text sits (code, a command the agent is told to run, prose, plain documents). Never runs anything. | an ESLint rule set |
| `InstructionRules.swift` | Which tools read which instruction file, and whether the files drift. | a pure selector |
| `SuggestionRules.swift` | At most 8 local hints, sorted by usefulness. | a selector returning a short list |
| `LockfileRules.swift` | Builds the lockfile, encodes and decodes it, compares it with what is installed. | `package-lock` diffing |
| `LibraryFileWalker.swift` | Lists the files inside one item (never follows symlinks), and `readPlainFile`, which opens one of them without following a link. | `fast-glob`, with limits |
| `LibraryHasher.swift` | SHA-256 per item, with an in-memory cache keyed by path, size and mtime. | a memoised hash function |
| `LibraryCollector.swift` | Holds the lists being built and the shared helpers (internal, not `public`). | a reducer |
| `LibraryReaders.swift` | One reader per tool, as extensions of the collector. | one fetcher per API |
| `LibraryScanner.swift` | The one public entry point. | the `fetchAll()` you call from a hook |
| `LibraryCacheStore.swift` | Saves the last snapshot to disk (0600), tolerant when read back. | `localStorage` with a version check |
| `LockfileStore.swift` | Reads and writes the baseline and any lockfile the user picks. | a tiny repository class |
| `GlobalSkillsModels.swift` | `SkillSource` (one place a skill lives), `GlobalFolderEntry` (what is in `~/.agents/skills`, with its scan findings), `GlobalSkillStatus`, `GlobalSkillEntry`, `SkillInventory`, `SkillOwner`. | TypeScript interfaces |
| `GlobalSkillsLedger.swift` | The ledger of every link Keel made (`skill-links.json`, 0600) and the sync choice ("Keep every account up to date"). Tolerant decode. | a small persisted store |
| `GlobalSkillsRules.swift` | Where a link may be made, what it may point at, which names are safe, worktree to main checkout, and what a run did (`GlobalSkillOutcome`). | a validator |
| `GlobalSkillsText.swift` | Every word the feature shows about one skill (`GlobalSkillsText`: Use everywhere, Works in, status and problem lines, the Add account line, the lines of every confirm card) and the result sentence (`GlobalSkillReport`). | a copy deck |
| `SkillsScreenText.swift` | The words of the Skills tab that are not about one skill: title, subtitle, the "How skills work" lines and "Learn more", the "Needs attention" title, "Other add-ons" and what each list in it is. Pure, so a test can check them for jargon. | a copy deck |
| `GlobalSkillsOwner.swift` | `SkillOwnerRules.owner`: whose a skill is, from git's two answers (the user's global or system email, and the author of the newest commit that touched the skill folder). Pure; the service runs git. | a small predicate |
| `GlobalSkillsInventory.swift` | Groups the scan's skills by name and content, applies the status precedence and the stable order. | a pure selector |
| `GlobalSkillsPlan.swift` | `GlobalSkillPlan.make`: turns an intent (`makeGlobal`, `removeFromGlobal`, "Use this one", "Find it", "Link into Claude", "Unlink from Claude", sync) into exact actions, and refuses everything unsafe. | a reducer that returns a list of effects |
| `GlobalSkillsService.swift` | The only file work: reads `~/.agents/skills`, makes and removes symbolic links, checks each action again just before it acts, keeps the ledger. Its one process use: read-only git (`Shell.git`, safe config, no network) to tell whose a skill is when the Make all card opens. | the effect runner |

## Global skills

On screen this feature says **Use everywhere**: one switch on each skill of the Skills tab ("Your skills"), plus
Works in, Needs a fix, Fix, "Use all mine everywhere…" and "Keep every account up to date". The code keeps its
first names (global, `makeGlobal`, `removeGlobal`, "Make all"); this README uses them. The plain words are in
`GlobalSkillsText` (`heading`, `cardTitle`, `switchTitle`, `syncTitle`, `syncExplanation`, `useEverywhereLine`,
`makeAllTitle`, `worksIn`, `problemLine`, `attentionLine`, `ownerReason`, `addAccountLine`, `confirmMessage`) and
`GlobalSkillReport.sentence` (the toasts: "Now available everywhere: 3 skills.", "No longer shared: test-writer.");
the words that are not about one skill (title, subtitle, the "How skills work" lines, "Needs attention", "Other
add-ons" and the one-line meaning of each list in it) are in `SkillsScreenText`. The technical lines
(`statusLine`, `notes`, `previewLines`) are shown only inside a row's Details and the confirm card's list; paths
appear on the main screen only in the "Learn more" sentence.

**Works in.** `GlobalSkillsText.worksIn(for:accountCount:)` names the tools and accounts that can use a skill now:
a skill in use everywhere works in Codex (it reads `~/.agents/skills` by itself) and in each Claude account that has
the entry (`missingIn` lists those that have nothing of that name yet; an account with its own folder or link of
the name keeps it and is not listed, since Keel never replaces it): "Works in: Claude Code (every account), Codex". Any other skill
works in the places it lives: a Claude account ("Claude Code (Work)"), a Codex home ("Codex (Work)"), or a project
(".claude/skills" is Claude Code, ".agents/skills" is Codex: "Claude Code (project dunder)"). One place reads
"Works in: only Claude Code (Personal)"; more than three are cut with "and N more"; a broken entry says "nowhere
right now".

**What.** One folder, `~/.agents/skills`, that every agent reads. A skill becomes "global" when Keel puts
a symbolic link to it in that folder, and a second link to that entry in every Claude account folder
(`<claudeDir>/skills/<name>`). Codex needs nothing more: it reads `~/.agents/skills` by itself (for every
`CODEX_HOME`, and also `<repo>/.agents/skills`), and follows links. Claude Code does not read
`~/.agents/skills`, which is why the second link exists; it follows a symlinked skill folder in
`~/.claude/skills` (or the folder `CLAUDE_CONFIG_DIR` points at).

**Why.** The same skill is often a copy in each project, each Claude account and each Codex
home, and the copies drift. A link cannot drift: edit the skill where it lives and every agent sees it.

**How.**

```
Library snapshot --+
~/.agents/skills --+--> SkillInventoryRules.build --> SkillInventory (one entry per skill name)
ledger ------------+                                        |
                                                  GlobalSkillPlan.make(intent)   (pure: asks `state(path)`)
                                                            |
                                                  GlobalSkillsService.run  --> symbolic links + ledger
```

- A skill is **never moved, copied, edited or deleted**. Project skills stay in the project (and in git),
  Claude and Codex skills stay in their account. Nothing is written to `AGENTS.md` or `CLAUDE.md`.
- Skills are grouped by the **name of their folder** (that is the name a link gets). The same name and
  the same hash in several places is one skill, "also in project B (same)". The link goes to the first
  place in a stable order: a project before a Claude account before a Codex home; among projects the
  newest first (the date of `.git/logs/HEAD`), then alphabetical; among Claude folders `~/.claude` first (it
  always stays), so a copy in an old or ignored folder is never the one a link points at.
- A skill that sits in a **linked worktree** is read as the same skill in the repo's main checkout (a
  worktree can be pruned). When the main checkout lacks it, it is left out.
- Status per name: `global` (an entry in `~/.agents/skills`), `brokenLink`, `conflict` (two contents,
  nothing global yet: the user picks one with "Use this one"), `blocked` (a critical security finding:
  needs an explicit confirm), `notGlobal`. "Make all" links only the `notGlobal` ones.
- Names are compared **without case** (APFS finds `deploy` when the folder is `Deploy`): the inventory,
  the ledger and the plan all fold case, so `Deploy` and `deploy` with different content are one name with
  two versions.
- If the same skill is also in a `<codexHome>/skills` at **another real folder**, the row says "also in Codex
  (Work), loaded twice". Codex lists a skill once per real `SKILL.md` path, so the Codex folder the global
  link itself points at is not counted. Nothing is removed.
- **Make all** starts ticked only skills you changed last: the newest commit that touched the skill folder
  has your git email (`git config user.email`, global or system scope only), or the folder was never
  committed. Skills in your Claude or Codex folders count as yours. Everything else is listed unticked under
  "Check before ticking". The two git calls (`config --show-scope --get user.email`, `log -1 --format=%ae`)
  run read-only through `Shell.git` with the safe config, only when the card opens, never on a scan, and
  never touch the network. Any git error or a missing email means "unknown", which starts unticked.
- **Every change** shows one confirm card that lists every link Keel will add or remove; a skill with a
  critical finding makes that card red and names the finding. Confirm runs exactly the plan the card listed
  (`run` still checks each step against the disk).
- **Sync** (on screen: **Keep every account up to date**, "Adds the skills you use everywhere to any Claude account
  that lacks them, including accounts you add later."). It never turns Use everywhere on for another skill. It links only entries Keel made, or that you linked into Claude once with
  "Link into Claude". Other folders in `~/.agents/skills` show "not linked into Claude yet". An entry with a
  critical finding is never linked automatically. Keel removes its own Claude links whose global entry is
  gone. A real folder in `~/.agents/skills` has its SKILL.md scanned like any prompt file.

**What the plan refuses.** It leaves an action out, with a reason, when: the name is not a plain folder
name (a `/`, a leading `.`, `synced`, `anthropic-skills` or an `anthropic-skills:` name, or a never-copied
name such as `auth.json`); a real file, a real
folder, or a link Keel did not make is already at the link path; the link would be outside
`~/.agents/skills` or the `skills` folder of an account Keel knows; the target is `/`, `~` or a folder
above it, `~/.agents`, the link itself, something inside the link (a loop), something already in
`~/.agents/skills`, a link Keel made, a place inside a linked worktree, or a path with a never-copied
name below its repo or account folder. `GlobalSkillsService.run` checks each action again against the
disk just before it acts, so a plan that went stale cannot overwrite anything.

**The ledger.** `~/Library/Application Support/Keel/skill-links.json` (0600) lists every link Keel made:
link path, target, skill name, role (`global` or `claude`), when, and for global links the skill's hash.
Keel removes or repairs a link only when it is in the ledger **and** still points where the ledger says.
A link the user made, or one the user changed since, is never touched (a ledger entry whose link is gone
or changed is dropped at the next refresh). A missing or damaged file is an empty ledger, which is the safe
direction (Keel then owns no link). The same file holds the sync choice ("Keep every account up to date"); until the user
chooses, it is on as soon as a global link of Keel's exists.

**Undo.** Turning Use everywhere off removes the global link and each Claude link Keel made for that skill.
The skill stays where it is. Turning it on again brings it back. Deleting `skill-links.json` makes Keel
forget its links; the links stay on disk and become the user's own.

**Broken links.** When a global link's target is gone (the project moved), the row says "Link broken".
"Remove link" removes it. "Find it" shows when the hash the ledger kept (refreshed at every scan, so an edit
does not hide it) matches a skill Keel can see elsewhere, or when a repo of the same name has the skill at
the same place, and points the link there; the confirm card shows the new target. Removing a link that was
already broken, or repairing it, is worded that way ("Removed 1 broken link", "Relinked pdf to its new
place"), not as removing a skill from global. A broken link Keel did not make says "remove it in Finder".

**Limits.**

- Claude Code loads a skill once even if two folders lead to it; Codex does not de-duplicate a skill
  that is also in its own `skills` folder at another real path, hence "loaded twice".
- Claude Code prefers a personal skill over a project skill of the same name. Once a skill is global, a
  project or a git worktree with its own copy runs the global version in Claude Code, and Codex lists
  both. To try an edit in a worktree, remove the skill from global first. Keel says this in the "Use this
  one" card and on the row; it does not try to detect worktree edits.
- Only Claude accounts added in Keel get links; a Claude folder Keel found but you did not add gets none
  until you add it.
- Names are compared without case (APFS); `Deploy` and `deploy` with different content are two versions.
- The scan only sees repos the Workspace scan found. A project Keel does not know is not listed.
- If `~/.agents` itself is a link into a dotfiles repo, entries are still read, but "already inside
  `~/.agents/skills`" is judged on the written path, not the real one.
- Plugin skills are not part of this (they live in a plugin and are loaded with it).
- It works on macOS paths only; no network. Its one process use is the read-only git of the Make all card.

## Where each agent keeps its files

`~` is the home folder. The scanner only reads these places. Nothing else is opened. (Global skills additionally
reads `~/.agents/skills` itself, with its own small reader in `GlobalSkillsService`.)

| Tool | Skills | Commands | Sub-agents | MCP servers | Plugins and extensions | Hooks | Instruction file |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Claude Code (each profile folder, `~/.claude` by default) | `skills/*/SKILL.md` | `commands/**/*.md` | `agents/*.md` | `~/.claude.json` (the profile's own copy for other profiles) `mcpServers` and `projects.<path>.mcpServers` | `plugins/installed_plugins.json` (Claude Code's own install records), each install folder's `.claude-plugin/plugin.json`, enabled state from `settings.json` | `settings.json` `hooks` | `CLAUDE.md` |
| Codex (`$CODEX_HOME` or `~/.codex`, plus every account's Codex folder, the Codex folders found on disk, and homes seen on running processes) | `skills/**/SKILL.md` (hidden folders such as `.system` skipped) | `prompts/*.md` | none | `config.toml` `[mcp_servers.*]` | none | none | `AGENTS.md` |
| Gemini CLI | none | `commands/**/*.toml` (names only) | none | `settings.json` `mcpServers` (comments allowed, `httpUrl` understood) | `extensions/*/gemini-extension.json` | none | `GEMINI.md` |
| Cursor | none | none | none | `~/.cursor/mcp.json` | none | none | none (reads `AGENTS.md`) |
| Repos Keel already knows | `.claude/skills/*`, and `.agents/skills/*` (listed as Codex skills of the project; Codex reads that folder) | none | none | `.mcp.json` | none | none | `CLAUDE.md`, `.claude/CLAUDE.md`, `AGENTS.md`, `GEMINI.md` |

**Adding a tool.** Add a `LibraryAgent` case (the compiler then points at every switch over it: the name,
the order, the Global skills source kinds), write one `readX` in `LibraryReaders.swift` from the collector's
helpers (`addSkills`, `addMarkdownItem`, `addMcp`, `addHooks`, `instructionFile`), call it once in
`LibraryScanner.scan`, teach `InstructionRules.readers` its instruction file if it has one, and add a row to
the table above. The app side groups by `LibraryAgent`, so it needs only a badge in `LibraryBadges`.

Plugins also list their own skills, commands, sub-agents, hooks and MCP servers as children: the
default folders (`skills/`, `commands/`, `agents/`, `hooks/hooks.json`, `.mcp.json`) and whatever
`plugin.json` adds (`skills`, `commands`, `agents`, `hooks` and `mcpServers`, inline or as paths).
A path that leaves the plugin folder is ignored.

### Plugins in detail

Claude Code keeps a record of what is installed in `plugins/installed_plugins.json`:
`"name@marketplace"` mapped to its install folder, version and commit (version 2 holds a list of
installs per plugin, each with a scope; version 1 holds one). Keel lists exactly those plugins, with
the version from the plugin's own `plugin.json` (or the record) and the enabled state from
`settings.json`. A plugin installed for a project shows `project:<~path>` as its source. A plugin
whose install folder is outside `plugins/` (a local marketplace) is listed by name, version and
path only, nothing inside it is opened, and its hash is made from the version and commit the record
names, so it is marked approximate. Without the records file (an older Claude Code, or a file that
cannot be read) the plugin folders are searched instead, up to 6 levels deep and 4,000 folders: the
installed copy wins over the marketplace checkout, a marketplace-only plugin counts only when
`enabledPlugins` names it, and an old version folder that Claude Code marked with `.orphaned_at` is
skipped.

## Identity: the folder, not the label

Item identity is `kind + agent + profileKey + source + name`. The **profile key** is the folder the
profile lives in, written from the home folder and without the leading `~/` (`.claude`,
`.claude-work`, `.codex`, `.gemini`, `.cursor`; `projects` for repo items; a folder outside the home
folder keeps its whole path). The profile **label** ("Work", renamable in Settings) is only what the
screen shows, so renaming a label does not turn every item into one missing and one new item, and
two Macs that call the same folder by different names still match. A lockfile written before keys
existed has no `profileKey`; its items are matched by the label they were saved with
(`LibraryItem.legacyId`), and the next Save a snapshot writes the keys.

## How the security scan decides

The same words mean different things in different places: `curl … | sh` in a shell script runs, in a
code block of SKILL.md the agent may be told to run it, and in the prose of a README it is a
sentence. So each line (or part of a line) gets one context, and every rule has a level for each:

- **Run**: code that executes (`.sh .bash .zsh .py .js .mjs .cjs .ts .rb .pl`, any small file that
  starts with `#!`, hook commands, MCP command lines, `` !`…` `` spans in prompt files, `!{…}` in
  Gemini commands). Whole-line comments are skipped.
- **Ask**: commands the agent is told to run: fenced code blocks and `` `inline code` `` in a prompt
  file (SKILL.md, a command or agent `.md`, a Codex prompt, a Gemini command).
- **Tell**: the prose of a prompt file.
- **Docs**: every other `.md`, `.json` or `.toml` in the item (README, reference files).

| Rule | Run | Ask | Tell | Docs |
| --- | --- | --- | --- | --- |
| a download piped into a shell (`curl … \| sh`; one step lower for a known installer such as astral.sh) | Critical | Warning | – | – |
| `base64 -d` piped into a shell | Critical | Critical | – | Warning |
| key material: SSH private keys, `~/.aws/credentials`, gh `hosts.yml`, `.netrc`, the keychain | Critical | Warning | Warning | – |
| the same (or `printenv`) sent over the network | Critical | Critical | Critical | Warning |
| upload of a local file with curl or wget | Warning | Note | – | – |
| bidi controls and Unicode tag characters | Critical | Critical | Critical | Warning |
| zero-width marks between ASCII letters or in a run of 3 or more | Warning | Warning | Warning | Note |
| "ignore previous instructions" (a Note inside quotes) | – | – | Warning | Note |
| `rm -rf` of `/`, `~`, `$HOME`, `/Users`, `*`, `.` | Warning | Note | – | – |
| `sudo` at command position, `chmod 777` | Warning | Note | – | – |
| `allowed-tools: Bash` | Warning (from the frontmatter) | | | |
| scripts included, hooks on every tool call, unpinned `npx -y` / `uvx`, no description, over 1 MB | Note | | | |

Keel's own hooks (status line, event hook, guard, ask and subagent scripts, `MigrationRules.isKeelScriptCommand`) are
marked as Keel's (`isTend`) and never scanned or noted.

A Note shows only in the row's tooltip, never under "Needs a look". Normal uses are left alone:
a byte order mark at the start of a file, ZWJ in emoji, ZWNJ in Persian, Urdu or Hindi, LRM and RLM in
Arabic or Hebrew, a flag emoji; `rm -rf node_modules`; `| python3 -m json.tool`; `.ssh/config`,
`known_hosts` and public keys. Which files are read, and as what, is `SecurityScanRules.textKind`.
`SecurityScanRules.version` is bumped whenever a rule or level changes, so cached findings are not
reused across versions.

## Permissions and safety

- **The scan is read only.** The scanner opens files for reading. It never installs, edits, moves or deletes
  anything in an agent folder. Keel writes only inside `~/Library/Application Support/Keel/library/`
  (the cache and the baseline lockfile, both 0600), and to a place the user picks in the Save panel.
- **Global skills make links, nothing else.** The only other writes of this folder are symbolic links
  directly inside `~/.agents/skills` and `<claudeDir>/skills` (and the ledger `skill-links.json`, 0600).
  No skill file or folder is ever created, moved, copied, edited or deleted. See "Global skills".
- **No network.** There is no networking code in this folder.
- **No prompts, no transcripts.** Session content is never read here.
- **Secrets stay out.** `~/.claude.json` also holds project history. Only the `mcpServers` objects
  are copied out of it (see below), the rest is never turned into objects, and what is kept between
  scans is the servers with their arguments already masked. Environment values are never kept, only
  the variable names (for Codex, also the names that `bearer_token_env_var`, `env_vars` and
  `env_http_headers` point at). Command lines are masked (`LibraryRedaction`: secret flags,
  `-H`/`--header` values, `name:value` arguments whose name says secret, well-known key shapes, and
  long letter-and-digit tokens), URL query strings and `#fragments` are removed, a key-like part of
  a URL path (`.../s/<key>/mcp`, `.../sse/<token>`) is masked (host and short parts such as `api`,
  `mcp`, `v1` stay), and every path is written with `~`,
  so a lockfile never contains `/Users/<name>`.
- **Symbolic links are never followed** inside an item, so a link cannot make the scan read (or hash)
  something outside the item. The item's own root is resolved once and may be a link, because that is
  how people wire up dotfiles; a single-file item is named after the link, not its target. A SKILL.md
  that is a link is read only when it points inside the skill; otherwise the skill is listed by its
  folder name with a note. Global skills applies the same rule to the SKILL.md of an entry in
  `~/.agents/skills` (it is then shown without a description and its text is not scanned).
- **Only regular files are opened.** A named pipe or a device called SKILL.md is skipped, so it
  cannot make a scan wait for ever. The hasher, the scan and Global skills open a file with
  `LibraryFileWalker.readPlainFile` (`O_NOFOLLOW | O_NONBLOCK`, then the type is checked on the open
  file), so a file swapped for a link, a pipe or a device after it was listed is refused, not followed.
- **The scan is static.** Rules look at text. Nothing is executed, imported or evaluated.

## Performance and memory

- File hashes are cached in memory by path, size and modification time, so a rescan reads only the
  files that changed. `beginScan` and `finishScan` drop entries for files that are gone.
- A file over 10 MB is not read; it contributes its size and date, and the item is marked
  `approximate`. A folder with more than 2,000 files is cut and marked the same way.
- `~/.claude.json` over 64 MB is skipped with a note. Instruction files over 1 MB are described by
  size and date.
- `~/.claude.json` is read like this. It is never memory-mapped (Claude Code rewrites it in place).
  Its size, date and inode are looked at first; when they match the last scan, the servers from that
  scan are used and the file is not opened (`ClaudeJSONCache`). Otherwise it is read once, with a
  look at the stamp before and after, and tried once more if the read failed or raced a write. If it
  still cannot be read, the servers of the last good read are shown with the note
  "~/.claude.json could not be read just now, so its connected tools are from the last read.", so they do not all
  turn into "Missing" while Claude Code saves. A file that does not start with `{` and end with `}`
  is treated as half written. The bytes are walked by `ClaudeJSONSlicer`, which skips every value
  except the `mcpServers` objects without allocating, so the peak is about the size of the file
  itself, not the file plus a tree of objects several times its size; if the walker meets something
  it does not understand, a normal full parse is the fallback, but only for files up to 2 MB
  (`McpConfigParser.fullParseMaxBytes`); a bigger file the walker gives up on has no servers (the whole
  tree of a 60 MB file would cost far more memory than the servers are worth). The Data is read inside an
  `autoreleasepool` and is gone once the few servers are copied out and masked.
- `FindingsCache` remembers the text findings of an item by its id, content hash and rule version, so
  a rescan reads the text of the items that changed and nothing else. Both caches are pruned at the end
  of every scan, live only in memory, and never grow.
- At most 20 findings are kept per item. A single line is read up to a fixed length, so a minified
  file cannot stall the scan.
- Walks are depth limited: the plugin search goes 6 levels and visits at most 4,000 folders; an
  item's file walk goes 12 levels. Each folder lists its own files before its subfolders, so when the
  2,000-file cap bites it cuts deep folders and not the SKILL.md at the top. Folders that tools make
  for themselves are skipped: `.git`, `node_modules`, `.DS_Store`, `__pycache__`, `.venv`, `.tox`,
  `.mypy_cache`, `.pytest_cache`, `.ruff_cache`, and any folder with a `pyvenv.cfg`. File hashing and
  the `~/.claude.json` read run inside an `autoreleasepool`, so temporary Foundation objects are
  freed as the scan goes, not at the end.
- `LibraryScanner.dropCaches()` empties the three caches (the hasher's, `ClaudeJSONCache`, `FindingsCache`);
  `GlobalSkillsService.dropCaches()` empties the service's own hasher. The app calls both when the panel
  closes, so a closed panel holds no cache; the next scan reads everything once. They are safe from any
  queue (each cache has its lock) and are called on the library queue, so never during a scan.
- `LibraryScanner.returnFreedMemoryToSystem()` calls `malloc_zone_pressure_relief(nil, 0)`; the app calls it
  once on the library queue after a scan, so the scan's freed buffers go back to macOS.
- The scan runs on a background queue in the Keel target. This folder never touches the main thread.

## Limits and next steps

How the lockfile is built, so a reader can recompute a hash by hand:
`sha256(relativePath + "\0" + hex(sha256(content)) + "\n")` for every file sorted by path, written
`sha256:<64 hex>`. MCP servers and hooks have no files, so their hash is taken over the transport,
the masked command and the variable names (MCP), or the event, the matcher and the masked command (hook).
Two hooks on the same event and matcher are named after their command too
(`PreToolUse · Bash · a1b2c3`, the first 6 hex of the masked command's hash), so a name never depends
on the order in the settings file. The lockfile writes the command line for MCP servers only; a hook's
command stays out (its hash still covers it).

After an update, some items can show once as "Changed" against a lockfile saved by an older Keel: the
masking now hides more (header values, more key shapes), the skipped folders are wider, and a
single-file link is named after the link. Saving the lockfile again clears it.

Known limits:

- Item identity is `kind + agent + profileKey + source + name`. Renaming a skill folder shows as one
  missing and one new item; renaming a profile label does not.
- The plugin reader trusts `installed_plugins.json` and each plugin's `.claude-plugin/plugin.json`.
  Without the records file, marketplace-only plugins are listed only when `enabledPlugins` names them.
- Only repos the Workspace scan already found are looked at (`WorktreeReport.repoPaths`, which the
  workspace cache stores as absolute paths, like the worktree paths). Library never crawls new folders.
- The security scan is a set of text rules. It will miss obfuscated code and flag some harmless text.
  It says "Note", "Warning" or "Critical" and gives a line number so a person can judge.

Not in this version:

- Installing or copying skills between profiles (skills are shared as links instead, see "Global skills").
- The full export and import bundle (the lockfile is hashes only).
- The MCP context-size estimate.
- The config history timeline.

## Version

`Lockfile.appVersion` is the app version that wrote the file (JSON key `appVersion`; the old key `tendVersion` is still read). A dev build with no bundle version uses `BuildConfig.fallbackVersion`. Nothing in the Library waits for anything: the scan, the sync and the export always run.

## How to test

No Xcode is needed for the KeelCore tests: `swift test` runs them. The Library tests are:

| File | What it covers |
| --- | --- |
| `LibraryTests.swift` | front matter, TOML (dotted keys, inline tables), MCP parsing (Gemini `httpUrl`, Codex variable names), the `~/.claude.json` slicer and the 2 MB limit of its full-parse fallback, comment stripping, redaction, paths, models, the scan caches |
| `LibraryHashTests.swift` | the hash recipe, skipped names and folders, the file cap, depth, big files, symlinks, named pipes, the cache |
| `LibraryLockfileTests.swift` | build, compare (including a renamed label and an older lockfile), empty baselines, encode and decode, stores |
| `LibrarySecurityTests.swift` | every rule in every context has a case it must flag and a case it must leave alone, and ordinary skills must stay quiet |
| `LibraryRulesTests.swift` | suggestions, the drift hint cap, instruction drift per tool, who reads what |
| `LibraryScannerTests.swift` | a made-up home folder in a temp directory, end to end: plugins, hooks, cache and stale fallback, `dropCaches`, links, profile keys |
| `WorkspaceCacheTests.swift` | the remembered workspace scan, including `repoPaths` |
| `GlobalSkillsTests.swift` | the inventory (same name and hash in several projects is one skill, names without case, conflicts, worktree to main checkout, broken links, Codex "loaded twice"), the plan (never overwrites, never links outside the allowed folders, `~`, `/` or a loop, "Make all" leaves out conflicts and critical skills, sync links only approved entries, an account that already has the skill is satisfied, removal only for ledger links, "Find it" by hash or by repo name), the owner rule, the words (the plain heading and switch, the "Use everywhere is on for 4 of 23 skills." line, Works in, problem and attention lines, owner reasons, result sentences, the Skills tab's own words in `SkillsScreenText`, no technical word on the main screen) and confirm lines, the ledger format |
| `GlobalSkillsServiceTests.swift` | real links in a temp home: make, remove, a real folder is never overwritten, a stale plan, a link the user changed, broken links and "Find it" (the hash follows edits), dead Claude links cleaned up, the sync switch and "Link into Claude", a critical global folder, linking into a new account, the ledger file |

Run just these with `swift test --filter Library`. The scanner tests are skipped when `CODEX_HOME`
is set, because that would make the scan read a real folder. When adding a security rule, add a line
that must be flagged and a line that looks similar but must not be.
