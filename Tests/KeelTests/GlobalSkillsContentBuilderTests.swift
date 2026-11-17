// GlobalSkillsContentBuilderTests.swift
// Tests for GlobalSkillsContentBuilder (Sources/Keel/Library/GlobalSkillsRows.swift): the pure function behind the
// "Your skills" list, its "Needs attention" lines and the "Use your skills everywhere" card. Entries are built
// by hand; nothing touches the disk and AppModel is never created.
import XCTest
import KeelCore
@testable import Keel

final class GlobalSkillsContentBuilderTests: XCTestCase {

    private let home = "/Users/me"

    // MARK: - Helpers

    private func source(_ kind: SkillSourceKind, label: String, path: String, hash: String,
                        repoPath: String? = nil) -> SkillSource {
        SkillSource(kind: kind, label: label, path: path, linkTarget: path, hash: hash, repoPath: repoPath)
    }

    private func entry(_ name: String, _ status: GlobalSkillStatus, description: String? = nil,
                       sources: [SkillSource] = [], keelMadeLink: Bool = false, claudeLinks: Int = 0,
                       critical: [String] = [], missingIn: [String] = []) -> GlobalSkillEntry {
        GlobalSkillEntry(name: name, description: description, status: status, sources: sources,
                         globalLinkMadeByKeel: keelMadeLink, claudeLinkCount: claudeLinks,
                         criticalReasons: critical, missingIn: missingIn)
    }

    private func state(_ entries: [GlobalSkillEntry], syncOn: Bool = false, moved: [String: String] = [:],
                       accountCount: Int = 0) -> GlobalSkillsState {
        GlobalSkillsState(inventory: SkillInventory(entries: entries), syncOn: syncOn, linkCount: 0,
                          moved: moved, accountCount: accountCount)
    }

    private func build(_ state: GlobalSkillsState, isReady: Bool = true, isBusy: Bool = false, showAll: Bool = true,
                       openDetails: Set<String> = []) -> GlobalSkillsContent {
        GlobalSkillsContentBuilder.build(state: state, isReady: isReady, isBusy: isBusy, showAll: showAll,
                                         openDetails: openDetails, home: home)
    }

    private func row(_ name: String, in content: GlobalSkillsContent) -> GlobalSkillRowModel? {
        content.rows.first { $0.name == name }
    }

    /// One skill of every status that matters, plus a plain one.
    private func mixedEntries() -> [GlobalSkillEntry] {
        let projectCopy = source(.project, label: "Project dunder", path: "/Users/me/code/dunder/.claude/skills/gamma",
                                 hash: "sha256:aaaaaaaa11111111", repoPath: "/Users/me/code/dunder")
        let accountCopy = source(.account, label: "Work \u{00B7} Claude", path: "/Users/me/.claude-work/skills/gamma",
                                 hash: "sha256:bbbbbbbb22222222")
        let workOnly = source(.account, label: "Work \u{00B7} Claude", path: "/Users/me/.claude-work/skills/beta",
                              hash: "sha256:cccccccc33333333")
        return [
            entry("alpha", .global, description: "Does a", keelMadeLink: true),
            entry("beta", .notGlobal, sources: [workOnly]),
            entry("gamma", .conflict, sources: [projectCopy, accountCopy]),
            entry("delta", .brokenLink, keelMadeLink: true),
            entry("epsilon", .global, keelMadeLink: true, missingIn: ["Work"])
        ]
    }

    // MARK: - Hidden until a scan has run

    func testNothingIsDrawnBeforeTheFirstScan() {
        let content = build(state(mixedEntries()), isReady: false)
        XCTAssertFalse(content.isReady)
        XCTAssertTrue(content.rows.isEmpty)
        XCTAssertTrue(content.attention.isEmpty)
        XCTAssertEqual(content.heading, "")
    }

    // MARK: - The list

    func testHeadingLinesAndCounts() {
        let content = build(state(mixedEntries(), syncOn: true), isBusy: true)
        XCTAssertTrue(content.isReady)
        XCTAssertEqual(content.heading, "Your skills")
        XCTAssertEqual(content.useLine, "Use everywhere is on for 2 of 5 skills.")
        XCTAssertEqual(content.makeAllTitle, "Use all mine everywhere\u{2026}")
        XCTAssertEqual(content.syncTitle, "Keep every account up to date")
        XCTAssertTrue(content.syncOn)
        XCTAssertNil(content.emptyNote)
        XCTAssertEqual(content.switchTitle, "Use everywhere")
        XCTAssertEqual(content.totalCount, 5)
        XCTAssertEqual(content.moreCount, 0)
        XCTAssertTrue(content.isBusy)
    }

    func testRowsThatNeedAFixComeFirstThenReadyThenAlreadyOn() {
        let content = build(state(mixedEntries()))
        XCTAssertEqual(content.rows.map { $0.name }, ["delta", "epsilon", "gamma", "beta", "alpha"])
    }

    func testBlockedSkillsSortBetweenProblemsAndReadyOnes() {
        let blocked = entry("zeta", .blocked)
        let ready = entry("beta", .notGlobal)
        let on = entry("alpha", .global, keelMadeLink: true)
        let content = build(state([on, ready, blocked]))
        XCTAssertEqual(content.rows.map { $0.name }, ["zeta", "beta", "alpha"])
    }

    func testNoSkillsShowsTheEmptyNoteAndNoMakeAllButton() {
        let content = build(state([]))
        XCTAssertNotNil(content.emptyNote)
        XCTAssertNil(content.makeAllTitle)
        XCTAssertEqual(content.useLine, "Use everywhere is on for 0 of 0 skills.")
        XCTAssertEqual(content.totalCount, 0)
    }

    func testOneSkillSaysSkillNotSkills() {
        let content = build(state([entry("alpha", .global, keelMadeLink: true)]))
        XCTAssertEqual(content.useLine, "Use everywhere is on for 1 of 1 skill.")
    }

    func testMakeAllIsOnlyOfferedWhileSomethingIsLeftToTurnOn() {
        let allOn = build(state([entry("alpha", .global, keelMadeLink: true)]))
        XCTAssertNil(allOn.makeAllTitle)
        let oneReady = build(state([entry("beta", .notGlobal)]))
        XCTAssertNotNil(oneReady.makeAllTitle)
    }

    func testLongListsAreCutAndCanBeExpanded() {
        let many = (1...(GlobalSkillsContentBuilder.maxRows + 2)).map {
            entry(String(format: "n%02d", $0), .notGlobal)
        }
        let short = build(state(many), showAll: false)
        XCTAssertEqual(short.rows.count, GlobalSkillsContentBuilder.maxRows)
        XCTAssertEqual(short.moreCount, 2)
        XCTAssertEqual(short.totalCount, GlobalSkillsContentBuilder.maxRows + 2)
        XCTAssertFalse(short.canCollapse)
        let all = build(state(many), showAll: true)
        XCTAssertEqual(all.rows.count, GlobalSkillsContentBuilder.maxRows + 2)
        XCTAssertEqual(all.moreCount, 0)
        XCTAssertTrue(all.canCollapse, "every row is shown and the list is long: Show fewer is offered")
    }

    func testAShortListCannotCollapse() {
        let content = build(state(mixedEntries()), showAll: true)
        XCTAssertFalse(content.canCollapse)
    }

    // MARK: - Rows

    func testPlainGlobalSkillRow() {
        let content = build(state(mixedEntries()))
        guard let alpha = row("alpha", in: content) else { return XCTFail("no alpha row") }
        XCTAssertEqual(alpha.detail, "Does a")
        XCTAssertEqual(alpha.statusWord, "")
        XCTAssertEqual(alpha.statusTone, .neutral)
        XCTAssertEqual(alpha.switchState, .on)
        XCTAssertNil(alpha.fix)
        XCTAssertNil(alpha.problemLine)
        XCTAssertNil(alpha.note)
        XCTAssertTrue(alpha.buttons.isEmpty)
        XCTAssertEqual(alpha.worksIn, "Works in: Claude Code, Codex")
    }

    func testWorksInSaysEveryAccountWhenThereAreSeveral() {
        let content = build(state([entry("alpha", .global, keelMadeLink: true)], accountCount: 2))
        XCTAssertEqual(row("alpha", in: content)?.worksIn, "Works in: Claude Code (every account), Codex")
    }

    func testNotGlobalRowNamesWhereItLives() {
        let content = build(state(mixedEntries()))
        guard let beta = row("beta", in: content) else { return XCTFail("no beta row") }
        XCTAssertEqual(beta.switchState, .off)
        XCTAssertEqual(beta.statusWord, "")
        XCTAssertEqual(beta.worksIn, "Works in: only Claude Code (Work)")
        XCTAssertNil(beta.fix)
    }

    func testSkillWithNoDescriptionHasAnEmptyDetail() {
        let content = build(state([entry("beta", .notGlobal)]))
        XCTAssertEqual(row("beta", in: content)?.detail, "")
    }

    func testConflictRowOffersTwoVersionsAndAFixThatOpensDetails() {
        let content = build(state(mixedEntries()))
        guard let gamma = row("gamma", in: content) else { return XCTFail("no gamma row") }
        XCTAssertEqual(gamma.statusWord, "Needs a fix")
        XCTAssertEqual(gamma.statusTone, .warn)
        XCTAssertEqual(gamma.switchState, .hidden)
        XCTAssertEqual(gamma.problemLine, "Two different versions. Choose the one to use everywhere.")
        XCTAssertEqual(gamma.fix?.title, "Fix")
        XCTAssertNil(gamma.fix?.kind, "the fix needs a choice, so it opens Details")
        XCTAssertEqual(gamma.versions.count, 2)
        XCTAssertEqual(gamma.versions[0].id, "/Users/me/code/dunder/.claude/skills/gamma")
        XCTAssertEqual(gamma.versions[0].label, "Project dunder")
        XCTAssertEqual(gamma.versions[0].detail, "aaaaaaaa \u{00B7} .claude/skills/gamma",
                       "a project version shows its folder inside the repo, not the long path")
        XCTAssertEqual(gamma.versions[1].label, "Work \u{00B7} Claude")
        XCTAssertEqual(gamma.versions[1].detail, "bbbbbbbb \u{00B7} ~/.claude-work/skills/gamma")
    }

    func testBrokenLinkMadeByKeelCanBeRemoved() {
        let content = build(state(mixedEntries()))
        guard let delta = row("delta", in: content) else { return XCTFail("no delta row") }
        XCTAssertEqual(delta.statusWord, "Needs a fix")
        XCTAssertEqual(delta.switchState, .hidden)
        XCTAssertEqual(delta.buttons.map { $0.title }, ["Remove link"])
        XCTAssertEqual(delta.fix?.kind, .removeLink)
        XCTAssertEqual(delta.worksIn, "Works in: nowhere right now")
    }

    func testBrokenLinkWhoseSkillMovedOffersFindIt() {
        let content = build(state(mixedEntries(), moved: ["delta": "/Users/me/code/new/.claude/skills/delta"]))
        guard let delta = row("delta", in: content) else { return XCTFail("no delta row") }
        XCTAssertEqual(delta.buttons.map { $0.title }, ["Remove link", "Find it"])
        XCTAssertEqual(delta.fix?.kind, .findIt)
    }

    func testBrokenLinkNotMadeByKeelOffersNothing() {
        let content = build(state([entry("delta", .brokenLink, keelMadeLink: false)]))
        guard let delta = row("delta", in: content) else { return XCTFail("no delta row") }
        XCTAssertTrue(delta.buttons.isEmpty)
        XCTAssertNil(delta.fix, "nothing safe to offer: the user removes it in Finder")
        XCTAssertEqual(delta.problemLine, "Stopped working. Remove it in Finder.")
    }

    func testSkillMissingFromAnAccountNeedsAFixAndKeepsStopReachable() {
        let content = build(state(mixedEntries()))
        guard let epsilon = row("epsilon", in: content) else { return XCTFail("no epsilon row") }
        XCTAssertEqual(epsilon.statusWord, "Needs a fix")
        XCTAssertEqual(epsilon.switchState, .hidden)
        XCTAssertEqual(epsilon.buttons.map { $0.title }, ["Stop using everywhere", "Link into Claude"])
        XCTAssertEqual(epsilon.buttons.map { $0.kind }, [.removeFromGlobal, .linkIntoClaude])
        XCTAssertEqual(epsilon.fix?.kind, .linkIntoClaude)
        XCTAssertEqual(epsilon.problemLine, "Not available in every Claude account yet.")
    }

    func testGlobalSkillTheUserAddedIsLockedOn() {
        let theirs = entry("mine", .global, keelMadeLink: false, claudeLinks: 1)
        let content = build(state([theirs]))
        guard let mine = row("mine", in: content) else { return XCTFail("no row") }
        XCTAssertEqual(mine.switchState, .lockedOn)
        XCTAssertEqual(mine.note, "You added this yourself, so Keel leaves it on.")
        XCTAssertEqual(mine.buttons.map { $0.title }, ["Unlink from Claude"])
        XCTAssertEqual(mine.buttons.first?.kind, .unlinkFromClaude)
    }

    func testUserAddedSkillWithNoClaudeLinksHasNoUnlinkButton() {
        let content = build(state([entry("mine", .global, keelMadeLink: false, claudeLinks: 0)]))
        XCTAssertTrue(row("mine", in: content)?.buttons.isEmpty ?? false)
    }

    func testCriticalFindingOnAGlobalSkillSaysCheckFirst() {
        let risky = entry("risky", .global, keelMadeLink: true, critical: ["Pipes a download into a shell"])
        let content = build(state([risky]))
        guard let model = row("risky", in: content) else { return XCTFail("no row") }
        XCTAssertEqual(model.statusWord, "Check first")
        XCTAssertEqual(model.statusTone, .warn)
        XCTAssertEqual(model.switchState, .on, "the switch stays: a critical finding is not a fix")
        XCTAssertEqual(model.problemLine, "Critical finding: Pipes a download into a shell")
        XCTAssertTrue(content.attention.isEmpty, "a critical finding is not counted as a problem to fix")
    }

    func testBlockedSkillSaysCheckFirstAndStaysOff() {
        let content = build(state([entry("held", .blocked)]))
        guard let held = row("held", in: content) else { return XCTFail("no row") }
        XCTAssertEqual(held.statusWord, "Check first")
        XCTAssertEqual(held.switchState, .off)
        XCTAssertNil(held.fix)
    }

    // MARK: - Details

    func testDetailLinesAreOnlyBuiltForOpenRows() {
        let entries = [entry("alpha", .global, keelMadeLink: true), entry("beta", .notGlobal)]
        let closed = build(state(entries))
        XCTAssertTrue(closed.rows.allSatisfy { $0.detailLines.isEmpty && !$0.detailsOpen })
        let open = build(state(entries), openDetails: [GlobalSkillsContentBuilder.detailsKey("alpha")])
        XCTAssertEqual(row("alpha", in: open)?.detailsOpen, true)
        XCTAssertEqual(row("alpha", in: open)?.detailLines, ["Used everywhere \u{00B7} a folder in ~/.agents/skills"])
        XCTAssertEqual(row("beta", in: open)?.detailsOpen, false)
        XCTAssertEqual(row("beta", in: open)?.detailLines.count, 0)
    }

    func testDetailsKey() {
        XCTAssertEqual(GlobalSkillsContentBuilder.detailsKey("deploy"), "skill:deploy")
    }

    // MARK: - Needs attention

    func testAttentionListsEachProblemInOneSentenceWithOneButton() {
        let content = build(state(mixedEntries()))
        XCTAssertEqual(content.attention.map { $0.id }, ["delta", "epsilon", "gamma"])
        XCTAssertEqual(content.attention.map { $0.text }, [
            "'delta' stopped working: its folder moved or is gone.",
            "'epsilon' is not in every Claude account yet.",
            "'gamma' has two different versions. Choose the one to use everywhere."
        ])
        XCTAssertEqual(content.attention.map { $0.buttonTitle }, ["Fix", "Fix", "Show me"])
        XCTAssertEqual(content.attention.map { $0.kind }, [.removeLink, .linkIntoClaude, nil])
        XCTAssertEqual(content.attentionMore, 0)
    }

    func testAttentionIsCappedAndTheRestIsCounted() {
        let broken = (1...(GlobalSkillsContentBuilder.maxAttention + 3)).map {
            entry(String(format: "b%02d", $0), .brokenLink, keelMadeLink: true)
        }
        let content = build(state(broken))
        XCTAssertEqual(content.attention.count, GlobalSkillsContentBuilder.maxAttention)
        XCTAssertEqual(content.attentionMore, 3)
    }

    func testNeedsFix() {
        XCTAssertTrue(GlobalSkillsContentBuilder.needsFix(entry("a", .conflict)))
        XCTAssertTrue(GlobalSkillsContentBuilder.needsFix(entry("a", .brokenLink)))
        XCTAssertTrue(GlobalSkillsContentBuilder.needsFix(entry("a", .global, missingIn: ["Work"])))
        XCTAssertFalse(GlobalSkillsContentBuilder.needsFix(entry("a", .global)))
        XCTAssertFalse(GlobalSkillsContentBuilder.needsFix(entry("a", .notGlobal)))
        XCTAssertFalse(GlobalSkillsContentBuilder.needsFix(entry("a", .blocked)))
    }

    // MARK: - The "Use your skills everywhere" card

    private func draftRow(_ name: String, source: String = "", reason: String = "", on: Bool,
                          canTick: Bool = true) -> GlobalSkillsDraftRow {
        GlobalSkillsDraftRow(id: name, name: name, sourceLabel: source, detail: "link to " + name,
                             reason: reason, isOn: on, canTick: canTick)
    }

    func testCardListsYoursThenOthersThenHeldBackAndCountsTheTicks() {
        let draft = GlobalSkillsDraft(
            rows: [draftRow("mine", source: "Project dunder", on: true)],
            others: [draftRow("theirs", source: "Work \u{00B7} Claude", reason: "Changed by someone else", on: false)],
            held: [draftRow("twin", reason: "Two different versions", on: false, canTick: false)],
            accountCount: 2)
        let card = GlobalSkillsContentBuilder.card(draft: draft)
        XCTAssertEqual(card.title, "Use your skills everywhere")
        XCTAssertEqual(card.rows.map { $0.id }, ["mine", "theirs", "twin"])
        XCTAssertEqual(card.rows.map { $0.detail }, [
            "Project dunder",
            "Work \u{00B7} Claude \u{00B7} Changed by someone else",
            "Two different versions"
        ])
        XCTAssertEqual(card.rows.map { $0.isOn }, [true, false, false])
        XCTAssertEqual(card.rows.map { $0.canTick }, [true, true, false])
        XCTAssertEqual(card.rows[0].help, "link to mine")
        XCTAssertEqual(card.confirmLabel, "Use 1 skill everywhere\u{2026}")
        XCTAssertTrue(card.canConfirm)
        XCTAssertEqual(card.footer, "Nothing is moved or copied. You see the details before anything changes.")
    }

    func testCardConfirmLabelPluralAndNothingTicked() {
        let two = GlobalSkillsDraft(rows: [draftRow("a", on: true), draftRow("b", on: true)],
                                    others: [], held: [], accountCount: 1)
        let card = GlobalSkillsContentBuilder.card(draft: two)
        XCTAssertEqual(card.confirmLabel, "Use 2 skills everywhere\u{2026}")
        XCTAssertTrue(card.canConfirm)

        let none = GlobalSkillsDraft(rows: [draftRow("a", on: false)], others: [], held: [], accountCount: 1)
        let empty = GlobalSkillsContentBuilder.card(draft: none)
        XCTAssertEqual(empty.confirmLabel, "Nothing ticked")
        XCTAssertFalse(empty.canConfirm)
    }
}
