// UsageHistoryStore.swift
// Layer: KeelCore / Usage / services.
// The small JSON file of the daily usage history: ~/Library/Application Support/Keel/usage-history.json
// (0600, written atomically). Numbers and account keys only: per day the used points, the first and last
// weekly percent and a count; per account the last numbers and the provider. No names, no prompts, no
// project or file names. Account names and colours are looked up when the chart is drawn.
// Reading is tolerant: a missing, damaged or newer file gives an empty history and never blocks Keel,
// and one unreadable account or day is dropped without losing the rest.
// The caller writes at most once a minute (`UsageHistoryRules.shouldSave`) and once on quit.
import Foundation

public struct UsageHistoryStore {
    private let paths: Paths

    public init(paths: Paths = .standard) {
        self.paths = paths
    }

    /// The saved history; empty when there is no file or it cannot be read.
    public func load() -> UsageHistory {
        guard let data = FileManager.default.contents(atPath: paths.usageHistoryFile) else { return UsageHistory() }
        return UsageHistoryStore.decode(data)
    }

    /// Writes the history. Call on a background queue, or once on quit. A failure is ignored: the next
    /// write tries again.
    public func save(_ history: UsageHistory) {
        guard let data = UsageHistoryStore.encode(history) else { return }
        do {
            try paths.ensureSupportDirs()
            let path = paths.usageHistoryFile
            try data.write(to: URL(fileURLWithPath: path), options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
        } catch {
            // Ignored on purpose: the chart is a convenience.
        }
    }

    /// The bytes of a history (sorted keys, so the same history is the same file).
    public static func encode(_ history: UsageHistory) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(history)
    }

    /// A history from bytes; empty when they cannot be read.
    public static func decode(_ data: Data) -> UsageHistory {
        return (try? JSONDecoder().decode(UsageHistory.self, from: data)) ?? UsageHistory()
    }
}
