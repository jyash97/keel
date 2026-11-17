// LibraryReaders.swift
// Layer: KeelCore / Library (service: reads agent folders).
// One reader per tool. Each looks only at the places listed in the README table, ignores anything
// that is missing, and hands what it finds to the LibraryCollector.
//
//   Claude Code  skills, commands, sub-agents, plugins (with their children), hooks, MCP servers,
//                CLAUDE.md                       for every profile folder. Plugins come from
//                <cfg>/plugins/installed_plugins.json (the install records Claude Code itself keeps);
//                only without that file are the plugin folders searched.
//   Codex        config.toml MCP servers, prompts, skills, AGENTS.md
//   Gemini CLI   settings.json MCP servers, extensions, command names, GEMINI.md
//   Cursor       mcp.json MCP servers
//   Repos        CLAUDE.md, .claude/CLAUDE.md, AGENTS.md, GEMINI.md, .mcp.json, .claude/skills
//                (only repos Keel already knows from the Workspace scan; no new folders are crawled)
import Foundation

extension LibraryCollector {

    // MARK: - Claude Code

    func readClaude(profile: ClaudeProfile, paths: Paths) {
        let cfg = profile.dir
        let ref = ProfileRef(label: profile.label, key: LibraryPathRules.profileKey(dir: cfg, home: home))
        let settings = jsonObject(at: cfg + "/settings.json", maxBytes: 8 * 1024 * 1024)

        // Skills: <cfg>/skills/*/SKILL.md
        let skillsDir = cfg + "/skills"
        for name in sortedNames(in: skillsDir) where !name.hasPrefix(".") {
            let folder = skillsDir + "/" + name
            if isFolderEntry(folder) {
                addSkill(folder: folder, folderName: name, agent: .claude, profile: ref, source: "user",
                         scanText: true)
            }
        }

        // Commands: <cfg>/commands/**/*.md
        let commandsDir = cfg + "/commands"
        for rel in files(under: commandsDir, fileExtension: "md", maxDepth: 6) {
            addMarkdownItem(file: commandsDir + "/" + rel, kind: .command, name: commandName(rel, dropping: 3),
                            agent: .claude, profile: ref, source: "user", scanText: true)
        }

        // Sub-agents: <cfg>/agents/*.md
        let agentsDir = cfg + "/agents"
        for name in sortedNames(in: agentsDir) where name.hasSuffix(".md") && !name.hasPrefix(".") {
            addMarkdownItem(file: agentsDir + "/" + name, kind: .agent, name: String(name.dropLast(3)),
                            agent: .claude, profile: ref, source: "user", scanText: true)
        }

        readClaudePlugins(cfg: cfg, profile: ref, settings: settings)

        // Hooks: settings.json -> hooks
        if let hooks = settings?["hooks"] as? [String: Any] {
            addHooks(from: hooks, agent: .claude, profile: ref, source: "user", path: cfg + "/settings.json")
        }

        // MCP servers: ~/.claude.json for the default profile, <cfg>/.claude.json for the others.
        let mcpFile = profile.isDefault ? paths.home + "/.claude.json" : cfg + "/.claude.json"
        readClaudeMcp(path: mcpFile, profile: ref)

        // Global instructions: <cfg>/CLAUDE.md
        if let file = instructionFile(at: cfg + "/CLAUDE.md", name: "CLAUDE.md", agent: .claude) {
            if profile.isDefault {
                globalInstructionFiles.append(file)
            } else {
                addInstructionGroup(id: "claude:" + tilde(cfg), title: "Claude Code · " + profile.label,
                                    isGlobal: true, files: [file])
            }
        }
    }

    /// `~/.claude.json` is big, changes all the time, and holds other things (project history).
    /// How it is read:
    ///  - never memory-mapped (Claude Code rewrites it in place; a mapped page could fault);
    ///  - its size, date and inode are looked at first; when they match the last scan the servers
    ///    from that scan are used and the file is not opened (ClaudeJSONCache holds them, already
    ///    masked);
    ///  - otherwise it is read once, with a look at the stamp before and after; a read that failed
    ///    or raced a write is tried again after a short wait (about 300 ms), up to three reads in all;
    ///  - if it still cannot be read, the servers of the last good read are shown with a note (from
    ///    memory, or from the snapshot the app already had), so they do not all turn into
    ///    "Missing" while Claude Code is saving.
    /// Only the MCP entries are kept; the rest of the file is dropped as soon as it was walked.
    private func readClaudeMcp(path: String, profile: ProfileRef) {
        let resolved = resolve(path)
        let shown = tilde(path)
        guard let first = stamp(resolved) else { return }   // missing: nothing to say
        if first.size > UInt64(McpConfigParser.maxFileBytes) {
            notes.append("\(shown) is larger than 64 MB, so its connected tools were skipped.")
            return
        }
        if let cached = claudeCache.servers(for: shown, matching: first) {
            addClaudeServers(cached, profile: profile, path: path)
            return
        }

        // Claude Code saves this file by writing it again from the start, so a read that lands in
        // the middle of a save fails. Wait a moment and try again (up to three reads in all).
        var found: [RawMcpServer]? = nil
        for attempt in 0..<3 {
            if attempt > 0 && retryDelay > 0 { usleep(UInt32(retryDelay * 1_000_000)) }
            guard let before = stamp(resolved) else { break }
            // The whole file lives only inside this pool: it is sliced, the few servers are copied out and
            // masked, and the Data (the biggest allocation of a scan) is released before anything else runs.
            let parsed: [RawMcpServer]? = autoreleasepool { () -> [RawMcpServer]? in
                guard let data = try? Data(contentsOf: URL(fileURLWithPath: resolved), options: []) else {
                    return nil
                }
                guard let list = McpConfigParser.claudeJSONServers(data) else { return nil }
                return list.map { LibraryRedaction.masked($0) }
            }
            guard let list = parsed else { continue }
            found = list
            if let after = stamp(resolved), after == before {
                claudeCache.store(list, for: shown, stamp: after)
            }
            break
        }

        if let list = found {
            addClaudeServers(list, profile: profile, path: path)
        } else if let last = claudeCache.lastServers(for: shown) {
            notes.append("\(shown) could not be read just now, so its connected tools are from the last read.")
            addClaudeServers(last, profile: profile, path: path)
        } else if carryOverMcp(profile: profile, configPath: path) {
            notes.append("\(shown) could not be read just now, so its connected tools are from the last read.")
        } else {
            notes.append("Could not read \(shown).")
        }
    }

    private func addClaudeServers(_ servers: [RawMcpServer], profile: ProfileRef, path: String) {
        for raw in servers {
            addMcp(raw, agent: .claude, profile: profile, source: "user", configPath: path)
        }
    }

    // MARK: - Claude Code plugins

    /// One install record of `<cfg>/plugins/installed_plugins.json`.
    private struct InstalledPlugin {
        var key: String
        var source: String
        var installPath: String
        var version: String?
        var commit: String?
    }

    /// The plugins Claude Code says are installed. `installed_plugins.json` is its own record: it
    /// names every plugin as `name@marketplace` with where it lives, so Keel does not have to guess
    /// from folder names. Both layouts are read: version 2 (`"name@mkt": [ {scope, installPath, ...} ]`)
    /// and version 1 (`"name@mkt": { installPath, ... }`). Without the file (an older Claude Code, or
    /// a file that cannot be read) the plugin folders are searched instead.
    private func readClaudePlugins(cfg: String, profile: ProfileRef, settings: [String: Any]?) {
        let pluginsDir = cfg + "/plugins"
        guard isDirectory(pluginsDir) else { return }
        let enabledMap = settings?["enabledPlugins"] as? [String: Any]

        if let records = installedPlugins(file: pluginsDir + "/installed_plugins.json", pluginsDir: pluginsDir) {
            var readRoots = Set<String>()
            for record in records {
                addInstalledPlugin(record, pluginsDir: pluginsDir, profile: profile,
                                   enabled: enabledMap?[record.key] as? Bool, readRoots: &readRoots)
            }
        } else {
            readPluginsByWalking(pluginsDir: pluginsDir, profile: profile, enabledMap: enabledMap)
        }
    }

    /// The records, in the order of the sorted keys; nil when the file is absent or not the expected shape.
    private func installedPlugins(file: String, pluginsDir: String) -> [InstalledPlugin]? {
        guard let json = jsonObject(at: file, maxBytes: 4 * 1024 * 1024),
              let plugins = json["plugins"] as? [String: Any] else { return nil }
        var out: [InstalledPlugin] = []
        for key in plugins.keys.sorted() {
            var entries: [[String: Any]] = []
            if let list = plugins[key] as? [Any] {
                entries = list.compactMap { $0 as? [String: Any] }
            } else if let one = plugins[key] as? [String: Any] {
                entries = [one]
            }
            for entry in entries {
                guard let rawPath = entry["installPath"] as? String, !rawPath.isEmpty else { continue }
                var path = LibraryPathRules.expand(rawPath, home: home)
                if !path.hasPrefix("/") { path = pluginsDir + "/" + path }
                let scope = (entry["scope"] as? String) ?? "user"
                var source = "user"
                if scope == "project" || scope == "local",
                   let projectPath = entry["projectPath"] as? String, !projectPath.isEmpty {
                    source = "project:" + tilde(projectPath)
                }
                out.append(InstalledPlugin(key: key, source: source, installPath: path,
                                           version: entry["version"] as? String,
                                           commit: entry["gitCommitSha"] as? String))
            }
        }
        return out
    }

    private func addInstalledPlugin(_ record: InstalledPlugin, pluginsDir: String, profile: ProfileRef,
                                    enabled: Bool?, readRoots: inout Set<String>) {
        guard isDirectory(record.installPath) else { return }   // the record outlived the folder
        let name = LibraryText.shorten(record.key, limit: 80)
        guard resolvedInside(record.installPath, root: pluginsDir) != nil else {
            // Installed from somewhere else (a local marketplace): listed, but nothing in it is opened.
            addExternalPlugin(name: name, source: record.source, installPath: record.installPath,
                              version: record.version, commit: record.commit, profile: profile, enabled: enabled)
            return
        }
        let manifest = jsonObject(at: record.installPath + "/.claude-plugin/plugin.json", maxBytes: 1024 * 1024)
        var description: String? = nil
        if let text = manifest?["description"] as? String { description = LibraryText.shorten(text) }
        let spec = ItemSpec(kind: .plugin, agent: .claude, profile: profile.label, profileKey: profile.key,
                            name: name, source: record.source,
                            version: (manifest?["version"] as? String) ?? record.version,
                            description: description, enabled: enabled)
        addPathItem(spec, at: record.installPath, scanText: true, front: nil, mainFile: "")
        // A plugin installed for two projects points at one folder: its children are listed once.
        if readRoots.insert(resolve(record.installPath)).inserted {
            // The same plugin at two scopes with two version folders: the second set of children is
            // named after its version, so the two sets never share an identity.
            let firstForKey = readRoots.insert("key:" + record.key).inserted
            var childSource = "plugin:" + record.key
            if !firstForKey { childSource += "@" + (record.version ?? lastComponent(record.installPath)) }
            readPluginChildren(root: record.installPath, source: childSource, profile: profile,
                               manifest: manifest)
        }
    }

    /// A plugin root found on disk.
    private struct FoundPlugin {
        var root: String
        var marketplace: String
        var isMarketplaceClone: Bool
        var modified: Double
        var manifest: [String: Any]?
        var version: String?
        var description: String?
    }

    /// The fallback when there is no `installed_plugins.json`: plugin roots are folders with
    /// `.claude-plugin/plugin.json` somewhere under `<cfg>/plugins` (up to 6 levels deep). The same
    /// plugin can sit twice on disk: the installed copy under `cache/<marketplace>/...` and the
    /// marketplace's own checkout under `marketplaces/<marketplace>/...` (which lists everything that
    /// is AVAILABLE). Rules:
    ///  - one entry per `name@marketplace`; the installed copy wins, then the newest;
    ///  - a plugin that only exists in a marketplace checkout is listed only when settings.json
    ///    names it in `enabledPlugins` (otherwise it is merely available, not installed);
    ///  - an old version folder that Claude Code marked with `.orphaned_at` is not a plugin any more.
    private func readPluginsByWalking(pluginsDir: String, profile: ProfileRef, enabledMap: [String: Any]?) {
        var visits = 0
        var roots: [String] = []
        findPluginRoots(dir: pluginsDir, depth: 0, visits: &visits, into: &roots)

        var best: [String: FoundPlugin] = [:]
        for root in roots {
            let relative = String(root.dropFirst(pluginsDir.count + 1))
            let parts = relative.split(separator: "/").map { String($0) }
            var marketplace = "local"
            var isClone = false
            if parts.count >= 2 && (parts[0] == "marketplaces" || parts[0] == "cache") {
                marketplace = parts[1]
                isClone = parts[0] == "marketplaces"
            }
            let manifestPath = root + "/.claude-plugin/plugin.json"
            let manifest = jsonObject(at: manifestPath, maxBytes: 1024 * 1024)
            let name = LibraryText.shorten((manifest?["name"] as? String) ?? lastComponent(root), limit: 80)
            var modified = 0.0
            if let attrs = try? fm.attributesOfItem(atPath: resolve(manifestPath)),
               let date = attrs[.modificationDate] as? Date {
                modified = date.timeIntervalSince1970
            }
            var description: String? = nil
            if let text = manifest?["description"] as? String { description = LibraryText.shorten(text) }
            let candidate = FoundPlugin(root: root, marketplace: marketplace, isMarketplaceClone: isClone,
                                        modified: modified, manifest: manifest,
                                        version: manifest?["version"] as? String, description: description)
            let key = name + "@" + marketplace
            if let existing = best[key] {
                if existing.isMarketplaceClone != candidate.isMarketplaceClone {
                    if !candidate.isMarketplaceClone { best[key] = candidate }
                } else if candidate.modified > existing.modified {
                    best[key] = candidate
                }
            } else {
                best[key] = candidate
            }
        }

        for key in best.keys.sorted() {
            guard let found = best[key] else { continue }
            if found.isMarketplaceClone && enabledMap?[key] == nil { continue }
            let spec = ItemSpec(kind: .plugin, agent: .claude, profile: profile.label, profileKey: profile.key,
                                name: key, source: "user", version: found.version,
                                description: found.description, enabled: enabledMap?[key] as? Bool)
            addPathItem(spec, at: found.root, scanText: true, front: nil, mainFile: "")
            readPluginChildren(root: found.root, source: "plugin:" + key, profile: profile,
                               manifest: found.manifest)
        }
    }

    private func findPluginRoots(dir: String, depth: Int, visits: inout Int, into roots: inout [String]) {
        visits += 1
        if visits > 4000 { return }   // a runaway tree must not stall the scan
        if isFile(dir + "/.orphaned_at") { return }
        if isFile(dir + "/.claude-plugin/plugin.json") {
            roots.append(dir)
            return
        }
        if depth >= 6 { return }
        for name in sortedNames(in: dir) {
            if name.hasPrefix(".") || LibraryFileWalker.skippedNames.contains(name) { continue }
            let full = dir + "/" + name
            if entryKind(full) == .directory {
                findPluginRoots(dir: full, depth: depth + 1, visits: &visits, into: &roots)
            }
        }
    }

    /// Paths a plugin.json names for its skills, commands, agents, hooks or MCP servers: one string
    /// or a list of strings, relative to the plugin ("./extra/skills"). A path that leaves the plugin
    /// folder (by "..", an absolute path or a link) is ignored.
    private func pluginPaths(_ value: Any?, root: String) -> [String] {
        var raw: [String] = []
        if let one = value as? String {
            raw = [one]
        } else if let many = value as? [Any] {
            raw = many.compactMap { $0 as? String }
        }
        var out: [String] = []
        for text in raw.prefix(20) {
            var relative = text
            while relative.hasPrefix("./") { relative.removeFirst(2) }
            // "./custom/commands/" and "./custom/commands" are the same folder.
            while relative.count > 1 && relative.hasSuffix("/") { relative.removeLast() }
            if relative.isEmpty || relative == "." { continue }
            if relative.split(separator: "/").contains("..") { continue }
            let full = relative.hasPrefix("/") ? relative : root + "/" + relative
            if resolvedInside(full, root: root) != nil { out.append(full) }
        }
        return out
    }

    /// A plugin's skills, commands, sub-agents, hooks and MCP servers, listed as its children. The
    /// default folders are read, and so is anything plugin.json adds (`skills`, `commands`, `agents`,
    /// `hooks`, `mcpServers`, inline or as paths). A folder or file reachable by two names is read
    /// once. Their files are covered by the security scan of the plugin itself (scanText: false).
    private func readPluginChildren(root: String, source: String, profile: ProfileRef, manifest: [String: Any]?) {
        var seen = Set<String>()
        let manifestFile = root + "/.claude-plugin/plugin.json"

        // Skills: a folder of skill folders, or (for a custom path) one skill folder.
        var skillRoots: [(dir: String, allowSelf: Bool)] = [(dir: root + "/skills", allowSelf: false)]
        for custom in pluginPaths(manifest?["skills"], root: root) {
            skillRoots.append((dir: custom, allowSelf: true))
        }
        for (dir, allowSelf) in skillRoots {
            if allowSelf && isFile(dir + "/SKILL.md") {
                if seen.insert("skill:" + resolve(dir)).inserted {
                    addSkill(folder: dir, folderName: lastComponent(dir), agent: .claude, profile: profile,
                             source: source, scanText: false)
                }
                continue
            }
            for name in sortedNames(in: dir) where !name.hasPrefix(".") {
                let folder = dir + "/" + name
                guard isFolderEntry(folder), seen.insert("skill:" + resolve(folder)).inserted else { continue }
                addSkill(folder: folder, folderName: name, agent: .claude, profile: profile, source: source,
                         scanText: false)
            }
        }

        // Commands: markdown files, nested folders give "team:review".
        for path in [root + "/commands"] + pluginPaths(manifest?["commands"], root: root) {
            if isFolderEntry(path) {
                for rel in files(under: path, fileExtension: "md", maxDepth: 6) {
                    let file = path + "/" + rel
                    guard seen.insert("file:" + resolve(file)).inserted else { continue }
                    addMarkdownItem(file: file, kind: .command, name: commandName(rel, dropping: 3),
                                    agent: .claude, profile: profile, source: source, scanText: false)
                }
            } else if path.lowercased().hasSuffix(".md"), isFile(path), seen.insert("file:" + resolve(path)).inserted {
                addMarkdownItem(file: path, kind: .command, name: String(lastComponent(path).dropLast(3)),
                                agent: .claude, profile: profile, source: source, scanText: false)
            }
        }

        // Sub-agents: markdown files directly in the folder.
        for path in [root + "/agents"] + pluginPaths(manifest?["agents"], root: root) {
            if isFolderEntry(path) {
                for name in sortedNames(in: path) where name.hasSuffix(".md") && !name.hasPrefix(".") {
                    let file = path + "/" + name
                    guard seen.insert("file:" + resolve(file)).inserted else { continue }
                    addMarkdownItem(file: file, kind: .agent, name: String(name.dropLast(3)),
                                    agent: .claude, profile: profile, source: source, scanText: false)
                }
            } else if path.lowercased().hasSuffix(".md"), isFile(path), seen.insert("file:" + resolve(path)).inserted {
                addMarkdownItem(file: path, kind: .agent, name: String(lastComponent(path).dropLast(3)),
                                agent: .claude, profile: profile, source: source, scanText: false)
            }
        }

        // Hooks: inline in plugin.json, or in hooks/hooks.json and the files plugin.json names.
        if let inline = manifest?["hooks"] as? [String: Any] {
            let hooks = (inline["hooks"] as? [String: Any]) ?? inline
            addHooks(from: hooks, agent: .claude, profile: profile, source: source, path: manifestFile)
        }
        for file in [root + "/hooks/hooks.json"] + pluginPaths(manifest?["hooks"], root: root) {
            guard seen.insert("hooks:" + resolve(file)).inserted,
                  let json = jsonObject(at: file, maxBytes: 1024 * 1024) else { continue }
            let hooks = (json["hooks"] as? [String: Any]) ?? json
            addHooks(from: hooks, agent: .claude, profile: profile, source: source, path: file)
        }

        // MCP servers: inline in plugin.json, or in .mcp.json and the files plugin.json names.
        if let inline = manifest?["mcpServers"] as? [String: Any] {
            for raw in McpConfigParser.servers(inObject: ["mcpServers": inline]) {
                addMcp(raw, agent: .claude, profile: profile, source: source, configPath: manifestFile)
            }
        }
        for file in [root + "/.mcp.json"] + pluginPaths(manifest?["mcpServers"], root: root) {
            guard seen.insert("mcp:" + resolve(file)).inserted,
                  let data = smallFileData(file, maxBytes: 1024 * 1024),
                  let servers = McpConfigParser.servers(inJSON: data, allowBareMap: true) else { continue }
            for raw in servers {
                addMcp(raw, agent: .claude, profile: profile, source: source, configPath: file)
            }
        }
    }

    // MARK: - Codex

    func readCodex(dir: String, label: String, isPrimary: Bool) {
        let ref = ProfileRef(label: label, key: LibraryPathRules.profileKey(dir: dir, home: home))
        // config.toml -> [mcp_servers.<name>]
        let configFile = dir + "/config.toml"
        if let text = readText(configFile, maxBytes: 1024 * 1024) {
            for raw in McpConfigParser.servers(inToml: TomlLite.parse(text)) {
                addMcp(raw, agent: .codex, profile: ref, source: "user", configPath: configFile)
            }
        }

        // prompts/*.md (Codex's custom commands)
        let promptsDir = dir + "/prompts"
        for name in sortedNames(in: promptsDir) where name.hasSuffix(".md") && !name.hasPrefix(".") {
            addMarkdownItem(file: promptsDir + "/" + name, kind: .command, name: String(name.dropLast(3)),
                            agent: .codex, profile: ref, source: "user", scanText: true)
        }

        // skills/**/SKILL.md. Hidden folders (such as .system, which holds the skills Codex ships
        // with) are skipped: they change with every Codex update and are not the user's own.
        var skillFolders: [String] = []
        findSkillFolders(in: dir + "/skills", depth: 0, maxDepth: 4, into: &skillFolders)
        for folder in skillFolders {
            addSkill(folder: folder, folderName: lastComponent(folder), agent: .codex, profile: ref,
                     source: "user", scanText: true)
        }

        // AGENTS.md
        if let file = instructionFile(at: dir + "/AGENTS.md", name: "AGENTS.md", agent: .codex) {
            if isPrimary {
                globalInstructionFiles.append(file)
            } else {
                addInstructionGroup(id: "codex:" + tilde(dir), title: "Codex · " + label, isGlobal: true, files: [file])
            }
        }
    }

    /// Folders that contain a SKILL.md (a skill folder is not searched further).
    private func findSkillFolders(in dir: String, depth: Int, maxDepth: Int, into out: inout [String]) {
        for name in sortedNames(in: dir) {
            if out.count >= 500 { return }
            if name.hasPrefix(".") || LibraryFileWalker.skippedNames.contains(name) { continue }
            let full = dir + "/" + name
            let kind = entryKind(full)
            if kind != .directory && kind != .symlinkDirectory { continue }
            if isFile(full + "/SKILL.md") {
                out.append(full)
            } else if depth < maxDepth && kind == .directory {
                findSkillFolders(in: full, depth: depth + 1, maxDepth: maxDepth, into: &out)
            }
        }
    }

    // MARK: - Gemini CLI

    func readGemini(paths: Paths) {
        let dir = paths.home + "/.gemini"
        guard isDirectory(dir) else { return }
        let ref = ProfileRef(label: "Default", key: ".gemini")

        // settings.json -> mcpServers
        readJSONMcpFile(dir + "/settings.json", agent: .gemini, profile: ref)

        // extensions/*/gemini-extension.json (name, version)
        let extensionsDir = dir + "/extensions"
        for name in sortedNames(in: extensionsDir) where !name.hasPrefix(".") {
            let folder = extensionsDir + "/" + name
            guard isFolderEntry(folder),
                  let manifest = jsonObject(at: folder + "/gemini-extension.json", maxBytes: 1024 * 1024) else { continue }
            let extensionName = LibraryText.shorten((manifest["name"] as? String) ?? name, limit: 80)
            var description: String? = nil
            if let text = manifest["description"] as? String { description = LibraryText.shorten(text) }
            let spec = ItemSpec(kind: .plugin, agent: .gemini, profile: ref.label, profileKey: ref.key,
                                name: extensionName, source: "user",
                                version: manifest["version"] as? String, description: description, enabled: nil)
            addPathItem(spec, at: folder, scanText: true, front: nil, mainFile: "")
        }

        // commands/**/*.toml (names only)
        let commandsDir = dir + "/commands"
        for rel in files(under: commandsDir, fileExtension: "toml", maxDepth: 6) {
            let spec = ItemSpec(kind: .command, agent: .gemini, profile: ref.label, profileKey: ref.key,
                                name: commandName(rel, dropping: 5), source: "user",
                                version: nil, description: nil, enabled: nil)
            addPathItem(spec, at: commandsDir + "/" + rel, scanText: true, front: nil, mainFile: "")
        }

        // GEMINI.md
        if let file = instructionFile(at: dir + "/GEMINI.md", name: "GEMINI.md", agent: .gemini) {
            globalInstructionFiles.append(file)
        }
    }

    // MARK: - Cursor

    func readCursor(paths: Paths) {
        readJSONMcpFile(paths.home + "/.cursor/mcp.json", agent: .cursor,
                        profile: ProfileRef(label: "Default", key: ".cursor"))
    }

    /// Gemini's settings.json and Cursor's mcp.json. Both tools accept comments in the file, which
    /// JSONSerialization does not, so a file that does not parse is tried again with the comments
    /// taken out. A missing file is simply nothing; a file that is there but cannot be read gets a note.
    private func readJSONMcpFile(_ path: String, agent: LibraryAgent, profile: ProfileRef) {
        guard fileSize(path) != nil else { return }
        guard let data = smallFileData(path, maxBytes: 4 * 1024 * 1024) else {
            notes.append("Could not read \(tilde(path)).")
            return
        }
        var parsed = McpConfigParser.servers(inJSON: data)
        if parsed == nil { parsed = McpConfigParser.servers(inJSON: JSONComments.strip(data)) }
        guard let servers = parsed else {
            notes.append("Could not read \(tilde(path)).")
            return
        }
        for raw in servers {
            addMcp(raw, agent: agent, profile: profile, source: "user", configPath: path)
        }
    }

    // MARK: - Repos Keel already knows

    func readRepo(_ repo: String) {
        guard isDirectory(repo) else { return }
        let source = "project:" + tilde(repo)
        let ref = ProfileRef(label: "Projects", key: "projects")

        let candidates: [(String, LibraryAgent)] = [("CLAUDE.md", .claude), (".claude/CLAUDE.md", .claude),
                                                    ("AGENTS.md", .codex), ("GEMINI.md", .gemini)]
        var instructionFiles: [InstructionFile] = []
        for (relative, agent) in candidates {
            if let file = instructionFile(at: repo + "/" + relative, name: relative, agent: agent) {
                instructionFiles.append(file)
            }
        }
        addInstructionGroup(id: "repo:" + tilde(repo), title: lastComponent(repo), isGlobal: false,
                            files: instructionFiles)

        let mcpFile = repo + "/.mcp.json"
        if let data = smallFileData(mcpFile, maxBytes: 1024 * 1024),
           let servers = McpConfigParser.servers(inJSON: data, allowBareMap: true) {
            for raw in servers {
                addMcp(raw, agent: .claude, profile: ref, source: source, configPath: mcpFile)
            }
        }

        let skillsDir = repo + "/.claude/skills"
        for name in sortedNames(in: skillsDir) where !name.hasPrefix(".") {
            let folder = skillsDir + "/" + name
            if isFolderEntry(folder) {
                addSkill(folder: folder, folderName: name, agent: .claude, profile: ref, source: source,
                         scanText: true)
            }
        }

        // Codex also reads `<repo>/.agents/skills`; Global skills lists those folders as project skills too.
        let agentsDir = repo + "/.agents/skills"
        for name in sortedNames(in: agentsDir) where !name.hasPrefix(".") {
            let folder = agentsDir + "/" + name
            if isFolderEntry(folder) {
                addSkill(folder: folder, folderName: name, agent: .codex, profile: ref, source: source,
                         scanText: true)
            }
        }
    }
}
