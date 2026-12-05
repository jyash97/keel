// MigrationRules.swift
// Layer: KeelCore / Migration / rules (pure: values in, values out, no files, no UserDefaults).
// v0.9.0 renamed the app from Tend to Keel. These are the rules for carrying a Tend install over,
// the decisions only; LegacyMigration (next to this file) does the file work around them.
//
//   - which names are "old" (scripts, folder, bundle id, markers);
//   - how an old settings.json / hooks.json command is rewritten to the new script path;
//   - what to do with the support folder (move it, or leave both alone);
//   - which UserDefaults keys are copied from the old app id;
//   - what happens to the old scripts afterwards (forward for a week, then delete).
//
// For a React/TypeScript reader: like a database migration file, except that it must also be safe
// to run on a Mac where half of it already ran (every rule here answers "nothing to do" for a
// second run).
import Foundation

public enum MigrationRules {

    // MARK: - Old names

    public static let legacyBundleId = "app.tend.mac"
    /// The folder under ~/Library/Application Support before v0.9.0 and the one after it.
    public static let legacySupportFolder = "Tend"
    public static let supportFolder = "Keel"
    /// The variable that carried the active account's name into a terminal. Both names are exported.
    public static let legacyAccountVariable = "TEND_ACCOUNT"

    /// The one quiet notice after a migration.
    public static let notice = "Tend is now Keel. Your settings came with it."

    // MARK: - Markers kept in UserDefaults

    /// Set once the old defaults were looked at, so a key the user later removes is never copied again.
    public static let defaultsDoneKey = "migratedFromTend.v1"
    /// A migration happened and the notice was not shown yet / was shown.
    public static let noticePendingKey = "tendToKeelNoticePending.v1"
    public static let noticeShownKey = "tendToKeelNoticeShown.v1"

    /// Codex runs only hooks the person trusted, and the guard command changed name: one more line, once.
    public static let codexRetrustNotice = "In Codex, run /hooks once to trust Keel's guard again."
    public static let codexRetrustPendingKey = "tendToKeelCodexRetrust.v1"

    /// The toast text: the migration notice and/or the Codex line, in one sentence block. nil when neither is due.
    public static func noticeText(migration: Bool, codexRetrust: Bool) -> String? {
        var parts: [String] = []
        if migration { parts.append(notice) }
        if codexRetrust { parts.append(codexRetrustNotice) }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    /// True when the notice should be shown now: a migration changed something and it was not shown before.
    public static func noticeDue(pending: Bool, shown: Bool) -> Bool {
        pending && !shown
    }

    /// True when anything was carried over (a moved folder, copied keys or rewritten files).
    public static func shouldAnnounce(movedFolder: Bool, copiedKeys: Int, rewrittenFiles: Int) -> Bool {
        movedFolder || copiedKeys > 0 || rewrittenFiles > 0
    }

    // MARK: - The support folder

    public enum PathKind: Equatable {
        case missing
        case folder
        case symlink
        case file
    }

    public enum SupportFolderPlan: Equatable {
        /// There is no old folder (a new install, or it was moved before): nothing to do. Settled.
        case nothingToMove
        /// The old folder is a link to the Keel folder (the one Keel made earlier): nothing to do. Settled.
        case alreadyLinked
        /// The old folder is a link to a place that is not there. Nothing is touched. Unsettled.
        case legacyUnavailable
        /// The old folder is a link (the user's own, e.g. into Dropbox) and Keel has no folder yet: the link
        /// itself is renamed to Keel, and a link Tend -> Keel takes its place. Settled.
        case moveLink
        /// Rename Application Support/Tend to Application Support/Keel (copy if the rename fails). Settled.
        case move
        /// A copy of the old folder was made on an earlier launch (the rename had failed): nothing to do,
        /// the old folder can go to the Trash. Settled.
        case copiedEarlier
        /// Both exist and are not the same folder: leave both alone, say so in Settings. Unsettled.
        case keepBoth

        /// Settled means step 2 (settings files, old scripts) may run; otherwise it waits.
        public var isSettled: Bool {
            switch self {
            case .nothingToMove, .alreadyLinked, .moveLink, .move, .copiedEarlier: return true
            case .legacyUnavailable, .keepBoth: return false
            }
        }
    }

    /// What to do with the old folder. It is recomputed on every launch, so a conflict a person later fixes
    /// (by moving the Keel folder to the Trash) is repaired by itself. The new folder is never overwritten
    /// and nothing is merged.
    /// - legacyTargetExists: the old path exists when links are followed.
    /// - same: both exist and are the same folder after resolving links.
    /// - copiedEarlier: `folderCopiedKey` is set.
    public static func supportFolderPlan(legacy: PathKind, current: PathKind, legacyTargetExists: Bool,
                                         same: Bool, copiedEarlier: Bool) -> SupportFolderPlan {
        switch legacy {
        case .missing, .file:
            return .nothingToMove
        case .symlink:
            if !legacyTargetExists { return .legacyUnavailable }
            if current == .missing { return .moveLink }
            return same ? .alreadyLinked : .keepBoth
        case .folder:
            if current == .missing { return .move }
            return copiedEarlier ? .copiedEarlier : .keepBoth
        }
    }

    /// Set when the rename failed and the folder was copied instead.
    public static let folderCopiedKey = "tendFolderCopied.v1"

    /// The words for a folder that could not be brought over (shown in Settings).
    public static func conflictNote(reason: String) -> String {
        "Keel couldn't bring over your Tend folder (\(reason)). Keel is using ~/Library/Application Support/Keel; "
            + "~/Library/Application Support/Tend was left as it is. To bring Tend's settings over instead, "
            + "quit Keel, move the Keel folder to the Trash, and open Keel again."
    }

    /// After a copy: the old folder is not used any more.
    public static let copiedNote = "Keel has your settings from Tend. The old folder ~/Library/Application Support/Tend "
        + "is no longer used; you can move it to the Trash."

    /// After the move a link `Tend` -> `Keel` stays for good (relative target, so it works wherever the
    /// folder is). Old script paths in settings files, old shell blocks, lines the user added by hand and
    /// unknown scripts keep resolving through it. It costs nothing, so Keel never removes it.
    public static let compatLinkTarget = supportFolder

    /// The Library baseline was `library/tend-lock.json`.
    public static let legacyLockfileName = "tend-lock.json"
    public static let lockfileName = "keel-lock.json"

    // MARK: - UserDefaults

    /// Every key the app stores in UserDefaults. The three without a type name are written by the
    /// app target (AppModel: idle notices and the Codex service's idle clocks).
    public static let defaultsKeys: [String] = [
        LimitResetStore.snapshotsKey,
        LimitResetStore.historyKey,
        UpdateStore.lastCheckKey,
        UpdateStore.availableKey,
        UpdateStore.notifiedKey,
        SessionLimitStore.resumesKey,
        SessionLimitStore.notifiedKey,
        SessionLimitStore.guardedKey,
        "serviceActivityClocks",
        "idleNotified",
        "lastIdleNotice"
    ]

    /// The keys to copy: known keys the old app id has and the new one does not. A key that already
    /// exists in the new domain always wins.
    public static func defaultsToCopy(legacyDomain: [String: Any]?, existingKeys: Set<String>) -> [String] {
        guard let domain = legacyDomain else { return [] }
        return defaultsKeys.filter { domain[$0] != nil && !existingKeys.contains($0) }
    }

    // MARK: - Script names and commands

    /// The three old script names, with the three that replace them.
    public static let legacyScriptNames: [String] = [
        KeelScripts.legacyStatusLineName, KeelScripts.legacyHookName, KeelScripts.legacyGuardName
    ]

    /// True when `word` appears in `text` and is not the end of a longer word ("extend-guard" does
    /// not contain the script "tend-guard").
    static func containsWord(_ text: String, _ word: String) -> Bool {
        var start = text.startIndex
        while start < text.endIndex, let range = text.range(of: word, range: start..<text.endIndex) {
            if range.lowerBound == text.startIndex { return true }
            let previous = text[text.index(before: range.lowerBound)]
            if !(previous.isLetter || previous.isNumber) { return true }
            start = range.upperBound
        }
        return false
    }

    /// True when `name` stands as a whole file name in `text`: at the very start (a bare process name) or right
    /// after a "/", and followed by the end, a space or a quote. So `"<bin>/keel-hook.sh" Stop` runs Keel's hook,
    /// while a person's own `/Users/x/bin/my-keel-hook.sh-wrapper` or `~/tools/keel-hooks/run.sh` does not: Disconnect
    /// removes only what this matches, so a near-miss must never count.
    static func containsFileName(_ text: String, _ name: String) -> Bool {
        var start = text.startIndex
        while start < text.endIndex, let range = text.range(of: name, range: start..<text.endIndex) {
            let startsName = range.lowerBound == text.startIndex || text[text.index(before: range.lowerBound)] == "/"
            let endsName = range.upperBound == text.endIndex || text[range.upperBound].isWhitespace
                || text[range.upperBound] == "\"" || text[range.upperBound] == "'"
            if startsName && endsName { return true }
            start = text.index(after: range.lowerBound)
        }
        return false
    }

    /// A status line command that runs one of Keel's wrappers (new or old name).
    public static func isStatusLineCommand(_ command: String) -> Bool {
        containsFileName(command, KeelScripts.statusLineName) || containsFileName(command, KeelScripts.legacyStatusLineName)
    }

    /// A hook command that runs Keel's event hook (new or old name).
    public static func isHookCommand(_ command: String) -> Bool {
        containsFileName(command, KeelScripts.hookName) || containsFileName(command, KeelScripts.legacyHookName)
    }

    /// A hook command that runs Keel's guard (new or old name).
    public static func isGuardCommand(_ command: String) -> Bool {
        containsFileName(command, KeelScripts.guardName) || containsFileName(command, KeelScripts.legacyGuardName)
    }

    /// A hook command that runs Keel's ask script (it has no old name).
    public static func isAskCommand(_ command: String) -> Bool {
        containsFileName(command, KeelScripts.askName)
    }

    /// A hook command that runs Keel's subagent script (it has no old name).
    public static func isSubagentCommand(_ command: String) -> Bool {
        containsFileName(command, KeelScripts.subagentName)
    }

    /// A command that runs any of Keel's own scripts: the status line, the event hook, the guard, the ask script or
    /// the subagent script (new or old name). The one list the Library and the session rules share.
    public static func isKeelScriptCommand(_ command: String) -> Bool {
        isHookCommand(command) || isStatusLineCommand(command) || isGuardCommand(command)
            || isAskCommand(command) || isSubagentCommand(command)
    }

    /// The old script a command runs, e.g. "tend-hook.sh". The name must stand as a file name
    /// (after a "/"), so a foreign file that merely contains it is left alone.
    public static func legacyScriptName(in command: String) -> String? {
        for name in legacyScriptNames {
            guard let range = command.range(of: name), range.lowerBound > command.startIndex,
                  command[command.index(before: range.lowerBound)] == "/" else { continue }
            return name
        }
        return nil
    }

    public static func isLegacyCommand(_ command: String) -> Bool {
        legacyScriptName(in: command) != nil
    }

    /// True when raw file text mentions an old script (a cheap check before parsing a JSON file).
    public static func mentionsLegacyScript(_ text: String) -> Bool {
        legacyScriptNames.contains { containsWord(text, $0) }
    }

    /// True when raw text mentions Keel's guard under either name (used before reading an unreadable file).
    public static func mentionsGuard(_ text: String) -> Bool {
        text.contains("keel-guard") || containsWord(text, "tend-guard")
    }

    /// An old command rewritten to the new script under `binDir`, or nil when it is not an old command.
    ///
    ///   "<old>/bin/tend-hook.sh" Stop         ->  "<binDir>/keel-hook.sh" Stop
    ///   "<old>/bin/tend-guard.sh" claude Pre  ->  "<binDir>/keel-guard.sh" claude Pre
    ///   "<old>/bin/tend-hook.sh" Stop         ->  '<binDir with $>/keel-hook.sh' Stop
    ///
    /// Everything after the script (the event, the agent name) is kept. A command that is not in the
    /// quoted form Keel wrote (edited by hand) only has the file name and the folder name swapped.
    public static func rewrittenCommand(_ command: String, binDir: String) -> String? {
        guard let legacy = legacyScriptName(in: command),
              let current = KeelScripts.currentName(forLegacy: legacy),
              let range = command.range(of: legacy) else { return nil }
        let before = command[command.startIndex..<range.lowerBound]
        let after = command[range.upperBound...]
        // The quoted form Keel wrote: the command starts with the quoted script path. A command that merely
        // contains a quoted old script after something else (a wrapper) gets its names swapped instead.
        // Rebuilt with `KeelScripts.quotedPath`, so it is exactly what Connect writes: the old double-quoted text for
        // an ordinary path, single quotes for a path with a character a shell expands inside double quotes.
        if before.hasPrefix("\""), !before.dropFirst().contains("\""), after.hasPrefix("\"") {
            var result = KeelScripts.quotedPath(binDir: binDir, name: current)
            result.append(contentsOf: after.dropFirst())   // the old closing quote is part of `quotedPath`
            return result
        }
        var out = command.replacingOccurrences(of: legacy, with: current)
        out = out.replacingOccurrences(of: "/Application Support/" + legacySupportFolder + "/",
                                       with: "/Application Support/" + supportFolder + "/")
        return out
    }

    // MARK: - The old scripts afterwards

    /// A running Claude Code session keeps the hook command it started with. So the old script is not
    /// deleted at once: it becomes a tiny file that runs the new script. Each run touches the file, so
    /// its modification time means "last used", and it goes a week after its last use.
    public static let shimMarker = "# keel-forwarding-script"
    public static let shimLifetime: TimeInterval = 7 * 24 * 3600

    public static func shimContent(forNewName name: String) -> String {
        [
            "#!/bin/sh",
            shimMarker + ": Keel was called Tend before v0.9.0. This file passes the call on and is removed a week after its last use.",
            "/usr/bin/touch -c \"$0\" 2>/dev/null",
            "exec \"$(dirname \"$0\")/" + name + "\" \"$@\"",
            ""
        ].joined(separator: "\n")
    }

    public static func isShim(_ text: String) -> Bool {
        text.contains(shimMarker)
    }

    public static func shimIsStale(modified: Date?, now: Date) -> Bool {
        guard let modified = modified else { return true }
        return now.timeIntervalSince(modified) > shimLifetime
    }

    public enum LegacyScriptAction: Equatable {
        case leave
        case makeShim
        case delete
    }

    /// What to do with one old script file.
    /// - text: its contents; nil when the file is not there.
    /// - stillReferenced: a settings or hooks file we know of still points at it (or could not be rewritten).
    public static func action(forScript text: String?, modified: Date?, stillReferenced: Bool, now: Date) -> LegacyScriptAction {
        guard let text = text, !stillReferenced else { return .leave }
        if isShim(text) { return shimIsStale(modified: modified, now: now) ? .delete : .leave }
        return .makeShim
    }

    // MARK: - The old Tend.app

    /// Tend 0.8 and Keel in the same folder undo each other's settings (Tend does not know the new script
    /// names), so Keel offers to quit the old app and move it to the Trash.
    public struct LegacyAppInstance: Equatable {
        public var pid: Int32
        public var bundlePath: String

        public init(pid: Int32, bundlePath: String) {
            self.pid = pid
            self.bundlePath = bundlePath
        }
    }

    public struct LegacyAppPlan: Equatable {
        /// Copies that are running (asked to quit the normal way).
        public var quit: [LegacyAppInstance]
        /// The .app folders to move to the Trash (installed or running from there).
        public var trash: [String]
    }

    /// What to offer, or nil when there is nothing to do. Keel itself, copies already in the Trash and
    /// duplicates never count; a running copy counts as installed at the folder it runs from.
    public static func legacyAppPlan(running: [LegacyAppInstance], installed: [String], ownBundlePath: String) -> LegacyAppPlan? {
        func isOther(_ path: String) -> Bool { !path.isEmpty && path != ownBundlePath }
        var quit: [LegacyAppInstance] = []
        var seenPids = Set<Int32>()
        for instance in running where isOther(instance.bundlePath) || instance.bundlePath.isEmpty {
            if seenPids.insert(instance.pid).inserted { quit.append(instance) }
        }
        var trash: [String] = []
        var seenPaths = Set<String>()
        for path in running.map({ $0.bundlePath }) + installed
        where isOther(path) && !path.contains("/.Trash/") {
            if seenPaths.insert(path).inserted { trash.append(path) }
        }
        if quit.isEmpty && trash.isEmpty { return nil }
        return LegacyAppPlan(quit: quit, trash: trash)
    }
}
