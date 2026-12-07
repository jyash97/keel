// UserFileGuard.swift
// Layer: KeelCore / Core (pure rules, plus the few file checks behind them).
// The checks every edit of a user's file goes through (settings.json, Codex's hooks.json, a shell file):
//   - READ: at most `maxBytes` (8 MB), a plain file only. A named pipe would make the read wait for ever, a huge
//     file would be read whole, and a link whose target is gone would look like "no file yet" (and an atomic write
//     would then replace the link with a plain file). Each of those is refused with a plain message instead.
//   - WRITE: refused when the file is read-only, locked (Finder's Locked, `chflags uchg` or `schg`), or has a second
//     hard link. An atomic write makes a new file and renames it over the old one, so it would bypass the lock,
//     split the hard link (the other name keeps the old text) and drop extended attributes, all without a word.
//   - CHANGED SINCE READ: the size, modification time and SHA-256 of what Keel read (`FileStamp`) are compared
//     again just before the write; if Claude Code (or anything else) wrote the file in between, Keel reads it
//     again and redoes its change (`UserFileEdit.run`), so the other writer's change is never lost.
// Every refusal leaves the file exactly as it was.
import Foundation
import Darwin
import CryptoKit

/// What a file was when Keel read it. Two stamps are equal only when size, time and content are all the same.
public struct FileStamp: Equatable {
    public var size: Int
    public var modifiedSeconds: Int
    public var modifiedNanoseconds: Int
    public var sha256: String

    public init(size: Int, modifiedSeconds: Int, modifiedNanoseconds: Int, sha256: String) {
        self.size = size
        self.modifiedSeconds = modifiedSeconds
        self.modifiedNanoseconds = modifiedNanoseconds
        self.sha256 = sha256
    }
}

public enum UserFileError: LocalizedError, Equatable {
    /// Keel will not touch the file; `reason` says why in plain words ("it is read-only").
    case refused(path: String, reason: String)
    /// The file kept changing while Keel was editing it, try after try.
    case changedWhileEditing(path: String)

    public var errorDescription: String? {
        switch self {
        case .refused(let path, let reason):
            return "Keel did not change \(path): \(reason). Nothing was changed."
        case .changedWhileEditing(let path):
            return "\(path) changed while Keel was editing it, so Keel changed nothing. Try again in a moment."
        }
    }
}

/// One read of a user's file.
public enum UserFileContent {
    /// No file (and no link) at that path.
    case missing
    case file(Data, FileStamp)
    /// The file is there but Keel will not read it; the reason in plain words.
    case refused(String)
}

/// What `lstat` says about a path, reduced to what the write rule needs (so the rule is a pure function).
public struct UserFileFacts: Equatable {
    public var isLink: Bool
    /// For a link: whether what it points at exists.
    public var linkTargetExists: Bool
    public var isPlainFile: Bool
    public var isLocked: Bool
    public var hardLinks: Int
    public var isWritable: Bool

    public init(isLink: Bool = false, linkTargetExists: Bool = true, isPlainFile: Bool = true, isLocked: Bool = false,
                hardLinks: Int = 1, isWritable: Bool = true) {
        self.isLink = isLink
        self.linkTargetExists = linkTargetExists
        self.isPlainFile = isPlainFile
        self.isLocked = isLocked
        self.hardLinks = hardLinks
        self.isWritable = isWritable
    }
}

public enum UserFileGuard {
    /// The largest settings, hooks or shell file Keel reads. Real ones are a few KB.
    public static let maxBytes = 8 * 1024 * 1024
    /// How many times an edit is redone when the file changed between Keel's read and its write.
    public static let maxEditTries = 3

    // MARK: - Pure rules

    static let danglingLinkReason = "it is a link to a file that is not there"

    /// Why Keel must not write a file with these facts, or nil when it may. Checked on the path Keel is about to
    /// replace (links already resolved, so a link here is one whose target is gone).
    public static func writeRefusal(_ facts: UserFileFacts) -> String? {
        if facts.isLink && !facts.linkTargetExists { return danglingLinkReason }
        if !facts.isLink && !facts.isPlainFile { return "it is not a plain file" }
        if facts.isLocked { return "it is locked (Locked in Finder, or chflags uchg). Unlock it to let Keel change it" }
        if facts.hardLinks > 1 {
            return "it is shared with another file by a hard link, and a change would split the two. Make it one file to let Keel change it"
        }
        if !facts.isWritable { return "it is read-only. Make it writable to let Keel change it" }
        return nil
    }

    /// Why Keel must not read a file of `size` bytes that is (or is not) a plain file, or nil when it may.
    public static func readRefusal(isPlainFile: Bool, size: Int) -> String? {
        if !isPlainFile { return "it is not a plain file" }
        if size > maxBytes { return "it is larger than \(maxBytes / (1024 * 1024)) MB" }
        return nil
    }

    // MARK: - File checks

    /// The facts about `path` as `lstat` sees them; nil when nothing is there (not even a link).
    public static func facts(atPath path: String) -> UserFileFacts? {
        var info = stat()
        guard lstat(path, &info) == 0 else { return nil }
        let type = info.st_mode & mode_t(S_IFMT)
        let isLink = type == mode_t(S_IFLNK)
        var target = stat()
        let lockedFlags = UInt32(UF_IMMUTABLE) | UInt32(SF_IMMUTABLE)
        return UserFileFacts(isLink: isLink,
                             linkTargetExists: !isLink || stat(path, &target) == 0,
                             isPlainFile: type == mode_t(S_IFREG),
                             isLocked: (UInt32(info.st_flags) & lockedFlags) != 0,
                             hardLinks: Int(info.st_nlink),
                             isWritable: access(path, W_OK) == 0)
    }

    /// Throws `UserFileError.refused` when Keel must not replace or create the file at `path`. A path with nothing
    /// there is fine (a new file).
    public static func checkWritable(_ path: String) throws {
        guard let found = facts(atPath: path) else { return }
        if let reason = writeRefusal(found) { throw UserFileError.refused(path: path, reason: reason) }
    }

    /// Throws when `path` is a link whose target is gone (an atomic write would replace the link with a plain file,
    /// and a read would see "no file").
    public static func checkNotDanglingLink(_ path: String) throws {
        guard let found = facts(atPath: path), found.isLink, !found.linkTargetExists else { return }
        throw UserFileError.refused(path: path, reason: danglingLinkReason)
    }

    /// Reads the file in one bounded read. The type and size are checked on the open descriptor, and the open does
    /// not wait for a writer (`O_NONBLOCK`), so a named pipe is refused at once.
    public static func read(_ path: String) -> UserFileContent {
        let fd = Darwin.open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else {
            let reason = errno
            if reason == ENOENT || reason == ENOTDIR {
                // Nothing there, or a link to nothing: only the second is refused.
                if let found = facts(atPath: path), found.isLink { return .refused(danglingLinkReason) }
                return .missing
            }
            return .refused("Keel cannot open it (\(String(cString: strerror(reason))))")
        }
        var info = stat()
        guard fstat(fd, &info) == 0 else {
            Darwin.close(fd)
            return .refused("Keel cannot read it")
        }
        let isPlain = (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG)
        if let reason = readRefusal(isPlainFile: isPlain, size: Int(info.st_size)) {
            Darwin.close(fd)
            return .refused(reason)
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)   // closes `fd` when it goes
        let chunk: Data?
        do { chunk = try handle.read(upToCount: maxBytes + 1) } catch { return .refused("Keel cannot read it") }
        let data = chunk ?? Data()   // nil: an empty file
        if data.count > maxBytes { return .refused("it is larger than \(maxBytes / (1024 * 1024)) MB") }
        let stamp = FileStamp(size: data.count,
                              modifiedSeconds: Int(info.st_mtimespec.tv_sec),
                              modifiedNanoseconds: Int(info.st_mtimespec.tv_nsec),
                              sha256: sha256Hex(data))
        return .file(data, stamp)
    }

    /// The file's bytes (nil when there is no file); throws `UserFileError.refused` for a file Keel will not read.
    public static func readData(_ path: String) throws -> (data: Data?, stamp: FileStamp?) {
        switch read(path) {
        case .missing: return (nil, nil)
        case .file(let data, let stamp): return (data, stamp)
        case .refused(let reason): throw UserFileError.refused(path: path, reason: reason)
        }
    }

    /// The stamp of the file as it is now; nil when it is gone. A file Keel would not read gets a stamp that matches
    /// nothing, so a write over it is refused as "changed".
    public static func currentStamp(_ path: String) -> FileStamp? {
        switch read(path) {
        case .missing: return nil
        case .file(_, let stamp): return stamp
        case .refused: return FileStamp(size: -1, modifiedSeconds: 0, modifiedNanoseconds: 0, sha256: "")
        }
    }

    /// Throws `UserFileError.changedWhileEditing` when the file is no longer what Keel read (`read` nil: there
    /// was no file then). Called right before every write or delete of a user's file.
    public static func checkUnchanged(_ path: String, since read: FileStamp?) throws {
        if currentStamp(path) != read { throw UserFileError.changedWhileEditing(path: path) }
    }

    /// `checkUnchanged` that also hands back the file's bytes (nil when there was no file and still is none), for a
    /// write that keeps the file's own layout (UserFileJSON). One read, so the bytes are the ones that were checked.
    public static func dataIfUnchanged(_ path: String, since stamp: FileStamp?) throws -> Data? {
        switch read(path) {
        case .missing:
            if stamp == nil { return nil }
        case .file(let data, let now):
            if now == stamp { return data }
        case .refused:
            break
        }
        throw UserFileError.changedWhileEditing(path: path)
    }

    // MARK: - Backups of linked files

    /// True when `folder/fileName` is reached through a link: the file itself, or the folder, is one (a dotfiles
    /// setup such as `~/.claude -> ~/dotfiles/claude`). Keel then keeps its `.keel-backup` in its own folder
    /// (`linkBackupPath`), never next to the real file inside the dotfiles repository, where it could be committed
    /// along with the keys in it.
    public static func isReachedThroughLink(folder: String, fileName: String) -> Bool {
        var dir = folder
        while dir.count > 1 && dir.hasSuffix("/") { dir.removeLast() }
        return [dir, dir + "/" + fileName].contains { facts(atPath: $0)?.isLink == true }
    }

    /// Where the `.keel-backup` of a linked file goes: `<support>/link-backups/<real path as a key>.keel-backup`
    /// (folder 0700, file 0600), without secret values (`BackupFiles.saveLinkCopy`). `realFile` is the file with its
    /// links resolved.
    public static func linkBackupPath(supportDir: String, realFile: String) -> String {
        BackupFiles.linkCopiesFolder(supportDir: supportDir) + "/" + Paths.origKey(forProfileDir: realFile)
            + BackupFiles.suffix
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// The frame of one edit of a user's file: Keel's cross-process lock, and the edit redone (up to
/// `UserFileGuard.maxEditTries` times) when the file changed between its read and its write.
public enum UserFileEdit {
    /// Runs `attempt` under the lock at `lockPath`. `attempt` reads the file, works out the change and writes it
    /// with a `checkUnchanged` first; when that finds a change it throws `changedWhileEditing` and the whole attempt
    /// runs again from a fresh read. After the last try the error goes to the caller, with nothing written.
    public static func run<T>(lockPath: String, _ attempt: () throws -> T) throws -> T {
        try FileLock.withLock(at: lockPath) {
            var tries = 0
            while true {
                tries += 1
                do {
                    return try attempt()
                } catch UserFileError.changedWhileEditing(let path) {
                    if tries >= UserFileGuard.maxEditTries { throw UserFileError.changedWhileEditing(path: path) }
                }
            }
        }
    }
}
