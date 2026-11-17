// OriginResolver.swift
// Layer: KeelCore / Leftovers / rules (pure).
// "Who started this process?" Leftovers are grouped by the answer: "Claude Code · dunder",
// "Cursor", "Terminal" ... Two sources:
//   1. the live parent chain (best: names the agent session and its folder), remembered while the
//      parents are alive;
//   2. environment hints read once (TERM_PROGRAM etc.) for processes first seen already orphaned.
import Foundation

public enum OriginResolver {
    public static let unknown = "Unknown origin"
    /// The origin of a process the Codex background service started (an MCP server, a command).
    public static let codexService = "Codex helper"

    /// Origin from the environment variables Keel keeps (see ProcArgsParser.defaultEnvKeys).
    public static func fromEnv(_ env: [String: String]) -> String? {
        if env["CLAUDECODE"] == "1" { return "Claude Code" }
        let bundleId = (env["__CFBundleIdentifier"] ?? "").lowercased()
        switch env["TERM_PROGRAM"] ?? "" {
        case "vscode":
            // Cursor is built on VS Code and sets the same TERM_PROGRAM; its bundle id contains "todesktop".
            return bundleId.contains("todesktop") ? "Cursor" : "VS Code or Cursor"
        case "Apple_Terminal": return "Terminal"
        case "iTerm.app": return "iTerm2"
        case "ghostty": return "Ghostty"
        case "WarpTerminal": return "Warp"
        default: break
        }
        if env["VSCODE_PID"] != nil { return bundleId.contains("todesktop") ? "Cursor" : "VS Code or Cursor" }
        return nil
    }

    /// Origin from a live parent chain (nearest parent first): the nearest agent root wins
    /// ("Claude Code · dunder"), otherwise the nearest GUI app ("Cursor"). The Codex background
    /// service is a boundary: a process below it belongs to the service ("Codex background
    /// service"), even though the service is itself a child of the terminal session that started it.
    public static func fromChain(_ chain: [ProcInfo]) -> String? {
        for item in chain {
            if item.kind == .codexAppServer { return codexService }
            if item.kind.isAgent {
                let folder = (item.cwd.map { URL(fileURLWithPath: $0).lastPathComponent }) ?? ""
                if folder.isEmpty || folder == "/" { return item.kind.label }
                return "\(item.kind.label) · \(folder)"
            }
        }
        if let app = chain.first(where: { $0.path.contains(".app/Contents/MacOS/") }) {
            return app.bundleName
        }
        return nil
    }

    /// Nearest agent root in the chain, if any. nil when the Codex background service comes first:
    /// what the service started does not belong to the session that happened to start the service.
    public static func agentRoot(in chain: [ProcInfo]) -> ProcInfo? {
        for item in chain {
            if item.kind == .codexAppServer { return nil }
            if item.kind.isAgent { return item }
        }
        return nil
    }
}
