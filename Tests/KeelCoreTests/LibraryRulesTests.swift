// LibraryRulesTests.swift
// Unit tests for the two rule sets that look at the whole inventory: the local suggestions and the
// "who reads which instruction file" drift check.
import XCTest
@testable import KeelCore

// MARK: - Suggestions

final class LibrarySuggestionTests: XCTestCase {
    private func item(_ name: String, kind: LibraryKind = .skill, agent: LibraryAgent = .claude,
                      profile: String = "Default", source: String = "user", hash: String = "sha256:1",
                      description: String? = "Does a thing") -> LibraryItem {
        LibraryItem(kind: kind, agent: agent, profile: profile, name: name, source: source,
                    path: "~/x/" + name, hash: hash, description: description)
    }

    // MARK: Out of sync

    func testSameSkillWithDifferentContentIsOutOfSync() {
        let result = SuggestionRules.outOfSync([item("pdf", profile: "Work", hash: "sha256:1"),
                                                item("pdf", profile: "Personal", hash: "sha256:2")])
        XCTAssertEqual(result.map { $0.text }, ["Out of sync: pdf differs in Work and Personal."])
        XCTAssertEqual(result.first?.priority, 0)
    }

    func testOutOfSyncAcrossAgentsNamesTheAgents() {
        let result = SuggestionRules.outOfSync([item("pdf", agent: .claude, hash: "sha256:1"),
                                                item("pdf", agent: .codex, hash: "sha256:2")])
        XCTAssertEqual(result.map { $0.text }, ["Out of sync: pdf differs in Claude Code · Default and Codex · Default."])
    }

    func testIdenticalSkillsAreNotOutOfSync() {
        XCTAssertTrue(SuggestionRules.outOfSync([item("pdf", profile: "Work"), item("pdf", profile: "Personal")]).isEmpty)
        XCTAssertTrue(SuggestionRules.outOfSync([item("pdf")]).isEmpty)
        // Skills that come with a plugin are the plugin's business, not the user's copies.
        XCTAssertTrue(SuggestionRules.outOfSync([item("pdf", source: "plugin:a@b", hash: "sha256:1"),
                                                 item("pdf", source: "plugin:a@b", hash: "sha256:2")]).isEmpty)
    }

    // MARK: Missing in another profile

    func testSkillInOneProfileButNotAnother() {
        let result = SuggestionRules.missingAcrossProfiles([item("pdf", profile: "Work")],
                                                           profiles: ["Work", "Personal"])
        XCTAssertEqual(result.map { $0.text }, ["pdf is in Work, not in Personal."])
        XCTAssertEqual(result.first?.priority, 2)
    }

    func testMcpServerInOneProfileButNotAnother() {
        let result = SuggestionRules.missingAcrossProfiles([item("github", kind: .mcp, profile: "Work")],
                                                           profiles: ["Default", "Work"])
        XCTAssertEqual(result.map { $0.text }, ["Connected tool github is in Work, not in Default."])
    }

    func testNothingToSuggestWhenEveryProfileHasIt() {
        let both = [item("pdf", profile: "Work"), item("pdf", profile: "Personal")]
        XCTAssertTrue(SuggestionRules.missingAcrossProfiles(both, profiles: ["Work", "Personal"]).isEmpty)
        // With one profile there is nothing to compare.
        XCTAssertTrue(SuggestionRules.missingAcrossProfiles([item("pdf", profile: "Work")], profiles: ["Work"]).isEmpty)
        // Other tools and plugin items do not count.
        let others = [item("pdf", agent: .codex, profile: "Work"), item("tool", profile: "Work", source: "plugin:a@b")]
        XCTAssertTrue(SuggestionRules.missingAcrossProfiles(others, profiles: ["Work", "Personal"]).isEmpty)
    }

    // MARK: Missing for another agent

    func testMcpServerForOneAgentButNotAnother() {
        let items = [item("github", kind: .mcp, agent: .claude),
                     item("github", kind: .mcp, agent: .codex),
                     item("docs", kind: .mcp, agent: .codex)]
        let result = SuggestionRules.missingAcrossAgents(items)
        XCTAssertEqual(result.map { $0.text }, ["Connected tool docs is set up for Codex, not for Claude Code."])
        XCTAssertEqual(result.first?.priority, 3)
    }

    func testNoAgentSuggestionWhenOnlyOneAgentHasServers() {
        XCTAssertTrue(SuggestionRules.missingAcrossAgents([item("docs", kind: .mcp, agent: .codex)]).isEmpty)
        // Skills do not count, only MCP servers.
        XCTAssertTrue(SuggestionRules.missingAcrossAgents([item("pdf", agent: .claude), item("docs", kind: .mcp, agent: .codex)]).isEmpty)
    }

    func testThreeAgentsAreListedWithAnd() {
        let items = [item("a", kind: .mcp, agent: .claude),
                     item("b", kind: .mcp, agent: .codex),
                     item("c", kind: .mcp, agent: .gemini)]
        let texts = SuggestionRules.missingAcrossAgents(items).map { $0.text }
        XCTAssertEqual(texts, ["Connected tool a is set up for Claude Code, not for Codex and Gemini CLI.",
                               "Connected tool b is set up for Codex, not for Claude Code and Gemini CLI.",
                               "Connected tool c is set up for Gemini CLI, not for Claude Code and Codex."])
    }

    // MARK: Instructions drift

    private func claudeAndAgents(group id: String, title: String, claudeHash: String, agentsHash: String,
                                 claudeRefs: [String] = []) -> InstructionGroup {
        let claude = InstructionFile(name: "CLAUDE.md", path: "~/code/" + id + "/CLAUDE.md", size: 10, modified: nil,
                                     contentHash: claudeHash, references: claudeRefs, agent: .claude)
        let agents = InstructionFile(name: "AGENTS.md", path: "~/code/" + id + "/AGENTS.md", size: 10, modified: nil,
                                     contentHash: agentsHash, agent: .codex)
        return InstructionRules.makeGroup(id: id, title: title, isGlobal: false, files: [claude, agents])
    }

    func testRepoWithDifferentUnlinkedFilesGetsAnInstructionsDriftHint() {
        let group = claudeAndAgents(group: "dunder", title: "dunder", claudeHash: "sha256:1", agentsHash: "sha256:2")
        let result = SuggestionRules.instructionDrift([group])
        XCTAssertEqual(result.map { $0.text },
                       ["dunder · Instructions drift: Claude reads CLAUDE.md, Codex reads AGENTS.md"])
        XCTAssertEqual(result.first?.priority, 1)
    }

    func testImportingTheOtherFileIsNotDrift() {
        let imported = claudeAndAgents(group: "a", title: "a", claudeHash: "sha256:1", agentsHash: "sha256:2",
                                       claudeRefs: ["agents.md"])
        XCTAssertTrue(SuggestionRules.instructionDrift([imported]).isEmpty)
        let same = claudeAndAgents(group: "b", title: "b", claudeHash: "sha256:3", agentsHash: "sha256:3")
        XCTAssertTrue(SuggestionRules.instructionDrift([same]).isEmpty)
    }

    func testManyRepoDriftHintsAreCappedAtThree() {
        let groups = (1...10).map { index in
            claudeAndAgents(group: "repo\(index)", title: "repo\(index)", claudeHash: "sha256:1", agentsHash: "sha256:2")
        }
        let result = SuggestionRules.instructionDrift(groups)
        XCTAssertEqual(SuggestionRules.maxDriftSuggestions, 3)
        XCTAssertEqual(result.count, 3)
        XCTAssertTrue(result[0].text.hasPrefix("repo1 · Instructions drift"))
        XCTAssertFalse(result[0].text.contains("more"))
        XCTAssertTrue(result[2].text.hasSuffix("(and 7 more repos)"))
        // Exactly one over the cap reads in the singular.
        let four = SuggestionRules.instructionDrift(Array(groups.prefix(4)))
        XCTAssertEqual(four.count, 3)
        XCTAssertTrue(four[2].text.hasSuffix("(and 1 more repo)"))
        // Under the cap nothing is added.
        let two = SuggestionRules.instructionDrift(Array(groups.prefix(2)))
        XCTAssertEqual(two.count, 2)
        XCTAssertTrue(two.allSatisfy { !$0.text.contains("more") })
    }

    func testDriftHintsDoNotCrowdOutTheOtherHints() {
        let groups = (1...10).map { index in
            claudeAndAgents(group: "repo\(index)", title: "repo\(index)", claudeHash: "sha256:1", agentsHash: "sha256:2")
        }
        let items = [item("pdf", profile: "Work", hash: "sha256:1"), item("pdf", profile: "Personal", hash: "sha256:2"),
                     item("bare", description: nil)]
        let result = SuggestionRules.make(items: items, instructions: groups, claudeProfiles: ["Work", "Personal"])
        XCTAssertEqual(result.filter { $0.id.hasPrefix("drift:") }.count, 3)
        XCTAssertTrue(result.contains(where: { $0.id.hasPrefix("outofsync:") }))
        XCTAssertTrue(result.contains(where: { $0.text.hasPrefix("bare has no description") }))
    }

    // MARK: Skills without a description

    func testSkillWithoutDescription() {
        let result = SuggestionRules.noDescription([item("pdf", description: nil)])
        XCTAssertEqual(result.map { $0.text }, ["pdf has no description. It may never be picked: add a description."])
        XCTAssertEqual(result.first?.priority, 4)
        XCTAssertFalse(SuggestionRules.noDescription([item("blank", description: "  ")]).isEmpty)
    }

    func testSeveralSkillsWithoutDescriptionAreGroupedInOneHint() {
        let names = ["delta", "alpha", "charlie", "bravo"]
        let result = SuggestionRules.noDescription(names.map { item($0, description: nil) })
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.text,
                       "4 skills have no description (alpha, bravo, charlie and 1 more). They may never be picked: add a description.")
    }

    func testDescribedSkillsAndPluginSkillsAreIgnored() {
        XCTAssertTrue(SuggestionRules.noDescription([item("pdf"),
                                                     item("bundled", source: "plugin:a@b", description: nil),
                                                     item("server", kind: .mcp, description: nil)]).isEmpty)
    }

    // MARK: Putting it together

    func testAtMostEightSuggestionsMostUsefulFirst() {
        var items: [LibraryItem] = []
        for index in 0..<12 {
            items.append(item("skill\(index)", profile: "Work", hash: "sha256:1"))
            items.append(item("skill\(index)", profile: "Personal", hash: "sha256:2"))
        }
        items.append(item("nodesc", description: nil))
        let result = SuggestionRules.make(items: items, instructions: [], claudeProfiles: ["Work", "Personal"])
        XCTAssertEqual(result.count, SuggestionRules.maxSuggestions)
        XCTAssertEqual(SuggestionRules.maxSuggestions, 8)
        XCTAssertTrue(result.allSatisfy { $0.priority == 0 })
    }

    func testOrderingIsStable() {
        let items = [item("pdf", profile: "Work"),
                     item("docs", kind: .mcp, agent: .codex),
                     item("github", kind: .mcp, agent: .claude),
                     item("bare", description: nil)]
        let group = claudeAndAgents(group: "repo", title: "repo", claudeHash: "sha256:1", agentsHash: "sha256:2")
        let first = SuggestionRules.make(items: items, instructions: [group], claudeProfiles: ["Work", "Personal"])
        let second = SuggestionRules.make(items: Array(items.reversed()), instructions: [group], claudeProfiles: ["Work", "Personal"])
        XCTAssertEqual(first, second)
        XCTAssertEqual(first.map { $0.priority }, first.map { $0.priority }.sorted())
        XCTAssertTrue(first.count >= 4)
    }

    func testJoinList() {
        XCTAssertEqual(SuggestionRules.joinList([]), "")
        XCTAssertEqual(SuggestionRules.joinList(["A"]), "A")
        XCTAssertEqual(SuggestionRules.joinList(["A", "B"]), "A and B")
        XCTAssertEqual(SuggestionRules.joinList(["A", "B", "C"]), "A, B and C")
    }
}

// MARK: - Instruction files

final class LibraryInstructionTests: XCTestCase {
    private func file(_ name: String, _ agent: LibraryAgent, hash: String, references: [String] = [],
                      symlinkTo target: String? = nil) -> InstructionFile {
        InstructionFile(name: name, path: "~/code/app/" + name, size: 100, modified: nil, contentHash: hash,
                        isSymlink: target != nil, linkTarget: target, references: references, agent: agent)
    }

    func testSameContentIsInSync() {
        let files = [file("CLAUDE.md", .claude, hash: "sha256:a"), file("AGENTS.md", .codex, hash: "sha256:a")]
        XCTAssertEqual(InstructionRules.drift(of: files), InstructionDrift.inSync)
    }

    func testDifferentContentIsDifferent() {
        let files = [file("CLAUDE.md", .claude, hash: "sha256:a"), file("AGENTS.md", .codex, hash: "sha256:b")]
        XCTAssertEqual(InstructionRules.drift(of: files), InstructionDrift.different)
        XCTAssertTrue(InstructionRules.hasUnlinkedDifference(in: files))
    }

    func testImportingTheOtherFileIsInSync() {
        let claude = file("CLAUDE.md", .claude, hash: "sha256:a", references: ["agents.md"])
        let agents = file("AGENTS.md", .codex, hash: "sha256:b")
        XCTAssertEqual(InstructionRules.drift(of: [claude, agents]), InstructionDrift.inSync)
        XCTAssertFalse(InstructionRules.hasUnlinkedDifference(in: [claude, agents]))
        // The other direction counts too.
        let claudeAlone = file("CLAUDE.md", .claude, hash: "sha256:a")
        let agentsImporting = file("AGENTS.md", .codex, hash: "sha256:b", references: ["claude.md"])
        XCTAssertEqual(InstructionRules.drift(of: [claudeAlone, agentsImporting]), InstructionDrift.inSync)
    }

    func testSymlinkIsInSync() {
        let claude = file("CLAUDE.md", .claude, hash: "sha256:a")
        let agents = file("AGENTS.md", .codex, hash: "sha256:b", symlinkTo: "CLAUDE.md")
        XCTAssertEqual(InstructionRules.drift(of: [claude, agents]), InstructionDrift.inSync)
        XCTAssertFalse(InstructionRules.hasUnlinkedDifference(in: [claude, agents]))
        let farAway = file("AGENTS.md", .codex, hash: "sha256:b", symlinkTo: "/somewhere/else/CLAUDE.md")
        XCTAssertEqual(InstructionRules.drift(of: [claude, farAway]), InstructionDrift.inSync)
        let elsewhere = file("AGENTS.md", .codex, hash: "sha256:b", symlinkTo: "/somewhere/else/OTHER.md")
        XCTAssertEqual(InstructionRules.drift(of: [claude, elsewhere]), InstructionDrift.different)
    }

    func testOnlyOneToolsFileMeansOnlyOne() {
        XCTAssertEqual(InstructionRules.drift(of: [file("CLAUDE.md", .claude, hash: "sha256:a")]), InstructionDrift.onlyOne)
        XCTAssertEqual(InstructionRules.drift(of: [file("AGENTS.md", .codex, hash: "sha256:a")]), InstructionDrift.onlyOne)
        // Two files for the same tool are still one tool.
        let both = [file("CLAUDE.md", .claude, hash: "sha256:a"), file(".claude/CLAUDE.md", .claude, hash: "sha256:b")]
        XCTAssertEqual(InstructionRules.drift(of: both), InstructionDrift.onlyOne)
        XCTAssertEqual(InstructionRules.drift(of: []), InstructionDrift.onlyOne)
    }

    func testThreeToolsMustAllBeConnected() {
        let claude = file("CLAUDE.md", .claude, hash: "sha256:a")
        let agents = file("AGENTS.md", .codex, hash: "sha256:a")
        let gemini = file("GEMINI.md", .gemini, hash: "sha256:z")
        XCTAssertEqual(InstructionRules.drift(of: [claude, agents, gemini]), InstructionDrift.different)
        let geminiImporting = file("GEMINI.md", .gemini, hash: "sha256:z", references: ["agents.md"])
        XCTAssertEqual(InstructionRules.drift(of: [claude, agents, geminiImporting]), InstructionDrift.inSync)
    }

    func testDriftIsJudgedPerToolNotPerFile() {
        // CLAUDE.md imports AGENTS.md; .claude/CLAUDE.md is a second Claude file with other text.
        let claude = file("CLAUDE.md", .claude, hash: "sha256:a", references: ["agents.md"])
        let claudeInner = file(".claude/CLAUDE.md", .claude, hash: "sha256:b")
        let agents = file("AGENTS.md", .codex, hash: "sha256:c")
        XCTAssertEqual(InstructionRules.drift(of: [claude, claudeInner, agents]), InstructionDrift.inSync)
        XCTAssertFalse(InstructionRules.hasUnlinkedDifference(in: [claude, claudeInner, agents]))
        // Two Claude files that differ from each other are not drift between tools.
        let plainClaude = file("CLAUDE.md", .claude, hash: "sha256:a")
        let same = file("AGENTS.md", .codex, hash: "sha256:a")
        XCTAssertEqual(InstructionRules.drift(of: [plainClaude, claudeInner, same]), InstructionDrift.inSync)
        // But Claude files with nothing in common with the Codex file are drift.
        XCTAssertEqual(InstructionRules.drift(of: [plainClaude, claudeInner, agents]), InstructionDrift.different)
    }

    func testBigFilesDescribedBySizeAreNotTreatedAsEqualByAccident() {
        let a = file("CLAUDE.md", .claude, hash: "size:2000000,mtime:1")
        let b = file("AGENTS.md", .codex, hash: "size:2000000,mtime:2")
        XCTAssertEqual(InstructionRules.drift(of: [a, b]), InstructionDrift.different)
    }

    func testReferencesInText() {
        XCTAssertEqual(InstructionRules.references(in: "See @AGENTS.md for the rules.\n"), ["agents.md"])
        XCTAssertEqual(InstructionRules.references(in: "@./docs/rules.md\n@~/notes/team.md"), ["rules.md", "team.md"])
        XCTAssertEqual(InstructionRules.references(in: "Read [the rules](docs/AGENTS.md#top) first"), ["agents.md"])
        XCTAssertEqual(InstructionRules.references(in: "mail me@example.md or visit https://example.com/readme.txt"), [])
        XCTAssertEqual(InstructionRules.references(in: "No imports here"), [])
        XCTAssertEqual(InstructionRules.references(in: ""), [])
    }

    func testWhoReadsWhat() {
        XCTAssertEqual(InstructionRules.readers(forFileName: "CLAUDE.md"), ["Claude Code"])
        XCTAssertEqual(InstructionRules.readers(forFileName: ".claude/CLAUDE.md"), ["Claude Code"])
        XCTAssertEqual(InstructionRules.readers(forFileName: "AGENTS.md"), ["Codex", "Cursor", "opencode"])
        XCTAssertEqual(InstructionRules.readers(forFileName: "GEMINI.md"), ["Gemini CLI"])
        XCTAssertEqual(InstructionRules.readers(forFileName: "README.md"), [])
        let files = [file("AGENTS.md", .codex, hash: "sha256:a"), file("CLAUDE.md", .claude, hash: "sha256:a")]
        XCTAssertEqual(InstructionRules.readers(forFiles: files), ["Claude Code", "Codex", "Cursor", "opencode"])
    }

    func testTheGlobalAgentsFileIsReadByCodexOnly() {
        XCTAssertEqual(InstructionRules.readers(forFileName: "AGENTS.md", isGlobal: true), ["Codex"])
        XCTAssertEqual(InstructionRules.readers(forFileName: "CLAUDE.md", isGlobal: true), ["Claude Code"])
        let files = [file("AGENTS.md", .codex, hash: "sha256:a"), file("CLAUDE.md", .claude, hash: "sha256:a"),
                     file("GEMINI.md", .gemini, hash: "sha256:a")]
        XCTAssertEqual(InstructionRules.readers(forFiles: files, isGlobal: true), ["Claude Code", "Codex", "Gemini CLI"])
        let group = InstructionRules.makeGroup(id: "global", title: "Global", isGlobal: true, files: files)
        XCTAssertEqual(group.readers, ["Claude Code", "Codex", "Gemini CLI"])
        // A repo's AGENTS.md is read by the others as well.
        XCTAssertEqual(InstructionRules.readers(forFiles: files, isGlobal: false),
                       ["Claude Code", "Codex", "Gemini CLI", "Cursor", "opencode"])
    }

    func testDriftWords() {
        let one = [file("CLAUDE.md", .claude, hash: "sha256:a")]
        XCTAssertEqual(InstructionRules.driftWord(.inSync, files: one), "in sync")
        XCTAssertEqual(InstructionRules.driftWord(.different, files: one), "different")
        XCTAssertEqual(InstructionRules.driftWord(.onlyOne, files: one), "only CLAUDE.md")
        XCTAssertEqual(InstructionRules.driftWord(.onlyOne, files: []), "only one file")
    }

    func testMakeGroupFillsInDriftAndReaders() {
        let files = [file("CLAUDE.md", .claude, hash: "sha256:a"), file("AGENTS.md", .codex, hash: "sha256:b")]
        let group = InstructionRules.makeGroup(id: "repo:~/code/app", title: "app", isGlobal: false, files: files)
        XCTAssertEqual(group.drift, InstructionDrift.different)
        XCTAssertEqual(group.readers, ["Claude Code", "Codex", "Cursor", "opencode"])
        XCTAssertEqual(group.title, "app")
        XCTAssertFalse(group.isGlobal)
    }
}
