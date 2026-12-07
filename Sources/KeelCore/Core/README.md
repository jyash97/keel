# Core (KeelCore side)

The shared foundation of the engine: the process models every feature passes around, the settings
file, the one place that knows every path, the safe way to run a command, the libproc wrappers, the
text formatting helpers, and Keel's own footprint. It has no screen of its own. Every other
KeelCore folder imports from here and nothing here imports from a feature (with two small
exceptions listed under "Limits").

Written for a senior React/TypeScript developer who is new to Swift. No file here imports SwiftUI
or AppKit. The app-side counterpart is `Sources/Keel/Store/` (the store that holds `Config`).

## What, why, how

**What.** Twenty-one files, in four groups:

- **Data shapes.** `ProcModels` (what a process is, what a session is, what one scan produced) and
  `Config` (every user setting).
- **Plumbing.** `Paths` (every file location), `ConfigStore` (load and save `config.json`), `Shell`
  (run a program with a firm timeout), `Libproc` (the macOS process APIs behind safe Swift
  functions), `BuildConfig`, `LoginItemRules` and `LoginAgentFile`, `BackupFiles`.
- **Safe edits of the user's files.** `FileLock` (one edit at a time, across copies of Keel), `UserFileGuard`
  (bounded reads, refusals, "changed since Keel read it", link backups) and the snapshot backups in
  `~/Library/Application Support/Keel/Backups`: `BackupRules`, `BackupFilters`, `BackupManifest`, `BackupService`.
- **Small helpers.** `Fmt` and `FixedDateFormatters` (bytes and dates to short strings), `KeelMarkData`,
  `SelfUsage` (Keel's own memory and disk), `TabSubtitleVisits`.
- **Notifications as a whole.** `NoticeText` (pure): `NoticeNames` (one name for an account, "Claude · Work", and
  for a session, "Claude Code in api"; `accountName(owner:showsAccountUI:folderName:)` is THE rule for when an
  account's name is said at all: never for the only account, always for a folder no account owns, used by every
  screen and notification; `withAccount` puts that name after a line, "… needs you (Work)", for the "needs you" and
  "finished" notifications and the tooltip), `NoticeGaps` (the Now tab's and the menu bar's lines when Keel can't hear "needs you" in a
  folder or sees questions late, and the tooltip's "Claude Code in api needs you (Work)"), `NoticeLevels` (Right away or Later, from the id), `NoticeSettings` and
  `NoticeSchedule` (Later on or off, quiet hours, saved as `Config.notices`), `NoticeDigest` (the hourly Later
  summary), `NoticeTakeBack` (which notifications are still true), `NoticeProblems` (the "Keel couldn't notify
  you" line) and `NoticeRules.isWaitingEvent` (a hook event that is a prompt waiting for the person). Tested in
  `NoticeTextTests`. The app side is `Sources/Keel/Store/AppModel+NotificationsDelivery.swift`.

**Why.** Several decisions in `docs/DECISIONS.md` are enforced here, because here is the only place
they can be enforced for every feature at once:

- *"No cloud, no telemetry, no network"* and *"Metadata only"*: nothing in this folder opens a
  socket; `Paths` lists the only files Keel writes, all under `~/Library/Application Support/Keel`.
- *"Git never runs repo-configured programs"*: `Shell.safeGitConfig` (`core.fsmonitor=false`,
  `core.hooksPath=/dev/null`, `log.showSignature=false`, `submodule.recurse=false`) is added to
  every `Shell.git` call, so there is no way to run git in Keel without it.
- *"Low memory"*: `Libproc.rawArgs` asks the kernel for the argument size first and allocates only that
  (not zero-filled), freed at once;
  `Libproc.openFilePaths` caps at 2048 descriptors.
- *"Nothing destructive without a list"* and file modes: `ConfigStore` and `Paths.ensureSupportDirs`
  create files 0600 and folders 0700.

**How a setting travels** (disk to screen and back):

```
~/Library/Application Support/Keel/config.json
      |  ConfigStore.load()       tolerant decode: a wrong-typed value falls back to its own
      v                           default, a broken account is dropped alone, numbers are clamped
   Config  (a struct)
      |  AppModel.config          (@Published, see Sources/Keel/Store/README.md)
      v
   view models read it, Settings changes it, AppModel.setX(...) calls ConfigStore.save(config)
      |  atomic write, then chmod 0600
      v
   config.json again
```

In React terms: `Config` is the persisted slice of the store (like a `zustand` store with
`persist`), `ConfigStore` is the storage adapter, and the tolerant decoder is a `zod` schema where
every field has `.catch(default)`.

## Files in reading order

| File | What it is | In React terms |
| --- | --- | --- |
| `TabSubtitleVisits.swift` | Counts the visits to each tab so its one-line subtitle shows for the first five visits only (one counter per text, in `UserDefaults`). | A `useVisitCount` hook. |
| `Paths.swift` | Every folder and file Keel uses, from one `home` string (so tests can point it at a temp folder). `loginAgentDir` and `loginAgentFile` (the fallback for Open at login), `legacySupportDir` and `legacyLockfileFile` name the old `Tend` folder and `tend-lock.json` for the migration. `supportDir`, `binDir`, `statusDir`, `eventsDir`, `origStatusLineDir`, `configFile`, `workspaceCacheFile`, `lidDir` and `lidRequestFile` (lid-closed mode's request file), the Library files, the two active-account files, `codexHome` (reads `$CODEX_HOME` with `getenv` each time, so a variable Keel removed at launch stays removed), `guardDir` (`guard/`, Session limits) and `guardScript`, `backupsDir` (`Backups/`, the snapshot backups), `ensureSupportDirs()` (0700) and `origKey(forProfileDir:)` (must match what `keel-statusline.sh` computes with `tr '/ ' '__'`). | a `paths.ts` constants file |
| `Config.swift` | `Config` (scan folders, stale days, leak threshold, battery floor, profile labels and colours, idle minutes, menu bar mode, warn level, appearance, the two notification switches, accounts, active account, `confirmedAccountNames` (ids of accounts whose name the user confirmed; default empty), Dock setting, terminal choice, the lid-closed trio `lidModeEnabled` / `lidModeWarned` / `lidModeHours` (enabled is forced false unless warned, hours clamp to 1...8) and `lidRunOpen`, the "a run was started and sleep was not yet seen back on" marker, and since v0.9.1 `openAtLogin`, `loginItemPath` and `loginItemStamp` (the stored choice, and the app path and build of the last good registration; older files: false, nil, nil), and since v0.9.0 `onboardingDone`: the first-launch introduction was skipped or finished; absent in an older file means false) with a tolerant `Decodable` (since v0.7.0 also `sessionLimits: SessionLimitSettings`, off by default; `worktreeRemoval` is the Trash unless `worktreeRemovalChosen` is true, because older files always held the old default "delete"); `AwakeDecision`; `MenuBarMode`; `WarnLevel`; `AppearanceMode`. Clamps: stale days 1...60, leak 1...8 GB, battery floor 10...80, idle minutes snap to 30 / 60 / 120. `defaultScanRoots` lists only `code`, `Code`, `dev`, `Developer`, `projects`, `Projects`, `src`, `work`, `repos`, `github`, `git` under home, never Documents, Desktop or Downloads (they trigger macOS privacy prompts). | the settings type + its schema |
| `ConfigStore.swift` | `ConfigStoring` protocol and `ConfigStore`. A missing file gives defaults. An unreadable file is first copied to `config.json.bad` (then `.bad2` ... up to `.bad9`; an older different copy is never overwritten, identical bytes are never copied twice), `loadProblem` gets a sentence, and defaults are used. `save` is atomic, pretty-printed with sorted keys, then `chmod 0600`. A failed save is silent on purpose: settings are a convenience and must never crash the app. | `localStorage` wrapper with corrupt-JSON recovery |
| `BuildConfig.swift` | `BuildConfig.fallbackVersion` and `BuildConfig.appVersion(info:)` (the app version: the bundle's, else the fallback a dev build shows; `scripts/bump-version.sh` and `scripts/prepare-release.sh` edit the fallback), and `BuildConfig.from(info:)`: the public values in Info.plist (`KEEL_UPDATE_URL`, `KEEL_REPO_URL`, the PostHog key and host), each address https with a host or absent, plus `hasAnalytics` and `httpsURL`; `SupportText`, the words of the one ask (Star on GitHub, on the last setup screen and in Settings > Support Keel). Tested in `BuildConfigTests`. | a typed `import.meta.env` |
| `LoginItemRules.swift` | Pure rules for Open at login: `location(bundlePath:home:volumeIsReadOnly:)` (applications, elsewhere, translocated when the path contains `/AppTranslocation/`, diskImage for a path under `/Volumes` on a read-only or unknown volume, notAnApp), `needsMove`, `canRegister`, `needsFallback(after:location:)`, `signing(teamIdentifier:)` (Developer ID or ad hoc) and `prefersLaunchAgent` (ad hoc uses the launch agent), `buildStamp(version:modified:size:)`, `selfHeal(intent:status:storedPath:currentPath:location:storedStamp:currentStamp:signing:agent:)` (nothing, register, reregister, useAgent; a new build at the same path re-registers once; an ad-hoc build whose agent is missing or stale uses the agent), `agentPlistData(bundleId:)` (the launch agent text: `/usr/bin/open -b <bundle id>`), `agentState(data:bundleId:)` (missing, current, stale) and `LoginItemText` (the sentences Settings shows). No ServiceManagement here: the App layer passes the status in. | the decision half of a `useLoginItem` hook |
| `AppMoveRules.swift` | "Move Keel to Applications?" (decision 7), pure: `shouldOffer` (a disk image, a translocated copy or Downloads; never a build folder), `canOffer` (Settings' button), `place(of:home:volumeIsReadOnly:)`, `plan(runningPath:originalPath:home:sourceIsReadOnly:applicationsWritable:userApplicationsWritable:)` (a plain move only for the person's own copy in Downloads, a copy otherwise; /Applications, else an existing ~/Applications, else nil), `target(...)` (free, existing with its version and whether it is newer, no permission), `isNewer` and `AppMoveText` (every word of the card). The IO is `Sources/Keel/App/AppMover.swift`. | the decision half of a "move to /Applications" helper |
| `SettingsText.swift` | The computed words of Settings (decision 6): `needsYouCaption` (never "Keel tells you" when it can't: notifications off, an unwatched account), `watchLine` ("Watching Work and Personal"), the pause and memory choice words, the quiet hours lines (`heldLine`), the approval caption, the one Codex step and `list`. | string helpers with tests |
| `LoginAgentFile.swift` | The one fallback file, `~/Library/LaunchAgents/app.keel.mac.login.plist`: `install(bundleId:)` (atomic, 0644, creates the folder), `state(bundleId:)`, `remove()`, `isInstalled`. Takes `Paths`, so tests use a temporary home. | a tiny file adapter |
| `Shell.swift` | `Shell.run(executable:args:cwd:timeout:environment:mergeStderr:unsetting:)` (`unsetting` names variables of Keel's own environment the child must not get), `Shell.git(dir, args)` and `Shell.startDetached` (start a program and never wait for it; the freeze watchdog). No shell is involved, arguments are an array, so there is no quoting to get wrong. Sets `GIT_TERMINAL_PROMPT=0` and `GIT_OPTIONAL_LOCKS=0`. The timeout is firm: SIGTERM at the limit, SIGKILL one second later (also to the child's process group when it leads one), and the caller is released at most two seconds after that even if a helper keeps the output pipe open. Output is read as it arrives. | `child_process.execFile` with a hard `AbortSignal` |
| `Libproc.swift` | `internal` (not public) wrappers over `proc_listpids`, `proc_pidinfo` (`PROC_PIDTBSDINFO`, `PROC_PIDVNODEPATHINFO`, `PROC_PIDLISTFDS`), `proc_pidpath`, `proc_pid_rusage` (`RUSAGE_INFO_V4`), `proc_pidfdinfo` (`PROC_PIDFDVNODEPATHINFO`), and `sysctl` (`KERN_ARGMAX`, `KERN_PROCARGS2`, `KERN_PROC_PID`), plus `devname` for a tty path and mach ticks to nanoseconds. Every function returns `nil` or empty on failure, because processes exit at any moment. | a native-addon wrapper (`ffi-napi`) with no throws |
| `ProcModels.swift` | `ProcKind`, `CodexServiceRole`, `ProcInfo` (one process), `AgentSession` (a root process plus its tree, with status fields filled later by `SessionAssembler`, and `conversationId` / `conversationAmount` for Session limits), `AppUsage`, `LeakAlert`, `CodexServiceUsage`, `ProcessReport` (everything one scan produced). | the main TypeScript interfaces |
| `BackupFiles.swift` | The backup file name next to a file Keel edits: `.keel-backup`, and the old `.tend-backup` (old name, kept so a backup made under Tend still counts) (`allPaths(forFile:)`, `exists(forFile:)`: "Keel never made a backup" means neither exists). For a file reached through a link the copy goes to Keel's folder instead (`UserFileGuard.linkBackupPath`), written by `saveLinkCopy` without secret values (the Backups filter, `BackupFilters.jsonSecrets`); `removeSecretsFromLinkCopies` cleans copies an earlier Keel made raw (run at launch). | a `backupPath()` helper |
| `UserFileJSON.swift` | How Keel writes a JSON file of the person's after changing its own entries: a small strict reader that keeps where every part is, and a writer that copies every unchanged part byte for byte (spacing, escapes, number spelling, final newline), keeps key order (new keys after the others), and lays out what changed in the file's own indent, colon spacing and line ending (on one line inside an object the file has on one line). Adding entries and taking them out again gives the file back to the byte. `same` compares JSON values (true is never 1). A key written twice, or a new file: two spaces, `": "`, final newline. | a format-preserving JSON printer (like `recast` for JS) |
| `FileLock.swift` | A `flock` on `<support>/.edit.lock` around every edit of a user's settings file, so a second copy of Keel waits (polls every 50 ms, up to 3 s, then `FileLockError.busy`: "Another copy of Keel is changing your settings right now, so Keel changed nothing..."). Inside one process a recursive gate comes first, so a nested edit never waits on itself. The file is made on the first real edit, never on a no-op path. | a lock file like `npm`'s |
| `UserFileGuard.swift` | `FileStamp` (size, mtime, SHA-256); `UserFileGuard.read` (at most 8 MB, plain files only, `O_NONBLOCK` so a pipe never waits, a link to something gone refused); `writeRefusal` (pure: dangling link, not a plain file, locked (uchg/schg), hard-linked, not writable), `checkWritable`, `checkNotDanglingLink`, `checkUnchanged`, `dataIfUnchanged` (the same check, handing back the bytes for a layout-keeping write); `isReachedThroughLink` and `linkBackupPath` (the `.keel-backup` of a linked file goes to `<support>/link-backups/<real path key>.keel-backup`, 0700/0600, never into a dotfiles repository); `UserFileEdit.run(lockPath:)` (the lock, then the edit redone from a fresh read when the file changed in between, 3 tries); `UserFileError`. | an optimistic-concurrency file helper |
| `BackupRules.swift` | Pure rules of the snapshot backups: `BackupReason` (first launch, before connecting / disconnecting / updating Keel's hooks in a folder, before adding an account, before Use everywhere, you asked; the first-launch and manual ones are never pruned), `BackupFolders`, `plan` (what goes where: `claude/<folder>/settings.json`, `home/.claude.json`, `codex/<folder>/config.toml`; shell files only fingerprinted), `isLeftOut` (sign-ins, transcripts, logs, and files named for a key such as `credentials.json`, `token.json`, `secrets.yaml`: never read), the folder names, `toPrune` (newest 10 automatic kept), `refusal(forDeleting:)` (only a backup folder directly inside Backups), `holdsUnchanged` (reuse the newest backup when it holds a folder's files with the same SHA-256), `displayPath`. | a pure planning module |
| `BackupFilters.swift` | What a backed-up file may hold: secret values (names with KEY, TOKEN, SECRET, PASSWORD, AUTH, CREDENTIAL ...) replaced with `<removed by Keel: secret>` in settings.json, hooks.json, ~/.claude.json (whose prompt history is removed) and config.toml (line by line, everything else byte for byte). Invalid JSON is left out with the reason. | a redaction pass |
| `BackupManifest.swift` | `manifest.json` (when, why, kind, Keel's version, every file with its SHA-256, fingerprints, what was left out and why), the README.txt in each backup (how to copy a file back by hand), `BackupError` ("Couldn't back up first: <reason>."), `BackupResult` and `BackupText` (Settings > Backups and the "Go on without a backup?" card). | the manifest schema + copy |
| `BackupService.swift` | Makes one backup: an `.in-progress-<uuid>` folder (0700), each planned file read (links followed and recorded, pipe-safe, size caps) and filtered, written 0600, then the manifest and README, then renamed to `<yyyy-MM-dd HH.mm.ss>`; prunes through the guard; refuses a Backups folder that is a link. `knownFolders`, `backUp(reason:folders:)` and `backUp(reason:claudeFolder:folders:)` (reuses the newest backup when that folder's files are unchanged), and `backUpUnlessHeld(reason:folders:)` (the setup's Back up now: reuses the newest backup when it holds every given folder unchanged). One lock per process. Blocking: the app runs it on background queues (Settings/BackupsActions.swift), the first-launch one included. | a backup job |
| `FixedDateFormatters.swift` | A small cache of fixed-pattern English `DateFormatter`s (one per pattern, time zone and calendar, at most 32), for texts built on every tick. Internal to KeelCore. | a memoised `Intl.DateTimeFormat` |
| `KeelMarkData.swift` | The four paths of the Keel mark (hull, fin, bulb, rudder) as SVG path text in a 64 x 64 box and a small parser (M, H, L, Q, Z). The SwiftUI `KeelMark` shape and the AppKit menu bar image both read it, so the two cannot differ. | an SVG constants file |
| `Fmt.swift` | `bytes` ("4.2 GB", binary units like Activity Monitor), `ramSize`, `duration` ("1 h 44 m"), `relative` ("2 min ago"), `clock`, `weekday`. The two `DateFormatter`s are created once. | `Intl` helpers |
| `SelfUsage.swift` | `SelfUsage.memoryBytes()` (one `proc_pid_rusage` call on Keel's own pid) and `storage(appPath:paths:bundleId:)` (app bundle, support folder, `~/Library/Caches/<bundle id>`, measured with `WorktreeSizer.measure`). | `process.memoryUsage()` |

## How a process is identified

A pid alone is not an identity: macOS reuses pids. Keel therefore uses `(pid, start time in
seconds)` as the key everywhere (`ProcInfo.key`, `ProcKey`). `Libproc.bsdInfo` supplies the start
time (`pbi_start_tvsec`), the parent, the owner, the zombie flag (`pbi_status == 5`), the controlling
terminal (`e_tdev`, NODEV when there is none) and whether the process leads its own session (`pbi_flags`,
PROC_FLAG_SLEADER: launchd starts its jobs that way, a command typed in a shell joins the shell's session).
`e_tdev` is the terminal of the tab the process was started in; macOS clears it for the whole session when the
tab's shell exits, so it tells whether that tab is still open. Both reach `ProcInfo` as `ttyDev` and
`isSessionLeader` (the leftover and quiet rules use them). `Libproc.usage` supplies the *physical footprint*
(`ri_phys_footprint`), which is the number Activity Monitor calls "Memory", and CPU time in mach
ticks. On Apple silicon one tick is 125/3 ns, so `ticksToNanoseconds` reads `mach_timebase_info`
once.

`ProcInfo.displayName` exists because native Claude Code installs have a kernel name that is a
version number ("2.0.14"); the UI shows "claude", but every identity check (stopping) uses `name`.

## Permissions, safety and privacy

- Reads: libproc, with no root needed (`ProcessScanner` keeps only processes whose uid is yours), `config.json`. Writes: `config.json` (0600), the support folders (0700).
- Before Keel changes a settings file of yours it takes a snapshot in `Backups/` (BackupService); a backup never
  holds a sign-in, a transcript or a secret value. The one-time `.keel-backup` goes next to the file (an exact copy),
  or to `link-backups/` in Keel's folder when the file is reached through a link (secret values replaced). Every edit
  holds `FileLock`, checks the file did not change since Keel read it (UserFileGuard), and changes only Keel's entries
  (UserFileJSON keeps the rest byte for byte).
- `Libproc.parentPid` uses `sysctl KERN_PROC_PID` (what `ps` uses) because `proc_pidinfo` cannot
  see root-owned processes such as the `/usr/bin/login` that Terminal puts between the app and
  your shell.
- `Shell.run` never uses `sh -c`. The only environment additions are the two git variables and
  what the caller passes in.
- A config that cannot be parsed is never overwritten silently: it is copied first, the user gets a
  toast and a line in Settings.
- No Keychain, no network.

## Performance and memory

- `Libproc.listPids` is two calls (size, then fill). So is `rawArgs`: a `sysctl` with no buffer
  gives the process's argument size, and only that (plus 1 KB) is allocated, without zero-filling.
  When the probe fails, reports `KERN_ARGMAX` (usually 1 MB) or more, or the read comes back bigger
  than the probe (an exec in between), it reads once into a `KERN_ARGMAX` buffer, as before, and
  copies out the used part. Callers read it once per process lifetime and only for candidate processes.
- `SelfUsage.memoryBytes()` is read on every tick (cheap). `SelfUsage.storage` walks folders, so
  the caller reads it at most once a minute.
- `Shell.run` waits on semaphores, not a poll loop, and `Shell` callers run on background queues.

## Limits and next steps

- Core is not fully standalone. `Config.swift` holds the setting types of several features (`Account`,
  `TerminalChoice`, `SessionLimitSettings`, `MemoryPauseSetting`, `WorktreeRemovalMode`, `LidModeRules`,
  `SubagentRules`), `Paths` names `MigrationRules` and `KeelScripts`, and `SelfUsage` calls `WorktreeSizer`
  (Workspace). They are simple value dependencies, kept because one `config.json` needs one tolerant decoder.
- `SelfUsage` (read by the Store) and `TabSubtitleVisits` (read by the Panel) each have a single feature as
  their only user; they would sit better in that feature's folder.
- `Shell.run` keeps all of a child's output in memory until it ends; only the timeout bounds it, so
  callers should run commands whose output is small (git status, log, a status check).
- `Config` is one flat struct. A future export / import bundle (see the "Not built yet" list in
  `docs/DECISIONS.md`) will want to pick which fields travel.
- Check that needs a Mac (`Libproc.ttyPath` gives `/dev/ttysNNN`): [Manual tests](../../../docs/MANUAL_TESTS.md#memory-tab).

## Updates and Support Keel

`Config.checkForUpdates` (default `true`, decoded tolerantly: a config file without it, or with a wrong type, gets `true`) is the "Check for updates" switch. `BuildConfig` (`BuildConfig.swift`) reads the public addresses from Info.plist (`KEEL_UPDATE_URL`, `KEEL_REPO_URL` (Keel's own repository when empty); https with a host, otherwise absent) and `SupportText` holds the words of Star on GitHub (the last setup screen and Settings > Support Keel). Unknown keys in `config.json` are ignored, so a file with keys this build does not know still loads.

## Usage stats (opt-in)

`Config.analyticsConsent` is a `Bool?` (nil: not asked, false: declined, true: on; a missing or wrong value reads as nil). `BuildConfig` also reads `KEEL_POSTHOG_KEY` and `KEEL_POSTHOG_HOST` from Info.plist: `analyticsKey`, `analyticsHost` and `hasAnalytics`. The host must be https with a host name and defaults to `https://us.i.posthog.com` only when it is empty; a key with spaces, or a host that is not https, turns usage stats off for that build instead of falling back. With no key there is no analytics code path and no UI. The rules and the client are in `Analytics/`.

## Tests

`AppMoveRulesTests` (when the move is offered, move or copy, the destination, what is in the way, the words), `SettingsTextTests` (the honest needs-you line, the watch line, the held line), `LoginItemRulesTests` (location, self-heal table, fallback, the agent plist and file, the two Config fields), `ShellTests` (fast command, exit code, missing program, large output, timeouts, a helper holding
the pipe), `FmtTests`, `ProfileAndConfigTests` (defaults, missing keys, clamps, round trip,
`origKey`) in `RulesTests.swift`, `AccountConfigTests` and `ConfigStoreRecoveryTests` in
`AccountConfigTests.swift` (the `.bad` copies). The backups: `BackupRulesTests`, `BackupFiltersTests`,
`BackupServiceTests`. The lock and the guard: `UserFileSafetyRuleTests` and `UserFileSafetyFileTests` in
`UserFileSafetyTests.swift`.

```
swift test --filter ShellTests
swift test --filter FmtTests
swift test --filter ProfileAndConfigTests
swift test --filter ConfigStoreRecoveryTests
```

`Libproc` and `SelfUsage` read the live system and have no unit tests; the process models are
exercised by `ProcessTests` (see the Memory README).
