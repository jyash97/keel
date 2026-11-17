// AskFolderTests.swift
// Tests for Keel's `ask` folder: the heartbeat, reading requests, the answer file, the sweep of old files and
// clearing it all, in a throw-away HOME.
import XCTest
@testable import KeelCore

final class AskFolderTests: XCTestCase {
    private let fm = FileManager.default
    private var home = ""
    private var paths: Paths { Paths(home: home) }
    private var folder: AskFolder!

    override func setUpWithError() throws {
        try super.setUpWithError()
        home = NSTemporaryDirectory() + "keel-ask-folder-" + UUID().uuidString
        try fm.createDirectory(atPath: home, withIntermediateDirectories: true)
        folder = AskFolder(paths: paths)
    }

    override func tearDown() {
        try? fm.removeItem(atPath: home)
        super.tearDown()
    }

    private func put(_ name: String, _ text: String, age: TimeInterval = 0) {
        fm.createFile(atPath: paths.askDir + "/" + name, contents: Data(text.utf8))
        if age > 0 {
            try? fm.setAttributes([.modificationDate: Date().addingTimeInterval(-age)], ofItemAtPath: paths.askDir + "/" + name)
        }
    }

    private func requestJSON(id: String) -> String {
        let t = Int(Date().timeIntervalSince1970)
        return #"{"t":\#(t),"id":"\#(id)","tool":"claude","pid":\#(getpid()),"gpid":0,"cap":120,"payload":{"hook_event_name":"PermissionRequest","session_id":"s","cwd":"/x","tool_name":"Bash","tool_input":{"command":"ls"}}}"#
    }

    func testTheFolderIsPrivate() throws {
        XCTAssertTrue(folder.ensureFolder())
        let mode = (try fm.attributesOfItem(atPath: paths.askDir)[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(mode, 0o700)
    }

    func testTheHeartbeatHasTheTimeAndKeelsPid() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(folder.touchHeartbeat(now: now, pid: 777))
        let text = String(decoding: try XCTUnwrap(fm.contents(atPath: paths.askHeartbeatFile)), as: UTF8.self)
        XCTAssertEqual(text, "1800000000\n777\n")
        folder.removeHeartbeat()
        XCTAssertFalse(fm.fileExists(atPath: paths.askHeartbeatFile))
    }

    func testReadingFindsRequestsAndIgnoresTheRest() {
        folder.ensureFolder()
        put("aa11.json", requestJSON(id: "aa11"))
        put("bb22.json", "not json")
        put("cc33.answer", "allow\n")
        put(".alive", "1\n2\n")
        put("zz.txt", "x")
        let found = folder.readRequests(now: Date())
        XCTAssertEqual(found.map { $0.id }, ["aa11"])
        XCTAssertEqual(folder.currentNames(), ["aa11.json", "bb22.json", "cc33.answer", "zz.txt"].sorted())
    }

    func testOldFilesAreSwept() {
        folder.ensureFolder()
        put("aa11.json", requestJSON(id: "aa11"), age: 700)          // a killed script's request
        put("bb22.json", "not json", age: 100)                       // junk that stopped being written
        put("cc33.answer", "allow\n", age: 120)                      // an answer nobody took
        put(".dd44.answer.tmp", "x", age: 120)                       // an old temp file
        put("ee55.json", requestJSON(id: "ee55"))                    // fresh
        _ = folder.readRequests(now: Date())
        XCTAssertEqual(folder.currentNames(), ["ee55.json"])
    }

    func testAnAnswerIsWrittenPrivatelyAndAtomically() throws {
        folder.ensureFolder()
        XCTAssertTrue(folder.writeAnswer(.allow, forId: "aa11"))
        let path = paths.askDir + "/aa11.answer"
        XCTAssertEqual(String(decoding: try XCTUnwrap(fm.contents(atPath: path)), as: UTF8.self), "allow\n")
        let mode = (try fm.attributesOfItem(atPath: path)[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(mode, 0o600)
        XCTAssertEqual(folder.currentNames(), ["aa11.answer"], "no temp file is left")
        XCTAssertTrue(folder.writeAnswer(.terminal, forId: "aa11"))
        XCTAssertEqual(String(decoding: fm.contents(atPath: path) ?? Data(), as: UTF8.self), "terminal\n")
    }

    func testAnAnswerIsNeverWrittenOutsideTheFolder() {
        folder.ensureFolder()
        for bad in ["../evil", "a/b", "", "AB", "x y"] {
            XCTAssertFalse(folder.writeAnswer(.allow, forId: bad), bad)
        }
        XCTAssertEqual(folder.currentNames(), [])
        XCTAssertFalse(fm.fileExists(atPath: paths.supportDir + "/evil.answer"))
    }

    func testRemovingARequestAndClearingEverything() {
        folder.ensureFolder()
        put("aa11.json", requestJSON(id: "aa11"))
        put("bb22.json", requestJSON(id: "bb22"))
        folder.removeRequest(id: "aa11")
        XCTAssertEqual(folder.currentNames(), ["bb22.json"])
        folder.touchHeartbeat(now: Date(), pid: 1)
        folder.removeAll()
        XCTAssertTrue(fm.fileExists(atPath: paths.askDir))
        XCTAssertEqual((try? fm.contentsOfDirectory(atPath: paths.askDir)) ?? ["x"], [])
        folder.removeEverything()
        XCTAssertFalse(fm.fileExists(atPath: paths.askDir))
    }

    func testTheScriptIsInstalledExecutableAndMatchesTheBody() throws {
        try AskFolder.installScript(paths: paths)
        let mode = (try fm.attributesOfItem(atPath: paths.askScript)[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(mode, 0o755)
        XCTAssertEqual(try String(contentsOfFile: paths.askScript, encoding: .utf8), KeelScripts.askScript)
        XCTAssertEqual(KeelScripts.body(forName: "keel-ask.sh"), KeelScripts.askScript)
    }
}

final class AskConfigTests: XCTestCase {
    private func decode(_ json: String) throws -> Config {
        try JSONDecoder().decode(Config.self, from: Data(json.utf8))
    }

    func testItIsOffByDefaultAndAnOldConfigStaysOff() throws {
        XCTAssertFalse(Config().answerPromptsInKeel)
        XCTAssertFalse(try decode("{}").answerPromptsInKeel)
    }

    func testItRoundTripsAndATypoDoesNotLoseTheRest() throws {
        let data = try JSONEncoder().encode(Config(answerPromptsInKeel: true))
        XCTAssertTrue(try JSONDecoder().decode(Config.self, from: data).answerPromptsInKeel)
        let odd = try decode(#"{"answerPromptsInKeel":"yes","notifyFinished":true}"#)
        XCTAssertFalse(odd.answerPromptsInKeel)
        XCTAssertTrue(odd.notifyFinished)
    }
}
