// SubagentFiles.swift
// Layer: KeelCore / Sessions / services (file IO).
// Keel's side of the subagents folder (`<Application Support>/Keel/subagents`, owner-only), where
// `keel-subagent.sh` keeps one small state file per running subagent (`<session id>.<agent id>.json`, see
// SubagentModels.swift). Rules, all in this file:
//   - Keel only READS these files and deletes the ones that are done: whose last event is older than 24 hours, or
//     whose parent session process is gone (`SubagentRules.shouldRemove`), or that are not state files at all.
//   - Per file: one small read (16 KB at most) and, when the file names the subagent's own log, ONE stat of that
//     log for its modification time. The log is never opened.
//   - Left-over temp files of the script (names starting with a dot) go after a minute.
// Call it from the work queue (it is cheap: a directory listing and a few tiny files).
import Foundation

public final class SubagentFiles {
    private let paths: Paths
    private let fm = FileManager.default

    public init(paths: Paths = .standard) {
        self.paths = paths
    }

    /// Writes keel-subagent.sh next to the other scripts (0755). Throws IntegrationError.writeFailed.
    public static func installScript(paths: Paths) throws {
        do {
            try paths.ensureSupportDirs()
            let path = paths.subagentScript
            try KeelScripts.subagentScript.write(toFile: path, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        } catch {
            throw IntegrationError.writeFailed(error.localizedDescription)
        }
    }

    /// The running subagents, newest information first read from disk. Files that are done are deleted on the way.
    /// - isAlive: whether a process id exists (`kill(pid, 0)`); the caller passes it so tests need no real process.
    public func read(now: Date = Date(), isAlive: (Int32) -> Bool) -> [SubagentActivity] {
        let dir = paths.subagentsDir
        guard let names = try? fm.contentsOfDirectory(atPath: dir) else { return [] }
        var result: [SubagentActivity] = []
        for name in names {
            let path = dir + "/" + name
            if name.hasPrefix(".") {
                // The script's temp file: gone a minute after it was written.
                let modified = (try? fm.attributesOfItem(atPath: path))?[.modificationDate] as? Date
                if let modified = modified, now.timeIntervalSince(modified) > 60 { try? fm.removeItem(atPath: path) }
                continue
            }
            // Not ours: nothing of Keel's ever has another name, and the script writes plain files only (a link is
            // never followed; a pipe could make the read below wait for ever).
            guard name.hasSuffix(".json"),
                  ((try? fm.attributesOfItem(atPath: path))?[.type] as? FileAttributeType) == .typeRegular else {
                try? fm.removeItem(atPath: path)
                continue
            }
            // One bounded read: a byte more than the parser accepts, so an oversized file is refused, not read whole.
            guard let handle = FileHandle(forReadingAtPath: path) else { continue }
            let data = (try? handle.read(upToCount: SubagentParser.maxFileBytes + 1)) ?? Data()
            try? handle.close()
            guard var activity = SubagentParser.parse(data: data, now: now) else {
                // Unreadable. A half-written file is gone from the script's side in a moment, so only an old one
                // is deleted.
                let modified = (try? fm.attributesOfItem(atPath: path))?[.modificationDate] as? Date
                if modified.map({ now.timeIntervalSince($0) > 3600 }) ?? false { try? fm.removeItem(atPath: path) }
                continue
            }
            if SubagentRules.shouldRemove(activity, now: now, isAlive: isAlive) {
                try? fm.removeItem(atPath: path)
                continue
            }
            // One stat of the subagent's own log: only "when did it last change" is used as a sign of life.
            if let log = activity.transcriptPath,
               let modified = (try? fm.attributesOfItem(atPath: log))?[.modificationDate] as? Date {
                activity.transcriptModifiedAt = modified
            }
            result.append(activity)
        }
        return result
    }
}
