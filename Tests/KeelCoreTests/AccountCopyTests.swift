// AccountCopyTests.swift
// Tests for "Copy from <current account>" in Add account: the plan (chosen rows only, never-copied names,
// nothing overwritten, nothing outside the account folders), the link decision, the size cap, the rows that
// are hidden when empty, settings.json without keys and without Keel's hooks, the result sentence, and the
// copier on a temporary folder (links are followed, never copied as links).
import XCTest
@testable import KeelCore

final class AccountCopyTests: XCTestCase {
    private let source = AccountCopyFolders(claudeDir: "/Users/y/.claude", codexHome: "/Users/y/.codex")
    private let destination = AccountCopyFolders(claudeDir: "/Users/y/.claude-new", codexHome: "/Users/y/.codex-new")

    private func plan(_ rows: Set<AccountCopyRow>, existing: Set<String> = [],
                      source: AccountCopyFolders? = nil, destination: AccountCopyFolders? = nil) -> AccountCopyPlan {
        let everything: Set<String> = [
            "/Users/y/.claude/skills", "/Users/y/.codex/skills",
            "/Users/y/.claude/commands", "/Users/y/.claude/agents", "/Users/y/.codex/prompts",
            "/Users/y/.claude/CLAUDE.md", "/Users/y/.codex/AGENTS.md", "/Users/y/.claude/settings.json"
        ]
        return AccountCopyPlan.make(source: source ?? self.source, destination: destination ?? self.destination,
                                    rows: rows, exists: { everything.contains($0) || existing.contains($0) })
    }

    // MARK: - The plan

    func testPlanIncludesOnlyTheChosenRows() {
        let skillsOnly = plan([.skills])
        XCTAssertEqual(skillsOnly.items.map { $0.to },
                       ["/Users/y/.claude-new/skills", "/Users/y/.codex-new/skills"])
        let settingsOnly = plan([.settings])
        XCTAssertEqual(settingsOnly.items.map { $0.from }, ["/Users/y/.claude/settings.json"])
        XCTAssertEqual(plan([]).items.count, 0)
        let defaults = Set(AccountCopyRow.allCases.filter { $0.isOnByDefault })
        XCTAssertEqual(defaults, [.skills, .commandsAndAgents, .instructions])
        let chosen = plan(defaults)
        XCTAssertFalse(chosen.items.contains { $0.row == .settings })
        XCTAssertEqual(chosen.items.count, 7)
    }

    func testPlanOrderIsFixed() {
        let all = plan(Set(AccountCopyRow.allCases))
        XCTAssertEqual(all.items.map { $0.name },
                       ["skills", "skills", "commands", "agents", "prompts", "CLAUDE.md", "AGENTS.md", "settings.json"])
    }

    func testMissingSourcesAreLeftOutQuietly() {
        let result = AccountCopyPlan.make(source: source, destination: destination, rows: [.skills, .instructions],
                                          exists: { $0 == "/Users/y/.claude/CLAUDE.md" })
        XCTAssertEqual(result.items.map { $0.name }, ["CLAUDE.md"])
        XCTAssertTrue(result.refused.isEmpty)
    }

    func testExistingDestinationItemsAreSkippedNotOverwritten() {
        let result = plan([.skills, .instructions], existing: ["/Users/y/.claude-new/skills", "/Users/y/.codex-new/AGENTS.md"])
        XCTAssertEqual(result.items.map { $0.to },
                       ["/Users/y/.codex-new/skills", "/Users/y/.claude-new/CLAUDE.md"])
        XCTAssertEqual(result.skippedExisting.map { $0.to },
                       ["/Users/y/.claude-new/skills", "/Users/y/.codex-new/AGENTS.md"])
    }

    func testNoCodexFolderMeansNoCodexItems() {
        let noCodex = AccountCopyFolders(claudeDir: "/Users/y/.claude-new", codexHome: nil)
        let result = plan([.skills, .commandsAndAgents, .instructions], destination: noCodex)
        XCTAssertEqual(result.items.map { $0.to },
                       ["/Users/y/.claude-new/skills", "/Users/y/.claude-new/commands", "/Users/y/.claude-new/agents",
                        "/Users/y/.claude-new/CLAUDE.md"])
    }

    func testPathsOutsideTheAccountFoldersAreRefused() {
        let relative = AccountCopyFolders(claudeDir: ".claude-new", codexHome: nil)
        let a = plan([.skills], destination: relative)
        XCTAssertTrue(a.items.isEmpty)
        XCTAssertFalse(a.refused.isEmpty)
        let dotdot = AccountCopyFolders(claudeDir: "/Users/y/../etc", codexHome: nil)
        XCTAssertTrue(plan([.skills], destination: dotdot).items.isEmpty)
        let root = AccountCopyFolders(claudeDir: "/", codexHome: nil)
        XCTAssertTrue(plan([.skills], destination: root).items.isEmpty)
        // The same folder on both sides, or one inside the other.
        XCTAssertTrue(plan([.skills], destination: source).items.isEmpty)
        let inside = AccountCopyFolders(claudeDir: "/Users/y/.claude/sub", codexHome: nil)
        XCTAssertTrue(plan([.skills], destination: inside).items.isEmpty)
        let outer = AccountCopyFolders(claudeDir: "/Users/y", codexHome: nil)
        XCTAssertTrue(plan([.skills], destination: outer).items.isEmpty)
    }

    func testIsInside() {
        XCTAssertTrue(AccountCopyPlan.isInside("/a/b/c", folder: "/a/b"))
        XCTAssertFalse(AccountCopyPlan.isInside("/a/b", folder: "/a/b"))
        XCTAssertFalse(AccountCopyPlan.isInside("/a/bc/d", folder: "/a/b"))
        XCTAssertFalse(AccountCopyPlan.isInside("/a/b/../c", folder: "/a/b"))
    }

    // MARK: - Never copied

    func testNeverCopiedNamesAtTheTopLevel() {
        for name in [".credentials.json", ".claude.json", "auth.json", "projects", "sessions", "history.jsonl",
                     "config.toml", "state.sqlite", "logs.sqlite3", "state.sqlite-wal", "state.sqlite-shm",
                     "AUTH.JSON", "Projects"] {
            XCTAssertTrue(AccountCopyPlan.isNeverCopied(name), name)
        }
        for name in ["skills", "CLAUDE.md", "AGENTS.md", "settings.json", "commands", "my-skill", "README.md"] {
            XCTAssertFalse(AccountCopyPlan.isNeverCopied(name), name)
        }
    }

    func testNeverCopiedNamesWhenNested() {
        XCTAssertTrue(AccountCopyPlan.containsNeverCopied(path: "skills/x/auth.json"))
        XCTAssertTrue(AccountCopyPlan.containsNeverCopied(path: "/Users/y/.claude/projects/a"))
        XCTAssertTrue(AccountCopyPlan.containsNeverCopied(path: "skills/db/state.sqlite"))
        XCTAssertFalse(AccountCopyPlan.containsNeverCopied(path: "skills/x/SKILL.md"))
    }

    // MARK: - Rows to show and the size cap

    func testEmptyRowsAreHidden() {
        let counts: [AccountCopyRow: Int] = [.commandsAndAgents: 0, .instructions: 1]
        XCTAssertEqual(AccountCopyPlan.visibleRows(counts: counts), [.instructions])
        XCTAssertEqual(AccountCopyPlan.visibleRows(counts: [:]), [])
        XCTAssertEqual(AccountCopyPlan.visibleRows(counts: [.settings: 1, .instructions: 2]), [.instructions, .settings])
    }

    func testSkillsRowIsNotOfferedAnyMore() {
        XCTAssertFalse(AccountCopyRow.skills.isOffered)
        XCTAssertTrue(AccountCopyRow.commandsAndAgents.isOffered)
        XCTAssertTrue(AccountCopyRow.instructions.isOffered)
        XCTAssertTrue(AccountCopyRow.settings.isOffered)
        // Even a count for the skills row never shows it.
        XCTAssertEqual(AccountCopyPlan.visibleRows(counts: [.skills: 12, .commandsAndAgents: 3]), [.commandsAndAgents])
    }

    func testSizeCapDecision() {
        let cap = AccountCopyPlan.sizeCapBytes
        XCTAssertEqual(cap, 200 * 1024 * 1024)
        XCTAssertFalse(AccountCopyPlan.isOverCap(rowBytes: [:]))
        XCTAssertFalse(AccountCopyPlan.isOverCap(rowBytes: [.skills: cap]))
        XCTAssertTrue(AccountCopyPlan.isOverCap(rowBytes: [.skills: cap + 1]))
        XCTAssertTrue(AccountCopyPlan.isOverCap(rowBytes: [.skills: cap / 2 + 1, .settings: cap / 2 + 1]))
        XCTAssertNil(AccountCopyPlan.oversizeQuestion(rowBytes: [.skills: 10]))
    }

    func testOversizeQuestionNamesTheBiggestRow() {
        // Typed sizes: Swift infers a bare `340 * 1024 * 1024` in a dictionary literal as Int, not UInt64.
        let mb: UInt64 = 1024 * 1024
        let kb: UInt64 = 1024
        let question = AccountCopyPlan.oversizeQuestion(rowBytes: [.skills: 340 * mb, .instructions: kb])
        XCTAssertEqual(question, "Skills are " + Fmt.bytes(340 * mb) + "; copy anyway?")
        let other = AccountCopyPlan.oversizeQuestion(rowBytes: [.skills: kb, .commandsAndAgents: 300 * mb])
        XCTAssertTrue(other?.hasPrefix("Slash commands and subagents are ") ?? false)
    }

    func testOversizeQuestionUsesTheTotalWhenNoRowIsOverAlone() {
        let mb: UInt64 = 1024 * 1024
        let question = AccountCopyPlan.oversizeQuestion(rowBytes: [.skills: 150 * mb, .commandsAndAgents: 60 * mb])
        XCTAssertEqual(question, "These items are " + Fmt.bytes(210 * mb) + "; copy anyway?")
    }

    func testIncompleteSizeIsOverTheCapQuestion() {
        XCTAssertEqual(AccountCopyPlan.oversizeQuestion(rowBytes: [.skills: 10], incomplete: true),
                       "This copy holds a very large number of files; copy anyway?")
    }

    // MARK: - Links

    func testLinkDecision() {
        let sources = ["/r/.claude", "/r/.codex"]
        let destinations = ["/r/.claude-new"]
        func decide(_ target: String?) -> AccountLinkDecision {
            AccountCopyPlan.linkDecision(target: target, sourceRoots: sources, destinationRoots: destinations)
        }
        XCTAssertEqual(decide(nil), .refuse)
        XCTAssertEqual(decide("/x/auth.json"), .leaveOut)
        XCTAssertEqual(decide("/r/.claude/projects/p/a.jsonl"), .leaveOut)
        XCTAssertEqual(decide("/"), .refuse)
        XCTAssertEqual(decide("/r"), .refuse)
        XCTAssertEqual(decide("/r/.claude"), .refuse)
        XCTAssertEqual(decide("/r/.claude-new/skills/x"), .refuse)
        XCTAssertEqual(decide("/r/.claude/agents/x.md"), .follow)
        XCTAssertEqual(decide("/r/dotfiles/skills"), .follow)
        // Only the last name and the part after a source root are checked, not every part of the path.
        XCTAssertEqual(decide("/r/projects/dotfiles/skills"), .follow)
    }

    func testLinkIntoAThirdAccountIsRefused() {
        func decide(_ target: String) -> AccountLinkDecision {
            AccountCopyPlan.linkDecision(target: target, sourceRoots: ["/r/.claude"],
                                         destinationRoots: ["/r/.claude-new"],
                                         otherRoots: ["/r/.claude-client"])
        }
        XCTAssertEqual(decide("/r/.claude-client"), .refuse)
        XCTAssertEqual(decide("/r/.claude-client/skills/x"), .refuse)
        XCTAssertEqual(decide("/r/dotfiles/skills"), .follow)
    }

    // MARK: - settings.json

    func testSecretKeyNames() {
        let env: [String: Any] = ["ANTHROPIC_API_KEY": "k", "ANTHROPIC_MODEL": "m", "MY_TOKEN": "t"]
        let settings: [String: Any] = ["apiKeyHelper": "get-key.sh", "mcpServers": ["a": "b"],
                                       "permissions": ["allow": ["Bash"]], "env": env]
        XCTAssertEqual(AccountCopyPlan.secretKeyNames(in: settings),
                       ["apiKeyHelper", "mcpServers", "env.ANTHROPIC_API_KEY", "env.MY_TOKEN"])
        XCTAssertEqual(AccountCopyPlan.secretKeyNames(in: [:]), [])
    }

    func testSettingsForCopyStripsTendAndKeys() throws {
        let keelEntry: [String: Any] = ["type": "command", "command": "\"/x/keel-hook.sh\" Stop"]
        let userEntry: [String: Any] = ["type": "command", "command": "my-hook"]
        let stopGroups: [[String: Any]] = [["hooks": [keelEntry]], ["hooks": [userEntry]]]
        let hooks: [String: Any] = ["Stop": stopGroups]
        let statusLine: [String: Any] = ["type": "command", "command": "\"/x/keel-statusline.sh\""]
        let env: [String: Any] = ["ANTHROPIC_API_KEY": "k"]
        let input: [String: Any] = ["statusLine": statusLine, "hooks": hooks, "apiKeyHelper": "get-key.sh",
                                    "env": env, "permissions": ["allow": ["Bash"]]]
        let prepared = AccountCopyPlan.settingsForCopy(input, originalStatusLine: "ccstatusline")
        let out = prepared.settings
        XCTAssertEqual((out["statusLine"] as? [String: Any])?["command"] as? String, "ccstatusline")
        let stop = (out["hooks"] as? [String: Any])?["Stop"] as? [[String: Any]]
        XCTAssertEqual(stop?.count, 1)
        let kept = (stop?.first?["hooks"] as? [[String: Any]])?.first?["command"] as? String
        XCTAssertEqual(kept, "my-hook")
        XCTAssertNil(out["apiKeyHelper"])
        XCTAssertNil(out["env"])
        XCTAssertNotNil(out["permissions"])
        XCTAssertEqual(prepared.leftOut, ["apiKeyHelper", "env.ANTHROPIC_API_KEY"])
        let text = String(decoding: try JSONSerialization.data(withJSONObject: out), as: UTF8.self)
        XCTAssertFalse(text.contains("tend-"))
    }

    // MARK: - The sentence

    private func result(_ kind: AccountCopyKind, name: String, entries: Int, failed: [String] = [],
                        leftOut: Int = 0, row: AccountCopyRow = .skills) -> AccountCopyItemResult {
        let item = AccountCopyItem(row: row, kind: kind, tool: .claude, from: "/a/" + name, to: "/b/" + name, name: name)
        return AccountCopyItemResult(item: item, entries: entries, leftOut: leftOut, failed: failed)
    }

    func testResultSentence() {
        let done = AccountCopyResult(items: [
            result(.skills, name: "skills", entries: 12),
            result(.commands, name: "commands", entries: 4, row: .commandsAndAgents),
            result(.instructions, name: "CLAUDE.md", entries: 1, row: .instructions)
        ])
        XCTAssertEqual(AccountCopyReport.sentence(label: "Personal", result: done),
                       "Added \"Personal\". Copied 12 skills, 4 commands and CLAUDE.md.")
        let none = AccountCopyResult(items: [])
        XCTAssertEqual(AccountCopyReport.sentence(label: "Personal", result: none),
                       "Added \"Personal\". Nothing was copied.")
    }

    func testResultSentenceReportsSkippedAndRefused() {
        let done = AccountCopyResult(
            items: [result(.skills, name: "skills", entries: 2)],
            skipped: ["Codex skills"],
            refused: ["skills: the two account folders overlap", "commands: the two account folders overlap"])
        XCTAssertEqual(AccountCopyReport.sentence(label: "P", result: done),
                       "Added \"P\". Copied 2 skills. Left alone because they are already there: Codex skills."
                       + " Not copied: skills and commands (the two account folders overlap).")
    }

    func testResultSentenceListsFailuresHonestly() {
        let partial = AccountCopyResult(items: [
            result(.skills, name: "skills", entries: 1, failed: ["skills/a", "skills/b", "skills/c"]),
            result(.instructions, name: "CLAUDE.md", entries: 0, failed: ["CLAUDE.md"], row: .instructions)
        ])
        let text = AccountCopyReport.sentence(label: "P", result: partial)
        XCTAssertTrue(text.contains("Copied 1 skill."))
        XCTAssertTrue(text.contains("4 items couldn't be copied: skills/a, skills/b, skills/c and 1 more."))
    }

    // MARK: - The copier, on a temporary folder

    private func makeTemp() throws -> String {
        let path = NSTemporaryDirectory() + "tend-copy-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true, attributes: nil)
        return path
    }

    private func write(_ text: String, to path: String) throws {
        let folder = (path as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: nil)
        try text.write(toFile: path, atomically: true, encoding: .utf8)
    }

    func testCopierCopiesChosenRowsAndLeavesNeverCopiedNamesBehind() throws {
        let root = try makeTemp()
        defer { try? FileManager.default.removeItem(atPath: root) }
        let src = AccountCopyFolders(claudeDir: root + "/.claude", codexHome: root + "/.codex")
        let dst = AccountCopyFolders(claudeDir: root + "/.claude-new", codexHome: root + "/.codex-new")
        try write("a", to: src.claudeDir + "/skills/one/SKILL.md")
        try write("secret", to: src.claudeDir + "/skills/one/auth.json")
        try write("b", to: src.claudeDir + "/skills/two/SKILL.md")
        try write("hist", to: src.claudeDir + "/skills/two/history.jsonl")
        try write("c", to: src.claudeDir + "/commands/go.md")
        try write("# me", to: src.claudeDir + "/CLAUDE.md")
        try write("{}", to: src.claudeDir + "/settings.json")
        try write("{}", to: src.claudeDir + "/.credentials.json")
        try write("x", to: src.codexHome! + "/skills/three/SKILL.md")
        try write("db", to: src.codexHome! + "/state.sqlite")
        try write("t", to: src.codexHome! + "/AGENTS.md")
        for folder in [dst.claudeDir, dst.codexHome!] {
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: nil)
        }
        let copier = AccountCopier()
        let counts = copier.availability(source: src)
        XCTAssertNil(counts[.skills])   // Add account no longer offers skills
        XCTAssertEqual(counts[.commandsAndAgents], 1)
        XCTAssertEqual(counts[.instructions], 2)
        XCTAssertEqual(counts[.settings], 1)

        let rows: Set<AccountCopyRow> = [.skills, .commandsAndAgents, .instructions]
        let fm = FileManager.default
        let plan = AccountCopyPlan.make(source: src, destination: dst, rows: rows, exists: { fm.fileExists(atPath: $0) })
        XCTAssertGreaterThan(copier.sizes(plan: plan).rowBytes[.skills] ?? 0, 0)
        let outcome = copier.run(plan: plan)
        XCTAssertTrue(outcome.failedPaths.isEmpty)
        XCTAssertEqual(outcome.leftOutCount, 2)
        XCTAssertTrue(fm.fileExists(atPath: dst.claudeDir + "/skills/one/SKILL.md"))
        XCTAssertFalse(fm.fileExists(atPath: dst.claudeDir + "/skills/one/auth.json"))
        XCTAssertFalse(fm.fileExists(atPath: dst.claudeDir + "/skills/two/history.jsonl"))
        XCTAssertTrue(fm.fileExists(atPath: dst.claudeDir + "/commands/go.md"))
        XCTAssertTrue(fm.fileExists(atPath: dst.claudeDir + "/CLAUDE.md"))
        XCTAssertTrue(fm.fileExists(atPath: dst.codexHome! + "/skills/three/SKILL.md"))
        XCTAssertTrue(fm.fileExists(atPath: dst.codexHome! + "/AGENTS.md"))
        // Not chosen, or never copied:
        XCTAssertFalse(fm.fileExists(atPath: dst.claudeDir + "/settings.json"))
        XCTAssertFalse(fm.fileExists(atPath: dst.claudeDir + "/.credentials.json"))
        XCTAssertFalse(fm.fileExists(atPath: dst.codexHome! + "/state.sqlite"))
        // The source is untouched.
        XCTAssertTrue(fm.fileExists(atPath: src.claudeDir + "/skills/one/auth.json"))
        XCTAssertEqual(try String(contentsOfFile: dst.claudeDir + "/skills/one/SKILL.md", encoding: .utf8), "a")
        let sentence = AccountCopyReport.sentence(label: "New", result: outcome)
        XCTAssertTrue(sentence.hasPrefix("Added \"New\". Copied 3 skills, 1 command, CLAUDE.md and AGENTS.md."))
        XCTAssertTrue(sentence.contains("Left out 2 sign-in, history or MCP files found inside."))
    }

    func testCopierNeverOverwritesAnExistingDestination() throws {
        let root = try makeTemp()
        defer { try? FileManager.default.removeItem(atPath: root) }
        let src = AccountCopyFolders(claudeDir: root + "/.claude", codexHome: nil)
        let dst = AccountCopyFolders(claudeDir: root + "/.claude-new", codexHome: nil)
        try write("from source", to: src.claudeDir + "/CLAUDE.md")
        try write("mine", to: dst.claudeDir + "/CLAUDE.md")
        let fm = FileManager.default
        let plan = AccountCopyPlan.make(source: src, destination: dst, rows: [.instructions],
                                        exists: { fm.fileExists(atPath: $0) })
        XCTAssertTrue(plan.items.isEmpty)
        XCTAssertEqual(plan.skippedExisting.count, 1)
        _ = AccountCopier().run(plan: plan)
        XCTAssertEqual(try String(contentsOfFile: dst.claudeDir + "/CLAUDE.md", encoding: .utf8), "mine")
    }

    // MARK: - Links, on a temporary folder

    private func makeFolders(_ root: String) throws -> (src: AccountCopyFolders, dst: AccountCopyFolders) {
        let src = AccountCopyFolders(claudeDir: root + "/.claude", codexHome: nil)
        let dst = AccountCopyFolders(claudeDir: root + "/.claude-new", codexHome: nil)
        for folder in [src.claudeDir, dst.claudeDir] {
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: nil)
        }
        return (src, dst)
    }

    private func link(_ path: String, to destination: String) throws {
        let folder = (path as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: nil)
        try FileManager.default.createSymbolicLink(atPath: path, withDestinationPath: destination)
    }

    private func fileType(at path: String) -> FileAttributeType? {
        (try? FileManager.default.attributesOfItem(atPath: path))?[.type] as? FileAttributeType
    }

    private func makePlan(_ src: AccountCopyFolders, _ dst: AccountCopyFolders,
                          rows: Set<AccountCopyRow>) -> AccountCopyPlan {
        let fm = FileManager.default
        return AccountCopyPlan.make(source: src, destination: dst, rows: rows, exists: { fm.fileExists(atPath: $0) })
    }

    func testCopierFollowsATopLevelLink() throws {
        let root = try makeTemp()
        defer { try? FileManager.default.removeItem(atPath: root) }
        let folders = try makeFolders(root)
        try write("s", to: root + "/dotfiles/skills/one/SKILL.md")
        try write("secret", to: root + "/dotfiles/skills/one/auth.json")
        try link(folders.src.claudeDir + "/skills", to: root + "/dotfiles/skills")
        let copyPlan = makePlan(folders.src, folders.dst, rows: [.skills])
        let copier = AccountCopier()
        XCTAssertGreaterThan(copier.sizes(plan: copyPlan).rowBytes[.skills] ?? 0, 0)
        let outcome = copier.run(plan: copyPlan)
        XCTAssertTrue(outcome.failedPaths.isEmpty)
        let fm = FileManager.default
        // A real folder, not a link.
        XCTAssertEqual(fileType(at: folders.dst.claudeDir + "/skills"), FileAttributeType.typeDirectory)
        XCTAssertTrue(fm.fileExists(atPath: folders.dst.claudeDir + "/skills/one/SKILL.md"))
        XCTAssertFalse(fm.fileExists(atPath: folders.dst.claudeDir + "/skills/one/auth.json"))
        XCTAssertEqual(outcome.items.first?.entries, 1)
        XCTAssertEqual(outcome.leftOutCount, 1)
        // Changing the copy leaves the original alone.
        try "changed".write(toFile: folders.dst.claudeDir + "/skills/one/SKILL.md", atomically: false, encoding: .utf8)
        XCTAssertEqual(try String(contentsOfFile: root + "/dotfiles/skills/one/SKILL.md", encoding: .utf8), "s")
    }

    func testCopierFollowsNestedLinks() throws {
        let root = try makeTemp()
        defer { try? FileManager.default.removeItem(atPath: root) }
        let folders = try makeFolders(root)
        try write("agent text", to: folders.src.claudeDir + "/agents/x.md")
        try link(folders.src.claudeDir + "/commands/x.md", to: "../agents/x.md")
        try write("central", to: root + "/central/foo/SKILL.md")
        try link(folders.src.claudeDir + "/skills/foo", to: root + "/central/foo")
        let outcome = AccountCopier().run(plan: makePlan(folders.src, folders.dst, rows: [.skills, .commandsAndAgents]))
        XCTAssertTrue(outcome.failedPaths.isEmpty)
        // A relative link inside the source becomes a regular file with the same text.
        XCTAssertEqual(fileType(at: folders.dst.claudeDir + "/commands/x.md"), FileAttributeType.typeRegular)
        XCTAssertEqual(try String(contentsOfFile: folders.dst.claudeDir + "/commands/x.md", encoding: .utf8), "agent text")
        // A link to a folder outside both accounts becomes a real folder with its files.
        XCTAssertEqual(fileType(at: folders.dst.claudeDir + "/skills/foo"), FileAttributeType.typeDirectory)
        XCTAssertEqual(try String(contentsOfFile: folders.dst.claudeDir + "/skills/foo/SKILL.md", encoding: .utf8), "central")
    }

    func testCopierNeverFollowsALinkToANeverCopiedPath() throws {
        let root = try makeTemp()
        defer { try? FileManager.default.removeItem(atPath: root) }
        let folders = try makeFolders(root)
        try write("{}", to: folders.src.claudeDir + "/.credentials.json")
        try write("hist", to: folders.src.claudeDir + "/projects/p/s.jsonl")
        try write("doc", to: folders.src.claudeDir + "/skills/a/SKILL.md")
        try link(folders.src.claudeDir + "/skills/a/creds", to: folders.src.claudeDir + "/.credentials.json")
        try link(folders.src.claudeDir + "/skills/a/log", to: folders.src.claudeDir + "/projects/p/s.jsonl")
        let outcome = AccountCopier().run(plan: makePlan(folders.src, folders.dst, rows: [.skills]))
        XCTAssertTrue(outcome.failedPaths.isEmpty)
        let fm = FileManager.default
        XCTAssertTrue(fm.fileExists(atPath: folders.dst.claudeDir + "/skills/a/SKILL.md"))
        XCTAssertNil(fileType(at: folders.dst.claudeDir + "/skills/a/creds"))
        XCTAssertNil(fileType(at: folders.dst.claudeDir + "/skills/a/log"))
        XCTAssertEqual(outcome.leftOutCount, 2)
    }

    func testCopierStopsAtALinkLoop() throws {
        let root = try makeTemp()
        defer { try? FileManager.default.removeItem(atPath: root) }
        let folders = try makeFolders(root)
        try write("s", to: root + "/dotfiles/skills/one/SKILL.md")
        try link(root + "/dotfiles/skills/one/back", to: root + "/dotfiles/skills")
        try link(folders.src.claudeDir + "/skills", to: root + "/dotfiles/skills")
        let outcome = AccountCopier().run(plan: makePlan(folders.src, folders.dst, rows: [.skills]))
        XCTAssertEqual(outcome.failedPaths.count, 1)
        XCTAssertTrue(outcome.failedPaths.first?.hasSuffix("(link loop)") ?? false)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folders.dst.claudeDir + "/skills/one/SKILL.md"))
    }

    func testCopierDoesNotFollowALinkIntoTheNewAccount() throws {
        let root = try makeTemp()
        defer { try? FileManager.default.removeItem(atPath: root) }
        let folders = try makeFolders(root)
        try write("doc", to: folders.src.claudeDir + "/skills/a/SKILL.md")
        try link(folders.src.claudeDir + "/skills/b", to: folders.dst.claudeDir)
        let outcome = AccountCopier().run(plan: makePlan(folders.src, folders.dst, rows: [.skills]))
        XCTAssertEqual(outcome.failedPaths, ["Claude skills/b (link not followed)"])
        XCTAssertNil(fileType(at: folders.dst.claudeDir + "/skills/b"))
    }

    func testIncompleteSizeIsOverTheCap() throws {
        let root = try makeTemp()
        defer { try? FileManager.default.removeItem(atPath: root) }
        let folders = try makeFolders(root)
        for name in ["a", "b", "c", "d", "e"] {
            try write(name, to: folders.src.claudeDir + "/skills/" + name + ".md")
        }
        let copyPlan = makePlan(folders.src, folders.dst, rows: [.skills])
        let sizes = AccountCopier(maxVisited: 2).sizes(plan: copyPlan)
        XCTAssertTrue(sizes.incomplete)
        XCTAssertEqual(AccountCopyPlan.oversizeQuestion(rowBytes: sizes.rowBytes, incomplete: sizes.incomplete),
                       "This copy holds a very large number of files; copy anyway?")
        XCTAssertFalse(AccountCopier().sizes(plan: copyPlan).incomplete)
    }

    // MARK: - settings.json on disk

    func testCopierCopiesSettingsWithoutTendOrKeys() throws {
        let root = try makeTemp()
        defer { try? FileManager.default.removeItem(atPath: root) }
        let folders = try makeFolders(root)
        let json = #"{"statusLine":{"type":"command","command":"\"/x/keel-statusline.sh\""},"apiKeyHelper":"k.sh","env":{"ANTHROPIC_API_KEY":"abc","ANTHROPIC_MODEL":"opus"},"permissions":{"allow":["Bash"]},"hooks":{"Stop":[{"hooks":[{"type":"command","command":"\"/x/keel-hook.sh\" Stop"}]}]}}"#
        try write(json, to: folders.src.claudeDir + "/settings.json")
        let paths = Paths(home: root)
        try write("ccstatusline", to: paths.origStatusLineDir + "/" + Paths.origKey(forProfileDir: folders.src.claudeDir))
        let outcome = AccountCopier(paths: paths).run(plan: makePlan(folders.src, folders.dst, rows: [.settings]))
        XCTAssertTrue(outcome.failedPaths.isEmpty)
        let target = folders.dst.claudeDir + "/settings.json"
        let attrs = try FileManager.default.attributesOfItem(atPath: target)
        XCTAssertEqual((attrs[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        let text = try String(contentsOfFile: target, encoding: .utf8)
        XCTAssertFalse(text.contains("tend-"))
        XCTAssertTrue(text.contains("ccstatusline"))
        XCTAssertTrue(text.contains("ANTHROPIC_MODEL"))
        XCTAssertTrue(text.contains("permissions"))
        XCTAssertFalse(text.contains("apiKeyHelper"))
        XCTAssertFalse(text.contains("ANTHROPIC_API_KEY"))
        XCTAssertEqual(outcome.items.first?.keysLeftOut, ["apiKeyHelper", "env.ANTHROPIC_API_KEY"])
        XCTAssertTrue(AccountCopyReport.sentence(label: "New", result: outcome).contains("Left out of settings.json:"))
        // The names are what the Add card shows beforehand; the source file is untouched.
        XCTAssertEqual(AccountCopier(paths: paths).settingsKeyNames(claudeDir: folders.src.claudeDir),
                       ["apiKeyHelper", "env.ANTHROPIC_API_KEY"])
        XCTAssertTrue(try String(contentsOfFile: folders.src.claudeDir + "/settings.json", encoding: .utf8).contains("apiKeyHelper"))
    }

    /// The source account's folder is a link (dotfiles), and the saved status line is kept under the folder's real
    /// path only (the key the status line wrapper falls back to): the copy still gets the user's own line.
    func testCopierFindsTheSavedStatusLineUnderTheRealPath() throws {
        let root = try GitFixture.realPath(makeTemp())
        defer { try? FileManager.default.removeItem(atPath: root) }
        let real = root + "/dotfiles/claude"
        let json = #"{"statusLine":{"type":"command","command":"\"/x/keel-statusline.sh\""}}"#
        try write(json, to: real + "/settings.json")
        let src = AccountCopyFolders(claudeDir: root + "/.claude-linked", codexHome: nil)
        let dst = AccountCopyFolders(claudeDir: root + "/.claude-new", codexHome: nil)
        try link(src.claudeDir, to: real)
        try FileManager.default.createDirectory(atPath: dst.claudeDir, withIntermediateDirectories: true, attributes: nil)
        let paths = Paths(home: root)
        try write("my-line.sh", to: paths.origStatusLineDir + "/" + Paths.origKey(forProfileDir: real))
        XCTAssertFalse(FileManager.default.fileExists(atPath: paths.origStatusLineDir + "/"
            + Paths.origKey(forProfileDir: src.claudeDir)), "only the real-path key holds it")
        let outcome = AccountCopier(paths: paths).run(plan: makePlan(src, dst, rows: [.settings]))
        XCTAssertTrue(outcome.failedPaths.isEmpty)
        let text = try String(contentsOfFile: dst.claudeDir + "/settings.json", encoding: .utf8)
        XCTAssertTrue(text.contains("my-line.sh"))
        XCTAssertFalse(text.contains("keel-statusline"))
    }

    func testCopierRefusesInvalidSettings() throws {
        let root = try makeTemp()
        defer { try? FileManager.default.removeItem(atPath: root) }
        let folders = try makeFolders(root)
        try write("{not json", to: folders.src.claudeDir + "/settings.json")
        let outcome = AccountCopier(paths: Paths(home: root)).run(plan: makePlan(folders.src, folders.dst, rows: [.settings]))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folders.dst.claudeDir + "/settings.json"))
        XCTAssertTrue(outcome.failedPaths.contains("settings.json (not valid JSON)"))
        XCTAssertEqual(AccountCopier(paths: Paths(home: root)).settingsKeyNames(claudeDir: folders.src.claudeDir), [])
    }
}
