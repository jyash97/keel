// UpdateInstallRules.swift
// Layer: KeelCore / Updates / rules (pure: no network, no files, no clock).
// "Update now": Keel replaces itself with the newer version and opens again, so nobody has to download a disk image.
// The work is done by the app (Updates/UpdateInstaller.swift); this file decides everything that can be decided
// without touching the Mac, so it is tested here.
//
// When Keel may update itself (`blocker`), else Settings offers only Download (the browser), as before:
//   - this copy is signed with a Developer ID, so it has a Team ID to compare the new copy with. An ad hoc signed
//     copy (a release made without the signing secrets, or a build of your own) can only Download;
//   - it is not running from the disk image or from the read-only copy macOS makes of an app opened straight
//     from Downloads (App Translocation): replacing either would not update anything;
//   - its folder can be written (no administrator password is ever asked);
//   - the address is an https .dmg on github.com.
//
// How the new copy is checked before it replaces this one (all of them, or nothing changes):
//   1. the disk image comes over https, only from github.com and the hosts GitHub sends release files from
//      (`isAllowedDownloadHost`), and is at most `maxDiskImageBytes`;
//   2. its SHA-256 matches the `.sha256` file published next to it in the same release (`checksumURL`,
//      `parseChecksum`);
//   3. the Keel.app inside is signed by the SAME Team ID as this copy, has Keel's bundle id, and its signature is
//      valid for every file in it (`requirement`, checked with the Security framework);
//   4. its version is the one the version file named, and newer than this one.
// Then a small script (`swapScript`) waits for this copy to quit, moves it aside, moves the new one into its place,
// opens it, and deletes the old copy. If the move fails, the old copy is put back and opened. Nothing else on the Mac
// is touched: settings, the agents' files and Keel's own folder stay as they are.
import Foundation

public enum UpdateInstallRules {

    /// Keel's bundle id; the new copy must have the same one.
    public static let bundleID = "app.keel.mac"
    /// The disk image is never larger than this (Keel's is about 10 MB).
    public static let maxDiskImageBytes: Int64 = 300 * 1024 * 1024
    /// The checksum file is one line.
    public static let maxChecksumBytes: Int64 = 4 * 1024
    /// The folder next to the app where the new copy is unpacked: on the same disk, so the final move is instant.
    /// A leftover from an update that never finished is deleted at the next launch (`isStagingFolderName`).
    public static let stagingPrefix = ".keel-update-"
    /// GitHub serves a release file from github.com, which sends the download on to one of these.
    public static let downloadHosts: Set<String> = [
        "github.com", "objects.githubusercontent.com", "release-assets.githubusercontent.com",
    ]

    /// Why Keel cannot update itself right now; nil when it can.
    public enum Blocker: Equatable {
        /// Ad hoc signed: there is no Team ID to check the new copy against.
        case notSigned
        /// Running from the disk image, or from App Translocation's read-only copy.
        case notInstalled
        /// The app's folder cannot be written.
        case folderNotWritable
        /// The address is not an https .dmg on github.com.
        case notADiskImage
    }

    /// - teamID: this copy's Team ID (nil when ad hoc signed or unsigned).
    /// - appPath: where this copy runs from ("/Applications/Keel.app").
    /// - folderWritable: whether the folder that holds it can be written.
    public static func blocker(teamID: String?, appPath: String, folderWritable: Bool, downloadURL: URL) -> Blocker? {
        guard let team = teamID?.trimmingCharacters(in: .whitespaces), !team.isEmpty else { return .notSigned }
        guard isInstalledLocation(appPath) else { return .notInstalled }
        guard folderWritable else { return .folderNotWritable }
        guard isDiskImageURL(downloadURL) else { return .notADiskImage }
        return nil
    }

    /// False for a copy running from a mounted disk image (/Volumes/...), from App Translocation, or that is not a
    /// .app at all (a build run from the terminal).
    public static func isInstalledLocation(_ appPath: String) -> Bool {
        let path = appPath.hasSuffix("/") ? String(appPath.dropLast()) : appPath
        guard path.hasPrefix("/"), path.lowercased().hasSuffix(".app") else { return false }
        if path.hasPrefix("/Volumes/") { return false }
        if path.contains("/AppTranslocation/") { return false }
        return true
    }

    /// An https address on github.com whose file name ends in .dmg, with no user name or password.
    public static func isDiskImageURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.host?.lowercased() == "github.com",
              url.user == nil, url.password == nil else { return false }
        return url.lastPathComponent.lowercased().hasSuffix(".dmg")
    }

    /// True when a download (or a redirect of one) may go to `url`: https and one of `downloadHosts`.
    public static func isAllowedDownloadHost(_ url: URL?) -> Bool {
        guard let url = url, url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
              let host = url.host?.lowercased() else { return false }
        return downloadHosts.contains(host)
    }

    /// The release's checksum file: the disk image's address with ".sha256" added ("Keel-1.2.0.dmg.sha256").
    public static func checksumURL(for diskImage: URL) -> URL? {
        URL(string: diskImage.absoluteString + ".sha256")
    }

    /// The SHA-256 in a checksum file ("3f2a…  Keel-1.2.0.dmg"): its first word when that is 64 hex characters,
    /// in lower case; nil otherwise.
    public static func parseChecksum(_ text: String) -> String? {
        guard let first = text.split(whereSeparator: { $0 == " " || $0 == "\t" || $0.isNewline }).first else { return nil }
        let word = String(first).lowercased()
        guard word.count == 64, word.allSatisfy({ $0.isHexDigit }) else { return nil }
        return word
    }

    /// The code requirement the new copy must meet: an Apple-issued certificate for this Team ID and Keel's bundle
    /// id. nil for a Team ID that is not 10 letters and digits (it is never put into the text otherwise).
    public static func requirement(teamID: String) -> String? {
        guard teamID.count == 10, teamID.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
        return "anchor apple generic and identifier \"\(bundleID)\" and certificate leaf[subject.OU] = \"\(teamID)\""
    }

    /// True when the new copy's version is the one offered and newer than the running one.
    public static func isExpectedVersion(_ found: String?, offered: String, running: String) -> Bool {
        guard let found = found, let new = SemanticVersion(found), let wanted = SemanticVersion(offered),
              let current = SemanticVersion(running) else { return false }
        return new == wanted && new > current
    }

    /// The staging folder for one update: next to the app ("/Applications/.keel-update-<id>").
    public static func stagingFolder(appPath: String, id: String) -> String {
        let app = appPath.hasSuffix("/") ? String(appPath.dropLast()) : appPath
        let parent = (app as NSString).deletingLastPathComponent
        return (parent as NSString).appendingPathComponent(stagingPrefix + id)
    }

    /// True for a folder name `stagingFolder` makes (cleaned up at launch).
    public static func isStagingFolderName(_ name: String) -> Bool {
        name.hasPrefix(stagingPrefix) && name.count > stagingPrefix.count && !name.contains("/")
    }

    /// The script that finishes the update after Keel quits. Arguments: Keel's pid, the app's path, the new copy's
    /// path, the staging folder. It waits up to 30 seconds for Keel to quit (else it changes nothing and only opens
    /// Keel), moves the old copy into the staging folder, moves the new one into place, and opens it. If the second
    /// move fails, the old copy goes back. The staging folder (with the old copy) is deleted only after a good swap.
    public static let swapScript = #"""
#!/bin/sh
# Keel: finishes "Update now" after Keel has quit. Touches only the app and its staging folder.
pid="$1"; app="$2"; new="$3"; stage="$4"
i=0
while kill -0 "$pid" 2>/dev/null; do
  i=$((i + 1))
  if [ "$i" -gt 300 ]; then open "$app"; exit 1; fi
  sleep 0.1
done
old="$stage/Keel-old.app"
if mv "$app" "$old"; then
  if mv "$new" "$app"; then
    open "$app"
    rm -rf "$stage"
    exit 0
  fi
  mv "$old" "$app"
fi
open "$app"
exit 1
"""#
}

/// Where "Update now" is.
public enum UpdateInstallState: Equatable {
    case idle
    /// Downloading the disk image; the fraction when the size is known.
    case downloading(fraction: Double?)
    /// Checking the checksum and the signature, unpacking.
    case checking
    /// All checked: Keel quits and the new copy opens.
    case restarting
    case failed(UpdateInstallFailure)

    public var isBusy: Bool {
        switch self {
        case .downloading, .checking, .restarting: return true
        case .idle, .failed: return false
        }
    }
}

public enum UpdateInstallFailure: Error, Equatable {
    /// No answer, a refused address, too large.
    case download
    /// The disk image is not the one the release published.
    case checksum
    /// The disk image could not be opened, or holds no Keel.app.
    case diskImage
    /// The new copy is not signed by the same developer, or its signature is broken.
    case signature
    /// The new copy is not the version that was offered.
    case version
    /// The new copy could not be put next to the app.
    case copy
}

public enum UpdateInstallText {
    public static let updateNow = "Update now"
    public static let download = "Download"

    /// The line under the notes while it works, or after it failed.
    public static func status(_ state: UpdateInstallState) -> String? {
        switch state {
        case .idle: return nil
        case .downloading(let fraction):
            guard let f = fraction else { return "Downloading\u{2026}" }
            return "Downloading\u{2026} \(Int((max(0, min(1, f)) * 100).rounded(.down)))%"
        case .checking: return "Checking the update\u{2026}"
        case .restarting: return "Restarting Keel\u{2026}"
        case .failed(let failure): return failureLine(failure)
        }
    }

    public static func failureLine(_ failure: UpdateInstallFailure) -> String {
        switch failure {
        case .download: return "The update couldn\u{2019}t be downloaded. Check your connection and try again, or use Download."
        case .checksum: return "The download didn\u{2019}t match the release, so nothing was changed. Try again, or use Download."
        case .diskImage: return "The download couldn\u{2019}t be opened, so nothing was changed. Use Download instead."
        case .signature: return "The new copy isn\u{2019}t signed by Keel\u{2019}s developer, so nothing was changed. Use Download instead."
        case .version: return "The download isn\u{2019}t the version that was offered, so nothing was changed. Try again later."
        case .copy: return "The new copy couldn\u{2019}t be put next to Keel, so nothing was changed. Use Download instead."
        }
    }

    /// The quiet line under the notes before a click: what Update now does.
    public static let explainer = "Keel downloads it, checks it is from the same developer, and restarts. Agents keep running."

    /// Why there is only Download, or nil when there is nothing worth saying.
    public static func blockerLine(_ blocker: UpdateInstallRules.Blocker) -> String? {
        switch blocker {
        case .notSigned: return nil   // releases before signing, and your own builds: Download, as always
        case .notInstalled: return "Move Keel to Applications to update it in place."
        case .folderNotWritable: return "Keel\u{2019}s folder can\u{2019}t be written, so use Download."
        case .notADiskImage: return nil
        }
    }
}
