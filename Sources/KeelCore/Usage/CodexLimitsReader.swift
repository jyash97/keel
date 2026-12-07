// CodexLimitsReader.swift
// Layer: KeelCore / Usage / services.
// Best-effort reading of Codex usage limits. Codex writes session logs under
// <CODEX_HOME>/sessions/YYYY/MM/DD/*.jsonl, and some lines contain a "rate_limits" object.
// Session files are tried newest first (from the 7 latest day folders, at most 12 files) until one
// holds rate limits: a Codex session that just started has no limits line yet, and using only the
// newest file made the Codex row vanish while a new session was running. Only the last 256 KB of
// each file is read, and any failure quietly returns nil. A file whose size and modification time have not
// changed since the last look is not read again (its reading is kept, see `CachedReading`).
//
// Real rollout lines look like {"timestamp":"2025-01-03T12:00:00.000Z","type":"event_msg","payload":
// {"type":"token_count","info":...,"rate_limits":{"limit_id":..,"plan_type":"plus","primary":{
// "used_percent":..,"window_minutes":300,"resets_at":<unix seconds>},"secondary":{...}}}} (checked against
// codex-rs/protocol and codex-rs/rollout). The line's own `timestamp` (UTC, ISO 8601) says when the numbers
// were true; `plan_type` and `limit_id` say whose and which limit they are (silent reset detection uses them
// to tell two accounts apart). All three are optional: without a timestamp the file's modification time is
// used, as before.
// auth.json is only stat'ed (its modification time tells a new login from a reset); it is never opened.
//
// Since the usage-credits work the same object also gives `credits` ({"has_credits":true,"unlimited":false,
// "balance":"412"}: the balance is a number of credits, sent as a string, not dollars) and
// `rate_limit_reached_type` (null, or why Codex stopped: rate_limit_reached, workspace_owner_credits_depleted,
// workspace_member_credits_depleted, workspace_owner_usage_limit_reached, workspace_member_usage_limit_reached).
// Codex carries `credits` forward between snapshots when a line leaves it out, so when the newest line has none
// the older lines of the same tail are searched for the last one that had it. `used_percent` can exceed 100
// (work on credits past the included limit); it is kept as sent.
import Foundation

/// The `credits` object of Codex's `rate_limits`: whether the account can go on past its included limits.
public struct CodexCredits: Equatable, Codable {
    /// `has_credits`: the account has credits to spend.
    public var hasCredits: Bool
    /// `unlimited`: the account never runs out.
    public var unlimited: Bool
    /// `balance`: credits left (Codex sends a string such as "412"), nil when absent or unreadable.
    public var balance: Double?

    public init(hasCredits: Bool, unlimited: Bool, balance: Double?) {
        self.hasCredits = hasCredits
        self.unlimited = unlimited
        self.balance = balance
    }

    /// True when work can go on past the included limits.
    public var canContinue: Bool { hasCredits || unlimited }

    /// The `credits` object, or nil when it is missing, null or has none of the three fields.
    public static func parse(_ any: Any?) -> CodexCredits? {
        guard let d = any as? [String: Any] else { return nil }
        let has = d["has_credits"] as? Bool
        let unlimited = d["unlimited"] as? Bool
        let balance = ClaudeStatusParser.number(d["balance"]).flatMap { $0 >= 0 && $0 < 1e12 ? $0 : nil }
        guard has != nil || unlimited != nil || balance != nil else { return nil }
        return CodexCredits(hasCredits: has ?? false, unlimited: unlimited ?? false, balance: balance)
    }
}

/// What one read of Codex's session logs found: the limits as the rest of the app uses them, plus the
/// identity fields and window lengths that reset detection compares.
public struct CodexUsageReading: Equatable {
    public var limits: ProfileLimits
    /// `plan_type` of the `rate_limits` object ("plus", "pro" ...), nil when absent.
    public var planType: String?
    /// `limit_id` of the `rate_limits` object, nil when absent.
    public var limitId: String?
    /// `window_minutes` of the window shown as 5-hour and as weekly, nil when the line did not say.
    public var fiveMinutes: Double?
    public var weekMinutes: Double?
    /// auth.json's modification time in whole seconds (stat only), nil when unknown or newer than the numbers.
    public var loginTag: String?
    /// `credits` of the newest line that had it (Codex carries it forward), nil when no line in the tail had it.
    public var credits: CodexCredits?
    /// When the line `credits` came from was written (it can be older than `limits.asOf`).
    public var creditsAsOf: Date?
    /// `rate_limit_reached_type` of the newest line: nil while work can go on, else why Codex stopped
    /// (see `CodexLimitsReader` and `BlockReason.init(codexReachedType:window:)`).
    public var limitReachedType: String?

    public init(limits: ProfileLimits, planType: String?, limitId: String?,
                fiveMinutes: Double?, weekMinutes: Double?, loginTag: String? = nil,
                credits: CodexCredits? = nil, creditsAsOf: Date? = nil, limitReachedType: String? = nil) {
        self.limits = limits
        self.planType = planType
        self.limitId = limitId
        self.fiveMinutes = fiveMinutes
        self.weekMinutes = weekMinutes
        self.loginTag = loginTag
        self.credits = credits
        self.creditsAsOf = creditsAsOf
        self.limitReachedType = limitReachedType
    }

    /// Codex's default limit bucket. A missing `limit_id` is this one (Codex's own rule, core/src/state/session.rs).
    /// Reset detection, the usage history and the credits rules watch only this bucket.
    public static let defaultBucket = "codex"

    /// True for numbers of the default bucket (`limitId` missing or "codex").
    public var isDefaultBucket: Bool { (limitId ?? CodexUsageReading.defaultBucket) == CodexUsageReading.defaultBucket }
}

public final class CodexLimitsReader {
    private let paths: Paths
    private let fm = FileManager.default
    private let tailBytes: UInt64 = 256 * 1024

    /// The reading of each rollout file at its last look, keyed by path, with the file's size and modification time
    /// then and the Codex folder it was read for. A file that has not changed since is not read again: with no Codex
    /// running, the once-a-minute look is then a few directory listings and no file reads. Forgotten when the file
    /// leaves the newest files of its folder (`recentSessionFiles`), or its folder is no longer one of the
    /// `keptHomes` read last, so this holds at most two dozen small entries.
    private struct CachedReading {
        var size: Int
        var modified: Date
        var home: String
        var reading: CodexUsageReading?
    }
    private var readingCache: [String: CachedReading] = [:]
    /// The Codex folders read last, newest first, at most `keptHomes`. The tick reads two folders a minute with two
    /// or more accounts (the one a session runs in and the active account's own, AppModel.tick), so a read of one
    /// must not throw away the other's readings: each minute would then read up to 24 tails of 256 KB again.
    private var recentHomes: [String] = []
    static let keptHomes = 2
    /// The tick reads on the work queue; the lock only guards the cache in case another queue ever reads too.
    private let cacheLock = NSLock()

    /// How many files have a remembered reading (tests check that the cache stays small).
    var cachedReadingCount: Int {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return readingCache.count
    }

    public init(paths: Paths = .standard) {
        self.paths = paths
    }

    public func read(codexHome: String? = nil) -> ProfileLimits? {
        readDetailed(codexHome: codexHome)?.limits
    }

    /// Other rollouts written this close to the newest one count as sessions running at the same time.
    static let parallelSpan: TimeInterval = 15 * 60
    /// At most this many of them are read as well.
    static let parallelFiles = 3

    /// Like `read`, with the plan, the limit id and the window lengths of the same line.
    /// The numbers are those of the newest file that has any, raised to the highest percent of the same window
    /// (`merged`) in up to `parallelFiles` other rollouts written within `parallelSpan` of it: each Codex session
    /// writes the limits of its own last turn, so the newest file can hold older, lower numbers.
    public func readDetailed(codexHome: String? = nil) -> CodexUsageReading? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        let home = codexHome ?? paths.codexHome
        let files = recentSessionFiles(in: home + "/sessions")
        // Of this folder, only the files listed now can be asked for again. Another folder's readings stay while
        // that folder is one of the `keptHomes` read last.
        let listed = Set(files.map { $0.url.path })
        recentHomes.removeAll { $0 == home }
        recentHomes.insert(home, at: 0)
        if recentHomes.count > CodexLimitsReader.keptHomes {
            recentHomes.removeLast(recentHomes.count - CodexLimitsReader.keptHomes)
        }
        let kept = Set(recentHomes)
        readingCache = readingCache.filter { entry in
            entry.value.home == home ? listed.contains(entry.key) : kept.contains(entry.value.home)
        }
        for (index, entry) in files.enumerated() {
            guard var result = cachedReading(entry, home: home) else { continue }
            var others: [CodexUsageReading] = []
            for other in files.dropFirst(index + 1).prefix(CodexLimitsReader.parallelFiles)
            where entry.date.timeIntervalSince(other.date) <= CodexLimitsReader.parallelSpan {
                if let found = cachedReading(other, home: home) { others.append(found) }
            }
            let loginAt = CodexLimitsReader.authModified(codexHome: home)
            result = CodexLimitsReader.merged(result, with: others, loginAt: loginAt)
            result.loginTag = CodexLimitsReader.loginTag(authModified: loginAt, numbersAt: result.limits.asOf)
            return result
        }
        return nil
    }

    /// `primary` (the newest file's numbers) with each window raised to the highest percent of the same window
    /// (`LimitMerge`) among `others`, the readings of rollouts written at about the same time. Only readings of the
    /// same limit bucket and plan count, and none from before the current login (`loginAt`, auth.json's time): those
    /// may be another account's. `asOf` becomes the newest time of the readings that share a window with the result.
    /// The plan, limit id, credits and `rate_limit_reached_type` stay the primary's.
    public static func merged(_ primary: CodexUsageReading, with others: [CodexUsageReading],
                              loginAt: Date?) -> CodexUsageReading {
        let bucket = { (reading: CodexUsageReading) in reading.limitId ?? CodexUsageReading.defaultBucket }
        let same = others.filter { other in
            bucket(other) == bucket(primary)
                && (other.planType == nil || primary.planType == nil || other.planType == primary.planType)
                && (loginAt.map { other.limits.asOf >= $0 } ?? true)
        }
        guard !same.isEmpty else { return primary }
        var out = primary
        out.limits.fiveHour = LimitMerge.window(base: primary.limits.fiveHour, others: same.compactMap { $0.limits.fiveHour })
        out.limits.weekly = LimitMerge.window(base: primary.limits.weekly, others: same.compactMap { $0.limits.weekly })
        for other in same where LimitMerge.sameWindow(other.limits.fiveHour, out.limits.fiveHour)
            || LimitMerge.sameWindow(other.limits.weekly, out.limits.weekly) {
            if other.limits.asOf > out.limits.asOf { out.limits.asOf = other.limits.asOf }
        }
        return out
    }

    /// auth.json's modification time, nil when it is missing or unreadable. A stat only: the file holds the Codex
    /// login and is never opened.
    static func authModified(codexHome: String) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: codexHome + "/auth.json"))?[.modificationDate] as? Date
    }

    /// The login tag: auth.json's modification time (`authModified`) as whole seconds, when it is not later than the
    /// numbers. Nil when unknown, or written after these numbers (a login after them must not be pinned on them).
    static func loginTag(authModified modified: Date?, numbersAt: Date) -> String? {
        guard let modified = modified, modified <= numbersAt else { return nil }
        let seconds = modified.timeIntervalSince1970
        guard seconds.isFinite, abs(seconds) < 1e15 else { return nil }
        return String(Int(seconds))
    }

    /// `reading(in:)` for a listed file, from the cache when the file's size and time are what they were at the
    /// last read for the same folder (the reading depends on nothing else: the bytes, the time and the folder).
    private func cachedReading(_ entry: (url: URL, date: Date, size: Int?), home: String) -> CodexUsageReading? {
        let path = entry.url.path
        if let size = entry.size, let hit = readingCache[path],
           hit.size == size, hit.modified == entry.date, hit.home == home {
            return hit.reading
        }
        let found = reading(in: entry.url, modified: entry.date, home: home)
        if let size = entry.size {
            readingCache[path] = CachedReading(size: size, modified: entry.date, home: home, reading: found)
        }
        return found
    }

    /// The newest rate-limit line in one file, or nil.
    private func reading(in file: URL, modified: Date, home: String) -> CodexUsageReading? {
        guard let tail = readTail(of: file) else { return nil }
        // Scan lines from the end for the newest one that mentions rate_limits.
        let lines = String(decoding: tail, as: UTF8.self).split(separator: "\n")
        var found: CodexUsageReading?
        for line in lines.reversed() where line.contains("rate_limits") {
            guard let data = line.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data),
                  let limits = CodexLimitsReader.findDictionary(forKey: "rate_limits", in: json) else { continue }
            // When the numbers were true: the line's own timestamp (never later than the file's last
            // write, give or take clock noise), else the file's modification time.
            let observedAt = CodexLimitsReader.lineTime(of: json, fileTime: modified)
            if var result = found {
                // An older line, read only for the credits the newest one left out (Codex carries them forward).
                guard line.contains("credits"), let credits = CodexCredits.parse(limits["credits"]) else { continue }
                result.credits = credits
                result.creditsAsOf = observedAt
                return result
            }
            guard let result = CodexLimitsReader.buildReading(from: limits, observedAt: observedAt, home: home) else { continue }
            if result.credits != nil { return result }
            found = result
        }
        return found
    }

    /// The `timestamp` of a rollout line ("2025-01-03T12:00:00.000Z"), or `fileTime` when the line has
    /// none, cannot be read, or lies more than 5 minutes after the file was last written.
    static func lineTime(of json: Any, fileTime: Date) -> Date {
        guard let root = json as? [String: Any],
              let text = root["timestamp"] as? String,
              let parsed = ClaudeStatusParser.parseResetDate(text),
              parsed <= fileTime.addingTimeInterval(300) else { return fileTime }
        return parsed
    }

    // MARK: - Finding the file

    /// Session files from the 7 most recent day folders (year / month / day), newest first by
    /// modification time, at most 12. A resumed session appends to its original day's file, which
    /// can be older than the newest folder, so several days are looked at.
    private func recentSessionFiles(in root: String) -> [(url: URL, date: Date, size: Int?)] {
        let maxFolders = 7
        var dayFolders: [String] = []
        outer: for year in subfolders(of: root) {
            for month in subfolders(of: root + "/" + year) {
                for day in subfolders(of: root + "/" + year + "/" + month) {
                    dayFolders.append(root + "/" + year + "/" + month + "/" + day)
                    if dayFolders.count == maxFolders { break outer }
                }
            }
        }
        var files: [(url: URL, date: Date, size: Int?)] = []
        for folder in dayFolders {
            let url = URL(fileURLWithPath: folder)
            for name in (try? fm.contentsOfDirectory(atPath: folder)) ?? [] where name.hasSuffix(".jsonl") {
                let file = url.appendingPathComponent(name)
                let values = try? file.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
                guard let date = values?.contentModificationDate else { continue }
                files.append((file, date, values?.fileSize))
            }
        }
        files.sort { $0.date > $1.date }
        return Array(files.prefix(12))
    }

    /// Visible sub-folder names, highest (newest) name first.
    private func subfolders(of dir: String) -> [String] {
        let names = (try? fm.contentsOfDirectory(atPath: dir)) ?? []
        return names.filter { !$0.hasPrefix(".") }.sorted(by: >)
    }

    /// The last `tailBytes` of a file (or the whole file if smaller).
    private func readTail(of url: URL) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        do {
            let size = try handle.seekToEnd()
            let start = size > tailBytes ? size - tailBytes : 0
            try handle.seek(toOffset: start)
            return try handle.readToEnd()
        } catch {
            return nil
        }
    }

    // MARK: - Parsing

    private static func findDictionary(forKey key: String, in value: Any) -> [String: Any]? {
        if let dict = value as? [String: Any] {
            if let found = dict[key] as? [String: Any] { return found }
            for child in dict.values {
                if let found = findDictionary(forKey: key, in: child) { return found }
            }
        } else if let array = value as? [Any] {
            for child in array {
                if let found = findDictionary(forKey: key, in: child) { return found }
            }
        }
        return nil
    }

    private struct ParsedWindow {
        var minutes: Double?
        var window: LimitWindow
    }

    private static func parseWindow(_ any: Any?, observedAt: Date) -> ParsedWindow? {
        guard let dict = any as? [String: Any],
              let used = ClaudeStatusParser.number(dict["used_percent"]) else { return nil }
        var resets: Date?
        if let epoch = ClaudeStatusParser.number(dict["resets_at"]) {
            resets = ClaudeStatusParser.plausibleDate(Date(timeIntervalSince1970: epoch > 1e12 ? epoch / 1000 : epoch))
        } else if let relative = ClaudeStatusParser.number(dict["resets_in_seconds"]) {
            resets = ClaudeStatusParser.plausibleDate(observedAt.addingTimeInterval(relative))
        }
        return ParsedWindow(minutes: ClaudeStatusParser.number(dict["window_minutes"]),
                            window: LimitWindow(usedPercent: used, resetsAt: resets))
    }

    private static func buildReading(from limits: [String: Any], observedAt: Date, home: String) -> CodexUsageReading? {
        let primary = parseWindow(limits["primary"], observedAt: observedAt)
        let secondary = parseWindow(limits["secondary"], observedAt: observedAt)
        var five: LimitWindow?
        var week: LimitWindow?
        var fiveMinutes: Double?
        var weekMinutes: Double?

        for (index, parsed) in [primary, secondary].enumerated() {
            guard let parsed = parsed else { continue }
            if let minutes = parsed.minutes {
                // 5-hour window is 300 minutes; the weekly one is 10080.
                if minutes <= 600 {
                    five = parsed.window
                    fiveMinutes = minutes
                } else {
                    week = parsed.window
                    weekMinutes = minutes
                }
            } else {
                // No window length given: primary is the 5-hour window, secondary the weekly one.
                if index == 0 { five = parsed.window } else { week = parsed.window }
            }
        }
        if five == nil && week == nil { return nil }
        let result = ProfileLimits(profileDir: home, fiveHour: five, weekly: week, asOf: observedAt)
        let credits = CodexCredits.parse(limits["credits"])
        return CodexUsageReading(limits: result, planType: text(limits["plan_type"]),
                                 // Codex's own default: a missing limit_id is the default bucket.
                                 limitId: text(limits["limit_id"]) ?? CodexUsageReading.defaultBucket,
                                 fiveMinutes: fiveMinutes, weekMinutes: weekMinutes,
                                 credits: credits, creditsAsOf: credits == nil ? nil : observedAt,
                                 limitReachedType: text(limits["rate_limit_reached_type"]))
    }

    /// The reading of one rollout line's `rate_limits` object, for tests and for a caller that already has the
    /// line (the file time is the fallback for the line's time).
    public static func reading(fromLine line: String, fileTime: Date, home: String) -> CodexUsageReading? {
        guard let data = line.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data),
              let limits = findDictionary(forKey: "rate_limits", in: json) else { return nil }
        return buildReading(from: limits, observedAt: lineTime(of: json, fileTime: fileTime), home: home)
    }

    /// A non-empty string field, trimmed, or nil (JSON null, a number or an empty string).
    private static func text(_ value: Any?) -> String? {
        guard let raw = value as? String else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
