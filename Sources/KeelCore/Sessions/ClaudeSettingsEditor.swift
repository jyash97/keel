// ClaudeSettingsEditor.swift
// Layer: KeelCore / Sessions / rules (pure dictionary transforms, no file access).
// Adds or removes Keel's status line and hooks in a Claude Code settings.json dictionary, plus the
// optional "guard" hooks (keel-guard.sh) that Session limits uses to pause an agent.
// The file reading/writing, backups and symlink handling live in ClaudeIntegration (Services).
import Foundation

public enum ClaudeSettingsEditor {
    /// Hook events Keel listens to. `PreToolUse` only for Claude's questions (see `hookMatchers`). `StopFailure`
    /// (a turn that ended on an API error such as a usage limit) is how Keel tells "stopped at the limit" from
    /// "carrying on with usage credits"; the script keeps one classified word of it, never the error text. A profile
    /// Connected before it gets the entry at launch (`addingMissingHooks`).
    public static let hookEvents = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse",
                                    "Notification", "Stop", "SessionEnd", "StopFailure"]

    /// The `matcher` of Keel's group per event (events not listed have none). PostToolUse: every tool.
    /// PreToolUse: only `AskUserQuestion`, so the hook runs when Claude shows a question and for nothing
    /// else (one tiny file write, no output, so the question appears exactly as before).
    public static let hookMatchers: [String: String] = ["PostToolUse": "*",
                                                        "PreToolUse": SessionStateResolver.questionTool]

    /// The command string stored in settings.json. Quoted because the path contains a space
    /// ("Application Support"); see `KeelScripts.quotedPath`.
    public static func statusLineCommand(binDir: String) -> String {
        KeelScripts.quotedPath(binDir: binDir, name: KeelScripts.statusLineName)
    }

    public static func hookCommand(binDir: String, event: String) -> String {
        KeelScripts.quotedPath(binDir: binDir, name: KeelScripts.hookName) + " \(event)"
    }

    /// The two events the guard listens to: before every tool call, and before a prompt is sent.
    public static let guardEvents = ["PreToolUse", "UserPromptSubmit"]

    /// How long the guard may wait for memory before a tool call, in seconds. Keep in step with the default
    /// in `KeelScripts.guardScript` (`max=540`): the script is never given a third argument.
    public static let guardWaitSeconds = 540
    /// The hook timeout of the PreToolUse guard entry when "Pause agents when memory is tight" is on: the
    /// longest wait plus a margin. Claude Code's hook `timeout` is in seconds. Without that option the entry
    /// keeps its short timeout (`guardQuickTimeout`), because then the script never waits.
    public static let guardTimeoutSeconds = 600
    /// The hook timeout of every other guard entry (the script returns at once).
    public static let guardQuickTimeout = 5

    /// The timeout an entry for `event` gets: PreToolUse waits for memory only when `allowWait`.
    public static func guardTimeout(event: String, allowWait: Bool) -> Int {
        (allowWait && event == "PreToolUse") ? guardTimeoutSeconds : guardQuickTimeout
    }

    /// The guard command for one event, e.g. `"<bin>/keel-guard.sh" claude PreToolUse`. Quoted for
    /// the same reason as the other commands ("Application Support" has a space).
    public static func guardCommand(binDir: String, event: String) -> String {
        KeelScripts.quotedPath(binDir: binDir, name: KeelScripts.guardName) + " claude \(event)"
    }

    /// True when the settings already point at Keel's status line script (under its new name, or the
    /// name it had before v0.9.0: such a profile is connected until the migration rewrites it).
    public static func isConnected(_ settings: [String: Any]) -> Bool {
        guard let line = settings["statusLine"] as? [String: Any],
              let command = line["command"] as? String else { return false }
        return MigrationRules.isStatusLineCommand(command)
    }

    /// The user's own status line command, if there is one that is not Keel's.
    /// ClaudeIntegration saves this so Keel can keep running it and restore it later.
    public static func foreignStatusLineCommand(in settings: [String: Any]) -> String? {
        guard let line = settings["statusLine"] as? [String: Any],
              let command = line["command"] as? String,
              !command.isEmpty,
              !MigrationRules.isStatusLineCommand(command) else { return nil }
        return command
    }

    /// The user's own `statusLine` object, if there is one that is not Keel's: an object with something in it whose
    /// `command` (when it has one) does not run Keel's script. The whole object (type, command, padding, any other
    /// key) is what ClaudeIntegration saves at Connect and puts back at Disconnect, so a status line of another
    /// `type`, or one without a command, comes back too.
    public static func foreignStatusLine(in settings: [String: Any]) -> [String: Any]? {
        guard let line = settings["statusLine"] as? [String: Any], !line.isEmpty else { return nil }
        if let command = line["command"] as? String, MigrationRules.isStatusLineCommand(command) { return nil }
        return line
    }

    /// The `statusLine` Disconnect puts back. Connect changed only `type` and `command`: those come from the saved
    /// object (a key it does not have goes). Every other key keeps the value it has in the file now (the user may
    /// have changed `padding` while connected), and a key that only the saved object has comes back.
    public static func restoredStatusLine(current: [String: Any], saved: [String: Any]) -> [String: Any] {
        var line = current
        for key in ["type", "command"] { line[key] = saved[key] }
        for (key, value) in saved where line[key] == nil { line[key] = value }
        return line
    }

    // MARK: - Unexpected shapes

    /// A reason when `hooks`, one of Keel's hook events or `statusLine` holds something Keel would
    /// have to replace to connect (not an object / not a list of objects). Connect stops then, so a
    /// hand-written file is never silently rewritten. Nil when connecting loses nothing.
    /// A missing key, or a JSON null, is fine.
    public static func unexpectedShape(_ settings: [String: Any]) -> String? {
        if let hooks = settings["hooks"], !(hooks is NSNull) {
            guard let table = hooks as? [String: Any] else { return "\"hooks\" is not an object" }
            for event in hookEvents {
                guard let value = table[event], !(value is NSNull) else { continue }
                if (value as? [[String: Any]]) == nil { return "\"hooks\" > \"\(event)\" is not a list of objects" }
            }
        }
        // The subagent entries (SubagentStart, SubagentStop and the three tool events) are added with Connect too.
        if let reason = SubagentHookEditor.unexpectedShape(settings) { return reason }
        if let line = settings["statusLine"], !(line is NSNull), (line as? [String: Any]) == nil {
            return "\"statusLine\" is not an object"
        }
        return nil
    }

    // MARK: - Connect

    /// Returns a copy of `settings` with Keel's status line and hooks added.
    /// Everything else (other keys, other hooks) is left untouched. Safe to call twice. The subagent entries
    /// (`SubagentHookEditor`) are not part of it: `ClaudeIntegration` adds them next to it, so Connect, the launch
    /// refresh and Disconnect treat them as one set.
    public static func connect(settings original: [String: Any], binDir: String) -> [String: Any] {
        // Entries from before v0.9.0 move to the new script names first, so none is doubled.
        let settings = migrateLegacy(settings: original, binDir: binDir)
        var out = settings

        // statusLine: keep any existing keys (e.g. "padding"), replace type + command.
        var statusLine = (settings["statusLine"] as? [String: Any]) ?? [:]
        statusLine["type"] = "command"
        statusLine["command"] = statusLineCommand(binDir: binDir)
        out["statusLine"] = statusLine

        out["hooks"] = withKeelHooks((settings["hooks"] as? [String: Any]) ?? [:], binDir: binDir)
        return out
    }

    /// The `hooks` table with one Keel group added to every event in `hookEvents` that has none yet (a group
    /// whose command runs keel-hook.sh, or tend-hook.sh until the migration rewrites it). Nothing else changes.
    static func withKeelHooks(_ original: [String: Any], binDir: String) -> [String: Any] {
        var hooks = original
        for event in hookEvents {
            var groups = (hooks[event] as? [[String: Any]]) ?? []
            if !groups.contains(where: { groupContainsKeelHook($0) }) {
                let entry: [String: Any] = ["type": "command",
                                            "command": hookCommand(binDir: binDir, event: event)]
                var group: [String: Any] = ["hooks": [entry]]
                if let matcher = hookMatchers[event] { group["matcher"] = matcher }
                groups.append(group)
            }
            hooks[event] = groups
        }
        return hooks
    }

    /// A copy of an already Connected profile's settings with the hook entries a newer Keel listens to added
    /// (the `PreToolUse` question entry came after the first release). Only Keel's own missing groups are
    /// added; the status line and every other key and hook stay as they are. The same dictionary comes back
    /// when the profile is not Connected, when its hooks have a shape Keel does not know, or when nothing is
    /// missing.
    public static func addingMissingHooks(settings: [String: Any], binDir: String) -> [String: Any] {
        guard isConnected(settings), unexpectedShape(settings) == nil else { return settings }
        let hooks = (settings["hooks"] as? [String: Any]) ?? [:]
        let updated = withKeelHooks(hooks, binDir: binDir)
        if NSDictionary(dictionary: updated).isEqual(to: hooks) { return settings }
        var out = settings
        out["hooks"] = updated
        return out
    }

    // MARK: - Disconnect

    /// Returns a copy of `settings` with Keel removed.
    /// - originalStatusLine: the command saved at connect time (what Keel saved before it kept the whole object);
    ///   restored if present.
    public static func disconnect(settings: [String: Any], originalStatusLine: String?) -> [String: Any] {
        var saved: [String: Any]?
        if let command = originalStatusLine, !command.isEmpty { saved = ["type": "command", "command": command] }
        return disconnect(settings: settings, originalStatusLineObject: saved)
    }

    /// Returns a copy of `settings` with Keel removed.
    /// - originalStatusLineObject: the user's own statusLine object (saved at Connect, or read from the backup made
    ///   before it); put back with `restoredStatusLine`. Keel's status line is removed only when there is none,
    ///   which means the user had no status line of their own.
    public static func disconnect(settings: [String: Any], originalStatusLineObject: [String: Any]?) -> [String: Any] {
        var out = settings

        // Hooks: remove only entries whose command mentions keel-hook, keel-guard, keel-ask or keel-subagent (or
        // the names they had before v0.9.0).
        if let hooks = settings["hooks"] as? [String: Any] {
            let kept = removingHooks(from: hooks, where: {
                isKeelHook($0) || isGuardHook($0) || AskHookEditor.isAskEntry($0) || SubagentHookEditor.isEntry($0)
            })
            if kept.isEmpty {
                out.removeValue(forKey: "hooks")
            } else {
                out["hooks"] = kept
            }
        }

        // Status line: restore the original if we saved one, otherwise remove ours.
        if isConnected(settings) {
            if let saved = originalStatusLineObject, !saved.isEmpty {
                let current = (settings["statusLine"] as? [String: Any]) ?? [:]
                out["statusLine"] = restoredStatusLine(current: current, saved: saved)
            } else {
                out.removeValue(forKey: "statusLine")
            }
        }
        return out
    }

    /// `settings` after Keel took entries out, with the empty `hooks` table and the empty event lists that the file
    /// had before Keel (`original`: its backup) put back. Taking out Keel's last entry drops a table or a list left
    /// empty, which is right when Keel made it and wrong when the person had it (`"hooks": {}` or
    /// `"PreToolUse": []`): without this, Disconnect would not give such a file back as it was. Nothing else changes,
    /// and nothing is put back into a `hooks` of another shape.
    public static func keepingEmptyHooks(_ settings: [String: Any], original: [String: Any]?) -> [String: Any] {
        guard let before = original?["hooks"] as? [String: Any] else { return settings }
        let present = settings["hooks"]
        if let present = present, !(present is [String: Any]) { return settings }
        var hooks = (present as? [String: Any]) ?? [:]
        // No table now: only a table that held nothing but empty lists before comes back.
        if present == nil, !before.values.allSatisfy({ ($0 as? [Any])?.isEmpty == true }) { return settings }
        var changed = present == nil
        for (event, value) in before where hooks[event] == nil {
            guard let list = value as? [Any], list.isEmpty else { continue }
            hooks[event] = [Any]()
            changed = true
        }
        guard changed else { return settings }
        var out = settings
        out["hooks"] = hooks
        return out
    }

    // MARK: - Session limits guard

    /// A reason when `hooks`, "PreToolUse" or "UserPromptSubmit" holds something the guard would
    /// have to replace (not an object / not a list of objects). Same idea as `unexpectedShape`,
    /// for the two events the guard touches. Nil when adding the guard loses nothing.
    public static func unexpectedGuardShape(_ settings: [String: Any]) -> String? {
        guard let hooks = settings["hooks"], !(hooks is NSNull) else { return nil }
        guard let table = hooks as? [String: Any] else { return "\"hooks\" is not an object" }
        for event in guardEvents {
            guard let value = table[event], !(value is NSNull) else { continue }
            if (value as? [[String: Any]]) == nil { return "\"hooks\" > \"\(event)\" is not a list of objects" }
        }
        return nil
    }

    /// True when both guard events already run Keel's guard script. The script's old name
    /// (tend-guard.sh) does not count: that entry is rewritten by the migration, and until then
    /// the guard is not Keel's current one.
    public static func hasGuard(_ settings: [String: Any]) -> Bool {
        guard let hooks = settings["hooks"] as? [String: Any] else { return false }
        return guardEvents.allSatisfy { event in
            let groups = (hooks[event] as? [[String: Any]]) ?? []
            return groups.contains(where: { groupContainsCurrentGuard($0) })
        }
    }

    /// Returns a copy of `settings` with the guard hooks added (PreToolUse and UserPromptSubmit).
    /// Every other key and hook is left untouched. Safe to call twice: when the exact command is
    /// already there nothing changes; a guard entry that points somewhere else (Keel moved) is
    /// replaced rather than doubled.
    /// - allowWait: "Pause agents when memory is tight" is on, so the PreToolUse entry needs the long
    ///   timeout (`guardTimeoutSeconds`) for the script's wait. An entry that has the right command but a
    ///   shorter timeout is fixed in place (same position, nothing else changes). With `allowWait` false
    ///   an existing entry is never touched, whatever its timeout (so a Codex user is not asked to trust it
    ///   again for nothing).
    public static func addGuard(settings: [String: Any], binDir: String, allowWait: Bool = false) -> [String: Any] {
        var out = settings
        var hooks = (settings["hooks"] as? [String: Any]) ?? [:]
        for event in guardEvents {
            let command = guardCommand(binDir: binDir, event: event)
            let timeout = guardTimeout(event: event, allowWait: allowWait)
            var groups = (hooks[event] as? [[String: Any]]) ?? []
            var alreadyThere = false
            for gi in groups.indices {
                guard var entries = groups[gi]["hooks"] as? [[String: Any]] else { continue }
                var changed = false
                for ei in entries.indices where (entries[ei]["command"] as? String) == command {
                    alreadyThere = true
                    if allowWait && event == "PreToolUse" && timeoutSeconds(of: entries[ei]) != timeout {
                        entries[ei]["timeout"] = timeout
                        changed = true
                    }
                }
                if changed { groups[gi]["hooks"] = entries }
            }
            if !alreadyThere {
                groups = removingGuard(from: groups)
                let entry: [String: Any] = ["type": "command", "command": command, "timeout": timeout]
                var group: [String: Any] = ["hooks": [entry]]
                if event == "PreToolUse" { group["matcher"] = "*" }   // match every tool
                groups.append(group)
            }
            hooks[event] = groups
        }
        out["hooks"] = hooks
        return out
    }

    /// An entry's `timeout` as a whole number of seconds (nil when it has none or it is not a number).
    static func timeoutSeconds(of entry: [String: Any]) -> Int? {
        if let value = entry["timeout"] as? Int { return value }
        if let value = entry["timeout"] as? NSNumber { return value.intValue }
        return nil
    }

    /// Returns a copy of `settings` without Keel's guard hooks. Other hooks, even in the same
    /// group, stay. Safe to call when the guard is not there.
    public static func removeGuard(settings: [String: Any]) -> [String: Any] {
        guard let hooks = settings["hooks"] as? [String: Any] else { return settings }
        let kept = removingHooks(from: hooks, where: { isGuardHook($0) })
        // Nothing of Keel's in there: hand the input back untouched (an empty `hooks` table or an empty
        // event list of the user's own stays exactly as it was).
        if NSDictionary(dictionary: kept).isEqual(to: hooks) { return settings }
        var out = settings
        if kept.isEmpty {
            out.removeValue(forKey: "hooks")
        } else {
            out["hooks"] = kept
        }
        return out
    }

    // MARK: - From Tend (before v0.9.0)

    /// True when the status line or a hook still runs one of the old scripts (tend-statusline.sh,
    /// tend-hook.sh, tend-guard.sh).
    public static func hasLegacyEntries(_ settings: [String: Any]) -> Bool {
        if let line = settings["statusLine"] as? [String: Any],
           let command = line["command"] as? String, MigrationRules.isLegacyCommand(command) {
            return true
        }
        guard let hooks = settings["hooks"] as? [String: Any] else { return false }
        for value in hooks.values {
            for group in (value as? [[String: Any]]) ?? [] {
                for entry in (group["hooks"] as? [[String: Any]]) ?? [] {
                    if let command = entry["command"] as? String, MigrationRules.isLegacyCommand(command) { return true }
                }
            }
        }
        return false
    }

    /// A copy of `settings` where every command that runs an old script runs the new one in `binDir`
    /// (same event, same arguments, same timeout and matcher). Nothing else changes. Safe to call twice;
    /// the same object comes back when there is nothing to rewrite.
    public static func migrateLegacy(settings: [String: Any], binDir: String) -> [String: Any] {
        guard hasLegacyEntries(settings) else { return settings }
        var out = settings
        if var line = settings["statusLine"] as? [String: Any],
           let command = line["command"] as? String,
           let rewritten = MigrationRules.rewrittenCommand(command, binDir: binDir) {
            line["command"] = rewritten
            out["statusLine"] = line
        }
        if let hooks = settings["hooks"] as? [String: Any] {
            out["hooks"] = migratingHooks(hooks, binDir: binDir)
        }
        return out
    }

    /// The `hooks` table with old commands rewritten. An old entry whose new command is already in the
    /// same event (an earlier partial run, or the user connected again) is dropped instead of doubled;
    /// a group that only held such entries goes with them. Codex's `statusMessage` "Tend" becomes "Keel".
    static func migratingHooks(_ hooks: [String: Any], binDir: String) -> [String: Any] {
        var result = hooks
        for (event, value) in hooks {
            guard let groups = value as? [[String: Any]] else { continue }
            var present = Set<String>()
            for group in groups {
                for entry in (group["hooks"] as? [[String: Any]]) ?? [] {
                    if let command = entry["command"] as? String { present.insert(command) }
                }
            }
            var newGroups: [[String: Any]] = []
            for group in groups {
                guard let entries = group["hooks"] as? [[String: Any]] else {
                    newGroups.append(group)
                    continue
                }
                var newEntries: [[String: Any]] = []
                for entry in entries {
                    guard let command = entry["command"] as? String,
                          let rewritten = MigrationRules.rewrittenCommand(command, binDir: binDir) else {
                        newEntries.append(entry)
                        continue
                    }
                    if present.contains(rewritten) { continue }   // already there: drop the old one
                    present.insert(rewritten)
                    var moved = entry
                    moved["command"] = rewritten
                    if (moved["statusMessage"] as? String) == MigrationRules.legacySupportFolder {
                        moved["statusMessage"] = MigrationRules.supportFolder
                    }
                    newEntries.append(moved)
                }
                if newEntries.isEmpty && !entries.isEmpty { continue }   // the group only held old duplicates
                var newGroup = group
                newGroup["hooks"] = newEntries
                newGroups.append(newGroup)
            }
            result[event] = newGroups
        }
        return result
    }

    // MARK: - Helpers

    /// A copy of the `hooks` table with every entry that matches `predicate` taken out. A group
    /// that only held such entries is dropped, an event with no groups left is dropped, groups
    /// holding other hooks keep those. Values of an unknown shape, and events we removed nothing from, are left alone.
    static func removingHooks(from hooks: [String: Any], where predicate: ([String: Any]) -> Bool) -> [String: Any] {
        var result = hooks
        for (event, value) in hooks {
            guard let groups = value as? [[String: Any]] else { continue }
            var keptGroups: [[String: Any]] = []
            var removedHere = false
            for group in groups {
                guard let entries = group["hooks"] as? [[String: Any]] else {
                    keptGroups.append(group)
                    continue
                }
                let kept = entries.filter { !predicate($0) }
                if kept.count == entries.count {
                    keptGroups.append(group)       // nothing of ours in this group
                } else if !kept.isEmpty {
                    var g = group
                    g["hooks"] = kept
                    keptGroups.append(g)           // group has other hooks; keep those
                    removedHere = true
                } else {
                    removedHere = true             // group only held ours, drop it
                }
            }
            // Only an event we actually took something out of may disappear; an event list that was
            // already empty (the user's own) is left as it was.
            if keptGroups.isEmpty && removedHere {
                result.removeValue(forKey: event)
            } else {
                result[event] = keptGroups
            }
        }
        return result
    }

    private static func removingGuard(from groups: [[String: Any]]) -> [[String: Any]] {
        var result: [[String: Any]] = []
        for group in groups {
            guard let entries = group["hooks"] as? [[String: Any]] else {
                result.append(group)
                continue
            }
            let kept = entries.filter { !isGuardHook($0) }
            if kept.count == entries.count {
                result.append(group)
            } else if !kept.isEmpty {
                var g = group
                g["hooks"] = kept
                result.append(g)
            }
        }
        return result
    }

    /// A guard entry of either name (what removal looks for).
    private static func isGuardHook(_ entry: [String: Any]) -> Bool {
        guard let command = entry["command"] as? String else { return false }
        return MigrationRules.isGuardCommand(command)
    }

    private static func groupContainsCurrentGuard(_ group: [String: Any]) -> Bool {
        guard let entries = group["hooks"] as? [[String: Any]] else { return false }
        return entries.contains { entry in
            guard let command = entry["command"] as? String else { return false }
            return MigrationRules.containsFileName(command, KeelScripts.guardName)
        }
    }

    private static func isKeelHook(_ entry: [String: Any]) -> Bool {
        guard let command = entry["command"] as? String else { return false }
        return MigrationRules.isHookCommand(command)
    }

    private static func groupContainsKeelHook(_ group: [String: Any]) -> Bool {
        guard let entries = group["hooks"] as? [[String: Any]] else { return false }
        return entries.contains(where: { isKeelHook($0) })
    }
}
