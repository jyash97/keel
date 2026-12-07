// AppMoveRules.swift
// Layer: KeelCore / Core / rules (pure).
// "Move Keel to Applications?" (owner's decision 7): when Keel is opened from the disk image or from Downloads, it
// offers once to put itself in Applications, where it keeps working after the disk image is ejected and can open at
// login. This file decides whether to offer, what to do (copy or a plain move) and where to, and holds the words.
// The App layer (App/AppMover.swift) reads the file system, does the copy or the move and relaunches.
//
// The one rule about the person's files: Keel never deletes or trashes the copy the person opened. From Downloads it
// is a plain move (one rename of the app bundle the person just opened, nothing copied and deleted); from a disk
// image, or when a rename cannot work, it is a copy and the original stays where it was. An older Keel already in
// Applications is replaced only after the person said Replace, and it goes to the Trash, not away.
import Foundation

/// Where the copy the person opened sits, for the words of the card.
public enum AppMovePlace: Equatable {
    /// On a mounted disk image (a read-only volume under /Volumes).
    case diskImage
    /// In ~/Downloads (or a folder inside it).
    case downloads
    /// Anywhere else that is not Applications (the Desktop, a build folder).
    case elsewhere
}

/// How Keel gets into Applications.
public enum AppMoveMethod: Equatable {
    /// A copy (ditto); the original stays. Always for a disk image.
    case copy
    /// A plain move: one rename of the app bundle the person opened. Only from Downloads, on the same disk.
    case move
}

/// What Keel will do when the person says Move.
public struct AppMovePlan: Equatable {
    /// The app bundle to take: the original the person opened (for a translocated copy, where it really is).
    public var source: String
    /// The folder it goes into ("/Applications", or "~/Applications" when only that one can be written).
    public var folder: String
    /// The full path it will have there ("/Applications/Keel.app").
    public var destination: String
    public var method: AppMoveMethod
    public var place: AppMovePlace

    public init(source: String, folder: String, destination: String, method: AppMoveMethod, place: AppMovePlace) {
        self.source = source
        self.folder = folder
        self.destination = destination
        self.method = method
        self.place = place
    }
}

/// What Keel found about the Applications folder before moving.
public enum AppMoveTarget: Equatable {
    /// Nothing there with that name: move or copy straight in.
    case free
    /// A Keel is there already. `newer`: it is a newer version than this one (offer to open it instead).
    case existing(version: String?, newer: Bool)
    /// Neither /Applications nor ~/Applications can be written by this user.
    case noPermission
}

public enum AppMoveRules {
    /// The argument a moved copy is started with, so it opens its panel and says where it is now.
    public static let movedArgument = "--keel-moved-to-applications"
    /// UserDefaults: the source paths whose offer was answered (Move or Not now), so a copy is asked once.
    public static let answeredKey = "appMoveAnswered.v1"

    /// True when the launch should offer the move: Keel runs from a disk image, from a temporary copy macOS made
    /// (App Translocation, which is what a quarantined app in Downloads gets), or from Downloads. A copy anywhere else
    /// (a build folder) is never asked at launch; Settings still has the button.
    /// - originalPath: for a translocated copy, where the original is (nil when macOS did not say).
    public static func shouldOffer(location: LoginItemLocation, bundlePath: String, originalPath: String?,
                                   home: String) -> Bool {
        switch location {
        case .diskImage, .translocated:
            return true
        case .elsewhere:
            return isInDownloads(originalPath ?? bundlePath, home: home)
        case .applications, .notAnApp:
            return false
        }
    }

    /// True when Settings offers the button: anywhere Open at login cannot be trusted (not in Applications).
    public static func canOffer(location: LoginItemLocation) -> Bool {
        switch location {
        case .diskImage, .translocated, .elsewhere: return true
        case .applications, .notAnApp: return false
        }
    }

    public static func isInDownloads(_ path: String, home: String) -> Bool {
        guard !home.isEmpty else { return false }
        let downloads = home + "/Downloads"
        let clean = trimmed(path)
        return clean == downloads || clean.hasPrefix(downloads + "/")
    }

    /// Where the copy sits, for the words. A path under /Volumes counts as a disk image unless it is known to be
    /// writable (the same reading as `LoginItemRules.location`).
    public static func place(of path: String, home: String, volumeIsReadOnly: Bool?) -> AppMovePlace {
        let clean = trimmed(path)
        if clean.hasPrefix("/Volumes/") && volumeIsReadOnly != false { return .diskImage }
        if isInDownloads(clean, home: home) { return .downloads }
        return .elsewhere
    }

    /// The plan, or nil when neither Applications folder can be written (the card then says how to do it by hand).
    /// - runningPath: the bundle that is running (a translocated path when macOS made a temporary copy).
    /// - originalPath: where the person's own copy is, when Keel could find out (always for a non-translocated run).
    /// - sourceIsReadOnly: what the volume of the source said (nil when not asked or unknown).
    public static func plan(runningPath: String, originalPath: String?, home: String, sourceIsReadOnly: Bool?,
                            applicationsWritable: Bool, userApplicationsWritable: Bool) -> AppMovePlan? {
        let source = trimmed(originalPath ?? runningPath)
        let origin = AppMoveRules.place(of: source, home: home, volumeIsReadOnly: sourceIsReadOnly)
        let folder: String
        if applicationsWritable {
            folder = "/Applications"
        } else if userApplicationsWritable && !home.isEmpty {
            folder = home + "/Applications"
        } else {
            return nil
        }
        // A plain move only for the person's own copy in Downloads. Without the original's path (macOS did not say
        // where the translocated copy came from) Keel copies from what is running and leaves the original alone.
        let ownCopyKnown = originalPath != nil || !LoginItemRules.isTranslocated(path: runningPath)
        let method: AppMoveMethod = origin == .downloads && ownCopyKnown && sourceIsReadOnly != true ? .move : .copy
        return AppMovePlan(source: source, folder: folder, destination: folder + "/" + bundleName(of: source),
                           method: method, place: origin)
    }

    /// "Keel.app" for any path ending in an app bundle; "Keel.app" when the name is not an app's.
    public static func bundleName(of path: String) -> String {
        let name = (trimmed(path) as NSString).lastPathComponent
        return name.hasSuffix(".app") && name.count > 4 ? name : "Keel.app"
    }

    /// True when `version` is a later version than `other` ("1.10.0" > "1.9.2"; numbers compared as numbers).
    public static func isNewer(_ version: String, than other: String) -> Bool {
        version.compare(other, options: .numeric) == .orderedDescending
    }

    /// What is in the way, from what the App layer read.
    /// - existingVersion: the short version of the Keel at the destination; nil when nothing is there.
    /// - existingIsThere: something is at the destination (even when its version could not be read).
    public static func target(plan: AppMovePlan?, existingIsThere: Bool, existingVersion: String?,
                              runningVersion: String) -> AppMoveTarget {
        guard plan != nil else { return .noPermission }
        guard existingIsThere else { return .free }
        let newer = existingVersion.map { isNewer($0, than: runningVersion) } ?? false
        return .existing(version: existingVersion, newer: newer)
    }

    private static func trimmed(_ path: String) -> String {
        var p = path
        while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
        return p
    }
}

/// The words of the card. One plain sentence each; the exact steps under Details.
public enum AppMoveText {
    public static let title = "Move Keel to Applications?"
    public static let moveButton = "Move"
    public static let notNow = "Not now"
    public static let working = "Moving\u{2026}"

    public static func message(place: AppMovePlace) -> String {
        switch place {
        case .diskImage:
            return "Keel is running from the disk image. In Applications it keeps working after you eject the disk image, and it can open at login."
        case .downloads:
            return "Keel is running from Downloads. In Applications it stays put, and it can open at login."
        case .elsewhere:
            return "Keel is not in Applications. In Applications it stays put, and it can open at login."
        }
    }

    /// The Details lines: exactly what happens to which copy. `home` turns paths into "~/Downloads/Keel.app".
    public static func details(_ plan: AppMovePlan, home: String) -> [String] {
        var lines: [String] = []
        switch plan.method {
        case .move:
            lines.append("Keel moves \(shown(plan.source, home: home)) to \(shown(plan.folder, home: home)). Nothing else in that folder changes.")
        case .copy:
            lines.append("Keel copies itself to \(shown(plan.folder, home: home)). The copy you opened stays where it is"
                + (plan.place == .diskImage ? "; the disk image is not changed." : "."))
        }
        lines.append("Then Keel opens the copy in Applications and this one quits. Your settings stay as they are.")
        return lines
    }

    // Already in Applications.
    public static let replaceTitle = "Replace the Keel in Applications?"
    public static let replaceButton = "Replace"
    public static func replaceMessage(existing: String?, running: String) -> String {
        let old = existing.map { "Keel \($0)" } ?? "another copy of Keel"
        return "Applications already has \(old). Keel puts it in the Trash and puts this one (\(running)) in its place."
    }
    public static let newerTitle = "Applications has a newer Keel"
    public static let openNewerButton = "Open it"
    public static func newerMessage(existing: String, running: String) -> String {
        "Applications has Keel \(existing); this one is \(running). Open the one in Applications instead? This copy quits."
    }

    // Cannot write.
    public static let noPermissionTitle = "Keel can't add itself to Applications"
    public static let noPermissionMessage = "Your account can't add apps to Applications on this Mac. Drag Keel there in Finder (it asks for an administrator), then open it from there."
    public static let showInFinder = "Show in Finder"
    public static let close = "Close"

    // Something went wrong.
    public static let failedTitle = "Keel couldn't move itself"
    public static func failedMessage(_ reason: String) -> String {
        let clean = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        let sentence = clean.isEmpty ? "" : (clean.hasSuffix(".") ? clean : clean + ".") + " "
        return sentence + "The copy you opened is where it was. You can drag Keel to Applications in Finder."
    }
    public static let tryAgain = "Try again"
    /// The Keel in Applications is open right now, so it cannot be replaced.
    public static let existingRunning = "The Keel in Applications is open. Quit it first."
    /// The copy is in place but macOS did not open it.
    public static func openFailed(_ path: String, home: String) -> String {
        "Keel is in \(shown((path as NSString).deletingLastPathComponent, home: home)) now, but macOS did not open it. Open it from there."
    }

    /// The toast the copy in Applications shows when it starts after the move.
    public static let movedToast = "Keel is in Applications now."

    /// Settings > Mac: the button in the "Move Keel to Applications" block.
    public static let settingsButton = "Move to Applications"

    /// "~/Downloads/Keel.app" for a path in the home folder; other paths as they are.
    public static func shown(_ path: String, home: String) -> String {
        if !home.isEmpty && (path == home || path.hasPrefix(home + "/")) { return "~" + String(path.dropFirst(home.count)) }
        return path
    }
}
