// LibraryCollector.swift
// Layer: KeelCore / Library (service helper, internal to KeelCore).
// The shared toolbox the per-agent readers use while one scan runs: tiny, forgiving file helpers
// (a missing file or folder is simply "nothing here", never an error), and the functions that turn
// what a reader found into `LibraryItem`s, security findings and instruction groups.
//
// The readers themselves are in LibraryReaders.swift. The public entry point is LibraryScanner.
//
// Reading rules that apply everywhere here:
//  - only the listed locations are opened; nothing is executed;
//  - file text is read, scanned and dropped; only descriptions (200 characters), hashes and the
//    findings are kept;
//  - symbolic links inside a folder are never followed (see LibraryFileWalker);
//  - only regular files are ever opened (a named pipe called SKILL.md must not hang the scan).
import Foundation

/// A profile as the readers pass it around: the LABEL the screen shows ("Work", renamable in
/// Settings) and the stable KEY the identity uses (".claude-work", the folder it lives in).
struct ProfileRef {
    var label: String
    var key: String
}

/// What a reader knows about an item before it is hashed.
struct ItemSpec {
    var kind: LibraryKind
    var agent: LibraryAgent
    var profile: String
    var profileKey: String
    var name: String
    var source: String
    var version: String? = nil
    var description: String? = nil
    var enabled: Bool? = nil
}

/// What a directory entry is, with symbolic links told apart.
enum EntryKind {
    case file
    case directory
    case symlinkDirectory
    case other
}

final class LibraryCollector {
    let home: String
    let hasher: LibraryHasher
    let fm = FileManager.default

    var items: [LibraryItem] = []
    var findings: [SecurityFinding] = []
    var instructionGroups: [InstructionGroup] = []
    /// Global instruction files (default Claude profile, Codex home, Gemini), judged together.
    var globalInstructionFiles: [InstructionFile] = []
    var notes: [String] = []

    /// Kept between scans (owned by LibraryScanner): the MCP servers of `~/.claude.json`, and the
    /// text findings of items that did not change.
    let claudeCache: ClaudeJSONCache
    let findingsCache: FindingsCache

    /// The last snapshot, for carrying MCP servers over when `~/.claude.json` cannot be read.
    let previous: LibrarySnapshot?
    /// Seconds to wait between attempts to read `~/.claude.json`.
    let retryDelay: TimeInterval
    /// Skills whose SKILL.md was deliberately not read (it links outside the skill). They get no
    /// "no description" suggestion, because nobody looked.
    var unreadSkillIds = Set<String>()

    private var registered = Set<String>()

    /// Files up to this size inside a skill or plugin folder are read by the security scan (which
    /// files, and how, is decided by `SecurityScanRules.textKind`).
    static let maxTextBytes = 512 * 1024

    init(home: String, hasher: LibraryHasher, claudeCache: ClaudeJSONCache = ClaudeJSONCache(),
         findingsCache: FindingsCache = FindingsCache(), previous: LibrarySnapshot? = nil,
         retryDelay: TimeInterval = 0.3) {
        self.home = home
        self.hasher = hasher
        self.claudeCache = claudeCache
        self.findingsCache = findingsCache
        self.previous = previous
        self.retryDelay = retryDelay
    }

    // MARK: - Small file helpers (all forgiving)

    func tilde(_ text: String) -> String {
        LibraryPathRules.tildify(text, home: home)
    }

    func resolve(_ path: String) -> String {
        (path as NSString).resolvingSymlinksInPath
    }

    func isDirectory(_ path: String) -> Bool {
        var isDir: ObjCBool = false
        return fm.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }

    /// A regular file (links are followed once). A folder, a named pipe, a device or a missing path
    /// is not: opening a pipe with no writer would block the scan for ever.
    func isRegularFile(_ path: String) -> Bool {
        guard let attrs = try? fm.attributesOfItem(atPath: resolve(path)) else { return false }
        return (attrs[.type] as? FileAttributeType) == FileAttributeType.typeRegular
    }

    /// True when the path itself (not what it points at) is a symbolic link.
    func isSymbolicLink(_ path: String) -> Bool {
        guard let attrs = try? fm.attributesOfItem(atPath: path) else { return false }
        return (attrs[.type] as? FileAttributeType) == FileAttributeType.typeSymbolicLink
    }

    /// The real path when `path` lies inside `root` (both resolved), otherwise nil.
    func resolvedInside(_ path: String, root: String) -> String? {
        let resolvedRoot = resolve(root)
        let resolvedPath = resolve(path)
        if resolvedPath == resolvedRoot || resolvedPath.hasPrefix(resolvedRoot + "/") { return resolvedPath }
        return nil
    }

    /// Size, date and inode of a file (links resolved by the caller), or nil when it is missing.
    func stamp(_ resolvedPath: String) -> ScanFileStamp? {
        guard let attrs = try? fm.attributesOfItem(atPath: resolvedPath) else { return nil }
        let size = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
        let seconds = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let clamped = min(max(seconds, 0), 9_000_000_000)
        let inode = (attrs[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0
        return ScanFileStamp(size: size, modifiedNs: Int64(clamped * 1_000_000_000), inode: inode)
    }

    func entryKind(_ path: String) -> EntryKind {
        guard let attrs = try? fm.attributesOfItem(atPath: path) else { return .other }
        let type = attrs[.type] as? FileAttributeType
        if type == FileAttributeType.typeDirectory { return .directory }
        if type == FileAttributeType.typeRegular { return .file }
        if type == FileAttributeType.typeSymbolicLink {
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: path, isDirectory: &isDir) {
                return isDir.boolValue ? .symlinkDirectory : .file
            }
        }
        return .other
    }

    func isFolderEntry(_ path: String) -> Bool {
        let kind = entryKind(path)
        return kind == .directory || kind == .symlinkDirectory
    }

    /// Names in a folder, in a byte-by-byte order that is the same on every Mac. Empty when missing.
    func sortedNames(in dir: String) -> [String] {
        let names = (try? fm.contentsOfDirectory(atPath: dir)) ?? []
        return names.sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }
    }

    /// The `.md` names directly inside a folder (hidden ones left out), sorted. Empty when missing.
    func markdownNames(in dir: String) -> [String] {
        sortedNames(in: dir).filter { $0.hasSuffix(".md") && !$0.hasPrefix(".") }
    }

    /// Size of the file a path points at (links resolved), or nil when it is missing.
    func fileSize(_ path: String) -> UInt64? {
        guard let attrs = try? fm.attributesOfItem(atPath: resolve(path)) else { return nil }
        return (attrs[.size] as? NSNumber)?.uint64Value
    }

    /// The first `maxBytes` of a text file as a string, or nil when it is missing, unreadable or
    /// not text (it contains a zero byte). A link at `path` itself is followed (it is a place the user
    /// wired up, such as a command file linked from dotfiles); the real file is then opened without
    /// following links. For a file the walker listed, use `readListedText`.
    func readText(_ path: String, maxBytes: Int) -> String? {
        let real = resolve(path)
        guard isRegularFile(real) else { return nil }
        return LibraryCollector.text(LibraryFileWalker.readPlainFile(atPath: real, maxBytes: maxBytes))
    }

    /// The same for a file inside an item, opened exactly where the walker listed it: a link swapped in
    /// since the listing is refused, never followed out of the item.
    func readListedText(_ file: WalkedFile, maxBytes: Int) -> String? {
        LibraryCollector.text(LibraryFileWalker.readPlainFile(atPath: file.path, maxBytes: maxBytes))
    }

    /// Bytes as text ("" for an empty file), or nil when the file could not be read or is not text (a zero byte).
    private static func text(_ data: Data?) -> String? {
        guard let data = data, !data.contains(0) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    /// A small file's bytes, or nil when it is missing or bigger than `maxBytes`.
    func smallFileData(_ path: String, maxBytes: Int) -> Data? {
        let resolved = resolve(path)
        guard isRegularFile(resolved), let size = fileSize(resolved), size <= UInt64(maxBytes) else { return nil }
        return fm.contents(atPath: resolved)
    }

    /// A small JSON file whose top level is an object, or nil.
    func jsonObject(at path: String, maxBytes: Int) -> [String: Any]? {
        guard let data = smallFileData(path, maxBytes: maxBytes) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any]
    }

    /// The `description` of a plugin or extension manifest, shortened to one line of 200 characters.
    func manifestDescription(_ manifest: [String: Any]?) -> String? {
        (manifest?["description"] as? String).map { LibraryText.shorten($0) }
    }

    /// Relative paths of the files with this extension under a folder, sorted. Hidden folders and
    /// symlinked folders are not entered.
    func files(under dir: String, fileExtension: String, maxDepth: Int) -> [String] {
        var out: [String] = []
        collectFiles(dir: dir, relative: "", fileExtension: fileExtension.lowercased(),
                     depth: 0, maxDepth: maxDepth, into: &out)
        return out
    }

    private func collectFiles(dir: String, relative: String, fileExtension: String, depth: Int,
                              maxDepth: Int, into out: inout [String]) {
        for name in sortedNames(in: dir) {
            if out.count >= 2000 { return }
            if name.hasPrefix(".") || LibraryFileWalker.skippedNames.contains(name) { continue }
            let full = dir + "/" + name
            let rel = relative.isEmpty ? name : relative + "/" + name
            switch entryKind(full) {
            case .directory:
                if depth < maxDepth {
                    collectFiles(dir: full, relative: rel, fileExtension: fileExtension, depth: depth + 1,
                                 maxDepth: maxDepth, into: &out)
                }
            case .file:
                if name.lowercased().hasSuffix("." + fileExtension) { out.append(rel) }
            case .symlinkDirectory, .other:
                break
            }
        }
    }

    /// "team/review.md" becomes "team:review" (the way the agents name a nested command).
    func commandName(_ relativePath: String, dropping suffixLength: Int) -> String {
        String(relativePath.dropLast(suffixLength)).replacingOccurrences(of: "/", with: ":")
    }

    func lastComponent(_ path: String) -> String {
        LibraryPathRules.lastComponent(path)
    }

    // MARK: - Making items

    /// Makes the identity of an item unique inside one scan, so two things that would share an
    /// identity stay two rows. The second one is named "name (folder-or-file)" after where it lives
    /// (the same on every scan, whatever the order they were found in), and only if that is still
    /// taken, "name (2)", "name (3)". Hooks are named by their command before they get here.
    private func register(_ item: inout LibraryItem) {
        if !registered.contains(item.id) {
            registered.insert(item.id)
            return
        }
        let original = item
        if item.kind != .hook {
            let place = lastComponent(item.path)
            if !place.isEmpty {
                var candidate = original
                candidate.name = "\(original.name) (\(place))"
                if !registered.contains(candidate.id) {
                    registered.insert(candidate.id)
                    item = candidate
                    return
                }
            }
        }
        var number = 1
        var candidate = original
        while registered.contains(candidate.id) {
            number += 1
            candidate.name = "\(original.name) (\(number))"
        }
        registered.insert(candidate.id)
        item = candidate
    }

    func appendFindings(_ found: [SecurityFinding]) {
        if found.isEmpty { return }
        findings.append(contentsOf: SecurityScanRules.capped(found))
    }

    /// Adds an item that is a folder or a single file: hashes it and runs the security scan on it.
    /// - scanText: also read the text files inside (skills and plugins; not the children of a plugin,
    ///   which the plugin's own scan already covers).
    /// - front / mainFile: the frontmatter of the main file (SKILL.md, a command or agent file) for
    ///   the "no description" and "unrestricted Bash" checks.
    /// - extraNotes: Notes to add to this item (each a short sentence).
    @discardableResult
    func addPathItem(_ spec: ItemSpec, at path: String, scanText: Bool, front: SkillFrontmatter?,
                     mainFile: String, extraNotes: [String] = []) -> LibraryItem {
        let walk = LibraryFileWalker.walk(root: path)
        let digest = hasher.hash(walk: walk)
        var item = LibraryItem(kind: spec.kind, agent: spec.agent, profile: spec.profile, name: spec.name,
                               source: spec.source, path: tilde(path), hash: digest.hash,
                               approximate: digest.approximate, version: spec.version,
                               description: spec.description, enabled: spec.enabled,
                               profileKey: spec.profileKey)
        register(&item)
        let id = item.id

        var found: [SecurityFinding] = []
        if scanText {
            found.append(contentsOf: cachedTextFindings(walk: walk, itemId: id, hash: digest.hash,
                                                        isSingleFile: !isDirectory(path)))
        }
        if spec.kind == .skill {
            let scripts = walk.files.filter { $0.isExecutable && !$0.isSymlink }.count
            if let note = SecurityScanRules.scriptsNote(count: scripts, file: lastComponent(path), itemId: id) {
                found.append(note)
            }
        }
        if digest.totalBytes > 1_048_576 {
            found.append(SecurityFinding(level: .info, itemId: id, file: lastComponent(path), line: 0,
                                         reason: "Larger than 1 MB"))
        }
        for note in extraNotes {
            found.append(SecurityFinding(level: .info, itemId: id, file: mainFile.isEmpty ? lastComponent(path) : mainFile,
                                         line: 0, reason: note))
        }
        if let front = front {
            if (spec.kind == .skill || spec.kind == .agent) && (spec.description ?? "").isEmpty {
                found.append(SecurityFinding(level: .info, itemId: id, file: mainFile, line: 0,
                                             reason: "No description, so it may never be picked"))
            }
            if spec.kind == .skill || spec.kind == .command {
                found.append(contentsOf: SecurityScanRules.scanAllowedTools(
                    front.allowedTools, file: mainFile, line: front.allowedToolsLine ?? 0, itemId: id))
            }
        }
        appendFindings(found)
        items.append(item)
        return item
    }

    /// The text findings of an item, from the cache when neither the item nor the rules changed.
    private func cachedTextFindings(walk: WalkResult, itemId: String, hash: String, isSingleFile: Bool) -> [SecurityFinding] {
        let key = FindingsCache.key(itemId: itemId, hash: hash)
        if let hit = findingsCache.findings(for: key) { return hit }
        let computed = textFindings(walk: walk, itemId: itemId, isSingleFile: isSingleFile)
        findingsCache.store(computed, for: key)
        return computed
    }

    /// The text rules over the text files of an item (at most 512 KB each). Which files are read, and
    /// whether each is read as a script, a prompt or a document, is decided by SecurityScanRules.
    private func textFindings(walk: WalkResult, itemId: String, isSingleFile: Bool) -> [SecurityFinding] {
        var out: [SecurityFinding] = []
        for file in walk.files where !file.isSymlink && file.size <= UInt64(LibraryCollector.maxTextBytes) {
            if out.count >= 200 { break }   // the list is cut to 20 later; do not read the rest
            let kind = SecurityScanRules.textKind(relativePath: file.relativePath, isSingleFileItem: isSingleFile,
                                                  hasShebang: { self.startsWithShebang(file) })
            guard let textKind = kind else { continue }
            autoreleasepool { () -> Void in
                if let text = readListedText(file, maxBytes: LibraryCollector.maxTextBytes) {
                    out.append(contentsOf: SecurityScanRules.scanText(text, file: file.relativePath,
                                                                      itemId: itemId, kind: textKind))
                }
            }
        }
        return out
    }

    /// True when the file starts with `#!`. Only two bytes are read.
    private func startsWithShebang(_ file: WalkedFile) -> Bool {
        guard let head = readListedText(file, maxBytes: 2) else { return false }
        return head == "#!"
    }

    // MARK: - Skills and single-file items

    /// Every folder (or link to a folder) directly inside `dir` is read as a skill; hidden ones are
    /// skipped. The `skills` folder of a Claude profile, and `.claude/skills` and `.agents/skills` of a repo.
    func addSkills(in dir: String, agent: LibraryAgent, profile: ProfileRef, source: String) {
        for name in sortedNames(in: dir) where !name.hasPrefix(".") {
            let folder = dir + "/" + name
            if isFolderEntry(folder) {
                addSkill(folder: folder, folderName: name, agent: agent, profile: profile, source: source,
                         scanText: true)
            }
        }
    }

    func addSkill(folder: String, folderName: String, agent: LibraryAgent, profile: ProfileRef, source: String,
                  scanText: Bool) {
        let skillFile = folder + "/SKILL.md"
        guard isRegularFile(skillFile) else { return }

        // A SKILL.md that is a link is read only when it points inside the skill. Anything else is
        // not read at all: the item is named after its folder and says so.
        var text = ""
        var readable = true
        if isSymbolicLink(skillFile) {
            if let inside = resolvedInside(skillFile, root: folder) {
                text = readText(inside, maxBytes: LibraryCollector.maxTextBytes) ?? ""
            } else {
                readable = false
            }
        } else {
            text = readText(skillFile, maxBytes: LibraryCollector.maxTextBytes) ?? ""
        }

        let front = Frontmatter.parse(text)
        let name = readable ? LibraryText.shorten(front.name ?? folderName, limit: 80) : LibraryText.shorten(folderName, limit: 80)
        let description = readable ? front.description.map { LibraryText.shorten($0) } : nil
        let spec = ItemSpec(kind: .skill, agent: agent, profile: profile.label, profileKey: profile.key,
                            name: name, source: source, version: nil, description: description, enabled: nil)
        let notes = readable ? [] : ["SKILL.md links to a file outside the skill, so it was not read"]
        let added = addPathItem(spec, at: folder, scanText: scanText, front: readable ? front : nil,
                                mainFile: "SKILL.md", extraNotes: notes)
        if !readable { unreadSkillIds.insert(added.id) }
    }

    /// A command or sub-agent that is one markdown file.
    func addMarkdownItem(file: String, kind: LibraryKind, name: String, agent: LibraryAgent, profile: ProfileRef,
                         source: String, scanText: Bool) {
        guard isRegularFile(file) else { return }
        let text = readText(file, maxBytes: LibraryCollector.maxTextBytes) ?? ""
        let front = Frontmatter.parse(text)
        var itemName = name
        if kind == .agent, let declared = front.name { itemName = LibraryText.shorten(declared, limit: 80) }
        let description = front.description.map { LibraryText.shorten($0) }
        let spec = ItemSpec(kind: kind, agent: agent, profile: profile.label, profileKey: profile.key,
                            name: itemName, source: source, version: nil, description: description, enabled: nil)
        addPathItem(spec, at: file, scanText: scanText, front: front, mainFile: lastComponent(file))
    }

    /// A plugin that Claude Code installed outside its own plugins folder (a local marketplace, say).
    /// Nothing inside it is opened: it is listed by name, version and `~` path, and its hash is made
    /// from the version and commit the install record names, so it is marked approximate.
    func addExternalPlugin(name: String, source: String, installPath: String, version: String?, commit: String?,
                           profile: ProfileRef, enabled: Bool?) {
        let hash = "sha256:" + LibraryHasher.sha256Hex((version ?? "") + "\0" + (commit ?? ""))
        var item = LibraryItem(kind: .plugin, agent: .claude, profile: profile.label, name: name, source: source,
                               path: tilde(installPath), hash: hash, approximate: true, version: version,
                               enabled: enabled, profileKey: profile.key)
        register(&item)
        items.append(item)
    }

    // MARK: - Hooks

    /// A command hook as found in a `hooks` object, before it is named.
    private struct PendingHook {
        var event: String
        var matcher: String
        var command: String
        var shown: String
    }

    /// Every command hook in a `hooks` object: `{ "PreToolUse": [ { "matcher": "Bash", "hooks": [ {...} ] } ] }`.
    /// When one event and matcher hold several hooks, each is named after its own command too
    /// ("PreToolUse · Bash · a1b2c3"), so a name never depends on the order in the file.
    func addHooks(from hooksObject: [String: Any], agent: LibraryAgent, profile: ProfileRef, source: String,
                  path: String) {
        var pending: [PendingHook] = []
        for event in hooksObject.keys.sorted() {
            guard let groups = hooksObject[event] as? [Any] else { continue }
            for group in groups {
                guard let entry = group as? [String: Any] else { continue }
                let matcher = (entry["matcher"] as? String) ?? ""
                guard let hooks = entry["hooks"] as? [Any] else { continue }
                for hook in hooks {
                    guard let dict = hook as? [String: Any], let command = dict["command"] as? String else { continue }
                    if let type = dict["type"] as? String, type != "command" { continue }
                    let shown = tilde(LibraryRedaction.hookCommand(command))
                    pending.append(PendingHook(event: event, matcher: matcher, command: command, shown: shown))
                }
            }
        }
        var perPair: [String: Int] = [:]
        for hook in pending { perPair[hook.event + "\u{1F}" + hook.matcher, default: 0] += 1 }
        for hook in pending {
            let crowded = (perPair[hook.event + "\u{1F}" + hook.matcher] ?? 0) > 1
            addHook(hook, nameByCommand: crowded, agent: agent, profile: profile, source: source, path: path)
        }
    }

    private func addHook(_ hook: PendingHook, nameByCommand: Bool, agent: LibraryAgent, profile: ProfileRef,
                         source: String, path: String) {
        // Every hook Keel installs (event hook, guard, ask, subagent): never flagged as "runs on every tool call".
        let isTend = MigrationRules.isKeelScriptCommand(hook.command)
        let shownMatcher = hook.matcher.isEmpty ? "*" : hook.matcher
        var name = hook.event + " · " + shownMatcher
        if nameByCommand { name += " · " + String(LibraryHasher.sha256Hex(hook.shown).prefix(6)) }
        let hash = "sha256:" + LibraryHasher.sha256Hex(hook.event + "\0" + hook.matcher + "\0" + hook.shown)
        var item = LibraryItem(kind: .hook, agent: agent, profile: profile.label, name: name, source: source,
                               path: tilde(path), hash: hash, command: hook.shown.isEmpty ? nil : hook.shown,
                               isTend: isTend, profileKey: profile.key)
        register(&item)
        appendFindings(SecurityScanRules.scanHook(event: hook.event, matcher: hook.matcher, command: hook.command,
                                                  isTend: isTend, file: lastComponent(path), itemId: item.id))
        items.append(item)
    }

    // MARK: - MCP servers

    /// An MCP server. `source` is used for user-level servers; a server Claude Code scoped to one
    /// project gets "project:<~path>" instead. Only the masked command and the variable NAMES are kept.
    func addMcp(_ raw: RawMcpServer, agent: LibraryAgent, profile: ProfileRef, source: String, configPath: String) {
        let itemSource: String
        switch raw.scope {
        case .user: itemSource = source
        case .project(let projectPath): itemSource = "project:" + tilde(projectPath)
        }
        let command = tilde(LibraryRedaction.mcpCommand(command: raw.command, args: raw.args, url: raw.url))
        let hashInput = (raw.transport ?? "") + "\0" + command + "\0" + raw.envKeys.joined(separator: ",")
        var item = LibraryItem(kind: .mcp, agent: agent, profile: profile.label, name: raw.name, source: itemSource,
                               path: tilde(configPath), hash: "sha256:" + LibraryHasher.sha256Hex(hashInput),
                               envKeys: raw.envKeys.isEmpty ? nil : raw.envKeys,
                               command: command.isEmpty ? nil : command, profileKey: profile.key)
        register(&item)
        appendFindings(SecurityScanRules.scanMcp(command: raw.command, args: raw.args,
                                                 file: lastComponent(configPath), itemId: item.id))
        items.append(item)
    }

    /// Keeps the Claude MCP servers (and their findings) the last snapshot showed for one config
    /// file. Used when the file cannot be read right now; nothing is invented, the items are copied.
    /// Returns false when the last snapshot had none to carry over.
    func carryOverMcp(profile: ProfileRef, configPath: String) -> Bool {
        guard let last = previous else { return false }
        let shownPath = tilde(configPath)
        var carried = 0
        for old in last.items where old.kind == .mcp && old.agent == .claude && old.profileKey == profile.key
            && old.path == shownPath {
            var item = old
            item.profile = profile.label
            register(&item)
            items.append(item)
            let oldId = old.id
            let newId = item.id
            for finding in last.findings where finding.itemId == oldId {
                var copy = finding
                copy.itemId = newId
                findings.append(copy)
            }
            carried += 1
        }
        return carried > 0
    }

    // MARK: - Instruction files

    /// Describes one CLAUDE.md / AGENTS.md / GEMINI.md without keeping its text.
    func instructionFile(at path: String, name: String, agent: LibraryAgent) -> InstructionFile? {
        guard isRegularFile(path) else { return nil }
        let isSymlink = isSymbolicLink(path)
        let linkTarget: String? = isSymlink ? (try? fm.destinationOfSymbolicLink(atPath: path)) : nil
        let resolved = resolve(path)
        guard let attrs = try? fm.attributesOfItem(atPath: resolved) else { return nil }
        let size = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
        let modified = attrs[.modificationDate] as? Date

        var contentHash = ""
        var references: [String] = []
        if size <= 1_048_576, let data = fm.contents(atPath: resolved) {
            contentHash = "sha256:" + LibraryHasher.sha256Hex(data)
            references = InstructionRules.references(in: String(decoding: data, as: UTF8.self))
        } else {
            contentHash = "size:\(size),mtime:\(Int64(modified?.timeIntervalSince1970 ?? 0))"
        }
        return InstructionFile(name: name, path: tilde(path), size: size, modified: modified,
                               contentHash: contentHash, isSymlink: isSymlink,
                               linkTarget: linkTarget.map { tilde($0) }, references: references, agent: agent)
    }

    func addInstructionGroup(id: String, title: String, isGlobal: Bool, files: [InstructionFile]) {
        if files.isEmpty { return }
        instructionGroups.append(InstructionRules.makeGroup(id: id, title: title, isGlobal: isGlobal, files: files))
    }

    /// The instruction file of an agent's own folder (CLAUDE.md of a Claude profile, AGENTS.md of a
    /// Codex home). The primary folder's file is judged with the other global files; any other
    /// folder's file gets a group of its own.
    func addAgentInstructionFile(_ file: InstructionFile?, isPrimary: Bool, groupId: String, title: String) {
        guard let file = file else { return }
        if isPrimary {
            globalInstructionFiles.append(file)
        } else {
            addInstructionGroup(id: groupId, title: title, isGlobal: true, files: [file])
        }
    }

    // MARK: - The result

    func snapshot(claudeLabels: [String], now: Date) -> LibrarySnapshot {
        // The global files are judged together, so a symlink from AGENTS.md to CLAUDE.md shows as in sync.
        var groups: [InstructionGroup] = []
        if !globalInstructionFiles.isEmpty {
            groups.append(InstructionRules.makeGroup(id: "global", title: "Global", isGlobal: true,
                                                     files: globalInstructionFiles))
        }
        let others = instructionGroups.filter { $0.isGlobal }
        let repos = instructionGroups.filter { !$0.isGlobal }.sorted { a, b in
            let la = a.title.lowercased()
            let lb = b.title.lowercased()
            if la != lb { return la < lb }
            return a.id < b.id
        }
        groups.append(contentsOf: others)
        groups.append(contentsOf: repos)

        let sortedItems = items.sorted { a, b in
            if a.agent.order != b.agent.order { return a.agent.order < b.agent.order }
            let pa = a.profile.lowercased()
            let pb = b.profile.lowercased()
            if pa != pb { return pa < pb }
            if a.kind.order != b.kind.order { return a.kind.order < b.kind.order }
            let na = a.name.lowercased()
            let nb = b.name.lowercased()
            if na != nb { return na < nb }
            return a.path < b.path
        }
        let sortedFindings = findings.sorted { a, b in
            if a.level != b.level { return a.level > b.level }
            if a.itemId != b.itemId { return a.itemId < b.itemId }
            if a.file != b.file { return a.file < b.file }
            return a.line < b.line
        }
        // A skill whose SKILL.md was not read has no description only because nobody looked.
        let judged = unreadSkillIds.isEmpty ? sortedItems : sortedItems.filter { !unreadSkillIds.contains($0.id) }
        let suggestions = SuggestionRules.make(items: judged, instructions: groups, claudeProfiles: claudeLabels)
        return LibrarySnapshot(items: sortedItems, findings: sortedFindings, instructions: groups,
                               suggestions: suggestions, notes: notes, scannedAt: now)
    }
}
