// BackupFilters.swift
// Layer: KeelCore / Core / rules (pure: bytes in, bytes out).
// A backup must never hold a key, a token or a conversation, but some of the files it saves can: settings.json and
// Codex's hooks.json (`env`), ~/.claude.json (the prompt history of every project, MCP servers' `env` and `headers`,
// `primaryApiKey`) and Codex's config.toml (MCP servers' env, bearer tokens). Each filter here REPLACES a secret
// value with "<removed by Keel: secret>" (so the file keeps its shape and a person sees where a value goes back)
// and says, by NAME only, what it replaced. A value is never looked at, only the name it sits under:
//   - jsonSecrets (settings.json, hooks.json): every value under an `env` object whose name looks secret, and every
//     header value under `headers` / `http_headers`, at any depth. `apiKeyHelper` and the other *Helper entries are
//     commands, not keys, and are kept;
//   - claudeState (.claude.json): every `projects.*.history` removed, then the same as jsonSecrets, plus every
//     string under `primaryApiKey` and `customApiKeyResponses`;
//   - codexConfig (config.toml): a line whose key name looks secret, or any key of an `http_headers` / `headers`
//     table, gets the placeholder as its value (also inside an inline table); every other line is kept byte for byte. A file Keel cannot follow to the end is left out
//     rather than guessed at.
// A file a filter does not change is saved byte for byte; one it changes keeps its layout everywhere else (key order,
// spacing: UserFileJSON). A JSON file that does not parse is left out (Keel cannot check it), with the reason. Shell startup files are never copied at all (BackupRules: a fingerprint only).
import Foundation

/// What a filter made of a file.
public struct BackupFiltered: Equatable {
    /// The bytes to save, or nil when the file is left out (then `note` says why).
    public var data: Data?
    /// What was replaced or left out, by name; nil when the file is saved exactly as it was.
    public var note: String?

    public init(data: Data?, note: String?) {
        self.data = data
        self.note = note
    }
}

public enum BackupFilters {
    /// The value a secret is replaced with.
    public static let placeholder = "<removed by Keel: secret>"

    public static func apply(_ filter: BackupFilter, to data: Data) -> BackupFiltered {
        switch filter {
        case .none: return BackupFiltered(data: data, note: nil)
        case .jsonSecrets: return jsonSecrets(data)
        case .claudeState: return claudeState(data)
        case .codexConfig: return codexConfig(data)
        }
    }

    // MARK: - Secret names

    /// Parts that make a name look secret, in any letter case.
    private static let secretParts = ["KEY", "TOKEN", "SECRET", "PASSWORD", "PASSWD", "AUTH", "CREDENTIAL"]
    /// Prefixes of variables whose values are often keys or key-like endpoints.
    private static let secretPrefixes = ["ANTHROPIC_", "OPENAI_", "AWS_"]

    /// True when a variable or key name looks like it holds a secret ("OPENAI_API_KEY", "GH_TOKEN",
    /// "Authorization", "ANTHROPIC_BASE_URL"). Looks at the name only; a harmless name that matches only costs a
    /// value in the backup, never a leak.
    public static func isSecretName(_ name: String) -> Bool {
        let upper = name.uppercased()
        if secretPrefixes.contains(where: { upper.hasPrefix($0) }) { return true }
        return secretParts.contains { upper.contains($0) }
    }

    /// True for a table of HTTP headers ("headers", "http_headers"): every value in it is replaced, whatever its
    /// name (an MCP server's `Cookie` or `X-Session` header is as secret as `Authorization`).
    static func isHeaderTable(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower == "headers" || lower == "http_headers"
    }

    // MARK: - JSON (settings.json, hooks.json)

    static func jsonSecrets(_ data: Data) -> BackupFiltered {
        if isBlank(data) { return BackupFiltered(data: data, note: nil) }
        guard let object = jsonDictionary(data) else { return notJSON }
        var replaced: [String] = []
        let out = redacted(object, path: "", parent: nil, replaced: &replaced)
        if replaced.isEmpty { return BackupFiltered(data: data, note: nil) }
        guard let dictionary = out as? [String: Any], let saved = jsonData(dictionary, like: data) else { return couldNotWrite }
        return BackupFiltered(data: saved, note: replacedNote(replaced))
    }

    /// `value` with every secret under an `env` object and every header value replaced. `parent` is the key the
    /// value sits under; `path` names it for the note ("mcpServers.github.env.GITHUB_TOKEN").
    static func redacted(_ value: Any, path: String, parent: String?, replaced: inout [String]) -> Any {
        if let dictionary = value as? [String: Any] {
            let lowerParent = parent?.lowercased()
            let isEnv = lowerParent == "env"
            let isHeaders = lowerParent == "headers" || lowerParent == "http_headers"
            var out: [String: Any] = [:]
            for key in dictionary.keys.sorted() {
                guard let child = dictionary[key] else { continue }
                let childPath = path.isEmpty ? key : path + "." + key
                if isHeaders || (isEnv && isSecretName(key)) {
                    let (safe, changed) = stringsReplaced(child)
                    out[key] = safe
                    if changed { replaced.append(childPath) }
                } else {
                    out[key] = redacted(child, path: childPath, parent: key, replaced: &replaced)
                }
            }
            return out
        }
        if let array = value as? [Any] {
            return array.map { redacted($0, path: path, parent: nil, replaced: &replaced) }
        }
        return value
    }

    /// `value` with every string in it (at any depth) replaced by the placeholder, and whether anything was.
    /// Numbers and booleans stay: they are flags and counts, not keys.
    static func stringsReplaced(_ value: Any) -> (Any, Bool) {
        if let text = value as? String {
            return text == placeholder ? (text, false) : (placeholder, true)
        }
        if let dictionary = value as? [String: Any] {
            var out: [String: Any] = [:]
            var changed = false
            for (key, child) in dictionary {
                let (safe, didChange) = stringsReplaced(child)
                out[key] = safe
                changed = changed || didChange
            }
            return (out, changed)
        }
        if let array = value as? [Any] {
            var changed = false
            let out = array.map { (child: Any) -> Any in
                let (safe, didChange) = stringsReplaced(child)
                changed = changed || didChange
                return safe
            }
            return (out, changed)
        }
        return (value, false)
    }

    // MARK: - .claude.json

    /// Top-level entries of .claude.json that hold a key, or the last characters of keys.
    private static let claudeStateSecretKeys = ["primaryApiKey", "customApiKeyResponses"]

    static func claudeState(_ data: Data) -> BackupFiltered {
        if isBlank(data) { return BackupFiltered(data: data, note: nil) }
        guard let state = jsonDictionary(data) else { return notJSON }
        var out = state
        var historyCount = 0
        if var projects = out["projects"] as? [String: Any] {
            for (key, value) in projects {
                guard var project = value as? [String: Any] else { continue }
                if project.removeValue(forKey: "history") != nil {
                    historyCount += 1
                    projects[key] = project
                }
            }
            out["projects"] = projects
        }
        var replaced: [String] = []
        for key in claudeStateSecretKeys {
            guard let value = out[key] else { continue }
            let (safe, changed) = stringsReplaced(value)
            out[key] = safe
            if changed { replaced.append(key) }
        }
        let cleaned = redacted(out, path: "", parent: nil, replaced: &replaced)
        if historyCount == 0 && replaced.isEmpty { return BackupFiltered(data: data, note: nil) }
        guard let dictionary = cleaned as? [String: Any], let saved = jsonData(dictionary, like: data) else { return couldNotWrite }
        var parts: [String] = []
        if historyCount > 0 {
            parts.append("Saved without the prompt history of \(historyCount) \(historyCount == 1 ? "project" : "projects").")
        }
        if !replaced.isEmpty { parts.append(replacedNote(replaced)) }
        return BackupFiltered(data: saved, note: parts.joined(separator: " "))
    }

    // MARK: - config.toml

    /// A multi-line value that started on an earlier line: a string (closed by its delimiter) or an array (closed
    /// when the brackets are balanced), and whether its lines are left out with the secret key that started it.
    private enum Continuation {
        case string(delimiter: String, drop: Bool)
        case brackets(depth: Int, drop: Bool)
    }

    static func codexConfig(_ data: Data) -> BackupFiltered {
        guard let text = String(data: data, encoding: .utf8) else { return notText }
        var kept: [String] = []
        var replaced: [String] = []
        var table = ""
        var continuation: Continuation? = nil
        for line in text.components(separatedBy: "\n") {
            if let open = continuation {
                switch open {
                case .string(let delimiter, let drop):
                    if !drop { kept.append(line) }
                    if line.contains(delimiter) { continuation = nil }
                case .brackets(let depth, let drop):
                    if !drop { kept.append(line) }
                    let next = depth + bracketDelta(line)
                    continuation = next > 0 ? .brackets(depth: next, drop: drop) : nil
                }
                continue
            }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("[") {
                table = tableName(trimmed)
                kept.append(line)
                continue
            }
            if trimmed.hasPrefix("#") {
                // A commented-out `OPENAI_API_KEY = "sk-..."` still holds the key.
                let body = trimmed.drop(while: { $0 == "#" || $0 == " " || $0 == "\t" })
                if let equals = body.firstIndex(of: "=") {
                    let key = String(body[..<equals]).trimmingCharacters(in: .whitespaces)
                    if !key.isEmpty, !key.contains(" "),
                       isSecretName(lastPart(of: key)) || isHeaderTable(lastPart(of: table)) {
                        let indent = String(line.prefix(while: { $0 == " " || $0 == "\t" }))
                        kept.append(indent + "# " + key + " = \"" + placeholder + "\"")
                        replaced.append((table.isEmpty ? key : table + "." + key) + " (in a comment)")
                        continue
                    }
                }
                kept.append(line)
                continue
            }
            guard !trimmed.isEmpty, let equals = line.firstIndex(of: "=") else {
                kept.append(line)
                continue
            }
            let keyText = String(line[..<equals])
            let key = keyText.trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: equals)...]).trimmingCharacters(in: .whitespaces)
            let name = table.isEmpty ? key : table + "." + key
            // A secret-looking name, or any key of a `[... .http_headers]` table.
            let secret = isSecretName(lastPart(of: key)) || isHeaderTable(lastPart(of: table))
            if secret {
                kept.append(keyText + "= \"" + placeholder + "\"")
                replaced.append(name)
            } else if value.hasPrefix("{") && bracketDelta(value) == 0 {
                var inner: [String] = []
                kept.append(keyText + "=" + String(line[line.index(after: equals)...]).replacingInlineSecrets(path: name, into: &inner))
                replaced.append(contentsOf: inner)
            } else {
                kept.append(line)
            }
            if value.hasPrefix("\"\"\"") || value.hasPrefix("'''") {
                let delimiter = String(value.prefix(3))
                if !value.dropFirst(3).contains(delimiter) { continuation = .string(delimiter: delimiter, drop: secret) }
            } else if value.hasPrefix("[") || value.hasPrefix("{") {
                let depth = bracketDelta(value)
                if depth > 0 { continuation = .brackets(depth: depth, drop: secret) }
            }
        }
        // A value that never closed: Keel could not follow the file, so it does not guess what is safe to keep.
        if continuation != nil {
            return BackupFiltered(data: nil, note: "Left out: Keel could not read it to the end, so it could not check it for secrets")
        }
        if replaced.isEmpty { return BackupFiltered(data: data, note: nil) }
        return BackupFiltered(data: Data(kept.joined(separator: "\n").utf8), note: replacedNote(replaced))
    }

    /// "mcp_servers.github" for "[mcp_servers.github]" or "[[mcp_servers.github]]  # comment".
    static func tableName(_ header: String) -> String {
        var rest = Substring(header)
        while rest.hasPrefix("[") { rest = rest.dropFirst() }
        if let close = rest.firstIndex(of: "]") { rest = rest[..<close] }
        return rest.trimmingCharacters(in: .whitespaces)
    }

    /// The last part of a dotted TOML key, without quotes ("GITHUB_TOKEN" for `env."GITHUB_TOKEN"`).
    static func lastPart(of key: String) -> String {
        let last = key.split(separator: ".").last.map(String.init) ?? key
        return last.trimmingCharacters(in: CharacterSet(charactersIn: " \t\"'"))
    }

    /// Opening minus closing brackets and braces outside strings and comments.
    static func bracketDelta(_ text: String) -> Int {
        var delta = 0
        var quote: Character? = nil
        var escaped = false
        for c in text {
            if let q = quote {
                if escaped {
                    escaped = false
                } else if c == "\\" && q == "\"" {
                    escaped = true
                } else if c == q {
                    quote = nil
                }
                continue
            }
            switch c {
            case "\"", "'": quote = c
            case "#": return delta
            case "[", "{": delta += 1
            case "]", "}": delta -= 1
            default: break
            }
        }
        return delta
    }

    // MARK: - Helpers

    private static let notJSON = BackupFiltered(data: nil, note: "Left out: not valid JSON, so Keel could not check it for secrets")
    private static let notText = BackupFiltered(data: nil, note: "Left out: not plain text, so Keel could not check it for secrets")
    private static let couldNotWrite = BackupFiltered(data: nil, note: "Left out: Keel could not write it without its secrets")

    private static func replacedNote(_ names: [String]) -> String {
        "Secret values replaced with \"\(placeholder)\": " + names.joined(separator: ", ") + "."
    }

    private static func isBlank(_ data: Data) -> Bool {
        String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func jsonDictionary(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    /// `object` written in the layout of `original` (its key order, spacing and final newline: UserFileJSON), so a
    /// filtered copy differs from the file only where a value was replaced or removed.
    private static func jsonData(_ object: [String: Any], like original: Data) -> Data? {
        guard JSONSerialization.isValidJSONObject(object) else { return nil }
        return UserFileJSON.data(for: object, like: original)
    }
}

extension String {
    /// This text (the value part of a TOML line that holds one inline table, plus any comment after it) with the
    /// value of every key whose name looks secret replaced, also in nested inline tables. Strings are skipped
    /// whole, so a comma or a brace inside one is never taken for structure. The dotted names replaced go to `into`.
    fileprivate func replacingInlineSecrets(path: String, into replaced: inout [String]) -> String {
        let chars = Array(self)
        var out = ""
        var index = 0
        // The key path of each open table, innermost last.
        var stack: [String] = []
        var pendingKey = ""     // the key text read since the last `{` or `,`
        while index < chars.count {
            let c = chars[index]
            if c == "\"" || c == "'" {
                // Copy a whole string.
                var end = index + 1
                while end < chars.count {
                    if chars[end] == "\\" && c == "\"" { end += 2; continue }
                    if chars[end] == c { break }
                    end += 1
                }
                let stop = min(end, chars.count - 1)
                let piece = String(chars[index...stop])
                out += piece
                if stack.isEmpty == false { pendingKey += piece }
                index = stop + 1
                continue
            }
            if c == "#" && stack.isEmpty {
                out += String(chars[index...])
                break
            }
            if c == "{" {
                let key = BackupFilters.lastPart(of: pendingKey)
                stack.append(stack.isEmpty ? path : (stack.last ?? path) + "." + key)
                pendingKey = ""
                out.append(c)
            } else if c == "}" {
                if !stack.isEmpty { stack.removeLast() }
                pendingKey = ""
                out.append(c)
            } else if c == "," {
                pendingKey = ""
                out.append(c)
            } else if c == "=" && !stack.isEmpty {
                out.append(c)
                let key = BackupFilters.lastPart(of: pendingKey)
                pendingKey = ""
                // Every value of an inline header table (`http_headers = { "X-Session" = "..." }`) goes too.
                let inHeaders = BackupFilters.isHeaderTable(BackupFilters.lastPart(of: stack.last ?? path))
                guard BackupFilters.isSecretName(key) || inHeaders else {
                    index += 1
                    continue
                }
                // Skip the value (a string, a number, an array or a table) up to the next `,` or `}` at this level.
                var depth = 0
                var end = index + 1
                var quote: Character? = nil
                while end < chars.count {
                    let v = chars[end]
                    if let q = quote {
                        if v == "\\" && q == "\"" { end += 2; continue }
                        if v == q { quote = nil }
                    } else if v == "\"" || v == "'" {
                        quote = v
                    } else if v == "[" || v == "{" {
                        depth += 1
                    } else if (v == "]" || v == "}") && depth > 0 {
                        depth -= 1
                    } else if (v == "," || v == "}") && depth == 0 {
                        break
                    }
                    end += 1
                }
                out += " \"" + BackupFilters.placeholder + "\" "
                replaced.append((stack.last ?? path) + "." + key)
                index = end
                continue
            } else {
                if !stack.isEmpty { pendingKey.append(c) }
                out.append(c)
            }
            index += 1
        }
        return out
    }
}
