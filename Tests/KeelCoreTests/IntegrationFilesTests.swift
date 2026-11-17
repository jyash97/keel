// IntegrationFilesTests.swift
// Tests for the file side of the Claude integration, run against a throw-away home folder in the
// temp directory: reading status / event files, the launch tidy-up, Connect / Disconnect backups
// and file modes, profile discovery and the Codex rollout lookup. Nothing here touches your real files.
import XCTest
@testable import KeelCore

final class IntegrationFilesTests: XCTestCase {
    private let fm = FileManager.default
    private var home = ""
    private var paths: Paths { Paths(home: home) }

    override func setUp() {
        super.setUp()
        home = NSTemporaryDirectory() + "tend-test-" + UUID().uuidString
        try? fm.createDirectory(atPath: home, withIntermediateDirectories: true)
        try? paths.ensureSupportDirs()
    }

    override func tearDown() {
        try? fm.removeItem(atPath: home)
        super.tearDown()
    }

    // MARK: - Helpers

    private func write(_ text: String, to path: String, age: TimeInterval = 0) {
        try? fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        fm.createFile(atPath: path, contents: Data(text.utf8))
        if age > 0 {
            try? fm.setAttributes([.modificationDate: Date().addingTimeInterval(-age)], ofItemAtPath: path)
        }
    }

    private func statusJSON(session: String, cfg: String, t: Date, limits: Bool, pid: Int = 10) -> String {
        let rate = limits ? #","rate_limits":{"five_hour":{"used_percentage":50,"resets_at":1700000000}}"# : ""
        return #"{"t":\#(Int(t.timeIntervalSince1970)),"cfg":"\#(cfg)","pid":\#(pid),"gpid":9,"payload":{"session_id":"\#(session)","cwd":"/code/app"\#(rate)}}"#
    }

    private func mode(of path: String) -> Int? {
        ((try? fm.attributesOfItem(atPath: path))?[.posixPermissions] as? NSNumber)?.intValue
    }

    // MARK: - Status and event files

    func testOldStatusFileWithLimitsIsKeptWithoutPids() {
        let now = Date()
        let day: TimeInterval = 24 * 3600
        write(statusJSON(session: "a", cfg: "/p1", t: now.addingTimeInterval(-3 * day), limits: true),
              to: paths.statusDir + "/a.json", age: 3 * day)
        write(statusJSON(session: "b", cfg: "/p1", t: now.addingTimeInterval(-4 * day), limits: false),
              to: paths.statusDir + "/b.json", age: 4 * day)

        let state = ClaudeIntegration(paths: paths).readState(now: now)

        XCTAssertEqual(state.statuses.count, 1)
        XCTAssertEqual(state.statuses.first?.sessionId, "a")
        XCTAssertEqual(state.statuses.first?.pids, [], "an old snapshot must never be matched to a live session")
        XCTAssertNil(state.statuses.first?.cwd)
        XCTAssertNotNil(state.statuses.first?.fiveHour)
        XCTAssertTrue(fm.fileExists(atPath: paths.statusDir + "/a.json"))
        XCTAssertFalse(fm.fileExists(atPath: paths.statusDir + "/b.json"))
    }

    func testOldStatusFileIsDeletedWhenAFresherOneHasLimits() {
        let now = Date()
        let day: TimeInterval = 24 * 3600
        write(statusJSON(session: "a", cfg: "/p1", t: now.addingTimeInterval(-3 * day), limits: true),
              to: paths.statusDir + "/a.json", age: 3 * day)
        write(statusJSON(session: "c", cfg: "/p1", t: now, limits: true),
              to: paths.statusDir + "/c.json")

        let state = ClaudeIntegration(paths: paths).readState(now: now)

        XCTAssertEqual(state.statuses.map { $0.sessionId }, ["c"])
        XCTAssertFalse(fm.fileExists(atPath: paths.statusDir + "/a.json"))
    }

    func testOldEventFilesAreDeleted() {
        let now = Date()
        let json = #"{"t":1,"event":"Stop","cfg":"/p1","pid":10,"gpid":9,"payload":{"session_id":"a","cwd":"/x"}}"#
        write(json, to: paths.eventsDir + "/old.json", age: 2 * 24 * 3600)
        write(json, to: paths.eventsDir + "/new.json")

        let state = ClaudeIntegration(paths: paths).readState(now: now)

        XCTAssertEqual(state.events.count, 1)
        XCTAssertFalse(fm.fileExists(atPath: paths.eventsDir + "/old.json"))
        XCTAssertTrue(fm.fileExists(atPath: paths.eventsDir + "/new.json"))
    }

    // MARK: - Launch tidy-up

    func testRefreshKeepsCurrentEventsAndDeletesOldPayloads() {
        write("#!/bin/sh\n", to: paths.binDir + "/" + KeelScripts.hookName)
        let current = #"{"t":1,"event":"Notification","cfg":"/p1","pid":10,"gpid":9,"payload":{"session_id":"a","cwd":"/x","message":"hi","notification_type":"idle_prompt"}}"#
        let oldFormat = #"{"t":1,"event":"UserPromptSubmit","payload":{"session_id":"b","cwd":"/x","prompt":"secret words"}}"#
        write(current, to: paths.eventsDir + "/a.json")
        write(oldFormat, to: paths.eventsDir + "/b.json")
        write("not json", to: paths.eventsDir + "/c.json")
        write("{}", to: paths.eventsDir + "/.stale.123", age: 600)
        write("{}", to: paths.eventsDir + "/.fresh.456")
        write("{}", to: paths.configFile)
        try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: paths.configFile)

        ClaudeIntegration(paths: paths).refreshScriptsIfInstalled()

        XCTAssertTrue(fm.fileExists(atPath: paths.eventsDir + "/a.json"), "a live event survives a relaunch")
        XCTAssertFalse(fm.fileExists(atPath: paths.eventsDir + "/b.json"))
        XCTAssertFalse(fm.fileExists(atPath: paths.eventsDir + "/c.json"))
        XCTAssertFalse(fm.fileExists(atPath: paths.eventsDir + "/.stale.123"))
        XCTAssertTrue(fm.fileExists(atPath: paths.eventsDir + "/.fresh.456"))
        XCTAssertEqual(mode(of: paths.configFile), 0o600)
    }

    func testASavedStatusLineThatIsKeelsOwnIsForgottenAndTheUsersIsKept() {
        write("#!/bin/sh\n", to: paths.binDir + "/" + KeelScripts.hookName)
        let ours = paths.origStatusLineDir + "/_a"
        let oldOurs = paths.origStatusLineDir + "/_b"
        let mine = paths.origStatusLineDir + "/_c"
        write("\"\(paths.binDir)/keel-statusline.sh\"", to: ours)
        write("\"\(paths.legacySupportDir)/bin/tend-statusline.sh\"", to: oldOurs)
        write("echo X", to: mine)

        ClaudeIntegration(paths: paths).refreshScriptsIfInstalled()

        XCTAssertFalse(fm.fileExists(atPath: ours), "Keel's own command is not the user's status line")
        XCTAssertFalse(fm.fileExists(atPath: oldOurs))
        XCTAssertEqual(try? String(contentsOfFile: mine, encoding: .utf8), "echo X")
    }

    func testTheStatusLineScriptNeverRunsItselfThroughTheSavedCommand() {
        let script = KeelScripts.statusLine
        XCTAssertTrue(script.contains("[ -z \"$KEEL_STATUSLINE_ACTIVE\" ]"))
        XCTAssertTrue(script.contains("grep -q -e keel-statusline -e tend-statusline \"$orig\""))
        XCTAssertTrue(script.contains("KEEL_STATUSLINE_ACTIVE=1 sh \"$orig\""))
    }

    func testCurrentFieldsRule() {
        let ok = #"{"payload":{"session_id":"a","cwd":"/x","message":"m","notification_type":"t"}}"#
        let extra = #"{"payload":{"session_id":"a","tool_input":{"command":"ls"}}}"#
        XCTAssertTrue(HookEventParser.holdsOnlyCurrentFields(Data(ok.utf8)))
        XCTAssertFalse(HookEventParser.holdsOnlyCurrentFields(Data(extra.utf8)))
        XCTAssertFalse(HookEventParser.holdsOnlyCurrentFields(Data("nope".utf8)))
        XCTAssertFalse(HookEventParser.holdsOnlyCurrentFields(Data(#"{"event":"Stop"}"#.utf8)))
    }

    // MARK: - Connect / Disconnect

    func testConnectKeepsFileModeAndRefreshesBackup() throws {
        let dir = home + "/.claude-work"
        let settings = dir + "/settings.json"
        write(#"{"model":"opus"}"#, to: settings)
        try fm.setAttributes([.posixPermissions: 0o640], ofItemAtPath: settings)
        let integration = ClaudeIntegration(paths: paths)

        try integration.connect(profileDir: dir)
        XCTAssertEqual(mode(of: settings), 0o640, "the file keeps the mode it had")
        XCTAssertTrue((try String(contentsOfFile: settings + ".keel-backup", encoding: .utf8)).contains("opus"))

        try integration.disconnect(profileDir: dir)
        write(#"{"model":"sonnet"}"#, to: settings)
        try integration.connect(profileDir: dir)
        XCTAssertTrue((try String(contentsOfFile: settings + ".keel-backup", encoding: .utf8)).contains("sonnet"),
                      "the backup always means 'before the last Connect'")
    }

    func testConnectingAgainKeepsTheBackup() throws {
        let dir = home + "/.claude-work"
        let settings = dir + "/settings.json"
        write(#"{"model":"opus"}"#, to: settings)
        let integration = ClaudeIntegration(paths: paths)

        try integration.connect(profileDir: dir)
        try integration.connect(profileDir: dir)   // already connected: must not overwrite with Keel's own edit

        let backup = try String(contentsOfFile: settings + ".keel-backup", encoding: .utf8)
        XCTAssertTrue(backup.contains("opus"))
        XCTAssertFalse(backup.contains("keel-statusline"))
    }

    func testConnectLeavesAFileWithUnexpectedHooksUntouched() throws {
        let dir = home + "/.claude-odd"
        let settings = dir + "/settings.json"
        let original = #"{"hooks":["my own list"],"model":"opus"}"#
        write(original, to: settings)
        let integration = ClaudeIntegration(paths: paths)

        XCTAssertThrowsError(try integration.connect(profileDir: dir))

        XCTAssertEqual(try String(contentsOfFile: settings, encoding: .utf8), original)
        XCTAssertFalse(fm.fileExists(atPath: settings + ".keel-backup"), "nothing was changed, so no backup")
    }

    func testConnectLeavesNoTemporaryBackupBehind() throws {
        let dir = home + "/.claude-work"
        let settings = dir + "/settings.json"
        write(#"{"model":"opus"}"#, to: settings)
        let integration = ClaudeIntegration(paths: paths)

        try integration.connect(profileDir: dir)
        try integration.disconnect(profileDir: dir)
        write(#"{"model":"sonnet"}"#, to: settings)
        try integration.connect(profileDir: dir)

        XCTAssertFalse(fm.fileExists(atPath: settings + ".keel-backup.tmp"))
        XCTAssertEqual(mode(of: settings + ".keel-backup"), 0o600)
        XCTAssertTrue((try String(contentsOfFile: settings + ".keel-backup", encoding: .utf8)).contains("sonnet"))
    }

    func testDisconnectRemovesAFileTendCreated() throws {
        let dir = home + "/.claude-new"
        try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let integration = ClaudeIntegration(paths: paths)

        try integration.connect(profileDir: dir)
        XCTAssertTrue(fm.fileExists(atPath: dir + "/settings.json"))
        XCTAssertEqual(mode(of: dir + "/settings.json"), 0o600)

        try integration.disconnect(profileDir: dir)
        XCTAssertFalse(fm.fileExists(atPath: dir + "/settings.json"), "no empty {} file left behind")
    }

    // MARK: - Profile discovery

    func testOtherToolsFoldersAreNotProfiles() throws {
        try fm.createDirectory(atPath: home + "/.claude", withIntermediateDirectories: true)
        write("{}", to: home + "/.claude-work/settings.json")
        try fm.createDirectory(atPath: home + "/.claude-squad", withIntermediateDirectories: true)
        try fm.createDirectory(atPath: home + "/.claude-lab/projects", withIntermediateDirectories: true)
        try fm.createDirectory(atPath: home + "/.claude-code-router", withIntermediateDirectories: true)

        let found = ProfileDiscovery(paths: paths).discover(extraDirs: [], config: Config()) { _ in false }

        XCTAssertEqual(found.map { $0.dir }, [home + "/.claude", home + "/.claude-lab", home + "/.claude-work"])
    }

    func testFolderSeenInAProcessIsAlwaysAProfile() throws {
        try fm.createDirectory(atPath: home + "/.claude-squad", withIntermediateDirectories: true)
        let found = ProfileDiscovery(paths: paths).discover(extraDirs: [home + "/.claude-squad"], config: Config()) { _ in false }
        XCTAssertEqual(found.map { $0.dir }, [home + "/.claude-squad"])
    }

    // MARK: - Codex rollout files

    func testCodexUsesTheNewestFileAcrossTheLastDayFolders() {
        func rollout(_ used: Int) -> String {
            #"{"type":"event","payload":{"rate_limits":{"primary":{"used_percent":\#(used),"window_minutes":300,"resets_at":2000000000},"secondary":{"used_percent":5,"window_minutes":10080,"resets_at":2000000000}}}}"#
        }
        let sessions = home + "/.codex/sessions/2026/10"
        write(rollout(11), to: sessions + "/20/new-day.jsonl", age: 2 * 3600)
        write(rollout(77), to: sessions + "/18/resumed.jsonl", age: 60)    // appended to most recently
        write(rollout(22), to: sessions + "/17/older.jsonl", age: 3 * 3600)
        // Newest file, but in a day folder outside the 7 latest ones (16, 15, 14, 13 fill them up).
        for day in ["16", "15", "14", "13"] {
            write(#"{"type":"event","payload":{"info":"no limits here"}}"#, to: sessions + "/" + day + "/x.jsonl", age: 5 * 3600)
        }
        write(rollout(33), to: sessions + "/05/ancient.jsonl")

        let limits = CodexLimitsReader(paths: paths).read(codexHome: home + "/.codex")

        XCTAssertEqual(limits?.fiveHour?.usedPercent, 77)
    }

    func testCodexFallsBackWhenTheNewestSessionHasNoLimitsYet() {
        let sessions = home + "/.codex/sessions/2026/10"
        write(#"{"type":"event","payload":{"rate_limits":{"primary":{"used_percent":40,"window_minutes":300},"secondary":{"used_percent":9,"window_minutes":10080}}}}"#,
              to: sessions + "/20/earlier.jsonl", age: 3 * 3600)
        // A session that just started: no rate_limits line yet.
        write(#"{"type":"session_meta","payload":{"cwd":"/w/dunder"}}"#, to: sessions + "/20/just-started.jsonl", age: 60)

        let limits = CodexLimitsReader(paths: paths).read(codexHome: home + "/.codex")

        XCTAssertEqual(limits?.weekly?.usedPercent, 9)
    }
}
