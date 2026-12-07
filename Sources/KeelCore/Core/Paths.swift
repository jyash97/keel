// Paths.swift
// Layer: KeelCore / Core / services.
// Every folder and file location Keel uses, in one place. Takes the home directory as a
// parameter so tests could point it at a temporary folder.
import Foundation

public struct Paths {
    public let home: String

    public init(home: String) {
        self.home = home
    }

    /// The real home directory of the current user.
    public static var standard: Paths { Paths(home: NSHomeDirectory()) }

    /// ~/Library/Application Support/Keel
    public var supportDir: String { home + "/Library/Application Support/Keel" }
    /// ~/Library/Application Support/Tend: the folder before v0.9.0. After the migration it is a link
    /// to `supportDir` (or gone). See Sources/KeelCore/Migration/README.md.
    public var legacySupportDir: String { home + "/Library/Application Support/" + MigrationRules.legacySupportFolder }
    /// Helper scripts that Claude Code runs (status line wrapper and hook).
    public var binDir: String { supportDir + "/bin" }
    /// One JSON file per Claude Code session, written by keel-statusline.sh.
    public var statusDir: String { supportDir + "/status" }
    /// One JSON file per Claude Code session, written by keel-hook.sh.
    public var eventsDir: String { supportDir + "/events" }
    /// Copies of the user's original status line commands (one file per profile).
    public var origStatusLineDir: String { supportDir + "/orig-statusline" }
    public var configFile: String { supportDir + "/config.json" }
    /// The last workspace scan (worktree list + measured sizes), so a relaunch or a new Keel
    /// version shows it at once instead of starting empty. See WorkspaceCacheStore.
    public var workspaceCacheFile: String { supportDir + "/workspace-cache.json" }
    /// Session limits: one tiny text file per paused target (see Sources/KeelCore/SessionLimits/README.md).
    /// `keel-guard.sh` reads them before every tool call and prompt; Keel writes them and deletes them all
    /// when it launches and when it quits. Created only when the feature is turned on.
    public var guardDir: String { supportDir + "/guard" }
    /// "Also freeze running commands": the processes Keel has frozen right now (pid and start time, nothing
    /// else). Written before the first signal and deleted when all are continued; read once at launch to
    /// continue whatever a crashed Keel left frozen. See Sources/KeelCore/Memory/README.md.
    public var frozenCommandsFile: String { supportDir + "/frozen-commands.json" }
    /// The guard hook script Claude Code and Codex run (installed next to the other two scripts).
    public var guardScript: String { binDir + "/" + KeelScripts.guardName }
    /// "Answer permission prompts in Keel": the folder where `keel-ask.sh` leaves one request file per permission
    /// prompt (`<id>.json`) and Keel leaves the answer (`<id>.answer`). 0700; created when the setting is turned
    /// on and deleted when it is turned off, at launch and at quit. Never read by anything but Keel and the script.
    public var askDir: String { supportDir + "/ask" }
    /// The heartbeat Keel rewrites on every tick while the setting is on (two lines: unix seconds, Keel's pid).
    /// `keel-ask.sh` only waits for an answer while it is fresh and that pid exists.
    public var askHeartbeatFile: String { askDir + "/.alive" }
    /// The ask hook script Claude Code and Codex run (installed next to the other scripts).
    public var askScript: String { binDir + "/" + KeelScripts.askName }
    /// "Tell me when a subagent may be stuck": one small state file per running subagent (`<session id>.<agent id>.json`),
    /// written by `keel-subagent.sh` and deleted when the subagent stops (see SubagentFiles). Folder names, ids, times
    /// and the name of the tool in flight; never a prompt, an output or transcript text.
    public var subagentsDir: String { supportDir + "/subagents" }
    /// The subagent hook script Claude Code (and Codex, for the start and stop events) runs.
    public var subagentScript: String { binDir + "/" + KeelScripts.subagentName }
    /// The Library feature's own folder (see Sources/KeelCore/Library/README.md).
    public var libraryDir: String { supportDir + "/library" }
    /// The saved lockfile (the baseline that "changed / new / missing" is measured against).
    public var lockfileFile: String { libraryDir + "/" + MigrationRules.lockfileName }
    /// Its name before v0.9.0 (the migration renames it).
    public var legacyLockfileFile: String { libraryDir + "/" + MigrationRules.legacyLockfileName }
    /// The last Library inventory, so the tab shows results at once after a relaunch.
    public var libraryScanFile: String { libraryDir + "/last-scan.json" }

    /// The ledger of every link Keel made for Global skills (link path, target, when). Keel only ever
    /// removes or repairs a link that is listed here. See Sources/KeelCore/Library/README.md.
    public var skillLinksFile: String { supportDir + "/skill-links.json" }
    /// ~/.agents/skills, the cross-tool folder of Global skills. Codex reads it for every CODEX_HOME;
    /// Keel links each skill from it into every Claude account.
    public var globalSkillsDir: String { home + "/.agents/skills" }

    /// Lid-closed mode (Agent Awake): the folder of the request file. While `lidRequestFile` exists, the
    /// root watchdog keeps going; deleting it asks for normal sleep back. See Sources/KeelCore/Awake/README.md.
    public var lidDir: String { supportDir + "/lid-awake" }
    public var lidRequestFile: String { lidDir + "/request" }
    /// The lid check: the last result and a marker that a lid-closed period is open (no names). See
    /// LidCheckStore and Sources/KeelCore/Awake/README.md.
    public var lidCheckFile: String { supportDir + "/lid-check.json" }
    /// The daily usage history (share of the weekly limit used per day, per account; numbers only). See
    /// UsageHistoryStore and Sources/KeelCore/Usage/README.md.
    public var usageHistoryFile: String { supportDir + "/usage-history.json" }
    /// Snapshot backups of the settings-type files Keel may change, one folder per backup
    /// (`<yyyy-MM-dd HH.mm.ss>/`, 0700, files 0600). Never a sign-in or a transcript. See BackupRules.
    public var backupsDir: String { supportDir + "/Backups" }

    /// The two small files the shell hook sources: the active account's exports (sh / zsh / bash and
    /// fish). They hold folder names only, never a login (see Sources/KeelCore/Accounts/README.md).
    public var activeAccountShFile: String { supportDir + "/active-account.sh" }
    public var activeAccountFishFile: String { supportDir + "/active-account.fish" }

    /// ~/Library/LaunchAgents and the one file Keel may put there: the fallback for Open at login, used only
    /// when macOS refuses the login item (see LoginItemRules and LoginAgentFile).
    public var loginAgentDir: String { home + "/Library/LaunchAgents" }
    public var loginAgentFile: String { loginAgentDir + "/" + LoginItemRules.agentLabel + ".plist" }

    /// ~/.claude, the default Claude Code config dir.
    public var defaultClaudeDir: String { home + "/.claude" }

    /// ~/.codex, the default Codex home. Unlike `codexHome` it ignores Keel's own environment.
    public var defaultCodexDir: String { home + "/.codex" }

    /// $CODEX_HOME or ~/.codex. Read with getenv each time (not ProcessInfo, which may keep the
    /// environment it saw first), so a variable the app removes at launch stays removed.
    public var codexHome: String {
        if let raw = getenv("CODEX_HOME") {
            let env = String(cString: raw)
            if !env.isEmpty { return env }
        }
        return home + "/.codex"
    }

    /// Creates the support folders if they do not exist yet.
    public func ensureSupportDirs() throws {
        let fm = FileManager.default
        // 0o700: only you can read Keel's folders (other accounts on this Mac cannot).
        for dir in [supportDir, binDir, statusDir, eventsDir, origStatusLineDir, libraryDir, subagentsDir] {
            try fm.createDirectory(atPath: dir, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
            try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir)
        }
    }

    /// Name of the file in `origStatusLineDir` for a profile: the dir path with "/" and " " replaced
    /// by "_". Must match what keel-statusline.sh computes with `tr '/ ' '__'`.
    public static func origKey(forProfileDir dir: String) -> String {
        dir.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: " ", with: "_")
    }
}
