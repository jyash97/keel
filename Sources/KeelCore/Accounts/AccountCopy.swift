// AccountCopy.swift
// Layer: KeelCore / Accounts (models and pure rules). No files, no processes, no clock.
// "Add account" can copy a few things from the current account into the new one, once:
// slash commands and subagents, the global instructions (CLAUDE.md, AGENTS.md) and, only when
// asked, settings.json. (Skills are no longer offered: they are shared as Global skills, linked into
// the new account; see GlobalSkills*.swift. The skills row stays in the engine, hidden by `isOffered`.)
// This file decides WHAT may be copied and WHERE; AccountCopier.swift does the
// file work. Rules that never bend:
//   - sign-ins (.credentials.json, .claude.json, auth.json), history (projects, sessions,
//     history.jsonl, Codex *.sqlite files) and MCP servers (inside .claude.json and config.toml) are
//     never copied, at any depth;
//   - a source must sit inside the source account's folders and a destination inside the new
//     account's folders (nothing else is read or written);
//   - an item whose destination already exists is skipped: nothing is overwritten or merged;
//   - a link is never copied as a link: `linkDecision` says whether what it points at is followed, left
//     out or refused, so the new account never shares a file with the old one;
//   - settings.json is copied without keys and without Keel's own hooks (`settingsForCopy`);
//   - it is a one-time copy: later changes in either account are not synced.
//
// For a React/TypeScript reader: `AccountCopyPlan.make` is a pure function from (folders, checked
// boxes, "does this path exist") to a list of (from, to) pairs, like a build plan before the build runs.
import Foundation

// MARK: - Models

/// One checkbox of the "Copy from <account>" section.
public enum AccountCopyRow: String, CaseIterable, Equatable {
    /// `<claudeDir>/skills/` and `<codexHome>/skills/`.
    case skills
    /// `<claudeDir>/commands/`, `<claudeDir>/agents/` and `<codexHome>/prompts/`.
    case commandsAndAgents
    /// `<claudeDir>/CLAUDE.md` and `<codexHome>/AGENTS.md`.
    case instructions
    /// `<claudeDir>/settings.json` only.
    case settings

    /// The rows that start checked. Settings starts off: it can hold keys and hooks.
    public var isOnByDefault: Bool {
        switch self {
        case .skills, .commandsAndAgents, .instructions: return true
        case .settings: return false
        }
    }

    /// False for the rows Add account no longer offers. Skills are shared through Global skills instead
    /// (links into the new account, see GlobalSkillsService), so the card has no Skills row. The engine
    /// below still knows the row, so nothing that already asks for it breaks.
    public var isOffered: Bool {
        switch self {
        case .skills: return false
        case .commandsAndAgents, .instructions, .settings: return true
        }
    }

    /// The row's name as the card shows it (plural, so "Skills are 340 MB" reads right).
    public var title: String {
        switch self {
        case .skills: return "Skills"
        case .commandsAndAgents: return "Slash commands and subagents"
        case .instructions: return "Global instructions"
        case .settings: return "Settings"
        }
    }
}

/// What one copied item is, for the sentence after the copy.
public enum AccountCopyKind: String, Equatable {
    case skills
    case commands
    case agents
    case prompts
    case instructions
    case settings
}

public enum AccountCopyTool: String, Equatable {
    case claude
    case codex
}

/// The two folders of one account. `codexHome` is nil when the account has no Codex folder.
public struct AccountCopyFolders: Equatable {
    public var claudeDir: String
    public var codexHome: String?

    public init(claudeDir: String, codexHome: String?) {
        self.claudeDir = claudeDir
        self.codexHome = codexHome
    }
}

/// One thing to copy: a whole folder (skills) or one file (CLAUDE.md), from one place to one place.
public struct AccountCopyItem: Equatable {
    public var row: AccountCopyRow
    public var kind: AccountCopyKind
    public var tool: AccountCopyTool
    public var from: String
    public var to: String
    /// The name inside the account folder: "skills", "CLAUDE.md".
    public var name: String

    public init(row: AccountCopyRow, kind: AccountCopyKind, tool: AccountCopyTool, from: String, to: String,
                name: String) {
        self.row = row
        self.kind = kind
        self.tool = tool
        self.from = from
        self.to = to
        self.name = name
    }
}

/// What to do with a link found while copying (see `AccountCopyPlan.linkDecision`).
public enum AccountLinkDecision: Equatable {
    /// Copy what the link points at, as real files and folders.
    case follow
    /// Do not copy it: it points at a never-copied name (a sign-in, history or MCP file).
    case leaveOut
    /// Do not copy it and report it: it is broken, or points at an account folder, a folder holding one or the new account.
    case refuse
}

// MARK: - The plan

public struct AccountCopyPlan: Equatable {
    /// What will be copied, in a fixed order (rows, then Claude before Codex).
    public var items: [AccountCopyItem]
    /// Items left out because the destination already exists (never overwritten, never merged).
    public var skippedExisting: [AccountCopyItem]
    /// Short reasons for anything refused (a folder that is not an absolute plain path, the same
    /// folder on both sides, one folder inside the other).
    public var refused: [String]
    /// The folders the plan was made from (nil for a plan built by hand). The copier uses them to decide about links.
    public var source: AccountCopyFolders?
    public var destination: AccountCopyFolders?

    public init(items: [AccountCopyItem], skippedExisting: [AccountCopyItem], refused: [String],
                source: AccountCopyFolders? = nil, destination: AccountCopyFolders? = nil) {
        self.items = items
        self.skippedExisting = skippedExisting
        self.refused = refused
        self.source = source
        self.destination = destination
    }

    /// Total size above which Keel asks "copy anyway?" first: 200 MB.
    public static let sizeCapBytes: UInt64 = 200 * 1024 * 1024

    // MARK: Never copied

    /// Names that are never copied, in lower case: sign-ins, history and the files that hold MCP servers.
    private static let neverCopiedNames: Set<String> = [
        ".credentials.json", ".claude.json", "auth.json",
        "projects", "sessions", "history.jsonl",
        "config.toml"
    ]

    /// True for one file or folder name that must never be copied: the names above (any letter case)
    /// and Codex's SQLite files (`*.sqlite`, `*.sqlite3` and their `-wal` / `-shm` companions).
    public static func isNeverCopied(_ name: String) -> Bool {
        let lower = name.lowercased()
        if neverCopiedNames.contains(lower) { return true }
        return lower.hasSuffix(".sqlite") || lower.hasSuffix(".sqlite3")
            || lower.hasSuffix(".sqlite-wal") || lower.hasSuffix(".sqlite-shm")
    }

    /// True when any part of a path is a name that is never copied ("skills/x/auth.json").
    public static func containsNeverCopied(path: String) -> Bool {
        path.split(separator: "/").contains { isNeverCopied(String($0)) }
    }

    // MARK: Links

    /// What to do with a link whose real target is `target` (nil when the link is broken or loops).
    /// Every path is a real path (no links left in it) and the roots are the real account folders.
    /// The checks run in this order:
    ///  1. no target: refuse;
    ///  2. the target's last name is never copied (a link to `auth.json`, `projects`, `x.sqlite`): leave out;
    ///  3. the target is `/`, a root, or a folder holding a root (an account folder, `~`): refuse;
    ///  4. the target is inside a destination root (the new account): refuse;
    ///  5. the target is inside a source root and the part after that root holds a never-copied name: leave out;
    ///  6. otherwise follow.
    /// Never-copied names are checked on the last name and on the part after a source root only, not on
    /// every part of the absolute path: `~/projects/dotfiles/skills` is a fine place for skills to live.
    /// `otherRoots` are the folders of any other account on this Mac (`~/.claude-client`, `~/.codex-x`):
    /// a link to, into or above one of them is refused, so no third account's files are copied.
    public static func linkDecision(target: String?, sourceRoots: [String],
                                    destinationRoots: [String],
                                    otherRoots: [String] = []) -> AccountLinkDecision {
        guard let target = target else { return .refuse }
        let lastName = (target as NSString).lastPathComponent
        if isNeverCopied(lastName) { return .leaveOut }
        if target == "/" { return .refuse }
        for root in sourceRoots + destinationRoots {
            if target == root || isInside(root, folder: target) { return .refuse }
        }
        for root in otherRoots {
            if target == root || isInside(root, folder: target) || isInside(target, folder: root) { return .refuse }
        }
        for root in destinationRoots where isInside(target, folder: root) { return .refuse }
        for root in sourceRoots where isInside(target, folder: root) {
            let relative = String(target.dropFirst(root.count + 1))
            if containsNeverCopied(path: relative) { return .leaveOut }
        }
        return .follow
    }

    // MARK: Making the plan

    private struct Spec {
        var row: AccountCopyRow
        var kind: AccountCopyKind
        var tool: AccountCopyTool
        var name: String
    }

    private static let specs: [Spec] = [
        Spec(row: .skills, kind: .skills, tool: .claude, name: "skills"),
        Spec(row: .skills, kind: .skills, tool: .codex, name: "skills"),
        Spec(row: .commandsAndAgents, kind: .commands, tool: .claude, name: "commands"),
        Spec(row: .commandsAndAgents, kind: .agents, tool: .claude, name: "agents"),
        Spec(row: .commandsAndAgents, kind: .prompts, tool: .codex, name: "prompts"),
        Spec(row: .instructions, kind: .instructions, tool: .claude, name: "CLAUDE.md"),
        Spec(row: .instructions, kind: .instructions, tool: .codex, name: "AGENTS.md"),
        Spec(row: .settings, kind: .settings, tool: .claude, name: "settings.json")
    ]

    /// An absolute path with no "." or ".." part and not the root.
    static func isPlainFolder(_ path: String) -> Bool {
        guard path.hasPrefix("/"), path != "/" else { return false }
        let parts = path.split(separator: "/")
        return !parts.contains("..") && !parts.contains(".")
    }

    /// True when `path` is below `folder` (not the folder itself) and has no ".." part.
    static func isInside(_ path: String, folder: String) -> Bool {
        guard path.hasPrefix(folder + "/") else { return false }
        let rest = path.dropFirst(folder.count + 1)
        return !rest.isEmpty && !rest.split(separator: "/").contains("..")
    }

    /// The items to copy for the chosen rows.
    /// - exists: asks whether a path exists (a closure, so this stays free of the disk).
    /// A source that does not exist is left out without a word. An item whose destination exists is
    /// listed in `skippedExisting`. A folder pair that is not safe is refused.
    public static func make(source: AccountCopyFolders, destination: AccountCopyFolders,
                            rows: Set<AccountCopyRow>, exists: (String) -> Bool) -> AccountCopyPlan {
        var items: [AccountCopyItem] = []
        var skipped: [AccountCopyItem] = []
        var refused: [String] = []
        for spec in specs where rows.contains(spec.row) {
            var sourceBase: String? = nil
            var destinationBase: String? = nil
            switch spec.tool {
            case .claude:
                sourceBase = ProfileDiscovery.normalize(source.claudeDir)
                destinationBase = ProfileDiscovery.normalize(destination.claudeDir)
            case .codex:
                if let home = source.codexHome { sourceBase = ProfileDiscovery.normalize(home) }
                if let home = destination.codexHome { destinationBase = ProfileDiscovery.normalize(home) }
            }
            guard let from = sourceBase, let to = destinationBase else { continue }
            guard isPlainFolder(from), isPlainFolder(to) else {
                refused.append("\(spec.name): the account folders must be plain absolute paths")
                continue
            }
            if from == to || isInside(from, folder: to) || isInside(to, folder: from) {
                refused.append("\(spec.name): the two account folders overlap")
                continue
            }
            let fromPath = from + "/" + spec.name
            let toPath = to + "/" + spec.name
            guard isInside(fromPath, folder: from), isInside(toPath, folder: to),
                  !containsNeverCopied(path: spec.name) else {
                refused.append("\(spec.name): never copied")
                continue
            }
            if !exists(fromPath) { continue }
            let item = AccountCopyItem(row: spec.row, kind: spec.kind, tool: spec.tool,
                                       from: fromPath, to: toPath, name: spec.name)
            if exists(toPath) {
                skipped.append(item)
            } else {
                items.append(item)
            }
        }
        return AccountCopyPlan(items: items, skippedExisting: skipped, refused: refused,
                               source: source, destination: destination)
    }

    // MARK: Names

    /// How an item is named in a sentence: "Claude skills", "Codex skills"; CLAUDE.md, AGENTS.md and
    /// settings.json already say which tool they belong to.
    public static func displayName(_ item: AccountCopyItem) -> String {
        switch item.kind {
        case .instructions, .settings: return item.name
        case .skills, .commands, .agents, .prompts:
            switch item.tool {
            case .claude: return "Claude " + item.name
            case .codex: return "Codex " + item.name
            }
        }
    }

    // MARK: settings.json

    /// Top-level settings.json keys that hold, or point at, a secret or a sign-in.
    private static let secretTopLevelKeys = ["apiKeyHelper", "awsAuthRefresh", "awsCredentialExport",
                                             "otelHeadersHelper", "mcpServers"]

    /// A name in the `env` object that contains one of these words (any letter case) is key-like.
    /// "AUTH" is not here on purpose: ANTHROPIC_AUTH_TOKEN is caught by TOKEN, and AUTH alone would
    /// catch harmless flags. ANTHROPIC_MODEL and ANTHROPIC_BASE_URL are kept.
    private static let secretEnvWords = ["KEY", "TOKEN", "SECRET", "PASSWORD", "CREDENTIAL", "HEADERS"]

    /// The names (never the values) of the entries in a settings.json that are left out of a copy:
    /// first the top-level keys present from the fixed list, then "env.NAME" for each key-like name in
    /// `env`, sorted. Values are never looked at.
    public static func secretKeyNames(in settings: [String: Any]) -> [String] {
        var names: [String] = []
        for key in secretTopLevelKeys where settings[key] != nil {
            names.append(key)
        }
        if let env = settings["env"] as? [String: Any] {
            for key in env.keys.sorted() {
                let upper = key.uppercased()
                if secretEnvWords.contains(where: { upper.contains($0) }) { names.append("env." + key) }
            }
        }
        return names
    }

    /// The settings.json a new account gets: Keel's own hooks and status line taken out (the user's own
    /// status line put back from `originalStatusLine`, through the same code Disconnect uses), then the
    /// key-like entries removed. `leftOut` lists their names, in the order of `secretKeyNames`.
    public static func settingsForCopy(_ settings: [String: Any], originalStatusLine: String?)
        -> (settings: [String: Any], leftOut: [String]) {
        var out = ClaudeSettingsEditor.disconnect(settings: settings, originalStatusLine: originalStatusLine)
        let names = secretKeyNames(in: out)
        for name in names {
            if name.hasPrefix("env.") {
                if var env = out["env"] as? [String: Any] {
                    env.removeValue(forKey: String(name.dropFirst(4)))
                    if env.isEmpty {
                        out.removeValue(forKey: "env")
                    } else {
                        out["env"] = env
                    }
                }
            } else {
                out.removeValue(forKey: name)
            }
        }
        return (settings: out, leftOut: names)
    }

    // MARK: Rows to show

    /// The rows that hold something, in the card's order. A row with a count of 0 (or none) is hidden,
    /// and so is a row the card no longer offers (`isOffered`: Skills).
    public static func visibleRows(counts: [AccountCopyRow: Int]) -> [AccountCopyRow] {
        AccountCopyRow.allCases.filter { $0.isOffered && (counts[$0] ?? 0) > 0 }
    }

    // MARK: The size cap

    /// True when the whole copy is bigger than the cap (exactly the cap is fine).
    public static func isOverCap(rowBytes: [AccountCopyRow: UInt64]) -> Bool {
        var total: UInt64 = 0
        for row in AccountCopyRow.allCases { total += rowBytes[row] ?? 0 }
        return total > sizeCapBytes
    }

    /// The question Keel asks before a big copy. nil when the copy is within the cap.
    /// - `incomplete` (the size count stopped early, so the real size is unknown): "This copy holds a very
    ///   large number of files; copy anyway?"
    /// - the biggest row alone is over the cap: "Skills are 340 MB; copy anyway?" (the first row when two are equal);
    /// - only the total is over the cap: "These items are 210 MB; copy anyway?".
    public static func oversizeQuestion(rowBytes: [AccountCopyRow: UInt64], incomplete: Bool = false) -> String? {
        if incomplete { return "This copy holds a very large number of files; copy anyway?" }
        guard isOverCap(rowBytes: rowBytes) else { return nil }
        var biggest = AccountCopyRow.skills
        var biggestBytes: UInt64 = 0
        var total: UInt64 = 0
        for row in AccountCopyRow.allCases {
            let bytes = rowBytes[row] ?? 0
            total += bytes
            if bytes > biggestBytes {
                biggest = row
                biggestBytes = bytes
            }
        }
        if biggestBytes > sizeCapBytes {
            return biggest.title + " are " + Fmt.bytes(biggestBytes) + "; copy anyway?"
        }
        return "These items are " + Fmt.bytes(total) + "; copy anyway?"
    }
}

// MARK: - The result

/// What happened to one item.
public struct AccountCopyItemResult: Equatable {
    public var item: AccountCopyItem
    /// Entries copied whole: the direct children of a folder item (a skill, a command file), 1 for a file item.
    public var entries: Int
    /// Names found inside that are never copied (a nested sign-in or history file) and were left out.
    public var leftOut: Int
    /// Paths (relative to the account folder, one per child that could not be copied whole) that failed.
    public var failed: [String]
    /// settings.json only: the names (never values) of the entries left out of the copy (keys and the like).
    public var keysLeftOut: [String]

    public init(item: AccountCopyItem, entries: Int, leftOut: Int, failed: [String],
                keysLeftOut: [String] = []) {
        self.item = item
        self.entries = entries
        self.leftOut = leftOut
        self.failed = failed
        self.keysLeftOut = keysLeftOut
    }
}

public struct AccountCopyResult: Equatable {
    public var items: [AccountCopyItemResult]
    /// Display names of items left alone because the destination already had them.
    public var skipped: [String]
    /// "name: reason" for anything the plan refused.
    public var refused: [String]

    public init(items: [AccountCopyItemResult], skipped: [String] = [], refused: [String] = []) {
        self.items = items
        self.skipped = skipped
        self.refused = refused
    }

    public var failedPaths: [String] { items.flatMap { $0.failed } }
    public var leftOutCount: Int { items.reduce(0) { $0 + $1.leftOut } }
    public var keysLeftOut: [String] { items.flatMap { $0.keysLeftOut } }
}

public enum AccountCopyReport {

    /// "Added "Personal". Copied 12 skills, 4 commands and CLAUDE.md." Failures are listed honestly:
    /// " 3 items couldn't be copied: a, b and c." Nothing copied says so.
    public static func sentence(label: String, result: AccountCopyResult) -> String {
        var text = "Added \"\(label)\"."
        var parts: [String] = []
        let kinds: [AccountCopyKind] = [.skills, .commands, .agents, .prompts]
        for kind in kinds {
            let matching = result.items.filter { $0.item.kind == kind }
            let count = matching.reduce(0) { (sum: Int, entry: AccountCopyItemResult) -> Int in sum + entry.entries }
            if count > 0 { parts.append(countWord(count, kind: kind)) }
        }
        for entry in result.items where entry.item.kind == .instructions || entry.item.kind == .settings {
            if entry.entries > 0 { parts.append(entry.item.name) }
        }
        if parts.isEmpty {
            text += " Nothing was copied."
        } else {
            text += " Copied " + join(parts) + "."
        }
        let failed = result.failedPaths
        if !failed.isEmpty {
            let noun = failed.count == 1 ? "item" : "items"
            let shown = Array(failed.prefix(3))
            var list = join(shown)
            if failed.count > shown.count {
                list = shown.joined(separator: ", ") + " and \(failed.count - shown.count) more"
            }
            text += " \(failed.count) \(noun) couldn't be copied: " + list + "."
        }
        if result.leftOutCount > 0 {
            let count = result.leftOutCount
            text += " Left out \(count) sign-in, history or MCP \(count == 1 ? "file" : "files") found inside."
        }
        let keys = result.keysLeftOut
        if !keys.isEmpty {
            text += " Left out of settings.json: " + join(keys) + "."
        }
        if !result.skipped.isEmpty {
            text += " Left alone because they are already there: " + join(result.skipped) + "."
        }
        if !result.refused.isEmpty {
            // "name: reason" strings, grouped by reason in the order the reasons first appear.
            var reasons: [String] = []
            var namesByReason: [String: [String]] = [:]
            for entry in result.refused {
                var name = entry
                var reason = "not allowed"
                if let range = entry.range(of: ": ") {
                    name = String(entry[entry.startIndex..<range.lowerBound])
                    reason = String(entry[range.upperBound...])
                }
                if namesByReason[reason] == nil { reasons.append(reason) }
                namesByReason[reason, default: []].append(name)
            }
            let groups = reasons.map { (reason: String) -> String in
                join(namesByReason[reason] ?? []) + " (" + reason + ")"
            }
            text += " Not copied: " + groups.joined(separator: "; ") + "."
        }
        return text
    }

    private static func countWord(_ count: Int, kind: AccountCopyKind) -> String {
        switch kind {
        case .skills: return "\(count) \(count == 1 ? "skill" : "skills")"
        case .commands: return "\(count) \(count == 1 ? "command" : "commands")"
        case .agents: return "\(count) \(count == 1 ? "subagent" : "subagents")"
        case .prompts: return "\(count) \(count == 1 ? "prompt" : "prompts")"
        case .instructions: return "\(count) instruction \(count == 1 ? "file" : "files")"
        case .settings: return "settings.json"
        }
    }

    /// "a", "a and b", "a, b and c".
    static func join(_ parts: [String]) -> String {
        if parts.count <= 1 { return parts.first ?? "" }
        if parts.count == 2 { return parts[0] + " and " + parts[1] }
        return parts.dropLast().joined(separator: ", ") + " and " + (parts.last ?? "")
    }
}
