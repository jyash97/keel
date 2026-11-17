// LidModeServiceTests.swift
// Unit tests for the no-admin readers in LidModeService: the watchdog's pid file and its heartbeat.
// They write small files into a temporary folder; nothing runs `ps` or `pmset`.
import XCTest
@testable import KeelCore

final class LidModeServiceTests: XCTestCase {
    private var folder = ""

    override func setUp() {
        super.setUp()
        folder = NSTemporaryDirectory() + "tend-lid-service-" + UUID().uuidString
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: nil)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(atPath: folder)
        super.tearDown()
    }

    /// Writes a pid file whose modification time is `age` seconds before `now`.
    private func pidFile(_ content: String, age: TimeInterval, now: Date) -> String {
        let path = folder + "/pid"
        try? content.write(toFile: path, atomically: true, encoding: .utf8)
        let modified = now.addingTimeInterval(-age)
        try? FileManager.default.setAttributes([FileAttributeKey.modificationDate: modified], ofItemAtPath: path)
        return path
    }

    /// A reader that looks at one file only (the real pre-v0.9.0 pid file of this Mac is not consulted).
    private func isolatedReader(_ file: String) -> PmsetReader {
        PmsetReader(pidFile: file, legacyPidFile: "")
    }

    func testALiveProcessWithAFreshHeartbeatIsAlive() {
        let now = Date()
        let path = pidFile("\(getpid())\n", age: 5, now: now)
        XCTAssertTrue(isolatedReader(path).watchdogIsAlive(now: now))
    }

    func testAHeartbeatOlderThanSeventyFiveSecondsIsNotAlive() {
        let now = Date()
        let stale = pidFile("\(getpid())\n", age: 76, now: now)
        XCTAssertFalse(isolatedReader(stale).watchdogIsAlive(now: now))
        let edge = pidFile("\(getpid())\n", age: 74, now: now)
        XCTAssertTrue(isolatedReader(edge).watchdogIsAlive(now: now))
        XCTAssertEqual(PmsetReader.heartbeatSeconds, 75)
    }

    func testADeadProcessIsNotAliveEvenWithAFreshHeartbeat() {
        let now = Date()
        // No process has this pid (it is above the largest pid macOS hands out).
        let path = pidFile("4000000\n", age: 1, now: now)
        XCTAssertFalse(isolatedReader(path).watchdogIsAlive(now: now))
    }

    func testAMissingOrBrokenPidFileIsNotAlive() {
        let now = Date()
        XCTAssertFalse(isolatedReader(folder + "/missing").watchdogIsAlive(now: now))
        XCTAssertFalse(isolatedReader(pidFile("", age: 1, now: now)).watchdogIsAlive(now: now))
        XCTAssertFalse(isolatedReader(pidFile("not a pid\n", age: 1, now: now)).watchdogIsAlive(now: now))
        XCTAssertFalse(isolatedReader(pidFile("1\n", age: 1, now: now)).watchdogIsAlive(now: now))
        XCTAssertFalse(isolatedReader(pidFile("-5\n", age: 1, now: now)).watchdogIsAlive(now: now))
    }

    func testTheProtocolMethodReadsTheSameFile() {
        let path = pidFile("\(getpid())\n", age: 0, now: Date())
        let reader: SleepStatusReading = isolatedReader(path)
        XCTAssertTrue(reader.watchdogAlive())
    }

    func testTheRequestFileIsCreatedWithPrivatePermissionsAndRemoved() {
        let file = LidRequestFile(path: folder + "/lid-awake/request")
        XCTAssertFalse(file.exists())
        XCTAssertTrue(file.create(now: Date()))
        XCTAssertTrue(file.exists())
        let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
        let mode = (attributes?[FileAttributeKey.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(mode, 0o600)
        file.remove()
        XCTAssertFalse(file.exists())
        file.remove()   // already gone: nothing happens
    }

    // MARK: - The pid file of a watchdog Tend started (before v0.9.0)

    func testALiveWatchdogOfAnOlderTendCounts() {
        let now = Date()
        let old = pidFile("\(getpid())\n", age: 5, now: now)
        let reader = PmsetReader(pidFile: folder + "/missing", legacyPidFile: old)
        XCTAssertTrue(reader.watchdogIsAlive(now: now))
    }

    func testAStaleOrMissingOldPidFileDoesNotCount() {
        let now = Date()
        let stale = pidFile("\(getpid())\n", age: 200, now: now)
        XCTAssertFalse(PmsetReader(pidFile: folder + "/missing", legacyPidFile: stale).watchdogIsAlive(now: now))
        XCTAssertFalse(PmsetReader(pidFile: folder + "/missing", legacyPidFile: folder + "/none").watchdogIsAlive(now: now))
    }

    func testTheDefaultOldPidFileIsTheOneTheOldScriptWrote() {
        XCTAssertEqual(LidModeCommand.legacyPidFilePath, "/var/run/tend-lid-awake.pid")
        XCTAssertEqual(LidModeCommand.legacyRestorePlistPath, "/Library/LaunchDaemons/app.tend.lid-restore.plist")
    }
}
