// LegacyMigrationTests.swift
// The file side of the Tend -> Keel migration, run against a throw-away home folder and a throw-away
// UserDefaults suite. Nothing here touches your real files or preferences.
import XCTest
@testable import KeelCore

final class LegacyMigrationTests: XCTestCase {
    private let fm = FileManager.default
    private var home = ""
    private var suiteName = ""
    private var defaults = UserDefaults.standard
    private var paths: Paths { Paths(home: home) }

    override func setUp() {
        super.setUp()
        home = NSTemporaryDirectory() + "keel-migration-" + UUID().uuidString
        try? fm.createDirectory(atPath: home + "/Library/Application Support", withIntermediateDirectories: true)
        suiteName = "keel-migration-test-" + UUID().uuidString
        defaults = UserDefaults(suiteName: suiteName) ?? UserDefaults.standard
    }

    override func tearDown() {
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
        try? fm.removeItem(atPath: home)
        super.tearDown()
    }

    // MARK: - Helpers

    private func write(_ text: String, to path: String) {
        try? fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        fm.createFile(atPath: path, contents: Data(text.utf8))
    }

    private func read(_ path: String) -> String? {
        fm.contents(atPath: path).map { String(decoding: $0, as: UTF8.self) }
    }

    private func isSymlink(_ path: String) -> Bool {
        (try? fm.destinationOfSymbolicLink(atPath: path)) != nil
    }

    private func json(_ path: String) -> [String: Any] {
        guard let data = fm.contents(atPath: path),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return object
    }

    private func makeMigration() -> LegacyMigration { LegacyMigration(paths: paths) }

    private func makeInstaller() -> ShellHookInstaller {
        ShellHookInstaller(paths: paths, environment: [:], systemZshenv: "")
    }

    private func migrateIntegrations(claudeDirs: [String] = [], codexHomes: [String] = [],
                                     now: Date = Date(), tidyScripts: Bool = true) -> IntegrationMigrationReport {
        makeMigration().migrateIntegrations(claudeDirs: claudeDirs, codexHomes: codexHomes,
                                            claude: ClaudeIntegration(paths: paths),
                                            codexHooks: CodexHooksFile(paths: paths),
                                            now: now, tidyScripts: tidyScripts, defaults: defaults)
    }

    /// A Tend install: the old support folder with a config and the three old scripts.
    private func makeOldInstall() {
        let old = paths.legacySupportDir
        write("{\"staleDays\": 21}", to: old + "/config.json")
        write("#!/bin/sh\n# old statusline\n", to: old + "/bin/tend-statusline.sh")
        write("#!/bin/sh\n# old hook\n", to: old + "/bin/tend-hook.sh")
        write("#!/bin/sh\n# old guard\n", to: old + "/bin/tend-guard.sh")
        write("{}", to: old + "/library/tend-lock.json")
    }

    private func oldSettings(oldBin: String) -> String {
        """
        {
          "statusLine": {"type": "command", "command": "\\"\(oldBin)/tend-statusline.sh\\""},
          "theme": "dark",
          "hooks": {
            "Stop": [
              {"hooks": [{"type": "command", "command": "\\"\(oldBin)/tend-hook.sh\\" Stop"},
                         {"type": "command", "command": "/usr/local/bin/mine.sh"}]}
            ],
            "PreToolUse": [
              {"matcher": "*", "hooks": [{"type": "command", "command": "\\"\(oldBin)/tend-guard.sh\\" claude PreToolUse", "timeout": 5}]}
            ]
          }
        }
        """
    }

    // MARK: - Storage

    func testTheSupportFolderMovesAndALinkTakesItsPlace() {
        makeOldInstall()
        let report = makeMigration().migrateStorage(defaults: defaults, legacyDomain: nil)
        XCTAssertTrue(report.movedSupportFolder)
        XCTAssertTrue(report.linkedLegacyFolder)
        XCTAssertEqual(read(paths.supportDir + "/config.json"), "{\"staleDays\": 21}")
        XCTAssertTrue(isSymlink(paths.legacySupportDir))
        XCTAssertEqual(read(paths.legacySupportDir + "/config.json"), "{\"staleDays\": 21}", "the old path still resolves")
    }

    func testTheLibraryBaselineIsRenamed() {
        makeOldInstall()
        let report = makeMigration().migrateStorage(defaults: defaults, legacyDomain: nil)
        XCTAssertTrue(report.renamedLockfile)
        XCTAssertTrue(fm.fileExists(atPath: paths.lockfileFile))
        XCTAssertFalse(fm.fileExists(atPath: paths.legacyLockfileFile))
    }

    func testASecondRunChangesNothing() {
        makeOldInstall()
        _ = makeMigration().migrateStorage(defaults: defaults, legacyDomain: nil)
        let again = makeMigration().migrateStorage(defaults: defaults, legacyDomain: nil)
        XCTAssertFalse(again.movedSupportFolder)
        XCTAssertFalse(again.renamedLockfile)
        XCTAssertEqual(again.copiedKeys, [])
        XCTAssertFalse(again.changedAnything)
        XCTAssertEqual(read(paths.supportDir + "/config.json"), "{\"staleDays\": 21}")
    }

    func testBothFoldersAreKeptAsTheyAreAndNothingElseHappens() {
        makeOldInstall()
        write("{\"staleDays\": 7}", to: paths.supportDir + "/config.json")
        let profile = home + "/.claude"
        write(oldSettings(oldBin: paths.legacySupportDir + "/bin"), to: profile + "/settings.json")
        let before = read(profile + "/settings.json")

        let report = makeMigration().migrateStorage(defaults: defaults, legacyDomain: [UpdateStore.notifiedKey: "0.9.0"])

        XCTAssertEqual(report.plan, .keepBoth)
        XCTAssertFalse(report.settled)
        XCTAssertFalse(report.movedSupportFolder)
        XCTAssertNotNil(report.conflict)
        XCTAssertEqual(read(paths.supportDir + "/config.json"), "{\"staleDays\": 7}", "the new folder is never overwritten")
        XCTAssertEqual(read(paths.legacySupportDir + "/config.json"), "{\"staleDays\": 21}", "the old one is left alone")
        XCTAssertFalse(isSymlink(paths.legacySupportDir))
        XCTAssertEqual(report.copiedKeys, [UpdateStore.notifiedKey], "the saved values still come over")
        XCTAssertFalse(LegacyMigration.takeNotice(defaults: defaults), "no notice for a migration that did not finish")

        let integrations = migrateIntegrations(claudeDirs: [profile])
        XCTAssertTrue(integrations.skipped)
        XCTAssertEqual(integrations.rewrittenFiles, [])
        XCTAssertEqual(read(profile + "/settings.json"), before, "settings files are not rewritten while the folder is unsettled")
        XCTAssertEqual(integrations.forwardingScripts, 0)
    }

    func testAConflictThatIsFixedByTheUserIsRepairedOnTheNextLaunch() {
        makeOldInstall()
        write("{\"staleDays\": 7}", to: paths.supportDir + "/config.json")
        XCTAssertFalse(makeMigration().migrateStorage(defaults: defaults, legacyDomain: nil).settled)
        try? fm.removeItem(atPath: paths.supportDir)      // what the note tells the person to do

        let again = makeMigration().migrateStorage(defaults: defaults, legacyDomain: nil)

        XCTAssertEqual(again.plan, .move)
        XCTAssertTrue(again.settled)
        XCTAssertTrue(again.movedSupportFolder)
        XCTAssertEqual(read(paths.supportDir + "/config.json"), "{\"staleDays\": 21}")
        XCTAssertTrue(LegacyMigration.takeNotice(defaults: defaults))
    }

    func testAUsersOwnLinkWithNoKeelFolderIsRenamedAndTheCompatLinkPointsAtIt() {
        let elsewhere = home + "/Dropbox/Tend"
        write("{\"staleDays\": 33}", to: elsewhere + "/config.json")
        try? fm.createSymbolicLink(atPath: paths.legacySupportDir, withDestinationPath: elsewhere)

        let report = makeMigration().migrateStorage(defaults: defaults, legacyDomain: nil)

        XCTAssertEqual(report.plan, .moveLink)
        XCTAssertTrue(report.settled)
        XCTAssertTrue(report.movedSupportFolder)
        XCTAssertEqual(read(paths.supportDir + "/config.json"), "{\"staleDays\": 33}", "Keel reads the same files through the moved link")
        XCTAssertEqual(try? fm.destinationOfSymbolicLink(atPath: paths.supportDir), elsewhere, "the user's link itself moved")
        XCTAssertEqual(try? fm.destinationOfSymbolicLink(atPath: paths.legacySupportDir), "Keel")
        XCTAssertTrue(makeMigration().storageIsSettled(defaults: defaults))
        XCTAssertEqual(makeMigration().migrateStorage(defaults: defaults, legacyDomain: nil).plan, .alreadyLinked)
    }

    func testAUsersOwnLinkNextToARealKeelFolderIsKeptBoth() {
        let elsewhere = home + "/Dropbox/Tend"
        write("{}", to: elsewhere + "/config.json")
        try? fm.createSymbolicLink(atPath: paths.legacySupportDir, withDestinationPath: elsewhere)
        write("{}", to: paths.supportDir + "/config.json")
        let report = makeMigration().migrateStorage(defaults: defaults, legacyDomain: nil)
        XCTAssertEqual(report.plan, .keepBoth)
        XCTAssertFalse(report.settled)
        XCTAssertEqual(try? fm.destinationOfSymbolicLink(atPath: paths.legacySupportDir), elsewhere)
    }

    func testADanglingLinkIsLeftAloneAndUnsettled() {
        try? fm.createSymbolicLink(atPath: paths.legacySupportDir, withDestinationPath: home + "/gone")
        let report = makeMigration().migrateStorage(defaults: defaults, legacyDomain: nil)
        XCTAssertEqual(report.plan, .legacyUnavailable)
        XCTAssertFalse(report.settled)
        XCTAssertNotNil(report.conflict)
        XCTAssertTrue(isSymlink(paths.legacySupportDir))
    }

    func testWhenTheRenameFailsTheFolderIsCopiedAndTheNextRunIsQuiet() {
        makeOldInstall()
        struct Refused: Error {}
        let migration = LegacyMigration(paths: paths, rename: { _, _ in throw Refused() })

        let report = migration.migrateStorage(defaults: defaults, legacyDomain: nil)

        XCTAssertTrue(report.settled)
        XCTAssertTrue(report.copiedSupportFolder)
        XCTAssertFalse(report.movedSupportFolder)
        XCTAssertEqual(read(paths.supportDir + "/config.json"), "{\"staleDays\": 21}")
        XCTAssertEqual(read(paths.legacySupportDir + "/config.json"), "{\"staleDays\": 21}", "the old folder is left behind")
        XCTAssertFalse(isSymlink(paths.legacySupportDir))
        XCTAssertTrue(defaults.bool(forKey: MigrationRules.folderCopiedKey))
        XCTAssertFalse((try? fm.contentsOfDirectory(atPath: paths.supportDir + "/..").contains { $0.contains(".partial-") }) ?? true,
                       "no half-copied folder is left")
        XCTAssertTrue(LegacyMigration.takeNotice(defaults: defaults))
        XCTAssertNotNil(report.info)

        let second = makeMigration().migrateStorage(defaults: defaults, legacyDomain: nil)
        XCTAssertEqual(second.plan, .copiedEarlier)
        XCTAssertTrue(second.settled)
        XCTAssertFalse(second.copiedSupportFolder)
        XCTAssertFalse(second.changedAnything)
        XCTAssertNotNil(second.info, "a quiet note that the old folder can go to the Trash")
    }

    func testWhenBothTheRenameAndTheCopyFailNothingIsLeftBehindAndItIsUnsettled() {
        makeOldInstall()
        struct Refused: Error {}
        let migration = LegacyMigration(paths: paths, rename: { _, _ in throw Refused() },
                                        copy: { from, to in
                                            // Fail halfway, after a partial folder exists.
                                            try FileManager.default.createDirectory(atPath: to, withIntermediateDirectories: true)
                                            throw Refused()
                                        })

        let report = migration.migrateStorage(defaults: defaults, legacyDomain: nil)

        XCTAssertFalse(report.settled)
        XCTAssertNotNil(report.conflict)
        XCTAssertFalse(fm.fileExists(atPath: paths.supportDir), "no Keel folder was made")
        let siblings = (try? fm.contentsOfDirectory(atPath: home + "/Library/Application Support")) ?? []
        XCTAssertEqual(siblings, ["Tend"], "the partial copy was removed and the old folder is untouched")
        XCTAssertFalse(defaults.bool(forKey: MigrationRules.folderCopiedKey))
        XCTAssertFalse(LegacyMigration.takeNotice(defaults: defaults))
    }

    func testANewInstallDoesNothingAndAnnouncesNothing() {
        let report = makeMigration().migrateStorage(defaults: defaults, legacyDomain: nil)
        XCTAssertFalse(report.movedSupportFolder)
        XCTAssertFalse(report.changedAnything)
        XCTAssertFalse(fm.fileExists(atPath: paths.legacySupportDir))
        XCTAssertFalse(LegacyMigration.takeNotice(defaults: defaults))
    }

    // MARK: - UserDefaults

    func testKnownKeysAreCopiedOnceAndAnExistingKeyWins() {
        defaults.set(5.0, forKey: UpdateStore.lastCheckKey)
        let legacy: [String: Any] = [UpdateStore.lastCheckKey: 99.0,
                                     UpdateStore.notifiedKey: "0.9.0",
                                     "somethingElse": "x"]
        let report = makeMigration().migrateStorage(defaults: defaults, legacyDomain: legacy)
        XCTAssertEqual(report.copiedKeys, [UpdateStore.notifiedKey])
        XCTAssertEqual(defaults.string(forKey: UpdateStore.notifiedKey), "0.9.0")
        XCTAssertEqual(defaults.double(forKey: UpdateStore.lastCheckKey), 5.0)
        XCTAssertNil(defaults.object(forKey: "somethingElse"))
    }

    func testAKeyRemovedLaterIsNotCopiedBack() {
        let legacy: [String: Any] = [UpdateStore.notifiedKey: "0.9.0"]
        _ = makeMigration().migrateStorage(defaults: defaults, legacyDomain: legacy)
        defaults.removeObject(forKey: UpdateStore.notifiedKey)
        let again = makeMigration().migrateStorage(defaults: defaults, legacyDomain: legacy)
        XCTAssertEqual(again.copiedKeys, [])
        XCTAssertNil(defaults.object(forKey: UpdateStore.notifiedKey))
    }

    // MARK: - The notice

    func testTheNoticeComesOnceAfterAMigration() {
        makeOldInstall()
        _ = makeMigration().migrateStorage(defaults: defaults, legacyDomain: nil)
        XCTAssertTrue(LegacyMigration.takeNotice(defaults: defaults))
        XCTAssertFalse(LegacyMigration.takeNotice(defaults: defaults), "only once")
    }

    func testTheCodexLineIsTakenOnceAndIsIndependentOfTheMainNotice() {
        XCTAssertFalse(LegacyMigration.takeCodexRetrustNotice(defaults: defaults))
        LegacyMigration.markCodexRetrustPending(defaults: defaults)
        XCTAssertTrue(LegacyMigration.takeCodexRetrustNotice(defaults: defaults))
        XCTAssertFalse(LegacyMigration.takeCodexRetrustNotice(defaults: defaults), "once")
        XCTAssertFalse(LegacyMigration.takeNotice(defaults: defaults), "the main notice was never asked for")
    }

    func testARewriteAlsoAsksForTheNotice() {
        LegacyMigration.markNoticePending(defaults: defaults)
        XCTAssertTrue(LegacyMigration.takeNotice(defaults: defaults))
    }

    // MARK: - settings.json and hooks.json

    func testClaudeSettingsAreRewrittenWithoutANewBackupAndKeepTheUsersOwnEntries() {
        makeOldInstall()
        _ = makeMigration().migrateStorage(defaults: defaults, legacyDomain: nil)
        let profile = home + "/.claude"
        let settingsPath = profile + "/settings.json"
        write(oldSettings(oldBin: paths.legacySupportDir + "/bin"), to: settingsPath)

        let report = migrateIntegrations(claudeDirs: [profile])

        XCTAssertEqual(report.rewrittenFiles, [settingsPath])
        let text = read(settingsPath) ?? ""
        XCTAssertFalse(text.contains("tend-"), "no old script is named any more")
        XCTAssertTrue(text.contains(paths.binDir + "/keel-hook.sh"))
        XCTAssertTrue(text.contains(paths.binDir + "/keel-statusline.sh"))
        XCTAssertTrue(text.contains(paths.binDir + "/keel-guard.sh"))
        XCTAssertTrue(text.contains("/usr/local/bin/mine.sh"), "a foreign hook is kept")
        XCTAssertEqual(json(settingsPath)["theme"] as? String, "dark")
        XCTAssertFalse(BackupFiles.exists(forFile: settingsPath), "migration never makes a backup")
        XCTAssertTrue(fm.fileExists(atPath: paths.binDir + "/keel-hook.sh"), "the new scripts are installed")
    }

    func testRunningTheRewriteTwiceWritesNothingTheSecondTime() {
        makeOldInstall()
        _ = makeMigration().migrateStorage(defaults: defaults, legacyDomain: nil)
        let profile = home + "/.claude"
        write(oldSettings(oldBin: paths.legacySupportDir + "/bin"), to: profile + "/settings.json")
        _ = migrateIntegrations(claudeDirs: [profile])
        let second = migrateIntegrations(claudeDirs: [profile, profile])
        XCTAssertEqual(second.rewrittenFiles, [])
        XCTAssertEqual(second.failures, [])
    }

    func testAFileThatIsNotJSONIsLeftAloneAndKeepsTheOldScripts() {
        makeOldInstall()
        _ = makeMigration().migrateStorage(defaults: defaults, legacyDomain: nil)
        let profile = home + "/.claude"
        let broken = "{ not json: " + paths.legacySupportDir + "/bin/tend-hook.sh"
        write(broken, to: profile + "/settings.json")

        let report = migrateIntegrations(claudeDirs: [profile])

        XCTAssertEqual(read(profile + "/settings.json"), broken)
        XCTAssertEqual(report.failures.count, 1)
        XCTAssertEqual(report.forwardingScripts, 0, "the old scripts stay as they are while a file may still use them")
        XCTAssertEqual(read(paths.binDir + "/tend-hook.sh"), "#!/bin/sh\n# old hook\n")
        XCTAssertTrue(isSymlink(paths.legacySupportDir), "the link stays too")
    }

    func testCodexHooksAreRewritten() {
        makeOldInstall()
        _ = makeMigration().migrateStorage(defaults: defaults, legacyDomain: nil)
        let codex = home + "/.codex"
        let hooks = """
        {"hooks": {"PreToolUse": [{"hooks": [{"type": "command", "statusMessage": "Tend",
          "command": "\\"\(paths.legacySupportDir)/bin/tend-guard.sh\\" codex PreToolUse"}]}]}}
        """
        write(hooks, to: codex + "/hooks.json")

        let report = migrateIntegrations(codexHomes: [codex])

        XCTAssertEqual(report.rewrittenFiles, [codex + "/hooks.json"])
        let text = read(codex + "/hooks.json") ?? ""
        XCTAssertTrue(text.contains(paths.binDir + "/keel-guard.sh"))
        XCTAssertTrue(text.contains("codex PreToolUse"))
        XCTAssertFalse(text.contains("tend-guard"))
        XCTAssertFalse(text.contains("\"Tend\""), "the status message says Keel now")
        XCTAssertFalse(BackupFiles.exists(forFile: codex + "/hooks.json"))
    }

    // MARK: - The old scripts and the link

    func testOldScriptsBecomeForwarders() {
        makeOldInstall()
        _ = makeMigration().migrateStorage(defaults: defaults, legacyDomain: nil)
        let profile = home + "/.claude"
        write(oldSettings(oldBin: paths.legacySupportDir + "/bin"), to: profile + "/settings.json")

        let report = migrateIntegrations(claudeDirs: [profile])

        XCTAssertEqual(report.forwardingScripts, 3)
        let shim = read(paths.binDir + "/tend-hook.sh") ?? ""
        XCTAssertTrue(MigrationRules.isShim(shim))
        XCTAssertTrue(shim.contains("keel-hook.sh"))
        let mode = ((try? fm.attributesOfItem(atPath: paths.binDir + "/tend-hook.sh"))?[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(mode, 0o755)
        XCTAssertTrue(isSymlink(paths.legacySupportDir), "the shims are reachable through the old path")
    }

    func testAForwarderThatWasUsedRecentlyStaysAndOneUnusedForAWeekGoesButTheLinkAlwaysStays() {
        makeOldInstall()
        _ = makeMigration().migrateStorage(defaults: defaults, legacyDomain: nil)
        let profile = home + "/.claude"
        write(oldSettings(oldBin: paths.legacySupportDir + "/bin"), to: profile + "/settings.json")
        let start = Date()
        _ = migrateIntegrations(claudeDirs: [profile], now: start)

        // Two days later one forwarder was just used (touched): it stays; the others are two days old.
        let touched = paths.binDir + "/tend-hook.sh"
        try? fm.setAttributes([.modificationDate: start.addingTimeInterval(8 * 24 * 3600 - 60)], ofItemAtPath: touched)
        let later = start.addingTimeInterval(8 * 24 * 3600)
        let report = migrateIntegrations(claudeDirs: [profile], now: later)

        XCTAssertEqual(report.removedScripts, 2, "the two forwarders nobody used for 8 days")
        XCTAssertTrue(fm.fileExists(atPath: touched), "a forwarder used a minute ago keeps its week")
        XCTAssertFalse(fm.fileExists(atPath: paths.binDir + "/tend-statusline.sh"))
        XCTAssertTrue(isSymlink(paths.legacySupportDir), "the link is never removed")
        XCTAssertTrue(fm.fileExists(atPath: paths.supportDir + "/config.json"), "the real folder is untouched")

        let final = migrateIntegrations(claudeDirs: [profile], now: later.addingTimeInterval(8 * 24 * 3600))
        XCTAssertEqual(final.removedScripts, 1)
        XCTAssertTrue(isSymlink(paths.legacySupportDir))
    }

    func testARealOldScriptIsNeverDeletedEvenWhenTheNewOneIsMissing() {
        makeOldInstall()
        _ = makeMigration().migrateStorage(defaults: defaults, legacyDomain: nil)
        // No settings file anywhere refers to the old scripts, and keel-*.sh was never written.
        XCTAssertFalse(fm.fileExists(atPath: paths.binDir + "/keel-hook.sh"))

        let report = migrateIntegrations()

        XCTAssertEqual(report.removedScripts, 0)
        XCTAssertEqual(report.forwardingScripts, 3)
        XCTAssertTrue(fm.fileExists(atPath: paths.binDir + "/keel-hook.sh"), "the script the forwarder runs was installed first")
        XCTAssertEqual(read(paths.binDir + "/keel-hook.sh"), KeelScripts.hook)
        XCTAssertEqual(read(paths.binDir + "/keel-guard.sh"), KeelScripts.guardScript)
        XCTAssertTrue(MigrationRules.isShim(read(paths.binDir + "/tend-hook.sh") ?? ""))
    }

    func testAPartialListLeavesTheOldScriptsAlone() {
        makeOldInstall()
        _ = makeMigration().migrateStorage(defaults: defaults, legacyDomain: nil)
        let report = migrateIntegrations(tidyScripts: false)
        XCTAssertEqual(report.forwardingScripts, 0)
        XCTAssertEqual(read(paths.binDir + "/tend-hook.sh"), "#!/bin/sh\n# old hook\n")
    }

    func testTheLinkStaysWhileAnOldShellBlockExists() {
        makeOldInstall()
        _ = makeMigration().migrateStorage(defaults: defaults, legacyDomain: nil)
        write("export A=1\n" + ShellHookRules.legacyBlockText(), to: home + "/.zshrc")
        let start = Date()
        _ = migrateIntegrations(now: start)
        _ = migrateIntegrations(now: start.addingTimeInterval(30 * 24 * 3600))
        XCTAssertTrue(isSymlink(paths.legacySupportDir))
        XCTAssertTrue((read(home + "/.zshrc") ?? "").contains(ShellHookRules.legacyBeginMarker), "never edited at launch")
    }

    func testALinkTheUserMadeIsNeverRemovedEither() {
        try? fm.createDirectory(atPath: home + "/elsewhere", withIntermediateDirectories: true)
        try? fm.createSymbolicLink(atPath: paths.legacySupportDir, withDestinationPath: home + "/elsewhere")
        _ = migrateIntegrations()
        XCTAssertTrue(isSymlink(paths.legacySupportDir))
    }

    // MARK: - Shell files

    func testConnectUpgradesAnOldBlockInPlaceWithoutANewBackup() throws {
        let original = "export A=1\n" + ShellHookRules.legacyBlockText() + "alias b=c\n"
        write(original, to: home + "/.zshrc")
        let installer = makeInstaller()
        XCTAssertTrue(installer.usesOldNames())
        XCTAssertEqual(installer.state(), .connected)

        let changed = try installer.connect(shell: .zsh)

        XCTAssertTrue(changed.contains(home + "/.zshrc"))
        let text = read(home + "/.zshrc") ?? ""
        XCTAssertTrue(text.contains(ShellHookRules.beginMarker))
        XCTAssertFalse(text.contains(ShellHookRules.legacyBeginMarker))
        XCTAssertTrue(text.hasPrefix("export A=1\n"))
        XCTAssertTrue(text.hasSuffix("alias b=c\n"))
        XCTAssertFalse(BackupFiles.exists(forFile: home + "/.zshrc"), "no new backup for a block that was already there")
        XCTAssertFalse(installer.usesOldNames())
    }

    func testDisconnectRemovesAnOldBlock() throws {
        write("export A=1\n" + ShellHookRules.legacyBlockText(), to: home + "/.zshrc")
        let changed = try makeInstaller().disconnect()
        XCTAssertTrue(changed.contains(home + "/.zshrc"))
        XCTAssertEqual(read(home + "/.zshrc"), "export A=1\n")
    }

    func testAnOldFishFileCountsAsConnectedAndIsReplacedOnConnect() throws {
        let old = ShellHookRules.legacyFishFile(home: home)
        write(ShellHookRules.legacyFishFileMarker + " Delete this file to disconnect.\nsource x\n", to: old)
        let installer = makeInstaller()
        XCTAssertEqual(installer.state(), .connected)
        XCTAssertTrue(installer.usesOldNames())

        _ = try installer.connect(shell: .fish)

        XCTAssertFalse(fm.fileExists(atPath: old), "the old file would source the account file twice")
        XCTAssertTrue(fm.fileExists(atPath: ShellHookRules.fishFile(home: home)))
        XCTAssertFalse(installer.usesOldNames())
    }
}
