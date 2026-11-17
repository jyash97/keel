// AskSummariser.swift
// Layer: KeelCore / Ask / rules (pure: values in, values out).
// Turns the tool name and tool input of a permission request into a plain summary:
//   Bash / Codex shell        -> "wants to run" + the command (cut to 300 characters, monospaced)
//   Edit, Write, MultiEdit,   -> "wants to edit <file name>" + the path relative to the folder
//   NotebookEdit, apply_patch
//   WebFetch                  -> "wants to fetch" + the URL's host
//   WebSearch                 -> "wants to search the web" + the query
//   mcp__<server>__<tool>     -> "wants to use" + "<server>: <tool>"
//   anything else             -> "wants to use" + the tool name
//   AskUserQuestion           -> "is asking you a question" (never answerable from Keel)
// The text is cleaned first: control characters and the invisible characters that reverse text direction
// are dropped, so a command cannot hide what it does. Nothing here reads a file or the clock.
import Foundation

public enum AskSummariser {
    /// The most characters of a command that are shown.
    public static let commandLimit = 300
    /// The most characters a notification body may hold for Allow to be offered there (see `AskSummary.fitsNotification`).
    public static let notificationLimit = 120

    public static func summary(toolName: String, toolInput: [String: Any], cwd: String?) -> AskSummary {
        let name = toolName.trimmingCharacters(in: .whitespacesAndNewlines)

        if name == "AskUserQuestion" {
            return AskSummary(kind: .question, action: "is asking you a question", detail: "", monospaced: false,
                              fitsNotification: false)
        }
        if let parts = mcpParts(name) {
            return plain(kind: .mcp, action: "wants to use", detail: "\(parts.server): \(parts.tool)")
        }
        let lower = name.lowercased()
        if lower == "applypatch" || lower == "apply_patch" {
            return patch(toolInput, cwd: cwd)
        }
        if editNames.contains(lower) {
            let path = firstString(toolInput, ["file_path", "notebook_path", "path"])
            return edit(path: path, cwd: cwd, more: 0)
        }
        if lower == "webfetch" {
            let url = firstString(toolInput, ["url"]) ?? ""
            let host = URL(string: url.trimmingCharacters(in: .whitespacesAndNewlines))?.host
            return plain(kind: .web, action: "wants to fetch", detail: host ?? singleLine(url))
        }
        if lower == "websearch" {
            let query = firstString(toolInput, ["query"]) ?? ""
            return plain(kind: .web, action: "wants to search the web", detail: singleLine(query))
        }
        if shellNames.contains(lower) || commandText(toolInput) != nil {
            return run(commandText(toolInput) ?? "")
        }
        return plain(kind: .other, action: "wants to use", detail: singleLine(name.isEmpty ? "a tool" : name))
    }

    // MARK: - The parts

    private static let editNames: Set<String> = ["edit", "write", "multiedit", "notebookedit"]
    private static let shellNames: Set<String> = ["bash", "shell", "local_shell", "exec_command", "container.exec",
                                                  "shell_command", "unified_exec", "exec"]

    /// `mcp__github__create_issue` -> ("github", "create_issue"). nil for any other name.
    static func mcpParts(_ name: String) -> (server: String, tool: String)? {
        guard name.hasPrefix("mcp__") else { return nil }
        let parts = name.components(separatedBy: "__")
        guard parts.count >= 3, !parts[1].isEmpty else { return nil }
        let tool = parts[2...].joined(separator: "__")
        guard !tool.isEmpty else { return nil }
        return (parts[1], tool)
    }

    private static func run(_ raw: String) -> AskSummary {
        let text = clean(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        let shown = text.count > commandLimit ? String(text.prefix(commandLimit)) + "\u{2026}" : text
        return AskSummary(kind: .run, action: "wants to run", detail: shown, monospaced: true,
                          fitsNotification: fits(text))
    }

    private static func edit(path: String?, cwd: String?, more: Int) -> AskSummary {
        guard let raw = path, !singleLine(raw).isEmpty else {
            return AskSummary(kind: .edit, action: "wants to edit a file", detail: "", monospaced: false,
                              fitsNotification: false)
        }
        let full = singleLine(raw)
        let fileName = URL(fileURLWithPath: full).lastPathComponent
        var detail = relativePath(full, cwd: cwd)
        if more > 0 { detail += " and \(more) more" }
        return AskSummary(kind: .edit, action: "wants to edit \(fileName)", detail: detail, monospaced: false,
                          fitsNotification: fits(detail))
    }

    /// Codex's apply_patch: the patch text names its files on "*** Add File:", "*** Update File:" and
    /// "*** Delete File:" lines. The first one is named, the others counted.
    private static func patch(_ input: [String: Any], cwd: String?) -> AskSummary {
        var texts: [String] = []
        for key in ["command", "cmd", "input", "patch", "diff"] {
            if let text = input[key] as? String { texts.append(text) }
            if let list = input[key] as? [Any] { texts += list.compactMap { $0 as? String } }
        }
        var files: [String] = []
        for text in texts {
            for line in text.components(separatedBy: "\n") {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                for marker in ["*** Add File: ", "*** Update File: ", "*** Delete File: "] where trimmed.hasPrefix(marker) {
                    let file = String(trimmed.dropFirst(marker.count)).trimmingCharacters(in: .whitespaces)
                    if !file.isEmpty { files.append(file) }
                }
            }
        }
        guard let first = files.first else { return edit(path: nil, cwd: cwd, more: 0) }
        return edit(path: first, cwd: cwd, more: files.count - 1)
    }

    private static func plain(kind: AskKind, action: String, detail: String) -> AskSummary {
        AskSummary(kind: kind, action: action, detail: detail, monospaced: false, fitsNotification: fits(detail))
    }

    // MARK: - Text helpers

    /// True when `text` is not empty, has no line break and has at most `notificationLimit` characters.
    static func fits(_ text: String) -> Bool {
        !text.isEmpty && !text.contains("\n") && text.count <= notificationLimit
    }

    /// The command of a shell tool: `command` (or `cmd`), a string or a list of words. A list like
    /// ["bash", "-lc", "ls -la"] shows the script, the part that actually runs.
    static func commandText(_ input: [String: Any]) -> String? {
        for key in ["command", "cmd"] {
            if let text = input[key] as? String { return text }
            if let list = input[key] as? [Any] {
                let words = list.compactMap { $0 as? String }
                if words.isEmpty { continue }
                if words.count >= 3, words[1].hasPrefix("-"), words[1].contains("c") {
                    return words[2...].joined(separator: " ")
                }
                return words.joined(separator: " ")
            }
        }
        return nil
    }

    private static func firstString(_ input: [String: Any], _ keys: [String]) -> String? {
        for key in keys {
            if let text = input[key] as? String, !text.isEmpty { return text }
        }
        return nil
    }

    /// `path` relative to `cwd` when it lies inside it; otherwise as it is.
    static func relativePath(_ path: String, cwd: String?) -> String {
        guard let cwd = cwd, !cwd.isEmpty else { return path }
        let base = cwd.hasSuffix("/") ? cwd : cwd + "/"
        return path.hasPrefix(base) ? String(path.dropFirst(base.count)) : path
    }

    /// Cleaned text on one line (line breaks become spaces), trimmed.
    static func singleLine(_ text: String) -> String {
        clean(text).replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Drops control characters (line breaks stay, a tab becomes a space) and the characters that reverse or
    /// isolate text direction (U+200E, U+200F, U+202A to U+202E, U+2066 to U+2069).
    static func clean(_ text: String) -> String {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        var out = ""
        for scalar in normalized.unicodeScalars {
            switch scalar.value {
            case 0x0A, 0x0D: out.append("\n")
            case 0x09: out.append(" ")
            case 0x00...0x1F, 0x7F: continue
            case 0x200E, 0x200F, 0x202A...0x202E, 0x2066...0x2069: continue
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out
    }
}
