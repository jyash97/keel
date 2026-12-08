// AccountIdentityReader.swift
// Layer: KeelCore / Accounts (a pure parser, plus a small cached reader).
// Which Claude account is logged in to a profile folder? Claude Code writes it to `.claude.json`:
//
//     { ..., "oauthAccount": { "emailAddress": "me@work.com", "displayName": "Me",
//                              "organizationName": "Acme", ... }, ... }
//
// For the default profile that file is ~/.claude.json; for ~/.claude-work it is
// ~/.claude-work/.claude.json. The file is big (it also holds project history), so the parser walks
// its bytes and copies out ONLY the `oauthAccount` object (the same technique as ClaudeJSONSlicer),
// then keeps three text fields and throws the rest away. Nothing is stored on disk or logged.
//
// What this never does: read the Keychain, a token or `.credentials.json`. `oauthAccount` holds
// names and an id, not a login.
//
// The reader remembers the answer for a file until its size or date changes, so asking again every
// few seconds costs one `stat`. While Claude Code rewrites the file (a half-written file) the last
// good answer is kept instead of flashing "no login".
import Foundation

public enum OAuthAccountParser {

    /// The three fields, or nil when the file has no `oauthAccount` object, is not a JSON object, or
    /// the object holds none of the three.
    public static func parse(_ data: Data) -> ClaudeIdentity? {
        // A cheap look first: most files of a logged-out profile do not mention it at all.
        guard data.range(of: Data("\"oauthAccount\"".utf8)) != nil else { return nil }
        let slice: Data? = data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Data? in
            var walker = TopLevelWalker(bytes: raw)
            return walker.objectValue(forKey: "oauthAccount")
        }
        guard let bytes = slice,
              let object = (try? JSONSerialization.jsonObject(with: bytes, options: [])) as? [String: Any] else {
            return nil
        }
        let identity = ClaudeIdentity(emailAddress: field(object, "emailAddress", limit: 120),
                                      displayName: field(object, "displayName", limit: 80),
                                      organizationName: field(object, "organizationName", limit: 80))
        return identity.isEmpty ? nil : identity
    }

    private static func field(_ object: [String: Any], _ key: String, limit: Int) -> String? {
        guard let raw = object[key] as? String else { return nil }
        let clean = AccountRules.cleanText(raw, limit: limit)
        return clean.isEmpty ? nil : clean
    }
}

/// Walks the bytes of a JSON object and copies out one top-level member that is itself an object.
/// Every other value is stepped over by counting brackets outside strings, so a brace inside a
/// prompt in the project history cannot confuse it. It does not check that the whole file is valid
/// JSON; the small piece it returns is parsed by JSONSerialization, which does. Also used by ClaudeUsageCache.
struct TopLevelWalker {
    let bytes: UnsafeRawBufferPointer
    var i = 0

    init(bytes: UnsafeRawBufferPointer) {
        self.bytes = bytes
    }

    mutating func objectValue(forKey wanted: String) -> Data? {
        skipSpace()
        guard i < bytes.count, bytes[i] == 0x7B else { return nil }
        i += 1
        skipSpace()
        if i < bytes.count, bytes[i] == 0x7D { return nil }
        while true {
            skipSpace()
            guard let key = skipString() else { return nil }
            skipSpace()
            guard i < bytes.count, bytes[i] == 0x3A else { return nil }
            i += 1
            skipSpace()
            guard i < bytes.count else { return nil }
            if bytes[i] == 0x7B && keyEquals(key, wanted) {
                let start = i
                guard skipValue() else { return nil }
                return copy(start..<i)
            }
            guard skipValue() else { return nil }
            skipSpace()
            guard i < bytes.count else { return nil }
            if bytes[i] == 0x2C {
                i += 1
                continue
            }
            return nil   // the closing brace of the file: the key is not there
        }
    }

    private func isSpace(_ b: UInt8) -> Bool {
        b == 0x20 || b == 0x0A || b == 0x0D || b == 0x09
    }

    private mutating func skipSpace() {
        while i < bytes.count && isSpace(bytes[i]) { i += 1 }
    }

    /// At an opening quote: steps past the closing quote and returns the range between them.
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

    /// At the first byte of a value: steps past it (no recursion).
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
            if b == 0x2C || b == 0x7D || b == 0x5D || isSpace(b) { break }
            i += 1
        }
        return i > start
    }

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
}

/// Reads and remembers the identity of each profile folder.
public final class AccountIdentityReader {
    private struct Stamp: Equatable {
        var size: UInt64
        var modified: Date?
    }

    private struct Entry {
        var stamp: Stamp
        var identity: ClaudeIdentity?
        /// When the file was last read and parsed (see `reparseFloor`).
        var parsedAt: Date
    }

    /// Claude Code rewrites .claude.json all the time while it works (it can be many megabytes), and
    /// the panel looks every few seconds. A changed file is therefore read again only when the last
    /// read is at least this old; `force` skips the wait (the panel or Settings was just opened).
    public static let reparseFloor: TimeInterval = 60

    private let paths: Paths
    private let lock = NSLock()
    private var entries: [String: Entry] = [:]
    /// Files bigger than this are not read.
    private let maxBytes: UInt64 = 64 * 1024 * 1024

    public init(paths: Paths = .standard) {
        self.paths = paths
    }

    /// The places a profile keeps its login: ~/.claude.json first for the default profile, then
    /// `<folder>/.claude.json`. The second is used for the default profile only when the first
    /// does not exist (see `identity`).
    public static func candidatePaths(claudeDir: String, isDefault: Bool, home: String) -> [String] {
        if isDefault { return [home + "/.claude.json", claudeDir + "/.claude.json"] }
        return [claudeDir + "/.claude.json"]
    }

    /// The identity of a profile folder, or nil when there is no file or no login in it. For the
    /// default profile, ~/.claude.json decides whenever it exists, even if it holds no login (then the
    /// profile is logged out), is too big, or is cut in half while Claude Code saves it (then the last
    /// good answer for it, or nil); ~/.claude/.claude.json is looked at only when ~/.claude.json is
    /// missing, so an old file there cannot show a stale email.
    /// - force: read a changed file now, even if it was read less than `reparseFloor` ago.
    /// - now: for tests.
    public func identity(forClaudeDir dir: String, isDefault: Bool, force: Bool = false,
                         now: Date = Date()) -> ClaudeIdentity? {
        let candidates = AccountIdentityReader.candidatePaths(claudeDir: dir, isDefault: isDefault, home: paths.home)
        for (index, path) in candidates.enumerated() {
            let decidesAlone = isDefault && index == 0
            guard let stamp = stampOf(path) else { continue }
            // ~/.claude.json exists, so it decides for the default profile even when it cannot be read
            // now (too big, or cut in half below): the older ~/.claude/.claude.json must never stand in
            // for it, or a stale email from a file Claude Code no longer uses would show.
            if stamp.size > maxBytes {
                if decidesAlone { return lastGoodIdentity(path) }
                continue
            }
            if let entry = cachedEntry(path, matching: stamp) {
                if entry.identity != nil || decidesAlone { return entry.identity }
                continue
            }
            // The file changed, but it was read a moment ago and had a login then: keep that answer
            // (no read at all) until the floor has passed or the caller forces a fresh look.
            if !force, let recent = entryRead(path, within: AccountIdentityReader.reparseFloor, now: now),
               recent.identity != nil {
                return recent.identity
            }
            var half = false
            let parsed: ClaudeIdentity? = autoreleasepool { () -> ClaudeIdentity? in
                guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: []) else {
                    half = true
                    return nil
                }
                if !ClaudeJSONSlicer.looksLikeCompleteObject(data) {
                    half = true   // cut in half: Claude Code is saving it right now
                    return nil
                }
                return OAuthAccountParser.parse(data)
            }
            if half {
                // Keep the last good answer for this file; look again next time.
                if let last = lastGoodIdentity(path) { return last }
                if decidesAlone { return nil }
                continue
            }
            store(path, Entry(stamp: stamp, identity: parsed, parsedAt: now))
            if parsed != nil || decidesAlone { return parsed }
        }
        return nil
    }

    /// Whether the profile has a Claude login (`oauthAccount`): true; false only when the file that decides (see
    /// `identity`) was read whole and holds none (an API key, Bedrock or Vertex profile); nil when there is no such
    /// file, it is too big, or it could not be read whole (Claude Code is saving it). Same reads and cache as
    /// `identity`; only `.claude.json` is looked at.
    public func hasLogin(forClaudeDir dir: String, isDefault: Bool, now: Date = Date()) -> Bool? {
        if identity(forClaudeDir: dir, isDefault: isDefault, now: now) != nil { return true }
        for path in AccountIdentityReader.candidatePaths(claudeDir: dir, isDefault: isDefault, home: paths.home) {
            guard let stamp = stampOf(path) else { continue }
            // The first file that exists decides; only an answer remembered for its current size and date counts.
            guard stamp.size <= maxBytes, let entry = cachedEntry(path, matching: stamp) else { return nil }
            return entry.identity != nil
        }
        return nil
    }

    // MARK: - Small helpers

    private func stampOf(_ path: String) -> Stamp? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path) else { return nil }
        let size = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
        return Stamp(size: size, modified: attrs[.modificationDate] as? Date)
    }

    private func cachedEntry(_ path: String, matching stamp: Stamp) -> Entry? {
        lock.lock()
        defer { lock.unlock() }
        if let entry = entries[path], entry.stamp == stamp { return entry }
        return nil
    }

    /// The remembered entry for a file when it was parsed less than `seconds` before `now`.
    private func entryRead(_ path: String, within seconds: TimeInterval, now: Date) -> Entry? {
        lock.lock()
        defer { lock.unlock() }
        if let entry = entries[path], now.timeIntervalSince(entry.parsedAt) < seconds { return entry }
        return nil
    }

    /// The identity of the last good read, whatever the file looks like now (nil if none was found).
    private func lastGoodIdentity(_ path: String) -> ClaudeIdentity? {
        lock.lock()
        defer { lock.unlock() }
        return entries[path]?.identity
    }

    private func store(_ path: String, _ entry: Entry) {
        lock.lock()
        entries[path] = entry
        lock.unlock()
    }
}
