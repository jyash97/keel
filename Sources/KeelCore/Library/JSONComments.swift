// JSONComments.swift
// Layer: KeelCore / Library (pure rules).
// Gemini CLI reads its settings.json with comments allowed (`// note` and `/* note */`), and some
// people keep their Cursor config the same way. `JSONSerialization` refuses such a file, so the
// Library would silently show no MCP servers for it. `strip` removes the comments (and nothing
// else) so the normal parser can read it. Text inside strings is left alone, so a URL such as
// "https://x.dev" keeps its two slashes.
//
// In JS terms: a few lines of `strip-json-comments`.
import Foundation

public enum JSONComments {
    /// The same bytes without `//…` and `/*…*/` comments. Line breaks are kept (inside a block
    /// comment too), so positions in an error message still line up.
    public static func strip(_ data: Data) -> Data {
        let bytes = [UInt8](data)
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count)
        let quote: UInt8 = 0x22
        let backslash: UInt8 = 0x5C
        let slash: UInt8 = 0x2F
        let star: UInt8 = 0x2A
        let newline: UInt8 = 0x0A
        var i = 0
        var inString = false
        while i < bytes.count {
            let b = bytes[i]
            if inString {
                out.append(b)
                if b == backslash, i + 1 < bytes.count {
                    out.append(bytes[i + 1])
                    i += 2
                    continue
                }
                if b == quote { inString = false }
                i += 1
                continue
            }
            if b == quote {
                inString = true
                out.append(b)
                i += 1
                continue
            }
            if b == slash, i + 1 < bytes.count, bytes[i + 1] == slash {
                // A line comment: skip up to (not including) the line break.
                i += 2
                while i < bytes.count && bytes[i] != newline { i += 1 }
                continue
            }
            if b == slash, i + 1 < bytes.count, bytes[i + 1] == star {
                // A block comment: skip to the closing "*/" (or the end of the data).
                i += 2
                while i < bytes.count {
                    if bytes[i] == star, i + 1 < bytes.count, bytes[i + 1] == slash {
                        i += 2
                        break
                    }
                    if bytes[i] == newline { out.append(newline) }
                    i += 1
                }
                out.append(0x20)
                continue
            }
            out.append(b)
            i += 1
        }
        return Data(out)
    }
}
