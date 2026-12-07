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
// Only a shell command and a web search are shown whole (the command, the query). For the others the summary names
// part of the request (the file, not the change; the site, not the address; the tool, not what it is given) and is
// marked `partial`: Allow is never offered for those from Keel, only Deny and "Answer in terminal".
// Characters that do not show on screen (control characters such as the escape that starts an ANSI colour code,
// zero-width and text-direction characters such as U+202E, other invisible format characters and unusual spaces) are
// never dropped silently: each is shown as a marker such as "<U+202E>" and the summary says so
// (`hiddenCharacters`), so a command cannot hide what it does. A line break stays, a tab becomes a space. A summary
// that was cut (`cut`) or has hidden characters is never allowed from Keel (`AskRules.canAllowInKeel`).
// Nothing here reads a file or the clock.
import Foundation

public enum AskSummariser {
    /// The most characters of a command that are shown.
    public static let commandLimit = 300
    /// The most characters a notification body may hold for Allow to be offered there (see `AskSummary.fitsNotification`).
    public static let notificationLimit = 120
    /// Put after a command that was cut.
    public static let ellipsis = "\u{2026}"

    public static func summary(toolName: String, toolInput: [String: Any], cwd: String?) -> AskSummary {
        let name = toolName.trimmingCharacters(in: .whitespacesAndNewlines)

        if name == "AskUserQuestion" {
            return AskSummary(kind: .question, action: "is asking you a question", detail: "", monospaced: false,
                              fitsNotification: false)
        }
        if let parts = mcpParts(name) {
            return plain(kind: .mcp, action: "wants to use", raw: "\(parts.server): \(parts.tool)", partial: true)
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
            return plain(kind: .web, action: "wants to fetch", raw: host ?? url, partial: true)
        }
        if lower == "websearch" {
            let query = firstString(toolInput, ["query"]) ?? ""
            return plain(kind: .web, action: "wants to search the web", raw: query)
        }
        if shellNames.contains(lower) || commandText(toolInput) != nil {
            // A tool Keel does not know that has a `command`: the command is shown, but what else the tool does with
            // its input is not, so it is only part of the request.
            return run(commandText(toolInput) ?? "", partial: !shellNames.contains(lower))
        }
        return plain(kind: .other, action: "wants to use", raw: name.isEmpty ? "a tool" : name, partial: true)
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

    private static func run(_ raw: String, partial: Bool = false) -> AskSummary {
        let marked = visible(raw)
        let text = marked.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let cut = text.count > commandLimit
        let shown = cut ? String(text.prefix(commandLimit)) + ellipsis : text
        return AskSummary(kind: .run, action: "wants to run", detail: shown, monospaced: true,
                          fitsNotification: fits(text), cut: cut, hiddenCharacters: marked.hidden, partial: partial)
    }

    private static func edit(path: String?, cwd: String?, more: Int) -> AskSummary {
        guard let raw = path, !singleLine(raw).isEmpty else {
            return AskSummary(kind: .edit, action: "wants to edit a file", detail: "", monospaced: false,
                              fitsNotification: false, partial: true)
        }
        let full = line(raw)
        let fileName = URL(fileURLWithPath: full.text).lastPathComponent
        var detail = relativePath(full.text, cwd: cwd)
        if more > 0 { detail += " and \(more) more" }
        return AskSummary(kind: .edit, action: "wants to edit \(fileName)", detail: detail, monospaced: false,
                          fitsNotification: fits(detail), hiddenCharacters: full.hidden, partial: true)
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

    /// A summary whose detail is `raw` on one line (hidden characters marked). `partial`: the detail is only part of
    /// the request.
    private static func plain(kind: AskKind, action: String, raw: String, partial: Bool = false) -> AskSummary {
        let shown = line(raw)
        return AskSummary(kind: kind, action: action, detail: shown.text, monospaced: false,
                          fitsNotification: fits(shown.text), hiddenCharacters: shown.hidden, partial: partial)
    }

    // MARK: - Text helpers

    /// True when `text` is not empty, has no line break and has at most `notificationLimit` characters.
    static func fits(_ text: String) -> Bool {
        !text.isEmpty && !text.contains("\n") && text.count <= notificationLimit
    }

    /// The command of a shell tool: `command` (or `cmd`), a string or a list of words. A list like
    /// ["bash", "-lc", "ls -la"] shows the script, the part that actually runs; only a real shell (sh, bash, zsh ...)
    /// is dropped that way, so a list such as ["curl", "-c", "jar", "https://..."] is shown whole. Other lists are shown
    /// as a shell would read them: a word with a space or another special character is in single quotes, so
    /// ["rm", "-rf", "a b"] is never shown as if it named two folders.
    static func commandText(_ input: [String: Any]) -> String? {
        for key in ["command", "cmd"] {
            if let text = input[key] as? String { return text }
            if let list = input[key] as? [Any] {
                let words = list.compactMap { $0 as? String }
                if words.isEmpty { continue }
                if words.count >= 3, isShell(words[0]), words[1].hasPrefix("-"), words[1].contains("c") {
                    // The words after the script are its $0, $1 ...: shown after it, quoted.
                    return ([words[2]] + words[3...].map(shellQuoted)).joined(separator: " ")
                }
                return words.map(shellQuoted).joined(separator: " ")
            }
        }
        return nil
    }

    /// The shells whose `-c` / `-lc` runs the next word as a script.
    private static let shells: Set<String> = ["sh", "bash", "zsh", "dash", "ksh", "mksh", "fish"]

    static func isShell(_ word: String) -> Bool {
        shells.contains(URL(fileURLWithPath: word).lastPathComponent)
    }

    /// A word as a shell reads it: as it is when it has only letters, digits and `@%+=:,./_-`, otherwise in single quotes.
    static func shellQuoted(_ word: String) -> String {
        let safe = !word.isEmpty && word.unicodeScalars.allSatisfy { scalar in
            switch scalar.value {
            case 0x30...0x39, 0x41...0x5A, 0x61...0x7A: return true
            default: return "@%+=:,./_-".unicodeScalars.contains(scalar)
            }
        }
        return safe ? word : "'" + word.replacingOccurrences(of: "'", with: "'\\''") + "'"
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

    /// Cleaned text on one line (line breaks become spaces), trimmed; hidden characters are marked.
    static func singleLine(_ text: String) -> String {
        line(text).text
    }

    /// `singleLine`, and whether the text had hidden characters.
    static func line(_ text: String) -> (text: String, hidden: Bool) {
        let marked = visible(text)
        let one = marked.text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return (one, marked.hidden)
    }

    /// The text as Keel shows it: `visible(text).text`.
    static func clean(_ text: String) -> String {
        visible(text).text
    }

    /// The text with every character that does not show on screen replaced by a visible marker ("<U+202E>"), and
    /// whether there was any. A line break stays and a tab becomes a space; a carriage return is marked too (a
    /// terminal uses it to write over what came before).
    static func visible(_ text: String) -> (text: String, hidden: Bool) {
        var out = ""
        var hidden = false
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x0A: out.append("\n")
            case 0x09: out.append(" ")
            default:
                if isHidden(scalar) {
                    hidden = true
                    out += marker(scalar)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return (out, hidden)
    }

    /// True for a character that does not show on screen, or shows as something it is not: control characters (C0
    /// such as ESC and CR, DEL, C1 such as the one-byte CSI), the line and paragraph separators, the default-ignorable
    /// characters (zero-width spaces and joiners, the text-direction marks, embeddings, overrides and isolates such
    /// as U+202E, the byte order mark, the soft hyphen, variation selectors, tag characters, Hangul fillers), any
    /// other format character, private-use and unassigned code points, and every space other than the plain one.
    /// A line break and a tab are handled before this is asked.
    static func isHidden(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x00...0x1F, 0x7F...0x9F, 0x2028, 0x2029: return true
        default: break
        }
        let properties = scalar.properties
        if properties.isDefaultIgnorableCodePoint { return true }
        switch properties.generalCategory {
        case .format, .control, .privateUse, .unassigned, .surrogate:
            return true
        case .spaceSeparator:
            return scalar.value != 0x20
        default:
            return false
        }
    }

    /// "<U+202E>": what is shown in place of a hidden character (at least four hex digits, upper case).
    static func marker(_ scalar: Unicode.Scalar) -> String {
        let hex = String(scalar.value, radix: 16, uppercase: true)
        return "<U+" + String(repeating: "0", count: max(0, 4 - hex.count)) + hex + ">"
    }

    /// True when the text holds a marker of a hidden character ("<U+" with 4 to 6 hex digits and ">"). A command
    /// that has such text of its own counts too: Keel then also does not offer Allow, which is the safe side.
    public static func containsMarker(_ text: String) -> Bool {
        var rest = Substring(text)
        while let start = rest.range(of: "<U+") {
            let after = rest[start.upperBound...]
            let hex = after.prefix(while: { $0.isHexDigit })
            if (4...6).contains(hex.count), after.dropFirst(hex.count).first == ">" { return true }
            rest = after
        }
        return false
    }
}
