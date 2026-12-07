// CodexHooksEditor.swift
// Layer: KeelCore / SessionLimits / rules (pure dictionary transforms, no file access).
// Adds or removes Keel's guard in a Codex `hooks.json` dictionary. The file lives at
// <CODEX_HOME>/hooks.json and looks like
//   {"hooks": {"PreToolUse": [{"hooks": [{"type": "command", "command": "...", "timeout": 5,
//                                         "statusMessage": "Keel"}]}],
//              "UserPromptSubmit": [ ... ]}}
// (a top-level "description" may also be there). It is the same shape as the `hooks` table of Claude
// Code's settings.json, so the shape check, "is the guard there?" and removal reuse
// ClaudeSettingsEditor's functions (they look for the script name "keel-guard", or its old name
// "tend-guard", in the command).
// Reading and writing the file, backups and the "created by Keel" rule are in CodexHooksFile.
//
// Codex only runs a hook the user has trusted: a new or changed hook is skipped until the user runs
// `/hooks` in Codex and trusts it. Keel cannot see whether that happened.
import Foundation

public enum CodexHooksEditor {
    /// The events the guard listens to (the same two as for Claude Code).
    public static let events = ClaudeSettingsEditor.guardEvents

    /// `"<bin>/keel-guard.sh" codex PreToolUse` (quoted: "Application Support" has a space).
    public static func command(binDir: String, event: String) -> String {
        KeelScripts.quotedPath(binDir: binDir, name: KeelScripts.guardName) + " codex \(event)"
    }

    /// A reason when `hooks`, "PreToolUse" or "UserPromptSubmit" is not the shape Keel knows (so the
    /// file is left alone). Nil when adding the guard loses nothing.
    public static func unexpectedShape(_ doc: [String: Any]) -> String? {
        ClaudeSettingsEditor.unexpectedGuardShape(doc)
    }

    /// True when both events already run a Keel guard.
    public static func hasGuard(_ doc: [String: Any]) -> Bool {
        ClaudeSettingsEditor.hasGuard(doc)
    }

    /// True when both events run the guard at exactly this `binDir` (nothing to rewrite). With `allowWait`
    /// the PreToolUse entry must also have the long timeout the script's memory wait needs.
    public static func hasCurrentGuard(_ doc: [String: Any], binDir: String, allowWait: Bool = false) -> Bool {
        guard let hooks = doc["hooks"] as? [String: Any] else { return false }
        return events.allSatisfy { event in
            let wanted = command(binDir: binDir, event: event)
            let timeout = ClaudeSettingsEditor.guardTimeout(event: event, allowWait: allowWait)
            let groups = (hooks[event] as? [[String: Any]]) ?? []
            return groups.contains { group in
                let entries = (group["hooks"] as? [[String: Any]]) ?? []
                return entries.contains { entry in
                    (entry["command"] as? String) == wanted
                        && (!allowWait || event != "PreToolUse" || ClaudeSettingsEditor.timeoutSeconds(of: entry) == timeout)
                }
            }
        }
    }

    /// A copy of `doc` with the guard added to both events. Everything else stays. Safe to call twice;
    /// a guard that points somewhere else (Keel moved) is replaced, not doubled.
    /// - allowWait: "Pause agents when memory is tight" is on: the PreToolUse entry gets the long timeout
    ///   (`ClaudeSettingsEditor.guardTimeoutSeconds`, Codex's hook `timeout` is in seconds too) so the script
    ///   can wait for memory. An existing entry with the right command and a shorter timeout is fixed in
    ///   place. Codex asks the user to trust a changed hook again (`/hooks`).
    public static func addGuard(doc: [String: Any], binDir: String, allowWait: Bool = false) -> [String: Any] {
        if hasCurrentGuard(doc, binDir: binDir, allowWait: allowWait) { return doc }
        // Right command everywhere, only a short timeout: change the timeout in place.
        if allowWait, hasCurrentGuard(doc, binDir: binDir, allowWait: false) {
            return withLongTimeout(doc, binDir: binDir)
        }
        var out = ClaudeSettingsEditor.removeGuard(settings: doc)
        var hooks = (out["hooks"] as? [String: Any]) ?? [:]
        for event in events {
            var groups = (hooks[event] as? [[String: Any]]) ?? []
            let entry: [String: Any] = ["type": "command",
                                        "command": command(binDir: binDir, event: event),
                                        "timeout": ClaudeSettingsEditor.guardTimeout(event: event, allowWait: allowWait),
                                        "statusMessage": "Keel"]
            groups.append(["hooks": [entry]])
            hooks[event] = groups
        }
        out["hooks"] = hooks
        return out
    }

    /// A copy of `doc` where the PreToolUse guard entry (the one running this `binDir`'s script) has the long
    /// timeout. Nothing else changes: same position, same command.
    private static func withLongTimeout(_ doc: [String: Any], binDir: String) -> [String: Any] {
        let event = "PreToolUse"
        let wanted = command(binDir: binDir, event: event)
        let timeout = ClaudeSettingsEditor.guardTimeoutSeconds
        var hooks = (doc["hooks"] as? [String: Any]) ?? [:]
        var groups = (hooks[event] as? [[String: Any]]) ?? []
        for gi in groups.indices {
            guard var entries = groups[gi]["hooks"] as? [[String: Any]] else { continue }
            var changed = false
            for ei in entries.indices where (entries[ei]["command"] as? String) == wanted
                && ClaudeSettingsEditor.timeoutSeconds(of: entries[ei]) != timeout {
                entries[ei]["timeout"] = timeout
                changed = true
            }
            if changed { groups[gi]["hooks"] = entries }
        }
        hooks[event] = groups
        var out = doc
        out["hooks"] = hooks
        return out
    }

    /// A copy of `doc` without Keel's guard. Other hooks stay; an emptied `hooks` table is dropped.
    public static func removeGuard(doc: [String: Any]) -> [String: Any] {
        ClaudeSettingsEditor.removeGuard(settings: doc)
    }

    /// True when a guard entry still runs the old tend-guard.sh (before v0.9.0).
    public static func hasLegacyEntries(_ doc: [String: Any]) -> Bool {
        ClaudeSettingsEditor.hasLegacyEntries(doc)
    }

    /// A copy of `doc` where the old guard commands run keel-guard.sh in `binDir` (the "statusMessage" too).
    /// Everything else stays; the same document comes back when there is nothing to rewrite.
    public static func migrateLegacy(doc: [String: Any], binDir: String) -> [String: Any] {
        ClaudeSettingsEditor.migrateLegacy(settings: doc, binDir: binDir)
    }

    /// True when Keel manages this file: some entry runs Keel's guard or Keel's ask script. Only then do the
    /// subagent entries (SubagentStart, SubagentStop) belong in it; they go when the last of those goes.
    public static func isManagedByKeel(_ doc: [String: Any]) -> Bool {
        guard let hooks = doc["hooks"] as? [String: Any] else { return false }
        for value in hooks.values {
            for group in (value as? [[String: Any]]) ?? [] {
                for entry in (group["hooks"] as? [[String: Any]]) ?? [] {
                    guard let command = entry["command"] as? String else { continue }
                    if MigrationRules.isGuardCommand(command) || MigrationRules.isAskCommand(command) { return true }
                }
            }
        }
        return false
    }

    /// A copy of `doc` where Keel's subagent entries follow the rest of Keel's: added (Codex's two events) while the
    /// guard or the ask entry is there, taken out when neither is. The same document comes back when the subagent
    /// events hold a shape Keel does not know (they are left alone and the guard still works), or when nothing changes.
    public static func reconcilingSubagent(_ doc: [String: Any], binDir: String) -> [String: Any] {
        guard SubagentHookEditor.unexpectedShape(doc, tool: "codex") == nil else { return doc }
        if isManagedByKeel(doc) {
            return SubagentHookEditor.add(doc: doc, binDir: binDir, tool: "codex")
        }
        return SubagentHookEditor.remove(doc: doc)
    }

    /// True when nothing is left in the document: Keel made the file and only its own entries were in it.
    public static func isEmpty(_ doc: [String: Any]) -> Bool {
        doc.isEmpty
    }

    // MARK: - Keeping every group in its place

    /// The group left where one of Keel's was taken out: no handlers, so Codex runs nothing for it.
    static let placeholder: [String: Any] = ["hooks": [[String: Any]]()]

    /// A copy of `after` (what the editors above made of `before`) in which every group keeps the position it had in
    /// `before`. Codex keeps the trust and the on/off state of each hook in config.toml under a key made of the
    /// file, the event and the group's and handler's POSITION (`<path>:<event>:<group>:<handler>`). The editors above
    /// take Keel's group out and append a new one at the end; that moves every later group, so the user's own hooks
    /// after Keel's would show as changed and stop running until trusted again, and an `enabled = false` could land
    /// on another hook. So, per event:
    ///   - a group of the user's (any group with an entry that is not Keel's) stays at its index;
    ///   - a group of Keel's that did not change goes back to its own index;
    ///   - a new or changed group of Keel's takes the first free place (where a group of Keel's was taken out, or a
    ///     placeholder left by an earlier removal), so a script that moved is rewritten in its old place; only when
    ///     there is none does it go at the end;
    ///   - a place nobody takes keeps a placeholder `{"hooks": []}`; placeholders at the end of the list are dropped.
    /// An event whose list is not of the shape Keel knows, or where the user's groups do not line up one for one
    /// (not an edit of Keel's own groups), is left as `after` has it. Claude Code's settings.json does not key by
    /// position, so this is for Codex's hooks.json only.
    public static func keepingPositions(before: [String: Any], after: [String: Any]) -> [String: Any] {
        guard let oldTable = before["hooks"] as? [String: Any] else { return after }
        let newTable = after["hooks"] as? [String: Any]
        if after["hooks"] != nil && newTable == nil { return after }
        var table = newTable ?? [:]
        var changed = false
        for (event, oldValue) in oldTable {
            guard let oldGroups = oldValue as? [[String: Any]] else { continue }
            let newGroups: [[String: Any]]
            if let value = table[event] {
                guard let groups = value as? [[String: Any]] else { continue }
                newGroups = groups
            } else {
                newGroups = []
            }
            guard let placed = placing(newGroups, like: oldGroups) else { continue }
            // The event went, and nothing of the user's needs a place in it: it stays gone.
            if placed.isEmpty && table[event] == nil { continue }
            table[event] = placed
            changed = true
        }
        guard changed else { return after }
        if table.isEmpty && newTable == nil { return after }
        var out = after
        out["hooks"] = table
        return out
    }

    /// One event's groups from `after`, placed like `before` (see `keepingPositions`). nil when the user's groups in
    /// the two lists are not the same in number.
    static func placing(_ after: [[String: Any]], like before: [[String: Any]]) -> [[String: Any]]? {
        let userIndexes = before.indices.filter { isUserGroup(before[$0]) }
        let userGroups = after.filter { isUserGroup($0) }
        guard userIndexes.count == userGroups.count else { return nil }
        var slots = [[String: Any]?](repeating: nil, count: before.count)
        for (k, index) in userIndexes.enumerated() { slots[index] = userGroups[k] }
        var keel = after.filter { !isUserGroup($0) && !isPlaceholder($0) }
        // Keel's groups that did not change go back to their own place.
        for index in before.indices where slots[index] == nil && !isPlaceholder(before[index]) {
            if let match = keel.firstIndex(where: { NSDictionary(dictionary: $0).isEqual(to: before[index]) }) {
                slots[index] = keel.remove(at: match)
            }
        }
        // The others fill the free places in order, then go at the end.
        for index in slots.indices where slots[index] == nil && !keel.isEmpty {
            slots[index] = keel.removeFirst()
        }
        var result = slots.map { $0 ?? placeholder }
        result.append(contentsOf: keel)
        while let last = result.last, isPlaceholder(last) { result.removeLast() }
        return result
    }

    /// `{"hooks": []}` and nothing else: a place kept for positions, with no hook in it.
    static func isPlaceholder(_ group: [String: Any]) -> Bool {
        group.count == 1 && (group["hooks"] as? [Any])?.isEmpty == true
    }

    /// A group with at least one entry that is not Keel's (or a shape Keel does not know): the user's.
    static func isUserGroup(_ group: [String: Any]) -> Bool {
        if isPlaceholder(group) { return false }
        guard let entries = group["hooks"] as? [[String: Any]], !entries.isEmpty else { return true }
        return !entries.allSatisfy { isKeelEntry($0) }
    }

    /// An entry that runs one of Keel's scripts (any name it ever had).
    static func isKeelEntry(_ entry: [String: Any]) -> Bool {
        guard let command = entry["command"] as? String else { return false }
        return MigrationRules.isHookCommand(command) || MigrationRules.isGuardCommand(command)
            || MigrationRules.isAskCommand(command) || MigrationRules.isSubagentCommand(command)
    }
}
