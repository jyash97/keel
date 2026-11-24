// BlockedFolders.swift
// Layer: KeelCore / Workspace / rules (pure: values in, values out; no IO, no clock).
// Folders the Cleanup scan could not read because macOS said no. Mostly the privacy prompt "Keel would like to
// access files in your Desktop folder" answered with Don't Allow: macOS (TCC) never asks again after that, and
// every read of the folder fails with "Operation not permitted". RepoDiscovery records such folders instead of
// skipping them quietly, so the Cleanup tab can say why a folder looks empty and offer to ask again.
//
// - ProtectedFolderKind: which macOS-protected place a path is in (Desktop, Documents, Downloads, a removable or
//   network volume, iCloud Drive, or none), and the privacy service `tccutil` knows it by.
// - BlockedFolder: one folder the scan could not list, and the scan folder it was found under.
// - FolderAccessRules: is an error a "no permission" one, which blocked folders are worth showing, and the exact
//   `tccutil reset` arguments (only for Keel's own bundle id, only for the services above).
import Foundation

/// The macOS-protected place a folder is in. macOS asks once per place ("files in your Desktop folder"),
/// not per folder, so this is what the Cleanup tab names.
public enum ProtectedFolderKind: String, Equatable, Hashable, CaseIterable {
    case desktop
    case documents
    case downloads
    /// Anything under /Volumes/<name> other than the startup disk (a USB drive, an SD card).
    case removableVolume
    /// A volume under /Volumes that is not local (a server share). Only known when the caller says so.
    case networkVolume
    /// ~/Library/Mobile Documents (iCloud Drive). macOS has no per-app reset for it.
    case iCloudDrive
    /// Not a protected place: plain file permissions (or Full Disk Access) are in the way.
    case other

    /// Classifies an absolute path. Inside counts: ~/Desktop/code is `.desktop`.
    /// - bootVolumeName: the startup disk's name ("Macintosh HD"); /Volumes/<that> is not removable.
    /// - isNetworkVolume: true when the caller found the volume is not local; a /Volumes path is then a network one.
    public static func of(path: String, home: String, bootVolumeName: String? = nil,
                          isNetworkVolume: Bool = false) -> ProtectedFolderKind {
        let p = trimmed(path)
        let h = trimmed(home)
        func inside(_ base: String) -> Bool { p == base || p.hasPrefix(base + "/") }
        if h.count > 1 {
            if inside(h + "/Desktop") { return .desktop }
            if inside(h + "/Documents") { return .documents }
            if inside(h + "/Downloads") { return .downloads }
            if inside(h + "/Library/Mobile Documents") { return .iCloudDrive }
        }
        if let volume = volumeName(of: p), volume != bootVolumeName {
            return isNetworkVolume ? .networkVolume : .removableVolume
        }
        return .other
    }

    /// The protected place itself ("/Users/me/Desktop", "/Volumes/USB"), nil for `.other` or a path that is not
    /// in the place this kind names.
    public func location(of path: String, home: String) -> String? {
        let h = ProtectedFolderKind.trimmed(home)
        switch self {
        case .desktop: return h + "/Desktop"
        case .documents: return h + "/Documents"
        case .downloads: return h + "/Downloads"
        case .iCloudDrive: return h + "/Library/Mobile Documents"
        case .removableVolume, .networkVolume:
            return ProtectedFolderKind.volumeName(of: ProtectedFolderKind.trimmed(path)).map { "/Volumes/" + $0 }
        case .other: return nil
        }
    }

    /// The privacy service `tccutil reset` takes for this place; nil when there is none Keel may reset.
    public var tccService: String? {
        switch self {
        case .desktop: return "SystemPolicyDesktopFolder"
        case .documents: return "SystemPolicyDocumentsFolder"
        case .downloads: return "SystemPolicyDownloadsFolder"
        case .removableVolume: return "SystemPolicyRemovableVolumes"
        case .networkVolume: return "SystemPolicyNetworkVolumes"
        case .iCloudDrive, .other: return nil
        }
    }

    /// "USB" for "/Volumes/USB/code"; nil for a path not under /Volumes.
    public static func volumeName(of path: String) -> String? {
        guard path.hasPrefix("/Volumes/") else { return nil }
        let name = path.dropFirst("/Volumes/".count).split(separator: "/", omittingEmptySubsequences: false).first
        guard let found = name, !found.isEmpty else { return nil }
        return String(found)
    }

    /// Drops trailing slashes ("/Users/me/" -> "/Users/me"), keeping "/" itself.
    static func trimmed(_ path: String) -> String {
        var p = path
        while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
        return p
    }
}

/// A folder the scan could not list because permission was denied.
public struct BlockedFolder: Equatable, Hashable {
    /// The folder that could not be listed.
    public var path: String
    /// The scan folder (from Settings or Cleanup's "Folders and age") it was found under; `path` itself when the
    /// scan folder is the one blocked.
    public var root: String
    public var kind: ProtectedFolderKind

    public init(path: String, root: String, kind: ProtectedFolderKind) {
        self.path = path
        self.root = root
        self.kind = kind
    }

    /// True when the blocked folder is one of the scan folders (so "Remove folder" applies to it).
    public var isScanRoot: Bool { path == root }
}

public enum FolderAccessRules {
    /// The only program Keel runs for this, by its full path (never through a shell).
    public static let tccutilPath = "/usr/bin/tccutil"

    /// System Settings > Privacy & Security > Files and Folders (macOS 13 and later open it from this address;
    /// removable and network volumes are on the same page).
    public static let settingsAddress = "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders"

    /// The services `resetArguments` accepts: exactly the ones `ProtectedFolderKind.tccService` names.
    public static let resettableServices: Set<String> = Set(ProtectedFolderKind.allCases.compactMap { $0.tccService })

    /// True for "you don't have permission": Foundation's NSFileReadNoPermissionError (257), or an underlying
    /// POSIX EPERM (what macOS privacy protection returns) or EACCES (file permissions). Follows the
    /// underlying-error chain a few levels.
    public static func isPermissionDenied(_ error: Error) -> Bool {
        var current: NSError? = error as NSError
        var depth = 0
        while let ns = current, depth < 5 {
            if ns.domain == NSCocoaErrorDomain && ns.code == CocoaError.Code.fileReadNoPermission.rawValue { return true }
            if ns.domain == NSPOSIXErrorDomain && (ns.code == Int(EPERM) || ns.code == Int(EACCES)) { return true }
            current = ns.userInfo[NSUnderlyingErrorKey] as? NSError
            depth += 1
        }
        return false
    }

    /// Whether a folder the scan could not list is worth telling the person about: a scan folder itself, or a
    /// protected place itself met on the way (~/Desktop under a scan folder of ~). Any other unreadable folder
    /// deeper down is left out: macOS protects the place as a whole, so a folder inside a readable Desktop that
    /// cannot be listed has ordinary file permissions in the way, and the card's words would be wrong for it.
    public static func shouldReport(path: String, isScanRoot: Bool, kind: ProtectedFolderKind, home: String) -> Bool {
        if isScanRoot { return true }
        guard let location = kind.location(of: path, home: home) else { return false }
        return ProtectedFolderKind.trimmed(path) == location
    }

    /// Only one entry per folder, in the order met.
    public static func deduplicated(_ folders: [BlockedFolder]) -> [BlockedFolder] {
        var seen = Set<String>()
        return folders.filter { seen.insert($0.path).inserted }
    }

    /// The arguments for `tccutil reset <service> <bundle id>`, or nil when Keel must not run it: an unknown
    /// service, or no bundle id (`swift run` has none, and a reset without one would clear the answer for EVERY
    /// app). The caller passes Keel's own `Bundle.main.bundleIdentifier`, never another app's.
    public static func resetArguments(service: String, bundleId: String?) -> [String]? {
        guard resettableServices.contains(service),
              let id = bundleId, !id.isEmpty, !id.hasPrefix("-"),
              id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }) else { return nil }
        return ["reset", service, id]
    }

    /// True when "Ask again" can be offered for this kind of place.
    public static func canAskAgain(kind: ProtectedFolderKind, bundleId: String?) -> Bool {
        guard let service = kind.tccService else { return false }
        return resetArguments(service: service, bundleId: bundleId) != nil
    }

    /// Why `tccutil reset` failed, in a few words for the toast.
    public static func resetFailureText(exitCode: Int32, output: String, timedOut: Bool) -> String {
        if timedOut { return "tccutil did not answer" }
        if exitCode == -1 { return "tccutil could not be started" }
        let firstLine = output.split(whereSeparator: \.isNewline).first
            .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        if firstLine.isEmpty { return "tccutil stopped with code \(exitCode)" }
        return firstLine.count > 120 ? String(firstLine.prefix(119)) + "\u{2026}" : firstLine
    }
}
