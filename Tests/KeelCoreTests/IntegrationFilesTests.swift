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

    // MARK: - Reading only what changed

    /// A whole-second time, so it survives a round trip through the file system unchanged.
    private func setModified(_ path: String, _ date: Date) throws {
        try fm.setAttributes([.modificationDate: date], ofItemAtPath: path)
    }

    func testAStateFileIsReadAgainOnlyWhenItsSizeOrTimeChanges() throws {
        let now = Date()
        let stamp = Date(timeIntervalSince1970: floor(now.timeIntervalSince1970) - 60)
        let path = paths.eventsDir + "/a.json"
        let first = #"{"t":100,"event":"Stop","cfg":"/p1","pid":10,"gpid":9,"payload":{"session_id":"a","cwd":"/x"}}"#
        write(first, to: path)
        try setModified(path, stamp)
        let integration = ClaudeIntegration(paths: paths)
        XCTAssertEqual(integration.readState(now: now).events.first?.name, "Stop")

        // Same size and the same time: the kept value is used and the file is not opened again.
        write(first.replacingOccurrences(of: "Stop", with: "Spot"), to: path)
        try setModified(path, stamp)
        XCTAssertEqual(integration.readState(now: now).events.first?.name, "Stop")

        // A new write (the scripts always give the file a new time): read again.
        try setModified(path, stamp.addingTimeInterval(1))
        XCTAssertEqual(integration.readState(now: now).events.first?.name, "Spot")
    }

    func testAStateFileWithoutItsOwnTimeTakesTheTimeOfEachRead() {
        let json = #"{"event":"Notification","cfg":"/p1","pid":10,"gpid":9,"payload":{"session_id":"a","cwd":"/x"}}"#
        write(json, to: paths.eventsDir + "/a.json")
        let integration = ClaudeIntegration(paths: paths)
        let first = Date()
        let second = first.addingTimeInterval(5)

        XCTAssertEqual(integration.readState(now: first).events.first?.time, first)
        XCTAssertEqual(integration.readState(now: second).events.first?.time, second,
                       "a value that took the read's time is never kept")
    }

    func testTheParsedFilesOfFilesThatAreGoneAreForgotten() {
        let now = Date()
        write(#"{"t":1,"event":"Stop","cfg":"/p1","pid":10,"gpid":9,"payload":{"session_id":"a","cwd":"/x"}}"#,
              to: paths.eventsDir + "/a.json")
        write(statusJSON(session: "b", cfg: "/p1", t: now, limits: true), to: paths.statusDir + "/b.json")
        let integration = ClaudeIntegration(paths: paths)
        _ = integration.readState(now: now)
        XCTAssertEqual(integration.cachedStateFileCount, 2)

        try? fm.removeItem(atPath: paths.eventsDir + "/a.json")
        let state = integration.readState(now: now)
        XCTAssertTrue(state.events.isEmpty)
        XCTAssertEqual(state.statuses.map { $0.sessionId }, ["b"])
        XCTAssertEqual(integration.cachedStateFileCount, 1)
    }

    // MARK: - Only plain, bounded state files

    /// A valid event file of exactly `bytes` bytes (the payload's "message" pads it out).
    private func eventJSON(session: String, bytes: Int) -> String {
        let head = #"{"t":100,"event":"Stop","cfg":"/p1","pid":10,"gpid":9,"payload":{"session_id":"\#(session)","cwd":"/x","message":""#
        let tail = #""}}"#
        return head + String(repeating: "x", count: bytes - head.utf8.count - tail.utf8.count) + tail
    }

    func testAStateFileThatIsALinkIsDeletedAndNeverFollowed() throws {
        let target = home + "/elsewhere.json"
        write(eventJSON(session: "a", bytes: 200), to: target)
        try fm.createSymbolicLink(atPath: paths.eventsDir + "/link.json", withDestinationPath: target)
        try fm.createSymbolicLink(atPath: paths.statusDir + "/link.json", withDestinationPath: target)

        let state = ClaudeIntegration(paths: paths).readState(now: Date())

        XCTAssertTrue(state.events.isEmpty)
        XCTAssertTrue(state.statuses.isEmpty)
        XCTAssertNil(try? fm.destinationOfSymbolicLink(atPath: paths.eventsDir + "/link.json"))
        XCTAssertNil(try? fm.destinationOfSymbolicLink(atPath: paths.statusDir + "/link.json"))
        XCTAssertTrue(fm.fileExists(atPath: target), "the link is removed, never what it points to")
    }

    func testAStateFileThatIsAPipeOrAFolderIsDeletedWithoutWaiting() throws {
        try XCTSkipIf(mkfifo(paths.eventsDir + "/pipe.json", 0o600) != 0, "could not make a named pipe here")
        XCTAssertEqual(mkfifo(paths.statusDir + "/pipe.json", 0o600), 0)
        try fm.createDirectory(atPath: paths.eventsDir + "/folder.json", withIntermediateDirectories: true)
        write(eventJSON(session: "a", bytes: 200), to: paths.eventsDir + "/a.json")

        // Before, a pipe made this read wait for ever (no writer ever comes).
        let state = ClaudeIntegration(paths: paths).readState(now: Date())

        XCTAssertEqual(state.events.map { $0.sessionId }, ["a"])
        XCTAssertFalse(fm.fileExists(atPath: paths.eventsDir + "/pipe.json"))
        XCTAssertFalse(fm.fileExists(atPath: paths.statusDir + "/pipe.json"))
        XCTAssertFalse(fm.fileExists(atPath: paths.eventsDir + "/folder.json"))
    }

    func testAStateFileOverTheLimitIsSkippedAndDeletedOnceItIsAMinuteOld() {
        let limit = ClaudeIntegration.maxStateFileBytes
        let now = Date()
        write(eventJSON(session: "edge", bytes: limit), to: paths.eventsDir + "/edge.json")
        write(eventJSON(session: "young", bytes: limit + 1), to: paths.eventsDir + "/young.json", age: 30)
        write(eventJSON(session: "old", bytes: limit + 1), to: paths.eventsDir + "/old.json", age: 120)
        write(statusJSON(session: "s", cfg: "/p1", t: now, limits: true)
                + String(repeating: " ", count: limit), to: paths.statusDir + "/big.json", age: 120)

        let integration = ClaudeIntegration(paths: paths)
        let state = integration.readState(now: now)

        XCTAssertEqual(state.events.map { $0.sessionId }, ["edge"], "exactly the limit is still read")
        XCTAssertTrue(state.statuses.isEmpty)
        XCTAssertTrue(fm.fileExists(atPath: paths.eventsDir + "/young.json"), "a young big file is only skipped")
        XCTAssertFalse(fm.fileExists(atPath: paths.eventsDir + "/old.json"))
        XCTAssertFalse(fm.fileExists(atPath: paths.statusDir + "/big.json"))
        XCTAssertEqual(integration.cachedStateFileCount, 1, "a skipped file is never kept in the cache")
    }

    func testAStateFileThatGrowsOverTheLimitDropsOutOfTheCache() throws {
        let now = Date()
        let path = paths.eventsDir + "/a.json"
        write(eventJSON(session: "a", bytes: 300), to: path)
        let integration = ClaudeIntegration(paths: paths)
        XCTAssertEqual(integration.readState(now: now).events.map { $0.sessionId }, ["a"])

        write(eventJSON(session: "a", bytes: ClaudeIntegration.maxStateFileBytes + 10), to: path)
        XCTAssertTrue(integration.readState(now: now).events.isEmpty)
        XCTAssertEqual(integration.cachedStateFileCount, 0)
    }

    func testReadPlainFileReadsOnlyPlainFilesUpToTheLimit() throws {
        let file = home + "/f.json"
        write("12345", to: file)
        XCTAssertEqual(ClaudeIntegration.readPlainFile(atPath: file, maxBytes: 5), Data("12345".utf8))
        XCTAssertNil(ClaudeIntegration.readPlainFile(atPath: file, maxBytes: 4))
        write("", to: home + "/empty.json")
        XCTAssertEqual(ClaudeIntegration.readPlainFile(atPath: home + "/empty.json", maxBytes: 4), Data())
        XCTAssertNil(ClaudeIntegration.readPlainFile(atPath: home + "/missing.json", maxBytes: 4))
        try fm.createSymbolicLink(atPath: home + "/link.json", withDestinationPath: file)
        XCTAssertNil(ClaudeIntegration.readPlainFile(atPath: home + "/link.json", maxBytes: 64))
        try fm.createDirectory(atPath: home + "/dir.json", withIntermediateDirectories: true)
        XCTAssertNil(ClaudeIntegration.readPlainFile(atPath: home + "/dir.json", maxBytes: 64))
        try XCTSkipIf(mkfifo(home + "/pipe.json", 0o600) != 0, "could not make a named pipe here")
        XCTAssertNil(ClaudeIntegration.readPlainFile(atPath: home + "/pipe.json", maxBytes: 64),
                     "a pipe is refused at once, not waited on")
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

    func testCodexReadsARolloutFileAgainOnlyWhenItChanged() throws {
        func rollout(_ used: Int) -> String {
            #"{"type":"event","payload":{"rate_limits":{"primary":{"used_percent":\#(used),"window_minutes":300,"resets_at":2000000000}}}}"#
        }
        let path = home + "/.codex/sessions/2026/10/20/a.jsonl"
        let stamp = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970) - 120)
        write(rollout(41), to: path)
        try setModified(path, stamp)
        let reader = CodexLimitsReader(paths: paths)
        XCTAssertEqual(reader.read(codexHome: home + "/.codex")?.fiveHour?.usedPercent, 41)

        // Same size and time: the kept reading (the file is not read again).
        write(rollout(42), to: path)
        try setModified(path, stamp)
        XCTAssertEqual(reader.read(codexHome: home + "/.codex")?.fiveHour?.usedPercent, 41)

        // Written again: read again.
        try setModified(path, stamp.addingTimeInterval(1))
        XCTAssertEqual(reader.read(codexHome: home + "/.codex")?.fiveHour?.usedPercent, 42)
        XCTAssertEqual(reader.cachedReadingCount, 1)

        // Another Codex folder never gets this folder's reading, and reading it keeps this folder's (the tick reads
        // two folders a minute: the running one and the active account's own).
        XCTAssertNil(reader.read(codexHome: home + "/.codex-work"))
        XCTAssertEqual(reader.cachedReadingCount, 1, "the other folder read last keeps its reading")

        // A third folder: the oldest one (~/.codex) is forgotten.
        XCTAssertNil(reader.read(codexHome: home + "/.codex-lab"))
        XCTAssertEqual(reader.cachedReadingCount, 0, "only the two folders read last keep their readings")
    }

    func testCodexKeepsTwoFoldersReadingsWhileBothAreReadInTurn() throws {
        func rollout(_ used: Int) -> String {
            #"{"type":"event","payload":{"rate_limits":{"primary":{"used_percent":\#(used),"window_minutes":300,"resets_at":2000000000}}}}"#
        }
        let stamp = Date(timeIntervalSince1970: floor(Date().timeIntervalSince1970) - 120)
        let mine = home + "/.codex/sessions/2026/10/20/a.jsonl"
        let work = home + "/.codex-work/sessions/2026/10/20/b.jsonl"
        write(rollout(41), to: mine)
        try setModified(mine, stamp)
        write(rollout(63), to: work)
        try setModified(work, stamp)
        let reader = CodexLimitsReader(paths: paths)
        XCTAssertEqual(reader.read(codexHome: home + "/.codex")?.fiveHour?.usedPercent, 41)
        XCTAssertEqual(reader.read(codexHome: home + "/.codex-work")?.fiveHour?.usedPercent, 63)
        XCTAssertEqual(reader.cachedReadingCount, 2)

        // Each folder gets its own numbers, with its own folder as `profileDir`, from the kept readings.
        let again = reader.read(codexHome: home + "/.codex")
        XCTAssertEqual(again?.fiveHour?.usedPercent, 41)
        XCTAssertEqual(again?.profileDir, home + "/.codex")
        XCTAssertEqual(reader.read(codexHome: home + "/.codex-work")?.profileDir, home + "/.codex-work")
        XCTAssertEqual(reader.cachedReadingCount, 2)
    }
}
