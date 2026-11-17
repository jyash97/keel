// WorktreeSizer.swift
// Layer: KeelCore / Workspace / services.
// Measures how much disk space a worktree uses (and how much of that is node_modules).
// Walks the folder with FileManager's enumerator. Slow for big trees: run one at a time on a
// background queue.
import Foundation

public struct FolderSize: Equatable {
    public var total: UInt64
    public var nodeModules: UInt64

    public init(total: UInt64, nodeModules: UInt64) {
        self.total = total
        self.nodeModules = nodeModules
    }
}

public enum WorktreeSizer {
    public static func measure(path: String) -> FolderSize {
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .isDirectoryKey]
        guard let enumerator = FileManager.default.enumerator(
            at: URL(fileURLWithPath: path),
            includingPropertiesForKeys: keys,
            options: [],                       // include hidden files: .git can be large
            errorHandler: { _, _ in true }) else {   // keep going on permission errors
            return FolderSize(total: 0, nodeModules: 0)
        }

        var total: UInt64 = 0
        var nodeModules: UInt64 = 0
        while true {
            // autoreleasepool frees the temporary Foundation objects each iteration creates,
            // which keeps memory flat even for folders with hundreds of thousands of files.
            let finished: Bool = autoreleasepool {
                guard let url = enumerator.nextObject() as? URL else { return true }
                guard let values = try? url.resourceValues(forKeys: Set(keys)),
                      values.isDirectory != true,
                      let size = values.totalFileAllocatedSize else { return false }
                total += UInt64(size)
                if url.path.contains("/node_modules/") { nodeModules += UInt64(size) }
                return false
            }
            if finished { break }
        }
        return FolderSize(total: total, nodeModules: nodeModules)
    }
}
