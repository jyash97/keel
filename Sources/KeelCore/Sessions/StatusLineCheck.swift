// StatusLineCheck.swift
// Layer: KeelCore / Sessions / rules (pure), plus `StatusLineFiles`, the two small reads they need.
// Keel reads the 5-hour and weekly limits from Claude Code's status line (keel-statusline.sh, put in a Claude folder's
// settings.json by "Show limits and status"). When that script never runs, an account card would say "Limits appear
// after Claude's next reply" for ever. These rules tell, from evidence only, that it is not running and why:
//   - the folder's settings.json still has Keel's hooks but no longer Keel's status line (another tool replaced it,
//     or it was removed): Keel can put it back with the usual Turn on;
//   - a session in a connected folder ran Keel's hooks after a reply 2+ minutes ago, but no status file for it ever
//     arrived. Then: Keel's script is missing, or the project's .claude/settings(.local).json sets its own status line
//     (project settings win over the folder's settings.json), or something Keel cannot see (managed settings, a
//     --settings flag). Sessions that never show a status line (`claude -p`, the editor extensions and apps that run
//     Claude Code through its SDK) are left out;
//   - the status line runs but Claude Code sends no limits (an API key login, or an old Claude Code).
// Claude Code facts behind this (code.claude.com/docs/en/statusline, /settings, /hooks): the status line runs at the
// start of a session and after every assistant message; `rate_limits` comes only for Pro / Max logins after the first
// reply; project local > project shared > user settings for `statusLine`; hooks merge across all of them.
import Foundation

/// Why Keel's status line does not reach Keel for one Claude folder. Every case rests on something Keel saw.
public enum StatusLineProblem: Equatable {
    /// The folder's settings.json has Keel's hooks but not Keel's status line: another one is there (`replaced`), or
    /// none. Keel's Turn on puts it back (and keeps the other one running through Keel's).
    case lostFromSettings(replaced: Bool)
    /// Keel's own keel-statusline.sh is missing or cannot be run.
    case scriptMissing
    /// `file` (".claude/settings.json" or ".claude/settings.local.json") in the project folder `folder` sets its own
    /// status line, which replaces Keel's there.
    case projectOverride(folder: String, file: String)
    /// Hooks ran in `folder` but the status line never did, and Keel sees no cause.
    case notRunning(folder: String)
    /// The status line runs, but Claude Code sends no 5-hour or weekly limits.
    case noLimits

    /// True when Keel can fix it itself with the usual connect path (its own files and the folder's settings.json).
    public var keelCanFix: Bool {
        switch self {
        case .lostFromSettings, .scriptMissing: return true
        case .projectOverride, .notRunning, .noLimits: return false
        }
    }
}

/// What one settings file says about the status line.
public enum StatusLineSetting: Equatable {
    /// No `statusLine` with a command.
    case unset
    /// Keel's own command.
    case keel
    /// Another command.
    case other
}

/// A Claude Code session that ran Keel's hooks after a reply, `StatusLineCheck.graceSeconds` or more ago, and never
/// Keel's status line.
public struct SilentStatusLineSession: Equatable {
    public var sessionKey: String
    /// `ProfileDiscovery.matchKey` of the session's Claude folder.
    public var profileKey: String
    /// The folder Claude Code was started in (project settings are read from there); nil when unknown.
    public var cwd: String?
    /// "api": the last part of `cwd`.
    public var folderName: String

    public init(sessionKey: String, profileKey: String, cwd: String?, folderName: String) {
        self.sessionKey = sessionKey
        self.profileKey = profileKey
        self.cwd = cwd
        self.folderName = folderName
    }
}

/// A project settings file that sets its own status line: the folder that holds `.claude/` and the file's name in it.
public struct ProjectSettingsFile: Equatable {
    public var folder: String
    /// ".claude/settings.json" or ".claude/settings.local.json".
    public var file: String

    public init(folder: String, file: String) {
        self.folder = folder
        self.file = file
    }

    public var path: String { folder + "/" + file }
    public var folderName: String {
        let name = URL(fileURLWithPath: folder).lastPathComponent
        return name.isEmpty ? folder : name
    }
}

public enum StatusLineCheck {
    /// How long after a reply Keel waits for a status file before it says the status line is not running. Claude Code
    /// runs it within a second of a reply; the rest is margin for a slow Mac and Keel's own tick.
    public static let graceSeconds: TimeInterval = 120

    /// Hook events that come only after Claude replied (a tool call, a prompt for permission, the end of a turn). The
    /// status line runs on every reply, so after one of these a status file must exist. Not `UserPromptSubmit`,
    /// `SessionStart`, `SessionEnd` or `StopFailure` (an API error: there may have been no reply).
    public static let replyEvents: Set<String> = ["Stop", "PreToolUse", "PostToolUse", "Notification"]

    /// The key every result is kept under: `ProfileDiscovery.matchKey` of the folder, the default one for "".
    public static func profileKey(_ dir: String?, defaultConfigDir: String) -> String {
        let folder = (dir ?? "").isEmpty ? defaultConfigDir : (dir ?? defaultConfigDir)
        return ProfileDiscovery.matchKey(folder)
    }

    /// True for a Claude Code that never shows a status line: `claude -p` / `--print`, and Claude Code run through its
    /// SDK (the editor extensions and desktop apps start it with `--output-format` / `--input-format stream-json`).
    /// `commandLine` is the redacted one Keel keeps (`ProcMember.shortCommand`).
    public static func isHeadless(commandLine: String) -> Bool {
        let flags: Set<String> = ["-p", "--print", "--output-format", "--input-format", "--sdk-url"]
        for token in commandLine.split(separator: " ") {
            let word = String(token)
            let name = word.split(separator: "=", maxSplits: 1).first.map(String.init) ?? word
            if flags.contains(name) { return true }
        }
        return false
    }

    /// The interactive Claude Code sessions that ran a reply hook at least `graceSeconds` ago and have no status file.
    /// - clocks: from the last call (session key -> the earliest reply Keel saw). Only the newest event of a session is
    ///   on disk, so a reply seen once is remembered while the next turn runs. Returned pruned to the sessions that
    ///   still wait; a session whose status file arrived is dropped.
    /// Evidence only: a session whose command line is unknown, or whose events carry no pids (scripts older than
    /// v0.4), is never listed.
    public static func silentSessions(sessions: [AgentSession], events: [SessionEvent], statuses: [StatusSnapshot],
                                      defaultConfigDir: String, clocks: [String: Date],
                                      now: Date) -> (silent: [SilentStatusLineSession], clocks: [String: Date]) {
        var silent: [SilentStatusLineSession] = []
        var next: [String: Date] = [:]
        for session in sessions where session.kind == .claudeCode {
            guard let command = session.members.first(where: { $0.pid == session.pid })?.shortCommand,
                  !command.isEmpty, !isHeadless(commandLine: command) else { continue }
            let started = Date(timeIntervalSince1970: TimeInterval(session.startSec))
            // Events of THIS process: the pids of the script's parents are in its tree.
            let mine = events.filter { !$0.pids.isEmpty && $0.time >= started && session.treeContains(anyOf: $0.pids) }
            let ids = Set(mine.map { $0.sessionId })
            let hasStatus = statuses.contains { status in
                ids.contains(status.sessionId) || (!status.pids.isEmpty && session.treeContains(anyOf: status.pids))
            }
            if hasStatus { continue }
            var replies = mine.filter { replyEvents.contains($0.name) }.map { $0.time }
            if let earlier = clocks[session.sessionKey] { replies.append(earlier) }
            guard let since = replies.min() else { continue }
            next[session.sessionKey] = since
            if now.timeIntervalSince(since) >= graceSeconds {
                silent.append(SilentStatusLineSession(
                    sessionKey: session.sessionKey,
                    profileKey: profileKey(session.configDir, defaultConfigDir: defaultConfigDir),
                    cwd: session.cwd, folderName: session.folderName))
            }
        }
        return (silent, next)
    }

    /// What a settings dictionary says about the status line. A `statusLine` without a command string is not one
    /// Claude Code can run, so it replaces nothing.
    public static func setting(in settings: [String: Any]) -> StatusLineSetting {
        guard let line = settings["statusLine"] as? [String: Any],
              let command = line["command"] as? String,
              !command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .unset }
        return MigrationRules.isStatusLineCommand(command) ? .keel : .other
    }

    /// The same for a file's bytes: only the `statusLine` key is looked at, the rest is dropped at once. nil when the
    /// bytes are not a JSON object (Claude Code skips such a file too).
    public static func setting(inJSON data: Data) -> StatusLineSetting? {
        if String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .unset }
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let settings = object as? [String: Any] else { return nil }
        return setting(in: settings)
    }

    /// For a folder that is not connected: the problem when its settings.json still has Keel's hooks (so Keel was
    /// turned on there and not turned off) but lost Keel's status line. nil for a folder Keel was never on in.
    public static func lostFromSettings(_ settings: [String: Any]) -> StatusLineProblem? {
        let line = setting(in: settings)
        guard line != .keel, hasKeelHook(settings) else { return nil }
        return .lostFromSettings(replaced: line == .other)
    }

    /// True when any hook command in the settings runs Keel's event hook.
    static func hasKeelHook(_ settings: [String: Any]) -> Bool {
        guard let hooks = settings["hooks"] as? [String: Any] else { return false }
        for value in hooks.values {
            for group in (value as? [[String: Any]]) ?? [] {
                for entry in (group["hooks"] as? [[String: Any]]) ?? [] {
                    if let command = entry["command"] as? String, MigrationRules.isHookCommand(command) { return true }
                }
            }
        }
        return false
    }

    /// The project settings files Claude Code reads for a session started in `cwd`, highest precedence first: the local
    /// file at the git repository's root (Claude Code 2.1.211 and later keep it there), the local file in `cwd` (where
    /// earlier versions kept it; still read), then the shared file in `cwd`. A repository whose root is the home folder
    /// keeps its local file in `cwd`.
    public static func projectFiles(cwd: String, repoRoot: String?, home: String) -> [ProjectSettingsFile] {
        let local = ".claude/settings.local.json"
        var files: [ProjectSettingsFile] = []
        if let root = repoRoot, ProfileDiscovery.matchKey(root) != ProfileDiscovery.matchKey(home),
           ProfileDiscovery.matchKey(root) != ProfileDiscovery.matchKey(cwd) {
            files.append(ProjectSettingsFile(folder: ProfileDiscovery.normalize(root), file: local))
        }
        files.append(ProjectSettingsFile(folder: ProfileDiscovery.normalize(cwd), file: local))
        files.append(ProjectSettingsFile(folder: ProfileDiscovery.normalize(cwd), file: ".claude/settings.json"))
        return files
    }

    /// The project file whose status line wins over the folder's settings.json and is not Keel's; nil when none sets
    /// one, or the one that wins is Keel's. `read` gives a file's setting (nil: missing or unreadable).
    public static func projectOverride(_ files: [ProjectSettingsFile],
                                       read: (ProjectSettingsFile) -> StatusLineSetting?) -> ProjectSettingsFile? {
        for file in files {
            switch read(file) {
            case .some(.keel): return nil
            case .some(.other): return file
            case .some(.unset), nil: continue
            }
        }
        return nil
    }

    /// True when the status line of this folder runs (a status file came after a reply, in a conversation of 2+
    /// minutes) but no status file of the folder carries a limit. `everHadLimits`: the folder showed limits earlier
    /// in this run (Claude Code drops a window once it resets, so a quiet session can lose them for a while).
    public static func sendsNoLimits(statuses: [StatusSnapshot], profileKey: String, defaultConfigDir: String,
                                     everHadLimits: Bool) -> Bool {
        if everHadLimits { return false }
        let mine = statuses.filter { self.profileKey($0.configDir, defaultConfigDir: defaultConfigDir) == profileKey }
        if mine.contains(where: { $0.fiveHour != nil || $0.weekly != nil || $0.spendLimit != nil }) { return false }
        return mine.contains { ($0.costUSD ?? 0) > 0 && ($0.durationMs ?? 0) >= graceSeconds * 1000 }
    }

    /// The one problem of a folder, most specific first. A folder that is not connected can only have lost Keel's
    /// status line; a connected one: Keel's script first (it is Keel's to fix), then a project file that replaces the
    /// status line, then "not running" in the first silent session's folder, and with no silent session "no limits".
    public static func problem(connected: Bool, lost: StatusLineProblem?, silent: [SilentStatusLineSession],
                               scriptReady: Bool, projectFile: (SilentStatusLineSession) -> ProjectSettingsFile?,
                               sendsNoLimits: Bool) -> StatusLineProblem? {
        guard connected else { return lost }
        if let first = silent.first {
            if !scriptReady { return .scriptMissing }
            for session in silent {
                if let file = projectFile(session) { return .projectOverride(folder: file.folderName, file: file.file) }
            }
            return .notRunning(folder: first.folderName)
        }
        return sendsNoLimits ? .noLimits : nil
    }
}

/// The words for a problem: the card's hint and its "How to fix" line. Plain, one sentence each.
public enum StatusLineText {
    /// The account card's hint (Now tab).
    public static func hint(_ problem: StatusLineProblem) -> String {
        switch problem {
        case .lostFromSettings(let replaced):
            return replaced
                ? "Another status line replaced Keel's in settings.json, so limits can't be read."
                : "Keel's status line was removed from settings.json, so limits can't be read."
        case .scriptMissing:
            return "Keel's status line isn't running: its script is missing or can't run, so limits can't be read."
        case .projectOverride(let folder, let file):
            return "Keel's status line isn't running in \(folder). Its \(file) sets its own status line, which replaces Keel's, so limits can't be read."
        case .notRunning(let folder):
            return "Keel's status line isn't running in \(folder), so limits can't be read."
        case .noLimits:
            return "Claude Code runs Keel's status line but sends no limits."
        }
    }

    /// One sentence that says what to do.
    public static func fix(_ problem: StatusLineProblem) -> String {
        switch problem {
        case .lostFromSettings(let replaced):
            return replaced
                ? "Turn on again puts Keel's status line back and keeps the other one running through it."
                : "Turn on again puts Keel's status line back; nothing else in settings.json changes."
        case .scriptMissing:
            return "Turn on again writes Keel's script back; settings.json stays as it is."
        case .projectOverride(let folder, let file):
            if file.hasSuffix("settings.local.json") {
                return "Remove \"statusLine\" from \(folder)/\(file); Keel never edits a project's files."
            }
            return "Remove \"statusLine\" from \(folder)/\(file), or, if the file is shared, copy this account's \"statusLine\" into \(folder)/.claude/settings.local.json, which wins for you only; Keel never edits a project's files."
        case .notRunning:
            return "Another setting wins over this account's settings.json: in Claude Code there, run /status and check \"Setting sources\" (your organisation's managed settings or a --settings flag)."
        case .noLimits:
            // Never "/login in a terminal": a terminal the user opened may run as another account, and the sign-in
            // would land there. Open terminal in the account's row sets the account's folder first.
            return "Claude Code sends limits only to a Pro or Max plan login. Run claude update, then sign this account in with your plan: in Settings > Accounts, open its row, press Open terminal and run claude auth login there. An API key has no 5-hour or weekly limit."
        }
    }

    /// The card of an account whose "Show limits and status" is off (Now tab), where its meters would be. Keel never
    /// shows another account's numbers there, even one that seems signed in to the same login, so the card says plainly
    /// that this account's usage is not on and offers one Turn on for its own folders. `account` is the account's name,
    /// nil with one account (nothing to tell apart):
    /// "Keel can't see Personal's usage yet. Turn on to show its limits."
    /// "Keel can't see your Claude usage yet. Turn on to show your limits."
    public static func usageOff(account: String?) -> String {
        guard let name = account, !name.isEmpty else {
            return "Keel can't see your Claude usage yet. Turn on to show your limits."
        }
        return "Keel can't see \(name)'s usage yet. Turn on to show its limits."
    }

    /// Numbers are shown, but not from Keel's status line: it is off for this account, so they are the usage Claude Code
    /// saved itself (`ClaudeUsageCache`, e.g. from the VS Code extension) and can be behind. "These numbers can be
    /// behind: Keel's status line is off for Personal."
    public static func behindStatusLineOff(account: String?) -> String {
        guard let name = account, !name.isEmpty else {
            return "These numbers can be behind: Keel's status line is off."
        }
        return "These numbers can be behind: Keel's status line is off for \(name)."
    }

    /// The same when Keel's status line is on but has a problem (`StatusLineProblem`): "can't be read" would be wrong
    /// while numbers show, so this says what they are instead. `fix(problem)` still says what to do.
    public static let behindStatusLineProblem = "These numbers can be behind: Keel's status line isn't running."

    /// "How to fix" under `behindStatusLineOff`.
    public static let behindStatusLineOffFix = "Turn on adds Keel's status line to this account's settings.json, so "
        + "every reply in a terminal brings fresh numbers. The Claude Code extension in VS Code or Cursor never runs a "
        + "status line: there, open Account & usage to refresh what Keel shows. Until then Keel shows the usage Claude "
        + "Code saved last, which can be minutes or hours old."

    /// The words an "Other accounts" line adds for an account whose usage is not on: "usage not on".
    public static let usageOffShort = "usage not on"

    /// Short words for a list row (Settings > Accounts): "Limits not arriving".
    public static let shortState = "Limits not arriving"
    /// The fix button.
    public static let turnOnAgain = "Turn on again"
    /// The fold that shows `fix`.
    public static let howToFix = "How to fix"
    public static let hideFix = "Hide"
}

/// The two small reads the rules need. Each file is read in one bounded read and only its `statusLine` and hook
/// commands are looked at; nothing is kept but the verdict.
public enum StatusLineFiles {
    /// The most a settings file may hold to be read here (Claude Code's are a few KB).
    static let maxBytes = 256 * 1024

    /// The setting of one file: nil when it is missing, not a plain file, too big, or not a JSON object. A link is
    /// followed once to its target (dotfile setups), and the target is read without following any further link.
    public static func setting(atPath path: String) -> StatusLineSetting? {
        guard let data = bytes(atPath: path) else { return nil }
        return StatusLineCheck.setting(inJSON: data)
    }

    /// `lostFromSettings` for a Claude folder's settings.json; nil when it is fine, missing or unreadable.
    public static func lostFromSettings(profileDir: String) -> StatusLineProblem? {
        guard let data = bytes(atPath: profileDir + "/settings.json"),
              let object = try? JSONSerialization.jsonObject(with: data),
              let settings = object as? [String: Any] else { return nil }
        return StatusLineCheck.lostFromSettings(settings)
    }

    /// The project file that replaces Keel's status line for a session started in `cwd` (see
    /// `StatusLineCheck.projectFiles`), nil when none does.
    public static func projectOverride(cwd: String, home: String) -> ProjectSettingsFile? {
        let files = StatusLineCheck.projectFiles(cwd: cwd, repoRoot: repoRoot(of: cwd), home: home)
        return StatusLineCheck.projectOverride(files) { setting(atPath: $0.path) }
    }

    /// True when Keel's status line script is in `binDir` and can be run.
    public static func scriptReady(binDir: String) -> Bool {
        FileManager.default.isExecutableFile(atPath: binDir + "/" + KeelScripts.statusLineName)
    }

    /// The nearest folder at or above `cwd` that holds a `.git` entry (a folder, or a file in a worktree); nil when
    /// there is none. At most 64 levels.
    static func repoRoot(of cwd: String) -> String? {
        var dir = ProfileDiscovery.normalize(cwd)
        for _ in 0..<64 {
            if dir.isEmpty { return nil }
            if FileManager.default.fileExists(atPath: (dir == "/" ? "" : dir) + "/.git") { return dir }
            if dir == "/" { return nil }
            let parent = (dir as NSString).deletingLastPathComponent
            if parent == dir { return nil }
            dir = parent.isEmpty ? "/" : parent
        }
        return nil
    }

    private static func bytes(atPath path: String) -> Data? {
        let real = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        return ClaudeIntegration.readPlainFile(atPath: real, maxBytes: maxBytes)
    }
}
