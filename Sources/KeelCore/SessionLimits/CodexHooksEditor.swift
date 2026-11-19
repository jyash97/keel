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
                    if MigrationRules.isGuardCommand(command) || command.contains(KeelScripts.askName) { return true }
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
}
