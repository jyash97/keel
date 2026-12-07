// KeelBackupPlaceTextTests.swift
// The Connect card says where the one-time .keel-backup goes: next to settings.json, or in Keel's own folder
// (link-backups/) when the file is reached through a link (ClaudeIntegration's link backups).
import XCTest
@testable import KeelCore

final class KeelBackupPlaceTextTests: XCTestCase {
    func testConnectCardSaysWhereTheBackupGoes() {
        let lines = AccountText.connectClaudeDetails(file: "~/.claude/settings.json")
        XCTAssertTrue(lines.contains(
            "Saves a backup first: settings.json.keel-backup next to the file, or in Keel's folder (without secret values) when the file is reached through a link. Only Keel's entries change; the rest of the file stays as you wrote it."))
        // settings.json is kept as written now (UserFileJSON), so the old "alphabetical order" line is gone.
        XCTAssertFalse(lines.contains { $0.contains("alphabetical") })
        XCTAssertEqual(lines.last, "File: ~/.claude/settings.json")
        XCTAssertEqual(lines.first, "Nothing is sent anywhere.")
    }
}
