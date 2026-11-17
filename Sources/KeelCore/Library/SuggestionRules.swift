// SuggestionRules.swift
// Layer: KeelCore / Library (pure rules).
// Short hints worked out from the inventory alone (no network, nothing is changed):
//   - a skill or MCP server that is in one Claude profile but not another
//   - an MCP server set up for one agent but not another
//   - the same skill with different content in two profiles or agents ("out of sync")
//   - CLAUDE.md and AGENTS.md in one repo that disagree and do not point at each other
//   - a skill without a description
// At most 8 are returned, the most useful first. They are text only: Keel never edits agent files.
import Foundation

public enum SuggestionRules {
    public static let maxSuggestions = 8
    /// How many "Instructions drift" hints are listed. With every known repo read there can be many
    /// repos; the rest are summed up in the last hint ("and 4 more repos").
    public static let maxDriftSuggestions = 3

    /// `claudeProfiles` are the labels of the Claude profiles that exist ("Default", "Work").
    public static func make(items: [LibraryItem], instructions: [InstructionGroup],
                            claudeProfiles: [String]) -> [LibrarySuggestion] {
        var all: [LibrarySuggestion] = []
        all.append(contentsOf: outOfSync(items))
        all.append(contentsOf: instructionDrift(instructions))
        all.append(contentsOf: missingAcrossProfiles(items, profiles: claudeProfiles))
        all.append(contentsOf: missingAcrossAgents(items))
        all.append(contentsOf: noDescription(items))
        let sorted = all.sorted { a, b in
            if a.priority != b.priority { return a.priority < b.priority }
            return a.text < b.text
        }
        return Array(sorted.prefix(maxSuggestions))
    }

    // MARK: - Rules

    /// The same skill name with different content in different profiles or agents.
    public static func outOfSync(_ items: [LibraryItem]) -> [LibrarySuggestion] {
        let skills = items.filter { $0.kind == .skill && $0.source == "user" }
        let byName = Dictionary(grouping: skills, by: { $0.name })
        var result: [LibrarySuggestion] = []
        for name in byName.keys.sorted() {
            guard let group = byName[name] else { continue }
            if Set(group.map { $0.hash }).count < 2 { continue }
            let sameAgent = Set(group.map { $0.agent }).count == 1
            let places = unique(group.map { sameAgent ? $0.profile : "\($0.agent.displayName) · \($0.profile)" })
            result.append(LibrarySuggestion(id: "outofsync:" + name,
                                            text: "Out of sync: \(name) differs in \(joinList(places)).",
                                            priority: 0))
        }
        return result
    }

    /// Repos (or the global files) whose CLAUDE.md and AGENTS.md disagree and do not point at each other.
    /// At most `maxDriftSuggestions` are returned, so they do not crowd out the other hints; when
    /// there are more, the last one says how many repos it stands for.
    public static func instructionDrift(_ groups: [InstructionGroup]) -> [LibrarySuggestion] {
        var found: [InstructionGroup] = []
        for group in groups where InstructionRules.hasUnlinkedDifference(in: group.files) {
            found.append(group)
        }
        var result: [LibrarySuggestion] = []
        for (index, group) in found.prefix(maxDriftSuggestions).enumerated() {
            var text = "\(group.title) · Instructions drift: Claude reads CLAUDE.md, Codex reads AGENTS.md"
            let extra = found.count - maxDriftSuggestions
            if index == maxDriftSuggestions - 1 && extra > 0 {
                text += " (and \(extra) more \(extra == 1 ? "repo" : "repos"))"
            }
            result.append(LibrarySuggestion(id: "drift:" + group.id, text: text, priority: 1))
        }
        return result
    }

    /// A skill or MCP server that exists in some Claude profiles but not in all of them.
    public static func missingAcrossProfiles(_ items: [LibraryItem], profiles: [String]) -> [LibrarySuggestion] {
        let labels = unique(profiles)
        if labels.count < 2 { return [] }
        var presence: [String: Set<String>] = [:]   // "skill\u{1F}pdf" -> profiles
        for item in items where item.agent == .claude && item.source == "user"
            && (item.kind == .skill || item.kind == .mcp) && labels.contains(item.profile) {
            presence[item.kind.rawValue + "\u{1F}" + item.name, default: []].insert(item.profile)
        }
        var result: [LibrarySuggestion] = []
        for key in presence.keys.sorted() {
            guard let present = presence[key] else { continue }
            let parts = key.components(separatedBy: "\u{1F}")
            guard parts.count == 2 else { continue }
            let here = labels.filter { present.contains($0) }
            let missing = labels.filter { !present.contains($0) }
            if here.isEmpty || missing.isEmpty { continue }
            let subject = parts[0] == LibraryKind.mcp.rawValue ? "Connected tool \(parts[1])" : parts[1]
            result.append(LibrarySuggestion(
                id: "profiles:" + key,
                text: "\(subject) is in \(joinList(here)), not in \(joinList(missing)).",
                priority: 2))
        }
        return result
    }

    /// A connected tool (MCP server) that one agent has and another (that has any) does not.
    public static func missingAcrossAgents(_ items: [LibraryItem]) -> [LibrarySuggestion] {
        let servers = items.filter { $0.kind == .mcp && $0.source == "user" }
        let agentsWithServers = Set(servers.map { $0.agent })
        if agentsWithServers.count < 2 { return [] }
        var presence: [String: Set<LibraryAgent>] = [:]
        for item in servers { presence[item.name, default: []].insert(item.agent) }
        let ordered = LibraryAgent.allCases.filter { agentsWithServers.contains($0) }
        var result: [LibrarySuggestion] = []
        for name in presence.keys.sorted() {
            guard let present = presence[name] else { continue }
            let here = ordered.filter { present.contains($0) }.map { $0.displayName }
            let missing = ordered.filter { !present.contains($0) }.map { $0.displayName }
            if here.isEmpty || missing.isEmpty { continue }
            result.append(LibrarySuggestion(
                id: "agents:" + name,
                text: "Connected tool \(name) is set up for \(joinList(here)), not for \(joinList(missing)).",
                priority: 3))
        }
        return result
    }

    /// Skills of the user (not those that come with a plugin) that have no description.
    public static func noDescription(_ items: [LibraryItem]) -> [LibrarySuggestion] {
        let bare = items.filter { item in
            item.kind == .skill && !item.source.hasPrefix("plugin:")
                && (item.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        let names = unique(bare.map { $0.name }).sorted()
        if names.isEmpty { return [] }
        if names.count == 1 {
            return [LibrarySuggestion(id: "nodescription",
                                      text: "\(names[0]) has no description. It may never be picked: add a description.",
                                      priority: 4)]
        }
        let shown = names.prefix(3).joined(separator: ", ")
        let extra = names.count > 3 ? " and \(names.count - 3) more" : ""
        return [LibrarySuggestion(id: "nodescription",
                                  text: "\(names.count) skills have no description (\(shown)\(extra)). They may never be picked: add a description.",
                                  priority: 4)]
    }

    // MARK: - Text helpers

    /// "A", "A and B", "A, B and C".
    public static func joinList(_ names: [String]) -> String {
        switch names.count {
        case 0: return ""
        case 1: return names[0]
        case 2: return names[0] + " and " + names[1]
        default: return names.dropLast().joined(separator: ", ") + " and " + (names.last ?? "")
        }
    }

    /// The same values without duplicates, in first-seen order.
    private static func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for value in values where !seen.contains(value) {
            seen.insert(value)
            out.append(value)
        }
        return out
    }
}
