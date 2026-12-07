// GuardFiles.swift
// Layer: KeelCore / SessionLimits / services (file IO).
// Writes and removes the guard files that `keel-guard.sh` reads (see GuardFileRules for the format),
// and installs the script itself. Call it from ONE queue (AppModel uses its work queue): it remembers
// what it wrote so a tick that changes nothing touches no file.
//
// The single `memory` file (Pause agents when memory is tight) is handled by `syncMemory`, separately from
// the per-target pause files.
//
// Safety: every file is written to a hidden temp file in the same folder (owner-only, 0600) and then
// renamed over the real name, so the script never reads half a file. The folder is 0700. Files are
// deleted when Keel launches and when it quits (AppModel), when the feature is turned off, and one by
// one when a pause ends. Whatever is left behind by a crash lapses by itself within 10 minutes.
import Foundation

public final class GuardFiles {
    private let paths: Paths
    private let fm = FileManager.default
    /// What this run wrote: file name -> (expiry, the reason line).
    private var written: [String: (expiry: Date, reason: String)] = [:]
    /// What this run wrote as the `memory` file (kept apart from `written`, which `sync` prunes).
    private var memoryWritten: (expiry: Date, reason: String)?
    /// True while writing or deleting the `memory` file keeps failing (a full disk, ENOSPC): the failure is logged
    /// once per streak, not on every tick, and the next tick simply tries again.
    private var memoryFileFailing = false

    public init(paths: Paths = .standard) {
        self.paths = paths
    }

    // MARK: - The script

    /// Writes keel-guard.sh next to the other two scripts (0755). Also called when only the Codex side
    /// is used. Throws IntegrationError.writeFailed.
    public func installScript() throws {
        do {
            try paths.ensureSupportDirs()
            let path = paths.guardScript
            try KeelScripts.guardScript.write(toFile: path, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        } catch {
            throw IntegrationError.writeFailed(error.localizedDescription)
        }
    }

    // MARK: - Pause files

    /// Brings the guard folder in line with `pauses`: writes new or about-to-lapse files, removes the
    /// ones whose pause ended. A file that cannot be written is simply tried again at the next call.
    public func sync(_ pauses: [LimitPause], now: Date) {
        var wanted: [String: (expiry: Date, reason: String)] = [:]
        for pause in pauses {
            guard let name = GuardFileRules.fileName(for: pause.target) else { continue }
            wanted[name] = (expiry: GuardFileRules.expiry(resetsAt: pause.resetsAt, now: now),
                            reason: GuardFileRules.sanitizedReason(pause.reason))
        }
        for (name, item) in wanted {
            // A file this run wrote that is gone from disk (a second copy of Keel cleared the folder when it started or
            // quit, or someone deleted it) is written again now, not minutes later when it would have been renewed.
            let onDisk = written[name] != nil && fm.fileExists(atPath: paths.guardDir + "/" + name)
            guard GuardFileRules.needsWrite(existing: onDisk ? written[name] : nil, desiredExpiry: item.expiry,
                                            desiredReason: item.reason, now: now) else { continue }
            if write(name: name, expiry: item.expiry, reason: item.reason) {
                written[name] = item
            }
        }
        for name in Array(written.keys) where wanted[name] == nil {
            if remove(name: name) { written[name] = nil }
        }
    }

    // MARK: - The memory file

    /// Holds or releases every agent for "Pause agents when memory is tight". With a reason the single
    /// `memory` file is written (or renewed: it expires 2 minutes after the last write, so call this on every
    /// tick while the hold lasts); with nil it is deleted. Independent of `sync`, which never touches it.
    ///
    /// When the disk refuses (full, read-only): nothing throws, the failure is logged once and every later tick
    /// tries again. A renewal that fails leaves the old file, which expires by itself (the hold lapses: agents go
    /// on, never the other way round); a delete that fails is retried, and the file expires within 2 minutes anyway.
    public func syncMemory(reason: String?, now: Date) {
        guard let reason = reason else {
            if memoryWritten == nil { return }      // nothing of ours to remove (no disk access per tick)
            let removed = remove(name: GuardFileRules.memoryFileName)
            if removed { memoryWritten = nil }
            noteMemoryFile(ok: removed, action: "delete")
            return
        }
        let clean = GuardFileRules.sanitizedReason(reason)
        // As in `sync`: a file that went missing behind Keel's back is written again at once.
        let onDisk = memoryWritten != nil && fm.fileExists(atPath: paths.guardDir + "/" + GuardFileRules.memoryFileName)
        guard GuardFileRules.memoryNeedsWrite(existing: onDisk ? memoryWritten : nil, desiredReason: clean,
                                              now: now) else { return }
        let expiry = GuardFileRules.memoryExpiry(now: now)
        let wrote = write(name: GuardFileRules.memoryFileName, expiry: expiry, reason: clean)
        if wrote {
            memoryWritten = (expiry: expiry, reason: clean)
        }
        noteMemoryFile(ok: wrote, action: "write")
    }

    /// Logs the first failure of a streak and the recovery (no path, no content).
    private func noteMemoryFile(ok: Bool, action: String) {
        if ok {
            if memoryFileFailing { NSLog("Keel: the memory guard file works again") }
            memoryFileFailing = false
        } else if !memoryFileFailing {
            memoryFileFailing = true
            NSLog("Keel: could not \(action) the memory guard file; trying again at the next tick")
        }
    }

    /// Deletes every file in the guard folder (also ones an earlier run left, and temp files).
    public func removeAll() {
        for name in (try? fm.contentsOfDirectory(atPath: paths.guardDir)) ?? [] {
            try? fm.removeItem(atPath: paths.guardDir + "/" + name)
        }
        written = [:]
        memoryWritten = nil
    }

    /// Deletes the guard folder too (the feature was turned off).
    public func removeEverything() {
        removeAll()
        try? fm.removeItem(atPath: paths.guardDir)
    }

    /// The names of the files in the folder now (for tests and checks), sorted. Hidden files are left out.
    public func currentNames() -> [String] {
        let names = (try? fm.contentsOfDirectory(atPath: paths.guardDir)) ?? []
        return names.filter { !$0.hasPrefix(".") }.sorted()
    }

    // MARK: - Private

    private func write(name: String, expiry: Date, reason: String) -> Bool {
        let dir = paths.guardDir
        do {
            try fm.createDirectory(atPath: dir, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
            try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir)
        } catch {
            return false
        }
        let temp = dir + "/." + name + ".tmp"
        let finalPath = dir + "/" + name
        let text = GuardFileRules.fileText(expiry: expiry, reason: reason)
        guard fm.createFile(atPath: temp, contents: Data(text.utf8), attributes: [.posixPermissions: 0o600]) else {
            // A full disk can leave a short temp file behind: never keep it (it is hidden, but it is ours).
            try? fm.removeItem(atPath: temp)
            return false
        }
        // rename(2) replaces the old file in one step.
        if rename(temp, finalPath) != 0 {
            try? fm.removeItem(atPath: temp)
            return false
        }
        return true
    }

    private func remove(name: String) -> Bool {
        let path = paths.guardDir + "/" + name
        guard fm.fileExists(atPath: path) else { return true }
        return (try? fm.removeItem(atPath: path)) != nil
    }
}
