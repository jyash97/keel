// LockfileStore.swift
// Layer: KeelCore / Library (service: reads and writes files).
// Two kinds of lockfile traffic:
//  - the BASELINE, kept at ~/Library/Application Support/Keel/library/keel-lock.json (0600). It is
//    what "changed / new / missing" is measured against.
//  - any other lockfile the user picks (Compare…), or a place the user chooses to save one
//    (Export…), for example in a dotfiles repo or one that came from another Mac.
// Keel never writes into an agent folder.
import Foundation

public struct LockfileStore {
    private let paths: Paths

    public init(paths: Paths = .standard) {
        self.paths = paths
    }

    // MARK: - Baseline

    /// The saved baseline, or nil when there is none or it cannot be read.
    public func loadBaseline() -> Lockfile? {
        if case .success(let lock) = load(fromPath: paths.lockfileFile) { return lock }
        return nil
    }

    /// Saves the baseline (owner-only). False when the file could not be written.
    @discardableResult
    public func saveBaseline(_ lock: Lockfile) -> Bool {
        do {
            try paths.ensureSupportDirs()
        } catch {
            return false
        }
        guard write(lock, toPath: paths.lockfileFile) else { return false }
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: paths.lockfileFile)
        return true
    }

    // MARK: - Any file

    /// Reads a lockfile from a path the user chose.
    public func load(fromPath path: String) -> Result<Lockfile, LockfileError> {
        let fm = FileManager.default
        guard let attrs = try? fm.attributesOfItem(atPath: path) else { return .failure(.unreadable) }
        let size = (attrs[.size] as? NSNumber)?.intValue ?? 0
        if size > LockfileRules.maxFileBytes { return .failure(.tooBig) }
        guard let data = fm.contents(atPath: path) else { return .failure(.unreadable) }
        return LockfileRules.decode(data)
    }

    /// Writes a lockfile (pretty, sorted keys) to a path the user chose. False on failure.
    public func write(_ lock: Lockfile, toPath path: String) -> Bool {
        guard let data = LockfileRules.encode(lock) else { return false }
        do {
            // Resolve a link first, so a lockfile kept in dotfiles through a symlink is updated, not replaced.
            try data.write(to: URL(fileURLWithPath: path).resolvingSymlinksInPath(), options: .atomic)
            return true
        } catch {
            return false
        }
    }
}
