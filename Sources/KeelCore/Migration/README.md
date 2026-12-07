# Migration (KeelCore side)

This folder carries an install made under the old name, **Tend, over to Keel**: the support folder, the saved
settings, the connected Claude Code and Codex hooks and the shell block. Everything the user or the disk sees
is Keel: the app, the bundle id, the support folder, the scripts, the URL scheme. A Mac that ran Tend keeps its
settings, its connected hooks and its shell block without the user doing anything.

**Flow:** how the data moves, step by step: [migration and the introduction](../../../docs/flows/migration.md).

Written for a senior React/TypeScript developer who is new to Swift. No file here imports SwiftUI or
AppKit.

## Files

| File | What it is |
|---|---|
| `MigrationRules.swift` | The decisions, pure (no files, no UserDefaults): which names are old, which commands run one of Keel's own scripts (`isKeelScriptCommand`: status line, hook, guard, ask, subagent; the Library and the session rules use it; matched on the exact script file name, so a person's own `my-keel-hook.sh-wrapper` is never taken for Keel's and removed on Disconnect), how an old hook command is rewritten, what to do with the support folder, which UserDefaults keys are copied, what happens to the old scripts. Tested in `MigrationRulesTests`. |
| `RetiredLicenseCleanup.swift` | Once, right after `migrateStorage` (and only when the folder is settled or both folders are kept), removes what old builds with a trial and license key left behind: the UserDefaults values `licenseTrialStart.v1` and `licenseNoticesSent.v1`, and `license.json` / `license.json.bad` in the support folder. Marker `retiredLicenseCleanup.v1`. Those two keys are no longer in the list of keys carried over from Tend. Tested in `RetiredLicenseCleanupTests`. |
| `LegacyMigration.swift` | The file and UserDefaults work around those rules. `migrateStorage` (folder, lockfile, defaults) and `migrateIntegrations` (settings.json / hooks.json, old scripts, the link). |

## What runs, and when

1. **`migrateStorage`**, first thing in `AppModel.init`, before any store loads (quick, on the main thread):
   - The folder plan (`MigrationRules.supportFolderPlan`) is recomputed from the disk on every launch.
     `Application Support/Tend` is renamed to `Application Support/Keel`, and a link `Tend` -> `Keel`
     (relative target) takes its place. **The link stays for good**: old script paths in settings files, an
     old shell block, a line you added by hand all keep resolving through it, and it costs nothing.
   - If the rename fails (a permission, another volume) the folder is copied through
     `Keel.partial-<pid>` and renamed into place; the old folder is left behind, `tendFolderCopied.v1` is
     set and Settings says it can go to the Trash. Only the copy of a folder is ever made, never a merge.
   - If both exist as real folders (and no copy was made by Keel), or the old link points nowhere, nothing
     is moved or merged and Settings says why. The plan is **unsettled**: step 2 and the notice wait, so
     Keel never rewrites settings to scripts it could not bring over. Moving the Keel folder to the Trash
     and opening Keel again repairs it, because the plan is recomputed.
   - `library/tend-lock.json` is renamed to `keel-lock.json` (only if the new name is free).
   - The known UserDefaults keys of the old app id `app.tend.mac` are copied once (the marker
     `migratedFromTend.v1`). A key that already exists in the new domain wins. Keys not on the list are
     never copied.
2. **`migrateIntegrations`**, on the work queue in `AppModel.start()`, before the scripts are refreshed
   (only when the folder is settled, and not while the old Tend app is running, see below):
   - Every Claude Code `settings.json` and Codex `hooks.json` that runs `tend-*.sh` is rewritten to run
     `keel-*.sh` (the editing is `ClaudeIntegration.migrateLegacy` / `CodexHooksFile.migrateLegacy`,
     with their atomic writes). Foreign entries are untouched. Like every edit, each rewrite takes a snapshot in Keel's Backups folder
     first (`backupBeforeChange`; if it cannot be made, that file is left as it is and the old scripts stay for
     it). No new `.keel-backup` is made next to the file: the `.keel-backup` (or the old `.tend-backup`) taken at
     Connect time is still the original.
   - A missing `keel-*.sh` is installed first (the old ones are never turned into forwarders for a script
     that does not exist). The old scripts become three-line forwarders that run the new script and `touch`
     themselves each time they are used; a forwarder is deleted a week after its **last use**
     (`MigrationRules.shimLifetime`). A running Claude Code session keeps the hook command it started
     with, so deleting at once would make every hook of an open session fail. A real old script (one that
     is not our forwarder) is never deleted.
   - A Claude folder first seen later (a new terminal that uses another config folder) is looked at once on
     the tick (`AppModel.migrateNewlySeenProfiles`) while an old script or forwarder remains.
3. **The old Tend app** (`MigrationRules.legacyAppPlan`, `AppModel+Migration`). Tend 0.8 and Keel share one
   folder and each undoes the other's settings, so while `app.tend.mac` runs, step 2 waits and Keel offers
   one confirm card: quit it the normal way and move it to the Trash (asked once per launch when it runs;
   once ever when it is only installed). When it has quit, step 2 runs.
4. **The lid-mode daemon** (`app.tend.lid-restore`, `/var/run/tend-lid-awake.pid`) is handled by the root
   script in `Awake/LidModeCommand.swift`, which clears both the old and the new names the next time lid
   mode is switched.

## What it never does

- It never edits a shell startup file at launch. The old `# >>> tend ... <<<` block keeps working through
  the link (the script paths still resolve) and is rewritten to the Keel block the next time the user
  presses Connect (`ShellHookRules.upgradeLegacy`), or removed by Disconnect.
- It never overwrites anything in the new folder, merges two folders or removes the `Tend` link.
- It never needs to ask: a second run finds nothing to do and costs three file-name checks.

## The notice

When a migration changed something, one quiet line is shown once: "Tend is now Keel. Your settings came
with it." It waits until the first-launch introduction is finished (the panel shows one thing at a time),
and it is not shown while the folder is unsettled. The flags are `tendToKeelNoticePending.v1` and
`tendToKeelNoticeShown.v1`; the text is taken (and the flag cleared) at the moment it is shown. When a
Codex `hooks.json` was rewritten, a second line is added to the same toast, "In Codex, run /hooks once to
trust Keel's guard again." (`MigrationRules.noticeText`; its own flag `tendToKeelCodexRetrust.v1`).

## Things a person cannot be spared

Codex asks to trust a changed hook command again (`/hooks` in Codex). The login item and notification
permission belong to the bundle id, so macOS asks again for `app.keel.mac`. Both are in the README.
