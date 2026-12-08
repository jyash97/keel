// StatusLineOutputTests.swift
// Runs the real keel-statusline.sh (KeelScripts.statusLine) with /bin/sh against sample status JSON, the way Claude
// Code runs it, and checks the line it prints when the person has no status line of their own ("When I turn on the
// usage limit thing I don't see the status line"). Each test has its own temp home (GitFixture.realPath), so nothing
// touches the real ~/Library. The plutil tests skip when /usr/bin/plutil is missing; the grep/sed tests run a copy of
// the script that points at a plutil that is not there, so both ways of reading the JSON are checked.
import XCTest
@testable import KeelCore

final class StatusLineOutputTests: XCTestCase {
    private let fm = FileManager.default
    private var home = ""

    override func setUpWithError() throws {
        try super.setUpWithError()
        let base = NSTemporaryDirectory() + "keel-statusline-out-" + UUID().uuidString
        try fm.createDirectory(atPath: base, withIntermediateDirectories: true)
        home = GitFixture.realPath(base)
    }

    override func tearDown() {
        if !home.isEmpty { try? fm.removeItem(atPath: home) }
        super.tearDown()
    }

    // MARK: - Sample payloads (field names as Claude Code sends them; see ClaudeStatusParser)

    /// A subscription: limits, context, a cost, and the nested objects and nulls a real payload has.
    private let withLimits = #"{"session_id":"s1","cwd":"/w","model":{"id":"claude-opus-4-5","display_name":"Opus 4.5"},"workspace":{"current_dir":"/w","project_dir":"/w","added_dirs":[],"repo":{"host":"github.com","owner":"o","name":"repo"}},"output_style":{"name":"default"},"cost":{"total_cost_usd":0.5,"total_duration_ms":4500},"context_window":{"total_input_tokens":15500,"context_window_size":200000,"current_usage":{"input_tokens":8500,"output_tokens":1200},"used_percentage":41.2,"remaining_percentage":58.8},"prompt_cache":{"expires_at":null,"last_miss_cause":null},"rate_limits":{"five_hour":{"used_percentage":37.5,"resets_at":1738426200},"seven_day":{"used_percentage":12.4,"resets_at":1738857600},"spend_limit":{"used_percentage":99,"resets_at":1740787200}}}"#

    /// An API key: no rate_limits, so the cost ends the line.
    private let withoutLimits = #"{"session_id":"s2","model":{"display_name":"Sonnet 4.5"},"cost":{"total_cost_usd":1.234},"context_window":{"used_percentage":8,"current_usage":null},"agent":{"name":"reviewer"}}"#

    /// 82% of the 5-hour limit (resets 1738426200 = 16:10 UTC), keys in another order, context not known yet,
    /// a worktree session (worktree.name wins over workspace.git_worktree).
    private let highFiveHour = #"{"session_id":"s3","model":{"display_name":"Opus 4.5"},"rate_limits":{"seven_day":{"resets_at":1738857600,"used_percentage":12},"five_hour":{"resets_at":1738426200,"used_percentage":82.4}},"context_window":{"used_percentage":null},"worktree":{"name":"fix-login","path":"/p/.claude/worktrees/fix-login","branch":"worktree-fix-login"},"workspace":{"git_worktree":"other"}}"#

    /// A linked git worktree outside a worktree session, spread over several lines.
    private let gitWorktree = """
    {
      "session_id": "s4",
      "model": {"display_name": "Haiku 4.5"},
      "workspace": {"current_dir": "/x", "git_worktree": "feature-xyz", "repo": {"name": "r"}},
      "context_window": {"used_percentage": 99.6}
    }
    """

    // MARK: - Running the script

    /// Writes the script into the temp home and runs it with /bin/sh, `json` on stdin. TZ is fixed so a reset time
    /// reads the same on every Mac. `plutil: false` runs a copy whose plutil path does not exist (the grep/sed way).
    private func run(_ json: String, account: String? = nil, plutil: Bool = true) throws -> (output: String, status: Int32) {
        let script = plutil ? KeelScripts.statusLine
                            : KeelScripts.statusLine.replacingOccurrences(of: "/usr/bin/plutil", with: home + "/no-plutil")
        let path = home + "/" + KeelScripts.statusLineName
        try script.write(toFile: path, atomically: true, encoding: .utf8)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [path]
        var environment = ["HOME": home, "PATH": "/usr/bin:/bin", "TZ": "UTC"]
        if let account = account { environment["KEEL_ACCOUNT"] = account }
        process.environment = environment
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = Pipe()
        try process.run()
        try? input.fileHandleForWriting.write(contentsOf: Data(json.utf8))
        try? input.fileHandleForWriting.close()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (String(decoding: data, as: UTF8.self), process.terminationStatus)
    }

    private func requirePlutil() throws {
        try XCTSkipUnless(fm.isExecutableFile(atPath: "/usr/bin/plutil"), "/usr/bin/plutil is not on this machine")
    }

    /// The same checks for both ways of reading the JSON.
    private func checkTheLines(plutil: Bool) throws {
        let limits = try run(withLimits, plutil: plutil)
        XCTAssertEqual(limits.output, "Opus 4.5 · 5-hour: 38% · Week: 12% · Context used: 41%")
        XCTAssertEqual(limits.status, 0)

        let noLimits = try run(withoutLimits, plutil: plutil)
        XCTAssertEqual(noLimits.output, "Sonnet 4.5 · Context used: 8% · $1.23")
        XCTAssertEqual(noLimits.status, 0)

        let high = try run(highFiveHour, account: "Work", plutil: plutil)
        XCTAssertEqual(high.output, "Work · Opus 4.5 · Worktree: fix-login · 5-hour: 82%, resets 4:10 pm · Week: 12%")
        XCTAssertEqual(high.status, 0)

        XCTAssertEqual(try run(gitWorktree, plutil: plutil).output, "Haiku 4.5 · Worktree: feature-xyz · Context used: 100%")
        // An empty account name is left out, like any part with no value.
        XCTAssertEqual(try run(withLimits, account: "", plutil: plutil).output,
                       "Opus 4.5 · 5-hour: 38% · Week: 12% · Context used: 41%")
        // Below 70% of the 5-hour limit there is no reset time.
        XCTAssertFalse(try run(withLimits, account: "Work", plutil: plutil).output.contains("resets"))
    }

    // MARK: - Tests

    func testKeelsLineWithPlutil() throws {
        try requirePlutil()
        try checkTheLines(plutil: true)
    }

    func testKeelsLineWithoutPlutil() throws {
        try checkTheLines(plutil: false)
    }

    func testAlwaysAtLeastTheModelAndExitZero() throws {
        for plutil in [true, false] {
            if plutil && !fm.isExecutableFile(atPath: "/usr/bin/plutil") { continue }
            let model = try run(#"{"session_id":"s5","model":{"display_name":"Opus"},"cost":{"total_cost_usd":0}}"#,
                                plutil: plutil)
            XCTAssertEqual(model.output, "Opus", "a $0.00 cost is left out")
            XCTAssertEqual(model.status, 0)
            for broken in ["not json at all", ""] {
                let r = try run(broken, plutil: plutil)
                XCTAssertEqual(r.output, "Claude")
                XCTAssertEqual(r.status, 0)
            }
        }
    }

    func testNamesLoseControlCharactersAndAreCut() throws {
        let long = String(repeating: "w", count: 60)
        let json = #"{"session_id":"s6","model":{"display_name":"Opus"},"worktree":{"name":"\#(long)"}}"#
        let r = try run(json, account: "Work\u{1B}[31m", plutil: false)
        XCTAssertEqual(r.output, "Work[31m · Opus · Worktree: " + String(repeating: "w", count: 40))
    }

    func testTheStatusFileIsStillWrittenAndYourOwnLineStillWins() throws {
        _ = try run(withLimits, plutil: false)
        XCTAssertTrue(fm.fileExists(atPath: home + "/Library/Application Support/Keel/status/s1.json"))

        // A saved status line of the person's own runs instead of Keel's.
        let dir = home + "/Library/Application Support/Keel/orig-statusline"
        try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let key = (home + "/.claude").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: " ", with: "_")
        try "printf mine".write(toFile: dir + "/" + key, atomically: true, encoding: .utf8)
        XCTAssertEqual(try run(withLimits, plutil: false).output, "mine")
    }

    func testTheCurrentBodyIsKnownAndTheConnectCardSaysWhatItShows() {
        XCTAssertTrue(KeelScripts.isKnownStatusLine(Data(KeelScripts.statusLine.utf8)))
        XCTAssertTrue(AccountText.connectClaudeDetails(file: "~/.claude/settings.json").contains(
            "Sets the status line to a Keel script. Your current status line, if any, keeps running through it. Without one, Keel's shows the model, your limits and context."))
    }
}
