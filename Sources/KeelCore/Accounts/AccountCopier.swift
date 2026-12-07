// AccountCopier.swift
// Layer: KeelCore / Accounts (service: reads and writes files). The disk side of AccountCopy.swift:
//   - `availability`: what the current account holds, for the checkboxes (a row with nothing is hidden);
//   - `sizes`: how many bytes a plan would copy, per row (for the 200 MB question);
//   - `run`: the copy itself, only after the new folders exist;
//   - `settingsKeyNames`: the names of the settings.json entries a copy would leave out.
//
// Call it off the main thread (it walks folders). What it does and never does:
//   - follows links: what a link points at is copied as real files, with the same never-copied filter, size
//     count and a loop guard; a link that is broken or points at the new account, an account folder or a
//     folder holding one is not followed (AccountCopyPlan.linkDecision decides). The output never holds a link;
//   - skips every name AccountCopyPlan.isNeverCopied says, at any depth (sign-ins, history, MCP files);
//   - never overwrites: a destination that exists is an error for that entry, and the plan has already
//     left such items out;
//   - copies `.git` folders inside skills as they are;
//   - reads only settings.json (to leave out keys and Keel's own hooks); every other file is copied
//     without being read.
import Foundation

/// The result of the size count: bytes per row, and whether the count stopped early (too many files or
/// too deep), in which case the real size is unknown and the caller treats it as over the cap.
public struct AccountCopySizes: Equatable {
    public var rowBytes: [AccountCopyRow: UInt64]
    public var incomplete: Bool

    public init(rowBytes: [AccountCopyRow: UInt64], incomplete: Bool) {
        self.rowBytes = rowBytes
        self.incomplete = incomplete
    }
}

public struct AccountCopier {
    private let paths: Paths
    private let maxVisited: Int

    /// - paths: the home folder (its other `~/.claude*` / `~/.codex*` folders are never followed into) and where
    ///   Keel keeps the saved original status lines (read when copying settings.json).
    /// - maxVisited: stop sizing after this many entries; the answer is then "incomplete".
    public init(paths: Paths = .standard, maxVisited: Int = 200_000) {
        self.paths = paths
        self.maxVisited = maxVisited
    }

    /// Deepest folder level the walks go to (a backstop next to the loop guard).
    private static let maxDepth = 24
    /// The biggest settings.json Keel reads (1 MB). A real one is a few kilobytes.
    private static let maxSettingsBytes: UInt64 = 1_048_576

    // MARK: - What is there

    /// Per row, how many things the source holds: commands are counted by their direct
    /// entries (hidden names such as .DS_Store and never-copied names left out), instructions and
    /// settings by the number of files. A row that is 0 is hidden by the card. Skills are not counted:
    /// Add account does not offer them any more (they are shared as Global skills).
    public func availability(source: AccountCopyFolders) -> [AccountCopyRow: Int] {
        let claude = ProfileDiscovery.normalize(source.claudeDir)
        var codex: String? = nil
        if let home = source.codexHome { codex = ProfileDiscovery.normalize(home) }
        var counts: [AccountCopyRow: Int] = [:]
        var commands = entryCount(claude + "/commands") + entryCount(claude + "/agents")
        if let home = codex {
            commands += entryCount(home + "/prompts")
        }
        counts[.commandsAndAgents] = commands
        var instructions = 0
        if fileExists(claude + "/CLAUDE.md") { instructions += 1 }
        if let home = codex, fileExists(home + "/AGENTS.md") { instructions += 1 }
        counts[.instructions] = instructions
        counts[.settings] = fileExists(claude + "/settings.json") ? 1 : 0
        return counts
    }

    private func fileExists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: path)
    }

    /// The number of direct entries of a folder, without hidden names and never-copied names.
    func entryCount(_ path: String) -> Int {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []
        return names.filter { !$0.hasPrefix(".") && !AccountCopyPlan.isNeverCopied($0) }.count
    }

    // MARK: - Links

    /// The real path of a file or folder (every link resolved), or nil when it does not exist, is a
    /// broken link or loops.
    private static func realPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// The account folders as real paths. With no folders (a plan made by hand) the real parents of the
    /// items stand in.
    private func roots(_ folders: AccountCopyFolders?, fallback: [String]) -> [String] {
        var candidates: [String] = fallback
        if let folders = folders {
            candidates = [folders.claudeDir]
            if let codex = folders.codexHome { candidates.append(codex) }
        }
        var result: [String] = []
        for path in candidates {
            if let real = AccountCopier.realPath(ProfileDiscovery.normalize(path)), !result.contains(real) {
                result.append(real)
            }
        }
        return result
    }

    /// The real source and destination folders of a plan, worked out once per walk.
    private struct WalkContext {
        var sourceRoots: [String]
        var destinationRoots: [String]
        /// Every other `~/.claude*` / `~/.codex*` folder (real paths): links into them are refused.
        var otherRoots: [String] = []
    }

    private func walkContext(for plan: AccountCopyPlan) -> WalkContext {
        let fromParents = plan.items.map { ($0.from as NSString).deletingLastPathComponent }
        let toParents = plan.items.map { ($0.to as NSString).deletingLastPathComponent }
        let sources = roots(plan.source, fallback: fromParents)
        let destinations = roots(plan.destination, fallback: toParents)
        return WalkContext(sourceRoots: sources, destinationRoots: destinations,
                           otherRoots: otherAccountRoots(excluding: sources + destinations))
    }

    /// The hidden account-like folders directly in the home folder (names only are listed), as real
    /// paths, minus the two accounts being copied between.
    private func otherAccountRoots(excluding known: [String]) -> [String] {
        let home = paths.home
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: home) else { return [] }
        var result: [String] = []
        for name in names where name.hasPrefix(".claude") || name.hasPrefix(".codex") {
            guard let real = AccountCopier.realPath(home + "/" + name) else { continue }
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: real, isDirectory: &isDir), isDir.boolValue,
                  !known.contains(real), !result.contains(real) else { continue }
            result.append(real)
        }
        return result
    }

    /// What the walks record while they go: names left out, and paths (with a reason when there is one)
    /// that could not be copied.
    private struct TreeState {
        var leftOut = 0
        var failed: [String] = []
    }

    /// One entry after its link, if it is one, has been decided about.
    private enum Step {
        /// A real file or folder to read (`path` is the link's real target when a link was followed).
        case entry(path: String, attrs: [FileAttributeKey: Any])
        /// A link to a never-copied name: counted in `state.leftOut`.
        case leftOut
        /// Nothing to copy: the reason is in `state.failed`.
        case failed
    }

    /// Looks at one entry. A link is decided with `AccountCopyPlan.linkDecision`; `label` is the name
    /// that goes into `state.failed` when the link is refused.
    private func step(_ path: String, label: String, context: WalkContext, state: inout TreeState) -> Step {
        let fm = FileManager.default
        guard let attrs = try? fm.attributesOfItem(atPath: path) else {
            state.failed.append(label)
            return .failed
        }
        let type = attrs[.type] as? FileAttributeType
        if type != FileAttributeType.typeSymbolicLink { return .entry(path: path, attrs: attrs) }
        let target = AccountCopier.realPath(path)
        let decision = AccountCopyPlan.linkDecision(target: target, sourceRoots: context.sourceRoots,
                                                    destinationRoots: context.destinationRoots,
                                                    otherRoots: context.otherRoots)
        switch decision {
        case .leaveOut:
            state.leftOut += 1
            return .leftOut
        case .refuse:
            state.failed.append(label + (target == nil ? " (broken link)" : " (link not followed)"))
            return .failed
        case .follow:
            guard let real = target, let realAttrs = try? fm.attributesOfItem(atPath: real) else {
                state.failed.append(label + " (broken link)")
                return .failed
            }
            return .entry(path: real, attrs: realAttrs)
        }
    }

    // MARK: - How big

    private struct SizeCount {
        var visited = 0
        var incomplete = false
    }

    /// The bytes each row of the plan would copy: real file sizes, links followed with the same
    /// decisions as the copy, never-copied names not counted. `incomplete` is true when the count hit
    /// the entry limit or the depth limit, so the real size is unknown.
    public func sizes(plan: AccountCopyPlan) -> AccountCopySizes {
        let walk = walkContext(for: plan)
        var result: [AccountCopyRow: UInt64] = [:]
        var count = SizeCount()
        for item in plan.items {
            let bytes = size(of: item.from, depth: 0, ancestors: [], context: walk, count: &count)
            result[item.row] = (result[item.row] ?? 0) + bytes
        }
        return AccountCopySizes(rowBytes: result, incomplete: count.incomplete)
    }

    private func size(of path: String, depth: Int, ancestors: Set<String>, context: WalkContext,
                      count: inout SizeCount) -> UInt64 {
        count.visited += 1
        if count.visited > maxVisited || depth > AccountCopier.maxDepth {
            count.incomplete = true
            return 0
        }
        var scratch = TreeState()
        switch step(path, label: path, context: context, state: &scratch) {
        case .leftOut, .failed:
            return 0
        case .entry(let real, let attrs):
            let type = attrs[.type] as? FileAttributeType
            if type == FileAttributeType.typeDirectory {
                let realFolder = AccountCopier.realPath(real) ?? real
                if ancestors.contains(realFolder) { return 0 }
                let inner = ancestors.union([realFolder])
                var total: UInt64 = 0
                let names = (try? FileManager.default.contentsOfDirectory(atPath: real)) ?? []
                for name in names where !AccountCopyPlan.isNeverCopied(name) {
                    total += size(of: real + "/" + name, depth: depth + 1, ancestors: inner, context: context,
                                  count: &count)
                }
                return total
            }
            if type == FileAttributeType.typeRegular {
                return (attrs[.size] as? NSNumber)?.uint64Value ?? 0
            }
            return 0
        }
    }

    // MARK: - Copying

    /// Copies every item of the plan, once. Call it after the destination folders exist. An item that
    /// cannot be copied does not stop the others; what failed is listed in the result, and so is what
    /// the plan skipped or refused.
    public func run(plan: AccountCopyPlan) -> AccountCopyResult {
        let walk = walkContext(for: plan)
        var results: [AccountCopyItemResult] = []
        for item in plan.items {
            results.append(copy(item, context: walk))
        }
        return AccountCopyResult(items: results,
                                 skipped: plan.skippedExisting.map(AccountCopyPlan.displayName),
                                 refused: plan.refused)
    }

    private enum Outcome {
        case copied
        case leftOut
        case failed
    }

    private func copy(_ item: AccountCopyItem, context: WalkContext) -> AccountCopyItemResult {
        if item.kind == .settings { return copySettings(item, context: context) }
        let fm = FileManager.default
        let display = AccountCopyPlan.displayName(item)
        var top = TreeState()
        switch step(item.from, label: display, context: context, state: &top) {
        case .leftOut:
            return AccountCopyItemResult(item: item, entries: 0, leftOut: top.leftOut, failed: top.failed)
        case .failed:
            return AccountCopyItemResult(item: item, entries: 0, leftOut: top.leftOut, failed: top.failed)
        case .entry(let path, let attrs):
            let type = attrs[.type] as? FileAttributeType
            if type == FileAttributeType.typeRegular {
                do {
                    try fm.copyItem(atPath: path, toPath: item.to)
                    return AccountCopyItemResult(item: item, entries: 1, leftOut: 0, failed: [])
                } catch {
                    return AccountCopyItemResult(item: item, entries: 0, leftOut: 0, failed: [display])
                }
            }
            if type != FileAttributeType.typeDirectory {
                return AccountCopyItemResult(item: item, entries: 0, leftOut: 0,
                                             failed: [display + " (not a regular file)"])
            }
            // A folder (or a link to one): make a real folder, then copy each direct child on its own,
            // so one bad child costs only itself.
            let real = AccountCopier.realPath(path) ?? path
            do {
                try fm.createDirectory(atPath: item.to, withIntermediateDirectories: false,
                                       attributes: [.posixPermissions: folderMode(attrs)])
            } catch {
                return AccountCopyItemResult(item: item, entries: 0, leftOut: 0, failed: [display])
            }
            var copied = 0
            var leftOut = 0
            var failed: [String] = []
            let names = ((try? fm.contentsOfDirectory(atPath: path)) ?? []).sorted()
            for name in names {
                if AccountCopyPlan.isNeverCopied(name) {
                    leftOut += 1
                    continue
                }
                var state = TreeState()
                let outcome = copyNode(from: path + "/" + name, to: item.to + "/" + name,
                                       label: display + "/" + name, depth: 1, ancestors: [real],
                                       context: context, state: &state)
                leftOut += state.leftOut
                failed.append(contentsOf: state.failed)
                // Hidden children (.DS_Store, .git at the top) are copied but are not counted as entries.
                if outcome == Outcome.copied && !name.hasPrefix(".") { copied += 1 }
            }
            return AccountCopyItemResult(item: item, entries: copied, leftOut: leftOut, failed: failed)
        }
    }

    /// The mode of a copied folder: the source's, and always writable by the owner so its children can be made.
    private func folderMode(_ attrs: [FileAttributeKey: Any]) -> Int {
        let mode = (attrs[.posixPermissions] as? NSNumber)?.intValue ?? 0o755
        return mode | 0o700
    }

    /// Copies one file or folder (recursively), following a link as the link decision says.
    /// `ancestors` holds the real path of every folder on the way here, so a link back to one of them stops.
    private func copyNode(from: String, to: String, label: String, depth: Int, ancestors: Set<String>,
                          context: WalkContext, state: inout TreeState) -> Outcome {
        if depth > AccountCopier.maxDepth {
            state.failed.append(label + " (too deep)")
            return Outcome.failed
        }
        switch step(from, label: label, context: context, state: &state) {
        case .leftOut:
            return Outcome.leftOut
        case .failed:
            return Outcome.failed
        case .entry(let path, let attrs):
            let type = attrs[.type] as? FileAttributeType
            if type == FileAttributeType.typeDirectory {
                return copyFolder(path: path, attrs: attrs, to: to, label: label, depth: depth,
                                  ancestors: ancestors, context: context, state: &state)
            }
            if type == FileAttributeType.typeRegular {
                do {
                    try FileManager.default.copyItem(atPath: path, toPath: to)
                    return Outcome.copied
                } catch {
                    state.failed.append(label)
                    return Outcome.failed
                }
            }
            state.failed.append(label + " (not a regular file)")
            return Outcome.failed
        }
    }

    private func copyFolder(path: String, attrs: [FileAttributeKey: Any], to: String, label: String, depth: Int,
                            ancestors: Set<String>, context: WalkContext, state: inout TreeState) -> Outcome {
        let fm = FileManager.default
        let real = AccountCopier.realPath(path) ?? path
        if ancestors.contains(real) {
            state.failed.append(label + " (link loop)")
            return Outcome.failed
        }
        do {
            try fm.createDirectory(atPath: to, withIntermediateDirectories: false,
                                   attributes: [.posixPermissions: folderMode(attrs)])
        } catch {
            state.failed.append(label)
            return Outcome.failed
        }
        let inner = ancestors.union([real])
        var allCopied = true
        let names = ((try? fm.contentsOfDirectory(atPath: path)) ?? []).sorted()
        for name in names {
            if AccountCopyPlan.isNeverCopied(name) {
                state.leftOut += 1
                continue
            }
            let outcome = copyNode(from: path + "/" + name, to: to + "/" + name, label: label + "/" + name,
                                   depth: depth + 1, ancestors: inner, context: context, state: &state)
            if outcome == Outcome.failed { allCopied = false }
        }
        return allCopied ? Outcome.copied : Outcome.failed
    }

    // MARK: - settings.json

    private enum SettingsRead {
        case object([String: Any])
        case tooBig
        case invalid
        /// A link that is left out or refused: the reason is in the state.
        case notFollowed
    }

    /// Reads a settings.json: follows a link by the same rules, reads at most 1 MB, and needs a JSON
    /// object (an empty file counts as an empty object, as Connect treats it).
    private func readSettings(at path: String, label: String, context: WalkContext,
                              state: inout TreeState) -> SettingsRead {
        switch step(path, label: label, context: context, state: &state) {
        case .leftOut, .failed:
            return SettingsRead.notFollowed
        case .entry(let real, let attrs):
            let type = attrs[.type] as? FileAttributeType
            guard type == FileAttributeType.typeRegular else { return SettingsRead.invalid }
            let size = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
            if size > AccountCopier.maxSettingsBytes { return SettingsRead.tooBig }
            guard let data = FileManager.default.contents(atPath: real) else { return SettingsRead.invalid }
            let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { return SettingsRead.object([:]) }
            guard let object = try? JSONSerialization.jsonObject(with: data),
                  let dictionary = object as? [String: Any] else {
                return SettingsRead.invalid
            }
            return SettingsRead.object(dictionary)
        }
    }

    /// Copies settings.json without keys and without Keel's own hooks (see AccountCopyPlan.settingsForCopy).
    /// It is the only file Keel reads. A file that is too big or not a JSON object is never copied raw.
    private func copySettings(_ item: AccountCopyItem, context: WalkContext) -> AccountCopyItemResult {
        let display = AccountCopyPlan.displayName(item)
        var state = TreeState()
        switch readSettings(at: item.from, label: display, context: context, state: &state) {
        case .notFollowed:
            return AccountCopyItemResult(item: item, entries: 0, leftOut: state.leftOut, failed: state.failed)
        case .tooBig:
            return AccountCopyItemResult(item: item, entries: 0, leftOut: 0,
                                         failed: [display + " (too big to check)"])
        case .invalid:
            return AccountCopyItemResult(item: item, entries: 0, leftOut: 0,
                                         failed: [display + " (not valid JSON)"])
        case .object(let dictionary):
            // The user's own status line, saved when the source account was connected. Looked up the way the status
            // line wrapper does it: under the folder as given, then under its real path (a folder reached through a
            // link, two profiles that are one folder), so the copy never ends up with Keel's line or none.
            let sourceDir = ProfileDiscovery.normalize((item.from as NSString).deletingLastPathComponent)
            let original = ClaudeIntegration(paths: paths).savedStatusLineCommand(profileDir: sourceDir)
            let prepared = AccountCopyPlan.settingsForCopy(dictionary, originalStatusLine: original)
            if prepared.settings.isEmpty {
                return AccountCopyItemResult(item: item, entries: 0, leftOut: 0, failed: [],
                                             keysLeftOut: prepared.leftOut)
            }
            do {
                let data = try JSONSerialization.data(withJSONObject: prepared.settings,
                                                      options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
                try data.write(to: URL(fileURLWithPath: item.to), options: [.withoutOverwriting])
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: item.to)
                return AccountCopyItemResult(item: item, entries: 1, leftOut: 0, failed: [],
                                             keysLeftOut: prepared.leftOut)
            } catch {
                return AccountCopyItemResult(item: item, entries: 0, leftOut: 0, failed: [display])
            }
        }
    }

    /// The names (never values) of the entries of `<claudeDir>/settings.json` that a copy would leave
    /// out, for the Add card. Read the same way as the copy reads it. Empty when there is no file or it
    /// cannot be read.
    public func settingsKeyNames(claudeDir: String) -> [String] {
        let dir = ProfileDiscovery.normalize(claudeDir)
        var sourceRoots: [String] = []
        if let real = AccountCopier.realPath(dir) { sourceRoots.append(real) }
        let walk = WalkContext(sourceRoots: sourceRoots, destinationRoots: [])
        var scratch = TreeState()
        let read = readSettings(at: dir + "/settings.json", label: "settings.json", context: walk, state: &scratch)
        if case .object(let dictionary) = read {
            return AccountCopyPlan.secretKeyNames(in: dictionary)
        }
        return []
    }
}
