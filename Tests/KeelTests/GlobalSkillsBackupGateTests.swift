// GlobalSkillsBackupGateTests.swift
// The app's `GlobalSkillsService.refresh(snapshot:input:)` (Library/AppModel+GlobalSkills.swift): before "Keep every
// account up to date" links skills into Claude folders on its own, the snapshot backup runs; when it fails, that
// refresh links nothing. A real temporary home (resolved with realpath: /var is a link to /private/var on a Mac).
import XCTest
@testable import Keel
@testable import KeelCore

final class GlobalSkillsBackupGateTests: XCTestCase {
    private var home = ""
    private var service: GlobalSkillsService!
    private let fm = FileManager.default

    override func setUpWithError() throws {
        let raw = NSTemporaryDirectory() + "keel-skills-gate-" + UUID().uuidString
        try fm.createDirectory(atPath: raw, withIntermediateDirectories: true, attributes: nil)
        var resolved = raw
        if let real = realpath(raw, nil) {
            resolved = String(cString: real)
            free(real)
        }
        home = resolved
        service = GlobalSkillsService(paths: Paths(home: home))
        for name in [".claude", ".claude-work"] {
            try fm.createDirectory(atPath: home + "/" + name, withIntermediateDirectories: true, attributes: nil)
        }
    }

    override func tearDownWithError() throws {
        GlobalSkillsService.backupBeforeAutomaticLinks = nil
        if !home.isEmpty { try? fm.removeItem(atPath: home) }
    }

    private var accounts: [SkillAccountRef] {
        [SkillAccountRef(label: "Default", claudeDir: home + "/.claude"),
         SkillAccountRef(label: "Work", claudeDir: home + "/.claude-work")]
    }

    private var input: GlobalSkillsInput {
        GlobalSkillsInput(accounts: accounts, worktrees: [], codexLabels: [:], codexHomes: [])
    }

    /// A project skill "pdf", made global and linked into the Default account only.
    private func makeGlobalPdfInDefaultOnly() throws -> LibrarySnapshot {
        let folder = home + "/code/a/.claude/skills/pdf"
        try fm.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: nil)
        try "---\nname: pdf\ndescription: About pdf\n---\nBody".write(toFile: folder + "/SKILL.md", atomically: true,
                                                                       encoding: .utf8)
        let hash = LibraryHasher().hash(walk: LibraryFileWalker.walk(root: folder)).hash
        let item = LibraryItem(kind: .skill, agent: .claude, profile: "Projects", name: "pdf",
                               source: "project:" + LibraryPathRules.tildify(home + "/code/a", home: home),
                               path: LibraryPathRules.tildify(folder, home: home), hash: hash, profileKey: "projects")
        let snap = LibrarySnapshot(items: [item], findings: [], instructions: [], suggestions: [], notes: [],
                                   scannedAt: Date())
        let only = [accounts[0]]
        let state = service.refresh(snapshot: snap, accounts: only, worktrees: [], codexLabels: [:], codexHomes: [])
        let ledger = service.loadLedger()
        let plan = service.plan(intent: .makeGlobal(names: ["pdf"], allowBlocked: []), inventory: state.inventory,
                                ledger: ledger, accounts: only, worktrees: [], codexHomes: [])
        _ = service.run(plan: plan, ledger: ledger)
        return snap
    }

    func testNoBackupIsAskedForWhileThereIsNothingToLink() {
        var asked = 0
        GlobalSkillsService.backupBeforeAutomaticLinks = { _ in asked += 1 }
        let empty = LibrarySnapshot(items: [], findings: [], instructions: [], suggestions: [], notes: [],
                                    scannedAt: Date())
        _ = service.refresh(snapshot: empty, input: input)
        XCTAssertEqual(asked, 0)
    }

    func testAutomaticLinksWaitForTheBackupAndStopWhenItFails() throws {
        let snap = try makeGlobalPdfInDefaultOnly()
        let workLink = home + "/.claude-work/skills/pdf"
        XCTAssertEqual(service.state(of: workLink), SkillPathState.missing)

        // The backup fails: nothing is linked on its own, and the accounts are still counted.
        var asked: [[String]] = []
        GlobalSkillsService.backupBeforeAutomaticLinks = { dirs in
            asked.append(dirs)
            throw BackupError.failed("the disk is full")
        }
        let failed = service.refresh(snapshot: snap, input: input)
        XCTAssertEqual(asked, [[home + "/.claude", home + "/.claude-work"]])
        XCTAssertNil(failed.autoSync)
        XCTAssertEqual(failed.accountCount, 2)
        XCTAssertEqual(service.state(of: workLink), SkillPathState.missing)

        // The backup works: the account that lacks the skill gets the link.
        GlobalSkillsService.backupBeforeAutomaticLinks = { dirs in asked.append(dirs) }
        let linked = service.refresh(snapshot: snap, input: input)
        XCTAssertEqual(asked.count, 2)
        XCTAssertEqual(linked.autoSync?.claudeLinks, [SkillClaudeLink(account: "Work", name: "pdf")])
        XCTAssertEqual(try? fm.destinationOfSymbolicLink(atPath: workLink), home + "/.agents/skills/pdf")
    }

    func testSkipBackupNeverAsks() throws {
        let snap = try makeGlobalPdfInDefaultOnly()
        var asked = 0
        GlobalSkillsService.backupBeforeAutomaticLinks = { _ in
            asked += 1
            throw BackupError.failed("the disk is full")
        }
        let state = service.refresh(snapshot: snap, input: input, skipBackup: true)
        XCTAssertEqual(asked, 0)
        XCTAssertEqual(state.autoSync?.claudeLinks, [SkillClaudeLink(account: "Work", name: "pdf")])
    }
}
