// ClaudeUsageCache.swift
// Layer: KeelCore / Usage (a pure parser, a small cached reader, and the rule that picks the newest reading).
//
// What: the usage numbers Claude Code saved itself. When Claude Code loads an account's usage (the VS Code and
// Cursor extension's "Account & usage", /usage in a terminal, and at other moments it decides), it keeps the answer
// in the profile's `.claude.json`:
//
//     { ..., "oauthAccount": { "accountUuid": "1111...", ... },
//            "cachedUsageUtilization": { "fetchedAtMs": 1765190000000, "accountUuid": "1111...",
//                                        "utilization": { "five_hour": { "utilization": 42, "resets_at": "..." },
//                                                         "seven_day": { "utilization": 12, "resets_at": "..." } },
//                                        "limits": [ { "kind": "session", "percent": 42, "resets_at": "..." } ] } }
//
// Why: Keel's other source, the status line, runs only in a terminal `claude`. The VS Code extension and the Claude
// desktop app never run it, so someone who works in the extension saw numbers from their last terminal session
// (hours or days old). Both sources describe the same account limits, so the newer one wins (`merged`).
//
// How: the file is big (project history) and Claude Code rewrites it all the time, so the reader copies out ONLY the
// two objects above with the same byte walker as `AccountIdentityReader`, keeps the numbers and the time, and throws
// the rest away. A changed file is read at most once a minute; an unchanged one costs a `stat`.
//
// Rules:
//   - Undocumented: Claude Code owns this shape, so every part is optional and anything not understood gives nothing
//     (never an error, never a wrong number). The status line still works as before.
//   - Only the login now in the folder: when the saved numbers name an account (`accountUuid`) and it is not the
//     folder's `oauthAccount`, they belong to an earlier login and are skipped.
//   - No time, no reading: without `fetchedAtMs` Keel cannot tell how old the numbers are.
//   - `"five_hour": null` is an account without a 5-hour limit (Claude Ultra): no 5-hour window, not 0%.
//   - Never read: a token, the Keychain, `.credentials.json`. No network: this only reads what Claude Code wrote.
import Foundation

/// The numbers Claude Code saved for one profile.
public struct ClaudeUsageCacheReading: Equatable {
    public var fiveHour: LimitWindow?
    public var weekly: LimitWindow?
    /// When Claude Code fetched them (`fetchedAtMs`).
    public var fetchedAt: Date

    public init(fiveHour: LimitWindow?, weekly: LimitWindow?, fetchedAt: Date) {
        self.fiveHour = fiveHour
        self.weekly = weekly
        self.fetchedAt = fetchedAt
    }
}

public enum ClaudeUsageCacheParser {

    /// The saved numbers in a `.claude.json`, or nil when there are none Keel can trust: no
    /// `cachedUsageUtilization`, no time, no window, or numbers of another login than the folder's.
    /// - now: a time more than 5 minutes ahead of it is a broken clock and is not believed.
    public static func parse(_ data: Data, now: Date = Date()) -> ClaudeUsageCacheReading? {
        guard data.range(of: Data("\"cachedUsageUtilization\"".utf8)) != nil else { return nil }
        guard let cache = object(in: data, key: "cachedUsageUtilization") else { return nil }
        let account = object(in: data, key: "oauthAccount")
        return reading(cache: cache, oauthAccount: account, now: now)
    }

    /// The rules on the two objects (split out for tests).
    static func reading(cache: [String: Any], oauthAccount: [String: Any]?, now: Date) -> ClaudeUsageCacheReading? {
        // Saved for a login that is no longer this folder's (or the folder has no login now): not this account's.
        if let savedFor = cache["accountUuid"] as? String, !savedFor.isEmpty {
            guard let current = oauthAccount?["accountUuid"] as? String, current == savedFor else { return nil }
        } else if oauthAccount == nil {
            return nil
        }
        guard let ms = ClaudeStatusParser.number(cache["fetchedAtMs"]), ms > 0 else { return nil }
        let fetchedAt = Date(timeIntervalSince1970: ms / 1000)
        guard ClaudeStatusParser.plausibleDate(fetchedAt) != nil,
              fetchedAt.timeIntervalSince(now) < 5 * 60 else { return nil }

        // The windows: under "utilization" (the shape seen so far), at the top level, or in the "limits" list.
        let utilization = cache["utilization"] as? [String: Any]
        let fiveHour = window(utilization, cache, key: "five_hour", limitKind: "session")
        let weekly = window(utilization, cache, key: "seven_day", limitKind: "weekly_all")
        guard fiveHour != nil || weekly != nil else { return nil }
        return ClaudeUsageCacheReading(fiveHour: fiveHour, weekly: weekly, fetchedAt: fetchedAt)
    }

    /// One window. A key that is there and null means "this account has no such limit": nil, and the "limits" list
    /// is not asked.
    private static func window(_ utilization: [String: Any]?, _ top: [String: Any], key: String,
                               limitKind: String) -> LimitWindow? {
        let holders: [[String: Any]] = [utilization, top].compactMap { $0 }
        for holder in holders {
            guard let value = holder[key] else { continue }
            if value is NSNull { return nil }
            if let w = limitWindow(value as? [String: Any], percentKeys: ["utilization", "used_percentage",
                                                                         "used_percent", "percent"]) {
                return w
            }
        }
        // The list form: [{ "kind": "session", "percent": 42, "resets_at": ... }].
        if let list = top["limits"] as? [[String: Any]],
           let entry = list.first(where: { ($0["kind"] as? String) == limitKind }) {
            return limitWindow(entry, percentKeys: ["percent", "utilization", "used_percentage"])
        }
        return nil
    }

    private static func limitWindow(_ d: [String: Any]?, percentKeys: [String]) -> LimitWindow? {
        guard let d = d else { return nil }
        guard let used = percentKeys.lazy.compactMap({ ClaudeStatusParser.number(d[$0]) }).first,
              used >= 0, used <= 1000 else { return nil }
        return LimitWindow(usedPercent: used, resetsAt: resetDate(d["resets_at"]))
    }

    /// `ClaudeStatusParser.parseResetDate`, and for an ISO time with more fraction digits than its parser may take
    /// ("2025-12-08T12:00:00.130457+00:00", the usage API's shape) the same time without the fraction: whole seconds
    /// are enough, and without a reset time a window never shows its reset.
    private static func resetDate(_ value: Any?) -> Date? {
        if let date = ClaudeStatusParser.parseResetDate(value) { return date }
        guard let text = value as? String, let dot = text.firstIndex(of: ".") else { return nil }
        let rest = text[text.index(after: dot)...].drop(while: { ("0"..."9").contains($0) })
        return ClaudeStatusParser.parseResetDate(String(text[..<dot]) + String(rest))
    }

    /// One top-level member that is an object, parsed; everything else in the file is stepped over.
    private static func object(in data: Data, key: String) -> [String: Any]? {
        let slice: Data? = data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Data? in
            var walker = TopLevelWalker(bytes: raw)
            return walker.objectValue(forKey: key)
        }
        guard let bytes = slice else { return nil }
        return (try? JSONSerialization.jsonObject(with: bytes, options: [])) as? [String: Any]
    }
}

/// Reads and remembers the saved numbers of each profile folder. Safe from any queue.
public final class ClaudeUsageCacheReader {
    private struct Stamp: Equatable {
        var size: UInt64
        var modified: Date?
    }

    private struct Entry {
        var stamp: Stamp
        var reading: ClaudeUsageCacheReading?
        var parsedAt: Date
    }

    /// A changed file is read again only when the last read is at least this old (Claude Code rewrites the file
    /// all the time while it works, and it can be many megabytes).
    public static let reparseFloor: TimeInterval = 60

    private let paths: Paths
    private let lock = NSLock()
    private var entries: [String: Entry] = [:]
    private let maxBytes: UInt64 = 64 * 1024 * 1024

    public init(paths: Paths = .standard) {
        self.paths = paths
    }

    /// The saved numbers of a profile folder as limits (`asOf` is when Claude Code fetched them), or nil.
    /// The file that decides is the one `AccountIdentityReader` reads the login from: ~/.claude.json for the default
    /// profile whenever it exists, else `<folder>/.claude.json`.
    public func limits(forClaudeDir dir: String, isDefault: Bool, now: Date = Date()) -> ProfileLimits? {
        let candidates = AccountIdentityReader.candidatePaths(claudeDir: dir, isDefault: isDefault, home: paths.home)
        guard let path = candidates.first(where: { FileManager.default.fileExists(atPath: $0) }),
              let found = reading(at: path, now: now) else { return nil }
        return ProfileLimits(profileDir: dir, fiveHour: found.fiveHour, weekly: found.weekly,
                             asOf: found.fetchedAt)
    }

    private func reading(at path: String, now: Date) -> ClaudeUsageCacheReading? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path) else { return nil }
        let stamp = Stamp(size: (attrs[.size] as? NSNumber)?.uint64Value ?? 0,
                          modified: attrs[.modificationDate] as? Date)
        lock.lock()
        let known = entries[path]
        lock.unlock()
        if let entry = known {
            if entry.stamp == stamp { return entry.reading }
            if now.timeIntervalSince(entry.parsedAt) < ClaudeUsageCacheReader.reparseFloor { return entry.reading }
        }
        guard stamp.size <= maxBytes else { return known?.reading }
        var half = false
        let parsed: ClaudeUsageCacheReading? = autoreleasepool { () -> ClaudeUsageCacheReading? in
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: []),
                  ClaudeJSONSlicer.looksLikeCompleteObject(data) else {
                half = true   // being saved right now: keep the last answer, look again next time
                return nil
            }
            return ClaudeUsageCacheParser.parse(data, now: now)
        }
        if half { return known?.reading }
        lock.lock()
        entries[path] = Entry(stamp: stamp, reading: parsed, parsedAt: now)
        lock.unlock()
        return parsed
    }
}

public enum ClaudeLimitSources {

    /// One reading per profile from the two sources: the status line's (`status`, from `ClaudeStatusParser.limits`)
    /// and Claude Code's saved numbers (`saved`). The newer reading decides the time and which windows there are;
    /// each window is the highest of the two within the same window (`LimitMerge.window`, usage only goes up until a
    /// reset). The spend limit only comes with the status line and is kept from it. Sorted by profile folder.
    public static func merged(status: [ProfileLimits], saved: [ProfileLimits]) -> [ProfileLimits] {
        var groups: [String: [ProfileLimits]] = [:]
        for reading in status + saved {
            groups[ProfileDiscovery.matchKey(reading.profileDir), default: []].append(reading)
        }
        return groups.values.compactMap { all -> ProfileLimits? in
            guard let newest = all.max(by: { $0.asOf < $1.asOf }) else { return nil }
            if all.count == 1 { return newest }
            let named = status.first { ProfileDiscovery.matchKey($0.profileDir) == ProfileDiscovery.matchKey(newest.profileDir) }
            return ProfileLimits(profileDir: named?.profileDir ?? newest.profileDir,
                                 fiveHour: LimitMerge.window(base: newest.fiveHour, others: all.compactMap { $0.fiveHour }),
                                 weekly: LimitMerge.window(base: newest.weekly, others: all.compactMap { $0.weekly }),
                                 asOf: newest.asOf,
                                 spendLimit: all.compactMap { $0.spendLimit }.first)
        }
        .sorted { $0.profileDir < $1.profileDir }
    }
}
