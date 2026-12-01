// ClaudeStatusParser.swift
// Layer: KeelCore / Sessions / rules (pure).
// Parses the files written by `keel-statusline.sh`. Each file looks like
//   {"t": <unix seconds>, "cfg": "<config dir>", "payload": { ...Claude Code status JSON... }}
// The payload field names have changed between Claude Code versions, so every field has
// fallbacks and anything missing simply stays nil.
import Foundation

public enum ClaudeStatusParser {

    /// - now: used only when the file has no "t" timestamp. The caller passes it in, so this rule
    ///   does not read the clock itself.
    public static func parse(data: Data, now: Date = Date()) -> StatusSnapshot? {
        guard let root = jsonObject(data) else { return nil }
        let payload = (root["payload"] as? [String: Any]) ?? root
        guard let sessionId = payload["session_id"] as? String, !sessionId.isEmpty else { return nil }

        // A time no clock could give (a broken or tampered file) is not trusted, as in HookEventParser.
        let captured: Date
        if let t = number(root["t"]), let plausible = plausibleDate(Date(timeIntervalSince1970: t)) {
            captured = plausible
        } else {
            captured = now
        }

        var cwd: String?
        if let workspace = payload["workspace"] as? [String: Any] {
            cwd = workspace["current_dir"] as? String
        }
        if cwd == nil { cwd = payload["cwd"] as? String }

        var model: String?
        if let m = payload["model"] as? [String: Any] {
            model = m["display_name"] as? String
        } else if let m = payload["model"] as? String {
            model = m
        }

        var context: Double?
        if let cw = payload["context_window"] as? [String: Any] {
            context = number(cw["used_percentage"]) ?? number(cw["used_percent"])
        }

        var five: LimitWindow?
        var week: LimitWindow?
        var spend: ClaudeSpendLimit?
        if let limits = payload["rate_limits"] as? [String: Any] {
            five = window(limits["five_hour"])
            week = window(limits["seven_day"])
            spend = spendLimit(limits["spend_limit"])
        }

        // The conversation's running cost estimate. NOT context_window.total_*_tokens: those describe the
        // current context, not everything the conversation has used, so they cannot be a budget.
        var cost: Double?
        var duration: Double?
        if let c = payload["cost"] as? [String: Any] {
            if let value = number(c["total_cost_usd"]), value >= 0 { cost = value }
            if let value = number(c["total_duration_ms"]), value >= 0 { duration = value }
        }

        return StatusSnapshot(sessionId: sessionId, cwd: cwd, model: model, contextPercent: context,
                              fiveHour: five, weekly: week, capturedAt: captured,
                              configDir: (root["cfg"] as? String) ?? "",
                              pids: HookEventParser.scriptPids(root), costUSD: cost, durationMs: duration,
                              spendLimit: spend)
    }

    /// `rate_limits.spend_limit` (only behind a Claude apps gateway): `used_percentage` (can exceed 100),
    /// `resets_at`, `used_usd`, `limit_usd`, `period`. nil when it is missing or carries no number at all.
    static func spendLimit(_ any: Any?) -> ClaudeSpendLimit? {
        guard let d = any as? [String: Any] else { return nil }
        let percent = (number(d["used_percentage"]) ?? number(d["used_percent"])).flatMap { $0 >= 0 ? $0 : nil }
        let used = number(d["used_usd"]).flatMap { $0 >= 0 ? $0 : nil }
        let limit = number(d["limit_usd"]).flatMap { $0 > 0 ? $0 : nil }
        guard percent != nil || used != nil || limit != nil else { return nil }
        var period: String?
        if let p = d["period"] as? String {
            let trimmed = p.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { period = String(trimmed.prefix(20)) }
        }
        return ClaudeSpendLimit(usedPercent: percent, resetsAt: parseResetDate(d["resets_at"]),
                                usedUSD: used, limitUSD: limit, period: period)
    }

    /// Reads a JSON object. If the bytes are not valid JSON, tries once more after repairing
    /// invalid UTF-8 (a shell `cut` can slice a multi-byte character in half).
    static func jsonObject(_ data: Data) -> [String: Any]? {
        if let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] { return root }
        let repaired = Data(String(decoding: data, as: UTF8.self).utf8)
        guard repaired != data else { return nil }
        return (try? JSONSerialization.jsonObject(with: repaired)) as? [String: Any]
    }

    /// For each profile, its usage windows from every snapshot that carries rate limit data. The newest snapshot
    /// decides which windows there are, its time is `asOf` and its spend limit is kept; each window's percent is the
    /// HIGHEST of the snapshots whose reset time is within `ResetDetector.margin` of it (`LimitMerge`): every Claude
    /// Code process writes the numbers of its own last reply, so the session that redrew last can show an older,
    /// lower percent than another one, and that dip is not a reset.
    /// Result is sorted by profile folder, so the order never changes when another profile updates.
    /// Two spellings of one folder ("/Users/me/.claude-work/" and "/Users/me//.claude-work") are one profile
    /// (`ProfileDiscovery.matchKey`); its `profileDir` is the text of the newest snapshot, unchanged.
    public static func limits(from snapshots: [StatusSnapshot]) -> [ProfileLimits] {
        var byFolder: [String: [StatusSnapshot]] = [:]
        var newest: [String: StatusSnapshot] = [:]
        for s in snapshots where s.fiveHour != nil || s.weekly != nil {
            let key = ProfileDiscovery.matchKey(s.configDir)
            byFolder[key, default: []].append(s)
            if let current = newest[key], current.capturedAt >= s.capturedAt { continue }
            newest[key] = s
        }
        return newest.values
            .map { base -> ProfileLimits in
                let all = byFolder[ProfileDiscovery.matchKey(base.configDir)] ?? []
                return ProfileLimits(profileDir: base.configDir,
                                     fiveHour: LimitMerge.window(base: base.fiveHour, others: all.compactMap { $0.fiveHour }),
                                     weekly: LimitMerge.window(base: base.weekly, others: all.compactMap { $0.weekly }),
                                     asOf: base.capturedAt, spendLimit: base.spendLimit)
            }
            .sorted { $0.profileDir < $1.profileDir }
    }

    /// For each profile (config folder as written in the file), the spend limit of the newest snapshot that
    /// carries one. Only gateway users have any. A profile whose status line sends only `spend_limit` (no
    /// five-hour or weekly window) is here too, though `limits(from:)` leaves it out.
    public static func spendLimits(from snapshots: [StatusSnapshot]) -> [String: (limit: ClaudeSpendLimit, asOf: Date)] {
        var best: [String: (limit: ClaudeSpendLimit, asOf: Date)] = [:]
        for s in snapshots {
            guard let limit = s.spendLimit else { continue }
            if let current = best[s.configDir], current.asOf >= s.capturedAt { continue }
            best[s.configDir] = (limit, s.capturedAt)
        }
        return best
    }

    /// Accepts seconds, milliseconds (> 1e12), an ISO 8601 string (with or without fractional
    /// seconds) or a numeric string. Returns nil for anything else.
    public static func parseResetDate(_ value: Any?) -> Date? {
        if let n = number(value) {
            let seconds = n > 1e12 ? n / 1000 : n
            return plausibleDate(Date(timeIntervalSince1970: seconds))
        }
        if let s = value as? String {
            if let d = isoWithFraction.date(from: s) { return d }
            if let d = isoPlain.date(from: s) { return d }
        }
        return nil
    }

    // MARK: - Helpers

    private static func window(_ any: Any?) -> LimitWindow? {
        guard let d = any as? [String: Any] else { return nil }
        guard let used = number(d["used_percentage"]) ?? number(d["used_percent"]) ?? number(d["utilization"]) else {
            return nil
        }
        return LimitWindow(usedPercent: used, resetsAt: parseResetDate(d["resets_at"]))
    }

    /// Reads a JSON number (or numeric string) as Double.
    /// A finite number from JSON (a number or a numeric string). "nan", "inf" and "1e999" are nil: turned
    /// into an Int later they would crash the app.
    static func number(_ value: Any?) -> Double? {
        var out: Double?
        if let n = value as? NSNumber { out = n.doubleValue }
        if let s = value as? String { out = Double(s) }
        guard let n = out, n.isFinite else { return nil }
        return n
    }

    /// A reset time a person could see: within about 3,000 years of 1970 either way. Anything else is
    /// a broken value, and a Date that far out would overflow when turned into whole seconds.
    static func plausibleDate(_ date: Date) -> Date? {
        abs(date.timeIntervalSince1970) < 1e11 ? date : nil
    }

    private static let isoWithFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
}
