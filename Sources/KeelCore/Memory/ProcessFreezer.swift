// ProcessFreezer.swift
// Layer: KeelCore / Memory / services (signals and one small file).
// "Also freeze running commands": SIGSTOP the commands the working agents started, SIGCONT them later. Nothing
// is ever stopped for good, and nothing stays frozen if Keel dies:
//   1. Identity: a process is (pid, start time), as everywhere in Keel (see StopPlan). The start time is
//      checked right before every signal, and again for SIGCONT; a pid that now belongs to another program
//      is never signalled.
//   2. The record: before the first SIGSTOP the identities are written to frozen-commands.json (atomic,
//      0600). It is deleted when everything has been continued. At launch `thawLeftovers()` continues every
//      recorded identity that still matches and deletes the file, so a Keel that crashed while commands were
//      frozen puts them right at the next start. If the record cannot be written nothing is frozen.
//   3. The watchdog: when commands are frozen, a detached `/bin/sh -c 'sleep N; kill -CONT <pids>'` is
//      started (see FreezeWatchdog). It outlives Keel, so even a crash that is never followed by a launch
//      continues them. SIGCONT to a process that is not stopped does nothing. The one risk: after the
//      commands exited normally, a pid could be reused by an unrelated program within those ~100 s and get
//      a harmless SIGCONT. If the watchdog cannot be started (a Mac so short on memory that a process cannot be
//      spawned), nothing is frozen: SIGSTOP without the net that outlives Keel is not allowed.
// Call it from ONE queue (AppModel uses the work queue). The signal, the start-time reader and the watchdog
// are parameters, so tests need no real process; `ProcessFreezer.live...` are the real ones.
import Darwin
import Foundation

/// One frozen process, as saved in the record.
public struct FrozenProcess: Codable, Equatable, Hashable {
    public var pid: Int32
    public var startSec: UInt64

    public init(pid: Int32, startSec: UInt64) {
        self.pid = pid
        self.startSec = startSec
    }

    public var key: ProcKey { ProcKey(pid: pid, startSec: startSec) }
}

/// The record of what is frozen: `{"version":1,"processes":[{"pid":123,"startSec":1700000000}]}`.
/// Identities only: no names, no paths, no command lines.
public struct FreezeRecordFile {
    public let path: String

    public init(path: String) {
        self.path = path
    }

    private struct Payload: Codable {
        var version: Int
        var processes: [FrozenProcess]
    }

    public static func encode(_ list: [FrozenProcess]) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(Payload(version: 1, processes: list))
    }

    /// A record that cannot be read gives an empty list. Entries with a pid of 1 or less are dropped.
    public static func decode(_ data: Data) -> [FrozenProcess] {
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data) else { return [] }
        return payload.processes.filter { $0.pid > 1 }
    }

    /// What is recorded now (empty when the file is missing or unreadable).
    public func load() -> [FrozenProcess] {
        guard let data = FileManager.default.contents(atPath: path) else { return [] }
        return FreezeRecordFile.decode(data)
    }

    /// Writes the list (an empty list deletes the file). True when it is on disk.
    @discardableResult
    public func save(_ list: [FrozenProcess]) -> Bool {
        if list.isEmpty {
            delete()
            return true
        }
        guard let data = FreezeRecordFile.encode(list) else { return false }
        let fm = FileManager.default
        do {
            let folder = URL(fileURLWithPath: path).deletingLastPathComponent().path
            try fm.createDirectory(atPath: folder, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
            try data.write(to: URL(fileURLWithPath: path), options: .atomic)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
            return true
        } catch {
            return false
        }
    }

    public func delete() {
        try? FileManager.default.removeItem(atPath: path)
    }
}

/// The detached safety net: continues the pids after a fixed time, whatever happens to Keel.
public enum FreezeWatchdog {
    /// The shell line: `sleep N; kill -CONT 123 456 2>/dev/null`. Only integers from `pids` (greater than 1)
    /// and the clamped number of seconds are put into it, so nothing from outside can reach the shell. nil when
    /// no pid is left.
    public static func script(pids: [Int32], seconds: Int) -> String? {
        let valid = pids.filter { $0 > 1 }
        guard !valid.isEmpty else { return nil }
        let wait = min(max(seconds, 5), 600)
        return "sleep \(wait); kill -CONT " + valid.map { String($0) }.joined(separator: " ") + " 2>/dev/null"
    }

    /// Starts it and does not wait. Returns false when it could not be started (no valid pid, or the process could
    /// not be spawned): the caller then freezes nothing.
    @discardableResult
    public static func start(pids: [Int32], seconds: Int) -> Bool {
        guard let line = script(pids: pids, seconds: seconds) else { return false }
        return Shell.startDetached(executable: "/bin/sh", args: ["-c", line])
    }
}

public final class ProcessFreezer {
    /// (pid, signal) -> 0 when the signal was sent, like `kill(2)`.
    public typealias Signal = (_ pid: Int32, _ signal: Int32) -> Int32
    /// The start time of the process that has this pid now; nil when it is gone, a zombie or not ours.
    public typealias StartTime = (_ pid: Int32) -> UInt64?
    /// Starts the safety net for these pids, `seconds` from now. Returns false when it could not be started.
    public typealias Watchdog = (_ pids: [Int32], _ seconds: Int) -> Bool

    private let record: FreezeRecordFile
    private let ownPid: Int32
    private let signal: Signal
    private let startTime: StartTime
    private let watchdog: Watchdog
    private var frozen: [FrozenProcess] = []

    public init(recordPath: String, ownPid: Int32 = getpid(),
                signal: @escaping Signal = ProcessFreezer.liveSignal,
                startTime: @escaping StartTime = ProcessFreezer.liveStartTime,
                watchdog: @escaping Watchdog = ProcessFreezer.liveWatchdog) {
        self.record = FreezeRecordFile(path: recordPath)
        self.ownPid = ownPid
        self.signal = signal
        self.startTime = startTime
        self.watchdog = watchdog
    }

    public convenience init(paths: Paths) {
        self.init(recordPath: paths.frozenCommandsFile)
    }

    // MARK: - The real thing

    public static func liveSignal(_ pid: Int32, _ sig: Int32) -> Int32 {
        kill(pid, sig)
    }

    /// The start time of a live process of the current user; nil for a gone, zombie or foreign process.
    public static func liveStartTime(_ pid: Int32) -> UInt64? {
        guard let info = Libproc.bsdInfo(pid), !info.isZombie, info.uid == getuid() else { return nil }
        return info.startSec
    }

    public static func liveWatchdog(_ pids: [Int32], _ seconds: Int) -> Bool {
        FreezeWatchdog.start(pids: pids, seconds: seconds)
    }

    // MARK: - State

    /// How many commands are frozen now.
    public var frozenCount: Int { frozen.count }

    /// The identities frozen now.
    public var frozenKeys: Set<ProcKey> { Set(frozen.map { $0.key }) }

    // MARK: - Freeze

    /// Freezes the commands that are still the same process. The record is written first, then the watchdog is
    /// started, then the signals go out. Returns how many were frozen (0 when the record could not be written or
    /// the watchdog could not be started).
    /// - secondsIntoStretch: how long the stretch has lasted; it shortens the watchdog so that every batch of
    ///   a stretch ends at about the same moment.
    @discardableResult
    public func freeze(_ keys: [ProcKey], secondsIntoStretch: Int = 0) -> Int {
        let have = frozenKeys
        var fresh: [FrozenProcess] = []
        var seen = Set<ProcKey>()
        for key in keys where key.pid > 1 && key.pid != ownPid && !have.contains(key) && seen.insert(key).inserted {
            // The same process as when it was chosen?
            if startTime(key.pid) == key.startSec {
                fresh.append(FrozenProcess(pid: key.pid, startSec: key.startSec))
            }
        }
        if fresh.isEmpty { return 0 }

        // 1. Write it down first: a crash after the first signal must find the record.
        let before = frozen
        frozen += fresh
        guard record.save(frozen) else {
            frozen = before
            return 0
        }
        // 2. The safety net that outlives Keel. Under very tight memory spawning a process can fail; then nothing is
        //    stopped (a Keel that crashed later could not continue them) and the record goes back to what it was.
        guard watchdog(fresh.map { $0.pid }, FreezeSchedule.watchdogDelay(secondsIntoStretch: secondsIntoStretch)) else {
            frozen = before
            _ = record.save(frozen)
            return 0
        }
        // 3. Stop them, checking the identity once more right before each signal.
        var failed = Set<FrozenProcess>()
        for item in fresh {
            if startTime(item.pid) == item.startSec, signal(item.pid, SIGSTOP) == 0 { continue }
            failed.insert(item)
        }
        if !failed.isEmpty {
            frozen.removeAll { failed.contains($0) }
            _ = record.save(frozen)
        }
        return fresh.count - failed.count
    }

    // MARK: - Thaw

    /// Continues every frozen command that is still the same process, forgets them all and deletes the record.
    /// Returns how many were continued.
    @discardableResult
    public func thawAll() -> Int {
        let list = frozen
        frozen = []
        let continued = ProcessFreezer.continueMatching(list, ownPid: ownPid, signal: signal, startTime: startTime)
        record.delete()
        return continued
    }

    /// At launch: continues whatever a Keel that crashed left frozen (every recorded identity that still
    /// matches), then deletes the record. Returns how many were continued.
    @discardableResult
    public func thawLeftovers() -> Int {
        let list = record.load()
        let continued = ProcessFreezer.continueMatching(list, ownPid: ownPid, signal: signal, startTime: startTime)
        record.delete()
        return continued
    }

    private static func continueMatching(_ list: [FrozenProcess], ownPid: Int32, signal: Signal,
                                         startTime: StartTime) -> Int {
        var continued = 0
        for item in list where item.pid > 1 && item.pid != ownPid {
            guard startTime(item.pid) == item.startSec else { continue }
            if signal(item.pid, SIGCONT) == 0 { continued += 1 }
        }
        return continued
    }
}
