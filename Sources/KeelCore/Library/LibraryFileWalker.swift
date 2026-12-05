// LibraryFileWalker.swift
// Layer: KeelCore / Library (service: reads folder listings, never file contents).
// Lists the files inside one item (a skill folder, a plugin folder) or describes a single file.
// Both the hasher and the security scan use the same list, so a folder is walked once.
//
// Rules (from the spec, plus what real skills taught us):
//  - skip `.git`, `node_modules`, `.DS_Store` and `__pycache__`, and the folders tools make for
//    themselves: `.venv`, `.tox`, `.mypy_cache`, `.pytest_cache`, `.ruff_cache`, and any folder that
//    holds a `pyvenv.cfg` (a Python virtual environment, whatever it is called). `dist`, `build`
//    and `target` are NOT skipped: in a skill or plugin they are often the code that runs;
//  - at most 2,000 files per item (more than that marks the result as cut short). Each folder lists
//    its own files before it enters its subfolders, so when the cap bites it cuts deep folders, not
//    the SKILL.md at the top;
//  - symbolic links inside the folder are NEVER followed; they are listed with their target text
//    (the item's own root is resolved once, because that is the location the user wired up);
//  - the order is by relative path, byte by byte, so it is the same on every Mac.
// `readPlainFile` is the one way the hasher and the security scan open a file the walker listed: the
// file is opened where it was listed, and refused if it has become a link, a pipe or a device since.
import Foundation
import Darwin

public struct WalkedFile: Equatable {
    /// Path relative to the item ("SKILL.md", "scripts/run.sh"); the file name for a single file.
    public var relativePath: String
    public var path: String
    public var size: UInt64
    /// Modification time, seconds since 1970.
    public var mtime: Double
    public var isSymlink: Bool
    /// Where a symlink points, as written.
    public var linkTarget: String?
    /// Has an execute bit set.
    public var isExecutable: Bool

    public init(relativePath: String, path: String, size: UInt64, mtime: Double, isSymlink: Bool = false,
                linkTarget: String? = nil, isExecutable: Bool = false) {
        self.relativePath = relativePath
        self.path = path
        self.size = size
        self.mtime = mtime
        self.isSymlink = isSymlink
        self.linkTarget = linkTarget
        self.isExecutable = isExecutable
    }
}

public struct WalkResult: Equatable {
    public var files: [WalkedFile]
    /// True when more than `maxFiles` files exist, so the list is cut short.
    public var truncated: Bool

    public init(files: [WalkedFile], truncated: Bool = false) {
        self.files = files
        self.truncated = truncated
    }

    /// The sum of the sizes of the listed files.
    public var totalBytes: UInt64 { files.reduce(UInt64(0)) { $0 + $1.size } }
}

public enum LibraryFileWalker {
    public static let skippedNames: Set<String> = [".git", "node_modules", ".DS_Store", "__pycache__",
                                                   ".venv", ".tox", ".mypy_cache", ".pytest_cache", ".ruff_cache"]
    public static let maxFiles = 2000
    /// Folders deeper than this are not entered.
    public static let maxDepth = 12

    public static func walk(root: String) -> WalkResult {
        let fm = FileManager.default
        let resolved = (root as NSString).resolvingSymlinksInPath
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: resolved, isDirectory: &isDir) else { return WalkResult(files: []) }

        if !isDir.boolValue {
            // A single file (a command or a sub-agent). It is named after the path the user wired up,
            // not after what a symbolic link points at.
            guard let file = describe(path: resolved, relativePath: (root as NSString).lastPathComponent) else {
                return WalkResult(files: [])
            }
            return WalkResult(files: [file])
        }

        var files: [WalkedFile] = []
        var truncated = false
        visit(dir: resolved, relative: "", depth: 0, files: &files, truncated: &truncated)
        files.sort { $0.relativePath.utf8.lexicographicallyPrecedes($1.relativePath.utf8) }
        return WalkResult(files: files, truncated: truncated)
    }

    /// Files and links of one folder first (in byte order), then its subfolders (also in byte order).
    private static func visit(dir: String, relative: String, depth: Int,
                              files: inout [WalkedFile], truncated: inout Bool) {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: dir) else { return }
        let sorted = names.sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }
        var subfolders: [(name: String, full: String, rel: String)] = []
        for name in sorted {
            if truncated { return }
            if skippedNames.contains(name) { continue }
            let full = dir + "/" + name
            let rel = relative.isEmpty ? name : relative + "/" + name
            guard let attrs = try? fm.attributesOfItem(atPath: full) else { continue }
            let type = attrs[.type] as? FileAttributeType
            if type == FileAttributeType.typeSymbolicLink {
                if files.count >= maxFiles {
                    truncated = true
                    return
                }
                let target = try? fm.destinationOfSymbolicLink(atPath: full)
                files.append(WalkedFile(relativePath: rel, path: full, size: 0, mtime: 0,
                                        isSymlink: true, linkTarget: target ?? "", isExecutable: false))
            } else if type == FileAttributeType.typeDirectory {
                subfolders.append((name: name, full: full, rel: rel))
            } else if type == FileAttributeType.typeRegular {
                if files.count >= maxFiles {
                    truncated = true
                    return
                }
                files.append(file(from: attrs, path: full, relativePath: rel))
            }
        }
        if depth >= maxDepth { return }
        for folder in subfolders {
            if truncated { return }
            // A Python virtual environment, whatever its name.
            if fm.fileExists(atPath: folder.full + "/pyvenv.cfg") { continue }
            visit(dir: folder.full, relative: folder.rel, depth: depth + 1, files: &files, truncated: &truncated)
        }
    }

    /// The first `maxBytes` bytes of a plain file (all of it when it is smaller; empty for an empty file). nil
    /// when it is gone or is not a plain file. The type is checked again on the open descriptor, so a file
    /// swapped for a link, a pipe or a device after the listing is never followed or waited on (`O_NOFOLLOW`:
    /// a link is refused; `O_NONBLOCK`: opening a pipe does not wait for a writer). The same way
    /// `ClaudeIntegration.readPlainFile` reads the state files.
    static func readPlainFile(atPath path: String, maxBytes: Int) -> Data? {
        let fd = Darwin.open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else {
            Darwin.close(fd)
            return nil
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)   // closes `fd` when it goes
        do {
            return try handle.read(upToCount: maxBytes) ?? Data()   // nil: an empty file
        } catch {
            return nil
        }
    }

    private static func describe(path: String, relativePath: String) -> WalkedFile? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path) else { return nil }
        // Only a regular file: a named pipe or a device must never be opened.
        guard (attrs[.type] as? FileAttributeType) == FileAttributeType.typeRegular else { return nil }
        return file(from: attrs, path: path, relativePath: relativePath)
    }

    private static func file(from attrs: [FileAttributeKey: Any], path: String, relativePath: String) -> WalkedFile {
        let size = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
        let mtime = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let mode = (attrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
        return WalkedFile(relativePath: relativePath, path: path, size: size, mtime: mtime,
                          isSymlink: false, linkTarget: nil, isExecutable: (mode & 0o111) != 0)
    }
}
