// RepoDiscovery.swift
// Layer: KeelCore / Workspace / services.
// Finds git repositories under the scan folders with a breadth-first walk (depth 4).
// A folder that contains a `.git` DIRECTORY is a repository and is not searched further.
// A folder whose `.git` is a FILE is a linked worktree; it is skipped (its main repo lists it).
// Hidden folders are never searched. The one exception is Keel's own `.<name>.keel-deleting-<8 hex>` folders (a
// delete that was cut short, see DeletingFolders): they are never reported as repos, only as leftovers.
import Foundation

public enum RepoDiscovery {
    /// Folders that are never worth searching.
    private static let skipNames: Set<String> = ["node_modules", "Library", "build", "dist", "Pods",
                                                 "vendor", "target", ".build"]

    public static func findRepos(roots: [String], maxDepth: Int = 4) -> [String] {
        discover(roots: roots, maxDepth: maxDepth).repos
    }

    /// The repos, plus the leftovers of interrupted Keel deletes met on the way (hidden folders that match
    /// Keel's exact `.keel-deleting-` pattern, directly inside a searched folder).
    public static func discover(roots: [String], maxDepth: Int = 4) -> (repos: [String], leftovers: [PendingDeletion]) {
        let fm = FileManager.default
        var found: [String] = []
        var leftovers: [PendingDeletion] = []
        var seen = Set<String>()

        // Queue of (folder, depth). `index` walks the array, so no element is ever removed.
        var queue: [(path: String, depth: Int)] = roots.map { (path: $0, depth: 0) }
        var index = 0
        while index < queue.count {
            let (path, depth) = queue[index]
            index += 1
            if !seen.insert(path).inserted { continue }

            // Check for ".git" first (it is hidden, so it would not show up in the listing below).
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: path + "/.git", isDirectory: &isDir) {
                if isDir.boolValue { found.append(path) }
                continue // repo or worktree: do not descend
            }
            if depth >= maxDepth { continue }

            guard let children = try? fm.contentsOfDirectory(
                at: URL(fileURLWithPath: path),
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isHiddenKey],
                options: []) else { continue }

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
                    queue.append((path: child.path, depth: depth + 1))
                }
            }
        }
        return (found.sorted(), leftovers)
    }
}
