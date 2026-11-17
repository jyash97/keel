// LidModeService.swift
// Layer: KeelCore / Awake / services.
// The parts of lid-closed mode that touch the system without admin rights:
//   - LidRequestFile: the request file. While it exists, the root watchdog keeps going; deleting it
//     is how Keel asks for normal sleep back.
//   - PmsetReader: `pmset -g` and the watchdog's pid file (and its heartbeat), read as an ordinary user.
//   - LidModeProcess: Keel's own start time, which the watchdog uses to tell Keel from a reused pid.
// Nothing here ever runs a command as root.
import Foundation

/// The request file: ~/Library/Application Support/Keel/lid-awake/request (folder 0700, file 0600).
public struct LidRequestFile {
    public let path: String

    public init(path: String) {
        self.path = path
    }

    /// Creates the folder and the file. False when either cannot be written.
    public func create(now: Date) -> Bool {
        let fm = FileManager.default
        let dir = (path as NSString).deletingLastPathComponent
        do {
            try fm.createDirectory(atPath: dir, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
        } catch {
            return false
        }
        let text = "Keel lid-closed mode request \(Int(now.timeIntervalSince1970))\n"
        guard let data = text.data(using: .utf8) else { return false }
        return fm.createFile(atPath: path, contents: data, attributes: [.posixPermissions: 0o600])
    }

    /// Deletes the file (nothing happens when it is already gone).
    public func remove() {
        try? FileManager.default.removeItem(atPath: path)
    }

    public func exists() -> Bool {
        return FileManager.default.fileExists(atPath: path)
    }
}

/// Reads the sleep state. A protocol so the app side can use a fake.
public protocol SleepStatusReading {
    /// nil when `pmset -g` could not be run or read.
    func read() -> SleepGuardStatus?
    /// True when the watchdog's pid file names a live process and its heartbeat is recent. Cheap (a
    /// file read and a stat), no process is started: safe to call on the main thread.
    func watchdogAlive() -> Bool
}

public final class PmsetReader: SleepStatusReading {
    /// The watchdog touches its pid file on every pass (about every 20 seconds). A file older than this
    /// means the watchdog is stuck or gone, even if the pid still names a process.
    public static let heartbeatSeconds: TimeInterval = 75

    private let pidFile: String
    /// The pid file of a watchdog that Tend started (before v0.9.0). A live one counts too.
    private let legacyPidFile: String

    public init(pidFile: String = LidModeCommand.pidFilePath,
                legacyPidFile: String = LidModeCommand.legacyPidFilePath) {
        self.pidFile = pidFile
        self.legacyPidFile = legacyPidFile
    }

    public func read() -> SleepGuardStatus? {
        let result = Shell.run(executable: "/usr/bin/pmset", args: ["-g"], timeout: 4)
        guard result.ok else { return nil }
        return SleepGuardStatus(sleepDisabled: PmsetParser.sleepDisabled(from: result.stdout),
                                watchdogAlive: watchdogIsAlive())
    }

    public func watchdogAlive() -> Bool {
        return watchdogIsAlive()
    }

    /// The pid file names a live process and was written to less than `heartbeatSeconds` ago.
    /// A root process answers `kill(pid, 0)` with EPERM for an ordinary user: that still means alive.
    /// No `ps` is run, so one slow or failed `ps` can no longer make a healthy watchdog look dead.
    func watchdogIsAlive(now: Date = Date()) -> Bool {
        if fileNamesLiveWatchdog(pidFile, now: now) { return true }
        return !legacyPidFile.isEmpty && fileNamesLiveWatchdog(legacyPidFile, now: now)
    }

    private func fileNamesLiveWatchdog(_ file: String, now: Date) -> Bool {
        guard let text = try? String(contentsOfFile: file, encoding: .utf8) else { return false }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let pid = Int32(trimmed), pid > 1 else { return false }
        if kill(pid, 0) != 0 && errno != EPERM { return false }
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: file),
              let modified = attributes[FileAttributeKey.modificationDate] as? Date else { return false }
        return now.timeIntervalSince(modified) < PmsetReader.heartbeatSeconds
    }
}

public enum LidModeProcess {
    /// Keel's own start time in whole seconds since 1970, the number `ps -o lstart=` shows for it.
    public static func ownStartEpoch() -> Int? {
        guard let info = Libproc.bsdInfo(getpid()) else { return nil }
        return Int(info.startSec)
    }
}
