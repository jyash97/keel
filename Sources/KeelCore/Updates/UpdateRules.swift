// UpdateRules.swift
// Layer: KeelCore / Updates / models + rules (pure).
// The update notice. Keel may fetch one small JSON file (KEEL_UPDATE_URL) at most once a day:
//   { "version": "0.8.1", "url": "https://.../Keel-0.8.1.dmg", "notes": "One line", "minimumMacOS": "13.0" }
// Only `version` and `url` are required, and `url` must be https, with no user name or password, on the
// version file's own host or on github.com (`isAllowedDownload`): a changed version file cannot send the
// Download button to a file:// address, an app's own scheme or some other site. If the version is newer than the one
// running (and the Mac is new enough), Keel shows "Keel 0.8.1 is out - Download" in Settings, a quiet line
// in the panel and one notification per version. Download opens the address in the browser; Update now
// (UpdateInstallRules) is the only time Keel downloads anything, and only after that click.
import Foundation

public struct UpdateInfo: Equatable, Codable {
    /// "0.8.1" (the text from the file, without a leading "v").
    public var version: String
    public var url: URL
    /// One short line, or nil.
    public var notes: String?
    /// "13.0", or nil.
    public var minimumMacOS: String?

    public init(version: String, url: URL, notes: String? = nil, minimumMacOS: String? = nil) {
        self.version = version
        self.url = url
        self.notes = notes
        self.minimumMacOS = minimumMacOS
    }
}

public enum UpdateRules {
    /// The version file is asked for at most this often.
    public static let interval: TimeInterval = 24 * 3600
    /// A version file longer than this is not read.
    public static let maxBytes = 64 * 1024
    static let maxNotes = 160

    /// The update described by the file, or nil when it is not usable (not JSON, no readable version, no
    /// https address).
    public static func parse(_ data: Data) -> UpdateInfo? {
        guard !data.isEmpty, data.count <= maxBytes,
              let object = try? JSONSerialization.jsonObject(with: data, options: []),
              let dict = object as? [String: Any],
              let rawVersion = dict["version"] as? String,
              let parsed = SemanticVersion(rawVersion),
              let rawURL = dict["url"] as? String,
              let url = BuildConfig.httpsURL(rawURL.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        // The cleaned spelling: no "v", no "+build", "0.9" written "0.9.0".
        let version = parsed.description
        var notes: String?
        if let raw = dict["notes"] as? String {
            // One line: the first non-empty line, cut to 160 characters.
            let line = raw.split(whereSeparator: { $0.isNewline }).map { $0.trimmingCharacters(in: .whitespaces) }
                .first(where: { !$0.isEmpty }) ?? ""
            if !line.isEmpty { notes = String(line.prefix(maxNotes)) }
        }
        var minimum: String?
        if let raw = dict["minimumMacOS"] as? String, SemanticVersion(raw) != nil {
            minimum = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return UpdateInfo(version: version, url: url, notes: notes, minimumMacOS: minimum)
    }

    /// Hosts a Download address may always use, besides the version file's own host (the release page).
    public static let trustedDownloadHosts: Set<String> = ["github.com"]

    /// True when the Download button may open `url`: https, a host, no user name or password, and the host is
    /// the version file's own (`updateURL`) or one of `trustedDownloadHosts`. Checked when the file is read and
    /// again right before the address is opened (the remembered update lives in UserDefaults).
    public static func isAllowedDownload(_ url: URL, updateURL: URL?) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased(), !host.isEmpty,
              url.user == nil, url.password == nil else { return false }
        if trustedDownloadHosts.contains(host) { return true }
        guard let own = updateURL?.host?.lowercased(), !own.isEmpty else { return false }
        return host == own
    }

    /// True when `info` is newer than the running `current` version and this Mac can run it.
    /// An unreadable current version never shows a notice.
    public static func isNewer(_ info: UpdateInfo, than current: String, macOS: SemanticVersion) -> Bool {
        guard let running = SemanticVersion(current), let offered = SemanticVersion(info.version),
              offered > running else { return false }
        if let text = info.minimumMacOS, let minimum = SemanticVersion(text), macOS < minimum { return false }
        return true
    }

    /// True when the file should be fetched: checks are on, there is an address, and the last check was a
    /// day ago or more (or never, or is in the future because the clock moved).
    public static func shouldCheck(enabled: Bool, hasURL: Bool, lastCheck: Date?, now: Date) -> Bool {
        guard enabled, hasURL else { return false }
        guard let last = lastCheck else { return true }
        let elapsed = now.timeIntervalSince(last)
        return elapsed >= interval || elapsed < -interval
    }

    /// The update to show: the remembered one, only while it is still newer than the running version.
    public static func visible(_ stored: UpdateInfo?, current: String, macOS: SemanticVersion) -> UpdateInfo? {
        guard let info = stored, isNewer(info, than: current, macOS: macOS) else { return nil }
        return info
    }

    /// True when a notification for `info` has not been sent yet (one per version).
    public static func shouldNotify(_ info: UpdateInfo, notifiedVersion: String?) -> Bool {
        guard let notified = notifiedVersion else { return true }
        if let a = SemanticVersion(notified), let b = SemanticVersion(info.version) { return a != b }
        return notified != info.version
    }
}

/// What the last "Check now" found (Settings > Advanced > Updates).
public enum UpdateCheckStatus: Equatable {
    case idle
    case checking
    /// No newer version than this build (`current`, e.g. "1.0.1").
    case upToDate(current: String)
    case found(version: String)
    /// No answer, or an error status.
    case unreachable
    /// An answer that is not a usable version file.
    case unreadable

    /// The status for the answer to a check by hand.
    public static func answer(_ result: UpdateFetchResult, isNewer: Bool, current: String) -> UpdateCheckStatus {
        switch result {
        case .unreachable: return .unreachable
        case .invalid: return .unreadable
        case .info(let info): return isNewer ? .found(version: info.version) : .upToDate(current: current)
        }
    }
}

public enum UpdateText {
    /// "Keel 0.8.1 is out".
    public static func headline(_ info: UpdateInfo) -> String {
        "Keel \(info.version) is out"
    }

    /// The quiet line in the panel footer.
    public static let footerLine = "Update available"

    /// The line under "Check now" in Settings, nil before the first click.
    public static func checkStatus(_ status: UpdateCheckStatus) -> String? {
        switch status {
        case .idle: return nil
        case .checking: return "Checking…"
        case .upToDate(let current): return "You have the newest version, Keel \(current)."
        case .found(let version): return "Keel \(version) is out. Download it at the top of Settings."
        case .unreachable: return "Couldn't reach the update file. Check your connection and try again."
        case .unreadable: return "The update file couldn't be read. Try again later."
        }
    }

    /// (title, body) of the notification.
    public static func notice(_ info: UpdateInfo) -> (title: String, body: String) {
        (headline(info), info.notes ?? "Open Settings to download it.")
    }
}

/// Remembers the update check between launches: when it last ran, what it found, and which version was
/// already announced. Plain values in UserDefaults.
public final class UpdateStore {
    public static let lastCheckKey = "updateLastCheck.v1"
    public static let availableKey = "updateAvailable.v1"
    public static let notifiedKey = "updateNotifiedVersion.v1"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func loadLastCheck() -> Date? {
        guard let seconds = defaults.object(forKey: UpdateStore.lastCheckKey) as? Double,
              seconds.isFinite, seconds > 0 else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    public func saveLastCheck(_ date: Date) {
        defaults.set(date.timeIntervalSince1970, forKey: UpdateStore.lastCheckKey)
    }

    public func loadAvailable() -> UpdateInfo? {
        guard let data = defaults.data(forKey: UpdateStore.availableKey) else { return nil }
        return try? JSONDecoder().decode(UpdateInfo.self, from: data)
    }

    public func saveAvailable(_ info: UpdateInfo?) {
        if let info = info, let data = try? JSONEncoder().encode(info) {
            defaults.set(data, forKey: UpdateStore.availableKey)
        } else {
            defaults.removeObject(forKey: UpdateStore.availableKey)
        }
    }

    public func loadNotifiedVersion() -> String? {
        defaults.string(forKey: UpdateStore.notifiedKey)
    }

    public func saveNotifiedVersion(_ version: String) {
        defaults.set(version, forKey: UpdateStore.notifiedKey)
    }
}
