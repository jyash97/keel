// SelfUsage.swift
// Layer: KeelCore / Core / services.
// How much memory and disk Keel itself uses, so the app can show it honestly.
//   - Memory: Keel's own "physical footprint" (the same number Activity Monitor shows as Memory).
//     Cheap: one proc_pid_rusage call. Read on every tick.
//   - Storage: the app bundle, Keel's data folder (~/Library/Application Support/Keel) and its
//     cache folder. Walking folders costs a little, so the caller reads it once a minute at most.
import Foundation

public struct SelfStorage: Equatable {
    /// Keel.app on disk.
    public var appBytes: UInt64
    /// ~/Library/Application Support/Keel: settings, scripts, small status/event files.
    public var dataBytes: UInt64
    /// ~/Library/Caches/<bundle id>, if macOS created one.
    public var cacheBytes: UInt64

    public var totalBytes: UInt64 { appBytes + dataBytes + cacheBytes }

    public init(appBytes: UInt64, dataBytes: UInt64, cacheBytes: UInt64) {
        self.appBytes = appBytes
        self.dataBytes = dataBytes
        self.cacheBytes = cacheBytes
    }
}

public enum SelfUsage {
    /// Keel's own memory footprint in bytes (0 if it cannot be read).
    public static func memoryBytes() -> UInt64 {
        Libproc.usage(getpid())?.footprint ?? 0
    }

    /// - appPath: `Bundle.main.bundlePath` (passed in so KeelCore never touches the app bundle API
    ///   itself). When running from `swift run` this is the build folder, which is still honest.
    public static func storage(appPath: String, paths: Paths, bundleId: String) -> SelfStorage {
        let caches = paths.home + "/Library/Caches/" + bundleId
        return SelfStorage(appBytes: size(appPath),
                           dataBytes: size(paths.supportDir),
                           cacheBytes: size(caches))
    }

    private static func size(_ path: String) -> UInt64 {
        var isDir: ObjCBool = false
        guard !path.isEmpty, FileManager.default.fileExists(atPath: path, isDirectory: &isDir) else { return 0 }
        // A single file (the bare executable when not running from Keel.app): its own size.
        if !isDir.boolValue {
            let attrs = try? FileManager.default.attributesOfItem(atPath: path)
            return (attrs?[.size] as? NSNumber)?.uint64Value ?? 0
        }
        return WorktreeSizer.measure(path: path).total
    }
}
