// RepoDiscovery.swift
// Layer: KeelCore / Workspace / services.
// Finds git repositories under the scan folders with a breadth-first walk (depth 4).
// A folder that contains a `.git` DIRECTORY is a repository and is not searched further.
// A folder whose `.git` is a FILE is a linked worktree; it is skipped (its main repo lists it).
// Hidden folders are never searched. The one exception is Keel's own `.<name>.keel-deleting-<8 hex>` folders (a
// delete that was cut short, see DeletingFolders): they are never reported as repos, only as leftovers.
// A folder that cannot be listed because permission was denied (most often macOS privacy protection after a
// "Don't Allow" on Desktop, Documents or Downloads) is recorded in `blocked` when it is a scan folder or a protected
// place itself (FolderAccessRules.shouldReport), so the Cleanup tab can say why it found nothing there.
import Foundation

public enum RepoDiscovery {
    /// Folders that are never worth searching.
    private static let skipNames: Set<String> = ["node_modules", "Library", "build", "dist", "Pods",
                                                 "vendor", "target", ".build"]

    public static func findRepos(roots: [String], maxDepth: Int = 4) -> [String] {
        discover(roots: roots, maxDepth: maxDepth).repos
    }

    /// The repos, plus the leftovers of interrupted Keel deletes met on the way (hidden folders that match
    /// Keel's exact `.keel-deleting-` pattern, directly inside a searched folder), plus the folders that could
    /// not be listed because permission was denied (one entry per folder; see FolderAccessRules.shouldReport).
    /// - home: the home folder the protected places are under (tests pass their own).
    public static func discover(roots: [String], maxDepth: Int = 4, home: String = NSHomeDirectory())
        -> (repos: [String], leftovers: [PendingDeletion], blocked: [BlockedFolder]) {
        let fm = FileManager.default
        var found: [String] = []
        var leftovers: [PendingDeletion] = []
        var blocked: [BlockedFolder] = []
        var seen = Set<String>()

        // Queue of (folder, depth, the scan folder it came from). `index` walks the array, so no element is
        // ever removed.
        var queue: [(path: String, depth: Int, root: String)] = roots.map { (path: $0, depth: 0, root: $0) }
        var index = 0
        while index < queue.count {
            let (path, depth, root) = queue[index]
            index += 1
            if !seen.insert(path).inserted { continue }

            // Check for ".git" first (it is hidden, so it would not show up in the listing below).
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: path + "/.git", isDirectory: &isDir) {
                if isDir.boolValue { found.append(path) }
                continue // repo or worktree: do not descend
            }
            if depth >= maxDepth { continue }

            let children: [URL]
            do {
                children = try fm.contentsOfDirectory(
                    at: URL(fileURLWithPath: path),
                    includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isHiddenKey],
                    options: [])
            } catch {
                // A folder that is gone or not a folder is skipped quietly, as before. "No permission" is noted.
                if FolderAccessRules.isPermissionDenied(error) {
                    let kind = classify(path, home: home)
                    if FolderAccessRules.shouldReport(path: path, isScanRoot: depth == 0, kind: kind, home: home) {
                        blocked.append(BlockedFolder(path: path, root: root, kind: kind))
                    }
                }
                continue
            }

            for child in children {
                let name = child.lastPathComponent
                if skipNames.contains(name) { continue }
                let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isHiddenKey])
                // Hidden folders are skipped (as `.skipsHiddenFiles` did), except to note Keel's own leftovers.
                if name.hasPrefix(".") || values?.isHidden == true {
                    if DeletingFolders.isLeftoverName(name), values?.isSymbolicLink != true, values?.isDirectory == true {
                        leftovers.append(PendingDeletion(path: child.path,
                                                         parent: (child.path as NSString).deletingLastPathComponent))
                    }
                    continue
                }
                // Skip symlinks so a link can never make the walk loop or escape the scan folder.
                if values?.isSymbolicLink == true { continue }
                if values?.isDirectory == true {
                    queue.append((path: child.path, depth: depth + 1, root: root))
                }
            }
        }
        return (found.sorted(), leftovers, FolderAccessRules.deduplicated(blocked))
    }

    /// ProtectedFolderKind for a blocked folder, with the two facts the pure rule cannot know: the startup disk's
    /// name (its /Volumes entry is not removable) and whether a /Volumes path is on a network share. Only asked
    /// for a /Volumes path; a fact that cannot be read counts as "local, not the startup disk".
    private static func classify(_ path: String, home: String) -> ProtectedFolderKind {
        guard let volume = ProtectedFolderKind.volumeName(of: path) else {
            return ProtectedFolderKind.of(path: path, home: home)
        }
        let boot = (try? URL(fileURLWithPath: "/").resourceValues(forKeys: [.volumeNameKey]))?.volumeName
        let local = (try? URL(fileURLWithPath: "/Volumes/" + volume, isDirectory: true)
            .resourceValues(forKeys: [.volumeIsLocalKey]))?.volumeIsLocal
        return ProtectedFolderKind.of(path: path, home: home, bootVolumeName: boot, isNetworkVolume: local == false)
    }
}
