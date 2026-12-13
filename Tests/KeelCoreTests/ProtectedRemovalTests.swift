// ProtectedRemovalTests.swift
// Unit tests for removing protected worktrees (rescue steps, selectability, texts), the new
// StaleRules helpers, and the per-group process lists built by ReportBuilder.
import XCTest
@testable import KeelCore

private func worktree(dirty: Bool = false, files: Int = 0, locked: Bool = false, merged: Bool = false,
                      unpushed: Int = 0, inUse: Bool = false, inUseBy: String? = nil, branch: String? = "feature-x",
                      protection: String?, prunable: Bool = false, path: String = "/code/app-wt/feature-x",
                      ownFilters: Bool = false, submodules: Bool = false) -> Worktree {
    Worktree(path: path, repoPath: "/code/app", repoName: "app", branch: branch, head: "abc", isMerged: merged,
             isDirty: dirty, isLocked: locked, isPrunable: prunable, inUse: inUse, localOnlyCommits: unpushed,
             lastActivity: nil, protectionReason: protection, isStale: false, staleReason: nil,
             sizeBytes: 1_073_741_824, dirtyFileCount: files, inUseBy: inUseBy,
             repoHasOwnFilters: ownFilters, hasSubmodules: submodules)
}

final class ProtectedRemovalPlanTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testDirtyWorktreeGetsStashStepAndRisks() {
        let wt = worktree(dirty: true, files: 3, protection: "3 uncommitted files")
        let item = ProtectedRemovalPlan.plan(for: [wt], now: now)[0]
        XCTAssertEqual(item.risks, ["3 uncommitted files"])
        XCTAssertEqual(item.steps.count, 1)
        guard case .stash(let message) = item.steps[0] else { return XCTFail("expected a stash step") }
        XCTAssertTrue(message.hasPrefix("Keel rescue: feature-x 20"))
        XCTAssertTrue(message.hasSuffix("Z"))
        XCTAssertTrue(item.hasStash)
    }

    func testLockedGetsUnlockFirst() {
        let wt = worktree(dirty: true, files: 1, locked: true, protection: "1 uncommitted file")
        let steps = ProtectedRemovalPlan.steps(for: wt, now: now)
        XCTAssertEqual(steps.first, .unlock)
        XCTAssertEqual(steps.count, 2)
        XCTAssertEqual(ProtectedRemovalPlan.risks(for: wt), ["1 uncommitted file", "locked"])
    }

    func testUnpushedCommitsNeedNoStepButAreExplained() {
        let wt = worktree(unpushed: 1, protection: "1 commit not pushed")
        let item = ProtectedRemovalPlan.plan(for: [wt], now: now)[0]
        XCTAssertTrue(item.steps.isEmpty)
        XCTAssertEqual(item.risks, ["1 commit not pushed"])
        let text = ProtectedRemovalPlan.explanations(for: [item]).joined(separator: " ")
        XCTAssertTrue(text.contains("branch is kept"))
        XCTAssertFalse(text.contains("stash"))
    }

    func testExplanationsMentionStashList() {
        let item = ProtectedRemovalPlan.plan(for: [worktree(dirty: true, files: 2, protection: "x")], now: now)[0]
        XCTAssertTrue(ProtectedRemovalPlan.explanations(for: [item]).joined().contains("git stash list in app"))
    }

    func testInUseIsNeverSelectable() {
        let wt = worktree(dirty: true, files: 2, inUse: true, inUseBy: "node", protection: "2 uncommitted files")
        XCTAssertFalse(ProtectedRemovalPlan.isSelectable(wt))
        XCTAssertEqual(ProtectedRemovalPlan.blockedReason(wt), "In use by node")
        XCTAssertTrue(ProtectedRemovalPlan.plan(for: [wt], now: now).isEmpty)
    }

    func testUnprotectedPrunableAndMainCheckoutAreNotSelectable() {
        XCTAssertFalse(ProtectedRemovalPlan.isSelectable(worktree(protection: nil)))
        XCTAssertFalse(ProtectedRemovalPlan.isSelectable(worktree(protection: "locked", prunable: true)))
        XCTAssertFalse(ProtectedRemovalPlan.isSelectable(worktree(protection: "locked", path: "/code/app")))
    }

    func testCouldNotInspectIsStashedToBeSafe() {
        let wt = worktree(protection: "could not inspect")
        XCTAssertTrue(ProtectedRemovalPlan.steps(for: wt, now: now).contains { if case .stash = $0 { return true } else { return false } })
        XCTAssertEqual(ProtectedRemovalPlan.risks(for: wt), ["could not inspect"])
    }

    func testConfirmLineAndResultText() {
        let item = ProtectedRemovalPlan.plan(for: [worktree(dirty: true, files: 3, unpushed: 1, protection: "x")], now: now)[0]
        XCTAssertEqual(ProtectedRemovalPlan.confirmLine(item),
                       "app / feature-x · 3 uncommitted files · 1 commit not pushed")
        XCTAssertEqual(ProtectedRemovalPlan.resultText(removed: 3, stashed: 2, skipped: 0, freedText: "4.1 GB"),
                       "Removed 3 worktrees with unsaved work. 2 had changes saved to git stash. Empty the Trash to free 4.1 GB.")
        XCTAssertEqual(ProtectedRemovalPlan.buttonLabel(count: 2, sizeText: "3.1 GB"), "Remove 2 anyway · 3.1 GB")
    }
}

final class DetachedRescueTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)   // 2027-01-15 08:00 UTC

    func testDetachedUnmergedWorktreeGetsARescueBranchFirst() {
        let wt = worktree(unpushed: 2, branch: nil, protection: "2 commits not pushed", path: "/code/app-wt/spike")
        let item = ProtectedRemovalPlan.plan(for: [wt], now: now)[0]
        XCTAssertEqual(item.steps, [.keepHead(branch: "keel-rescue/spike-20270115-0800")])
        XCTAssertEqual(item.rescueBranch, "keel-rescue/spike-20270115-0800")
        XCTAssertEqual(item.risks, ["2 commits not pushed", "detached HEAD · saved as branch keel-rescue/spike-20270115-0800"])
        let text = ProtectedRemovalPlan.explanations(for: [item]).joined(separator: " ")
        XCTAssertTrue(text.contains("Detached worktrees get a branch at their last commit, so the commits stay."))
        XCTAssertFalse(text.contains("the branch is kept"), "there is no branch to keep")
    }

    func testRescueBranchComesBeforeUnlockAndStash() {
        let wt = worktree(dirty: true, files: 1, locked: true, branch: nil, protection: "1 uncommitted file")
        let steps = ProtectedRemovalPlan.steps(for: wt, now: now)
        XCTAssertEqual(steps.count, 3)
        guard case .keepHead = steps[0] else { return XCTFail("keepHead must be first") }
        XCTAssertEqual(steps[1], .unlock)
        guard case .stash = steps[2] else { return XCTFail("stash last") }
    }

    func testMergedOrBranchedWorktreesNeedNoRescueBranch() {
        XCTAssertFalse(ProtectedRemovalPlan.needsRescueBranch(worktree(merged: true, branch: nil, protection: "locked")))
        XCTAssertFalse(ProtectedRemovalPlan.needsRescueBranch(worktree(branch: "feature-x", protection: "locked")))
        XCTAssertTrue(ProtectedRemovalPlan.needsRescueBranch(worktree(branch: nil, protection: "could not inspect")))
    }

    func testRescueBranchNameIsAValidGitName() {
        let odd = worktree(branch: nil, protection: "x", path: "/code/app-wt/..weird name (1)ü")
        let name = ProtectedRemovalPlan.rescueBranchName(for: odd, now: now)
        XCTAssertTrue(name.hasPrefix("keel-rescue/"))
        XCTAssertFalse(name.contains(".."))
        XCTAssertFalse(name.contains(" "))
        XCTAssertTrue(name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "._-/".contains($0)) })
        XCTAssertTrue(name.hasSuffix("-20270115-0800"))
        XCTAssertEqual(name, "keel-rescue/weird-name--1---20270115-0800")
        // A folder name with nothing usable still gives a name.
        let empty = worktree(branch: nil, protection: "x", path: "/code/app-wt/---")
        XCTAssertEqual(ProtectedRemovalPlan.rescueBranchName(for: empty, now: now), "keel-rescue/worktree-20270115-0800")
    }

    func testRetryNameGetsASuffix() {
        XCTAssertEqual(ProtectedRemovalPlan.rescueBranchName("keel-rescue/a-1", attempt: 1), "keel-rescue/a-1")
        XCTAssertEqual(ProtectedRemovalPlan.rescueBranchName("keel-rescue/a-1", attempt: 2), "keel-rescue/a-1-2")
    }

    func testResultTextMentionsRescueBranches() {
        let one = ProtectedRemovalPlan.resultText(removed: 1, stashed: 0, skipped: 0, freedText: "1 GB",
                                                  rescueBranches: ["keel-rescue/spike-1"])
        XCTAssertTrue(one.contains("kept on branch keel-rescue/spike-1"))
        let many = ProtectedRemovalPlan.resultText(removed: 2, stashed: 0, skipped: 0, freedText: "1 GB",
                                                   rescueBranches: ["a", "b"])
        XCTAssertTrue(many.contains("2 worktrees that had no branch"))
    }
}

final class CouldNotInspectTests: XCTestCase {
    func testVariantsAreAllRecognised() {
        XCTAssertTrue(StaleRules.isCouldNotInspect("could not inspect"))
        XCTAssertTrue(StaleRules.isCouldNotInspect("could not inspect (git timed out)"))
        XCTAssertFalse(StaleRules.isCouldNotInspect("uncommitted changes"))
        XCTAssertFalse(StaleRules.isCouldNotInspect(nil))
    }

    func testTimedOutStatusStillPlansAStash() {
        let wt = worktree(protection: "could not inspect (git timed out)")
        let steps = ProtectedRemovalPlan.steps(for: wt, now: Date())
        XCTAssertTrue(steps.contains { if case .stash = $0 { return true } else { return false } })
    }
}

final class RepoFilterBlockTests: XCTestCase {
    func testRepoWithOwnFiltersCannotBeRemovedFromTend() {
        let wt = worktree(dirty: true, files: 2, protection: "could not inspect (repo defines git filters)", ownFilters: true)
        XCTAssertFalse(ProtectedRemovalPlan.isSelectable(wt))
        XCTAssertEqual(ProtectedRemovalPlan.blockedReason(wt), "Repo runs its own git filters; remove it yourself")
        XCTAssertTrue(ProtectedRemovalPlan.plan(for: [wt], now: Date()).isEmpty)
    }

    func testWorktreeWithSubmodulesCannotBeRemovedFromTend() {
        // `git stash` ignores submodules, so work inside one would not be saved first.
        let wt = worktree(dirty: true, files: 2, protection: "2 uncommitted files", submodules: true)
        XCTAssertFalse(ProtectedRemovalPlan.isSelectable(wt))
        XCTAssertEqual(ProtectedRemovalPlan.blockedReason(wt), "Has submodules; remove it yourself")
        XCTAssertTrue(ProtectedRemovalPlan.plan(for: [wt], now: Date()).isEmpty)
    }

    func testWorktreeWithoutSubmodulesStaysSelectable() {
        let wt = worktree(dirty: true, files: 2, protection: "2 uncommitted files")
        XCTAssertFalse(wt.hasSubmodules)
        XCTAssertTrue(ProtectedRemovalPlan.isSelectable(wt))
    }
}

final class BranchDeletionTests: XCTestCase {
    func testMergedFeatureBranchIsDeleted() {
        XCTAssertEqual(StaleRules.branchToDelete(branch: "feature/x", isMerged: true, defaultRef: "refs/remotes/origin/main"),
                       "feature/x")
    }

    func testUnmergedOrMissingBranchIsNeverDeleted() {
        XCTAssertNil(StaleRules.branchToDelete(branch: "feature/x", isMerged: false, defaultRef: "refs/remotes/origin/main"))
        XCTAssertNil(StaleRules.branchToDelete(branch: nil, isMerged: true, defaultRef: nil))
        XCTAssertNil(StaleRules.branchToDelete(branch: "", isMerged: true, defaultRef: nil))
    }

    func testDefaultBranchIsNeverDeleted() {
        XCTAssertNil(StaleRules.branchToDelete(branch: "main", isMerged: true, defaultRef: "refs/remotes/origin/main"))
        XCTAssertNil(StaleRules.branchToDelete(branch: "release", isMerged: true, defaultRef: "refs/heads/release"))
        XCTAssertNil(StaleRules.branchToDelete(branch: "release/2", isMerged: true, defaultRef: "refs/remotes/origin/release/2"))
    }

    func testWellKnownBranchesAreNeverDeletedEvenWithoutADefault() {
        for name in ["main", "master", "develop", "development", "trunk"] {
            XCTAssertNil(StaleRules.branchToDelete(branch: name, isMerged: true, defaultRef: nil), name)
        }
        // "main-feature" is not "main".
        XCTAssertEqual(StaleRules.branchToDelete(branch: "main-feature", isMerged: true, defaultRef: nil), "main-feature")
    }

    func testShortBranchName() {
        XCTAssertEqual(StaleRules.shortBranchName("refs/heads/a/b"), "a/b")
        XCTAssertEqual(StaleRules.shortBranchName("refs/remotes/origin/a/b"), "a/b")
        XCTAssertEqual(StaleRules.shortBranchName("plain"), "plain")
    }
}

final class GitFilterRulesTests: XCTestCase {
    func testNoFiltersAtAll() {
        XCTAssertFalse(GitFilterRules.definesOwnFilters(configOutput: ""))
        XCTAssertFalse(GitFilterRules.definesOwnFilters(configOutput: "\n  \n"))
    }

    func testFiltersFromTheUsersGlobalOrSystemConfigAreFine() {
        // git-lfs: the usual case. Includes and the XDG file report the scope of the file that
        // includes them, which is `global`, so they are trusted too.
        XCTAssertFalse(GitFilterRules.definesOwnFilters(
            configOutput: "global\tfilter.lfs.clean\nglobal\tfilter.lfs.smudge\n"))
        XCTAssertFalse(GitFilterRules.definesOwnFilters(configOutput: "system\tfilter.lfs.clean\n"))
    }

    func testRepoLocalFilterIsOwn() {
        XCTAssertTrue(GitFilterRules.definesOwnFilters(
            configOutput: "global\tfilter.lfs.clean\nlocal\tfilter.evil.clean\n"))
        XCTAssertTrue(GitFilterRules.definesOwnFilters(configOutput: "local\tfilter.evil.process\n"))
    }

    func testWorktreeAndCommandScopesAreOwn() {
        XCTAssertTrue(GitFilterRules.definesOwnFilters(configOutput: "worktree\tfilter.x.process\n"))
        XCTAssertTrue(GitFilterRules.definesOwnFilters(configOutput: "command\tfilter.x.clean\n"))
    }

    func testUnreadableLinesCountAsOwn() {
        XCTAssertTrue(GitFilterRules.definesOwnFilters(configOutput: "garbage\n"))
        XCTAssertTrue(GitFilterRules.definesOwnFilters(configOutput: "file:/Users/me/.gitconfig\tfilter.x.clean\n"))
        XCTAssertTrue(GitFilterRules.definesOwnFilters(configOutput: "\tfilter.x.clean\n"))
    }

    func testListArgumentsAskForNamesAndScopesOnly() {
        XCTAssertTrue(GitFilterRules.listFiltersArguments.contains("--name-only"))
        XCTAssertTrue(GitFilterRules.listFiltersArguments.contains("--show-scope"))
        XCTAssertTrue(GitFilterRules.listFiltersArguments.contains("--includes"))
        XCTAssertFalse(GitFilterRules.listFiltersArguments.contains("--show-origin"))
    }

    func testStatusNeverLooksInsideSubmodules() {
        XCTAssertTrue(GitFilterRules.statusArguments.contains("--ignore-submodules=all"))
        XCTAssertTrue(GitFilterRules.statusArguments.contains("--porcelain"))
        XCTAssertTrue(GitFilterRules.statusArguments.contains("--untracked-files=normal"),
                      "a config that hides untracked files must not make new work look clean")
        XCTAssertEqual(GitFilterRules.statusArguments.first, "status")
    }

    func testSubmodulePathsAreParsedAndUnsafeOnesDropped() {
        let out = "submodule.a.path vendor/a\nsubmodule.b.path ../evil\nsubmodule.c.path /abs/path\n"
            + "submodule.my lib.path libs/my lib\nsubmodule.d.path \n"
        XCTAssertEqual(GitFilterRules.submodulePaths(configOutput: out), ["vendor/a", "libs/my lib"])
        XCTAssertEqual(GitFilterRules.submodulePaths(configOutput: ""), [])
    }

    func testGitIsAlwaysRunWithSafeSettings() {
        XCTAssertTrue(Shell.safeGitConfig.contains("log.showSignature=false"))
        XCTAssertTrue(Shell.safeGitConfig.contains("core.fsmonitor=false"))
        XCTAssertTrue(Shell.safeGitConfig.contains("core.hooksPath=/dev/null"))
        XCTAssertTrue(Shell.safeGitConfig.contains("submodule.recurse=false"))
    }
}

final class StaleRulesExtraTests: XCTestCase {
    func testDirtyFileCountInReason() {
        XCTAssertEqual(StaleRules.protectionReason(dirty: true, locked: false, merged: true, localOnlyCommits: 0, dirtyFiles: 3),
                       "3 uncommitted files")
        XCTAssertEqual(StaleRules.protectionReason(dirty: true, locked: false, merged: true, localOnlyCommits: 0, dirtyFiles: 1),
                       "1 uncommitted file")
    }

    func testCountPorcelainLines() {
        XCTAssertEqual(StaleRules.countPorcelainLines(" M a.swift\n?? b.txt\n"), 2)
        XCTAssertEqual(StaleRules.countPorcelainLines(""), 0)
    }

    func testActivityText() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(StaleRules.activityText(lastActivity: now.addingTimeInterval(-3 * 86_400), now: now), "edited 3 d ago")
        XCTAssertEqual(StaleRules.activityText(lastActivity: now.addingTimeInterval(-60), now: now), "edited today")
        XCTAssertNil(StaleRules.activityText(lastActivity: nil, now: now))
    }
}

final class ReportMembersTests: XCTestCase {
    private func p(_ pid: Int32, _ ppid: Int32, _ name: String, path: String, mb: UInt64, kind: ProcKind = .other,
                   cmd: String = "") -> ProcInfo {
        ProcInfo(pid: pid, ppid: ppid, startSec: 1, name: name, path: path, footprint: mb * 1_048_576,
                 cpuPercent: 0, kind: kind, command: name, commandLine: cmd)
    }

    func testAppGroupMembersTagsAndBundlePath() {
        let main = "/Applications/Cursor.app/Contents/MacOS/Cursor"
        let helper = "/Applications/Cursor.app/Contents/Frameworks/Cursor Helper.app/Contents/MacOS/Cursor Helper"
        let report = ReportBuilder.build(procs: [p(1, 0, "launchd", path: "/sbin/launchd", mb: 1),
                                                 p(30, 1, "Cursor", path: main, mb: 900),
                                                 p(31, 30, "Cursor Helper", path: helper, mb: 300)], now: Date())
        let cursor = report.aiApps[0]
        XCTAssertEqual(cursor.bundlePath, "/Applications/Cursor.app")
        XCTAssertEqual(cursor.members.map { $0.tag }, [.mainApp, .helper])
        XCTAssertFalse(cursor.members[0].isSelectable)
        XCTAssertTrue(cursor.members[1].isSelectable)
        XCTAssertEqual(cursor.members[1].parentName, "Cursor")
    }

    func testMembersAreCappedAtFiftyBiggestFirst() {
        var procs: [ProcInfo] = []
        for i in 0..<60 {
            procs.append(p(Int32(100 + i), 1, "Slack Helper", path: "/Applications/Slack.app/Contents/Frameworks/H.app/Contents/MacOS/H", mb: UInt64(i + 1)))
        }
        let slack = ReportBuilder.build(procs: procs, now: Date()).otherApps[0]
        XCTAssertEqual(slack.members.count, 50)
        XCTAssertEqual(slack.hiddenCount, 10)
        // The 50 biggest are listed (the 10 smallest, 1 to 10 MB, are not), in a steady order that
        // does not depend on size: oldest first, then by pid.
        XCTAssertTrue(slack.members.allSatisfy { $0.footprint >= 11 * 1_048_576 })
        XCTAssertEqual(slack.members.map { $0.pid }, slack.members.map { $0.pid }.sorted())
        // "Stop all" still reaches the 10 that are not listed.
        XCTAssertEqual(slack.hiddenTargets.count, 10)
        XCTAssertEqual(slack.hiddenTargets.reduce(UInt64(0)) { $0 + $1.footprint }, 55 * 1_048_576)
    }

    func testAgentSessionMembersAndProtection() {
        let procs = [p(10, 1, "claude", path: "/usr/local/bin/claude", mb: 500, kind: .claudeCode),
                     p(11, 10, "node", path: "/usr/local/bin/node", mb: 200, kind: .mcp),
                     p(12, 10, "postgres", path: "/opt/postgres", mb: 50)]
        let session = ReportBuilder.build(procs: procs, now: Date()).agents[0]
        XCTAssertEqual(session.members.count, 3)
        XCTAssertTrue(session.members[0].isSessionRoot)
        XCTAssertEqual(session.members.first { $0.pid == 11 }?.tag, .mcp)
        let pg = session.members.first { $0.pid == 12 }
        XCTAssertEqual(pg?.tag, .protected)
        XCTAssertEqual(pg?.protectedReason, "Background service")
    }

    func testLeftoversAreRemovedFromAppGroups() {
        let node = p(20, 1, "node", path: "/usr/local/bin/node", mb: 300)
        let leftover = Leftover(pid: 20, ppid: 1, parentName: "launchd", startSec: 1, name: "node", kindLabel: "Node script",
                                origin: "Terminal", reasonText: "Parent exited · idle 1h 0m", idleSeconds: 3_600,
                                footprint: 300 * 1_048_576, cpuPercent: 0, uptimeSeconds: 10, isZombie: false,
                                isIdle: true, port: nil, shortCommand: "")
        let report = ReportBuilder.build(procs: [node], now: Date(), leftovers: [leftover])
        XCTAssertTrue(report.otherApps.isEmpty)
        XCTAssertEqual(report.staleLeftoverBytes, 300 * 1_048_576)
        XCTAssertTrue(report.recentlyOrphaned.isEmpty)
    }

    func testBarSummarySaysTrashAndBranchesStay() {
        XCTAssertEqual(ProtectedRemovalPlan.barSummary,
                       "Saves unsaved work first \u{00B7} moves to the Trash \u{00B7} branches stay")
    }
}
