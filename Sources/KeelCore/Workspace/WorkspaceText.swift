// WorkspaceText.swift
// Layer: KeelCore / Workspace / rules (pure: values in, words out; no IO, no clock).
// The plain words of the Cleanup tab (the Workspace feature): the big line, why a worktree is kept, and
// the title of the "kept safe" group. They are built from the facts on a `Worktree`, not from the
// stored `protectionReason`, which stays technical on purpose: other rules compare it (for example
// `StaleRules.isCouldNotInspect`), and the cached scan keeps it. Nothing here decides anything.
import Foundation

public enum WorkspaceText {
    /// The em dash between a reason and "kept" ("Has changes you haven't saved — kept").
    private static let dash = "\u{2014}"

    /// The words after the big number: " in 6 old worktrees", or " in 4 of 6 old worktrees" when some are
    /// un-ticked. (A worktree is git's name for a second checkout of a project; the tab subtitle says so.)
    public static func bigSuffix(selected: Int, total: Int) -> String {
        let noun = total == 1 ? "worktree" : "worktrees"
        if selected == total { return " in \(total) old \(noun)" }
        return " in \(selected) of \(total) old \(noun)"
    }

    /// Why Keel keeps a worktree, in plain words: "Has changes you haven't saved — kept",
    /// "Has 2 commits you haven't pushed — kept", "Locked in git — kept", "Open in a terminal or editor — kept".
    public static func keptReason(_ wt: Worktree) -> String {
        if StaleRules.isCouldNotInspect(wt.protectionReason) {
            return "Keel could not check it \(dash) kept"
        }
        var parts: [String] = []
        if wt.isDirty { parts.append("changes you haven't saved") }
        if !wt.isMerged && wt.localOnlyCommits > 0 {
            parts.append(wt.localOnlyCommits == 1 ? "1 commit you haven't pushed"
                                                  : "\(wt.localOnlyCommits) commits you haven't pushed")
        }
        if wt.isLocked {
            if parts.isEmpty { return "Locked in git \(dash) kept" }
            parts.append("a lock on it")
        }
        if parts.isEmpty {
            if let reason = wt.protectionReason { return "\(reason.prefix(1).uppercased() + String(reason.dropFirst())) \(dash) kept" }
            if wt.inUse { return "Open in a terminal or editor \(dash) kept" }
            return "Kept"
        }
        return "Has \(joined(parts)) \(dash) kept"
    }

    /// The title of the collapsed group: "Kept safe: 3 — they have unsaved work".
    /// - withWork: worktrees kept for work that exists nowhere else (or because Keel could not check).
    /// - inUseOnly: worktrees kept only because something is open in them.
    public static func keptTitle(withWork: Int, inUseOnly: Int, other: Int = 0) -> String {
        let total = withWork + inUseOnly + other
        // Some are kept for other reasons (locked, their own git filters, submodules): no single reason fits.
        if other > 0 {
            if withWork == 0 && inUseOnly == 0 {
                return "Kept safe: \(total) \(dash) Keel leaves \(total == 1 ? "it" : "them") alone"
            }
            return "Kept safe: \(total) \(dash) see why on each one"
        }
        if inUseOnly == 0 {
            return "Kept safe: \(total) \(dash) \(total == 1 ? "it has" : "they have") unsaved work"
        }
        if withWork == 0 {
            return "Kept safe: \(total) \(dash) \(total == 1 ? "it is" : "they are") open right now"
        }
        return "Kept safe: \(total) \(dash) unsaved work, or open right now"
    }

    // MARK: - Folders the scan could not read (see BlockedFolders.swift)

    /// The name of the place macOS keeps Keel out of, as macOS names it in its own prompt: "Desktop",
    /// "Documents", "Downloads", "iCloud Drive", the volume's name ("USB"), or the folder ("~/code/private").
    public static func blockedName(_ folder: BlockedFolder, home: String) -> String {
        switch folder.kind {
        case .desktop: return "Desktop"
        case .documents: return "Documents"
        case .downloads: return "Downloads"
        case .iCloudDrive: return "iCloud Drive"
        case .removableVolume, .networkVolume:
            return ProtectedFolderKind.volumeName(of: folder.path) ?? tilde(folder.path, home: home)
        case .other: return tilde(folder.path, home: home)
        }
    }

    /// The card's title: "macOS isn't letting Keel read Desktop".
    public static func blockedTitle(name: String) -> String {
        "macOS isn't letting Keel read \(name)"
    }

    /// The card's sentence. Names "Ask again" only when the card has that button.
    public static func blockedBody(kind: ProtectedFolderKind, canAskAgain: Bool) -> String {
        let missing = "Keel can't look for worktrees there, so anything in it is missing from this list."
        if canAskAgain {
            return missing + " If you pressed Don't Allow, ask again, or turn Keel on in System Settings."
        }
        if kind == .other {
            return missing + " Check that you can open the folder in Finder, or remove it from the list."
        }
        return missing + " Turn Keel on in System Settings, under Files and Folders."
    }

    /// The Now tab's quiet line: "Keel can't read Desktop", "Keel can't read Desktop and Documents".
    public static func blockedShortLine(names: [String]) -> String {
        "Keel can't read \(joined(names))"
    }

    /// The Cleanup heading when nothing is old but some folders could not be read: it must not say "nothing".
    public static let nothingFoundReadable = "Nothing found in the folders Keel could read"

    /// "/Users/me/code" -> "~/code" (pure; no FileManager).
    static func tilde(_ path: String, home: String) -> String {
        let h = ProtectedFolderKind.trimmed(home)
        if h.count > 1 && (path == h || path.hasPrefix(h + "/")) { return "~" + String(path.dropFirst(h.count)) }
        return path
    }

    /// "a", "a and b", "a, b and c".
    private static func joined(_ parts: [String]) -> String {
        guard parts.count > 1, let last = parts.last else { return parts.first ?? "" }
        return parts.dropLast().joined(separator: ", ") + " and " + last
    }
}
