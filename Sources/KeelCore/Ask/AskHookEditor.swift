// AskHookEditor.swift
// Layer: KeelCore / Ask / rules (pure dictionary transforms, no file access).
// Adds or removes Keel's `PermissionRequest` hook entry in a Claude Code settings.json dictionary or a Codex
// hooks.json dictionary (both keep hooks in the same shape: {"hooks": {"<Event>": [{"hooks": [entry]}]}}).
// The entries Keel writes, with `<bin>` = ~/Library/Application Support/Keel/bin:
//
//   Claude Code (settings.json)
//     "PermissionRequest": [{"hooks": [{"type": "command",
//         "command": "\"<bin>/keel-ask.sh\" claude PermissionRequest", "timeout": 150}]}]
//   Codex (hooks.json)
//     "PermissionRequest": [{"hooks": [{"type": "command",
//         "command": "\"<bin>/keel-ask.sh\" codex PermissionRequest", "timeout": 150, "statusMessage": "Keel"}]}]
//
// No matcher: the entry runs for every tool. The timeout (seconds) is the script's wait (120) plus 30, so the
// script always ends by itself before the agent would cut it off. Only entries whose command runs `keel-ask`
// are ever touched; every other hook stays exactly as it was. The file reading, backups and the "created by
// Keel" rule are in ClaudeIntegration and CodexHooksFile.
import Foundation

public enum AskHookEditor {
    /// The hook event both agents call "about to ask the person for permission".
    public static let event = "PermissionRequest"
    /// How long `keel-ask.sh` waits when it is not given a cap (its default is the same number).
    public static let waitSeconds = AskRules.defaultCapSeconds
    /// The hook timeout of the entry: the wait plus a margin. Both agents take it in seconds.
    public static let timeoutSeconds = waitSeconds + 30
    /// Codex shows this beside a running hook.
    public static let codexStatusMessage = "Keel"

    /// `"<bin>/keel-ask.sh" claude PermissionRequest` (quoted: "Application Support" has a space).
    /// - tool: "claude" or "codex".
    public static func command(binDir: String, tool: String) -> String {
        KeelScripts.quotedPath(binDir: binDir, name: KeelScripts.askName) + " \(tool) \(event)"
    }

    /// A reason when `hooks` or its `PermissionRequest` list is not the shape Keel knows (so the file is left
    /// alone). Nil when adding the entry loses nothing; a missing key or a JSON null is fine.
    public static func unexpectedShape(_ doc: [String: Any]) -> String? {
        guard let hooks = doc["hooks"], !(hooks is NSNull) else { return nil }
        guard let table = hooks as? [String: Any] else { return "\"hooks\" is not an object" }
        guard let value = table[event], !(value is NSNull) else { return nil }
        if (value as? [[String: Any]]) == nil { return "\"hooks\" > \"\(event)\" is not a list of objects" }
        return nil
    }

    /// True when the entry runs Keel's ask script.
    static func isAskEntry(_ entry: [String: Any]) -> Bool {
        guard let command = entry["command"] as? String else { return false }
        return MigrationRules.isAskCommand(command)
    }

    /// True when some entry of the event runs Keel's ask script, whatever its path or timeout.
    public static func hasAny(_ doc: [String: Any]) -> Bool {
        entries(doc).contains(where: isAskEntry)
    }

    /// True when the event has the exact entry for `binDir` and `tool`, with the current timeout: nothing to rewrite.
    public static func hasCurrent(_ doc: [String: Any], binDir: String, tool: String) -> Bool {
        let wanted = command(binDir: binDir, tool: tool)
        return entries(doc).contains { entry in
            (entry["command"] as? String) == wanted
                && ClaudeSettingsEditor.timeoutSeconds(of: entry) == timeoutSeconds
        }
    }

    /// A copy of `doc` with Keel's entry added. Everything else stays. Safe to call twice: a current entry changes
    /// nothing (the same dictionary comes back); an entry that points somewhere else (Keel moved) or has an old timeout
    /// is replaced, not doubled.
    public static func add(doc: [String: Any], binDir: String, tool: String) -> [String: Any] {
        if hasCurrent(doc, binDir: binDir, tool: tool) { return doc }
        var out = remove(doc: doc)
        var hooks = (out["hooks"] as? [String: Any]) ?? [:]
        var groups = (hooks[event] as? [[String: Any]]) ?? []
        var entry: [String: Any] = ["type": "command",
                                    "command": command(binDir: binDir, tool: tool),
                                    "timeout": timeoutSeconds]
        if tool == "codex" { entry["statusMessage"] = codexStatusMessage }
        groups.append(["hooks": [entry]])
        hooks[event] = groups
        out["hooks"] = hooks
        return out
    }

    /// A copy of `doc` without Keel's entry. Other hooks, even in the same group, stay; an emptied `hooks` table is
    /// dropped. The same dictionary comes back when there is nothing of Keel's in it.
    public static func remove(doc: [String: Any]) -> [String: Any] {
        guard let hooks = doc["hooks"] as? [String: Any] else { return doc }
        let kept = ClaudeSettingsEditor.removingHooks(from: hooks, where: isAskEntry)
        if NSDictionary(dictionary: kept).isEqual(to: hooks) { return doc }
        var out = doc
        if kept.isEmpty {
            out.removeValue(forKey: "hooks")
        } else {
            out["hooks"] = kept
        }
        return out
    }

    /// Every entry of the `PermissionRequest` event.
    private static func entries(_ doc: [String: Any]) -> [[String: Any]] {
        let groups = ((doc["hooks"] as? [String: Any])?[event] as? [[String: Any]]) ?? []
        return groups.flatMap { ($0["hooks"] as? [[String: Any]]) ?? [] }
    }
}
