// CodexHooksTests.swift
// Tests for the Codex side of Session limits: the pure hooks.json edits and the file service, run
// against a throw-away CODEX_HOME in the temp directory.
import XCTest
@testable import KeelCore

final class CodexHooksEditorTests: XCTestCase {
    private let bin = "/Users/me/Library/Application Support/Keel/bin"

    private func commands(_ doc: [String: Any], _ event: String) -> [String] {
        let groups = ((doc["hooks"] as? [String: Any])?[event] as? [[String: Any]]) ?? []
        return groups.flatMap { ($0["hooks"] as? [[String: Any]]) ?? [] }.compactMap { $0["command"] as? String }
    }

    func testAddToAnEmptyDocument() {
        let out = CodexHooksEditor.addGuard(doc: [:], binDir: bin)
        XCTAssertEqual(commands(out, "PreToolUse"), ["\"\(bin)/keel-guard.sh\" codex PreToolUse"])
        XCTAssertEqual(commands(out, "UserPromptSubmit"), ["\"\(bin)/keel-guard.sh\" codex UserPromptSubmit"])
        XCTAssertTrue(CodexHooksEditor.hasGuard(out))
        XCTAssertTrue(CodexHooksEditor.hasCurrentGuard(out, binDir: bin))
        XCTAssertFalse(CodexHooksEditor.hasCurrentGuard(out, binDir: "/elsewhere"))
    }

    func testEntryShape() {
        let out = CodexHooksEditor.addGuard(doc: [:], binDir: bin)
        let groups = (out["hooks"] as? [String: Any])?["PreToolUse"] as? [[String: Any]]
        XCTAssertNil(groups?.first?["matcher"], "no matcher: the guard runs before every tool")
        let entry = (groups?.first?["hooks"] as? [[String: Any]])?.first
        XCTAssertEqual(entry?["type"] as? String, "command")
        XCTAssertEqual((entry?["timeout"] as? NSNumber)?.intValue, 5)
        XCTAssertEqual(entry?["statusMessage"] as? String, "Keel")
    }

    func testMergeKeepsTheUsersHooksAndOtherKeys() {
        let doc: [String: Any] = [
            "description": "mine",
            "hooks": ["PreToolUse": [["hooks": [["type": "command", "command": "audit.sh"] as [String: Any]]] as [String: Any]]]
        ]
        let out = CodexHooksEditor.addGuard(doc: doc, binDir: bin)
        XCTAssertEqual(out["description"] as? String, "mine")
        XCTAssertEqual(commands(out, "PreToolUse"), ["audit.sh", "\"\(bin)/keel-guard.sh\" codex PreToolUse"])
    }

    func testIdempotentAndMovedPathIsReplaced() {
        let once = CodexHooksEditor.addGuard(doc: [:], binDir: bin)
        XCTAssertTrue(NSDictionary(dictionary: CodexHooksEditor.addGuard(doc: once, binDir: bin)).isEqual(to: once))
        let moved = CodexHooksEditor.addGuard(doc: CodexHooksEditor.addGuard(doc: [:], binDir: "/old"), binDir: bin)
        XCTAssertEqual(commands(moved, "PreToolUse").count, 1)
        XCTAssertTrue(CodexHooksEditor.hasCurrentGuard(moved, binDir: bin))
    }

    func testRemoveLeavesTheUsersHooksAndEmptiesATendOnlyDocument() {
        XCTAssertTrue(CodexHooksEditor.isEmpty(CodexHooksEditor.removeGuard(doc: CodexHooksEditor.addGuard(doc: [:], binDir: bin))))
        let doc: [String: Any] = ["hooks": ["Stop": [["hooks": [["type": "command", "command": "x"] as [String: Any]]] as [String: Any]]]]
        let back = CodexHooksEditor.removeGuard(doc: CodexHooksEditor.addGuard(doc: doc, binDir: bin))
        XCTAssertTrue(NSDictionary(dictionary: back).isEqual(to: doc))
    }

    func testRemoveOnADocumentWithoutTheGuardChangesNothing() {
        for doc in [["hooks": [String: Any]()], ["description": "x", "hooks": [String: Any]()],
                    ["hooks": ["Stop": [[String: Any]]()]]] as [[String: Any]] {
            XCTAssertTrue(NSDictionary(dictionary: CodexHooksEditor.removeGuard(doc: doc)).isEqual(to: doc))
        }
    }

    func testAddThenRemoveKeepsTheUsersEmptyEventList() {
        let doc: [String: Any] = ["hooks": ["Stop": [[String: Any]]()]]
        let back = CodexHooksEditor.removeGuard(doc: CodexHooksEditor.addGuard(doc: doc, binDir: bin))
        XCTAssertTrue(NSDictionary(dictionary: back).isEqual(to: doc))
    }

    func testOddShapesAreRefused() {
        XCTAssertNotNil(CodexHooksEditor.unexpectedShape(["hooks": [Any]()]))
        XCTAssertNotNil(CodexHooksEditor.unexpectedShape(["hooks": ["UserPromptSubmit": 3]]))
        XCTAssertNil(CodexHooksEditor.unexpectedShape([:]))
    }
}

final class CodexHooksFileTests: XCTestCase {
    private let fm = FileManager.default
    private var home = ""
    private var codex: String { home + "/.codex" }
    private var hooksPath: String { codex + "/hooks.json" }
    private var service: CodexHooksFile { CodexHooksFile(paths: Paths(home: home)) }

    override func setUp() {
        super.setUp()
        home = NSTemporaryDirectory() + "tend-codex-hooks-" + UUID().uuidString
        try? fm.createDirectory(atPath: codex, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? fm.removeItem(atPath: home)
        super.tearDown()
    }

    private func read() -> [String: Any] {
        guard let data = fm.contents(atPath: hooksPath),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return object
    }

    private func mode() -> Int? {
        ((try? fm.attributesOfItem(atPath: hooksPath))?[.posixPermissions] as? NSNumber)?.intValue
    }

    func testCreatesTheFileWhenMissing() throws {
        try service.addGuard(codexHome: codex)
        XCTAssertTrue(service.hasGuard(codexHome: codex))
        XCTAssertTrue(CodexHooksEditor.hasGuard(read()))
        XCTAssertEqual(mode(), 0o600)
        XCTAssertFalse(fm.fileExists(atPath: hooksPath + ".keel-backup"), "nothing to back up")
        XCTAssertTrue(fm.isExecutableFile(atPath: Paths(home: home).guardScript))
    }

    func testMergesIntoAnExistingFileWithABackup() throws {
        let original = #"{"hooks":{"PreToolUse":[{"hooks":[{"type":"command","command":"audit.sh"}]}]}}"#
        fm.createFile(atPath: hooksPath, contents: Data(original.utf8))
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: hooksPath)
        try service.addGuard(codexHome: codex)
        XCTAssertEqual(String(decoding: fm.contents(atPath: hooksPath + ".keel-backup") ?? Data(), as: UTF8.self), original)
        XCTAssertTrue(service.hasGuard(codexHome: codex))
        let pre = ((read()["hooks"] as? [String: Any])?["PreToolUse"] as? [[String: Any]]) ?? []
        XCTAssertEqual(pre.count, 2)
        XCTAssertEqual(mode(), 0o644, "the user's file mode is kept")
    }

    func testAddingTwiceWritesNothingNew() throws {
        try service.addGuard(codexHome: codex)
        let first = fm.contents(atPath: hooksPath)
        try service.addGuard(codexHome: codex)
        XCTAssertEqual(fm.contents(atPath: hooksPath), first)
    }

    func testTheFirstBackupIsNeverOverwritten() throws {
        fm.createFile(atPath: hooksPath, contents: Data(#"{"description":"first"}"#.utf8))
        try service.addGuard(codexHome: codex)
        try service.removeGuard(codexHome: codex)
        fm.createFile(atPath: hooksPath, contents: Data(#"{"description":"second"}"#.utf8))
        try service.addGuard(codexHome: codex)
        XCTAssertTrue(String(decoding: fm.contents(atPath: hooksPath + ".keel-backup") ?? Data(), as: UTF8.self).contains("first"))
    }

    func testRemoveKeepsTheUsersHooks() throws {
        fm.createFile(atPath: hooksPath, contents: Data(#"{"description":"mine","hooks":{"Stop":[{"hooks":[{"type":"command","command":"x"}]}]}}"#.utf8))
        try service.addGuard(codexHome: codex)
        try service.removeGuard(codexHome: codex)
        XCTAssertFalse(service.hasGuard(codexHome: codex))
        XCTAssertEqual(read()["description"] as? String, "mine")
        XCTAssertNotNil((read()["hooks"] as? [String: Any])?["Stop"])
    }

    func testRemoveDeletesAFileTendCreated() throws {
        try service.addGuard(codexHome: codex)
        try service.removeGuard(codexHome: codex)
        XCTAssertFalse(fm.fileExists(atPath: hooksPath))
    }

    func testRemoveKeepsAnEmptiedFileThatHasABackup() throws {
        fm.createFile(atPath: hooksPath, contents: Data("{}".utf8))
        try service.addGuard(codexHome: codex)
        try service.removeGuard(codexHome: codex)
        XCTAssertTrue(fm.fileExists(atPath: hooksPath))
        XCTAssertTrue(read().isEmpty)
    }

    func testRemoveLeavesAnEmptyHooksFileWithoutABackupAlone() throws {
        fm.createFile(atPath: hooksPath, contents: Data(#"{"hooks":{}}"#.utf8))
        try service.removeGuard(codexHome: codex)
        XCTAssertTrue(fm.fileExists(atPath: hooksPath))
    }

    func testRemoveFromAFileThatIsNotJSONAndHasNoGuardDoesNotThrow() {
        fm.createFile(atPath: hooksPath, contents: Data("not json".utf8))
        XCTAssertNoThrow(try service.removeGuard(codexHome: codex))
        XCTAssertEqual(String(decoding: fm.contents(atPath: hooksPath) ?? Data(), as: UTF8.self), "not json")
    }

    func testRemoveWithNoFileDoesNothing() throws {
        XCTAssertNoThrow(try service.removeGuard(codexHome: codex))
        XCTAssertFalse(fm.fileExists(atPath: hooksPath))
    }

    func testAnOddShapeIsRefusedAndNothingChanges() {
        let odd = #"{"hooks":{"UserPromptSubmit":"nope"}}"#
        fm.createFile(atPath: hooksPath, contents: Data(odd.utf8))
        XCTAssertThrowsError(try service.addGuard(codexHome: codex))
        XCTAssertEqual(String(decoding: fm.contents(atPath: hooksPath) ?? Data(), as: UTF8.self), odd)
        XCTAssertFalse(fm.fileExists(atPath: hooksPath + ".keel-backup"))
    }

    func testAFileThatIsNotJSONIsRefused() {
        fm.createFile(atPath: hooksPath, contents: Data("this is not json".utf8))
        XCTAssertThrowsError(try service.addGuard(codexHome: codex))
        XCTAssertEqual(String(decoding: fm.contents(atPath: hooksPath) ?? Data(), as: UTF8.self), "this is not json")
    }

    func testAMissingFolderIsNeverCreated() {
        let missing = home + "/.codex-nope"
        XCTAssertThrowsError(try service.addGuard(codexHome: missing))
        XCTAssertFalse(fm.fileExists(atPath: missing))
    }

    func testASymlinkedFileIsEditedInPlace() throws {
        let target = home + "/dotfiles-hooks.json"
        fm.createFile(atPath: target, contents: Data("{}".utf8))
        try fm.createSymbolicLink(atPath: hooksPath, withDestinationPath: target)
        try service.addGuard(codexHome: codex)
        XCTAssertEqual((try? fm.destinationOfSymbolicLink(atPath: hooksPath)), target)
        let data = fm.contents(atPath: target) ?? Data()
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("keel-guard"))
    }
}
