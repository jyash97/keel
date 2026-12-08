// CodexServiceRoutingTests.swift
// Unit tests for CodexServiceRouting: a terminal Codex session is paired only with the conversations of the terminal
// daemon (`codex app-server --listen unix://`) of its CODEX_HOME, never with the chats of a server that an editor
// extension (Codex for Cursor) or an app started over stdio, even when that server is older. A home without a
// daemon keeps the old behaviour.
import XCTest
@testable import KeelCore

private let base: UInt64 = 1_800_000_000
private let defaultHome = "/Users/me/.codex"

private func at(_ offset: Double) -> Date {
    Date(timeIntervalSince1970: Double(base) + offset)
}

final class CodexServiceRoutingTests: XCTestCase {
    private func service(_ pid: Int32, start: Double, daemon: Bool, home: String? = nil) -> CodexServiceUsage {
        CodexServiceUsage(pid: pid, startSec: base + UInt64(start), bytes: 0, childCount: 0, mcpCount: 0,
                          remoteControl: false, codexHome: home, commandKeys: [ProcKey(pid: pid + 1, startSec: 1)],
                          isDaemon: daemon)
    }

    private func thread(_ id: String, cwd: String = "/w/app", started: Double) -> CodexThreadFile {
        CodexThreadFile(path: defaultHome + "/sessions/2026/12/08/rollout-\(id).jsonl", threadId: id, cwd: cwd,
                        startedAt: at(started), modified: at(started + 5))
    }

    private func terminal(_ pid: Int32, start: Double, home: String? = nil) -> CodexRoutedClient {
        CodexRoutedClient(client: CodexClient(key: ProcKey(pid: pid, startSec: base + UInt64(start)), cwd: "/w/app"),
                          codexHome: home)
    }

    /// Cursor's extension server (stdio) started first and holds a chat in the same folder, created right when the
    /// terminal session started; the newer daemon holds the terminal session's own conversation.
    private func cursorThenDaemon() -> (services: [CodexServiceUsage], threads: [Int32: [CodexThreadFile]],
                                        extChat: CodexThreadFile, own: CodexThreadFile) {
        let ext = service(10, start: 0, daemon: false)
        let daemon = service(20, start: 50, daemon: true, home: defaultHome + "/")
        let extChat = thread("ext", started: 100)   // the closest to the session's start: would win if offered
        let own = thread("own", started: 102)
        return ([ext, daemon], [10: [extChat], 20: [own]], extChat, own)
    }

    func testATerminalSessionIsPairedWithTheDaemonNotTheOlderExtensionServer() {
        let setup = cursorThenDaemon()
        let session = terminal(30, start: 100)
        let routing = CodexServiceRouting.route(clients: [session], services: setup.services, threads: setup.threads,
                                                previous: [:], claimed: [], defaultHome: defaultHome)
        XCTAssertEqual(routing.assignments[session.client.key]?.threadId, "own")
        XCTAssertEqual(routing.assignments[session.client.key]?.confidence, .anchored)
        XCTAssertEqual(routing.serviceOf[session.client.key]?.pid, 20)
        XCTAssertFalse(routing.assignments.values.contains { $0.path == setup.extChat.path })
        // A session without CODEX_HOME and a daemon with "~/.codex/" are the same home.
        XCTAssertEqual(routing.daemonHomes, [defaultHome])
        XCTAssertEqual(routing.heldOutsideDaemons, [setup.extChat.path])
    }

    func testAnExtensionChatIsNeverAssignedEvenWhenItIsTheOnlyConversation() {
        let setup = cursorThenDaemon()
        let session = terminal(30, start: 100)
        // The daemon holds nothing yet: the session waits rather than take the extension's chat.
        let routing = CodexServiceRouting.route(clients: [session], services: setup.services,
                                                threads: [10: [setup.extChat], 20: []],
                                                previous: [:], claimed: [], defaultHome: defaultHome)
        XCTAssertNil(routing.assignments[session.client.key])
        // A pairing from before (the old rule gave the extension's chat away) is not kept.
        let stale = [session.client.key: CodexAssignment(path: setup.extChat.path, threadId: "ext", confidence: .anchored)]
        let again = CodexServiceRouting.route(clients: [session], services: setup.services, threads: setup.threads,
                                              previous: stale, claimed: [], defaultHome: defaultHome)
        XCTAssertEqual(again.assignments[session.client.key]?.threadId, "own")
    }

    func testAHomeWithoutADaemonKeepsTheOldRule() {
        // Only the extension's server runs: its conversations are offered as before, and there is no daemon home.
        let ext = service(10, start: 0, daemon: false)
        let chat = thread("ext", started: 100)
        let session = terminal(30, start: 100)
        let routing = CodexServiceRouting.route(clients: [session], services: [ext], threads: [10: [chat]],
                                                previous: [:], claimed: [], defaultHome: defaultHome)
        XCTAssertEqual(routing.assignments[session.client.key]?.threadId, "ext")
        XCTAssertEqual(routing.serviceOf[session.client.key]?.pid, 10)
        XCTAssertTrue(routing.daemonHomes.isEmpty)
    }

    func testEachHomeIsRoutedToItsOwnDaemon() {
        let work = "/Users/me/.codex-work"
        let personalDaemon = service(10, start: 0, daemon: true)
        let workDaemon = service(20, start: 10, daemon: true, home: work)
        let workExt = service(40, start: 5, daemon: false, home: work)
        let all = [personalDaemon, workDaemon, workExt]
        XCTAssertEqual(CodexServiceRouting.servicesServing(home: nil, services: all, defaultHome: defaultHome).map { $0.pid },
                       [10])
        XCTAssertEqual(CodexServiceRouting.servicesServing(home: work + "/", services: all, defaultHome: defaultHome)
                           .map { $0.pid }, [20])
        XCTAssertTrue(CodexServiceRouting.servicesServing(home: "/elsewhere", services: all, defaultHome: defaultHome)
                          .isEmpty)
        XCTAssertEqual(CodexServiceRouting.daemonHomes(services: all, defaultHome: defaultHome), [defaultHome, work])
    }

    func testHomeKeys() {
        XCTAssertEqual(CodexServiceRouting.homeKey(nil, defaultHome: defaultHome), defaultHome)
        XCTAssertEqual(CodexServiceRouting.homeKey("", defaultHome: defaultHome), defaultHome)
        XCTAssertEqual(CodexServiceRouting.homeKey("/a/b//", defaultHome: defaultHome), "/a/b")
        XCTAssertEqual(CodexServiceRouting.homeKey("/", defaultHome: defaultHome), "/")
    }
}
