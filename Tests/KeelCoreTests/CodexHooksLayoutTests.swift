// CodexHooksLayoutTests.swift
// Codex's hooks.json as the person wrote it: turning the pause guard and "Answer permission prompts in Keel" on and off
// again gives the file back byte for byte (their indent, key order, no final newline), with or without the backup, and
// a file Keel made behind a link into a dotfiles folder is never deleted.
import XCTest
@testable import KeelCore

final class CodexHooksLayoutTests: XCTestCase {
    private let fm = FileManager.default
    private var base = ""
    private var home = ""
    private var paths: Paths { Paths(home: home) }

    override func setUpWithError() throws {
        try super.setUpWithError()
        base = NSTemporaryDirectory() + "keel-codex-layout-" + UUID().uuidString
        try fm.createDirectory(atPath: base, withIntermediateDirectories: true)
        home = GitFixture.realPath(base)
    }

    override func tearDown() {
        if !base.isEmpty { try? fm.removeItem(atPath: base) }
        super.tearDown()
    }

    /// Four spaces, keys in the person's order, no final newline.
    private let theirs = "{\n    \"hooks\": {\n        \"PreToolUse\": [\n            {\n                \"hooks\": [\n"
        + "                    {\n                        \"type\": \"command\",\n                        \"command\": \"audit.sh\"\n"
        + "                    }\n                ]\n            }\n        ]\n    },\n    \"description\": \"mine\"\n}"

    private func layoutCodexHome() throws -> String {
        let dir = home + "/.codex"
        try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
        return dir
    }

    func testGuardAndPromptsOnThenOffGiveTheFileBackByteForByte() throws {
        let dir = try layoutCodexHome()
        let file = dir + "/hooks.json"
        XCTAssertTrue(fm.createFile(atPath: file, contents: Data(theirs.utf8)))
        let service = CodexHooksFile(paths: paths)

        try service.addGuard(codexHome: dir)
        try service.addAsk(codexHome: dir)
        let on = String(decoding: fm.contents(atPath: file) ?? Data(), as: UTF8.self)
        XCTAssertTrue(on.hasPrefix("{\n    \"hooks\": {\n        \"PreToolUse\": [\n            {\n"), on)
        XCTAssertTrue(on.hasSuffix("\n    },\n    \"description\": \"mine\"\n}"), "their keys keep their order: \(on)")

        try service.removeAsk(codexHome: dir)
        try service.removeGuard(codexHome: dir)

        XCTAssertEqual(fm.contents(atPath: file), Data(theirs.utf8))
    }

    func testWithoutTheBackupTheFileStillComesBack() throws {
        let dir = try layoutCodexHome()
        let file = dir + "/hooks.json"
        XCTAssertTrue(fm.createFile(atPath: file, contents: Data(theirs.utf8)))
        let service = CodexHooksFile(paths: paths)
        try service.addGuard(codexHome: dir)
        try fm.removeItem(atPath: file + ".keel-backup")

        try service.removeGuard(codexHome: dir)

        XCTAssertEqual(fm.contents(atPath: file), Data(theirs.utf8))
    }

    func testAFileBehindALinkIsNeverDeleted() throws {
        let dir = try layoutCodexHome()
        let dotfiles = home + "/dotfiles"
        try fm.createDirectory(atPath: dotfiles, withIntermediateDirectories: true)
        let real = dotfiles + "/hooks.json"
        XCTAssertTrue(fm.createFile(atPath: real, contents: Data("{}".utf8)))
        try fm.createSymbolicLink(atPath: dir + "/hooks.json", withDestinationPath: real)
        let service = CodexHooksFile(paths: paths)
        try service.addGuard(codexHome: dir)
        // Keel's folder was wiped: no record and no copy says the file was there before Keel.
        try fm.removeItem(atPath: paths.supportDir)

        try service.removeGuard(codexHome: dir)

        XCTAssertEqual(fm.contents(atPath: real), Data("{}".utf8), "written as {}, not deleted from the dotfiles folder")
        XCTAssertNotNil(try? fm.destinationOfSymbolicLink(atPath: dir + "/hooks.json"))
    }
}
