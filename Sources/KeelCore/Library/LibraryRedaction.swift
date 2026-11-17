// LibraryRedaction.swift
// Layer: KeelCore / Library (pure rules).
// Makes MCP server commands and hook commands safe to show and to write into a lockfile:
//  - the existing `ProcessClassifier.redactedArguments` masks the value of `--token x`,
//    `API_KEY=x`, `Authorization:` headers and the user:password in a URL;
//  - the value of an HTTP header given on the command line is masked (`--header X-API-Key:abc`,
//    `-H "X-Api-Key: abc"`), and so is the value of any `name:value` argument whose name says
//    secret (`key`, `token`, `auth`, `secret`, `passw`, `cookie`, `session`);
//  - query strings and #fragments are removed from URLs ("https://x.dev/mcp?key=abc" becomes
//    "https://x.dev/mcp"), and a long key-like part of the path is masked
//    ("https://mcp.zapier.com/api/mcp/s/<key>/mcp" keeps its host and short words);
//  - well-known token shapes (Bearer values, sk-..., sk_live_..., ghp_..., glpat-..., AIza...,
//    xoxb-... and a few more) are masked wherever they appear, and so is any long token of letters
//    and digits that is not the first word of the command (a key pasted without a flag).
// Environment VALUES are never read into the Library at all; only their names are kept.
import Foundation

public enum LibraryRedaction {
    /// A command line is cut here (after masking) so a pasted script cannot fill the screen.
    public static let maxLength = 300

    private static let mask = "•••"

    /// Words in the name of a `name:value` argument that mean the value is a secret.
    private static let secretNameWords = ["key", "token", "auth", "secret", "passw", "cookie", "session"]

    // MARK: - Commands

    /// An MCP server: `command args...` (stdio) or its URL (http / sse), masked.
    public static func mcpCommand(command: String?, args: [String], url: String?) -> String {
        var tokens: [String] = []
        if let command = command, !command.isEmpty {
            tokens.append(command)
            tokens.append(contentsOf: args)
        } else if let url = url, !url.isEmpty {
            tokens.append(url)
        } else {
            return ""
        }
        return finish(tokens)
    }

    /// A hook command is one shell string. Header flags are masked on the whole string first (a
    /// header value can contain spaces), then it is split on spaces so the same flag rules apply.
    public static func hookCommand(_ command: String) -> String {
        let prepared = maskHeaderFlags(inCommand: command)
        let tokens = prepared.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" || $0 == "\r" })
            .map { String($0) }
        if tokens.isEmpty { return "" }
        return finish(tokens)
    }

    /// A masked copy of an argument list, for keeping in memory between scans: no secret stays
    /// behind. Package names and URLs without secrets are unchanged, so the security rules still
    /// work on the result (`•••` never creates or hides a pattern). `isCommandFirst` leaves the
    /// first item (the executable) out of the long-token rule.
    public static func maskArgs(_ args: [String], isCommandFirst: Bool = false) -> [String] {
        maskList(args, skipLongTokenCheckOnFirst: isCommandFirst)
    }

    /// A server with its command, arguments and address masked (see `maskArgs`).
    public static func masked(_ server: RawMcpServer) -> RawMcpServer {
        var copy = server
        if let command = server.command, !command.isEmpty {
            copy.command = maskList([command], skipLongTokenCheckOnFirst: true).first ?? command
        }
        copy.args = maskArgs(server.args)
        if let url = server.url, !url.isEmpty {
            copy.url = maskArgs([url]).first ?? url
        }
        return copy
    }

    private static func finish(_ tokens: [String]) -> String {
        let list = maskList(tokens, skipLongTokenCheckOnFirst: true)
        var out = maskTokens(list.joined(separator: " "))
        if out.count > maxLength { out = String(out.prefix(maxLength - 1)) + "…" }
        return out
    }

    private static func maskList(_ tokens: [String], skipLongTokenCheckOnFirst: Bool) -> [String] {
        let prepared = maskHeaderTokens(tokens)
        let redacted = ProcessClassifier.redactedArguments(args: prepared, isAgent: false)
        var out: [String] = []
        for (index, token) in redacted.enumerated() {
            var text = maskKnownShapes(maskUrlPathSecrets(stripQueries(token)))
            if !(skipLongTokenCheckOnFirst && index == 0) && looksLikeLongSecret(text) { text = mask }
            out.append(text)
        }
        return out
    }

    // MARK: - Headers and name:value arguments

    /// On a whole command string: the value of `-H` / `--header` / `--headers` is masked from the
    /// colon on, quoted ("X-Api-Key: abc") or not (X-API-Key:abc).
    static func maskHeaderFlags(inCommand command: String) -> String {
        var out = command
        out = out.replacingOccurrences(of: #"(\s(?:-H|--headers?)(?:\s+|=))(["'])([^"':\s]+:)[^"']*\2"#,
                                       with: "$1$2$3" + mask + "$2", options: .regularExpression)
        out = out.replacingOccurrences(of: #"(\s(?:-H|--headers?)(?:\s+|=))([A-Za-z0-9_-]+:)\S+"#,
                                       with: "$1$2" + mask, options: .regularExpression)
        return out
    }

    /// On separate arguments: the argument after `-H` / `--header` / `--headers` (or the part after
    /// `--header=`) is masked from its first colon on; an argument shaped like `name:value` whose
    /// name says secret keeps `name:` and loses the value. When the value is in the next argument
    /// (the argument ends at the colon), that argument is masked whole.
    static func maskHeaderTokens(_ tokens: [String]) -> [String] {
        var out: [String] = []
        var afterHeaderFlag = false
        var maskNextWhole = false
        for token in tokens {
            if maskNextWhole {
                maskNextWhole = false
                afterHeaderFlag = false
                // A following flag means there was no value to hide.
                if token.hasPrefix("-") {
                    out.append(token)
                } else {
                    out.append(mask)
                }
                continue
            }
            if afterHeaderFlag {
                afterHeaderFlag = false
                if let colon = token.firstIndex(of: ":") {
                    let head = String(token[token.startIndex...colon])
                    let rest = String(token[token.index(after: colon)...])
                    if rest.trimmingCharacters(in: .whitespaces).isEmpty {
                        out.append(head)
                        maskNextWhole = true
                    } else {
                        out.append(head + mask)
                    }
                    continue
                }
            }
            if token == "-H" || token == "--header" || token == "--headers" {
                afterHeaderFlag = true
                out.append(token)
                continue
            }
            if let equals = token.firstIndex(of: "="),
               token[token.startIndex..<equals] == "--header" || token[token.startIndex..<equals] == "--headers" {
                let flag = String(token[token.startIndex...equals])
                let value = String(token[token.index(after: equals)...])
                if let colon = value.firstIndex(of: ":") {
                    out.append(flag + String(value[value.startIndex...colon]) + mask)
                } else {
                    out.append(token)
                }
                continue
            }
            if let split = secretNamedValue(token) {
                out.append(split.head + (split.rest.isEmpty ? "" : mask))
                if split.rest.isEmpty { maskNextWhole = true }
                continue
            }
            out.append(token)
        }
        return out
    }

    /// `X-Api-Key:abc`, `"token:abc"` or `session:`: the part up to and including the colon, and
    /// the rest, when the name before the colon says secret. Nil for anything else (a URL such as
    /// `https://x.dev` has `https` as its name, which says nothing).
    private static func secretNamedValue(_ token: String) -> (head: String, rest: String)? {
        var index = token.startIndex
        if index < token.endIndex, token[index] == "\"" || token[index] == "'" {
            index = token.index(after: index)
        }
        let nameStart = index
        while index < token.endIndex {
            let scalar = token[index].unicodeScalars.first?.value ?? 0
            let isNameChar = (scalar >= 0x30 && scalar <= 0x39) || (scalar >= 0x41 && scalar <= 0x5A)
                || (scalar >= 0x61 && scalar <= 0x7A) || scalar == 0x5F || scalar == 0x2D
            if !isNameChar { break }
            index = token.index(after: index)
        }
        guard index > nameStart, index < token.endIndex, token[index] == ":" else { return nil }
        let name = token[nameStart..<index].lowercased()
        guard secretNameWords.contains(where: { name.contains($0) }) else { return nil }
        let rest = String(token[token.index(after: index)...])
        if rest.hasPrefix("//") { return nil }
        return (String(token[token.startIndex...index]), rest)
    }

    // MARK: - URLs and token shapes

    /// "https://host/path?token=abc" becomes "https://host/path" (also for wss:// and ws://).
    public static func stripQueries(_ text: String) -> String {
        text.replacingOccurrences(of: #"((?:https?|wss?)://[^\s?#"']*)\?[^\s"']*"#, with: "$1",
                                  options: .regularExpression)
    }

    /// A URL token whose path holds a secret ("https://mcp.zapier.com/api/mcp/s/<key>/mcp",
    /// ".../sse/<token>"): the #fragment is dropped and each path part that looks like a key is
    /// replaced by the mask. The host and short parts (api, mcp, v1, sse) stay. Anything that is
    /// not a http / https / ws / wss address is returned unchanged.
    static func maskUrlPathSecrets(_ token: String) -> String {
        let lowered = token.lowercased()
        var schemeLength = 0
        for scheme in ["https://", "http://", "wss://", "ws://"] where lowered.hasPrefix(scheme) {
            schemeLength = scheme.count
            break
        }
        if schemeLength == 0 { return token }
        var text = token
        if let hash = text.firstIndex(of: "#") {
            text = String(text[text.startIndex..<hash])
        }
        let rest = String(text.dropFirst(schemeLength))
        guard let slash = rest.firstIndex(of: "/") else { return text }
        let host = String(rest[rest.startIndex..<slash])
        if host.isEmpty { return text }
        let path = String(rest[slash...])
        let cleaned = path.components(separatedBy: "/").map { part -> String in
            looksLikePathSecret(part) ? mask : part
        }
        return String(text.prefix(schemeLength)) + host + cleaned.joined(separator: "/")
    }

    /// One part of a URL path that is most likely a key: 20 or more characters of letters, digits
    /// and "_-.~=+%" that mix letters and digits; or a UUID; or 24 or more characters of base64url
    /// that mix upper and lower case letters. Words such as "mcp", "v1" and "sse" never match.
    static func looksLikePathSecret(_ part: String) -> Bool {
        let count = part.utf8.count
        if count < 20 { return false }
        if isUuidShaped(part) { return true }
        var hasLetter = false
        var hasDigit = false
        var hasUpper = false
        var hasLower = false
        var isBase64Url = true
        for scalar in part.unicodeScalars {
            switch scalar.value {
            case 0x30...0x39:
                hasDigit = true
            case 0x41...0x5A:
                hasLetter = true
                hasUpper = true
            case 0x61...0x7A:
                hasLetter = true
                hasLower = true
            case 0x5F, 0x2D:
                break
            case 0x2E, 0x7E, 0x3D, 0x2B, 0x25:
                isBase64Url = false
            default:
                return false
            }
        }
        if hasLetter && hasDigit { return true }
        return isBase64Url && count >= 24 && hasUpper && hasLower
    }

    /// 8-4-4-4-12 hexadecimal digits.
    private static func isUuidShaped(_ part: String) -> Bool {
        let scalars = Array(part.unicodeScalars)
        if scalars.count != 36 { return false }
        for (index, scalar) in scalars.enumerated() {
            let isDashPlace = index == 8 || index == 13 || index == 18 || index == 23
            if isDashPlace {
                if scalar.value != 0x2D { return false }
                continue
            }
            let v = scalar.value
            let isHex = (v >= 0x30 && v <= 0x39) || (v >= 0x41 && v <= 0x46) || (v >= 0x61 && v <= 0x66)
            if !isHex { return false }
        }
        return true
    }

    /// Masks values that look like credentials, wherever they sit in the text: Bearer / Basic
    /// values, well-known key shapes, and any word (except the first) that is a long run of
    /// letters and digits.
    public static func maskTokens(_ text: String) -> String {
        var out = maskKnownShapes(text)
        let words = out.components(separatedBy: " ")
        if words.count > 1 {
            var changed = false
            var rebuilt: [String] = []
            for (index, word) in words.enumerated() {
                if index > 0 && looksLikeLongSecret(word) {
                    rebuilt.append(mask)
                    changed = true
                } else {
                    rebuilt.append(word)
                }
            }
            if changed { out = rebuilt.joined(separator: " ") }
        }
        return out
    }

    private static func maskKnownShapes(_ text: String) -> String {
        var out = text
        out = out.replacingOccurrences(of: #"(?i)\b(bearer|basic)\s+[A-Za-z0-9._~+/=-]{8,}"#,
                                       with: "$1 " + mask, options: .regularExpression)
        let shapes = [#"sk-[A-Za-z0-9_-]{10,}"#,
                      #"(?:sk|rk)_(?:live|test)_[A-Za-z0-9]{10,}"#,
                      #"gh[pousr]_[A-Za-z0-9]{16,}"#,
                      #"github_pat_[A-Za-z0-9_]{20,}"#,
                      #"glpat-[A-Za-z0-9_-]{16,}"#,
                      #"xox[abprs]-[A-Za-z0-9-]{10,}"#,
                      #"AKIA[0-9A-Z]{12,}"#,
                      #"AIza[0-9A-Za-z_-]{30,}"#,
                      #"eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}"#,
                      #"tvly-[A-Za-z0-9-]{10,}"#,
                      #"hf_[A-Za-z0-9]{20,}"#,
                      #"npm_[A-Za-z0-9]{30,}"#,
                      #"pplx-[A-Za-z0-9]{20,}"#]
        out = out.replacingOccurrences(of: #"\b(?:"# + shapes.joined(separator: "|") + ")",
                                       with: mask, options: .regularExpression)
        return out
    }

    /// A whole word of 32 or more letters, digits, "_" and "-" that mixes letters and digits and
    /// has no "/" or "." in it: most likely a key pasted into a command.
    static func looksLikeLongSecret(_ word: String) -> Bool {
        if word.utf8.count < 32 { return false }
        var hasLetter = false
        var hasDigit = false
        for scalar in word.unicodeScalars {
            switch scalar.value {
            case 0x30...0x39: hasDigit = true
            case 0x41...0x5A, 0x61...0x7A: hasLetter = true
            case 0x5F, 0x2D: break
            default: return false
            }
        }
        return hasLetter && hasDigit
    }
}
