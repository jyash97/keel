// McpConfigParser.swift
// Layer: KeelCore / Library (pure rules).
// Pulls MCP server entries out of the config files the agents use, keeping only what the Library
// needs: the server name, how it is started, and the NAMES of its environment variables.
//
//   Claude Code   ~/.claude.json  ->  "mcpServers" and "projects" -> <path> -> "mcpServers"
//   Claude Code   .mcp.json       ->  "mcpServers" (or a plain map of servers, as plugins write it)
//   Gemini, Cursor settings.json / mcp.json  ->  "mcpServers"
//   Codex         config.toml     ->  [mcp_servers.<name>] tables (through TomlLite)
//   Claude plugin plugin.json     ->  an inline "mcpServers" object (see `servers(inObject:)`)
//
// Privacy: `~/.claude.json` is a big file that also holds project history. ClaudeJSONSlicer copies
// out only the `mcpServers` objects (no tree of the history is ever built), they are parsed in
// memory and dropped when the function returns.
// Environment VALUES and HTTP header values are never copied anywhere; only the NAMES of
// environment variables are kept (for Codex that includes the variable named by
// `bearer_token_env_var`, the variables listed in `env_vars` and the variable names that
// `env_http_headers` maps headers to: they are names, not secrets).
import Foundation

/// Where a server was configured.
public enum McpScope: Equatable {
    /// For this user, in every folder.
    case user
    /// Only for one project folder (the path as Claude Code wrote it).
    case project(String)
}

/// One server as found in a config file. The raw `args` are used for the security rules and are
/// then dropped; only the masked command line (LibraryRedaction) is stored in a LibraryItem.
public struct RawMcpServer: Equatable {
    public var name: String
    public var scope: McpScope
    public var command: String?
    public var args: [String]
    public var url: String?
    /// "stdio", "http", "sse" when the file says so.
    public var transport: String?
    /// Names only, sorted.
    public var envKeys: [String]

    public init(name: String, scope: McpScope = .user, command: String? = nil, args: [String] = [],
                url: String? = nil, transport: String? = nil, envKeys: [String] = []) {
        self.name = name
        self.scope = scope
        self.command = command
        self.args = args
        self.url = url
        self.transport = transport
        self.envKeys = envKeys
    }
}

public enum McpConfigParser {
    /// Files bigger than this are not read at all (the caller adds a note).
    public static let maxFileBytes = 64 * 1024 * 1024
    /// The fallback that parses a whole file into Foundation objects (tens of times the file's size in
    /// memory) is used only for files up to this size. A bigger file the slicer cannot walk gives no servers.
    public static let fullParseMaxBytes = 2 * 1024 * 1024

    // MARK: - JSON files

    /// `~/.claude.json`: the user-level servers and the project-level ones. Nil when the data is
    /// not a JSON object (or looks cut off, as when Claude Code is rewriting it right now). Nothing
    /// else from the file is returned.
    ///
    /// Strategy: a file without the text "mcpServers" at all is answered at once with no servers.
    /// Otherwise ClaudeJSONSlicer copies out just the `mcpServers` objects and only those small
    /// pieces are parsed. If the slicer meets something it does not understand, the whole file is
    /// parsed the ordinary way (which also fails for a broken file), but only up to `fullParseMaxBytes`
    /// (2 MB); a bigger file the slicer gives up on returns nil (unreadable), never a silent empty list.
    public static func claudeJSONServers(_ data: Data) -> [RawMcpServer]? {
        guard ClaudeJSONSlicer.looksLikeCompleteObject(data) else { return nil }
        // No `"mcpServers"` key anywhere (the usual case for a profile that never added a server):
        // nothing to read, and the big file is not parsed at all.
        if data.range(of: Data("\"mcpServers\"".utf8)) == nil { return [] }
        guard let slices = ClaudeJSONSlicer.slices(in: data) else {
            // The slicer did not understand the file. A small one is parsed the ordinary way; a big one is
            // not turned into a whole tree of objects: nil, so the caller keeps what it knew and says the
            // file could not be read (an empty list would silently hide the servers).
            return data.count <= fullParseMaxBytes ? fullParseServers(data) : nil
        }
        var result: [RawMcpServer] = []
        for slice in slices {
            guard let object = (try? JSONSerialization.jsonObject(with: slice.data, options: [])) as? [String: Any] else {
                // A piece that is not JSON: the file is damaged or half written.
                return nil
            }
            result.append(contentsOf: servers(in: object, scope: slice.scope))
        }
        return result
    }

    /// The straightforward way: parse everything, then pick the two places. Used when the slicer
    /// gives up.
    static func fullParseServers(_ data: Data) -> [RawMcpServer]? {
        guard let object = try? JSONSerialization.jsonObject(with: data, options: []),
              let root = object as? [String: Any] else { return nil }
        var result: [RawMcpServer] = []
        if let user = root["mcpServers"] as? [String: Any] {
            result.append(contentsOf: servers(in: user, scope: .user))
        }
        if let projects = root["projects"] as? [String: Any] {
            for path in projects.keys.sorted() {
                guard let project = projects[path] as? [String: Any],
                      let map = project["mcpServers"] as? [String: Any] else { continue }
                result.append(contentsOf: servers(in: map, scope: .project(path)))
            }
        }
        return result
    }

    /// A small file with an `mcpServers` object (Gemini settings.json, Cursor mcp.json, a repo's
    /// .mcp.json). With `allowBareMap` a file that is itself a map of servers also works (the form
    /// some Claude Code plugins use). Nil when the data is not a JSON object.
    public static func servers(inJSON data: Data, allowBareMap: Bool = false) -> [RawMcpServer]? {
        guard let object = try? JSONSerialization.jsonObject(with: data, options: []),
              let root = object as? [String: Any] else { return nil }
        if let map = root["mcpServers"] as? [String: Any] {
            return servers(in: map, scope: .user)
        }
        if allowBareMap {
            return servers(in: serverLikeEntries(of: root), scope: .user)
        }
        return []
    }

    /// An already parsed object: either `{ "mcpServers": { … } }` or a plain map of servers. This is
    /// what a Claude plugin's plugin.json holds when it lists its servers inline.
    public static func servers(inObject object: [String: Any]) -> [RawMcpServer] {
        if let map = object["mcpServers"] as? [String: Any] {
            return servers(in: map, scope: .user)
        }
        return servers(in: serverLikeEntries(of: object), scope: .user)
    }

    /// Only the entries that look like a server (they have a command or an address).
    private static func serverLikeEntries(of root: [String: Any]) -> [String: Any] {
        var filtered: [String: Any] = [:]
        for (name, value) in root {
            if let dict = value as? [String: Any],
               dict["command"] != nil || dict["url"] != nil || dict["httpUrl"] != nil {
                filtered[name] = dict
            }
        }
        return filtered
    }

    private static func servers(in map: [String: Any], scope: McpScope) -> [RawMcpServer] {
        var result: [RawMcpServer] = []
        for name in map.keys.sorted() {
            guard let dict = map[name] as? [String: Any] else { continue }
            var envKeys: [String] = []
            if let env = dict["env"] as? [String: Any] { envKeys = env.keys.sorted() }
            var args: [String] = []
            if let list = dict["args"] as? [Any] {
                for entry in list {
                    if let s = entry as? String {
                        args.append(s)
                    } else if let n = entry as? NSNumber {
                        args.append(n.stringValue)
                    }
                }
            }
            // Gemini CLI writes a streamable HTTP server as `httpUrl` (and an SSE one as `url`).
            let httpUrl = dict["httpUrl"] as? String
            let address = (dict["url"] as? String) ?? httpUrl ?? (dict["serverUrl"] as? String)
            let transport = (dict["type"] as? String) ?? (httpUrl != nil ? "http" : nil)
            result.append(RawMcpServer(name: name, scope: scope,
                                       command: dict["command"] as? String,
                                       args: args,
                                       url: address,
                                       transport: transport,
                                       envKeys: envKeys))
        }
        return result
    }

    // MARK: - Codex config.toml

    /// The `[mcp_servers.<name>]` tables of a parsed config.toml.
    public static func servers(inToml doc: TomlDocument) -> [RawMcpServer] {
        var result: [RawMcpServer] = []
        for name in doc.childNames(of: ["mcp_servers"]) {
            let table = doc.table(["mcp_servers", name]) ?? [:]
            var command: String? = nil
            if case .string(let s)? = table["command"] { command = s }
            var url: String? = nil
            if case .string(let s)? = table["url"] { url = s }
            var args: [String] = []
            if case .array(let list)? = table["args"] { args = list }

            // Names only: the env table's keys, the variable named by `bearer_token_env_var`, the
            // `env_vars` list, and the variable names `env_http_headers` maps headers to. The
            // values of `env` and every `http_headers` value are never read.
            var names = Set<String>()
            if case .table(let inline)? = table["env"] { names.formUnion(inline.keys) }
            if let envTable = doc.table(["mcp_servers", name, "env"]) { names.formUnion(envTable.keys) }
            if case .string(let variable)? = table["bearer_token_env_var"], !variable.isEmpty {
                names.insert(variable)
            }
            if case .array(let list)? = table["env_vars"] {
                for variable in list where !variable.isEmpty { names.insert(variable) }
            }
            if case .table(let headers)? = table["env_http_headers"] {
                for value in headers.values {
                    if case .string(let variable) = value, !variable.isEmpty { names.insert(variable) }
                }
            }
            if let headerTable = doc.table(["mcp_servers", name, "env_http_headers"]) {
                for value in headerTable.values {
                    if case .string(let variable) = value, !variable.isEmpty { names.insert(variable) }
                }
            }
            let envKeys = names.sorted()
            result.append(RawMcpServer(name: name, scope: .user, command: command, args: args, url: url,
                                       transport: nil, envKeys: envKeys))
        }
        return result
    }
}
