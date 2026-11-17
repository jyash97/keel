// CodexLimitsReader.swift
// Layer: KeelCore / Usage / services.
// Best-effort reading of Codex usage limits. Codex writes session logs under
// <CODEX_HOME>/sessions/YYYY/MM/DD/*.jsonl, and some lines contain a "rate_limits" object.
// Session files are tried newest first (from the 7 latest day folders, at most 12 files) until one
// holds rate limits: a Codex session that just started has no limits line yet, and using only the
// newest file made the Codex row vanish while a new session was running. Only the last 256 KB of
// each file is read, and any failure quietly returns nil.
//
// Real rollout lines look like {"timestamp":"2025-01-03T12:00:00.000Z","type":"event_msg","payload":
// {"type":"token_count","info":...,"rate_limits":{"limit_id":..,"plan_type":"plus","primary":{
// "used_percent":..,"window_minutes":300,"resets_at":<unix seconds>},"secondary":{...}}}} (checked against
// codex-rs/protocol and codex-rs/rollout). The line's own `timestamp` (UTC, ISO 8601) says when the numbers
// were true; `plan_type` and `limit_id` say whose and which limit they are (silent reset detection uses them
// to tell two accounts apart). All three are optional: without a timestamp the file's modification time is
// used, as before.
// auth.json is only stat'ed (its modification time tells a new login from a reset); it is never opened.
import Foundation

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

    public init(limits: ProfileLimits, planType: String?, limitId: String?,
                fiveMinutes: Double?, weekMinutes: Double?, loginTag: String? = nil) {
        self.limits = limits
        self.planType = planType
        self.limitId = limitId
        self.fiveMinutes = fiveMinutes
        self.weekMinutes = weekMinutes
        self.loginTag = loginTag
    }
}

public final class CodexLimitsReader {
    private let paths: Paths
    private let fm = FileManager.default
    private let tailBytes: UInt64 = 256 * 1024

    public init(paths: Paths = .standard) {
        self.paths = paths
    }

    public func read(codexHome: String? = nil) -> ProfileLimits? {
        readDetailed(codexHome: codexHome)?.limits
    }

    /// Like `read`, with the plan, the limit id and the window lengths of the same line.
    public func readDetailed(codexHome: String? = nil) -> CodexUsageReading? {
        let home = codexHome ?? paths.codexHome
        for (file, modified) in recentSessionFiles(in: home + "/sessions") {
            if var result = reading(in: file, modified: modified, home: home) {
                result.loginTag = CodexLimitsReader.loginTag(codexHome: home, numbersAt: result.limits.asOf)
                return result
            }
        }
        return nil
    }

    /// auth.json's modification time as whole seconds, when it is not later than the numbers. A stat
    /// only: the file holds the Codex login and is never opened. Nil when it is missing, unreadable,
    /// or written after these numbers (a login after them must not be pinned on them).
    static func loginTag(codexHome: String, numbersAt: Date) -> String? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: codexHome + "/auth.json"),
              let modified = attrs[.modificationDate] as? Date,
              modified <= numbersAt else { return nil }
        return String(Int(modified.timeIntervalSince1970))
    }

    /// The newest rate-limit line in one file, or nil.
    private func reading(in file: URL, modified: Date, home: String) -> CodexUsageReading? {
        guard let tail = readTail(of: file) else { return nil }
        // Scan lines from the end for the newest one that mentions rate_limits.
        let lines = String(decoding: tail, as: UTF8.self).split(separator: "\n")
        for line in lines.reversed() where line.contains("rate_limits") {
            guard let data = line.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data),
                  let limits = findDictionary(forKey: "rate_limits", in: json) else { continue }
            // When the numbers were true: the line's own timestamp (never later than the file's last
            // write, give or take clock noise), else the file's modification time.
            let observedAt = CodexLimitsReader.lineTime(of: json, fileTime: modified)
            if let result = buildReading(from: limits, observedAt: observedAt, home: home) { return result }
        }
        return nil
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
    private func recentSessionFiles(in root: String) -> [(url: URL, date: Date)] {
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
        var files: [(url: URL, date: Date)] = []
        for folder in dayFolders {
            let url = URL(fileURLWithPath: folder)
            for name in (try? fm.contentsOfDirectory(atPath: folder)) ?? [] where name.hasSuffix(".jsonl") {
                let file = url.appendingPathComponent(name)
                guard let date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate else { continue }
                files.append((file, date))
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

    private func findDictionary(forKey key: String, in value: Any) -> [String: Any]? {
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

    private func parseWindow(_ any: Any?, observedAt: Date) -> ParsedWindow? {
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

    private func buildReading(from limits: [String: Any], observedAt: Date, home: String) -> CodexUsageReading? {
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
        return CodexUsageReading(limits: result, planType: CodexLimitsReader.text(limits["plan_type"]),
                                 // Codex's own default: a missing limit_id is the "codex" bucket
                                 // (core/src/state/session.rs).
                                 limitId: CodexLimitsReader.text(limits["limit_id"]) ?? "codex",
                                 fiveMinutes: fiveMinutes, weekMinutes: weekMinutes)
    }

    /// A non-empty string field, trimmed, or nil (JSON null, a number or an empty string).
    private static func text(_ value: Any?) -> String? {
        guard let raw = value as? String else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
