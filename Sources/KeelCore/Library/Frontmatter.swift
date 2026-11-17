// Frontmatter.swift
// Layer: KeelCore / Library (pure rules).
// Reads the small YAML block at the top of a SKILL.md, command or sub-agent file:
//
//     ---
//     name: pdf
//     description: Use when working with PDF files
//     allowed-tools: Read, Grep, Bash(git:*)
//     ---
//
// It understands the YAML subset these files use: `key: value` lines, "double" and 'single' quoted
// values, `|` and `>` block text, plain values that continue on indented lines, and simple lists.
// Anything else is ignored. A file with no block gives an empty result (it never throws).
import Foundation

/// What the Library needs from a frontmatter block.
public struct SkillFrontmatter: Equatable {
    /// True when the file starts with a `---` block that is closed.
    public var hasBlock: Bool
    public var name: String?
    public var description: String?
    /// The entries of `allowed-tools`, for example ["Read", "Bash(git:*)"].
    public var allowedTools: [String]
    /// 1-based line of the `allowed-tools` key in the file, when there is one.
    public var allowedToolsLine: Int?

    public init(hasBlock: Bool, name: String? = nil, description: String? = nil,
                allowedTools: [String] = [], allowedToolsLine: Int? = nil) {
        self.hasBlock = hasBlock
        self.name = name
        self.description = description
        self.allowedTools = allowedTools
        self.allowedToolsLine = allowedToolsLine
    }

    public static let empty = SkillFrontmatter(hasBlock: false)
}

fileprivate extension String {
    var libTrimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

public enum Frontmatter {

    /// The fields the Library uses.
    public static func parse(_ text: String) -> SkillFrontmatter {
        guard let block = parseBlock(text) else { return .empty }
        let values = block.values
        let toolsRaw = values["allowed-tools"] ?? values["allowed_tools"]
        let tools: [String] = toolsRaw.map { splitTools($0) } ?? []
        let toolsLine = block.keyLines["allowed-tools"] ?? block.keyLines["allowed_tools"]
        return SkillFrontmatter(hasBlock: true,
                                name: nonEmpty(values["name"]),
                                description: nonEmpty(values["description"]),
                                allowedTools: tools,
                                allowedToolsLine: toolsLine)
    }

    /// Every top-level `key: value` of the block (empty when there is no block).
    public static func values(_ text: String) -> [String: String] {
        parseBlock(text)?.values ?? [:]
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value = value else { return nil }
        let t = value.libTrimmed
        return t.isEmpty ? nil : t
    }

    // MARK: - The block

    private static func parseBlock(_ text: String) -> (values: [String: String], keyLines: [String: Int])? {
        var cleaned = text
        if cleaned.hasPrefix("\u{FEFF}") { cleaned.removeFirst() }
        cleaned = cleaned.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let lines = cleaned.components(separatedBy: "\n")
        guard let first = lines.first, first.libTrimmed == "---" else { return nil }

        var endIndex: Int? = nil
        var k = 1
        while k < lines.count {
            let t = lines[k].libTrimmed
            if t == "---" || t == "..." {
                endIndex = k
                break
            }
            k += 1
        }
        guard let end = endIndex else { return nil }
        let block = Array(lines[1..<end])

        var values: [String: String] = [:]
        var keyLines: [String: Int] = [:]
        var i = 0
        while i < block.count {
            let line = block[i]
            let trimmed = line.libTrimmed
            if trimmed.isEmpty || trimmed.hasPrefix("#") || isIndented(line) {
                i += 1
                continue
            }
            guard let colon = line.firstIndex(of: ":") else {
                i += 1
                continue
            }
            let key = String(line[line.startIndex..<colon]).libTrimmed
            guard isKey(key) else {
                i += 1
                continue
            }
            let rest = String(line[line.index(after: colon)...]).libTrimmed
            keyLines[key] = i + 2   // the block starts on line 2 of the file

            // Lines that belong to this key: indented ones, blank ones, and (for an empty value)
            // a list written at column 0.
            var j = i + 1
            var continuation: [String] = []
            while j < block.count {
                let next = block[j]
                if next.libTrimmed.isEmpty {
                    continuation.append("")
                    j += 1
                } else if isIndented(next) || (rest.isEmpty && next.hasPrefix("- ")) {
                    continuation.append(next)
                    j += 1
                } else {
                    break
                }
            }
            while let last = continuation.last, last.isEmpty { continuation.removeLast() }
            values[key] = value(rest: rest, continuation: continuation)
            i = j
        }
        return (values, keyLines)
    }

    private static func isIndented(_ line: String) -> Bool {
        guard let first = line.first else { return false }
        return first == " " || first == "\t"
    }

    private static func isKey(_ key: String) -> Bool {
        if key.isEmpty { return false }
        return key.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
    }

    private static func value(rest: String, continuation: [String]) -> String {
        // Block text: `description: |` (keeps line breaks) or `>` (folds them into spaces).
        if let f = rest.first, f == "|" || f == ">" {
            let body = dedent(continuation)
            let joined = (f == ">") ? body.joined(separator: " ") : body.joined(separator: "\n")
            return joined.libTrimmed
        }
        if rest.isEmpty {
            let parts = continuation.map { $0.libTrimmed }.filter { !$0.isEmpty }
            if parts.isEmpty { return "" }
            if parts.allSatisfy({ $0 == "-" || $0.hasPrefix("- ") }) {
                // A YAML list: join the entries with commas.
                return parts.map { unquoted(String($0.dropFirst(1)).libTrimmed) }.joined(separator: ", ")
            }
            return parts.joined(separator: " ")
        }
        if let q = rest.first, q == "\"" || q == "'" {
            var scanned = scanQuoted(rest)
            if !scanned.closed && !continuation.isEmpty {
                let more = continuation.map { $0.libTrimmed }.filter { !$0.isEmpty }.joined(separator: " ")
                scanned = scanQuoted(rest + " " + more)
            }
            return scanned.value
        }
        // A plain value; indented lines after it continue it.
        var text = stripComment(rest)
        for extra in continuation {
            let t = extra.libTrimmed
            if !t.isEmpty { text += " " + t }
        }
        return text
    }

    /// Removes the common indentation from the lines of a block text.
    private static func dedent(_ lines: [String]) -> [String] {
        var smallest = Int.max
        for line in lines where !line.libTrimmed.isEmpty {
            let indent = line.prefix(while: { $0 == " " || $0 == "\t" }).count
            smallest = min(smallest, indent)
        }
        if smallest == Int.max { smallest = 0 }
        return lines.map { line in
            line.libTrimmed.isEmpty ? "" : String(line.dropFirst(min(smallest, line.count)))
        }
    }

    /// " # comment" ends a plain value (as in YAML).
    private static func stripComment(_ text: String) -> String {
        if let r = text.range(of: " #") { return String(text[..<r.lowerBound]).libTrimmed }
        return text.libTrimmed
    }

    private static func unquoted(_ text: String) -> String {
        let t = text.libTrimmed
        guard let q = t.first, q == "\"" || q == "'" else { return stripComment(t) }
        return scanQuoted(t).value
    }

    /// Reads a "double" or 'single' quoted value from its start. `closed` is false when the
    /// closing quote is missing (the value continues on the next line).
    private static func scanQuoted(_ text: String) -> (value: String, closed: Bool) {
        let t = text.libTrimmed
        guard let quote = t.first else { return ("", true) }
        var out = ""
        var index = t.index(after: t.startIndex)
        while index < t.endIndex {
            let ch = t[index]
            if quote == "\"" {
                if ch == "\\" {
                    let next = t.index(after: index)
                    if next >= t.endIndex { return (out, false) }
                    let escaped = t[next]
                    switch escaped {
                    case "n": out.append("\n")
                    case "t": out.append("\t")
                    case "\"": out.append("\"")
                    case "\\": out.append("\\")
                    default: out.append(escaped)
                    }
                    index = t.index(after: next)
                    continue
                }
                if ch == "\"" { return (out, true) }
            } else {
                if ch == "'" {
                    let next = t.index(after: index)
                    if next < t.endIndex, t[next] == "'" {
                        out.append("'")
                        index = t.index(after: next)
                        continue
                    }
                    return (out, true)
                }
            }
            out.append(ch)
            index = t.index(after: index)
        }
        return (out, false)
    }

    // MARK: - allowed-tools

    /// "Read, Grep, Bash(git:*)", "[Read, Grep]" or "Read Grep" into separate entries.
    /// Commas and spaces inside parentheses do not split (`Bash(git log:*)` stays whole).
    public static func splitTools(_ raw: String) -> [String] {
        var text = raw.libTrimmed
        if text.hasPrefix("[") && text.hasSuffix("]") && text.count >= 2 {
            text = String(text.dropFirst().dropLast())
        }
        var depth = 0
        var hasComma = false
        for ch in text {
            if ch == "(" {
                depth += 1
            } else if ch == ")" {
                depth = max(0, depth - 1)
            } else if ch == "," && depth == 0 {
                hasComma = true
            }
        }
        var parts: [String] = []
        var current = ""
        depth = 0
        for ch in text {
            if ch == "(" {
                depth += 1
                current.append(ch)
            } else if ch == ")" {
                depth = max(0, depth - 1)
                current.append(ch)
            } else if depth == 0 && (ch == "," || (!hasComma && (ch == " " || ch == "\t" || ch == "\n"))) {
                parts.append(current)
                current = ""
            } else {
                current.append(ch)
            }
        }
        parts.append(current)
        return parts.map { unquoted($0.libTrimmed) }.filter { !$0.isEmpty }
    }
}
