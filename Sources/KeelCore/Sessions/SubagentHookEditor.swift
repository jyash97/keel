// SubagentHookEditor.swift
// Layer: KeelCore / Sessions / rules (pure dictionary transforms, no file access).
// Adds or removes Keel's subagent hook entries in a Claude Code settings.json dictionary or a Codex hooks.json
// dictionary (both keep hooks in the same shape: {"hooks": {"<Event>": [{"matcher": ..., "hooks": [entry]}]}}).
// The entries Keel writes, with `<bin>` = ~/Library/Application Support/Keel/bin:
//
//   Claude Code (settings.json), one group per event, each its own group so no hook of the person's is touched:
//     "SubagentStart": [{"hooks": [{"type": "command", "command": "\"<bin>/keel-subagent.sh\" claude SubagentStart", "timeout": 5}]}]
//     "SubagentStop":  [{"hooks": [{"type": "command", "command": "\"<bin>/keel-subagent.sh\" claude SubagentStop",  "timeout": 5}]}]
//     "PreToolUse":    [{"matcher": "*", "hooks": [{"type": "command", "command": "\"<bin>/keel-subagent.sh\" claude PreToolUse",  "timeout": 5}]}]
//     "PostToolUse":   [{"matcher": "*", "hooks": [{"type": "command", "command": "\"<bin>/keel-subagent.sh\" claude PostToolUse", "timeout": 5}]}]
//     "PostToolUseFailure": the same with "claude PostToolUseFailure" (a tool that failed sends this instead of
//                      PostToolUse; without it the failed tool would read as still running)
//   Codex (hooks.json): only SubagentStart and SubagentStop, with "statusMessage": "Keel" (Codex's tool events carry
//     no subagent, so Codex detection is the start, the stop and the subagent log's last change only).
//
// The tool entries run for every tool call of the session, but the script leaves at once (one `case` on the raw
// text) when the call is not a subagent's. Only entries whose command runs `keel-subagent` are ever touched; every
// other hook stays exactly as it was. The file reading, backups and the "created by Keel" rule are in
// ClaudeIntegration and CodexHooksFile.
import Foundation

public enum SubagentHookEditor {
    /// The events of Claude Code's settings.json.
    public static let claudeEvents = ["SubagentStart", "SubagentStop", "PreToolUse", "PostToolUse", "PostToolUseFailure"]
    /// The events of Codex's hooks.json.
    public static let codexEvents = ["SubagentStart", "SubagentStop"]
    /// The hook timeout in seconds. The script returns at once; a short limit means a stuck script can never hold the agent.
    public static let timeoutSeconds = 5
    /// Codex shows this beside a running hook.
    public static let codexStatusMessage = "Keel"

    /// The events an agent gets: Claude Code five, Codex two.
    public static func events(tool: String) -> [String] {
        tool == "codex" ? codexEvents : claudeEvents
    }

    /// `"<bin>/keel-subagent.sh" claude SubagentStart` (quoted: "Application Support" has a space).
    public static func command(binDir: String, tool: String, event: String) -> String {
        KeelScripts.quotedPath(binDir: binDir, name: KeelScripts.subagentName) + " \(tool) \(event)"
    }

    /// The matcher of the group: every tool for the three tool events, none for the others.
    static func matcher(forEvent event: String) -> String? {
        ["PreToolUse", "PostToolUse", "PostToolUseFailure"].contains(event) ? "*" : nil
    }

    /// True when the entry runs Keel's subagent script.
    static func isEntry(_ entry: [String: Any]) -> Bool {
        guard let command = entry["command"] as? String else { return false }
        return MigrationRules.isSubagentCommand(command)
    }

    /// A reason when `hooks` or one of the agent's events is not the shape Keel knows (so the file is left alone).
    /// Nil when adding the entries loses nothing; a missing key or a JSON null is fine.
    public static func unexpectedShape(_ doc: [String: Any], tool: String = "claude") -> String? {
        guard let hooks = doc["hooks"], !(hooks is NSNull) else { return nil }
        guard let table = hooks as? [String: Any] else { return "\"hooks\" is not an object" }
        for event in events(tool: tool) {
            guard let value = table[event], !(value is NSNull) else { continue }
            if (value as? [[String: Any]]) == nil { return "\"hooks\" > \"\(event)\" is not a list of objects" }
        }
        return nil
    }

    /// True when some entry of any event runs Keel's subagent script, whatever its path or timeout.
    public static func hasAny(_ doc: [String: Any]) -> Bool {
        guard let hooks = doc["hooks"] as? [String: Any] else { return false }
        for value in hooks.values {
            for group in (value as? [[String: Any]]) ?? [] {
                if ((group["hooks"] as? [[String: Any]]) ?? []).contains(where: isEntry) { return true }
            }
        }
        return false
    }

    /// True when every event of `tool` has the exact entry for `binDir` (with the current timeout and, for the tool
    /// events, the `*` matcher) and nothing else of Keel's subagent hooks is around: nothing to rewrite.
    public static func hasCurrent(_ doc: [String: Any], binDir: String, tool: String) -> Bool {
        guard let hooks = doc["hooks"] as? [String: Any] else { return false }
        var found = 0
        for (event, value) in hooks {
            for group in (value as? [[String: Any]]) ?? [] {
                for entry in (group["hooks"] as? [[String: Any]]) ?? [] where isEntry(entry) {
                    // Any entry of Keel's that is not exactly wanted makes the document not current.
                    guard events(tool: tool).contains(event),
                          (entry["command"] as? String) == command(binDir: binDir, tool: tool, event: event),
                          ClaudeSettingsEditor.timeoutSeconds(of: entry) == timeoutSeconds,
                          (group["matcher"] as? String) == matcher(forEvent: event) else { return false }
                    found += 1
                }
            }
        }
        return found == events(tool: tool).count
    }

    /// A copy of `doc` with Keel's entries added. Everything else stays. Safe to call twice: a current document comes
    /// back unchanged; an entry that points somewhere else (Keel moved), has an old timeout or is missing is
    /// replaced as a whole set, never doubled.
    public static func add(doc: [String: Any], binDir: String, tool: String) -> [String: Any] {
        if hasCurrent(doc, binDir: binDir, tool: tool) { return doc }
        var out = remove(doc: doc)
        var hooks = (out["hooks"] as? [String: Any]) ?? [:]
        for event in events(tool: tool) {
            var groups = (hooks[event] as? [[String: Any]]) ?? []
            var entry: [String: Any] = ["type": "command",
                                        "command": command(binDir: binDir, tool: tool, event: event),
                                        "timeout": timeoutSeconds]
            if tool == "codex" { entry["statusMessage"] = codexStatusMessage }
            var group: [String: Any] = ["hooks": [entry]]
            if let wanted = matcher(forEvent: event) { group["matcher"] = wanted }
            groups.append(group)
            hooks[event] = groups
        }
        out["hooks"] = hooks
        return out
    }

    /// A copy of `doc` without Keel's subagent entries. Other hooks, even in the same group, stay; an emptied `hooks`
    /// table is dropped. The same dictionary comes back when there is nothing of Keel's in it.
    public static func remove(doc: [String: Any]) -> [String: Any] {
        guard let hooks = doc["hooks"] as? [String: Any] else { return doc }
        let kept = ClaudeSettingsEditor.removingHooks(from: hooks, where: isEntry)
        if NSDictionary(dictionary: kept).isEqual(to: hooks) { return doc }
        var out = doc
        if kept.isEmpty {
            out.removeValue(forKey: "hooks")
        } else {
            out["hooks"] = kept
        }
        return out
    }
}
