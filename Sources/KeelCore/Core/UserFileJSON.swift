// UserFileJSON.swift
// Layer: KeelCore / Core / rules (pure: bytes in, bytes out; no file access).
// How Keel writes a JSON file of the person's (Claude Code's settings.json, Codex's hooks.json) after it changed its
// own entries, so that the rest of the file stays as the person, or Claude Code, wrote it:
//   - every part Keel did not change is copied byte for byte from the file as it was (its spacing, line breaks,
//     escapes and the way each number is written);
//   - keys keep their order; a key Keel adds goes after the others (in name order when it adds several);
//   - what Keel adds or changes is written in the file's own layout: its indent (two spaces, four, a tab), the
//     spacing around ":", its line ending, or on one line inside an object or list the file has on one line;
//   - whatever is before the first "{" and after the last "}" (a final newline, or none) stays.
// So a `git diff` of a dotfiles repository shows Keel's entries and nothing else, and taking them out again gives the
// file back byte for byte when nothing else changed. A new file gets two-space indent, `": "` and a final newline
// (the way Claude Code writes settings.json). A file this reader cannot follow (a key written twice, which
// JSONSerialization reads without a word) is written in that default layout, keys in name order.
// JSONSerialization keeps no key order, which is why Keel has its own small reader and writer here.
import Foundation

public enum UserFileJSON {

    /// The bytes to write for `doc`, laid out like `original` (the file's bytes as Keel read them; nil or blank for
    /// a new file). When `doc` is what `original` holds, `original` comes back unchanged.
    public static func data(for doc: [String: Any], like original: Data?) -> Data {
        let source = [UInt8](original ?? Data())
        var parser = Parser(bytes: source)
        guard let root = parser.document() else {
            var writer = Writer(source: source, layout: .standard)
            writer.write(doc, guide: nil, mode: .lines, depth: 0)
            writer.out.append(contentsOf: Layout.standard.newline)
            return Data(writer.out)
        }
        var writer = Writer(source: source, layout: Layout(root: root, source: source))
        writer.out.append(contentsOf: source[0..<root.start])
        writer.write(doc, guide: root, mode: .lines, depth: 0)
        writer.out.append(contentsOf: source[root.end...])
        return Data(writer.out)
    }

    /// The JSON object in a file's bytes, as Keel's editors read it: `[:]` for a blank file, nil when it is not a JSON
    /// object.
    public static func object(in data: Data) -> [String: Any]? {
        if String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return [:] }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    /// True when two JSON values (as JSONSerialization or Keel's editors make them) are the same: the same keys and
    /// items, equal strings, equal numbers, and a true/false is never the same as a 1/0 (NSNumber alone would say it is).
    static func same(_ a: Any, _ b: Any) -> Bool {
        if let x = a as? String {
            guard let y = b as? String else { return false }
            return x == y
        }
        if let x = a as? [String: Any] {
            guard let y = b as? [String: Any], x.count == y.count else { return false }
            for (key, value) in x {
                guard let other = y[key], same(value, other) else { return false }
            }
            return true
        }
        if let x = a as? [Any] {
            guard let y = b as? [Any], x.count == y.count else { return false }
            return zip(x, y).allSatisfy { same($0, $1) }
        }
        if a is NSNull { return b is NSNull }
        if let x = a as? NSNumber {
            guard !(b is String), let y = b as? NSNumber, isBool(x) == isBool(y) else { return false }
            return x.isEqual(to: y)
        }
        return false
    }

    static func isBool(_ number: NSNumber) -> Bool {
        CFGetTypeID(number) == CFBooleanGetTypeID()
    }

    // MARK: - Text of a new value

    /// A string, number, true/false or null as JSON text. Strings are escaped the way JavaScript's JSON.stringify does
    /// (Claude Code's own writer): `"` `\` and control characters only, so "/" and non-ASCII text stay as they are.
    static func leafText(_ value: Any) -> String {
        if let text = value as? String { return quoted(text) }
        if let number = value as? NSNumber {
            if isBool(number) { return number.boolValue ? "true" : "false" }
            let type = String(cString: number.objCType)
            guard type == "d" || type == "f" else { return number.stringValue }
            let double = number.doubleValue
            guard double.isFinite else { return "null" }
            if double == double.rounded() && abs(double) < 1e15 { return String(Int64(double)) }
            return "\(double)"
        }
        return "null"
    }

    static func quoted(_ text: String) -> String {
        var out = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            default:
                if scalar.value < 0x20 {
                    out += String(format: "\\u%04x", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out + "\""
    }

    // MARK: - The file as it was

    /// One value of the file: where its text is, what it holds (for comparing), and for an object or a list the
    /// spacing around its parts.
    final class Node {
        enum Kind { case object, array, leaf }
        struct Member {
            var key: String
            /// The key's text in the file, quotes included.
            var keyRange: Range<Int>
            var value: Node
        }

        let kind: Kind
        let start: Int
        var end = 0
        var members: [Member] = []
        var items: [Node] = []
        /// The value as JSONSerialization would read it ([String: Any], [Any], String, NSNumber, NSNull).
        var value: Any = NSNull()
        /// After the opening bracket up to the first item; from the end of each item to the start of the next (the
        /// comma with its spaces and line break), in order; from the end of the last item to the closing bracket; from
        /// the end of the first key to the start of its value (the colon with its spaces).
        var open: Range<Int>?
        var separators: [Range<Int>] = []
        var close: Range<Int>?
        var colon: Range<Int>?

        init(kind: Kind, start: Int) {
            self.kind = kind
            self.start = start
        }

        var hasItems: Bool { !members.isEmpty || !items.isEmpty }
    }

    /// A strict JSON reader that keeps where everything is. nil for anything it does not follow.
    struct Parser {
        let bytes: [UInt8]
        var i = 0

        init(bytes: [UInt8]) {
            self.bytes = bytes
        }

        /// The root value, with nothing but white space (and a UTF-8 byte order mark) around it.
        mutating func document() -> Node? {
            if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { i = 3 }
            skipSpace()
            guard i < bytes.count, let root = value(depth: 0) else { return nil }
            skipSpace()
            return i == bytes.count ? root : nil
        }

        private func isSpace(_ byte: UInt8) -> Bool {
            byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D
        }

        private func isDigit(_ byte: UInt8) -> Bool {
            byte >= 0x30 && byte <= 0x39
        }

        private mutating func skipSpace() {
            while i < bytes.count, isSpace(bytes[i]) { i += 1 }
        }

        private mutating func value(depth: Int) -> Node? {
            guard depth < 512, i < bytes.count else { return nil }
            switch bytes[i] {
            case UInt8(ascii: "{"): return object(depth: depth)
            case UInt8(ascii: "["): return array(depth: depth)
            case UInt8(ascii: "\""):
                let node = Node(kind: .leaf, start: i)
                guard let text = string() else { return nil }
                node.value = text
                node.end = i
                return node
            case UInt8(ascii: "t"): return literal("true", NSNumber(value: true))
            case UInt8(ascii: "f"): return literal("false", NSNumber(value: false))
            case UInt8(ascii: "n"): return literal("null", NSNull())
            default: return number()
            }
        }

        private mutating func literal(_ word: String, _ value: Any) -> Node? {
            let letters = Array(word.utf8)
            guard i + letters.count <= bytes.count, Array(bytes[i..<(i + letters.count)]) == letters else { return nil }
            let node = Node(kind: .leaf, start: i)
            i += letters.count
            node.end = i
            node.value = value
            return node
        }

        private mutating func digits() -> Bool {
            let start = i
            while i < bytes.count, isDigit(bytes[i]) { i += 1 }
            return i > start
        }

        private mutating func number() -> Node? {
            let start = i
            if i < bytes.count, bytes[i] == UInt8(ascii: "-") { i += 1 }
            let integerStart = i
            guard digits() else { return nil }
            if bytes[integerStart] == UInt8(ascii: "0") && i - integerStart > 1 { return nil }   // a leading zero
            var isInteger = true
            if i < bytes.count, bytes[i] == UInt8(ascii: ".") {
                isInteger = false
                i += 1
                guard digits() else { return nil }
            }
            if i < bytes.count, bytes[i] == UInt8(ascii: "e") || bytes[i] == UInt8(ascii: "E") {
                isInteger = false
                i += 1
                if i < bytes.count, bytes[i] == UInt8(ascii: "+") || bytes[i] == UInt8(ascii: "-") { i += 1 }
                guard digits() else { return nil }
            }
            let text = String(decoding: bytes[start..<i], as: UTF8.self)
            let node = Node(kind: .leaf, start: start)
            node.end = i
            if isInteger, let whole = Int64(text) {
                node.value = NSNumber(value: whole)
            } else if let double = Double(text) {
                node.value = NSNumber(value: double)
            } else {
                return nil
            }
            return node
        }

        private mutating func hex4() -> UInt32? {
            guard i + 4 <= bytes.count else { return nil }
            let hexText = bytes[i..<(i + 4)]
            let isHex: (UInt8) -> Bool = { ($0 >= 0x30 && $0 <= 0x39) || ($0 >= 0x41 && $0 <= 0x46) || ($0 >= 0x61 && $0 <= 0x66) }
            guard hexText.allSatisfy(isHex),
                  let code = UInt32(String(decoding: hexText, as: UTF8.self), radix: 16) else { return nil }
            i += 4
            return code
        }

        /// The string starting at `i` (its opening quote), with `i` moved past the closing quote.
        private mutating func string() -> String? {
            i += 1
            var out: [UInt8] = []
            while i < bytes.count {
                let byte = bytes[i]
                if byte == UInt8(ascii: "\"") {
                    i += 1
                    return String(decoding: out, as: UTF8.self)
                }
                if byte < 0x20 { return nil }
                i += 1
                guard byte == UInt8(ascii: "\\") else {
                    out.append(byte)
                    continue
                }
                guard i < bytes.count else { return nil }
                let escape = bytes[i]
                i += 1
                switch escape {
                case UInt8(ascii: "\""): out.append(0x22)
                case UInt8(ascii: "\\"): out.append(0x5C)
                case UInt8(ascii: "/"): out.append(0x2F)
                case UInt8(ascii: "b"): out.append(0x08)
                case UInt8(ascii: "f"): out.append(0x0C)
                case UInt8(ascii: "n"): out.append(0x0A)
                case UInt8(ascii: "r"): out.append(0x0D)
                case UInt8(ascii: "t"): out.append(0x09)
                case UInt8(ascii: "u"):
                    guard var code = hex4() else { return nil }
                    if code >= 0xD800 && code <= 0xDBFF {
                        guard i + 1 < bytes.count, bytes[i] == UInt8(ascii: "\\"), bytes[i + 1] == UInt8(ascii: "u")
                        else { return nil }
                        i += 2
                        guard let low = hex4(), low >= 0xDC00 && low <= 0xDFFF else { return nil }
                        code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00)
                    } else if code >= 0xDC00 && code <= 0xDFFF {
                        return nil
                    }
                    guard let scalar = Unicode.Scalar(code) else { return nil }
                    out.append(contentsOf: Array(String(Character(scalar)).utf8))
                default:
                    return nil
                }
            }
            return nil
        }

        private mutating func object(depth: Int) -> Node? {
            let node = Node(kind: .object, start: i)
            i += 1
            let afterOpen = i
            skipSpace()
            node.open = afterOpen..<i
            var dictionary: [String: Any] = [:]
            if i < bytes.count, bytes[i] == UInt8(ascii: "}") {
                i += 1
                node.end = i
                node.value = dictionary
                return node
            }
            while true {
                guard i < bytes.count, bytes[i] == UInt8(ascii: "\"") else { return nil }
                let keyStart = i
                guard let key = string() else { return nil }
                let keyEnd = i
                skipSpace()
                guard i < bytes.count, bytes[i] == UInt8(ascii: ":") else { return nil }
                i += 1
                skipSpace()
                if node.colon == nil { node.colon = keyEnd..<i }
                guard let child = value(depth: depth + 1) else { return nil }
                // A key written twice: which one counts is up to the reader, so this file is not followed.
                guard dictionary[key] == nil else { return nil }
                dictionary[key] = child.value
                node.members.append(Node.Member(key: key, keyRange: keyStart..<keyEnd, value: child))
                let afterValue = i
                skipSpace()
                guard i < bytes.count else { return nil }
                if bytes[i] == UInt8(ascii: ",") {
                    i += 1
                    skipSpace()
                    node.separators.append(afterValue..<i)
                    continue
                }
                guard bytes[i] == UInt8(ascii: "}") else { return nil }
                node.close = afterValue..<i
                i += 1
                node.end = i
                node.value = dictionary
                return node
            }
        }

        private mutating func array(depth: Int) -> Node? {
            let node = Node(kind: .array, start: i)
            i += 1
            let afterOpen = i
            skipSpace()
            node.open = afterOpen..<i
            var list: [Any] = []
            if i < bytes.count, bytes[i] == UInt8(ascii: "]") {
                i += 1
                node.end = i
                node.value = list
                return node
            }
            while true {
                guard let child = value(depth: depth + 1) else { return nil }
                list.append(child.value)
                node.items.append(child)
                let afterValue = i
                skipSpace()
                guard i < bytes.count else { return nil }
                if bytes[i] == UInt8(ascii: ",") {
                    i += 1
                    skipSpace()
                    node.separators.append(afterValue..<i)
                    continue
                }
                guard bytes[i] == UInt8(ascii: "]") else { return nil }
                node.close = afterValue..<i
                i += 1
                node.end = i
                node.value = list
                return node
            }
        }
    }

    // MARK: - Writing

    /// The file's layout for what Keel writes on lines of their own: one level of indent, the line ending and the
    /// colon of its root object's first key.
    struct Layout {
        var indent: [UInt8]
        var newline: [UInt8]
        var colon: [UInt8]

        static let standard = Layout(indent: [0x20, 0x20], newline: [0x0A], colon: Array(": ".utf8))

        init(indent: [UInt8], newline: [UInt8], colon: [UInt8]) {
            self.indent = indent
            self.newline = newline
            self.colon = colon
        }

        /// The layout `root` shows: the white space after its "{" up to its first key gives the indent and the line
        /// ending, its first key's colon the colon. The standard layout for what it does not show.
        init(root: Node, source: [UInt8]) {
            self = .standard
            guard root.hasItems else { return }
            if let range = root.colon {
                let text = Array(source[range])
                if !text.contains(0x0A) && !text.contains(0x0D) { colon = text }
            }
            if let range = root.open {
                let pad = Array(source[range])
                if let lineFeed = pad.lastIndex(of: 0x0A) {
                    let lead = Array(pad[(lineFeed + 1)...])
                    if lead.allSatisfy({ $0 == 0x20 || $0 == 0x09 }) { indent = lead }
                    newline = lineFeed > 0 && pad[lineFeed - 1] == 0x0D ? [0x0D, 0x0A] : [0x0A]
                }
            }
        }
    }

    /// The spacing of an object or list written on one line: after its bracket, between items (with the comma),
    /// before its closing bracket, and around a key's colon.
    struct Inline {
        var open: [UInt8]
        var separator: [UInt8]
        var close: [UInt8]
        var colon: [UInt8]
    }

    enum Mode {
        /// Each key or item on a line of its own, indented by depth.
        case lines
        case inline(Inline)
    }

    struct Writer {
        let source: [UInt8]
        let layout: Layout
        var out: [UInt8] = []

        init(source: [UInt8], layout: Layout) {
            self.source = source
            self.layout = layout
        }

        /// Writes `value`. `guide` is the same place in the file as it was: copied as it is when the value did not
        /// change, otherwise it gives the key order, the keys' own text and the spacing.
        mutating func write(_ value: Any, guide: Node?, mode: Mode, depth: Int) {
            if let guide = guide, UserFileJSON.same(value, guide.value) {
                out.append(contentsOf: source[guide.start..<guide.end])
                return
            }
            if let dictionary = value as? [String: Any] {
                writeObject(dictionary, guide: guide?.kind == .object ? guide : nil, mode: mode, depth: depth)
            } else if let list = value as? [Any] {
                writeArray(list, guide: guide?.kind == .array ? guide : nil, mode: mode, depth: depth)
            } else {
                out.append(contentsOf: Array(UserFileJSON.leafText(value).utf8))
            }
        }

        /// One line for an object or list the file has on one line (with something in it), and for everything inside
        /// one; lines of their own otherwise.
        private func lineMode(for guide: Node?, parent: Mode) -> Mode {
            if let guide = guide, guide.hasItems,
               !source[guide.start..<guide.end].contains(where: { $0 == 0x0A || $0 == 0x0D }) {
                var parentColon = layout.colon
                if case .inline(let outer) = parent { parentColon = outer.colon }
                let colon = guide.colon.map { Array(source[$0]) } ?? parentColon
                let separator = guide.separators.first.map { Array(source[$0]) }
                    ?? (colon.last == 0x20 ? Array(", ".utf8) : Array(",".utf8))
                return .inline(Inline(open: guide.open.map { Array(source[$0]) } ?? [],
                                      separator: separator,
                                      close: guide.close.map { Array(source[$0]) } ?? [],
                                      colon: colon))
            }
            if case .inline = parent { return parent }
            return .lines
        }

        private mutating func indent(_ depth: Int) {
            for _ in 0..<max(depth, 0) { out.append(contentsOf: layout.indent) }
        }

        /// What goes before item `index`: the file's own spacing at that place (`guide`, the object or list as it was,
        /// when it had items), else the line break and indent, or the one-line spacing.
        private mutating func beforeItem(_ index: Int, guide: Node?, mode: Mode, depth: Int) {
            if let guide = guide, guide.hasItems {
                if index == 0, let open = guide.open {
                    out.append(contentsOf: source[open])
                    return
                }
                if index > 0, index - 1 < guide.separators.count {
                    out.append(contentsOf: source[guide.separators[index - 1]])
                    return
                }
            }
            switch mode {
            case .lines:
                if index > 0 { out.append(UInt8(ascii: ",")) }
                out.append(contentsOf: layout.newline)
                indent(depth + 1)
            case .inline(let inline):
                out.append(contentsOf: index == 0 ? inline.open : inline.separator)
            }
        }

        private mutating func beforeClose(guide: Node?, mode: Mode, depth: Int) {
            if let guide = guide, guide.hasItems, let close = guide.close {
                out.append(contentsOf: source[close])
                return
            }
            switch mode {
            case .lines:
                out.append(contentsOf: layout.newline)
                indent(depth)
            case .inline(let inline):
                out.append(contentsOf: inline.close)
            }
        }

        private mutating func writeObject(_ dictionary: [String: Any], guide: Node?, mode parent: Mode, depth: Int) {
            if dictionary.isEmpty {
                out.append(contentsOf: Array("{}".utf8))
                return
            }
            var keys: [String] = []
            var known: [String: Node.Member] = [:]
            for member in guide?.members ?? [] where dictionary[member.key] != nil {
                keys.append(member.key)
                known[member.key] = member
            }
            keys += dictionary.keys.filter { known[$0] == nil }.sorted()
            let mode = lineMode(for: guide, parent: parent)
            var colon = layout.colon
            if case .inline(let inline) = mode { colon = inline.colon }
            out.append(UInt8(ascii: "{"))
            for (index, key) in keys.enumerated() {
                guard let child = dictionary[key] else { continue }
                beforeItem(index, guide: guide, mode: mode, depth: depth)
                if let member = known[key] {
                    out.append(contentsOf: source[member.keyRange])
                } else {
                    out.append(contentsOf: Array(UserFileJSON.quoted(key).utf8))
                }
                out.append(contentsOf: colon)
                write(child, guide: known[key]?.value, mode: mode, depth: depth + 1)
            }
            beforeClose(guide: guide, mode: mode, depth: depth)
            out.append(UInt8(ascii: "}"))
        }

        private mutating func writeArray(_ list: [Any], guide: Node?, mode parent: Mode, depth: Int) {
            if list.isEmpty {
                out.append(contentsOf: Array("[]".utf8))
                return
            }
            let old = guide?.items ?? []
            var used = [Bool](repeating: false, count: old.count)
            let mode = lineMode(for: guide, parent: parent)
            out.append(UInt8(ascii: "["))
            for (index, item) in list.enumerated() {
                // The item's place in the file: an item that is the same (copied as it was), else the one at this
                // index (its key order and spacing).
                var itemGuide: Node?
                if let match = old.indices.first(where: { !used[$0] && UserFileJSON.same(item, old[$0].value) }) {
                    used[match] = true
                    itemGuide = old[match]
                } else if index < old.count {
                    itemGuide = old[index]
                }
                beforeItem(index, guide: guide, mode: mode, depth: depth)
                write(item, guide: itemGuide, mode: mode, depth: depth + 1)
            }
            beforeClose(guide: guide, mode: mode, depth: depth)
            out.append(UInt8(ascii: "]"))
        }
    }
}
