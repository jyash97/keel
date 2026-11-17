// ClaudeJSONSlicer.swift
// Layer: KeelCore / Library (pure rules).
// `~/.claude.json` is big (project history, caches) and Claude Code rewrites it all the time. The
// Library only wants two things from it: the top-level `mcpServers` object and, for each entry of
// `projects`, that project's `mcpServers` object. Building a full Foundation tree of the whole file
// for that is wasteful, so this walks the raw bytes instead and copies out only those small pieces.
// Every other value is skipped without allocating anything.
//
// How: a string-aware scanner over the bytes. It reads the keys of the top-level object, and skips a
// value by counting `{ [` against `} ]` while stepping over strings (honouring `\"` and `\\`), so a
// brace inside a prompt in the history cannot confuse it. It does not check that the file is valid
// JSON; the small slices it returns are parsed by JSONSerialization, which does.
//
// A structural surprise (no top-level object, a missing colon, an unterminated string) returns nil,
// and the caller falls back to a normal full parse.
//
// In JS terms: a hand-rolled streaming reader that pulls out two paths of a huge JSON file.
import Foundation

public enum ClaudeJSONSlicer {
    /// One `mcpServers` object, still as JSON text, with where it was configured.
    public struct Slice: Equatable {
        public var scope: McpScope
        public var data: Data

        public init(scope: McpScope, data: Data) {
            self.scope = scope
            self.data = data
        }
    }

    /// True when the first non-blank byte is `{` and the last is `}`: a cheap check that a file
    /// Claude Code is rewriting right now was not cut in half.
    public static func looksLikeCompleteObject(_ data: Data) -> Bool {
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Bool in
            var first = 0
            var last = raw.count - 1
            while first < raw.count && isSpace(raw[first]) { first += 1 }
            while last >= 0 && isSpace(raw[last]) { last -= 1 }
            if first >= raw.count || last < 0 || first > last { return false }
            return raw[first] == 0x7B && raw[last] == 0x7D
        }
    }

    fileprivate static func isSpace(_ b: UInt8) -> Bool {
        b == 0x20 || b == 0x0A || b == 0x0D || b == 0x09
    }

    /// The user-level `mcpServers` object first, then the project ones sorted by project path.
    /// Nil when the bytes are not shaped like a JSON object.
    public static func slices(in data: Data) -> [Slice]? {
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> [Slice]? in
            var walker = SliceWalker(bytes: raw)
            return walker.run()
        }
    }
}

private struct SliceWalker {
    let bytes: UnsafeRawBufferPointer
    var i = 0

    init(bytes: UnsafeRawBufferPointer) {
        self.bytes = bytes
    }

    // MARK: Whole file

    mutating func run() -> [ClaudeJSONSlicer.Slice]? {
        skipSpace()
        guard i < bytes.count, bytes[i] == 0x7B else { return nil }
        i += 1
        var user: [ClaudeJSONSlicer.Slice] = []
        var projects: [(path: String, slice: ClaudeJSONSlicer.Slice)] = []
        skipSpace()
        if i < bytes.count, bytes[i] == 0x7D { return [] }
        while true {
            skipSpace()
            guard let key = skipString() else { return nil }
            skipSpace()
            guard i < bytes.count, bytes[i] == 0x3A else { return nil }
            i += 1
            skipSpace()
            let startsObject = i < bytes.count && bytes[i] == 0x7B
            if startsObject && keyEquals(key, "mcpServers") {
                let start = i
                guard skipValue() else { return nil }
                user.append(ClaudeJSONSlicer.Slice(scope: .user, data: copy(start..<i)))
            } else if startsObject && keyEquals(key, "projects") {
                guard readProjects(into: &projects) else { return nil }
            } else {
                guard skipValue() else { return nil }
            }
            skipSpace()
            guard i < bytes.count else { return nil }
            if bytes[i] == 0x2C {
                i += 1
                continue
            }
            if bytes[i] == 0x7D { break }
            return nil
        }
        let ordered = projects.enumerated().sorted { a, b in
            let pa = Array(a.element.path.utf8)
            let pb = Array(b.element.path.utf8)
            if pa != pb { return pa.lexicographicallyPrecedes(pb) }
            return a.offset < b.offset
        }
        return user + ordered.map { $0.element.slice }
    }

    /// At the `{` of the `projects` object: for each member, the project path and the project's own
    /// `mcpServers` object.
    private mutating func readProjects(into out: inout [(path: String, slice: ClaudeJSONSlicer.Slice)]) -> Bool {
        guard i < bytes.count, bytes[i] == 0x7B else { return false }
        i += 1
        skipSpace()
        if i < bytes.count, bytes[i] == 0x7D {
            i += 1
            return true
        }
        while true {
            skipSpace()
            guard let key = skipString(), let path = decodeKey(key) else { return false }
            skipSpace()
            guard i < bytes.count, bytes[i] == 0x3A else { return false }
            i += 1
            skipSpace()
            if i < bytes.count, bytes[i] == 0x7B {
                guard readProjectMembers(path: path, into: &out) else { return false }
            } else {
                guard skipValue() else { return false }
            }
            skipSpace()
            guard i < bytes.count else { return false }
            if bytes[i] == 0x2C {
                i += 1
                continue
            }
            if bytes[i] == 0x7D {
                i += 1
                return true
            }
            return false
        }
    }

    /// At the `{` of one project: keeps the value of its `mcpServers`, skips everything else.
    private mutating func readProjectMembers(path: String,
                                             into out: inout [(path: String, slice: ClaudeJSONSlicer.Slice)]) -> Bool {
        guard i < bytes.count, bytes[i] == 0x7B else { return false }
        i += 1
        skipSpace()
        if i < bytes.count, bytes[i] == 0x7D {
            i += 1
            return true
        }
        while true {
            skipSpace()
            guard let key = skipString() else { return false }
            skipSpace()
            guard i < bytes.count, bytes[i] == 0x3A else { return false }
            i += 1
            skipSpace()
            if i < bytes.count, bytes[i] == 0x7B, keyEquals(key, "mcpServers") {
                let start = i
                guard skipValue() else { return false }
                out.append((path: path,
                            slice: ClaudeJSONSlicer.Slice(scope: .project(path), data: copy(start..<i))))
            } else {
                guard skipValue() else { return false }
            }
            skipSpace()
            guard i < bytes.count else { return false }
            if bytes[i] == 0x2C {
                i += 1
                continue
            }
            if bytes[i] == 0x7D {
                i += 1
                return true
            }
            return false
        }
    }

    // MARK: Scanning

    private mutating func skipSpace() {
        while i < bytes.count && ClaudeJSONSlicer.isSpace(bytes[i]) { i += 1 }
    }

    /// At an opening quote: steps past the closing quote and returns the range of the text between.
    private mutating func skipString() -> Range<Int>? {
        guard i < bytes.count, bytes[i] == 0x22 else { return nil }
        i += 1
        let start = i
        while i < bytes.count {
            let b = bytes[i]
            if b == 0x5C {
                i += 2
                continue
            }
            if b == 0x22 {
                let range = start..<i
                i += 1
                return range
            }
            i += 1
        }
        return nil
    }

    /// At the first byte of a value: steps past it. Objects and arrays are skipped by counting
    /// brackets outside strings; no recursion, so a deeply nested file cannot overflow the stack.
    private mutating func skipValue() -> Bool {
        guard i < bytes.count else { return false }
        let first = bytes[i]
        if first == 0x22 { return skipString() != nil }
        if first == 0x7B || first == 0x5B {
            var depth = 0
            while i < bytes.count {
                let b = bytes[i]
                if b == 0x22 {
                    if skipString() == nil { return false }
                    continue
                }
                if b == 0x7B || b == 0x5B {
                    depth += 1
                } else if b == 0x7D || b == 0x5D {
                    depth -= 1
                    if depth == 0 {
                        i += 1
                        return true
                    }
                }
                i += 1
            }
            return false
        }
        // A number, true, false or null.
        let start = i
        while i < bytes.count {
            let b = bytes[i]
            if b == 0x2C || b == 0x7D || b == 0x5D || ClaudeJSONSlicer.isSpace(b) { break }
            i += 1
        }
        return i > start
    }

    // MARK: Copying out

    private func keyEquals(_ range: Range<Int>, _ text: String) -> Bool {
        let expected = Array(text.utf8)
        if range.count != expected.count { return false }
        for offset in 0..<expected.count where bytes[range.lowerBound + offset] != expected[offset] {
            return false
        }
        return true
    }

    private func copy(_ range: Range<Int>) -> Data {
        guard let base = bytes.baseAddress, range.count > 0 else { return Data() }
        return Data(bytes: base.advanced(by: range.lowerBound), count: range.count)
    }

    /// A project path from its key. Keys with escapes go through JSONSerialization.
    private func decodeKey(_ range: Range<Int>) -> String? {
        var hasEscape = false
        for index in range where bytes[index] == 0x5C {
            hasEscape = true
            break
        }
        let raw = copy(range)
        if !hasEscape { return String(data: raw, encoding: .utf8) }
        var quoted = Data([0x5B, 0x22])
        quoted.append(raw)
        quoted.append(Data([0x22, 0x5D]))
        guard let parsed = try? JSONSerialization.jsonObject(with: quoted, options: []),
              let list = parsed as? [String], let first = list.first else { return nil }
        return first
    }
}
