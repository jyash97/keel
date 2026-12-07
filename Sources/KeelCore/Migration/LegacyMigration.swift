// LegacyMigration.swift
// Layer: KeelCore / Migration / services (file and UserDefaults work; the decisions are MigrationRules).
// Carries a Tend install (before v0.9.0) over to Keel. Two steps, both safe to run on every launch:
//
//   migrateStorage      (first thing at launch, before any store loads; quick, on the calling thread)
//     1. Application Support/Tend -> Application Support/Keel (a rename; a copy if the rename fails), and a
//        link Tend -> Keel that stays for good. The folder plan (MigrationRules.supportFolderPlan) is
//        recomputed on every launch; when it cannot settle, nothing else is migrated and Settings says why;
//     2. library/tend-lock.json -> library/keel-lock.json;
//     3. UserDefaults: the known keys of the old app id app.tend.mac, copied once.
//
//   migrateIntegrations (work queue, before the scripts are refreshed; only when the folder is settled)
//     4. every Claude Code settings.json and Codex hooks.json that runs tend-*.sh is rewritten to run
//        keel-*.sh (ClaudeIntegration / CodexHooksFile do the editing, with their atomic writes);
//     5. the old scripts become 3-line forwarders (a running session keeps its old command); a forwarder
//        is deleted a week after its last use. A real old script is never deleted.
//
// What it never does: edit a shell startup file (the old marker block keeps working through the link
// until Disconnect or the next Connect), overwrite anything in the new folder, or remove the link. Each
// rewrite of a settings.json / hooks.json goes through the editor's `backupBeforeChange` like every other
// edit (a snapshot in Keel's Backups folder first; when it cannot be made the file is left as it is and the
// old scripts stay for it); no new `.keel-backup` is made next to the file.
//
// Problems go to the unified log through `os.Logger` with the paths and error text marked private (they name the
// person's folders); NSLog would have logged them in public.
import Foundation
import os

/// What `migrateStorage` did.
public struct StorageMigrationReport: Equatable {
    public var plan: MigrationRules.SupportFolderPlan = .nothingToMove
    /// False when the folder could not be brought over: the rest of the migration waits (see Migration/README.md).
    public var settled = true
    public var movedSupportFolder = false
    /// The rename failed and the folder was copied instead (the old one is left behind).
    public var copiedSupportFolder = false
    public var linkedLegacyFolder = false
    public var renamedLockfile = false
    public var copiedKeys: [String] = []
    public var problems: [String] = []
    /// A sentence for Settings when the folder could not be brought over.
    public var conflict: String?
    /// A quiet sentence for Settings (the old folder can go to the Trash).
    public var info: String?

    public init() {}

    public var changedAnything: Bool {
        MigrationRules.shouldAnnounce(movedFolder: movedSupportFolder || copiedSupportFolder,
                                      copiedKeys: copiedKeys.count, rewrittenFiles: 0)
    }
}

/// What `migrateIntegrations` did.
public struct IntegrationMigrationReport: Equatable {
    /// The settings.json / hooks.json files that were rewritten.
    public var rewrittenFiles: [String] = []
    /// Files that could not be rewritten ("path: reason"); the old scripts stay for them.
    public var failures: [String] = []
    public var forwardingScripts = 0
    public var removedScripts = 0
    /// The folder was not settled, so nothing was touched.
    public var skipped = false

    public init() {}
}

public final class LegacyMigration {
    /// The migration's log. Free text in it (paths, error messages) is `.private`.
    private static let log = Logger(subsystem: "app.keel.mac", category: "migration")
    /// A file operation between two paths (injectable so a test can make it fail).
    public typealias FileOperation = (_ from: String, _ to: String) throws -> Void

    private let paths: Paths
    private let fm = FileManager.default
    private let rename: FileOperation
    private let copy: FileOperation

    /// - rename: how the old folder is moved (default `moveItem`).
    /// - copy: how it is copied when the rename fails (default `copyItem`).
    public init(paths: Paths = .standard,
                rename: @escaping FileOperation = { try FileManager.default.moveItem(atPath: $0, toPath: $1) },
                copy: @escaping FileOperation = { try FileManager.default.copyItem(atPath: $0, toPath: $1) }) {
        self.paths = paths
        self.rename = rename
        self.copy = copy
    }

    /// The defaults of the old app id as the system holds them (nil on a Mac that never ran Tend).
    public static func systemLegacyDomain() -> [String: Any]? {
        UserDefaults.standard.persistentDomain(forName: MigrationRules.legacyBundleId)
    }

    // MARK: - Step 1: folder, lockfile, defaults

    @discardableResult
    public func migrateStorage(defaults: UserDefaults = .standard,
                               legacyDomain: [String: Any]? = LegacyMigration.systemLegacyDomain()) -> StorageMigrationReport {
        var report = StorageMigrationReport()
        moveSupportFolder(defaults: defaults, into: &report)
        renameLockfile(into: &report)
        copyDefaults(from: legacyDomain, to: defaults, into: &report)
        for problem in report.problems { Self.log.error("migration from Tend: \(problem, privacy: .private)") }
        // The notice is only for a migration that finished; an unsettled folder says its piece in Settings.
        if report.settled && report.changedAnything { defaults.set(true, forKey: MigrationRules.noticePendingKey) }
        return report
    }

    /// True when step 2 may run: the old folder is gone, linked, or was copied. Recomputed from the disk.
    public func storageIsSettled(defaults: UserDefaults = .standard) -> Bool {
        currentPlan(defaults: defaults).isSettled
    }

    private func kind(of path: String) -> MigrationRules.PathKind {
        guard let attributes = try? fm.attributesOfItem(atPath: path) else { return .missing }
        guard let type = attributes[.type] as? FileAttributeType else { return .file }
        if type == .typeDirectory { return .folder }
        if type == .typeSymbolicLink { return .symlink }
        return .file
    }

    private func currentPlan(defaults: UserDefaults) -> MigrationRules.SupportFolderPlan {
        let legacy = kind(of: paths.legacySupportDir)
        let current = kind(of: paths.supportDir)
        var same = false
        if legacy != .missing, current != .missing {
            let first = URL(fileURLWithPath: paths.legacySupportDir).resolvingSymlinksInPath().path
            let second = URL(fileURLWithPath: paths.supportDir).resolvingSymlinksInPath().path
            same = first == second
        }
        return MigrationRules.supportFolderPlan(legacy: legacy, current: current,
                                                legacyTargetExists: fm.fileExists(atPath: paths.legacySupportDir),
                                                same: same,
                                                copiedEarlier: defaults.bool(forKey: MigrationRules.folderCopiedKey))
    }

    private func moveSupportFolder(defaults: UserDefaults, into report: inout StorageMigrationReport) {
        let plan = currentPlan(defaults: defaults)
        report.plan = plan
        report.settled = plan.isSettled
        switch plan {
        case .nothingToMove, .alreadyLinked:
            return
        case .copiedEarlier:
            report.info = MigrationRules.copiedNote
        case .legacyUnavailable:
            let reason = "the Tend folder is a link to a place that isn't there"
            report.problems.append(reason)
            report.conflict = MigrationRules.conflictNote(reason: reason)
        case .keepBoth:
            let reason = "both folders exist"
            report.problems.append("\(reason): \(paths.legacySupportDir) and \(paths.supportDir); the old one was left alone")
            report.conflict = MigrationRules.conflictNote(reason: reason)
        case .moveLink, .move:
            do {
                // For a link this renames the link itself (its target is not touched).
                try rename(paths.legacySupportDir, paths.supportDir)
                report.movedSupportFolder = true
                linkOldName(into: &report)
            } catch {
                if plan == .move {
                    copyInstead(defaults: defaults, renameError: error, into: &report)
                } else {
                    report.settled = false
                    report.problems.append("could not move the link \(paths.legacySupportDir): \(error.localizedDescription)")
                    report.conflict = MigrationRules.conflictNote(reason: error.localizedDescription)
                }
            }
        }
    }

    /// Old script paths in settings files, the old shell block, lines the user added by hand and unknown
    /// scripts keep resolving through this link, which Keel never removes.
    private func linkOldName(into report: inout StorageMigrationReport) {
        do {
            try fm.createSymbolicLink(atPath: paths.legacySupportDir,
                                      withDestinationPath: MigrationRules.compatLinkTarget)
            report.linkedLegacyFolder = true
        } catch {
            report.problems.append("could not link the old folder name: \(error.localizedDescription)")
        }
    }

    /// The rename failed (another volume, a permission, a lock): copy the folder next to the target under a
    /// temporary name, and rename that into place, so Keel never sees a half-copied folder.
    private func copyInstead(defaults: UserDefaults, renameError: Error, into report: inout StorageMigrationReport) {
        report.problems.append("could not move \(paths.legacySupportDir): \(renameError.localizedDescription); copying instead")
        let partial = paths.supportDir + ".partial-\(getpid())"
        do {
            try copy(paths.legacySupportDir, partial)
            try fm.moveItem(atPath: partial, toPath: paths.supportDir)
            defaults.set(true, forKey: MigrationRules.folderCopiedKey)
            report.copiedSupportFolder = true
            report.info = MigrationRules.copiedNote
        } catch {
            // Remove only the partial copy Keel itself made.
            if kind(of: partial) != .missing { try? fm.removeItem(atPath: partial) }
            report.settled = false
            report.problems.append("could not copy \(paths.legacySupportDir): \(error.localizedDescription)")
            report.conflict = MigrationRules.conflictNote(reason: error.localizedDescription)
        }
    }

    private func renameLockfile(into report: inout StorageMigrationReport) {
        guard kind(of: paths.legacyLockfileFile) == .file, kind(of: paths.lockfileFile) == .missing else { return }
        do {
            try fm.moveItem(atPath: paths.legacyLockfileFile, toPath: paths.lockfileFile)
            report.renamedLockfile = true
        } catch {
            report.problems.append("could not rename the Library baseline: \(error.localizedDescription)")
        }
    }

    private func copyDefaults(from legacy: [String: Any]?, to defaults: UserDefaults,
                              into report: inout StorageMigrationReport) {
        // Once only: a key the user (or Keel) later removes is never copied back.
        guard !defaults.bool(forKey: MigrationRules.defaultsDoneKey) else { return }
        var existing = Set<String>()
        for key in MigrationRules.defaultsKeys where defaults.object(forKey: key) != nil { existing.insert(key) }
        let keys = MigrationRules.defaultsToCopy(legacyDomain: legacy, existingKeys: existing)
        if let domain = legacy {
            for key in keys { defaults.set(domain[key], forKey: key) }
        }
        report.copiedKeys = keys
        defaults.set(true, forKey: MigrationRules.defaultsDoneKey)
    }

    // MARK: - The notice

    /// True once, after a migration changed something: the caller shows the notice and the flag is kept.
    public static func takeNotice(defaults: UserDefaults = .standard) -> Bool {
        let due = MigrationRules.noticeDue(pending: defaults.bool(forKey: MigrationRules.noticePendingKey),
                                           shown: defaults.bool(forKey: MigrationRules.noticeShownKey))
        if due { defaults.set(true, forKey: MigrationRules.noticeShownKey) }
        return due
    }

    /// Asks for the notice (a rewrite in step 4 counts, even when step 1 had nothing to do).
    public static func markNoticePending(defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: MigrationRules.noticePendingKey)
    }

    /// A Codex hooks.json now runs the renamed guard: Codex must be told to trust it again.
    public static func markCodexRetrustPending(defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: MigrationRules.codexRetrustPendingKey)
    }

    /// True once after `markCodexRetrustPending` (the flag is cleared when taken).
    public static func takeCodexRetrustNotice(defaults: UserDefaults = .standard) -> Bool {
        guard defaults.bool(forKey: MigrationRules.codexRetrustPendingKey) else { return false }
        defaults.removeObject(forKey: MigrationRules.codexRetrustPendingKey)
        return true
    }

    // MARK: - Step 2: settings files, old scripts

    /// Rewrites the old entries in the given Claude Code profiles and Codex homes, then deals with the old
    /// scripts. Idempotent: with nothing old left it only looks at three file names. Does nothing (and says
    /// so in the report) while the folder is not settled. Call it on the work queue (small files).
    /// - tidyScripts: false when the lists may be partial (a re-check of a few newly seen profiles): the old
    ///   scripts are only dealt with when the whole list was looked at, because "nothing points at it"
    ///   cannot be proved from part of it.
    @discardableResult
    public func migrateIntegrations(claudeDirs: [String], codexHomes: [String],
                                    claude: ClaudeIntegration, codexHooks: CodexHooksFile,
                                    now: Date = Date(), tidyScripts: Bool = true,
                                    defaults: UserDefaults = .standard) -> IntegrationMigrationReport {
        var report = IntegrationMigrationReport()
        guard storageIsSettled(defaults: defaults) else {
            report.skipped = true
            return report
        }
        var stillReferenced = false

        var seenClaude = Set<String>()
        for dir in claudeDirs where seenClaude.insert(dir).inserted {
            do {
                if try claude.migrateLegacy(profileDir: dir) { report.rewrittenFiles.append(dir + "/settings.json") }
            } catch {
                report.failures.append("\(dir)/settings.json: \(error.localizedDescription)")
            }
            if claude.usesLegacyScripts(profileDir: dir) { stillReferenced = true }
        }
        var seenCodex = Set<String>()
        for home in codexHomes where seenCodex.insert(home).inserted {
            do {
                if try codexHooks.migrateLegacy(codexHome: home) { report.rewrittenFiles.append(home + "/hooks.json") }
            } catch {
                report.failures.append("\(home)/hooks.json: \(error.localizedDescription)")
            }
            if codexHooks.usesLegacyScripts(codexHome: home) { stillReferenced = true }
        }
        if !report.failures.isEmpty { stillReferenced = true }

        if tidyScripts { handleOldScripts(stillReferenced: stillReferenced, now: now, into: &report) }
        for failure in report.failures {
            Self.log.error("migration from Tend could not rewrite \(failure, privacy: .private)")
        }
        return report
    }

    /// True while an old script (or a forwarder in its place) is still in the bin folder.
    public func oldScriptsRemain() -> Bool {
        MigrationRules.legacyScriptNames.contains { kind(of: paths.binDir + "/" + $0) != .missing }
    }

    private func handleOldScripts(stillReferenced: Bool, now: Date, into report: inout IntegrationMigrationReport) {
        for legacy in MigrationRules.legacyScriptNames {
            let path = paths.binDir + "/" + legacy
            guard kind(of: path) == .file, let current = KeelScripts.currentName(forLegacy: legacy) else { continue }
            let text = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
            let modified = (try? fm.attributesOfItem(atPath: path))?[.modificationDate] as? Date
            let action = MigrationRules.action(forScript: text, modified: modified, stillReferenced: stillReferenced, now: now)
            switch action {
            case .leave:
                break
            case .delete:
                // Only a forwarder can get here (MigrationRules.action), never a real old script.
                if (try? fm.removeItem(atPath: path)) != nil { report.removedScripts += 1 }
            case .makeShim:
                // The forwarder runs the new script, so it has to be there. Install it if it is not (a
                // profile Keel never looked at may still run the old script); if that fails the real old
                // script stays exactly as it is.
                let currentPath = paths.binDir + "/" + current
                if kind(of: currentPath) != .file {
                    guard let body = KeelScripts.body(forName: current),
                          write(body, to: currentPath) else {
                        Self.log.error("could not install \(current, privacy: .public); left \(legacy, privacy: .public) as it is")
                        continue
                    }
                }
                if write(MigrationRules.shimContent(forNewName: current), to: path) {
                    report.forwardingScripts += 1
                } else {
                    Self.log.error("could not replace \(legacy, privacy: .public) with a forwarder")
                }
            }
        }
    }

    /// Atomic write of a script, then mode 0755. False on any failure.
    private func write(_ text: String, to path: String) -> Bool {
        do {
            try text.write(toFile: path, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
            return true
        } catch {
            return false
        }
    }
}
