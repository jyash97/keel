// InstructionRules.swift
// Layer: KeelCore / Library (pure rules).
// "Who reads what": CLAUDE.md is read by Claude Code, AGENTS.md by Codex and by tools such as
// Cursor and opencode, GEMINI.md by Gemini CLI. When two of them sit side by side they can drift
// apart. These rules decide whether the files of one place (the global files, or one repo) are
// "in sync", "different" or whether "only one exists". They compare descriptions of the files
// (hash, imports, symlink), not the text itself.
import Foundation

public enum InstructionRules {

    // MARK: - Who reads a file

    /// The order tools are listed in a "Read by" line.
    private static let readerOrder = ["Claude Code", "Codex", "Gemini CLI", "Cursor", "opencode"]

    /// Tools that read a file with this name ("CLAUDE.md", ".claude/CLAUDE.md", "AGENTS.md", ...).
    /// A GLOBAL AGENTS.md (the one in the Codex home) is read by Codex only: Cursor and opencode read
    /// the AGENTS.md of a project, not that one. Pass `isGlobal: true` for the global files.
    public static func readers(forFileName name: String, isGlobal: Bool = false) -> [String] {
        let base = (name.split(separator: "/").last.map(String.init) ?? name).lowercased()
        switch base {
        case "claude.md": return ["Claude Code"]
        case "agents.md": return isGlobal ? ["Codex"] : ["Codex", "Cursor", "opencode"]
        case "gemini.md": return ["Gemini CLI"]
        default: return []
        }
    }

    /// The tools that read any of these files, in a steady order.
    public static func readers(forFiles files: [InstructionFile], isGlobal: Bool = false) -> [String] {
        var found = Set<String>()
        for file in files {
            for reader in readers(forFileName: file.name, isGlobal: isGlobal) { found.insert(reader) }
        }
        return readerOrder.filter { found.contains($0) }
    }

    // MARK: - Imports and links

    /// Lower-case names of the .md files a text imports (`@AGENTS.md`, `@./docs/rules.md`) or
    /// links to (`[rules](AGENTS.md)`). Sorted, no duplicates.
    public static func references(in text: String) -> [String] {
        var found = Set<String>()
        let patterns = ["(?:^|[^A-Za-z0-9_])@([A-Za-z0-9_./~-]+\\.md)\\b",
                        "\\]\\(([^)\\s]+\\.md)(?:#[^)]*)?\\)"]
        let range = NSRange(location: 0, length: text.utf16.count)
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern,
                                                       options: [.caseInsensitive, .anchorsMatchLines]) else { continue }
            for match in regex.matches(in: text, options: [], range: range) {
                guard match.numberOfRanges > 1, let r = Range(match.range(at: 1), in: text) else { continue }
                let path = String(text[r])
                let base = path.split(separator: "/").last.map(String.init) ?? path
                found.insert(base.lowercased())
            }
        }
        return found.sorted()
    }

    /// True when `a` imports or links `b`, or is a symlink that points at a file named like `b`.
    public static func linked(_ a: InstructionFile, _ b: InstructionFile) -> Bool {
        let target = b.baseNameLower
        if a.references.contains(target) { return true }
        if a.isSymlink, let link = a.linkTarget {
            let last = (link.split(separator: "/").last.map(String.init) ?? link).lowercased()
            if last == target { return true }
        }
        return false
    }

    private static func related(_ a: InstructionFile, _ b: InstructionFile) -> Bool {
        if !a.contentHash.isEmpty && a.contentHash == b.contentHash { return true }
        return linked(a, b) || linked(b, a)
    }

    // MARK: - Drift

    /// In sync: every tool's files are connected to the others by "same content", "imports" or
    /// "symlink". Different: some tool's files are not. Only one: fewer than two tools have a file
    /// here. Judged per tool, not per file: a CLAUDE.md that imports AGENTS.md next to a
    /// .claude/CLAUDE.md is still in sync, because only Claude's files differ from each other.
    public static func drift(of files: [InstructionFile]) -> InstructionDrift {
        var agents: [LibraryAgent] = []
        for file in files where !agents.contains(file.agent) { agents.append(file.agent) }
        if agents.count < 2 { return .onlyOne }

        var parent = Array(0..<agents.count)
        func find(_ x: Int) -> Int {
            var root = x
            while parent[root] != root { root = parent[root] }
            return root
        }
        for a in 0..<files.count {
            for b in (a + 1)..<files.count where files[a].agent != files[b].agent && related(files[a], files[b]) {
                guard let ia = agents.firstIndex(of: files[a].agent),
                      let ib = agents.firstIndex(of: files[b].agent) else { continue }
                let ra = find(ia)
                let rb = find(ib)
                if ra != rb { parent[ra] = rb }
            }
        }
        let firstRoot = find(0)
        for index in 1..<agents.count where find(index) != firstRoot {
            return .different
        }
        return .inSync
    }

    /// True when the place has a CLAUDE.md and an AGENTS.md that differ, and neither imports,
    /// links or is a symlink to the other. This is the "Instructions drift" suggestion.
    public static func hasUnlinkedDifference(in files: [InstructionFile]) -> Bool {
        let claudeFiles = files.filter { $0.agent == .claude }
        let agentsFiles = files.filter { $0.baseNameLower == "agents.md" }
        if claudeFiles.isEmpty || agentsFiles.isEmpty { return false }
        for c in claudeFiles {
            for a in agentsFiles where related(c, a) { return false }
        }
        return true
    }

    /// "in sync", "different" or "only CLAUDE.md".
    public static func driftWord(_ drift: InstructionDrift, files: [InstructionFile]) -> String {
        switch drift {
        case .inSync: return "in sync"
        case .different: return "different"
        case .onlyOne:
            let names = files.map { $0.name }
            return names.isEmpty ? "only one file" : "only " + names.joined(separator: " + ")
        }
    }

    /// Builds a group with its drift and readers worked out.
    public static func makeGroup(id: String, title: String, isGlobal: Bool, files: [InstructionFile]) -> InstructionGroup {
        InstructionGroup(id: id, title: title, isGlobal: isGlobal, files: files,
                         drift: drift(of: files), readers: readers(forFiles: files, isGlobal: isGlobal))
    }
}
