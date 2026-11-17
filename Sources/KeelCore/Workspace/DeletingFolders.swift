// DeletingFolders.swift
// Layer: KeelCore / Workspace / services.
// Permanent removal of a worktree folder, in two steps so the screen can update at once:
//   1. rename the folder to a hidden sibling, `.<name>.keel-deleting-<8 hex>`, in the same parent folder
//      (same volume, so it is one instant, atomic rename: the worktree is gone from its old path);
//   2. later, on a background queue, `/bin/rm -rf -- <that path>`.
// `rm -rf` is only ever run on a path that passes `refusal(...)`: absolute, no `.` or `..` parts, not "/" or
// the home folder, the last part is exactly Keel's own pattern, and the parent is the one it was renamed in.
// A delete that is cut short (the app quits) leaves the hidden folder behind; the next scan removes it
// (`leftovers(in:)` and `deleteInBackground`), and only names that match the exact pattern.
// Blocking (`delete`): run on a background queue; `deleteInBackground` has its own queue.
import Foundation

/// A renamed worktree folder that still has to be deleted.
public struct PendingDeletion: Equatable {
    /// The hidden folder (`<parent>/.<name>.keel-deleting-<8 hex>`).
    public var path: String
    /// The folder it must be in (the parent of the original worktree folder).
    public var parent: String

    public init(path: String, parent: String) {
        self.path = path
        self.parent = parent
    }
}

public enum DeletingFolders {
    /// Between the folder's name and the random part.
    public static let marker = ".keel-deleting-"
    /// Length of the random part: 8 lowercase hex digits.
    public static let tokenLength = 8
    /// A folder name longer than this (in bytes) is cut, so the hidden name stays under the 255 byte limit.
    private static let maxNameBytes = 150

    // MARK: - Names (pure)

    /// 8 random lowercase hex digits.
    public static func makeToken() -> String {
        String(UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased().prefix(tokenLength))
    }

    /// `.<name>.keel-deleting-<token>` for a folder called `name`.
    public static func hiddenName(for name: String, token: String = DeletingFolders.makeToken()) -> String {
        var kept = ""
        for character in name {
            if (kept + String(character)).utf8.count > maxNameBytes { break }
            kept.append(character)
        }
        return "." + kept + marker + token
    }

    /// True only for names made by `hiddenName`: a leading dot, a non-empty name, the marker and exactly 8
    /// lowercase hex digits at the end. "node_modules.keel-deleting-x" or a visible name never matches.
    public static func isLeftoverName(_ name: String) -> Bool {
        guard name.hasPrefix("."), let found = name.range(of: marker, options: .backwards) else { return false }
        let afterDot = name.index(after: name.startIndex)
        guard afterDot < found.lowerBound else { return false }   // an empty name between "." and the marker
        let token = name[found.upperBound...]
        guard token.count == tokenLength else { return false }
        return token.allSatisfy { "0123456789abcdef".contains($0) }
    }

    // MARK: - The guard (pure)

    /// Why `rm -rf` must NOT run on this path, or nil when it may. Every rule is checked on the text of the
    /// path, so a bad path is refused before anything touches the disk.
    /// - expectedParent: the folder the worktree lived in when it was renamed.
    public static func refusal(forDeleting path: String, expectedParent: String, home: String) -> String? {
        guard path.hasPrefix("/") else { return "not an absolute path" }
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        guard !parts.isEmpty else { return "the root folder" }
        if parts.contains(".") || parts.contains("..") { return "contains . or .." }
        let clean = "/" + parts.joined(separator: "/")
        guard clean == path else { return "not a clean path" }
        let homeParts = home.split(separator: "/", omittingEmptySubsequences: true)
        if !homeParts.isEmpty, "/" + homeParts.joined(separator: "/") == clean { return "the home folder" }
        guard let last = parts.last, isLeftoverName(String(last)) else { return "not a Keel deleting folder" }
        let parent = (path as NSString).deletingLastPathComponent
        guard !expectedParent.isEmpty, parent == expectedParent else { return "its parent folder changed" }
        return nil
    }

    // MARK: - Deleting

    /// Runs `/bin/rm -rf -- <path>` after the guard. Returns true when the folder is gone afterwards (also
    /// when it was already gone). Never follows a symbolic link: a link (or a file) in the place of the folder is refused.
    /// If the first try fails (a read-only folder, for example a Go module cache) it makes the folder
    /// writable for you (`chmod -R u+w`) and tries once more.
    @discardableResult
    public static func delete(_ path: String, expectedParent: String, home: String = NSHomeDirectory()) -> Bool {
        guard refusal(forDeleting: path, expectedParent: expectedParent, home: home) == nil else { return false }
        let fm = FileManager.default
        guard let attributes = try? fm.attributesOfItem(atPath: path) else {
            return true   // nothing there: already deleted
        }
        // Only a real folder (`attributesOfItem` does not follow a link): a link or a file is refused.
        guard (attributes[.type] as? FileAttributeType) == .typeDirectory else { return false }
        if runRemove(path) { return true }
        _ = Shell.run(executable: "/bin/chmod", args: ["-R", "u+w", "--", path], timeout: 600)
        return runRemove(path)
    }

    private static func runRemove(_ path: String) -> Bool {
        // A very large folder can take minutes; one hour is the upper limit.
        _ = Shell.run(executable: "/bin/rm", args: ["-rf", "--", path], timeout: 3600)
        return (try? FileManager.default.attributesOfItem(atPath: path)) == nil
    }

    // MARK: - In the background

    private static let queue = DispatchQueue(label: "app.keel.deleting", qos: .utility)
    private static let lock = NSLock()
    private static var inFlight = Set<String>()

    /// Deletes these folders one after the other on a queue of its own (never the action queue: a big folder
    /// takes a while). A path already queued or running is left out, so a scan that finds a folder the
    /// action is still deleting does not start a second `rm`. `completion` runs on that queue when done.
    public static func deleteInBackground(_ list: [PendingDeletion], home: String = NSHomeDirectory(),
                                          completion: (() -> Void)? = nil) {
        lock.lock()
        let fresh = list.filter { inFlight.insert($0.path).inserted }
        lock.unlock()
        guard !fresh.isEmpty else {
            if let completion = completion { queue.async(execute: completion) }
            return
        }
        queue.async {
            for item in fresh {
                delete(item.path, expectedParent: item.parent, home: home)
                lock.lock()
                inFlight.remove(item.path)
                lock.unlock()
            }
            completion?()
        }
    }

    // MARK: - Leftovers of an interrupted delete

    /// The leftover folders directly inside `directory`: real folders (not links) whose name matches Keel's
    /// exact pattern. Looks one level deep and reads names only.
    public static func leftovers(in directory: String) -> [PendingDeletion] {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: directory) else { return [] }
        var found: [PendingDeletion] = []
        for name in names where isLeftoverName(name) {
            let path = directory + "/" + name
            guard let type = (try? fm.attributesOfItem(atPath: path))?[.type] as? FileAttributeType,
                  type == .typeDirectory else { continue }
            found.append(PendingDeletion(path: path, parent: directory))
        }
        return found
    }
}
