// SettingsFileSafetyTests.swift
// The promise behind "Keel changes a file of yours only with a backup first, and takes back only what it added",
// checked against a throw-away home folder: a settings.json that is a symlink into a dotfiles folder, one that
// already has the person's own hooks and status line, written on one line with unusual spacing and non-ASCII text.
// Connect and Disconnect must leave the person's content exactly as it was (as JSON data) and the link in place.
import XCTest
@testable import KeelCore

final class SettingsFileSafetyTests: XCTestCase {
    private let fm = FileManager.default
    private var home = ""
    private var paths: Paths { Paths(home: home) }

    override func setUp() {
        super.setUp()
        home = NSTemporaryDirectory() + "keel-test-" + UUID().uuidString
        try? fm.createDirectory(atPath: home, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? fm.removeItem(atPath: home)
        super.tearDown()
    }

    /// One line, odd spacing, non-ASCII text, a hook of the person's in two events (Stop and PreToolUse, both
    /// events Keel adds its own groups to), their own status line with an extra key, and other settings.
    private let original = #"{ "model":"opus" ,"env":{"NOTE":"café ✓"},"hooks":{"Stop":[{"hooks":[{"type":"command","command":"/usr/local/bin/my-stop.sh"}]}],"PreToolUse":[{"matcher":"Bash","hooks":[{"type":"command","command":"echo checking","timeout":10}]}]},"statusLine":{"type":"command","command":"~/mine.sh","padding":2} }"#

    private func parse(_ data: Data?) throws -> NSDictionary {
        let data = try XCTUnwrap(data)
        let object = try JSONSerialization.jsonObject(with: data)
        return try XCTUnwrap(object as? NSDictionary)
    }

    func testConnectAndDisconnectThroughASymlinkKeepTheLinkAndEverythingOfTheUser() throws {
        let dotfiles = home + "/dotfiles"
        let profile = home + "/.claude-work"
        try fm.createDirectory(atPath: dotfiles, withIntermediateDirectories: true)
        try fm.createDirectory(atPath: profile, withIntermediateDirectories: true)
        let real = dotfiles + "/settings.json"
        let link = profile + "/settings.json"
        XCTAssertTrue(fm.createFile(atPath: real, contents: Data(original.utf8)))
        try fm.createSymbolicLink(atPath: link, withDestinationPath: real)
        let before = try parse(Data(original.utf8))
        let integration = ClaudeIntegration(paths: paths)

        try integration.connect(profileDir: profile)

        XCTAssertNotNil(try? fm.destinationOfSymbolicLink(atPath: link), "the link is still a link")
        let connected = try parse(fm.contents(atPath: real))
        XCTAssertTrue(ClaudeSettingsEditor.isConnected(connected as? [String: Any] ?? [:]))
        XCTAssertEqual(connected["model"] as? String, "opus")
        // The real file is in a dotfiles folder: the backup goes to Keel's own folder, never next to it (it could be
        // committed there with the keys in `env`).
        let backupPath = integration.linkBackupPath(for: integration.settingsURL(profileDir: profile))
        XCTAssertTrue(backupPath.hasPrefix(paths.supportDir + "/link-backups/"))
        let backup = try XCTUnwrap(fm.contents(atPath: backupPath), "the backup sits in Keel's own folder")
        XCTAssertEqual(backup, Data(original.utf8), "the backup is the file exactly as it was")
        XCTAssertFalse(fm.fileExists(atPath: real + ".keel-backup"), "nothing is written into the dotfiles folder")
        XCTAssertEqual(((try? fm.attributesOfItem(atPath: backupPath))?[.posixPermissions] as? NSNumber)?.intValue, 0o600)

        try integration.disconnect(profileDir: profile)

        XCTAssertNotNil(try? fm.destinationOfSymbolicLink(atPath: link), "still a link after Disconnect")
        let after = try parse(fm.contents(atPath: real))
        XCTAssertEqual(after, before, "the person's settings, hooks and status line are back exactly")
    }

    func testDisconnectRemovesOnlyKeelsEntriesFromAFileWithUserHooks() throws {
        let profile = home + "/.claude-plain"
        try fm.createDirectory(atPath: profile, withIntermediateDirectories: true)
        let file = profile + "/settings.json"
        XCTAssertTrue(fm.createFile(atPath: file, contents: Data(original.utf8)))
        let integration = ClaudeIntegration(paths: paths)

        try integration.connect(profileDir: profile)
        let connected = try parse(fm.contents(atPath: file))
        let hooks = try XCTUnwrap(connected["hooks"] as? [String: Any])
        let stop = try XCTUnwrap(hooks["Stop"] as? [[String: Any]])
        XCTAssertEqual(stop.count, 2, "the person's Stop group, then Keel's")
        let firstEntries = try XCTUnwrap(stop[0]["hooks"] as? [[String: Any]])
        XCTAssertEqual(firstEntries.first?["command"] as? String, "/usr/local/bin/my-stop.sh", "theirs stays first and untouched")

        try integration.disconnect(profileDir: profile)

        let after = try parse(fm.contents(atPath: file))
        let afterHooks = try XCTUnwrap(after["hooks"] as? [String: Any])
        XCTAssertEqual(Set(afterHooks.keys), ["Stop", "PreToolUse"], "events only Keel used are gone")
        let afterStatus = try XCTUnwrap(after["statusLine"] as? [String: Any])
        XCTAssertEqual(afterStatus["command"] as? String, "~/mine.sh")
        XCTAssertEqual(afterStatus["padding"] as? Int, 2)
    }
}
