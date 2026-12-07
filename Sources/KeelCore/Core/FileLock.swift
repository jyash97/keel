// FileLock.swift
// Layer: KeelCore / Core / services (one lock file, no other file access).
// One edit of a user's file at a time, across processes. Claude Code, a second copy of Keel (one in build/ and
// one in /Applications) or the launch refresh can all want to change ~/.claude/settings.json, hooks.json or a
// shell file in the same second; a read-modify-write that overlaps another one silently drops the other's change.
// Keel's own edits take this lock first: an advisory `flock` on `<support folder>/.edit.lock`, waited on for a
// few seconds at most. Claude Code does not take it, so UserFileGuard also checks that the file did not change
// between Keel's read and its write (see `UserFileEdit.run`).
// Inside one process a recursive lock is taken first, so an edit that calls another edit never waits on itself.
import Foundation
import Darwin

public enum FileLockError: LocalizedError, Equatable {
    /// Another copy of Keel held the lock for longer than the timeout.
    case busy
    /// The lock file could not be made or opened (the support folder is not writable).
    case unavailable(String)

    public var errorDescription: String? {
        switch self {
        case .busy:
            return "Another copy of Keel is changing your settings right now, so Keel changed nothing. Try again in a moment."
        case .unavailable(let reason):
            return "Keel could not lock its edit file (\(reason)), so it changed nothing."
        }
    }
}

public enum FileLock {
    /// Every edit in this process goes through here first, so two threads never hold the file lock at once
    /// (two `flock`s from one process on two descriptors would wait on each other) and a nested edit goes on.
    private static let gate = NSRecursiveLock()
    /// How many edits of this thread are inside `withLock` right now (only read and written under `gate`).
    private static var depth = 0
    private static var heldDescriptor: Int32 = -1

    /// The lock file of a Keel support folder.
    public static func path(supportDir: String) -> String {
        supportDir + "/.edit.lock"
    }

    /// Runs `body` while holding the lock at `lockPath`. Waits at most `timeout` seconds for another process to let
    /// go (polling every 50 ms), then throws `FileLockError.busy` and `body` never runs.
    public static func withLock<T>(at lockPath: String, timeout: TimeInterval = 3, _ body: () throws -> T) throws -> T {
        gate.lock()
        defer { gate.unlock() }
        if depth == 0 {
            heldDescriptor = try acquire(lockPath, timeout: timeout)
        }
        depth += 1
        defer {
            depth -= 1
            if depth == 0 {
                flock(heldDescriptor, LOCK_UN)
                Darwin.close(heldDescriptor)
                heldDescriptor = -1
            }
        }
        return try body()
    }

    private static func acquire(_ lockPath: String, timeout: TimeInterval) throws -> Int32 {
        let folder = (lockPath as NSString).deletingLastPathComponent
        do {
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        } catch {
            throw FileLockError.unavailable(error.localizedDescription)
        }
        // O_NOFOLLOW: a link put in place of the lock file is never followed (it would create or lock a file elsewhere).
        let fd = Darwin.open(lockPath, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, mode_t(0o600))
        guard fd >= 0 else { throw FileLockError.unavailable(String(cString: strerror(errno))) }
        let deadline = Date().addingTimeInterval(max(0, timeout))
        while true {
            if flock(fd, LOCK_EX | LOCK_NB) == 0 { return fd }
            let reason = errno
            if reason != EWOULDBLOCK && reason != EINTR {
                Darwin.close(fd)
                throw FileLockError.unavailable(String(cString: strerror(reason)))
            }
            if Date() >= deadline {
                Darwin.close(fd)
                throw FileLockError.busy
            }
            usleep(50_000)
        }
    }
}
