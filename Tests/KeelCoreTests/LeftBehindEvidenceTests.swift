// LeftBehindEvidenceTests.swift
// Editor chats left behind, the second round (Sources/KeelCore/Leftovers): the conversation id and the spare-worker
// signature read from the full arguments (EditorChatArgs), the transcript's modification time (TranscriptClock, with a
// fake file system), two copies of one chat (the older one certain, the newest kept), a spare worker, a transcript that
// makes a chat likely right after Keel started (and the old rule without one), the busy marks, the opt-in automatic stop
// (LeftBehindAutoStop: only certain chats quiet for 10 minutes, never held, Working or terminal ones), the new Config
// key and the new words.
import XCTest
@testable import KeelCore

private let mb: UInt64 = 1_048_576
private let minute: TimeInterval = 60
private let hour: TimeInterval = 3_600
private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
private let idA = "0199a213-81c0-7800-8aa1-bbab2a035a53"
private let idB = "7c1e2f30-0d4b-4a7e-9a51-3f1d2c4b5a69"

private func cursor() -> SessionHost {
    SessionHost(name: "Cursor", bundleIds: ["com.todesktop.230313mzl4w4u92"], kind: .editor, surface: .chatPanel,
                isKnown: true, fromExtension: true)
}

/// One editor chat. `ppid` 1 means the editor let go of it. `ageHours`: how long ago it started.
private func chat(_ pid: Int32, id: String? = nil, spare: Bool = false, host: SessionHost? = cursor(),
                  ppid: Int32 = 50, tty: Bool = false, cwd: String = "/Users/me/dunder",
                  status: SessionStatus = .idle, ageHours: Double = 13, megabytes: UInt64 = 200) -> AgentSession {
    let start = UInt64(t0.timeIntervalSince1970 - ageHours * hour)
    let root = ProcMember(pid: pid, ppid: ppid, parentName: "Code Helper", startSec: start, name: "claude",
                          shortCommand: "claude", footprint: megabytes * mb, cpuPercent: 0, uptimeSeconds: 0,
                          tag: .agent, isSessionRoot: true)
    var s = AgentSession(pid: pid, startSec: start, kind: .claudeCode, cwd: cwd, configDir: nil,
                         rootBytes: megabytes * mb, totalBytes: megabytes * mb, cpuPercent: 0, mcpChildren: [],
                         helperCount: 0, helperBytes: 0, status: status, members: [root], host: host?.name)
    s.hostInfo = host
    s.rootPpid = ppid
    s.rootHasTTY = tty
    s.sdkDriven = !tty
    s.claudeSessionId = id
    s.spareWorker = spare
    return s
}

/// Runs the rules. `quiet` (the quiet clock), `events`, `transcripts` and `busy` are keyed by pid; a missing quiet time
/// means "not idle".
private func judge(_ sessions: [AgentSession], quiet: [Int32: TimeInterval], events: [Int32: Date] = [:],
                   transcripts: [Int32: Date] = [:], busy: [Int32: Date] = [:],
                   held: Set<String> = []) -> [LeftBehindSession] {
    LeftBehindRules.judge(sessions: sessions, quietSeconds: { quiet[$0.pid] }, lastEventAt: { events[$0.pid] },
                          now: t0, held: held, transcriptModifiedAt: { transcripts[$0.pid] },
                          lastBusyAt: { busy[$0.pid] })
}

// MARK: - The arguments

final class EditorChatArgsTests: XCTestCase {
    private let binary = "/Users/me/.cursor/extensions/anthropic.claude-code-2.1.3/resources/native-binary/claude"

    func testSessionIdInBothSpellings() {
        let joined = [binary, "--output-format", "stream-json", "--verbose", "--input-format", "stream-json",
                      "--resume=" + idA, "--replay-user-messages"]
        XCTAssertEqual(EditorChatArgs.sessionId(args: joined), idA)
        let apart = [binary, "--output-format", "stream-json", "--resume", idA, "--replay-user-messages"]
        XCTAssertEqual(EditorChatArgs.sessionId(args: apart), idA)
        // A new chat has none.
        XCTAssertNil(EditorChatArgs.sessionId(args: [binary, "--output-format", "stream-json"]))
        // --session-id names it too.
        XCTAssertEqual(EditorChatArgs.sessionId(args: [binary, "--session-id=" + idB]), idB)
    }

    func testSessionIdRejectsJunkAndPaths() {
        for value in ["../../etc/passwd", "/tmp/x", "abc", "--verbose", "zzzzzzzz-zzzz", "--------",
                      String(repeating: "a", count: 65), idA + "/../x", "0199a213.jsonl"] {
            XCTAssertNil(EditorChatArgs.sessionId(args: [binary, "--resume=" + value]), value)
            XCTAssertNil(EditorChatArgs.sessionId(args: [binary, "--resume", value]), value)
        }
        // A bare --resume (the picker) followed by another flag.
        XCTAssertNil(EditorChatArgs.sessionId(args: [binary, "--resume", "--verbose"]))
        // The program itself is never read as a value.
        XCTAssertNil(EditorChatArgs.sessionId(args: [idA]))
        XCTAssertTrue(EditorChatArgs.isSessionId("deadbeef"))
        XCTAssertTrue(EditorChatArgs.isSessionId(String(repeating: "a", count: 64)))
        XCTAssertFalse(EditorChatArgs.isSessionId("deadbee"))
    }

    func testAForkIsNotTheResumedConversation() {
        XCTAssertNil(EditorChatArgs.sessionId(args: [binary, "--resume", idA, "--fork-session"]))
        XCTAssertEqual(EditorChatArgs.sessionId(args: [binary, "--resume", idA, "--fork-session", "--session-id", idB]),
                       idB)
    }

    func testSpareWorkerSignature() {
        let spare = [binary, "--output-format", "stream-json", "--model", "default", "--max-thinking-tokens", "0",
                     "--input-format", "stream-json"]
        XCTAssertTrue(EditorChatArgs.isSpareWorker(args: spare))
        XCTAssertTrue(EditorChatArgs.isSpareWorker(args: [binary, "--model=default", "--max-thinking-tokens=0"]))
        // With a conversation it is a chat, not a spare.
        XCTAssertFalse(EditorChatArgs.isSpareWorker(args: spare + ["--resume", idA]))
        // Only one half of the signature.
        XCTAssertFalse(EditorChatArgs.isSpareWorker(args: [binary, "--model", "default"]))
        XCTAssertFalse(EditorChatArgs.isSpareWorker(args: [binary, "--model", "default", "--max-thinking-tokens",
                                                           "1000"]))
        XCTAssertFalse(EditorChatArgs.isSpareWorker(args: [binary, "--model", "opus", "--max-thinking-tokens", "0"]))
    }

    func testReportBuilderCarriesTheFieldsToTheSession() {
        let procs = [
            ProcInfo(pid: 100, ppid: 50, startSec: 1, name: "claude", path: binary, footprint: 1, cpuPercent: 0,
                     kind: .claudeCode, command: "claude", cwd: "/Users/me/api", sdkDriven: true,
                     claudeSessionId: idA),
            ProcInfo(pid: 101, ppid: 50, startSec: 2, name: "claude", path: binary, footprint: 1, cpuPercent: 0,
                     kind: .claudeCode, command: "claude", cwd: "/Users/me/api", sdkDriven: true, spareWorker: true),
            ProcInfo(pid: 50, ppid: 1, startSec: 1, name: "Cursor Helper (Plugin)", path: "/Applications/Cursor.app/x",
                     footprint: 1, cpuPercent: 0, kind: .other, command: "Cursor Helper")
        ]
        let agents = ReportBuilder.build(procs: procs, now: Date()).agents
        XCTAssertEqual(agents.first { $0.pid == 100 }?.claudeSessionId, idA)
        XCTAssertEqual(agents.first { $0.pid == 100 }?.spareWorker, false)
        XCTAssertNil(agents.first { $0.pid == 101 }?.claudeSessionId)
        XCTAssertEqual(agents.first { $0.pid == 101 }?.spareWorker, true)
    }
}

// MARK: - The transcript's time

/// A file system in memory that counts the calls. The closures hold it strongly (no cycle: it never holds them), so a
/// test that stops using `files` after building the clock cannot see it freed under an `unowned` reference.
private final class FakeFiles {
    var times: [String: Date] = [:]
    var folders: [String: [String]] = [:]
    var stats = 0
    var listings = 0

    var fileSystem: TranscriptClock.FileSystem {
        TranscriptClock.FileSystem(
            modified: { path in
                self.stats += 1
                return self.times[path]
            },
            names: { path in
                self.listings += 1
                return self.folders[path] ?? []
            })
    }
}

final class TranscriptClockTests: XCTestCase {
    private let config = "/Users/me/.claude"

    func testFindsTheEncodedFolderAndStatsAgainAtMostOnceAMinute() {
        let files = FakeFiles()
        let path = "/Users/me/.claude/projects/-Users-me-my-app/" + idA + ".jsonl"
        files.times[path] = t0.addingTimeInterval(-5 * hour)
        let clock = TranscriptClock(fileSystem: files.fileSystem)
        XCTAssertEqual(clock.modifiedAt(sessionId: idA, configDir: config + "/", cwd: "/Users/me/my.app", now: t0),
                       t0.addingTimeInterval(-5 * hour))
        XCTAssertEqual(files.listings, 0)
        let statsAfterFirst = files.stats
        // Within a minute: the cached time, no stat.
        files.times[path] = t0
        XCTAssertEqual(clock.modifiedAt(sessionId: idA, configDir: config, cwd: "/Users/me/my.app",
                                        now: t0.addingTimeInterval(30)), t0.addingTimeInterval(-5 * hour))
        XCTAssertEqual(files.stats, statsAfterFirst)
        // A minute later: one stat of the known path.
        XCTAssertEqual(clock.modifiedAt(sessionId: idA, configDir: config, cwd: "/Users/me/my.app",
                                        now: t0.addingTimeInterval(61)), t0)
        XCTAssertEqual(files.stats, statsAfterFirst + 1)
    }

    func testSearchesTheProjectFoldersWhenTheEncodedOneMisses() {
        let files = FakeFiles()
        files.folders["/Users/me/.claude/projects"] = ["-Users-me-other", "-Users-me-dunder", ".DS_Store"]
        files.times["/Users/me/.claude/projects/-Users-me-other/" + idA + ".jsonl"] = t0.addingTimeInterval(-hour)
        let clock = TranscriptClock(fileSystem: files.fileSystem)
        XCTAssertEqual(clock.modifiedAt(sessionId: idA, configDir: config, cwd: "/Users/me/dunder", now: t0),
                       t0.addingTimeInterval(-hour))
        XCTAssertEqual(files.listings, 1)
        // Another id within 5 minutes: the listing is reused.
        XCTAssertNil(clock.modifiedAt(sessionId: idB, configDir: config, cwd: "/Users/me/dunder",
                                      now: t0.addingTimeInterval(10)))
        XCTAssertEqual(files.listings, 1)
        // A missing id is not looked for in every folder again for 5 minutes (only the encoded path, once a minute).
        let stats = files.stats
        XCTAssertNil(clock.modifiedAt(sessionId: idB, configDir: config, cwd: "/Users/me/dunder",
                                      now: t0.addingTimeInterval(80)))
        XCTAssertEqual(files.stats, stats + 1)
        XCTAssertEqual(files.listings, 1)
        // After 5 minutes it lists and looks again.
        XCTAssertNil(clock.modifiedAt(sessionId: idB, configDir: config, cwd: "/Users/me/dunder",
                                      now: t0.addingTimeInterval(400)))
        XCTAssertEqual(files.listings, 2)
    }

    func testNeverBuildsAPathFromJunk() {
        let files = FakeFiles()
        let clock = TranscriptClock(fileSystem: files.fileSystem)
        XCTAssertNil(clock.modifiedAt(sessionId: "../../etc", configDir: config, cwd: "/x", now: t0))
        XCTAssertNil(clock.modifiedAt(sessionId: idA, configDir: "relative/.claude", cwd: "/x", now: t0))
        XCTAssertNil(clock.modifiedAt(sessionId: idA, configDir: "~/.claude", cwd: "/x", now: t0))
        XCTAssertEqual(files.stats, 0)
        XCTAssertEqual(files.listings, 0)
    }

    func testEncodedFoldersAndPruning() {
        XCTAssertEqual(TranscriptClock.encodedFolders("/Users/me/my.app"), ["-Users-me-my-app"])
        XCTAssertEqual(TranscriptClock.encodedFolders("/Users/me/my_app"), ["-Users-me-my_app", "-Users-me-my-app"])
        XCTAssertEqual(TranscriptClock.encodedFolders(nil), [])
        let files = FakeFiles()
        let clock = TranscriptClock(fileSystem: files.fileSystem)
        _ = clock.modifiedAt(sessionId: idA, configDir: config, cwd: "/a", now: t0)
        _ = clock.modifiedAt(sessionId: idB, configDir: config, cwd: "/b", now: t0)
        XCTAssertEqual(clock.trackedCount, 2)
        clock.prune(keepingIds: [idB], now: t0)
        XCTAssertEqual(clock.trackedCount, 1)
    }
}

// MARK: - The rules

final class LeftBehindEvidenceTests: XCTestCase {

    // MARK: Two copies of one chat

    func testTheOlderCopyIsCertainAndTheNewestIsKept() {
        // Keel just started: every quiet clock reads 1 minute. The older copy started 13 h ago and was never seen busy.
        let older = chat(10, id: idA, ageHours: 13)
        let newer = chat(11, id: idA.uppercased(), ageHours: 3)
        let found = judge([older, newer], quiet: [10: minute, 11: minute],
                          transcripts: [10: t0.addingTimeInterval(-minute), 11: t0.addingTimeInterval(-minute)])
        XCTAssertEqual(found.map { $0.pid }, [10])
        XCTAssertEqual(found.first?.certainty, .replaced)
        // Its quiet time ignores the shared transcript (the newer copy writes it): since its start.
        XCTAssertEqual(found.first?.quietSeconds, Int(13 * hour))
    }

    func testThreeCopiesLeaveTheTwoOlderOnes() {
        let copies = [chat(10, id: idA, ageHours: 13), chat(11, id: idA, ageHours: 8), chat(12, id: idA, ageHours: 2)]
        let found = judge(copies, quiet: [10: minute, 11: minute, 12: minute])
        XCTAssertEqual(found.map { $0.pid }, [10, 11])
        XCTAssertEqual(Set(found.map { $0.certainty }), [.replaced])
    }

    func testAnOlderCopyThatIsBusyWorkingOrHeldWaits() {
        let older = chat(10, id: idA, ageHours: 13)
        let newer = chat(11, id: idA, ageHours: 3)
        // Seen busy 5 minutes ago: not quiet for 10 minutes yet.
        XCTAssertTrue(judge([older, newer], quiet: [10: 5 * minute, 11: minute],
                            busy: [10: t0.addingTimeInterval(-5 * minute)]).isEmpty)
        // Working.
        let working = chat(10, id: idA, status: .working, ageHours: 13)
        XCTAssertTrue(judge([working, newer], quiet: [11: minute]).isEmpty)
        // Held by Keel.
        XCTAssertTrue(judge([older, newer], quiet: [10: minute, 11: minute], held: [older.sessionKey]).isEmpty)
        // Different conversations are not copies.
        XCTAssertTrue(judge([older, chat(11, id: idB, ageHours: 3)], quiet: [10: minute, 11: minute]).isEmpty)
    }

    func testANewerCopyTheEditorLetGoOfNeverReplacesTheOneItHolds() {
        // A second window opened the same conversation and closed: its copy is newer, but the editor let go of it.
        let held = chat(10, id: idA, ageHours: 13)
        let closed = chat(11, id: idA, ppid: 1, ageHours: 3)
        let found = judge([held, closed], quiet: [10: minute, 11: minute])
        XCTAssertEqual(found.map { $0.pid }, [11])
        XCTAssertEqual(found.first?.certainty, .replaced)
        // Copies in two editors are not copies of each other.
        let vsCode = SessionHost(name: "VS Code", kind: .editor, surface: .chatPanel, isKnown: true, fromExtension: true)
        XCTAssertTrue(judge([held, chat(11, id: idA, host: vsCode, ageHours: 3)], quiet: [10: minute, 11: minute])
            .isEmpty)
    }

    // MARK: A spare worker

    func testAnOlderSpareWorkerIsCertainAndTheNewestSpareIsKept() {
        let old = chat(10, spare: true, ageHours: 1)
        let fresh = chat(11, spare: true, ageHours: 0.5)
        let found = judge([old, fresh], quiet: [10: minute, 11: minute])
        XCTAssertEqual(found.map { $0.pid }, [10])
        XCTAssertEqual(found.first?.certainty, .spareWorker)
        XCTAssertEqual(found.first?.quietSeconds, Int(hour))
    }

    func testASpareWorkerThatSentAnEventOrIsYoungIsNotOne() {
        let old = chat(10, spare: true, ageHours: 1)
        let fresh = chat(11, spare: true, ageHours: 0.5)
        // A hook event means it was used: judged like any chat (1 minute of quiet, nothing).
        XCTAssertTrue(judge([old, fresh], quiet: [10: minute, 11: minute],
                            events: [10: t0.addingTimeInterval(-50 * minute)]).isEmpty)
        // Started 5 minutes ago (a newer spare, started a minute ago, is the one kept).
        let newest = chat(11, spare: true, ageHours: 1.0 / 60)
        XCTAssertTrue(judge([chat(10, spare: true, ageHours: 5.0 / 60), newest], quiet: [10: minute, 11: minute])
            .isEmpty)
        // One the editor let go of is certain even when it is the only one, from its start.
        let gone = judge([chat(12, spare: true, ppid: 1, ageHours: 1)], quiet: [12: minute])
        XCTAssertEqual(gone.map { $0.certainty }, [.ownerGone])
        XCTAssertEqual(gone.first?.quietSeconds, Int(hour))
    }

    // MARK: The transcript's time

    func testATranscriptMakesAChatLikelyRightAfterKeelStarted() {
        // Keel started a minute ago. Chat 10 last wrote its transcript 5 hours ago; chat 11 was used a minute ago.
        let quiet: [Int32: TimeInterval] = [10: minute, 11: minute]
        let sessions = [chat(10, id: idA, ageHours: 13), chat(11, id: idB, ageHours: 3)]
        let transcripts: [Int32: Date] = [10: t0.addingTimeInterval(-5 * hour), 11: t0.addingTimeInterval(-minute)]
        let found = judge(sessions, quiet: quiet, transcripts: transcripts)
        XCTAssertEqual(found.map { $0.pid }, [10])
        XCTAssertEqual(found.first?.certainty, .likely)
        XCTAssertEqual(found.first?.quietSeconds, Int(5 * hour))
        // Without the transcript: today's rule, nothing yet.
        XCTAssertTrue(judge(sessions, quiet: quiet).isEmpty)
    }

    func testOldProcessAndOldTranscriptAreQuietThatLong() {
        // Started 3 h ago, transcript 2.5 h ago: quiet 2.5 h, though Keel started a minute ago and no event is known.
        let sessions = [chat(10, id: idA, ageHours: 3), chat(11, id: idB, ageHours: 1)]
        let found = judge(sessions, quiet: [10: minute, 11: minute],
                          transcripts: [10: t0.addingTimeInterval(-2.5 * hour), 11: t0])
        XCTAssertEqual(found.map { $0.quietSeconds }, [Int(2.5 * hour)])
    }

    func testRecentSignsOfLifeWinOverAnOldTranscript() {
        let sessions = [chat(10, id: idA, ageHours: 13), chat(11, id: idB, ageHours: 3)]
        let old: [Int32: Date] = [10: t0.addingTimeInterval(-5 * hour), 11: t0]
        // Written 30 minutes ago.
        XCTAssertTrue(judge(sessions, quiet: [10: minute, 11: minute],
                            transcripts: [10: t0.addingTimeInterval(-30 * minute), 11: t0]).isEmpty)
        // Busy 10 minutes ago.
        XCTAssertTrue(judge(sessions, quiet: [10: minute, 11: minute], transcripts: old,
                            busy: [10: t0.addingTimeInterval(-10 * minute)]).isEmpty)
        // A hook event an hour ago.
        XCTAssertTrue(judge(sessions, quiet: [10: minute, 11: minute], events: [10: t0.addingTimeInterval(-hour)],
                            transcripts: old).isEmpty)
        // Not idle at all (no quiet time): never judged.
        XCTAssertTrue(judge(sessions, quiet: [11: minute], transcripts: old).isEmpty)
    }

    func testTheOnlyChatOfItsFolderIsStillKeptWithATranscript() {
        XCTAssertTrue(judge([chat(10, id: idA)], quiet: [10: minute],
                            transcripts: [10: t0.addingTimeInterval(-10 * hour)]).isEmpty)
    }

    // MARK: Busy marks

    func testBusyMarksOnlyForEditorChatsSeenBusy() {
        var busy = chat(10)
        busy.workCpuPercent = 5
        let quiet = chat(11)
        let working = chat(12, status: .working)
        let terminal = chat(13, host: SessionHost(name: "iTerm2", kind: .terminal, surface: .terminal, isKnown: true),
                            tty: true)
        var terminalBusy = terminal
        terminalBusy.workCpuPercent = 50
        let earlier = t0.addingTimeInterval(-hour)
        let marks = LeftBehindRules.updateBusyMarks(previous: [quiet.sessionKey: earlier, "gone:1": earlier],
                                                    sessions: [busy, quiet, working, terminalBusy], now: t0)
        XCTAssertEqual(marks[busy.sessionKey], t0)
        XCTAssertEqual(marks[quiet.sessionKey], earlier)
        XCTAssertEqual(marks[working.sessionKey], t0)
        XCTAssertNil(marks[terminalBusy.sessionKey])
        XCTAssertNil(marks["gone:1"])
        // A chat never seen busy has no mark (the time Keel started is no sign of life).
        XCTAssertNil(LeftBehindRules.updateBusyMarks(previous: [:], sessions: [quiet], now: t0)[quiet.sessionKey])
    }
}

// MARK: - Stopping automatically

final class LeftBehindAutoStopTests: XCTestCase {

    func testOnlyCertainChatsQuietForTenMinutesNeverHeldWorkingOrTerminal() {
        let gone = chat(10, ppid: 1, ageHours: 2)
        let goneJustNow = chat(11, ppid: 1, ageHours: 2, megabytes: 100)
        let held = chat(12, ppid: 1, ageHours: 2)
        let working = chat(13, ppid: 1, status: .working, ageHours: 2)
        let terminal = chat(14, host: SessionHost(name: "iTerm2", kind: .terminal, surface: .terminal, isKnown: true),
                            ppid: 1, tty: true, ageHours: 2)
        // Two chats of one folder: 15 is likely (quiet 12 h), 16 the open tab.
        let likely = chat(15, cwd: "/Users/me/api")
        let open = chat(16, cwd: "/Users/me/api", ageHours: 3)
        let quiet: [Int32: TimeInterval] = [10: 15 * minute, 11: 5 * minute, 12: hour, 14: hour, 15: 12 * hour,
                                            16: minute]
        let judged = judge([gone, goneJustNow, held, working, terminal, likely, open], quiet: quiet,
                           events: [15: t0.addingTimeInterval(-12 * hour)], held: [held.sessionKey])
        XCTAssertEqual(Set(judged.map { $0.pid }), [10, 15])
        let picked = LeftBehindAutoStop.select(judged, tried: [])
        XCTAssertEqual(picked.map { $0.pid }, [10])
        // Tried once: never again.
        XCTAssertTrue(LeftBehindAutoStop.select(judged, tried: [gone.sessionKey]).isEmpty)
    }

    func testSelectionChecksQuietAndCertaintyItself() {
        func left(_ pid: Int32, _ certainty: LeftBehindCertainty, quiet: TimeInterval) -> LeftBehindSession {
            LeftBehindSession(key: "\(pid):1", pid: pid, startSec: 1, kind: .claudeCode, host: "Cursor", cwd: nil,
                              folderName: "x", certainty: certainty, quietSeconds: Int(quiet), bytes: mb,
                              targets: [StopTarget(pid: pid, startSec: 1, name: "claude", footprint: mb, detail: "")])
        }
        let chats = [left(1, .ownerGone, quiet: 10 * minute), left(2, .replaced, quiet: hour),
                     left(3, .spareWorker, quiet: hour), left(4, .likely, quiet: 12 * hour),
                     left(5, .replaced, quiet: 9 * minute)]
        // An older copy and a spare worker are listed but always wait for the person.
        XCTAssertEqual(LeftBehindAutoStop.select(chats, tried: []).map { $0.pid }, [1])
        XCTAssertEqual(LeftBehindAutoStop.prune(tried: ["1:1", "9:9"], liveKeys: ["1:1", "2:1"]), ["1:1"])
    }

    func testSummaryAddsUp() {
        let first = LeftBehindStopSummary().adding(count: 10, bytes: 2 * 1_073_741_824, hosts: ["Cursor", "Cursor"])
        let both = first.adding(count: 2, bytes: UInt64(0.4 * 1_073_741_824), hosts: ["Cursor"])
        XCTAssertEqual(both.count, 12)
        XCTAssertEqual(both.hosts, ["Cursor"])
        XCTAssertEqual(LeftBehindText.autoStopLine(both), "Keel stopped 12 chats Cursor left behind \u{00B7} 2.4 GB freed")
        // Nothing ended and nothing freed: no change, no line.
        XCTAssertEqual(LeftBehindStopSummary().adding(count: 0, bytes: 0, hosts: ["Cursor"]), LeftBehindStopSummary())
        XCTAssertNil(LeftBehindText.autoStopLine(LeftBehindStopSummary()))
        let two = LeftBehindStopSummary(count: 1, bytes: 412 * mb, hosts: ["Cursor", "VS Code"])
        XCTAssertEqual(LeftBehindText.autoStopLine(two),
                       "Keel stopped 1 chat Cursor and VS Code left behind \u{00B7} 412 MB freed")
    }
}

// MARK: - Settings and words

final class LeftBehindAutoStopSettingTests: XCTestCase {

    func testConfigDecodesWithoutTheKeyAndRoundTrips() throws {
        XCTAssertFalse(Config().stopLeftBehindAutomatically)
        let old = try JSONDecoder().decode(Config.self, from: Data("{\"staleDays\":9}".utf8))
        XCTAssertFalse(old.stopLeftBehindAutomatically)
        let odd = try JSONDecoder().decode(Config.self, from: Data("{\"stopLeftBehindAutomatically\":\"yes\"}".utf8))
        XCTAssertFalse(odd.stopLeftBehindAutomatically)
        var on = Config()
        on.stopLeftBehindAutomatically = true
        XCTAssertTrue(try JSONDecoder().decode(Config.self, from: JSONEncoder().encode(on)).stopLeftBehindAutomatically)
    }

    func testNewWords() {
        func left(_ certainty: LeftBehindCertainty, count: Int = 1) -> [LeftBehindSession] {
            (0..<count).map { i in
                LeftBehindSession(key: "\(i):1", pid: Int32(100 + i), startSec: 1, kind: .claudeCode, host: "Cursor",
                                  cwd: nil, folderName: "dunder", certainty: certainty, quietSeconds: 12 * 3_600,
                                  bytes: i == 0 ? 200 * mb : 0, targets: [])
            }
        }
        XCTAssertEqual(LeftBehindText.rowLine(left(.replaced)[0]),
                       "Another copy of this chat took over \u{00B7} quiet 12 h")
        XCTAssertEqual(LeftBehindText.rowLine(left(.spareWorker)[0]),
                       "A spare worker the extension never used \u{00B7} quiet 12 h")
        XCTAssertEqual(LeftBehindText.tag(.replaced), "Left behind")
        XCTAssertEqual(LeftBehindText.tag(.spareWorker), "Left behind")
        XCTAssertTrue(LeftBehindCertainty.replaced.isCertain)
        XCTAssertTrue(LeftBehindCertainty.spareWorker.isCertain)
        XCTAssertTrue(LeftBehindCertainty.ownerGone.isCertain)
        XCTAssertFalse(LeftBehindCertainty.likely.isCertain)
        XCTAssertEqual(LeftBehindText.confirmBody(left(.replaced), host: "Cursor"),
                       "It uses 200 MB. Another copy of the same chat took over, so nothing talks to this one now. "
                       + "Its conversation stays saved.")
        XCTAssertEqual(LeftBehindText.confirmBody(left(.spareWorker, count: 3), host: "Cursor"),
                       "They use 200 MB. The extension started them as spares and never used them, so no "
                       + "conversation is lost.")
        let mixed = left(.ownerGone) + left(.replaced)
        XCTAssertEqual(LeftBehindText.confirmBody(mixed, host: "Cursor"),
                       "They use 400 MB, and nothing can reach them now: Cursor closed their window, another copy took "
                       + "over, or the extension never used them. Their conversations stay saved.")
        XCTAssertEqual(LeftBehindText.autoStopSettingTitle, "Stop chats editors left behind")
        XCTAssertEqual(LeftBehindText.autoStopSettingCaption,
                       "Only chats whose editor window is gone, so nothing can reach them. Keel stops them after 10 "
                       + "quiet minutes and lists what it stopped. Everything else, including chats that may still be "
                       + "open in a tab, waits for you.")
        XCTAssertEqual(LeftBehindText.stopPromise(autoStopOn: false), "Nothing is stopped until you confirm.")
        XCTAssertTrue(LeftBehindText.stopPromise(autoStopOn: true).hasSuffix("Nothing else is stopped until you confirm."))
    }
}
