// LibraryContentBuilderTests.swift
// Tests for LibraryContentBuilder (Sources/Keel/Library): the pure function that turns a scan result into the
// display models of the Skills tab. Built from small hand-made snapshots; no AppModel, no disk. Dates are
// fixed (`now`), and the only text formatting involved (Fmt.relative, Fmt.bytes) does not read the locale.
import XCTest
import KeelCore
@testable import Keel

final class LibraryContentBuilderTests: XCTestCase {

    /// 2023-11-14T22:13:20Z. Every relative time below is worked out from this.
    private let now = Date(timeIntervalSince1970: 1_700_000_000)
    private let day: TimeInterval = 86_400

    // MARK: - Helpers

    private func item(_ kind: LibraryKind = .skill, _ agent: LibraryAgent = .claude, profile: String = "Default",
                      name: String, source: String = "user", path: String = "",
                      hash: String = "sha256:0123456789abcdef", approximate: Bool = false, version: String? = nil,
                      description: String? = nil, envKeys: [String]? = nil, command: String? = nil,
                      enabled: Bool? = nil, isTend: Bool = false, profileKey: String? = nil) -> LibraryItem {
        LibraryItem(kind: kind, agent: agent, profile: profile, name: name, source: source, path: path,
                    hash: hash, approximate: approximate, version: version, description: description,
                    envKeys: envKeys, command: command, enabled: enabled, isTend: isTend, profileKey: profileKey)
    }

    private func lockItem(_ kind: String = "skill", _ agent: String = "claude", profile: String = "Default",
                          name: String, source: String = "user", path: String = "",
                          description: String? = nil, command: String? = nil,
                          profileKey: String? = nil) -> LockItem {
        LockItem(kind: kind, agent: agent, profile: profile, name: name, source: source, path: path,
                 hash: "sha256:ffffffffffffffff", description: description, command: command,
                 profileKey: profileKey)
    }

    private func snapshot(items: [LibraryItem] = [], findings: [SecurityFinding] = [],
                          instructions: [InstructionGroup] = [], suggestions: [LibrarySuggestion] = [],
                          notes: [String] = []) -> LibrarySnapshot {
        LibrarySnapshot(items: items, findings: findings, instructions: instructions, suggestions: suggestions,
                        notes: notes, scannedAt: now.addingTimeInterval(-2 * day))
    }

    /// `open` / `closed` are the sections the person opened or closed (Skills is open by default).
    private func build(_ snap: LibrarySnapshot, hasSnapshot: Bool = true, scanning: Bool = false,
                       baseline: Lockfile? = nil, comparison: LockComparison? = nil,
                       expanded: Set<String> = [],
                       open openSet: Set<String> = LibraryContentBuilder.defaultOpenSections, closed: Set<String> = [],
                       skillCount: Int? = nil, skillProblems: Int = 0) -> LibraryContent {
        LibraryContentBuilder.build(snapshot: snap, hasSnapshot: hasSnapshot, scanning: scanning,
                                    baseline: baseline, comparison: comparison, expanded: expanded,
                                    openSections: openSet, closedSections: closed,
                                    skillCount: skillCount, skillProblems: skillProblems, now: now)
    }

    private func comparison(statuses: [String: LibraryStatus] = [:], missing: [LockItem] = [],
                            same: Int = 0, changed: Int = 0, new: Int = 0) -> LockComparison {
        LockComparison(statuses: statuses, missing: missing, sameCount: same, changedCount: changed, newCount: new)
    }

    /// A lockfile written exactly one day before `now`.
    private func lockfile(items: [LockItem] = []) -> Lockfile {
        Lockfile(createdAt: "2023-11-13T22:13:20Z", appVersion: "0.10.0", items: items)
    }

    // MARK: - Phase and the "More" menu

    func testNoScanYetIsLoading() {
        let content = build(.empty, hasSnapshot: false)
        XCTAssertEqual(content.phase, .loading)
        XCTAssertEqual(content.summary.title, "Skills")
        XCTAssertFalse(content.summary.canSave)
        XCTAssertFalse(content.summary.canExport)
        XCTAssertFalse(content.summary.canCompare)
        XCTAssertTrue(content.sections.isEmpty)
        XCTAssertEqual(content.summary.line, "")
        XCTAssertNil(content.summary.problemText)
    }

    func testFinishedScanWithNothingFoundIsEmpty() {
        let content = build(.empty)
        XCTAssertEqual(content.phase, .empty)
        XCTAssertEqual(content.summary.problemCount, 0)
        XCTAssertEqual(content.summary.line, "Nothing installed yet")
        XCTAssertFalse(content.summary.canSave, "nothing to save and no lockfile to replace")
        XCTAssertFalse(content.summary.canExport, "an empty file helps nobody")
        XCTAssertTrue(content.summary.canCompare, "a Mac with nothing installed can still be compared")
    }

    func testAnEmptyScanCanOverwriteAnExistingLockfile() {
        let content = build(.empty, baseline: lockfile())
        XCTAssertTrue(content.summary.canSave)
        XCTAssertFalse(content.summary.canExport)
    }

    func testNothingCanBeSavedOrExportedWhileScanning() {
        let content = build(snapshot(items: [item(name: "pdf")]), scanning: true)
        XCTAssertFalse(content.summary.canSave)
        XCTAssertFalse(content.summary.canExport)
        XCTAssertFalse(content.summary.canCompare)
        let done = build(snapshot(items: [item(name: "pdf")]))
        XCTAssertTrue(done.summary.canSave)
        XCTAssertTrue(done.summary.canExport)
        XCTAssertTrue(done.summary.canCompare)
    }

    func testAMissingLockItemAloneIsNotAnEmptyScan() {
        let content = build(.empty, baseline: lockfile(), comparison: comparison(missing: [lockItem(name: "old")]))
        XCTAssertEqual(content.phase, .ready)
    }

    // MARK: - The sections: order, counts, what is open

    private let sectionIds = ["skills", "mcp", "commands", "agents", "hooks", "plugins", "instructions"]

    func testEverySectionIsBuiltInOrderEvenWhenEmpty() {
        let content = build(snapshot(items: [item(name: "pdf")]))
        XCTAssertEqual(content.sections.map { $0.id }, sectionIds)
        XCTAssertEqual(content.sections.map { $0.title },
                       ["Skills", "Connected tools (MCP)", "Commands", "Sub-agents", "Hooks", "Plugins",
                        "Instruction files"])
        XCTAssertEqual(content.sections.map { $0.count }, [1, 0, 0, 0, 0, 0, 0])
        XCTAssertTrue(content.sections.allSatisfy { !$0.subtitle.isEmpty }, "each section says what the kind is")
    }

    func testSkillsStartsOpenAndTheRestStartClosed() {
        let snap = snapshot(items: [
            item(name: "pdf"), item(.mcp, name: "github", command: "npx github-mcp"),
            item(.command, name: "review"), item(.agent, name: "planner"),
            item(.hook, name: "stop-hook", command: "keel-hook"), item(.plugin, name: "pdf@tools")
        ])
        let content = build(snap)
        XCTAssertEqual(content.sections.map { $0.isExpanded }, [true, false, false, false, false, false, false])
        XCTAssertEqual(content.sections.map { $0.count }, [1, 1, 1, 1, 1, 1, 0])
        XCTAssertEqual(content.sections.map { $0.trailing }, ["1", "1", "1", "1", "1", "1", "0"])
        for section in content.sections where section.id != "skills" {
            XCTAssertTrue(section.groups.isEmpty, "a closed section builds no groups")
            XCTAssertTrue(section.instructions.isEmpty)
        }
        XCTAssertTrue(content.section("skills")?.groups.isEmpty ?? false,
                      "Skill files by tool is closed inside the open Skills section")
    }

    func testAPersonOpenedSectionIsOpenAndASectionTheyClosedStaysClosed() {
        let snap = snapshot(items: [item(name: "pdf"), item(.mcp, name: "github")])
        let content = build(snap, open: ["mcp"], closed: ["skills"])
        XCTAssertEqual(content.section("mcp")?.isExpanded, true)
        XCTAssertEqual(content.section("skills")?.isExpanded, false)
        XCTAssertEqual(content.section("mcp")?.groups.count, 1, "an open section builds its groups")
    }

    func testSectionOpenRule() {
        typealias B = LibraryContentBuilder
        XCTAssertFalse(B.isSectionOpen("mcp", hasProblem: false, open: [], closed: []))
        XCTAssertTrue(B.isSectionOpen("mcp", hasProblem: false, open: ["mcp"], closed: []))
        XCTAssertTrue(B.isSectionOpen("mcp", hasProblem: true, open: [], closed: []), "a problem opens it")
        XCTAssertFalse(B.isSectionOpen("mcp", hasProblem: true, open: [], closed: ["mcp"]),
                       "unless the person closed it")
        XCTAssertTrue(B.isSectionOpen("mcp", hasProblem: true, open: ["mcp"], closed: ["mcp"]))
        XCTAssertEqual(B.defaultOpenSections, ["skills"])
    }

    func testEmptySectionsHaveOneLineEmptyState() {
        let content = build(snapshot(items: [item(name: "pdf")]), open: ["skills", "mcp", "instructions"])
        XCTAssertNil(content.section("skills")?.emptyText)
        XCTAssertEqual(content.section("mcp")?.emptyText, "No connected tools found.")
        XCTAssertEqual(content.section("agents")?.emptyText, "No sub-agents found.")
        XCTAssertEqual(content.section("instructions")?.emptyText, "No instruction files found.")
        XCTAssertEqual(content.section("mcp")?.isExpanded, true)
        XCTAssertTrue(content.section("mcp")?.groups.isEmpty ?? false)
    }

    func testSummaryLineCountsKindsThatHaveSomething() {
        let snap = snapshot(items: [
            item(name: "pdf"), item(name: "deploy"), item(.skill, .codex, name: "lint"),
            item(.mcp, name: "github"), item(.mcp, name: "notes"),
            item(.agent, name: "planner"), item(.hook, name: "stop-hook", command: "keel-hook")
        ])
        let content = build(snap)
        XCTAssertEqual(content.summary.line, "3 skills \u{00B7} 2 connected tools \u{00B7} 1 sub-agent \u{00B7} 1 hook")
        XCTAssertNil(content.summary.problemText)
        XCTAssertEqual(content.summary.problemCount, 0)
    }

    func testSkillCountByNameOverridesTheFolderCount() {
        // "lint" is in two tools, so there are three folders but two skills.
        let snap = snapshot(items: [item(name: "lint"), item(.skill, .codex, name: "lint"), item(name: "pdf")])
        let content = build(snap, skillCount: 2)
        XCTAssertEqual(content.section("skills")?.count, 2)
        XCTAssertEqual(content.section("skills")?.trailing, "2")
        XCTAssertTrue(content.summary.line.hasPrefix("2 skills"))
    }

    // MARK: - Open sections

    func testOpenSkillFilesListBuildsGroupsInToolOrderAndOnlyOpenGroupsGetRows() {
        let snap = snapshot(items: [
            item(.skill, .codex, name: "lint"),
            item(name: "pdf", description: "Read PDFs"),
            item(name: "deploy")
        ])
        let open: Set<String> = [
            LibraryContentBuilder.sectionKey("skills"),
            LibraryContentBuilder.groupKey("skills|claude|Default")
        ]
        let content = build(snap, expanded: open)
        guard let files = content.section("skills") else { return XCTFail("the skill section is missing") }
        XCTAssertTrue(files.isExpanded)
        XCTAssertTrue(files.filesOpen)
        XCTAssertEqual(files.groups.map { $0.title }, ["Claude Code \u{00B7} Default", "Codex \u{00B7} Default"])
        let claude = files.groups[0]
        XCTAssertEqual(claude.id, "skills|claude|Default")
        XCTAssertEqual(claude.countText, "2")
        XCTAssertNil(claude.reviewText)
        XCTAssertTrue(claude.isExpanded)
        XCTAssertFalse(claude.isStatic)
        XCTAssertEqual(claude.badge, LibraryBadges.badge(for: .claude))
        XCTAssertEqual(claude.rows.map { $0.name }, ["deploy", "pdf"], "sorted by name, ignoring case")
        XCTAssertEqual(claude.rows[0].detail, "No description")
        XCTAssertEqual(claude.rows[1].detail, "Read PDFs")
        XCTAssertEqual(claude.hiddenCount, 0)
        let codex = files.groups[1]
        XCTAssertEqual(codex.countText, "1")
        XCTAssertFalse(codex.isExpanded)
        XCTAssertTrue(codex.rows.isEmpty)
        XCTAssertEqual(codex.badge, LibraryBadges.badge(for: .codex))
    }

    func testTheOnlyGroupOfASectionIsStaticAndAlwaysOpen() {
        let content = build(snapshot(items: [item(.mcp, name: "github"), item(.mcp, name: "notes")]), open: ["mcp"])
        guard let group = content.section("mcp")?.groups.first else { return XCTFail("no group") }
        XCTAssertTrue(group.isStatic)
        XCTAssertTrue(group.isExpanded)
        XCTAssertEqual(group.rows.map { $0.name }, ["github", "notes"])
    }

    func testRowsShowTheFirstEightThenShowAll() {
        let many = (0..<(LibraryContentBuilder.maxRowsPerGroup + 5)).map { index in
            item(.mcp, name: String(format: "tool-%03d", index))
        }
        let content = build(snapshot(items: many), open: ["mcp"])
        guard let group = content.section("mcp")?.groups.first else { return XCTFail("no group") }
        XCTAssertEqual(group.countText, "\(LibraryContentBuilder.maxRowsPerGroup + 5)")
        XCTAssertEqual(group.rows.count, LibraryContentBuilder.firstRows)
        XCTAssertEqual(LibraryContentBuilder.firstRows, 8)
        XCTAssertEqual(group.hiddenCount, LibraryContentBuilder.maxRowsPerGroup + 5 - 8)
        XCTAssertEqual(group.rowTotal, LibraryContentBuilder.maxRowsPerGroup + 5)
        XCTAssertFalse(group.canShowFewer)
        XCTAssertEqual(group.rows.first?.name, "tool-000")

        let all = build(snapshot(items: many), expanded: [LibraryContentBuilder.allKey(group.id)], open: ["mcp"])
        guard let full = all.section("mcp")?.groups.first else { return XCTFail("no group") }
        XCTAssertEqual(full.rows.count, LibraryContentBuilder.maxRowsPerGroup, "Show all is still capped")
        XCTAssertEqual(full.hiddenCount, 5)
        XCTAssertTrue(full.canShowFewer)
    }

    func testAGroupWithEightRowsHasNothingToShowAll() {
        let eight = (0..<8).map { item(.hook, name: "h\($0)", command: "run") }
        let group = build(snapshot(items: eight), open: ["hooks"]).section("hooks")?.groups.first
        XCTAssertEqual(group?.rows.count, 8)
        XCTAssertEqual(group?.hiddenCount, 0)
    }

    func testCommandsAndSubAgentsAreTheirOwnSections() {
        let snap = snapshot(items: [
            item(.agent, name: "planner"),
            item(.command, name: "review")
        ])
        let content = build(snap, open: ["commands", "agents"])
        XCTAssertEqual(content.section("commands")?.groups.first?.rows.map { $0.name }, ["review"])
        XCTAssertEqual(content.section("agents")?.groups.first?.rows.map { $0.name }, ["planner"])
        XCTAssertNil(content.section("commands")?.groups.first?.rows.first?.footnote,
                     "no need to say Command or Sub-agent: the section says it")
    }

    // MARK: - Lockfile comparison

    func testMissingLockItemsAreListedUnderTheProfilesCurrentName() {
        // The profile was renamed from "Work" to "Job": same key, new label.
        let installed = item(profile: "Job", name: "pdf", profileKey: ".claude-work")
        let gone = lockItem(profile: "Work", name: "old", path: "~/.claude-work/skills/old",
                            profileKey: ".claude-work")
        let compared = comparison(statuses: [installed.id: .changed], missing: [gone], changed: 1)
        let open: Set<String> = [
            LibraryContentBuilder.sectionKey("skills"),
            LibraryContentBuilder.groupKey("skills|claude|Job")
        ]
        let content = build(snapshot(items: [installed]), baseline: lockfile(items: [gone]),
                            comparison: compared, expanded: open)
        guard let files = content.section("skills") else { return XCTFail("no skill section") }
        XCTAssertEqual(files.trailing, "1 \u{00B7} 1 missing")
        XCTAssertEqual(files.groups.count, 1, "the missing item joins the renamed profile's group")
        let group = files.groups[0]
        XCTAssertEqual(group.title, "Claude Code \u{00B7} Job")
        XCTAssertEqual(group.countText, "1")
        XCTAssertEqual(group.reviewText, "2 to review")
        XCTAssertEqual(group.rows.map { $0.name }, ["old", "pdf"])
        XCTAssertTrue(group.rows[0].isMissing)
        XCTAssertEqual(group.rows[0].statusText, "Missing")
        XCTAssertFalse(group.rows[1].isMissing)
        XCTAssertEqual(group.rows[1].statusText, "Changed")
        XCTAssertEqual(group.rows[1].statusTone, .warn)
    }

    func testAnUnchangedItemNeedsNoReview() {
        let installed = item(name: "pdf")
        let compared = comparison(statuses: [installed.id: .same], same: 1)
        let open: Set<String> = [
            LibraryContentBuilder.sectionKey("skills"),
            LibraryContentBuilder.groupKey("skills|claude|Default")
        ]
        let content = build(snapshot(items: [installed]), baseline: lockfile(), comparison: compared, expanded: open)
        XCTAssertNil(content.section("skills")?.groups.first?.reviewText)
        XCTAssertNil(content.section("skills")?.groups.first?.rows.first?.statusText)
    }

    func testMissingNonSkillItemsAreCountedInTheirSection() {
        let gone = lockItem("mcp", "claude", name: "github", command: "npx github-mcp")
        let content = build(.empty, baseline: lockfile(items: [gone]), comparison: comparison(missing: [gone]))
        XCTAssertEqual(content.phase, .ready)
        XCTAssertEqual(content.section("mcp")?.trailing, "0 \u{00B7} 1 missing")
        XCTAssertNil(content.section("mcp")?.emptyText, "something is missing, so it is not empty")
    }

    func testUnknownKindsAndToolsFromANewerLockfileAreIgnoredInTheLists() {
        let odd = lockItem("gizmo", "zed", name: "thing")
        let content = build(snapshot(items: [item(name: "pdf")]), baseline: lockfile(items: [odd]),
                            comparison: comparison(missing: [odd]))
        XCTAssertEqual(content.section("skills")?.trailing, "1")
    }

    // MARK: - Details

    func testDetailsAreOnlyBuiltWhileOpen() {
        let snap = snapshot(items: [item(name: "pdf")])
        XCTAssertFalse(build(snap).summary.detailsOpen)
        XCTAssertTrue(build(snap).summary.detailsLines.isEmpty)
        let open = build(snap, expanded: [LibraryContentBuilder.detailsKey])
        XCTAssertTrue(open.summary.detailsOpen)
        XCTAssertEqual(open.summary.detailsLines.count, 3)
        XCTAssertEqual(open.summary.detailsLines[0], "Scanned 2 d ago")
        XCTAssertEqual(open.summary.detailsLines[1], "No lockfile yet")
        XCTAssertTrue(open.summary.detailsLines[2].hasPrefix("A snapshot is a lockfile"))
    }

    func testDetailsStayShutBeforeTheFirstScan() {
        let content = build(.empty, hasSnapshot: false, expanded: [LibraryContentBuilder.detailsKey])
        XCTAssertFalse(content.summary.detailsOpen)
        XCTAssertTrue(content.summary.detailsLines.isEmpty)
    }

    func testLockLine() {
        XCTAssertEqual(LibraryContentBuilder.lockLine(baseline: nil, comparison: nil, now: now), "No lockfile yet")
        XCTAssertEqual(LibraryContentBuilder.lockLine(baseline: lockfile(), comparison: nil, now: now),
                       "Lockfile saved 1 d ago")
        XCTAssertEqual(LibraryContentBuilder.lockLine(baseline: lockfile(), comparison: comparison(same: 4), now: now),
                       "Lockfile saved 1 d ago \u{00B7} no changes")
        let gone = lockItem(name: "old")
        let mixed = comparison(missing: [gone], changed: 2, new: 1)
        XCTAssertEqual(LibraryContentBuilder.lockLine(baseline: lockfile(), comparison: mixed, now: now),
                       "Lockfile saved 1 d ago \u{00B7} 2 changed \u{00B7} 1 new \u{00B7} 1 missing")
    }

    func testLockLineWithUnreadableDateOmitsTheAge() {
        let odd = Lockfile(createdAt: "yesterday", appVersion: "0.10.0", items: [])
        XCTAssertEqual(LibraryContentBuilder.lockLine(baseline: odd, comparison: nil, now: now), "Lockfile saved")
    }

    // MARK: - Needs attention

    private func finding(_ level: SecurityLevel, _ owner: LibraryItem, file: String = "SKILL.md", line: Int = 1,
                         _ reason: String) -> SecurityFinding {
        SecurityFinding(level: level, itemId: owner.id, file: file, line: line, reason: reason)
    }

    func testFindingsAreOnTheRowAndCountedInTheirSection() {
        let deploy = item(name: "deploy", path: "~/.claude/skills/deploy")
        let notes = item(.mcp, name: "notes")
        let quiet = item(name: "quiet")
        let findings = [
            finding(.warning, deploy, file: "SKILL.md", line: 3, "Reads your SSH keys"),
            finding(.critical, deploy, file: "run.sh", line: 9, "Pipes a download straight into a shell"),
            finding(.warning, notes, file: "settings", line: 0, "Runs a command with sudo"),
            finding(.info, quiet, "Mentions an API key")
        ]
        let content = build(snapshot(items: [deploy, notes, quiet], findings: findings))
        XCTAssertEqual(content.section("skills")?.problemCount, 1, "an info-only item is not a problem")
        XCTAssertEqual(content.section("mcp")?.problemCount, 1)
        XCTAssertEqual(content.section("hooks")?.problemCount, 0)
        XCTAssertEqual(content.summary.problemCount, 2)
        XCTAssertEqual(content.summary.problemText, "2 need a look")
        XCTAssertEqual(content.firstProblemSectionId, "skills")
        XCTAssertEqual(content.section("mcp")?.isExpanded, true, "a section with a problem opens itself")
        XCTAssertEqual(content.section("mcp")?.groups.first?.rows.first?.finding?.levelWord, "Warning")

        // The skill row is in "Skill files by tool", which stays open while a skill has a finding.
        guard let files = content.section("skills") else { return XCTFail("no skill section") }
        XCTAssertTrue(files.filesOpen)
        let rows = files.groups.first?.rows ?? []
        XCTAssertEqual(rows.map { $0.name }, ["deploy", "quiet"], "the item with a finding comes first")
        guard let first = rows.first?.finding else { return XCTFail("no finding on the row") }
        XCTAssertEqual(first.itemId, deploy.id)
        XCTAssertEqual(first.levelWord, "Critical")
        XCTAssertEqual(first.tone, .crit)
        XCTAssertEqual(first.firstReason, "Pipes a download straight into a shell")
        XCTAssertEqual(first.details, ["run.sh:9 \u{00B7} Pipes a download straight into a shell",
                                       "SKILL.md:3 \u{00B7} Reads your SSH keys"])
        XCTAssertEqual(first.buttonTitle, "Show me")
        XCTAssertFalse(first.isExpanded)
        XCTAssertNil(rows[1].finding)
        XCTAssertEqual(content.section("mcp")?.groups.first?.rows.first?.finding?.details,
                       ["settings \u{00B7} Runs a command with sudo"], "line 0 shows no number")
    }

    func testAnOpenFindingSaysHide() {
        let deploy = item(name: "deploy")
        let findings = [finding(.warning, deploy, "Reads your SSH keys")]
        let content = build(snapshot(items: [deploy], findings: findings),
                            expanded: [LibraryContentBuilder.findingKey(deploy.id)])
        let found = content.section("skills")?.groups.first?.rows.first?.finding
        XCTAssertEqual(found?.buttonTitle, "Hide")
        XCTAssertEqual(found?.isExpanded, true)
    }

    func testASectionWithAProblemStaysClosedWhenThePersonClosedIt() {
        let notes = item(.mcp, name: "notes")
        let content = build(snapshot(items: [notes], findings: [finding(.warning, notes, "Runs a command with sudo")]),
                            closed: ["mcp"])
        XCTAssertEqual(content.section("mcp")?.problemCount, 1, "the pill and the count stay")
        XCTAssertEqual(content.section("mcp")?.isExpanded, false)
        XCTAssertTrue(content.section("mcp")?.groups.isEmpty ?? false)
    }

    func testAGroupWithAFindingStaysOpenAmongSeveral() {
        let bad = item(.mcp, .codex, name: "bad")
        let fine = item(.mcp, .claude, name: "fine")
        let content = build(snapshot(items: [bad, fine], findings: [finding(.critical, bad, "Bad")]))
        let groups = content.section("mcp")?.groups ?? []
        XCTAssertEqual(groups.map { $0.isExpanded }, [false, true], "Claude Code (fine) is closed, Codex (bad) is open")
        XCTAssertFalse(groups[0].isStatic)
    }

    func testSkillsThatNeedAFixAddToTheSkillsSectionAndTheSummary() {
        let content = build(snapshot(items: [item(name: "pdf")]), skillProblems: 2)
        XCTAssertEqual(content.section("skills")?.problemCount, 2)
        XCTAssertEqual(content.summary.problemText, "2 need a look")
        let one = build(snapshot(items: [item(name: "pdf")]), skillProblems: 1)
        XCTAssertEqual(one.summary.problemText, "1 needs a look")
        // Closing a section takes it out of the open set too (LibraryViewModel), so it is closed, not open.
        XCTAssertTrue(build(snapshot(items: [item(name: "pdf")]), open: [], closed: ["skills"], skillProblems: 1)
            .section("skills")?.isExpanded == false)
    }

    func testAFindingForAnItemThatIsNotInstalledIsIgnored() {
        let ghost = item(name: "ghost")
        let content = build(snapshot(items: [item(name: "pdf")], findings: [finding(.critical, ghost, "Bad")]))
        XCTAssertEqual(content.summary.problemCount, 0)
        XCTAssertNil(content.firstProblemSectionId)
    }

    // MARK: - Suggestions and notes

    func testSuggestionsAndNotesPassThrough() {
        let snap = snapshot(items: [item(name: "pdf")],
                            suggestions: [LibrarySuggestion(id: "dup", text: "Two copies of pdf", priority: 1)],
                            notes: ["~/.claude.json is larger than 64 MB, so it was skipped"])
        let content = build(snap)
        XCTAssertEqual(content.suggestions.map { $0.id }, ["dup"])
        XCTAssertEqual(content.suggestions.map { $0.text }, ["Two copies of pdf"])
        XCTAssertEqual(content.notes, ["~/.claude.json is larger than 64 MB, so it was skipped"])
    }

    // MARK: - Instruction files

    private func instructionFile(_ name: String, size: UInt64, modified: Date? = nil,
                                 agent: LibraryAgent) -> InstructionFile {
        InstructionFile(name: name, path: "~/work/" + name, size: size, modified: modified,
                        contentHash: "sha256:aaaa", agent: agent)
    }

    private func instructionSnapshot() -> LibrarySnapshot {
        let global = InstructionGroup(
            id: "global", title: "Global", isGlobal: true,
            files: [instructionFile("CLAUDE.md", size: 2_048, modified: now.addingTimeInterval(-3 * 3_600), agent: .claude),
                    instructionFile("AGENTS.md", size: 1_024, agent: .codex)],
            drift: .inSync, readers: ["Claude Code", "Codex"])
        let alpha = InstructionGroup(id: "repo:alpha", title: "alpha", isGlobal: false,
                                     files: [instructionFile("CLAUDE.md", size: 100, agent: .claude)],
                                     drift: .onlyOne, readers: ["Claude Code"])
        let beta = InstructionGroup(id: "repo:beta", title: "beta", isGlobal: false,
                                    files: [instructionFile("AGENTS.md", size: 100, agent: .codex)],
                                    drift: .onlyOne, readers: ["Codex"])
        return snapshot(instructions: [global, alpha, beta])
    }

    func testInstructionFilesAreCountedButNotBuiltWhileClosed() {
        let content = build(instructionSnapshot())
        guard let section = content.section("instructions") else { return XCTFail("no section") }
        XCTAssertFalse(section.isExpanded)
        XCTAssertEqual(section.count, 2, "the global row and one quiet line for the single-file repos")
        XCTAssertEqual(section.trailing, "2")
        XCTAssertTrue(section.instructions.isEmpty)
        XCTAssertEqual(content.phase, .ready, "instruction files alone are something")
    }

    func testOpenInstructionFilesShowGlobalRowAndOneQuietLineForSingleFileRepos() {
        let content = build(instructionSnapshot(), open: ["instructions"])
        guard let section = content.section("instructions") else { return XCTFail("no section") }
        XCTAssertTrue(section.isExpanded)
        XCTAssertEqual(section.count, 2)
        XCTAssertEqual(section.instructionsMore, 0)
        XCTAssertEqual(section.instructions.map { $0.id }, ["global", "repos-one-file"])

        let global = section.instructions[0]
        XCTAssertEqual(global.title, "Global")
        XCTAssertEqual(global.filesLine, "CLAUDE.md + AGENTS.md \u{00B7} 3 KB \u{00B7} edited 3 h ago")
        XCTAssertEqual(global.driftWord, "In sync")
        XCTAssertEqual(global.driftTone, .good)
        XCTAssertEqual(global.readBy, "Read by: Claude Code, Codex")
        XCTAssertEqual(global.path, "~/work/CLAUDE.md")

        let quiet = section.instructions[1]
        XCTAssertEqual(quiet.title, "2 repos with one instruction file")
        XCTAssertEqual(quiet.filesLine, "AGENTS.md in 1 \u{00B7} CLAUDE.md in 1")
        XCTAssertEqual(quiet.driftWord, "")
        XCTAssertNil(quiet.readBy)
        XCTAssertNil(quiet.path)
        XCTAssertTrue(quiet.help.contains("alpha"))
        XCTAssertTrue(quiet.help.contains("beta"))
    }

    func testInstructionRowsShowTheFirstEightThenShowAll() {
        let repos = (0..<12).map { index in
            InstructionGroup(
                id: "repo:r\(index)", title: String(format: "r%02d", index), isGlobal: false,
                files: [instructionFile("CLAUDE.md", size: 1, agent: .claude),
                        instructionFile("AGENTS.md", size: 2, agent: .codex)],
                drift: .different, readers: [])
        }
        let content = build(snapshot(instructions: repos), open: ["instructions"])
        guard let section = content.section("instructions") else { return XCTFail("no section") }
        XCTAssertEqual(section.count, 12)
        XCTAssertEqual(section.instructions.count, 8)
        XCTAssertEqual(section.instructionsMore, 4)
        XCTAssertFalse(section.canShowFewer)
        let all = build(snapshot(instructions: repos), expanded: [LibraryContentBuilder.allKey("instructions")],
                        open: ["instructions"])
        XCTAssertEqual(all.section("instructions")?.instructions.count, 12)
        XCTAssertEqual(all.section("instructions")?.instructionsMore, 0)
        XCTAssertEqual(all.section("instructions")?.canShowFewer, true)
    }

    func testOneSingleFileRepoSaysRepoNotRepos() {
        let only = InstructionGroup(id: "repo:solo", title: "solo", isGlobal: false,
                                    files: [instructionFile("CLAUDE.md", size: 1, agent: .claude)],
                                    drift: .onlyOne, readers: ["Claude Code"])
        let content = build(snapshot(instructions: [only]), open: ["instructions"])
        XCTAssertEqual(content.section("instructions")?.instructions.first?.title, "1 repo with one instruction file")
    }

    func testInstructionRowForDifferingFilesIsAWarning() {
        let group = InstructionGroup(
            id: "repo:dunder", title: "dunder", isGlobal: false,
            files: [instructionFile("CLAUDE.md", size: 512, agent: .claude),
                    instructionFile("AGENTS.md", size: 512, agent: .codex)],
            drift: .different, readers: [])
        let row = LibraryContentBuilder.instructionRow(group, now: now)
        XCTAssertEqual(row.driftWord, "Different")
        XCTAssertEqual(row.driftTone, .warn)
        XCTAssertNil(row.readBy, "no known reader, no line")
        XCTAssertEqual(row.filesLine, "CLAUDE.md + AGENTS.md \u{00B7} 1 KB")
        XCTAssertTrue(row.help.hasPrefix("dunder \u{00B7} CLAUDE.md + AGENTS.md \u{00B7} different"))
    }

    func testInstructionRowKeepsFileNameCaseWhenOnlyOneFile() {
        let group = InstructionGroup(
            id: "global", title: "Global", isGlobal: true,
            files: [instructionFile("CLAUDE.md", size: 10, agent: .claude)],
            drift: .onlyOne, readers: ["Claude Code"])
        let row = LibraryContentBuilder.instructionRow(group, now: now)
        XCTAssertEqual(row.driftWord, "Only CLAUDE.md")
        XCTAssertEqual(row.driftTone, .neutral)
    }

    // MARK: - Item rows

    func testMcpRowShowsTheCommandAndWhatItNeeds() {
        let server = item(.mcp, name: "github", source: "plugin:pdf@tools", path: "~/.claude.json",
                          envKeys: ["GITHUB_TOKEN"], command: "npx -y github-mcp")
        let row = LibraryContentBuilder.itemRow(server, status: nil, showKind: false, notes: [])
        XCTAssertEqual(row.name, "github")
        XCTAssertEqual(row.detail, "npx -y github-mcp")
        XCTAssertTrue(row.detailIsCode)
        XCTAssertEqual(row.footnote, "needs GITHUB_TOKEN \u{00B7} From plugin pdf@tools")
        XCTAssertNil(row.statusText)
        XCTAssertNil(row.tag)
        XCTAssertEqual(row.path, "~/.claude.json")
        XCTAssertFalse(row.isMissing)
        XCTAssertEqual(row.help, "github\nnpx -y github-mcp\n~/.claude.json\nHash: 01234567")
    }

    func testMcpRowWithoutACommandFallsBackToTheDescription() {
        let server = item(.mcp, name: "notes", description: "Takes notes")
        let row = LibraryContentBuilder.itemRow(server, status: nil, showKind: false, notes: [])
        XCTAssertEqual(row.detail, "Takes notes")
        XCTAssertFalse(row.detailIsCode)
        XCTAssertNil(row.footnote)
        XCTAssertNil(row.path, "an empty path has nothing to reveal")
    }

    func testMoreThanFourEnvKeysAreSummarised() {
        let server = item(.mcp, name: "big", envKeys: ["A", "B", "C", "D", "E", "F"], command: "run")
        let row = LibraryContentBuilder.itemRow(server, status: nil, showKind: false, notes: [])
        XCTAssertEqual(row.footnote, "needs A, B, C, D +2")
    }

    func testStatusWordsAndTones() {
        let skill = item(name: "pdf")
        func row(_ status: LibraryStatus?) -> LibraryItemRowModel {
            LibraryContentBuilder.itemRow(skill, status: status, showKind: false, notes: [])
        }
        XCTAssertEqual(row(.changed).statusText, "Changed")
        XCTAssertEqual(row(.changed).statusTone, .warn)
        XCTAssertEqual(row(.new).statusText, "New")
        XCTAssertEqual(row(.new).statusTone, .neutral)
        XCTAssertEqual(row(.missing).statusText, "Missing")
        XCTAssertNil(row(.same).statusText)
        XCTAssertNil(row(nil).statusText)
    }

    func testKeelsOwnHooksAreNotCountedAsYoursAndOneLineSaysSo() {
        let snap = snapshot(items: [
            item(.hook, name: "my-hook", command: "lint"),
            item(.hook, name: "keel-hook-1", command: "keel-hook", isTend: true),
            item(.hook, name: "keel-hook-2", command: "keel-statusline", isTend: true)
        ])
        let content = build(snap, open: [LibraryContentBuilder.sectionId(for: .hook)])
        let hooks = content.sections.first { $0.id == LibraryContentBuilder.sectionId(for: .hook) }
        XCTAssertEqual(hooks?.count, 1, "only the person's own hook")
        XCTAssertEqual(hooks?.groups.flatMap { $0.rows.map { $0.name } }, ["my-hook"])
        XCTAssertEqual(hooks?.note, LibraryContentBuilder.keelItemsNote(2))
        XCTAssertTrue(content.summary.line.contains("1 hook"), content.summary.line)
        XCTAssertNil(LibraryContentBuilder.keelItemsNote(0))
    }

    func testTagsForKeelHooksAndDisabledPlugins() {
        let hook = item(.hook, name: "keel-hook", command: "keel-hook", isTend: true)
        XCTAssertEqual(LibraryContentBuilder.itemRow(hook, status: nil, showKind: false, notes: []).tag, "Keel")
        let off = item(.plugin, name: "pdf@tools", enabled: false)
        XCTAssertEqual(LibraryContentBuilder.itemRow(off, status: nil, showKind: false, notes: []).tag, "Disabled")
        let on = item(.plugin, name: "web@tools", enabled: true)
        XCTAssertNil(LibraryContentBuilder.itemRow(on, status: nil, showKind: false, notes: []).tag)
    }

    func testHelpHasVersionProjectApproximateHashAndNotes() {
        let skill = item(name: "deploy", source: "project:~/code/dunder", path: "~/code/dunder/.claude/skills/deploy",
                         hash: "sha256:abcdef0123456789", approximate: true, version: "1.2",
                         description: "Ship it")
        let row = LibraryContentBuilder.itemRow(skill, status: nil, showKind: false, notes: ["Mentions an API key"])
        XCTAssertEqual(row.help.components(separatedBy: "\n"), [
            "deploy 1.2",
            "Ship it",
            "Project: ~/code/dunder",
            "~/code/dunder/.claude/skills/deploy",
            "Hash: ~abcdef01",
            "Some files were too big to read, so the hash is approximate.",
            "Mentions an API key"
        ])
        XCTAssertEqual(row.footnote, "Project ~/code/dunder")
    }

    func testMissingRow() {
        let lock = lockItem(profile: "Work", name: "old", source: "project:~/code/x", path: "~/code/x/.claude/skills/old")
        let row = LibraryContentBuilder.missingRow(lock)
        XCTAssertTrue(row.isMissing)
        XCTAssertEqual(row.id, "missing\u{1F}" + lock.key)
        XCTAssertEqual(row.statusText, "Missing")
        XCTAssertEqual(row.statusTone, .neutral)
        XCTAssertNil(row.path)
        XCTAssertEqual(row.detail, "")
        XCTAssertEqual(row.footnote, "Project ~/code/x")
        XCTAssertEqual(row.help, "In your saved snapshot, not installed now.\nProject: ~/code/x\n~/code/x/.claude/skills/old")
    }

    func testMissingRowOfAnMcpServerShowsItsCommand() {
        let lock = lockItem("mcp", name: "github", command: "npx github-mcp")
        let row = LibraryContentBuilder.missingRow(lock)
        XCTAssertEqual(row.detail, "npx github-mcp")
        XCTAssertTrue(row.detailIsCode)
    }

    func testOriginText() {
        XCTAssertEqual(LibraryContentBuilder.originText("plugin:pdf@tools"), "From plugin pdf@tools")
        XCTAssertEqual(LibraryContentBuilder.originText("project:~/code/dunder"), "Project ~/code/dunder")
        XCTAssertNil(LibraryContentBuilder.originText("user"))
    }

    // MARK: - Profile labels

    func testCurrentLabelFollowsARenamedProfile() {
        let renamed = item(profile: "Job", name: "pdf", profileKey: ".claude-work")
        let labels = LibraryContentBuilder.currentLabels(items: [renamed])
        let old = lockItem(profile: "Work", name: "old", profileKey: ".claude-work")
        XCTAssertEqual(LibraryContentBuilder.currentLabel(of: old, labels: labels), "Job")
        let other = lockItem(profile: "Gone", name: "x", profileKey: ".claude-gone")
        XCTAssertEqual(LibraryContentBuilder.currentLabel(of: other, labels: labels), "Gone",
                       "a profile with nothing installed keeps the name in the lockfile")
        let codex = lockItem("skill", "codex", profile: "Work", name: "y", profileKey: ".claude-work")
        XCTAssertEqual(LibraryContentBuilder.currentLabel(of: codex, labels: labels), "Work",
                       "the same key under another tool is another profile")
    }

    // MARK: - Compare card

    func testCompareCardGroupsAndSubtitle() {
        let result = LibraryCompareResult(
            fileName: "keel-lock.json", createdAt: now.addingTimeInterval(-day), appVersion: "0.10.0",
            missing: [lockItem(profile: "Work", name: "old")],
            changed: [],
            added: [item(.mcp, .codex, profile: "Default", name: "github")],
            sameCount: 5)
        let card = LibraryContentBuilder.compareCard(result, now: now)
        XCTAssertEqual(card.title, "Compared with keel-lock.json")
        XCTAssertEqual(card.subtitle, "Saved 1 d ago \u{00B7} Keel 0.10.0 \u{00B7} 5 match")
        XCTAssertNil(card.matchText)
        XCTAssertEqual(card.groups.map { $0.id }, ["missing", "new"])
        XCTAssertEqual(card.groups.map { $0.title }, ["Missing \u{00B7} 1", "New \u{00B7} 1"])
        XCTAssertEqual(card.groups[0].note, "In the file, not installed here.")
        XCTAssertEqual(card.groups[0].lines, ["old \u{00B7} skill \u{00B7} Claude Code \u{00B7} Work"])
        XCTAssertEqual(card.groups[1].note, "Installed here, not in the file.")
        XCTAssertEqual(card.groups[1].lines, ["github \u{00B7} connected tool \u{00B7} Codex \u{00B7} Default"])
        XCTAssertEqual(card.lineCount, 6, "each list: its lines plus two for the heading")
    }

    func testCompareCardWhenEverythingMatches() {
        let result = LibraryCompareResult(fileName: "keel-lock.json", createdAt: nil, appVersion: "",
                                          missing: [], changed: [], added: [], sameCount: 12)
        let card = LibraryContentBuilder.compareCard(result, now: now)
        XCTAssertTrue(card.groups.isEmpty)
        XCTAssertEqual(card.matchText, "Everything in that file matches what is installed here.")
        XCTAssertEqual(card.subtitle, "12 match", "no date and no version when the file has none")
    }

    func testCompareCardLinesAreCapped() {
        let extra = LibraryContentBuilder.maxCompareLines + 5
        let added = (0..<extra).map { item(name: String(format: "n%02d", $0)) }
        let result = LibraryCompareResult(fileName: "f.json", createdAt: nil, appVersion: "",
                                          missing: [], changed: [], added: added, sameCount: 0)
        let group = LibraryContentBuilder.compareCard(result, now: now).groups[0]
        XCTAssertEqual(group.title, "New \u{00B7} \(extra)")
        XCTAssertEqual(group.lines.count, LibraryContentBuilder.maxCompareLines)
        XCTAssertEqual(group.moreCount, 5)
    }

    func testCompareCardShowsUnknownKindsAndToolsAsWritten() {
        let odd = lockItem("gizmo", "zed", profile: "", name: "thing")
        let result = LibraryCompareResult(fileName: "f.json", createdAt: nil, appVersion: "",
                                          missing: [odd], changed: [], added: [], sameCount: 0)
        let card = LibraryContentBuilder.compareCard(result, now: now)
        XCTAssertEqual(card.groups.first?.lines, ["thing \u{00B7} gizmo \u{00B7} zed"])
    }

    func testCompareCardChangedGroup() {
        let changed = item(profile: "Default", name: "pdf")
        let result = LibraryCompareResult(fileName: "f.json", createdAt: nil, appVersion: "",
                                          missing: [], changed: [changed], added: [], sameCount: 0)
        let group = LibraryContentBuilder.compareCard(result, now: now).groups[0]
        XCTAssertEqual(group.id, "changed")
        XCTAssertEqual(group.note, "Installed here with different content.")
        XCTAssertEqual(group.lines, ["pdf \u{00B7} skill \u{00B7} Claude Code \u{00B7} Default"])
    }

    // MARK: - Row keys

    func testRowKeys() {
        XCTAssertEqual(LibraryContentBuilder.groupKey("skills|claude|Default"), "group:skills|claude|Default")
        XCTAssertEqual(LibraryContentBuilder.findingKey("x"), "find:x")
        XCTAssertEqual(LibraryContentBuilder.sectionKey("skills"), "section:skills")
        XCTAssertEqual(LibraryContentBuilder.allKey("mcp|claude|Default"), "all:mcp|claude|Default")
        XCTAssertEqual(LibraryContentBuilder.scrollPrefix + "mcp", "library:mcp")
    }

    func testBadgesPerTool() {
        XCTAssertEqual(LibraryBadges.badge(for: .claude), AgentBadge(letter: "C", style: .filled))
        XCTAssertEqual(LibraryBadges.badge(for: .codex), AgentBadge(letter: "X", style: .outlined))
        XCTAssertEqual(LibraryBadges.badge(for: .gemini), AgentBadge(letter: "G", style: .outlined))
        XCTAssertEqual(LibraryBadges.badge(for: .cursor), AgentBadge(letter: "Cu", style: .outlined))
    }
}
