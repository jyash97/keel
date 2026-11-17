// TomlLite.swift
// Layer: KeelCore / Library (pure rules).
// A tiny reader for the part of TOML that Codex's config.toml uses for MCP servers:
//
//     [mcp_servers.github]
//     command = "npx"
//     args = ["-y", "@modelcontextprotocol/server-github"]
//     env = { GITHUB_TOKEN = "..." }          # or a separate [mcp_servers.github.env] table
//
// It understands tables `[a.b]` (including quoted names), dotted keys (`mcp_servers.github.command
// = "npx"` and `env.TOKEN = "x"` land in the table they name), strings ("basic", 'literal' and the
// triple-quoted forms), arrays of strings (also over several lines) and inline tables (one line,
// as TOML 1.0 requires; a missing `}` ends the table at the line break instead of swallowing the
// rest of the file).
// Everything else (numbers, booleans, dates, arrays of tables) is skipped without an error, and a
// line it cannot read is skipped. It never throws and always ends, whatever the input.
//
// In JS terms: a small stand-in for `toml.parse` that only keeps what Keel needs.
import Foundation

public enum TomlValue: Equatable {
    case string(String)
    /// Only the string items of an array are kept.
    case array([String])
    /// An inline table: `{ KEY = "value" }`.
    case table([String: TomlValue])
}

public struct TomlDocument: Equatable {
    /// Table path (for example ["mcp_servers", "github"]) to its keys. The top level is [].
    public var tables: [[String]: [String: TomlValue]]

    public init(tables: [[String]: [String: TomlValue]] = [:]) {
        self.tables = tables
    }

    public func table(_ path: [String]) -> [String: TomlValue]? {
        tables[path]
    }

    /// The names directly under `prefix`: for ["mcp_servers"] these are the server names, whether
    /// they were written as `[mcp_servers.x]` or only as `[mcp_servers.x.env]`. Sorted.
    public func childNames(of prefix: [String]) -> [String] {
        var names = Set<String>()
        for path in tables.keys where path.count > prefix.count {
            if Array(path.prefix(prefix.count)) == prefix {
                names.insert(path[prefix.count])
            }
        }
        return names.sorted()
    }
}

public enum TomlLite {
    public static func parse(_ text: String) -> TomlDocument {
        var scanner = TomlScanner(text)
        return scanner.run()
    }
}

// MARK: - The scanner

private struct TomlScanner {
    private let chars: [Unicode.Scalar]
    private var i = 0
    /// How many arrays and inline tables we are inside. A hostile `x = [[[[...` cannot overflow the stack.
    private var depth = 0
    private static let maxDepth = 64

    init(_ text: String) {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        chars = Array(normalized.unicodeScalars)
    }

    // MARK: Whole document

    mutating func run() -> TomlDocument {
        var doc = TomlDocument()
        var current: [String] = []
        var ignoring = false   // inside an [[array of tables]] or a broken header
        while true {
            skipBlank()
            guard let c = peek() else { break }
            if c == "[" {
                let header = parseHeader()
                if header.isArray {
                    ignoring = true
                } else if let path = header.path {
                    ignoring = false
                    current = path
                    if doc.tables[current] == nil { doc.tables[current] = [:] }
                } else {
                    ignoring = true
                }
                skipToEndOfLine()
                continue
            }
            guard let keyParts = parseDottedKey() else {
                skipToEndOfLine()
                continue
            }
            skipSpaces()
            guard let eq = peek(), eq == "=" else {
                skipToEndOfLine()
                continue
            }
            i += 1
            skipSpaces()
            let value = parseValue()
            if let v = value, !ignoring, let last = keyParts.last {
                // `a.b.c = v` inside [t] is the key `c` of the table t.a.b.
                let tablePath = current + Array(keyParts.dropLast())
                doc.tables[tablePath, default: [:]][last] = v
            }
            skipToEndOfLine()
        }
        return doc
    }

    // MARK: Characters

    private func peek(_ offset: Int = 0) -> Unicode.Scalar? {
        let j = i + offset
        if j >= 0 && j < chars.count { return chars[j] }
        return nil
    }

    private func at(_ offset: Int, _ expected: Unicode.Scalar) -> Bool {
        if let c = peek(offset) { return c == expected }
        return false
    }

    private mutating func skipSpaces() {
        while let c = peek(), c == " " || c == "\t" { i += 1 }
    }

    /// Spaces, line breaks and comments.
    private mutating func skipBlank() {
        while let c = peek() {
            if c == " " || c == "\t" || c == "\n" {
                i += 1
            } else if c == "#" {
                while let d = peek(), d != "\n" { i += 1 }
            } else {
                break
            }
        }
    }

    private mutating func skipToEndOfLine() {
        while let c = peek(), c != "\n" { i += 1 }
        if let c = peek(), c == "\n" { i += 1 }
    }

    // MARK: Keys and headers

    /// Letters, digits, "_" and "-" (the characters of an unquoted key).
    private static func isBare(_ c: Unicode.Scalar) -> Bool {
        switch c.value {
        case 0x30...0x39, 0x41...0x5A, 0x61...0x7A, 0x5F, 0x2D: return true
        default: return false
        }
    }

    /// The characters that end an unquoted value such as a number or `true`.
    private static func endsBareValue(_ c: Unicode.Scalar) -> Bool {
        switch c {
        case ",", "]", "}", "#", "\n", " ", "\t": return true
        default: return false
        }
    }

    private mutating func parseKeyPart() -> String? {
        guard let c = peek() else { return nil }
        if c == "\"" { return parseBasicString() }
        if c == "'" { return parseLiteralString() }
        var out = ""
        while let d = peek(), TomlScanner.isBare(d) {
            out.unicodeScalars.append(d)
            i += 1
        }
        return out.isEmpty ? nil : out
    }

    /// `a`, `"a b"` or `a.b`: the parts of the key, in order.
    private mutating func parseDottedKey() -> [String]? {
        var parts: [String] = []
        while true {
            skipSpaces()
            guard let part = parseKeyPart() else { return nil }
            parts.append(part)
            skipSpaces()
            if let c = peek(), c == "." {
                i += 1
                continue
            }
            break
        }
        return parts
    }

    /// Stores `value` under a dotted key inside an inline table: `{ a.b = "x" }` becomes
    /// `a` holding a table with `b`.
    private static func insertNested(_ parts: [String], _ value: TomlValue, into table: inout [String: TomlValue]) {
        guard let first = parts.first, parts.count <= 32 else { return }
        if parts.count == 1 {
            table[first] = value
            return
        }
        var inner: [String: TomlValue] = [:]
        if case .table(let existing)? = table[first] { inner = existing }
        TomlScanner.insertNested(Array(parts.dropFirst()), value, into: &inner)
        table[first] = .table(inner)
    }

    /// At "[": the table path, and whether it was an `[[array of tables]]`. A nil path means the
    /// header was malformed.
    private mutating func parseHeader() -> (path: [String]?, isArray: Bool) {
        i += 1
        var isArray = false
        if let c = peek(), c == "[" {
            isArray = true
            i += 1
        }
        var parts: [String] = []
        while true {
            skipSpaces()
            guard let part = parseKeyPart() else { return (nil, isArray) }
            parts.append(part)
            skipSpaces()
            if let c = peek(), c == "." {
                i += 1
                continue
            }
            break
        }
        skipSpaces()
        guard let close = peek(), close == "]" else { return (nil, isArray) }
        i += 1
        if isArray, let second = peek(), second == "]" { i += 1 }
        return (parts, isArray)
    }

    // MARK: Values

    private mutating func parseValue() -> TomlValue? {
        guard let c = peek() else { return nil }
        if c == "\n" || c == "#" { return nil }   // `key =` with nothing after it
        switch c {
        case "\"":
            return .string(parseBasicString())
        case "'":
            return .string(parseLiteralString())
        case "[":
            guard depth < TomlScanner.maxDepth else { skipToEndOfLine(); return nil }
            depth += 1
            defer { depth -= 1 }
            return parseArray()
        case "{":
            guard depth < TomlScanner.maxDepth else { skipToEndOfLine(); return nil }
            depth += 1
            defer { depth -= 1 }
            return parseInlineTable()
        default:
            // A number, boolean or date: read past it and ignore it.
            var consumed = 0
            while let d = peek(), !TomlScanner.endsBareValue(d) {
                i += 1
                consumed += 1
            }
            if consumed == 0 { i += 1 }   // never stand still on an unexpected character
            return nil
        }
    }

    private mutating func parseArray() -> TomlValue {
        i += 1
        var out: [String] = []
        while true {
            skipBlank()
            guard let c = peek() else { break }
            if c == "]" {
                i += 1
                break
            }
            if c == "," {
                i += 1
                continue
            }
            if let v = parseValue(), case .string(let s) = v { out.append(s) }
        }
        return .array(out)
    }

    /// An inline table is one line. A missing `}` ends the table at the line break (or a comment),
    /// so one damaged line cannot swallow the rest of the file.
    private mutating func parseInlineTable() -> TomlValue {
        i += 1
        var table: [String: TomlValue] = [:]
        while true {
            skipSpaces()
            guard let c = peek() else { break }
            if c == "\n" || c == "#" { break }
            if c == "}" {
                i += 1
                break
            }
            if c == "," {
                i += 1
                continue
            }
            guard let parts = parseDottedKey() else {
                i += 1
                continue
            }
            skipSpaces()
            guard let eq = peek(), eq == "=" else { continue }
            i += 1
            skipSpaces()
            if let v = parseValue() { TomlScanner.insertNested(parts, v, into: &table) }
        }
        return .table(table)
    }

    // MARK: Strings

    /// At an opening double quote.
    private mutating func parseBasicString() -> String {
        if at(1, "\"") && at(2, "\"") { return parseMultiline(quote: "\"", escapes: true) }
        i += 1
        var out = ""
        while let c = peek() {
            if c == "\"" {
                i += 1
                return out
            }
            if c == "\n" { return out }   // an unterminated string ends at the line end
            if c == "\\" {
                i += 1
                out.unicodeScalars.append(contentsOf: parseEscape())
                continue
            }
            out.unicodeScalars.append(c)
            i += 1
        }
        return out
    }

    /// At an opening single quote: no escapes.
    private mutating func parseLiteralString() -> String {
        if at(1, "'") && at(2, "'") { return parseMultiline(quote: "'", escapes: false) }
        i += 1
        var out = ""
        while let c = peek() {
            if c == "'" {
                i += 1
                return out
            }
            if c == "\n" { return out }
            out.unicodeScalars.append(c)
            i += 1
        }
        return out
    }

    /// At `"""` or `'''`.
    private mutating func parseMultiline(quote: Unicode.Scalar, escapes: Bool) -> String {
        i += 3
        if let c = peek(), c == "\n" { i += 1 }
        var out = ""
        while let c = peek() {
            if c == quote && at(1, quote) && at(2, quote) {
                i += 3
                return out
            }
            if escapes && c == "\\" {
                i += 1
                out.unicodeScalars.append(contentsOf: parseEscape())
                continue
            }
            out.unicodeScalars.append(c)
            i += 1
        }
        return out
    }

    /// Just after a backslash.
    private mutating func parseEscape() -> [Unicode.Scalar] {
        guard let e = peek() else { return [] }
        i += 1
        switch e {
        case "n": return ["\n"]
        case "t": return ["\t"]
        case "r": return ["\r"]
        case "b": return ["\u{08}"]
        case "f": return ["\u{0C}"]
        case "\"": return ["\""]
        case "\\": return ["\\"]
        case "u": return parseHexScalar(digits: 4)
        case "U": return parseHexScalar(digits: 8)
        default: return [e]
        }
    }

    private mutating func parseHexScalar(digits: Int) -> [Unicode.Scalar] {
        var value: UInt32 = 0
        var count = 0
        while count < digits, let c = peek(), let digit = TomlScanner.hexValue(c) {
            value = value * 16 + digit
            i += 1
            count += 1
        }
        if count == digits, let scalar = Unicode.Scalar(value) { return [scalar] }
        return []
    }

    private static func hexValue(_ c: Unicode.Scalar) -> UInt32? {
        switch c.value {
        case 0x30...0x39: return c.value - 0x30
        case 0x41...0x46: return c.value - 0x41 + 10
        case 0x61...0x66: return c.value - 0x61 + 10
        default: return nil
        }
    }
}
