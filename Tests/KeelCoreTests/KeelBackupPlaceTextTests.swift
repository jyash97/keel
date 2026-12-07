// KeelBackupPlaceTextTests.swift
// The Connect card says where the one-time .keel-backup goes: next to settings.json, or in Keel's own folder
// (link-backups/) when the file is reached through a link (ClaudeIntegration's link backups).
import XCTest
@testable import KeelCore

final class KeelBackupPlaceTextTests: XCTestCase {
    func testConnectCardSaysWhereTheBackupGoes() {
        let lines = AccountText.connectClaudeDetails(file: "~/.claude/settings.json")
        XCTAssertTrue(lines.contains(
            "Saves a backup first: settings.json.keel-backup next to the file, or in Keel's folder when the file is reached through a link."))
        XCTAssertEqual(lines.last, "File: ~/.claude/settings.json")
        XCTAssertEqual(lines.first, "Nothing is sent anywhere.")
    }
}
