// GuardFileTests.swift
// Tests for the guard file names, text and timing (pure rules) and for the GuardFiles service, which
// writes them into a throw-away home folder in the temp directory. Nothing here touches your real files.
import XCTest
@testable import KeelCore

final class GuardFileRulesTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testKeyEscapesUnderscoreSlashAndSpace() {
        XCTAssertEqual(GuardFileRules.key(forFolder: "/Users/me/.claude-work"), "_sUsers_sme_s.claude-work")
        XCTAssertEqual(GuardFileRules.key(forFolder: "/Users/me/My Folder/.claude"), "_sUsers_sme_sMy_wFolder_s.claude")
        XCTAssertEqual(GuardFileRules.key(forFolder: "/Users/me/a_b/.claude"), "_sUsers_sme_sa_ub_s.claude")
    }

    func testFoldersThatUsedToShareAFileStayApart() {
        let keys = ["/Users/me/a_b/.claude", "/Users/me/a/b/.claude", "/Users/me/a b/.claude"]
            .map { GuardFileRules.key(forFolder: $0) }
        XCTAssertEqual(Set(keys).count, 3)
        // A name that already holds the escape letters is still its own.
        XCTAssertNotEqual(GuardFileRules.key(forFolder: "/x_s/y"), GuardFileRules.key(forFolder: "/x/s/y"))
        XCTAssertNotEqual(GuardFileRules.key(forFolder: "/x_u"), GuardFileRules.key(forFolder: "/x__"))
    }

    func testTrailingSlashesAreIgnored() {
        XCTAssertEqual(GuardFileRules.key(forFolder: "/Users/me/.claude/"), GuardFileRules.key(forFolder: "/Users/me/.claude"))
        XCTAssertEqual(GuardFileRules.key(forFolder: "/Users/me/.claude//"), "_sUsers_sme_s.claude")
        XCTAssertEqual(GuardFileRules.withoutTrailingSlashes("/"), "/")
    }

    func testFileNamesPerTarget() {
        XCTAssertEqual(GuardFileRules.fileName(for: .claudeProfile("/a/b c")), "claude-_sa_sb_wc")
        XCTAssertEqual(GuardFileRules.fileName(for: .codexHome("/Users/me/.codex")), "codex-_sUsers_sme_s.codex")
        XCTAssertEqual(GuardFileRules.fileName(for: .conversation(.claude, "ab12-CD_3")), "session-ab12-CD_3")
    }

    func testConversationIdIsSanitisedAndNeverEmpty() {
        XCTAssertEqual(GuardFileRules.sanitizedId("../../etc/passwd"), "etcpasswd")
        XCTAssertEqual(GuardFileRules.fileName(for: .conversation(.codex, "a b;c")), "session-abc")
        XCTAssertNil(GuardFileRules.fileName(for: .conversation(.codex, "///")))
        XCTAssertNil(GuardFileRules.fileName(for: .conversation(.claude, "")))
    }

    func testReasonIsOneSafeLine() {
        let dirty = "Keel paused \"Claude\"\nthe\tweekly \\ limit   is at 93%."
        let clean = GuardFileRules.sanitizedReason(dirty)
        XCTAssertEqual(clean, "Keel paused Claude the weekly limit is at 93%.")
        XCTAssertFalse(clean.contains("\n"))
        XCTAssertFalse(clean.contains("\""))
        XCTAssertFalse(clean.contains("\\"))
    }

    func testReasonIsCutAtTheByteLimitOnACharacterBoundary() {
        let long = String(repeating: "\u{00E9}", count: 400)      // 2 bytes each
        let cut = GuardFileRules.sanitizedReason(long)
        XCTAssertLessThanOrEqual(cut.utf8.count, GuardFileRules.maxReasonBytes)
        XCTAssertTrue(cut.allSatisfy { $0 == "\u{00E9}" })
        XCTAssertGreaterThan(cut.count, 100)
    }

    func testAnEmptyReasonGetsAFallback() {
        XCTAssertFalse(GuardFileRules.sanitizedReason("").isEmpty)
        XCTAssertFalse(GuardFileRules.sanitizedReason(" \n\t ").isEmpty)
    }

    func testFileTextIsExpiryThenReason() {
        let text = GuardFileRules.fileText(expiry: now, reason: "Stop.")
        XCTAssertEqual(text, "1800000000\nStop.\n")
    }

    func testExpiryIsTheSoonerOfResetAndTenMinutes() {
        XCTAssertEqual(GuardFileRules.expiry(resetsAt: nil, now: now), now.addingTimeInterval(600))
        XCTAssertEqual(GuardFileRules.expiry(resetsAt: now.addingTimeInterval(120), now: now), now.addingTimeInterval(120))
        XCTAssertEqual(GuardFileRules.expiry(resetsAt: now.addingTimeInterval(7_200), now: now), now.addingTimeInterval(600))
        XCTAssertEqual(GuardFileRules.expiry(resetsAt: now.addingTimeInterval(-5), now: now), now.addingTimeInterval(60))
    }

    func testNeedsWrite() {
        let reason = "Keel paused Codex."
        let expiry = now.addingTimeInterval(600)
        // No file yet.
        XCTAssertTrue(GuardFileRules.needsWrite(existing: nil, desiredExpiry: expiry, desiredReason: reason, now: now))
        // Same words, plenty of time left: leave it.
        XCTAssertFalse(GuardFileRules.needsWrite(existing: (expiry: expiry, reason: reason), desiredExpiry: expiry,
                                                 desiredReason: reason, now: now.addingTimeInterval(120)))
        // Less than 5 minutes left: renew.
        XCTAssertTrue(GuardFileRules.needsWrite(existing: (expiry: expiry, reason: reason),
                                                desiredExpiry: expiry.addingTimeInterval(300), desiredReason: reason,
                                                now: now.addingTimeInterval(400)))
        // Different words (the percentage moved).
        XCTAssertTrue(GuardFileRules.needsWrite(existing: (expiry: expiry, reason: "old"), desiredExpiry: expiry,
                                                desiredReason: reason, now: now))
        // Near the window's reset the expiry IS the reset time and cannot move: no rewrite every tick.
        let reset = now.addingTimeInterval(180)
        XCTAssertFalse(GuardFileRules.needsWrite(existing: (expiry: reset, reason: reason), desiredExpiry: reset,
                                                 desiredReason: reason, now: now))
        // The pause now ends sooner than the file says.
        XCTAssertTrue(GuardFileRules.needsWrite(existing: (expiry: expiry, reason: reason),
                                                desiredExpiry: now.addingTimeInterval(200), desiredReason: reason, now: now))
    }
}

final class GuardFilesTests: XCTestCase {
    private let fm = FileManager.default
    private var home = ""
    private var paths: Paths { Paths(home: home) }
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() {
        super.setUp()
        home = NSTemporaryDirectory() + "keel-guard-test-" + UUID().uuidString
        try? fm.createDirectory(atPath: home, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? fm.removeItem(atPath: home)
        super.tearDown()
    }

    private func pause(_ target: PauseTarget, reason: String = "Keel paused it.", resetsIn: TimeInterval? = 3_600) -> LimitPause {
        LimitPause(target: target, provider: target.provider, kind: .fiveHour, value: 95, threshold: 90,
                   resetsAt: resetsIn.map { now.addingTimeInterval($0) }, tripped: [], title: "t", detail: "d",
                   reason: reason, notifyKey: target.id)
    }

    private func contents(_ name: String) -> String? {
        fm.contents(atPath: paths.guardDir + "/" + name).map { String(decoding: $0, as: UTF8.self) }
    }

    private func mode(_ path: String) -> Int? {
        ((try? fm.attributesOfItem(atPath: path))?[.posixPermissions] as? NSNumber)?.intValue
    }

    func testSyncWritesOneFilePerPauseWithTheRightText() {
        let files = GuardFiles(paths: paths)
        files.sync([pause(.claudeProfile("/Users/me/.claude")), pause(.conversation(.codex, "t-1"), resetsIn: nil)], now: now)
        XCTAssertEqual(files.currentNames(), ["claude-_sUsers_sme_s.claude", "session-t-1"])
        XCTAssertEqual(contents("claude-_sUsers_sme_s.claude"), "\(1_800_000_000 + 600)\nKeel paused it.\n")
        XCTAssertEqual(contents("session-t-1"), "\(1_800_000_000 + 600)\nKeel paused it.\n")
    }

    func testModesAreOwnerOnly() {
        let files = GuardFiles(paths: paths)
        files.sync([pause(.codexHome("/Users/me/.codex"))], now: now)
        XCTAssertEqual(mode(paths.guardDir), 0o700)
        XCTAssertEqual(mode(paths.guardDir + "/codex-_sUsers_sme_s.codex"), 0o600)
    }

    func testNoTempFileIsLeftBehind() {
        let files = GuardFiles(paths: paths)
        files.sync([pause(.codexHome("/x"))], now: now)
        let raw = (try? fm.contentsOfDirectory(atPath: paths.guardDir)) ?? []
        XCTAssertEqual(raw, ["codex-_sx"])
    }

    func testAnUnchangedPauseIsNotWrittenAgain() throws {
        let files = GuardFiles(paths: paths)
        let p = pause(.claudeProfile("/c"))
        files.sync([p], now: now)
        let path = paths.guardDir + "/claude-_sc"
        // Mark the file; a rewrite would remove the mark's modification date.
        let marker = Date(timeIntervalSince1970: 1_000_000)
        try fm.setAttributes([.modificationDate: marker], ofItemAtPath: path)
        files.sync([p], now: now.addingTimeInterval(60))
        let after = (try fm.attributesOfItem(atPath: path))[.modificationDate] as? Date
        XCTAssertEqual(after, marker)
    }

    func testAFileDeletedBehindKeelsBackIsWrittenAgainAtTheNextSync() throws {
        // A second copy of Keel clears the guard folder when it starts or quits: the pause must hold again at once.
        let files = GuardFiles(paths: paths)
        let p = pause(.claudeProfile("/c"))
        files.sync([p], now: now)
        try fm.removeItem(atPath: paths.guardDir + "/claude-_sc")
        files.sync([p], now: now.addingTimeInterval(15))
        XCTAssertEqual(files.currentNames(), ["claude-_sc"])
        // The whole folder gone: made again too.
        try fm.removeItem(atPath: paths.guardDir)
        files.sync([p], now: now.addingTimeInterval(30))
        XCTAssertEqual(files.currentNames(), ["claude-_sc"])
    }

    func testAFileNearItsExpiryIsRenewed() {
        let files = GuardFiles(paths: paths)
        let p = pause(.claudeProfile("/c"), resetsIn: nil)
        files.sync([p], now: now)
        files.sync([p], now: now.addingTimeInterval(400))      // 200 s left: renew
        XCTAssertEqual(contents("claude-_sc"), "\(1_800_000_000 + 400 + 600)\nKeel paused it.\n")
    }

    func testAChangedReasonIsRewritten() {
        let files = GuardFiles(paths: paths)
        files.sync([pause(.claudeProfile("/c"), reason: "at 91%")], now: now)
        files.sync([pause(.claudeProfile("/c"), reason: "at 94%")], now: now.addingTimeInterval(30))
        XCTAssertTrue(contents("claude-_sc")?.contains("at 94%") == true)
    }

    func testAFileWhosePauseEndedIsRemoved() {
        let files = GuardFiles(paths: paths)
        files.sync([pause(.claudeProfile("/a")), pause(.claudeProfile("/b"))], now: now)
        files.sync([pause(.claudeProfile("/b"))], now: now.addingTimeInterval(10))
        XCTAssertEqual(files.currentNames(), ["claude-_sb"])
        files.sync([], now: now.addingTimeInterval(20))
        XCTAssertEqual(files.currentNames(), [])
    }

    func testAConversationWithNoSafeIdIsSkipped() {
        let files = GuardFiles(paths: paths)
        files.sync([pause(.conversation(.claude, "///"))], now: now)
        XCTAssertEqual(files.currentNames(), [])
    }

    func testRemoveAllDeletesFilesAnEarlierRunLeft() throws {
        try fm.createDirectory(atPath: paths.guardDir, withIntermediateDirectories: true)
        fm.createFile(atPath: paths.guardDir + "/claude-_sold", contents: Data("1\nx\n".utf8))
        fm.createFile(atPath: paths.guardDir + "/.session-z.tmp", contents: Data())
        let files = GuardFiles(paths: paths)
        files.removeAll()
        XCTAssertEqual((try? fm.contentsOfDirectory(atPath: paths.guardDir)) ?? ["?"], [])
        // It forgot what it wrote: the same pause is written again.
        files.sync([pause(.claudeProfile("/c"))], now: now)
        files.removeAll()
        files.sync([pause(.claudeProfile("/c"))], now: now)
        XCTAssertEqual(files.currentNames(), ["claude-_sc"])
    }

    func testRemoveEverythingDeletesTheFolder() {
        let files = GuardFiles(paths: paths)
        files.sync([pause(.claudeProfile("/c"))], now: now)
        files.removeEverything()
        XCTAssertFalse(fm.fileExists(atPath: paths.guardDir))
    }

    func testInstallScriptWritesAnExecutableScript() throws {
        let files = GuardFiles(paths: paths)
        try files.installScript()
        XCTAssertEqual(mode(paths.guardScript), 0o755)
        let script = String(decoding: fm.contents(atPath: paths.guardScript) ?? Data(), as: UTF8.self)
        XCTAssertTrue(script.hasPrefix("#!/bin/sh"))
        XCTAssertTrue(script.contains("KEEL_GUARD_OFF"))
    }
}
