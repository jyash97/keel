// ShellTests.swift
// Shell.run: every git call goes through it, so these cover a fast command, a lot of output, a
// timeout, and a command whose helper keeps the output open after the command itself is stopped.
import XCTest
@testable import KeelCore

final class ShellTests: XCTestCase {
    func testAFastCommandReturnsItsOutput() {
        let result = Shell.run(executable: "/bin/echo", args: ["hello"], timeout: 10)
        XCTAssertTrue(result.ok)
        XCTAssertEqual(result.exitCode, 0)
        XCTAssertFalse(result.timedOut)
        XCTAssertEqual(result.trimmed, "hello")
    }

    func testAFailingCommandKeepsItsExitCode() {
        let result = Shell.run(executable: "/bin/sh", args: ["-c", "exit 3"], timeout: 10)
        XCTAssertEqual(result.exitCode, 3)
        XCTAssertFalse(result.ok)
        XCTAssertFalse(result.timedOut)
    }

    func testAMissingProgramIsNotARun() {
        let result = Shell.run(executable: "/nonexistent/tend-test-program", args: [], timeout: 5)
        XCTAssertEqual(result.exitCode, -1)
        XCTAssertFalse(result.ok)
    }

    func testMoreOutputThanAPipeHoldsDoesNotBlock() {
        // 200 000 bytes: well over the 64 KB a pipe holds, so the child must be read while it runs.
        let result = Shell.run(executable: "/bin/sh",
                               args: ["-c", "i=0; while [ $i -lt 2000 ]; do printf '%0100d\\n' $i; i=$((i+1)); done"],
                               timeout: 30)
        XCTAssertTrue(result.ok)
        XCTAssertEqual(result.stdout.utf8.count, 2000 * 101)
    }

    func testErrorOutputIsDroppedUnlessAsked() {
        let command = "echo out; echo err 1>&2"
        let plain = Shell.run(executable: "/bin/sh", args: ["-c", command], timeout: 10)
        XCTAssertEqual(plain.trimmed, "out")
        let merged = Shell.run(executable: "/bin/sh", args: ["-c", command], timeout: 10, mergeStderr: true)
        XCTAssertTrue(merged.stdout.contains("out"))
        XCTAssertTrue(merged.stdout.contains("err"))
    }

    func testACommandThatRunsTooLongIsStopped() {
        let started = Date()
        let result = Shell.run(executable: "/bin/sleep", args: ["30"], timeout: 1)
        XCTAssertTrue(result.timedOut)
        XCTAssertFalse(result.ok)
        // Normally about 1 s; the bound is generous (a CI runner can stall) and only catches waiting out the 30 s.
        XCTAssertLessThan(Date().timeIntervalSince(started), 20)
    }

    func testACommandThatIgnoresTheFirstStopIsForcedToEnd() {
        // The shell ignores SIGTERM; only the hard stop a second later ends it.
        let started = Date()
        let result = Shell.run(executable: "/bin/sh", args: ["-c", "trap '' TERM; sleep 30; sleep 30"], timeout: 1)
        XCTAssertTrue(result.timedOut)
        XCTAssertLessThan(Date().timeIntervalSince(started), 20, "about 2 s, not the 30 s of the sleeps")
    }

    func testAHelperHoldingTheOutputOpenDoesNotBlockTheCaller() {
        // `sh` is stopped at the timeout, but its two sleeps keep the output pipe open for 30 s.
        // The caller must be released a few seconds after the timeout, not after 30 s.
        let started = Date()
        let result = Shell.run(executable: "/bin/sh", args: ["-c", "sleep 30 & sleep 30"], timeout: 1)
        XCTAssertTrue(result.timedOut)
        XCTAssertLessThan(Date().timeIntervalSince(started), 20, "about 3 s, not the 30 s of the sleeps")
    }
}
