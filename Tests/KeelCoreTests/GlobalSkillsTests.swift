// GlobalSkillsTests.swift
// The pure rules of Global skills: the inventory (grouping by name and content, conflicts, worktrees,
// broken links), the plan (what it refuses, what it links, what it removes), the words, and the ledger.
// No file is touched here (the closures stand in for the disk). GlobalSkillsServiceTests.swift covers
// the real links.
import XCTest
@testable import KeelCore

final class GlobalSkillsTests: XCTestCase {
    private let home = "/Users/y"
    private let accounts = [SkillAccountRef(label: "Default", claudeDir: "/Users/y/.claude"),
                            SkillAccountRef(label: "Work", claudeDir: "/Users/y/.claude-work")]

    // MARK: - Helpers

    /// A project skill the Library scan found in `~/code/<repo>`.
    private func skill(_ name: String, repo: String = "a", hash: String = "sha256:aa") -> LibraryItem {
        LibraryItem(kind: .skill, agent: .claude, profile: "Projects", name: name,
                    source: "project:~/code/" + repo, path: "~/code/" + repo + "/.claude/skills/" + name,
                    hash: hash, description: "About " + name, profileKey: "projects")
    }

    private func inventory(_ items: [LibraryItem], findings: [SecurityFinding] = [],
                           global: [GlobalFolderEntry] = [], ledger: SkillLedger = SkillLedger.empty,
                           facts: SkillFacts = SkillFacts.empty, worktrees: [SkillWorktreeRef] = [],
                           exists: @escaping (String) -> Bool = { _ in true }) -> SkillInventory {
        SkillInventoryRules.build(items: items, findings: findings, home: home, global: global, ledger: ledger,
                                  facts: facts, worktrees: worktrees, exists: exists)
    }

    private func makePlan(_ intent: GlobalSkillIntent, _ inv: SkillInventory, ledger: SkillLedger = SkillLedger.empty,
                          accounts: [SkillAccountRef]? = nil,
                          state: @escaping (String) -> SkillPathState = { _ in SkillPathState.missing },
                          resolve: @escaping (String) -> String? = { _ in nil }) -> GlobalSkillPlan {
        let context = GlobalSkillPlanContext(home: home, inventory: inv, ledger: ledger,
                                             accounts: accounts ?? self.accounts)
        return GlobalSkillPlan.make(intent: intent, context: context, state: state, resolve: resolve)
    }

    /// An entry made by hand, for the paths the scan would never produce.
    private func manualEntry(name: String, path: String) -> GlobalSkillEntry {
        let source = SkillSource(kind: SkillSourceKind.project, label: "Project x", path: path, linkTarget: path,
                                 hash: "sha256:aa", repoPath: "/Users/y/code/x")
        return GlobalSkillEntry(name: name, status: GlobalSkillStatus.notGlobal, sources: [source])
    }

    private func isSkip(_ action: GlobalSkillAction) -> Bool {
        if case .skip = action { return true }
        return false
    }

    // MARK: - Inventory

    func testSameNameAndHashInTwoProjectsIsOneSkill() {
        var facts = SkillFacts()
        facts.repoDates["/Users/y/code/a"] = Date(timeIntervalSince1970: 100)
        facts.repoDates["/Users/y/code/b"] = Date(timeIntervalSince1970: 200)
        let inv = inventory([skill("deploy", repo: "a"), skill("deploy", repo: "b")], facts: facts)
        XCTAssertEqual(inv.entries.count, 1)
        let entry = inv.entries[0]
        XCTAssertEqual(entry.status, GlobalSkillStatus.notGlobal)
        // The newest repo comes first: that is where the link would point.
        XCTAssertEqual(entry.sources.map { $0.label }, ["Project b", "Project a"])
        XCTAssertEqual(entry.primary?.path, "/Users/y/code/b/.claude/skills/deploy")
        XCTAssertEqual(GlobalSkillsText.notes(for: entry), ["also in project a (same)"])
        XCTAssertEqual(inv.readyToMake.count, 1)
    }

    func testStableOrderWithoutDatesIsAlphabetical() {
        let inv = inventory([skill("deploy", repo: "b"), skill("deploy", repo: "a")])
        XCTAssertEqual(inv.entries[0].sources.map { $0.label }, ["Project a", "Project b"])
    }

    func testSameNameWithDifferentContentIsAConflict() {
        let items = [skill("deploy", repo: "a", hash: "sha256:aa"), skill("deploy", repo: "b", hash: "sha256:bb"),
                     skill("pdf", repo: "a")]
        let inv = inventory(items)
        XCTAssertEqual(inv.entry(named: "deploy")?.status, GlobalSkillStatus.conflict)
        XCTAssertEqual(inv.conflicts.map { $0.name }, ["deploy"])
        XCTAssertEqual(inv.readyToMake.map { $0.name }, ["pdf"])
        XCTAssertEqual(GlobalSkillsText.conflictReason(name: "deploy"), "two different 'deploy' skills")
        XCTAssertEqual(GlobalSkillsText.statusLine(for: inv.entries[0], home: home), "Two versions: pick one")
    }

    func testWorktreeSkillIsReadAsTheMainCheckoutsSkill() {
        let worktrees = [SkillWorktreeRef(path: "/Users/y/code/a-wt", repoPath: "/Users/y/code/a")]
        let item = skill("deploy", repo: "a-wt")
        let inv = inventory([item], worktrees: worktrees)
        XCTAssertEqual(inv.entries.count, 1)
        XCTAssertEqual(inv.entries[0].primary?.path, "/Users/y/code/a/.claude/skills/deploy")
        XCTAssertEqual(inv.entries[0].primary?.label, "Project a")
        XCTAssertEqual(inv.entries[0].primary?.repoPath, "/Users/y/code/a")
        // The worktree and the main checkout hold the same skill: one source, not two.
        let both = inventory([item, skill("deploy", repo: "a")], worktrees: worktrees)
        XCTAssertEqual(both.entries[0].sources.count, 1)
    }

    func testWorktreeOnlySkillIsLeftOutWhenTheMainCheckoutLacksIt() {
        let worktrees = [SkillWorktreeRef(path: "/Users/y/code/a-wt", repoPath: "/Users/y/code/a")]
        let inv = inventory([skill("deploy", repo: "a-wt")], worktrees: worktrees,
                            exists: { (path: String) -> Bool in !path.hasPrefix("/Users/y/code/a/") })
        XCTAssertTrue(inv.entries.isEmpty)
    }

    func testWorktreeMapping() {
        let worktrees = [SkillWorktreeRef(path: "/Users/y/code/a-wt", repoPath: "/Users/y/code/a")]
        let mapped = SkillLinkRules.mainCheckout(of: "/Users/y/code/a-wt/.claude/skills/x", worktrees: worktrees)
        XCTAssertEqual(mapped?.path, "/Users/y/code/a/.claude/skills/x")
        XCTAssertEqual(mapped?.repoPath, "/Users/y/code/a")
        XCTAssertNil(SkillLinkRules.mainCheckout(of: "/Users/y/code/a/.claude/skills/x", worktrees: worktrees))
        XCTAssertNil(SkillLinkRules.mainCheckout(of: "/Users/y/code/a-wt2/x", worktrees: worktrees))
    }

    func testCriticalFindingHoldsASkillBack() {
        let risky = skill("risky")
        let finding = SecurityFinding(level: .critical, itemId: risky.id, file: "SKILL.md", line: 3,
                                      reason: "Pipes a download straight into a shell")
        let warning = SecurityFinding(level: .warning, itemId: skill("ok").id, file: "SKILL.md", line: 1, reason: "x")
        let inv = inventory([risky, skill("ok")], findings: [finding, warning])
        XCTAssertEqual(inv.entry(named: "risky")?.status, GlobalSkillStatus.blocked)
        XCTAssertEqual(inv.entry(named: "ok")?.status, GlobalSkillStatus.notGlobal)
        XCTAssertEqual(inv.blocked.map { $0.name }, ["risky"])
    }

    func testBrokenLinkIsDetectedAndFoundAgainByHash() {
        let globalPath = "/Users/y/.agents/skills/pdf"
        let broken = GlobalFolderEntry(name: "pdf", path: globalPath, isLink: true,
                                       linkTarget: "/Users/y/code/old/.claude/skills/pdf")
        XCTAssertTrue(broken.isBroken)
        var ledger = SkillLedger()
        ledger.add(SkillLink(path: globalPath, target: "/Users/y/code/old/.claude/skills/pdf", name: "pdf",
                             role: SkillLinkRole.global, created: Date(timeIntervalSince1970: 1), hash: "sha256:aa"))
        let inv = inventory([skill("pdf", repo: "new", hash: "sha256:aa")], global: [broken], ledger: ledger)
        let entry = inv.entry(named: "pdf")
        XCTAssertEqual(entry?.status, GlobalSkillStatus.brokenLink)
        XCTAssertEqual(inv.globalCount, 0)
        XCTAssertEqual(inv.broken.count, 1)
        XCTAssertTrue(GlobalSkillsText.statusLine(for: inv.entries[0], home: home).hasPrefix("Link broken"))
        let found = GlobalSkillPlan.replacement(for: inv.entries[0], ledger: ledger)
        XCTAssertEqual(found?.path, "/Users/y/code/new/.claude/skills/pdf")
        // Not a link of Keel's, or no hash kept: nothing to offer.
        XCTAssertNil(GlobalSkillPlan.replacement(for: inv.entries[0], ledger: SkillLedger.empty))
    }

    func testAGlobalNameWithAnotherVersionStaysGlobal() {
        let globalPath = "/Users/y/.agents/skills/pdf"
        let target = "/Users/y/code/a/.claude/skills/pdf"
        let entry = GlobalFolderEntry(name: "pdf", path: globalPath, isLink: true, linkTarget: target,
                                      realPath: target, hash: "sha256:aa")
        let inv = inventory([skill("pdf", repo: "a", hash: "sha256:aa"), skill("pdf", repo: "b", hash: "sha256:bb")],
                            global: [entry])
        XCTAssertEqual(inv.entries[0].status, GlobalSkillStatus.global)
        XCTAssertEqual(inv.entries[0].linkedFrom?.label, "Project a")
        XCTAssertEqual(inv.entries[0].differing.map { $0.label }, ["Project b"])
        XCTAssertEqual(GlobalSkillsText.notes(for: inv.entries[0]),
                       ["project b has its own version; Claude Code runs the global one there"])
    }

    func testCodexCopyIsReportedAsLoadedTwice() {
        let globalPath = "/Users/y/.agents/skills/pdf"
        let target = "/Users/y/code/a/.claude/skills/pdf"
        let entry = GlobalFolderEntry(name: "pdf", path: globalPath, isLink: true, linkTarget: target,
                                      realPath: target, hash: "sha256:aa")
        let codex = LibraryItem(kind: .skill, agent: .codex, profile: ".codex-work", name: "pdf", source: "user",
                                path: "~/.codex-work/skills/pdf", hash: "sha256:aa", profileKey: ".codex-work")
        let inv = SkillInventoryRules.build(items: [skill("pdf", repo: "a"), codex], findings: [], home: home,
                                            global: [entry], ledger: SkillLedger.empty, facts: SkillFacts.empty,
                                            codexLabels: [".codex-work": "Work"], exists: { _ in true })
        XCTAssertEqual(inv.entries[0].alsoInCodex, ["Codex (Work)"])
        XCTAssertTrue(GlobalSkillsText.notes(for: inv.entries[0]).contains("also in Codex (Work), loaded twice"))
    }

    func testALinkTendMadeIsNotASkillOfItsOwn() {
        let claudeLink = "/Users/y/.claude/skills/pdf"
        var ledger = SkillLedger()
        ledger.add(SkillLink(path: claudeLink, target: "/Users/y/.agents/skills/pdf", name: "pdf",
                             role: SkillLinkRole.claude, created: Date()))
        let account = LibraryItem(kind: .skill, agent: .claude, profile: "Default", name: "pdf", source: "user",
                                  path: "~/.claude/skills/pdf", hash: "sha256:aa", profileKey: ".claude")
        let inv = inventory([account], ledger: ledger)
        XCTAssertTrue(inv.entries.isEmpty)
    }

    func testClaudeCodesOwnFolderIsTheOneALinkPointsAtWhenAnotherFolderHasTheSameSkill() throws {
        // An old copy of ~/.claude (a folder set to Ignore) holds the same skill. Its label sorts first, but the
        // link must go to ~/.claude, so edits made there reach every agent and deleting the copy breaks nothing.
        let own = LibraryItem(kind: .skill, agent: .claude, profile: "Default", name: "pdf", source: "user",
                              path: "~/.claude/skills/pdf", hash: "sha256:aa", profileKey: ".claude")
        let copy = LibraryItem(kind: .skill, agent: .claude, profile: "Backup", name: "pdf", source: "user",
                               path: "~/.claude-backup/skills/pdf", hash: "sha256:aa", profileKey: ".claude-backup")
        let entry = try XCTUnwrap(inventory([copy, own]).entry(named: "pdf"))
        XCTAssertEqual(entry.status, GlobalSkillStatus.notGlobal)
        XCTAssertEqual(entry.primary?.path, "/Users/y/.claude/skills/pdf")
        XCTAssertEqual(entry.sources.map { $0.label }, ["Default \u{00B7} Claude", "Backup \u{00B7} Claude"])
        // Two other folders keep the alphabetical order, and a project still comes before any account.
        let work = LibraryItem(kind: .skill, agent: .claude, profile: "Work", name: "pdf", source: "user",
                               path: "~/.claude-work/skills/pdf", hash: "sha256:aa", profileKey: ".claude-work")
        XCTAssertEqual(inventory([work, copy]).entry(named: "pdf")?.primary?.label, "Backup \u{00B7} Claude")
        XCTAssertEqual(inventory([own, skill("pdf")]).entry(named: "pdf")?.primary?.label, "Project a")
    }

    func testNamesThatDifferOnlyInCaseAreOneName() {
        // Two contents under `Deploy` and `deploy`: one name (APFS), two versions.
        let conflict = inventory([skill("Deploy", repo: "a", hash: "sha256:aa"), skill("deploy", repo: "b", hash: "sha256:bb")])
        XCTAssertEqual(conflict.entries.count, 1)
        XCTAssertEqual(conflict.entries[0].status, GlobalSkillStatus.conflict)
        XCTAssertEqual(conflict.entries[0].sources.count, 2)

        // A global entry `Deploy` and a source `deploy` with the same content: one global skill.
        let target = "/Users/y/code/b/.claude/skills/deploy"
        let entry = GlobalFolderEntry(name: "Deploy", path: "/Users/y/.agents/skills/Deploy", isLink: true,
                                      linkTarget: target, realPath: target, hash: "sha256:aa")
        let inv = inventory([skill("deploy", repo: "b", hash: "sha256:aa")], global: [entry])
        XCTAssertEqual(inv.entries.count, 1)
        XCTAssertEqual(inv.entries[0].name, "Deploy")
        XCTAssertEqual(inv.entries[0].status, GlobalSkillStatus.global)
        XCTAssertNotNil(inv.entries[0].linkedFrom)
        XCTAssertEqual(inv.entry(named: "DEPLOY")?.name, "Deploy")

        // The ledger finds its links without regard to case too.
        var ledger = SkillLedger()
        ledger.add(SkillLink(path: "/Users/y/.agents/skills/Deploy", target: target, name: "Deploy",
                             role: SkillLinkRole.global, created: Date()))
        XCTAssertNotNil(ledger.globalLink(named: "deploy"))
    }

    func testCodexSourceThatIsTheGlobalTargetIsNotLoadedTwice() {
        let real = "/Users/y/.codex/skills/pdf"
        let entry = GlobalFolderEntry(name: "pdf", path: "/Users/y/.agents/skills/pdf", isLink: true, linkTarget: real,
                                      realPath: real, hash: "sha256:aa")
        let codex = LibraryItem(kind: .skill, agent: .codex, profile: "Default", name: "pdf", source: "user",
                                path: "~/.codex/skills/pdf", hash: "sha256:aa", profileKey: ".codex")
        let inv = inventory([codex], global: [entry])
        XCTAssertEqual(inv.entries[0].status, GlobalSkillStatus.global)
        XCTAssertTrue(inv.entries[0].alsoInCodex.isEmpty)
        XCTAssertFalse(GlobalSkillsText.notes(for: inv.entries[0]).contains { $0.contains("loaded twice") })
    }

    // MARK: - Make global and "Make all"

    func testMakeAllLinksOnlyReadySkillsAndSaysWhyTheOthersWereSkipped() {
        let risky = skill("risky")
        let finding = SecurityFinding(level: .critical, itemId: risky.id, file: "SKILL.md", line: 1, reason: "Critical thing")
        let items = [skill("pdf"), skill("deploy", repo: "a", hash: "sha256:aa"),
                     skill("deploy", repo: "b", hash: "sha256:bb"), risky]
        let inv = inventory(items, findings: [finding])
        XCTAssertEqual(inv.readyToMake.map { $0.name }, ["pdf"])

        // Only the ready ones: one global link and one link per account.
        let ready = makePlan(.makeGlobal(names: inv.readyToMake.map { $0.name }, allowBlocked: []), inv)
        XCTAssertEqual(ready.actions.count, 3)
        XCTAssertEqual(ready.globalNames, ["pdf"])
        XCTAssertEqual(ready.actions[0], GlobalSkillAction.linkGlobal(name: "pdf", target: "/Users/y/code/a/.claude/skills/pdf"))
        XCTAssertEqual(ready.actions[1], GlobalSkillAction.linkIntoClaude(account: accounts[0], name: "pdf"))
        XCTAssertEqual(ready.actions[2], GlobalSkillAction.linkIntoClaude(account: accounts[1], name: "pdf"))

        // Asking for everything: the conflict and the critical one are skipped, each with its reason.
        let all = makePlan(.makeGlobal(names: inv.entries.map { $0.name }, allowBlocked: []), inv)
        XCTAssertEqual(all.globalNames, ["pdf"])
        XCTAssertEqual(all.skipReasons.count, 2)
        XCTAssertTrue(all.skipReasons.contains("two different 'deploy' skills"))
        XCTAssertTrue(all.skipReasons.contains("'risky' has a critical finding"))

        // A critical skill goes through only when it is named in allowBlocked.
        let allowed = makePlan(.makeGlobal(names: ["risky"], allowBlocked: ["risky"]), inv)
        XCTAssertEqual(allowed.globalNames, ["risky"])
    }

    func testUseThisOneMakesOneVersionGlobal() {
        let inv = inventory([skill("deploy", repo: "a", hash: "sha256:aa"), skill("deploy", repo: "b", hash: "sha256:bb")])
        let plan = makePlan(.useSource(name: "deploy", sourcePath: "/Users/y/code/b/.claude/skills/deploy",
                                       allowBlocked: false), inv)
        XCTAssertEqual(plan.actions.first, GlobalSkillAction.linkGlobal(name: "deploy",
                                                                       target: "/Users/y/code/b/.claude/skills/deploy"))
        let missing = makePlan(.useSource(name: "deploy", sourcePath: "/nowhere", allowBlocked: false), inv)
        XCTAssertEqual(missing.globalLinkCount, 0)
        XCTAssertEqual(missing.skipReasons.count, 1)
    }

    func testPlanNeverOverwritesARealFolderOrFile() {
        let inv = inventory([skill("pdf")])
        let folder = makePlan(.makeGlobal(names: ["pdf"], allowBlocked: []), inv,
                              state: { (path: String) -> SkillPathState in
                                  path == "/Users/y/.agents/skills/pdf" ? SkillPathState.folder : SkillPathState.missing
                              })
        XCTAssertEqual(folder.actions.count, 1)
        XCTAssertTrue(isSkip(folder.actions[0]))
        XCTAssertTrue(folder.skipReasons[0].contains("already exists"))

        let file = makePlan(.makeGlobal(names: ["pdf"], allowBlocked: []), inv,
                            state: { (path: String) -> SkillPathState in
                                path == "/Users/y/.agents/skills/pdf" ? SkillPathState.file : SkillPathState.missing
                            })
        XCTAssertEqual(file.globalLinkCount, 0)

        // A real folder in a Claude account is left as it is; the other account still gets its link.
        let account = makePlan(.makeGlobal(names: ["pdf"], allowBlocked: []), inv,
                               state: { (path: String) -> SkillPathState in
                                   path == "/Users/y/.claude/skills/pdf" ? SkillPathState.folder : SkillPathState.missing
                               })
        XCTAssertEqual(account.globalNames, ["pdf"])
        XCTAssertEqual(account.actions.filter { $0 == GlobalSkillAction.linkIntoClaude(account: accounts[1], name: "pdf") }.count, 1)
        XCTAssertEqual(account.actions.filter { $0 == GlobalSkillAction.linkIntoClaude(account: accounts[0], name: "pdf") }.count, 0)
        XCTAssertEqual(account.skipReasons.count, 1)
    }

    func testPlanRefusesALinkOutsideTheAllowedFolders() {
        let inv = inventory([skill("pdf")])
        // A name that is a path.
        for name in ["../etc", "a/b", ".hidden", "synced", "anthropic-skills", "Anthropic-Skills:pdf", "auth.json",
                     "projects", ""] {
            let plan = makePlan(.makeGlobal(names: [name], allowBlocked: []),
                                SkillInventory(entries: [manualEntry(name: name, path: "/Users/y/code/x/s")]))
            XCTAssertEqual(plan.globalLinkCount, 0, "name: \(name)")
            XCTAssertEqual(plan.skipReasons.count, 1, "name: \(name)")
        }
        // A Claude folder that is not a plain absolute path.
        let evil = [SkillAccountRef(label: "Evil", claudeDir: "/Users/y/../evil"),
                    SkillAccountRef(label: "Relative", claudeDir: "relative/.claude")]
        let plan = makePlan(.makeGlobal(names: ["pdf"], allowBlocked: []), inv, accounts: evil)
        XCTAssertEqual(plan.globalNames, ["pdf"])
        XCTAssertEqual(plan.actions.filter { !isSkip($0) }.count, 1)
        XCTAssertEqual(plan.skipReasons.count, 2)
        // The rules say the same thing.
        XCTAssertTrue(SkillLinkRules.isAllowedLinkPath("/Users/y/.agents/skills/pdf", home: home, claudeDirs: []))
        XCTAssertTrue(SkillLinkRules.isAllowedLinkPath("/Users/y/.claude/skills/pdf", home: home,
                                                       claudeDirs: ["/Users/y/.claude"]))
        XCTAssertFalse(SkillLinkRules.isAllowedLinkPath("/Users/y/.claude/skills/pdf", home: home, claudeDirs: []))
        XCTAssertFalse(SkillLinkRules.isAllowedLinkPath("/Users/y/.agents/skills/a/b", home: home, claudeDirs: []))
        XCTAssertFalse(SkillLinkRules.isAllowedLinkPath("/Users/y/Documents/pdf", home: home, claudeDirs: ["/Users/y/.claude"]))
    }

    func testPlanRefusesToLinkHomeRootOrALoop() {
        let cases: [(String, String)] = [
            ("home", "/Users/y"),                                 // ~ itself
            ("above", "/Users"),                                  // a folder above ~
            ("root", "/"),                                        // /
            ("agents", "/Users/y/.agents"),                       // ~/.agents itself
            ("global", "/Users/y/.agents/skills"),                // the global folder itself
            ("inside", "/Users/y/.agents/skills/other"),          // something already in the global folder
            ("loop", "/Users/y/.agents/skills/loop/deeper"),      // a loop through the link
            ("dots", "/Users/y/code/../x")                        // not a plain path
        ]
        for (name, target) in cases {
            let inv = SkillInventory(entries: [manualEntry(name: name, path: target)])
            let plan = makePlan(.makeGlobal(names: [name], allowBlocked: []), inv)
            XCTAssertEqual(plan.globalLinkCount, 0, "target: \(target)")
            XCTAssertEqual(plan.skipReasons.count, 1, "target: \(target)")
            XCTAssertEqual(plan.actions.count, 1, "target: \(target)")
        }
        // A link Keel made is never the target of another link.
        var ledger = SkillLedger()
        ledger.add(SkillLink(path: "/Users/y/.claude/skills/pdf", target: "/Users/y/.agents/skills/pdf", name: "pdf",
                             role: SkillLinkRole.claude, created: Date()))
        let viaLink = makePlan(.makeGlobal(names: ["pdf2"], allowBlocked: []),
                               SkillInventory(entries: [manualEntry(name: "pdf2", path: "/Users/y/.claude/skills/pdf")]),
                               ledger: ledger)
        XCTAssertEqual(viaLink.globalLinkCount, 0)
        // A place inside a linked worktree is never the target (it can be pruned).
        let context = GlobalSkillPlanContext(home: home,
                                             inventory: SkillInventory(entries: [manualEntry(name: "wt", path: "/Users/y/code/a-wt/s/wt")]),
                                             ledger: SkillLedger.empty, accounts: accounts,
                                             worktrees: [SkillWorktreeRef(path: "/Users/y/code/a-wt", repoPath: "/Users/y/code/a")])
        let wt = GlobalSkillPlan.make(intent: .makeGlobal(names: ["wt"], allowBlocked: []), context: context,
                                      state: { _ in SkillPathState.missing })
        XCTAssertEqual(wt.globalLinkCount, 0)
    }

    func testPlanRefusesAPathBelowARepoWithANeverCopiedName() {
        let entry = manualEntry(name: "pdf", path: "/Users/y/code/x/projects/pdf")
        let plan = makePlan(.makeGlobal(names: ["pdf"], allowBlocked: []), SkillInventory(entries: [entry]))
        XCTAssertEqual(plan.globalLinkCount, 0)
        // The same folder name above the repo is fine: only what is below the repo counts.
        let fine = manualEntry(name: "pdf", path: "/Users/y/projects/x/.claude/skills/pdf")
        var source = fine.sources[0]
        source.repoPath = "/Users/y/projects/x"
        let ok = GlobalSkillEntry(name: "pdf", status: GlobalSkillStatus.notGlobal, sources: [source])
        let allowed = makePlan(.makeGlobal(names: ["pdf"], allowBlocked: []), SkillInventory(entries: [ok]))
        XCTAssertEqual(allowed.globalNames, ["pdf"])
    }

    func testSecondPlanIsQuietWhenEverythingIsLinked() {
        let target = "/Users/y/code/a/.claude/skills/pdf"
        let globalPath = "/Users/y/.agents/skills/pdf"
        var ledger = SkillLedger()
        ledger.add(SkillLink(path: globalPath, target: target, name: "pdf", role: SkillLinkRole.global, created: Date()))
        ledger.add(SkillLink(path: "/Users/y/.claude/skills/pdf", target: globalPath, name: "pdf",
                             role: SkillLinkRole.claude, created: Date()))
        ledger.add(SkillLink(path: "/Users/y/.claude-work/skills/pdf", target: globalPath, name: "pdf",
                             role: SkillLinkRole.claude, created: Date()))
        let entry = GlobalFolderEntry(name: "pdf", path: globalPath, isLink: true, linkTarget: target,
                                      realPath: target, hash: "sha256:aa")
        let inv = inventory([skill("pdf")], global: [entry], ledger: ledger)
        let state: (String) -> SkillPathState = { (path: String) -> SkillPathState in
            if path == globalPath { return SkillPathState.link(target: target) }
            if path.hasSuffix("/skills/pdf") { return SkillPathState.link(target: globalPath) }
            return SkillPathState.missing
        }
        let sync = makePlan(.syncAccounts, inv, ledger: ledger, state: state)
        XCTAssertTrue(sync.actions.isEmpty)
        XCTAssertFalse(sync.hasChanges)
        XCTAssertEqual(sync.satisfied, 2)
        let again = makePlan(.makeGlobal(names: ["pdf"], allowBlocked: []), inv, ledger: ledger, state: state)
        XCTAssertFalse(again.hasChanges)
    }

    func testSyncLinksGlobalSkillsIntoAccountsThatLackThem() {
        let globalPath = "/Users/y/.agents/skills/pdf"
        let entry = GlobalFolderEntry(name: "pdf", path: globalPath, isLink: false, realPath: globalPath,
                                      hash: "sha256:aa")
        // The user's own folder in ~/.agents/skills is not approved: sync leaves it alone, without a word.
        let quiet = makePlan(.syncAccounts, inventory([], global: [entry]))
        XCTAssertTrue(quiet.actions.isEmpty)
        // Once Keel linked it into a Claude account (which only happens after the user confirmed it), the
        // accounts that lack it follow.
        var approvedLedger = SkillLedger()
        approvedLedger.add(SkillLink(path: "/Users/y/.claude-old/skills/pdf", target: globalPath, name: "pdf",
                                     role: SkillLinkRole.claude, created: Date()))
        let plan = makePlan(.syncAccounts, inventory([], global: [entry], ledger: approvedLedger),
                            ledger: approvedLedger)
        XCTAssertEqual(plan.actions, [GlobalSkillAction.linkIntoClaude(account: accounts[0], name: "pdf"),
                                      GlobalSkillAction.linkIntoClaude(account: accounts[1], name: "pdf")])
        // A broken global link is never linked into accounts.
        let broken = GlobalFolderEntry(name: "gone", path: "/Users/y/.agents/skills/gone", isLink: true,
                                       linkTarget: "/nowhere")
        XCTAssertTrue(makePlan(.syncAccounts, inventory([], global: [broken])).actions.isEmpty)
    }

    func testSyncSkipsUnapprovedAndCriticalEntries() {
        let globalPath = "/Users/y/.agents/skills/bad"
        let plain = GlobalFolderEntry(name: "bad", path: globalPath, isLink: false, realPath: globalPath,
                                      hash: "sha256:aa")
        // A real folder nobody linked into Claude: no actions at all.
        XCTAssertTrue(makePlan(.syncAccounts, inventory([], global: [plain])).actions.isEmpty)

        // Approved (Keel linked it into a Claude account once), but its SKILL.md has a critical line: skipped.
        var ledger = SkillLedger()
        ledger.add(SkillLink(path: "/Users/y/.claude-old/skills/bad", target: globalPath, name: "bad",
                             role: SkillLinkRole.claude, created: Date()))
        let finding = SecurityFinding(level: .critical, itemId: "global:bad", file: "SKILL.md", line: 4,
                                      reason: "Pipes a download straight into a shell")
        let risky = GlobalFolderEntry(name: "bad", path: globalPath, isLink: false, realPath: globalPath,
                                      hash: "sha256:aa", findings: [finding])
        let inv = inventory([], global: [risky], ledger: ledger)
        XCTAssertTrue(inv.entries[0].hasCriticalFinding)
        XCTAssertEqual(GlobalSkillsText.statusLine(for: inv.entries[0], home: home),
                       "Used everywhere \u{00B7} critical finding: Pipes a download straight into a shell")
        let plan = makePlan(.syncAccounts, inv, ledger: ledger)
        XCTAssertEqual(plan.skipReasons.count, 1)
        XCTAssertTrue(plan.actions.filter { !isSkip($0) }.isEmpty)
    }

    func testLinkIntoAccountsAndUnlinkFromAccounts() {
        let globalPath = "/Users/y/.agents/skills/mine"
        let entry = GlobalFolderEntry(name: "mine", path: globalPath, isLink: false, realPath: globalPath,
                                      hash: "sha256:aa")
        let inv = inventory([], global: [entry])
        let link = makePlan(.linkIntoAccounts(names: ["mine"], allowCritical: false), inv)
        XCTAssertEqual(link.actions, [GlobalSkillAction.linkIntoClaude(account: accounts[0], name: "mine"),
                                      GlobalSkillAction.linkIntoClaude(account: accounts[1], name: "mine")])
        let unknown = makePlan(.linkIntoAccounts(names: ["nothing"], allowCritical: false), inv)
        XCTAssertEqual(unknown.skipReasons, ["'nothing' is not in ~/.agents/skills"])

        // A critical finding needs allowCritical (the red confirm said so).
        let finding = SecurityFinding(level: .critical, itemId: "global:mine", file: "SKILL.md", line: 2, reason: "x")
        let risky = GlobalFolderEntry(name: "mine", path: globalPath, isLink: false, realPath: globalPath,
                                      hash: "sha256:aa", findings: [finding])
        let riskyInv = inventory([], global: [risky])
        XCTAssertEqual(makePlan(.linkIntoAccounts(names: ["mine"], allowCritical: false), riskyInv).skipReasons.count, 1)
        XCTAssertEqual(makePlan(.linkIntoAccounts(names: ["mine"], allowCritical: true), riskyInv).actions.count, 2)

        // Unlink removes only the Claude links Keel made (each still pointing where the ledger says).
        let defaultLink = "/Users/y/.claude/skills/mine"
        let workLink = "/Users/y/.claude-work/skills/mine"
        var ledger = SkillLedger()
        ledger.add(SkillLink(path: defaultLink, target: globalPath, name: "mine", role: SkillLinkRole.claude, created: Date()))
        ledger.add(SkillLink(path: workLink, target: globalPath, name: "mine", role: SkillLinkRole.claude, created: Date()))
        let state: (String) -> SkillPathState = { (path: String) -> SkillPathState in
            (path == defaultLink || path == workLink) ? SkillPathState.link(target: globalPath) : SkillPathState.missing
        }
        let unlink = makePlan(.unlinkFromAccounts(name: "mine"), inventory([], global: [entry], ledger: ledger),
                              ledger: ledger, state: state)
        XCTAssertEqual(unlink.actions, [GlobalSkillAction.removeLink(path: defaultLink),
                                        GlobalSkillAction.removeLink(path: workLink)])
        let none = makePlan(.unlinkFromAccounts(name: "mine"), inv)
        XCTAssertEqual(none.skipReasons, ["'mine' has no links Keel made in Claude accounts"])
    }

    func testTheSkillsOwnAccountIsSatisfiedNotSkipped() {
        let own = "/Users/y/.claude/skills/pdf"
        let item = LibraryItem(kind: .skill, agent: .claude, profile: "Default", name: "pdf", source: "user",
                               path: "~/.claude/skills/pdf", hash: "sha256:aa", profileKey: ".claude")
        let inv = inventory([item])
        XCTAssertEqual(inv.entry(named: "pdf")?.primary?.path, own)
        let plan = makePlan(.makeGlobal(names: ["pdf"], allowBlocked: []), inv,
                            resolve: { (path: String) -> String? in path == own ? own : nil })
        XCTAssertTrue(plan.skipReasons.isEmpty)
        XCTAssertEqual(plan.satisfied, 1)
        XCTAssertEqual(plan.globalNames, ["pdf"])
        XCTAssertEqual(plan.actions.filter { $0 == GlobalSkillAction.linkIntoClaude(account: accounts[1], name: "pdf") }.count, 1)
        XCTAssertEqual(plan.actions.filter { $0 == GlobalSkillAction.linkIntoClaude(account: accounts[0], name: "pdf") }.count, 0)
    }

    // MARK: - Removing

    func testRemovalOnlyTouchesLedgerLinksThatStillPointWhereTheLedgerSays() {
        let target = "/Users/y/code/a/.claude/skills/pdf"
        let globalPath = "/Users/y/.agents/skills/pdf"
        let defaultLink = "/Users/y/.claude/skills/pdf"
        let workLink = "/Users/y/.claude-work/skills/pdf"
        var ledger = SkillLedger()
        ledger.add(SkillLink(path: globalPath, target: target, name: "pdf", role: SkillLinkRole.global, created: Date()))
        ledger.add(SkillLink(path: defaultLink, target: globalPath, name: "pdf", role: SkillLinkRole.claude, created: Date()))
        ledger.add(SkillLink(path: workLink, target: globalPath, name: "pdf", role: SkillLinkRole.claude, created: Date()))
        let entry = GlobalFolderEntry(name: "pdf", path: globalPath, isLink: true, linkTarget: target,
                                      realPath: target, hash: "sha256:aa")
        let inv = inventory([skill("pdf")], global: [entry], ledger: ledger)
        XCTAssertTrue(inv.entries[0].globalLinkMadeByKeel)

        // The Work link was changed by the user: it now points somewhere else, so it stays.
        let state: (String) -> SkillPathState = { (path: String) -> SkillPathState in
            if path == globalPath { return SkillPathState.link(target: target) }
            if path == defaultLink { return SkillPathState.link(target: globalPath) }
            if path == workLink { return SkillPathState.link(target: "/Users/y/mine/pdf") }
            return SkillPathState.missing
        }
        let plan = makePlan(.removeGlobal(name: "pdf"), inv, ledger: ledger, state: state)
        XCTAssertEqual(plan.actions, [GlobalSkillAction.removeLink(path: globalPath),
                                      GlobalSkillAction.removeLink(path: defaultLink)])
        XCTAssertTrue(plan.hasChanges)
    }

    func testALinkTheUserMadeIsNeverRemoved() {
        let target = "/Users/y/code/a/.claude/skills/pdf"
        let globalPath = "/Users/y/.agents/skills/pdf"
        let entry = GlobalFolderEntry(name: "pdf", path: globalPath, isLink: true, linkTarget: target,
                                      realPath: target, hash: "sha256:aa")
        // Not in the ledger.
        let inv = inventory([skill("pdf")], global: [entry])
        XCTAssertFalse(inv.entries[0].globalLinkMadeByKeel)
        let plan = makePlan(.removeGlobal(name: "pdf"), inv,
                            state: { (path: String) -> SkillPathState in
                                path == globalPath ? SkillPathState.link(target: target) : SkillPathState.missing
                            })
        XCTAssertEqual(plan.actions.count, 1)
        XCTAssertTrue(isSkip(plan.actions[0]))

        // In the ledger, but the link was repointed since.
        var ledger = SkillLedger()
        ledger.add(SkillLink(path: globalPath, target: target, name: "pdf", role: SkillLinkRole.global, created: Date()))
        let repointed = makePlan(.removeGlobal(name: "pdf"), inventory([skill("pdf")], global: [entry], ledger: ledger),
                                 ledger: ledger,
                                 state: { (path: String) -> SkillPathState in
                                     path == globalPath ? SkillPathState.link(target: "/Users/y/other") : SkillPathState.missing
                                 })
        XCTAssertFalse(repointed.hasChanges)

        // A real folder in ~/.agents/skills is never removed, even with a ledger entry for its path.
        let real = makePlan(.removeGlobal(name: "pdf"), inventory([skill("pdf")], global: [entry], ledger: ledger),
                            ledger: ledger,
                            state: { (path: String) -> SkillPathState in
                                path == globalPath ? SkillPathState.folder : SkillPathState.missing
                            })
        XCTAssertFalse(real.hasChanges)
    }

    func testRemovableLedgerPaths() {
        XCTAssertTrue(SkillLinkRules.isRemovableLedgerPath("/Users/y/.agents/skills/pdf", home: home))
        XCTAssertTrue(SkillLinkRules.isRemovableLedgerPath("/Users/y/.claude-old/skills/pdf", home: home))
        XCTAssertFalse(SkillLinkRules.isRemovableLedgerPath("/Users/y/Documents/pdf", home: home))
        XCTAssertFalse(SkillLinkRules.isRemovableLedgerPath("/Users/y/.claude/skills/../x", home: home))
        XCTAssertFalse(SkillLinkRules.isRemovableLedgerPath("relative/skills/pdf", home: home))
        XCTAssertFalse(SkillLinkRules.isRemovableLedgerPath("/Users/y/.agents/skills/.hidden", home: home))
    }

    func testRelinkPointsABrokenLinkAtTheMovedSkill() {
        let globalPath = "/Users/y/.agents/skills/pdf"
        let old = "/Users/y/code/old/.claude/skills/pdf"
        let broken = GlobalFolderEntry(name: "pdf", path: globalPath, isLink: true, linkTarget: old)
        var ledger = SkillLedger()
        ledger.add(SkillLink(path: globalPath, target: old, name: "pdf", role: SkillLinkRole.global,
                             created: Date(), hash: "sha256:aa"))
        let inv = inventory([skill("pdf", repo: "new")], global: [broken], ledger: ledger)
        let plan = makePlan(.relink(name: "pdf", target: "/Users/y/code/new/.claude/skills/pdf"), inv, ledger: ledger,
                            state: { (path: String) -> SkillPathState in
                                path == globalPath ? SkillPathState.link(target: old) : SkillPathState.missing
                            })
        XCTAssertEqual(plan.actions, [GlobalSkillAction.removeLink(path: globalPath),
                                      GlobalSkillAction.linkGlobal(name: "pdf", target: "/Users/y/code/new/.claude/skills/pdf")])
    }

    func testFindItFallsBackToTheSameRepoNameAndPlace() {
        let globalPath = "/Users/y/.agents/skills/pdf"
        let old = "/Users/y/code/old/.claude/skills/pdf"
        let broken = GlobalFolderEntry(name: "pdf", path: globalPath, isLink: true, linkTarget: old)
        var ledger = SkillLedger()
        ledger.add(SkillLink(path: globalPath, target: old, name: "pdf", role: SkillLinkRole.global,
                             created: Date(), hash: "sha256:old"))
        func item(_ repo: String) -> LibraryItem {
            LibraryItem(kind: .skill, agent: .claude, profile: "Projects", name: "pdf",
                        source: "project:~/work/" + repo, path: "~/work/" + repo + "/.claude/skills/pdf",
                        hash: "sha256:new", description: "About pdf", profileKey: "projects")
        }
        // The skill moved to ~/work/old and was edited since (another hash): same repo name, same place in it.
        let inv = inventory([item("old")], global: [broken], ledger: ledger)
        XCTAssertEqual(GlobalSkillPlan.replacement(for: inv.entries[0], ledger: ledger)?.path,
                       "/Users/y/work/old/.claude/skills/pdf")
        // A repo of another name is not the same skill.
        let other = inventory([item("other")], global: [broken], ledger: ledger)
        XCTAssertNil(GlobalSkillPlan.replacement(for: other.entries[0], ledger: ledger))
        // No hash kept at all: the place still finds it.
        var bare = SkillLedger()
        bare.add(SkillLink(path: globalPath, target: old, name: "pdf", role: SkillLinkRole.global, created: Date()))
        XCTAssertEqual(GlobalSkillPlan.replacement(for: inv.entries[0], ledger: bare)?.path,
                       "/Users/y/work/old/.claude/skills/pdf")
    }

    // MARK: - Words

    func testAddAccountLineForSyncOnAndOff() {
        XCTAssertEqual(GlobalSkillsText.addAccountLine(syncOn: true, globalCount: 12),
                       "Skills you use everywhere (12) are added to the new account automatically.")
        XCTAssertEqual(GlobalSkillsText.addAccountLine(syncOn: false, globalCount: 12),
                       "Turn on Keep every account up to date in Skills to add shared skills to new accounts.")
        XCTAssertEqual(GlobalSkillsText.addAccountLine(syncOn: false, globalCount: 0),
                       "Turn on Keep every account up to date in Skills to add shared skills to new accounts.")
        XCTAssertEqual(GlobalSkillsText.addAccountLine(syncOn: true, globalCount: 0),
                       "Skills you use everywhere are added to the new account automatically.")
    }

    func testHeaderAndButtonTitles() {
        XCTAssertEqual(GlobalSkillsText.heading, "Your skills")
        XCTAssertEqual(GlobalSkillsText.cardTitle, "Use your skills everywhere")
        XCTAssertEqual(GlobalSkillsText.useEverywhereLine(on: 4, total: 23), "Use everywhere is on for 4 of 23 skills.")
        XCTAssertEqual(GlobalSkillsText.useEverywhereLine(on: 0, total: 1), "Use everywhere is on for 0 of 1 skill.")
        XCTAssertEqual(GlobalSkillsText.makeAllTitle, "Use all mine everywhere\u{2026}")
        XCTAssertEqual(GlobalSkillsText.switchTitle, "Use everywhere")
        XCTAssertEqual(GlobalSkillsText.syncTitle, "Keep every account up to date")
        // The main screen uses plain words: the technical ones stay in the Details text.
        for text in [GlobalSkillsText.heading, GlobalSkillsText.cardTitle, GlobalSkillsText.switchTitle,
                     GlobalSkillsText.syncTitle, GlobalSkillsText.syncExplanation, GlobalSkillsText.emptyNote,
                     GlobalSkillsText.makeAllTitle, GlobalSkillsText.makeAllWarning, GlobalSkillsText.makeAllTickRule,
                     GlobalSkillsText.useEverywhereLine(on: 4, total: 23),
                     GlobalSkillsText.addAccountLine(syncOn: true, globalCount: 3)] {
            XCTAssertFalse(text.contains("~/.agents"), text)
            XCTAssertFalse(text.lowercased().contains("link"), text)
            XCTAssertFalse(text.lowercased().contains("hash"), text)
            XCTAssertFalse(text.lowercased().contains("global"), text)
            XCTAssertFalse(text.lowercased().contains("ledger"), text)
            XCTAssertFalse(text.contains("!"), text)
        }
    }

    func testLinkLineNamesTheProjectAndTheFolder() {
        let source = SkillSource(kind: SkillSourceKind.project, label: "Project dunder",
                                 path: "/Users/y/code/dunder/.claude/skills/skill-1",
                                 linkTarget: "/Users/y/code/dunder/.claude/skills/skill-1", hash: "sha256:aa",
                                 repoPath: "/Users/y/code/dunder")
        XCTAssertEqual(GlobalSkillsText.linkLine(for: source, home: home),
                       "link to project dunder/.claude/skills/skill-1")
        let account = SkillSource(kind: SkillSourceKind.account, label: "Work \u{00B7} Claude",
                                  path: "/Users/y/.claude-work/skills/pdf", linkTarget: "/Users/y/.claude-work/skills/pdf",
                                  hash: "sha256:aa")
        XCTAssertEqual(GlobalSkillsText.linkLine(for: account, home: home), "link to ~/.claude-work/skills/pdf")
    }

    func testResultSentence() {
        let names = (1...9).map { "skill-\($0)" }
        var links: [SkillClaudeLink] = []
        for name in names {
            links.append(SkillClaudeLink(account: "Default", name: name))
            links.append(SkillClaudeLink(account: "Work", name: name))
        }
        let outcome = GlobalSkillOutcome(madeGlobal: names, claudeLinks: links,
                                         skipped: ["two different 'deploy' skills"])
        XCTAssertEqual(GlobalSkillReport.sentence(outcome),
                       "Now available everywhere: 9 skills. Skipped 1 (two different 'deploy' skills).")
        XCTAssertEqual(GlobalSkillReport.sentence(GlobalSkillOutcome()), "Nothing to change.")
        XCTAssertEqual(GlobalSkillReport.sentence(GlobalSkillOutcome(satisfied: 3)), "Already available everywhere.")
        let three = GlobalSkillOutcome(madeGlobal: ["a", "b", "c"])
        XCTAssertEqual(GlobalSkillReport.sentence(three), "Now available everywhere: 3 skills.")
        let one = GlobalSkillOutcome(madeGlobal: ["pdf"], claudeLinks: [SkillClaudeLink(account: "Default", name: "pdf")])
        XCTAssertEqual(GlobalSkillReport.sentence(one), "Now available everywhere: pdf.")
        let removed = GlobalSkillOutcome(removedGlobal: ["test-writer"], removedClaude: 2)
        XCTAssertEqual(GlobalSkillReport.sentence(removed),
                       "No longer shared: test-writer. The original stays where it is.")
        let removedTwo = GlobalSkillOutcome(removedGlobal: ["a", "b"], removedClaude: 4)
        XCTAssertEqual(GlobalSkillReport.sentence(removedTwo),
                       "No longer shared: 2 skills. The originals stay where they are.")
        let accountsOnly = GlobalSkillOutcome(claudeLinks: [SkillClaudeLink(account: "Work", name: "pdf")])
        XCTAssertEqual(GlobalSkillReport.sentence(accountsOnly), "Added 1 skill to 1 Claude account.")
        // A repair is one thing, told in one sentence; a broken link that was only removed says so.
        XCTAssertEqual(GlobalSkillReport.sentence(GlobalSkillOutcome(madeGlobal: ["pdf"], removedBroken: ["pdf"])),
                       "Fixed pdf. It works again.")
        XCTAssertEqual(GlobalSkillReport.sentence(GlobalSkillOutcome(removedClaude: 2, removedBroken: ["pdf"])),
                       "Cleaned up 1 skill that had stopped working.")
        XCTAssertTrue(GlobalSkillOutcome(removedBroken: ["pdf"]).changedAnything)
    }

    func testPreviewLinesListEveryLink() {
        let inv = inventory([skill("pdf"), skill("lint")])
        let plan = makePlan(.makeGlobal(names: ["lint", "pdf"], allowBlocked: []), inv)
        let lines = GlobalSkillsText.previewLines(plan: plan, home: home)
        XCTAssertEqual(lines[0], "Add ~/.agents/skills/lint \u{2192} ~/code/a/.claude/skills/lint")
        XCTAssertTrue(lines.contains("Add ~/.claude/skills/pdf \u{2192} ~/.agents/skills/pdf"))
        XCTAssertTrue(lines.contains("Add ~/.claude-work/skills/lint \u{2192} ~/.agents/skills/lint"))
        XCTAssertEqual(lines.count, 6)
    }

    func testCriticalAndShadowLines() {
        let risky = skill("risky")
        let finding = SecurityFinding(level: .critical, itemId: risky.id, file: "SKILL.md", line: 1, reason: "Critical thing")
        let inv = inventory([risky, skill("pdf")], findings: [finding])
        let plan = makePlan(.makeGlobal(names: ["risky", "pdf"], allowBlocked: ["risky"]), inv)
        XCTAssertEqual(GlobalSkillsText.criticalLines(plan: plan, inventory: inv, usePath: nil),
                       ["'risky' has a critical finding: Critical thing"])
        XCTAssertTrue(GlobalSkillsText.confirmMessage(plan: plan).hasPrefix("These skills will work in every agent"))

        let two = inventory([skill("deploy", repo: "a", hash: "sha256:aa"), skill("deploy", repo: "b", hash: "sha256:bb")])
        let entry = two.entries[0]
        XCTAssertEqual(GlobalSkillsText.shadowLines(entry: entry, chosenPath: "/Users/y/code/b/.claude/skills/deploy"),
                       ["In project a, Claude Code will run this version instead of that project's own 'deploy'. Codex lists both there."])
        XCTAssertTrue(GlobalSkillsText.shadowLines(entry: entry, chosenPath: "/nowhere").isEmpty)
    }

    func testPlainProblemLinesAndOwnerReasons() {
        // A fine row has no problem line; a problem row says it in plain words (no "link", no "hash").
        let fine = inventory([skill("pdf")])
        XCTAssertNil(GlobalSkillsText.problemLine(for: fine.entries[0]))
        let two = inventory([skill("deploy", repo: "a", hash: "sha256:aa"), skill("deploy", repo: "b", hash: "sha256:bb")])
        XCTAssertEqual(GlobalSkillsText.problemLine(for: two.entries[0]),
                       "Two different versions. Choose the one to use everywhere.")
        var shared = GlobalSkillEntry(name: "mine", status: GlobalSkillStatus.global, sources: [])
        XCTAssertNil(GlobalSkillsText.problemLine(for: shared))
        shared.missingIn = ["Work"]
        XCTAssertEqual(GlobalSkillsText.problemLine(for: shared), "Not available in every Claude account yet.")
        let broken = GlobalFolderEntry(name: "gone", path: "/Users/y/.agents/skills/gone", isLink: true, linkTarget: "/nowhere")
        let inv = inventory([], global: [broken])
        XCTAssertEqual(GlobalSkillsText.problemLine(for: inv.entries[0]), "Stopped working. Remove it in Finder.")
        XCTAssertNil(GlobalSkillsText.ownerReason(SkillOwner.you))
        XCTAssertEqual(GlobalSkillsText.ownerReason(SkillOwner.someoneElse), "Changed by someone else")
        XCTAssertEqual(GlobalSkillsText.ownerReason(SkillOwner.unknown), "Could not tell who changed it")
    }

    func testWordsForRowsThatAreNotLinkedIntoClaudeYet() {
        var entry = GlobalSkillEntry(name: "mine", status: GlobalSkillStatus.global, sources: [])
        entry.missingIn = ["Default", "Work"]
        XCTAssertEqual(GlobalSkillsText.notes(for: entry), ["not linked into Default and Work yet"])
        XCTAssertEqual(GlobalSkillsText.notes(for: entry, accountCount: 2), ["not linked into Claude yet"])
        XCTAssertEqual(GlobalSkillsText.notes(for: entry, accountCount: 3), ["not linked into Default and Work yet"])
        // A broken link that Keel did not make cannot be removed by Keel.
        let broken = GlobalFolderEntry(name: "gone", path: "/Users/y/.agents/skills/gone", isLink: true, linkTarget: "/nowhere")
        let inv = inventory([], global: [broken])
        XCTAssertEqual(GlobalSkillsText.statusLine(for: inv.entries[0], home: home),
                       "Link broken (not made by Keel): remove it in Finder")
        XCTAssertEqual(SkillInventory(entries: [entry]).missingCount, 1)
    }

    func testWorksInNamesToolsAndAccountsInWords() {
        // Only in one project's Claude folder.
        let project = inventory([skill("pdf")])
        XCTAssertEqual(GlobalSkillsText.worksIn(for: project.entries[0]), "Works in: only Claude Code (project a)")
        // A Codex project folder is named for Codex.
        let codexItem = LibraryItem(kind: .skill, agent: .codex, profile: "Projects", name: "lint",
                                    source: "project:~/code/a", path: "~/code/a/.agents/skills/lint",
                                    hash: "sha256:aa", description: nil, profileKey: "projects")
        XCTAssertEqual(GlobalSkillsText.worksIn(for: inventory([codexItem]).entries[0]),
                       "Works in: only Codex (project a)")
        // The same skill in a Claude account and a Codex home.
        let account = SkillSource(kind: SkillSourceKind.account, label: "Work \u{00B7} Claude",
                                  path: "/Users/y/.claude-work/skills/pdf", linkTarget: "/Users/y/.claude-work/skills/pdf",
                                  hash: "sha256:aa")
        let codex = SkillSource(kind: SkillSourceKind.codex, label: "Codex", path: "/Users/y/.codex/skills/pdf",
                                linkTarget: "/Users/y/.codex/skills/pdf", hash: "sha256:aa")
        let both = GlobalSkillEntry(name: "pdf", status: GlobalSkillStatus.notGlobal, sources: [account, codex])
        XCTAssertEqual(GlobalSkillsText.worksIn(for: both), "Works in: Claude Code (Work), Codex")
        // The default account has no name in brackets.
        var plain = account
        plain.label = "Default \u{00B7} Claude"
        let single = GlobalSkillEntry(name: "pdf", status: GlobalSkillStatus.notGlobal, sources: [plain])
        XCTAssertEqual(GlobalSkillsText.worksIn(for: single), "Works in: only Claude Code")
        // In use everywhere: Codex reads the shared folder, Claude Code needs the entry in each account.
        var shared = GlobalSkillEntry(name: "mine", status: GlobalSkillStatus.global, sources: [])
        XCTAssertEqual(GlobalSkillsText.worksIn(for: shared), "Works in: Claude Code, Codex")
        XCTAssertEqual(GlobalSkillsText.worksIn(for: shared, accountCount: 2), "Works in: Claude Code (every account), Codex")
        shared.missingIn = ["Work"]
        XCTAssertEqual(GlobalSkillsText.worksIn(for: shared, accountCount: 2),
                       "Works in: Claude Code (not yet in Work), Codex")
        shared.missingIn = ["Default", "Work"]
        XCTAssertEqual(GlobalSkillsText.worksIn(for: shared, accountCount: 2), "Works in: only Codex")
        // A broken entry works nowhere.
        let broken = GlobalFolderEntry(name: "gone", path: "/Users/y/.agents/skills/gone", isLink: true, linkTarget: "/nowhere")
        XCTAssertEqual(GlobalSkillsText.worksIn(for: inventory([], global: [broken]).entries[0]),
                       "Works in: nowhere right now")
        // Four places: three are named, the rest counted.
        let many = (1...4).map { (n: Int) -> SkillSource in
            SkillSource(kind: SkillSourceKind.account, label: "A\(n) \u{00B7} Claude", path: "/p\(n)", linkTarget: "/p\(n)",
                        hash: "sha256:aa")
        }
        XCTAssertEqual(GlobalSkillsText.worksIn(for: GlobalSkillEntry(name: "x", status: GlobalSkillStatus.notGlobal, sources: many)),
                       "Works in: Claude Code (A1), Claude Code (A2), Claude Code (A3) and 1 more")
    }

    func testAttentionLinesNameTheSkillInOnePlainSentence() {
        let fine = inventory([skill("pdf")])
        XCTAssertNil(GlobalSkillsText.attentionLine(for: fine.entries[0]))
        let two = inventory([skill("deploy", repo: "a", hash: "sha256:aa"), skill("deploy", repo: "b", hash: "sha256:bb")])
        XCTAssertEqual(GlobalSkillsText.attentionLine(for: two.entries[0]),
                       "'deploy' has two different versions. Choose the one to use everywhere.")
        var shared = GlobalSkillEntry(name: "mine", status: GlobalSkillStatus.global, sources: [])
        XCTAssertNil(GlobalSkillsText.attentionLine(for: shared))
        shared.missingIn = ["Work"]
        XCTAssertEqual(GlobalSkillsText.attentionLine(for: shared), "'mine' is not in every Claude account yet.")
        let broken = GlobalFolderEntry(name: "gone", path: "/Users/y/.agents/skills/gone", isLink: true, linkTarget: "/nowhere")
        let gone = inventory([], global: [broken])
        XCTAssertEqual(GlobalSkillsText.attentionLine(for: gone.entries[0]), "'gone' stopped working. Remove it in Finder.")
        for line in [GlobalSkillsText.attentionLine(for: two.entries[0]), GlobalSkillsText.attentionLine(for: shared),
                     GlobalSkillsText.attentionLine(for: gone.entries[0])] {
            XCTAssertFalse((line ?? "").lowercased().contains("link"))
        }
    }

    func testSkillsScreenWords() {
        XCTAssertEqual(SkillsScreenText.title, "Skills")
        XCTAssertEqual(SkillsScreenText.subtitle, "Instructions your agents can use, like 'how we write tests here'.")
        XCTAssertEqual(SkillsScreenText.explainerLines.count, 3)
        XCTAssertEqual(SkillsScreenText.explainerLines[0],
                       "A skill is a folder with a SKILL.md file: a name, when to use it, and the steps.")
        XCTAssertEqual(SkillsScreenText.attentionTitle(count: 2, skillsOnly: true), "2 skills need a look")
        XCTAssertEqual(SkillsScreenText.attentionTitle(count: 1, skillsOnly: true), "1 skill needs a look")
        XCTAssertEqual(SkillsScreenText.attentionTitle(count: 3, skillsOnly: false), "3 things need a look")
        XCTAssertEqual(SkillsScreenText.addOn(id: "mcp").title, "Connected tools (MCP)")
        XCTAssertEqual(SkillsScreenText.addOn(id: "commands").title, "Commands")
        XCTAssertEqual(SkillsScreenText.addOn(id: "agents").title, "Sub-agents")
        XCTAssertEqual(SkillsScreenText.sectionOrder, ["skills", "mcp", "commands", "agents", "hooks", "plugins", "instructions"])
        XCTAssertEqual(SkillsScreenText.needLookCount(1), "1 needs a look")
        XCTAssertEqual(SkillsScreenText.needLookCount(2), "2 need a look")
        XCTAssertEqual(SkillsScreenText.showAll(24), "Show all 24")
        XCTAssertEqual(SkillsScreenText.addOn(id: "instructions").subtitle,
                       "The notes each agent reads first (CLAUDE.md, AGENTS.md).")
        // Paths and the technical words stay in "Learn more": the other lines are plain. (The third explainer line
        // keeps "link" on purpose: it is the one word that says what Use everywhere does.)
        var plain = [SkillsScreenText.title, SkillsScreenText.subtitle, SkillsScreenText.explainerTitle,
                     SkillsScreenText.skillFilesTitle,
                     SkillsScreenText.skillFilesSubtitle]
        for id in SkillsScreenText.sectionOrder {
            plain.append(SkillsScreenText.addOn(id: id).title)
            plain.append(SkillsScreenText.addOn(id: id).subtitle)
            plain.append(SkillsScreenText.emptySection(id: id))
        }
        plain.append(contentsOf: SkillsScreenText.explainerLines)
        for text in plain {
            XCTAssertFalse(text.contains("~/"), text)
            XCTAssertFalse(text.contains("!"), text)
            for word in ["global", "ledger", "lockfile", "hash"] {
                XCTAssertFalse(text.lowercased().contains(word), text)
            }
        }
        XCTAssertTrue(SkillsScreenText.learnMore.contains("~/.agents/skills"))
    }

    func testOwnerRule() {
        let me = "global\tMe@X.com"
        XCTAssertEqual(SkillOwnerRules.owner(kind: SkillSourceKind.account, scopeLine: nil, author: nil), SkillOwner.you)
        XCTAssertEqual(SkillOwnerRules.owner(kind: SkillSourceKind.codex, scopeLine: nil, author: nil), SkillOwner.you)
        XCTAssertEqual(SkillOwnerRules.owner(kind: SkillSourceKind.project, scopeLine: me, author: "me@x.com\n"),
                       SkillOwner.you)
        // The email of a repo's own .git/config (scope local) never counts.
        XCTAssertEqual(SkillOwnerRules.owner(kind: SkillSourceKind.project, scopeLine: "local\tme@x.com", author: "me@x.com"),
                       SkillOwner.unknown)
        XCTAssertEqual(SkillOwnerRules.owner(kind: SkillSourceKind.project, scopeLine: "system\tme@x.com", author: "me@x.com"),
                       SkillOwner.you)
        // Never committed: made on this Mac.
        XCTAssertEqual(SkillOwnerRules.owner(kind: SkillSourceKind.project, scopeLine: "global\tme@x.com", author: ""),
                       SkillOwner.you)
        XCTAssertEqual(SkillOwnerRules.owner(kind: SkillSourceKind.project, scopeLine: "global\tme@x.com", author: "other@y.com"),
                       SkillOwner.someoneElse)
        XCTAssertEqual(SkillOwnerRules.owner(kind: SkillSourceKind.project, scopeLine: nil, author: "me@x.com"),
                       SkillOwner.unknown)
        XCTAssertEqual(SkillOwnerRules.owner(kind: SkillSourceKind.project, scopeLine: "global\tme@x.com", author: nil),
                       SkillOwner.unknown)
    }

    // MARK: - The ledger file format

    func testLedgerDecodingKeepsGoodEntriesAndDropsBrokenOnes() throws {
        let json = """
        {"version": 1, "keepInSync": false, "extra": 1, "links": [
          {"path": "/a/skills/x", "target": "/b/x", "name": "x", "role": "global", "created": "2026-10-25T10:00:00Z", "more": true},
          {"path": "/only/a/path"},
          {"path": "/c/skills/y", "target": "/d/y", "name": "y"}
        ]}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let ledger = try decoder.decode(SkillLedger.self, from: Data(json.utf8))
        XCTAssertEqual(ledger.links.map { $0.path }, ["/a/skills/x", "/c/skills/y"])
        XCTAssertEqual(ledger.links[0].role, SkillLinkRole.global)
        XCTAssertEqual(ledger.links[1].role, SkillLinkRole.claude)   // an unknown role is the safer one
        XCTAssertEqual(ledger.keepInSync, false)
        XCTAssertFalse(ledger.syncIsOn)
    }

    func testSyncDefaultsToOnOnceAGlobalLinkExists() {
        var ledger = SkillLedger()
        XCTAssertFalse(ledger.syncIsOn)
        ledger.add(SkillLink(path: "/c/skills/y", target: "/d/y", name: "y", role: SkillLinkRole.claude, created: Date()))
        XCTAssertFalse(ledger.syncIsOn)
        ledger.add(SkillLink(path: "/h/.agents/skills/y", target: "/d/y", name: "y", role: SkillLinkRole.global, created: Date()))
        XCTAssertTrue(ledger.syncIsOn)
        ledger.keepInSync = false
        XCTAssertFalse(ledger.syncIsOn)
        ledger.keepInSync = true
        XCTAssertTrue(ledger.syncIsOn)
    }

    func testLedgerAddReplacesTheSamePath() {
        var ledger = SkillLedger()
        ledger.add(SkillLink(path: "/p", target: "/one", name: "n", role: SkillLinkRole.global, created: Date()))
        ledger.add(SkillLink(path: "/p", target: "/two", name: "n", role: SkillLinkRole.global, created: Date()))
        XCTAssertEqual(ledger.links.count, 1)
        XCTAssertEqual(ledger.link(at: "/p")?.target, "/two")
        ledger.remove(path: "/p")
        XCTAssertTrue(ledger.links.isEmpty)
    }
}
