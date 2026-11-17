// LidCheckStore.swift
// Layer: KeelCore / Awake / services.
// The small JSON file of the lid check: ~/Library/Application Support/Keel/lid-check.json (0600).
// It holds two things: the last result (for the line in Settings) and a marker that a lid-closed period
// is open (written when the lid closes during something worth checking, removed when it opens), so a
// Keel that quits or crashes mid-period can say "inconclusive" at its next launch. No names are saved.
// Reading is tolerant: a missing, damaged or newer file gives nothing, and never blocks Keel.
import Foundation

public struct LidCheckPending: Equatable, Codable {
    public var closedAt: Date

    public init(closedAt: Date) {
        self.closedAt = closedAt
    }
}

/// What the file holds.
public struct LidCheckSaved: Equatable {
    public var last: LidCheckResult?
    public var pending: LidCheckPending?

    public init(last: LidCheckResult? = nil, pending: LidCheckPending? = nil) {
        self.last = last
        self.pending = pending
    }
}

public struct LidCheckStore {
    /// Bumped only if the layout changes in a way old code cannot read.
    public static let formatVersion = 1

    private struct File: Codable {
        var version: Int
        var last: LidCheckResult?
        var pending: LidCheckPending?

        init(version: Int, last: LidCheckResult?, pending: LidCheckPending?) {
            self.version = version
            self.last = last
            self.pending = pending
        }

        enum CodingKeys: String, CodingKey { case version, last, pending }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            version = (try? c.decode(Int.self, forKey: .version)) ?? 1
            last = try? c.decode(LidCheckResult.self, forKey: .last)
            pending = try? c.decode(LidCheckPending.self, forKey: .pending)
        }
    }

    private let path: String
    private let paths: Paths

    public init(paths: Paths = .standard) {
        self.paths = paths
        self.path = paths.lidCheckFile
    }

    /// The saved values; empty when there is no file or it cannot be read.
    public func load() -> LidCheckSaved {
        guard let data = FileManager.default.contents(atPath: path),
              let file = try? JSONDecoder().decode(File.self, from: data),
              file.version <= LidCheckStore.formatVersion else { return LidCheckSaved() }
        return LidCheckSaved(last: file.last, pending: file.pending)
    }

    /// Saves a finished check as the last result and clears the marker. Call on a background queue.
    public func record(_ result: LidCheckResult) {
        write(LidCheckSaved(last: result, pending: nil))
    }

    /// Writes or clears the marker, keeping the last result. Call on a background queue.
    public func setPending(_ closedAt: Date?) {
        var saved = load()
        saved.pending = closedAt.map { LidCheckPending(closedAt: $0) }
        write(saved)
    }

    private func write(_ saved: LidCheckSaved) {
        do {
            try paths.ensureSupportDirs()
            let file = File(version: LidCheckStore.formatVersion, last: saved.last, pending: saved.pending)
            let data = try JSONEncoder().encode(file)
            try data.write(to: URL(fileURLWithPath: path), options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
        } catch {
            // Ignored on purpose: the check is a convenience, and the next one writes again.
        }
    }
}
