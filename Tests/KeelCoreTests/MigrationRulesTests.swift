// MigrationRulesTests.swift
// Tests for the pure rules that carry a Tend install (before v0.9.0) over to Keel: which names are old,
// how an old hook command is rewritten, the support folder plan, the UserDefaults keys, the forwarding
// scripts, the notice, the backup names and the Keel mark data. No files are touched here.
import XCTest
@testable import KeelCore

final class MigrationRulesTests: XCTestCase {
    private let bin = "/Users/me/Library/Application Support/Keel/bin"
    private let oldBin = "/Users/me/Library/Application Support/Tend/bin"

    // MARK: - Recognising commands (new or old name)

    func testNewAndOldScriptsAreBothRecognised() {
        XCTAssertTrue(MigrationRules.isStatusLineCommand("\"\(bin)/keel-statusline.sh\""))
        XCTAssertTrue(MigrationRules.isStatusLineCommand("\"\(oldBin)/tend-statusline.sh\""))
        XCTAssertTrue(MigrationRules.isHookCommand("\"\(bin)/keel-hook.sh\" Stop"))
        XCTAssertTrue(MigrationRules.isHookCommand("\"\(oldBin)/tend-hook.sh\" Stop"))
        XCTAssertTrue(MigrationRules.isGuardCommand("\"\(bin)/keel-guard.sh\" claude PreToolUse"))
        XCTAssertTrue(MigrationRules.isGuardCommand("\"\(oldBin)/tend-guard.sh\" claude PreToolUse"))
    }

    func testEveryOneOfKeelsScriptsIsKeels() {
        for command in ["\"\(bin)/keel-statusline.sh\"", "\"\(bin)/keel-hook.sh\" Stop",
                        "\"\(bin)/keel-guard.sh\" claude PreToolUse 540", "\"\(bin)/keel-ask.sh\" claude PermissionRequest 120",
                        "\"\(bin)/keel-subagent.sh\" claude SubagentStart", "\"\(oldBin)/tend-guard.sh\" codex PreToolUse"] {
            XCTAssertTrue(MigrationRules.isKeelScriptCommand(command), command)
        }
        for command in ["/usr/local/bin/audit.sh --token x", "/opt/extend-guard.sh claude", "npx keel"] {
            XCTAssertFalse(MigrationRules.isKeelScriptCommand(command), command)
        }
    }

    func testAForeignScriptThatMerelyEndsWithTheOldNameIsNotOurs() {
        XCTAssertFalse(MigrationRules.isGuardCommand("/opt/extend-guard.sh claude"))
        XCTAssertFalse(MigrationRules.isHookCommand("/opt/extend-hook.sh Stop"))
        XCTAssertFalse(MigrationRules.isStatusLineCommand("/opt/pretend-statusline.sh"))
        XCTAssertFalse(MigrationRules.mentionsLegacyScript("{\"command\":\"/opt/extend-guard.sh\"}"))
    }

    func testAUsersScriptWhosePathMerelyContainsAKeelNameIsNotKeels() {
        // Disconnect removes what these match, so a near-miss must never count.
        for command in ["/Users/x/bin/my-keel-hook.sh-wrapper", "~/tools/keel-hooks/run.sh", "/Users/x/bin/my-keel-hook.sh Stop",
                        "\"/opt/keel-guard.sh.bak\" claude", "/opt/keel-ask.sh2", "/opt/old-keel-subagent.sh",
                        "/opt/keel-statusline.sh.orig", "/opt/tend-hook.sh-old"] {
            XCTAssertFalse(MigrationRules.isKeelScriptCommand(command), command)
        }
    }

    func testEveryCommandKeelWritesStillMatchesItsOwnCheck() {
        XCTAssertTrue(MigrationRules.isAskCommand("\"\(bin)/keel-ask.sh\" codex PermissionRequest"))
        XCTAssertTrue(MigrationRules.isSubagentCommand("\"\(bin)/keel-subagent.sh\" claude PreToolUse"))
        XCTAssertTrue(MigrationRules.isStatusLineCommand("'/Users/a$b\"c/Library/Application Support/Keel/bin/keel-statusline.sh'"))
        XCTAssertTrue(MigrationRules.isHookCommand("/Users/x/Library/Application Support/Keel/bin/keel-hook.sh notification"))
        XCTAssertTrue(MigrationRules.isHookCommand("\"$HOME/Library/Application Support/Keel/bin/keel-hook.sh\" PreToolUse"))
        XCTAssertTrue(MigrationRules.isStatusLineCommand("\"\(bin)/keel-statusline.sh\"\n"), "a saved command with its newline")
        XCTAssertTrue(MigrationRules.isGuardCommand("keel-guard.sh"), "a bare process name")
        XCTAssertFalse(MigrationRules.isGuardCommand("\"\(bin)/keel-hook.sh\" Stop"))
    }

    func testOnlyAnOldScriptThatStandsAsAFileNameIsALegacyCommand() {
        XCTAssertTrue(MigrationRules.isLegacyCommand("\"\(oldBin)/tend-hook.sh\" Stop"))
        XCTAssertFalse(MigrationRules.isLegacyCommand("\"\(bin)/keel-hook.sh\" Stop"))
        XCTAssertFalse(MigrationRules.isLegacyCommand("echo tend-hook.sh"), "needs a folder before the name")
        XCTAssertFalse(MigrationRules.isLegacyCommand("/opt/my-tend-hook.sh"))
        XCTAssertEqual(MigrationRules.legacyScriptName(in: "\"\(oldBin)/tend-guard.sh\" claude Stop"), "tend-guard.sh")
    }

    func testMentionsHelpersReadRawText() {
        XCTAssertTrue(MigrationRules.mentionsLegacyScript("{\"statusLine\":{\"command\":\"/x/tend-statusline.sh\"}}"))
        XCTAssertFalse(MigrationRules.mentionsLegacyScript("{\"statusLine\":{\"command\":\"/x/keel-statusline.sh\"}}"))
        XCTAssertTrue(MigrationRules.mentionsGuard("/x/tend-guard.sh"))
        XCTAssertTrue(MigrationRules.mentionsGuard("/x/keel-guard.sh"))
        XCTAssertFalse(MigrationRules.mentionsGuard("/x/keel-hook.sh"))
    }

    // MARK: - Rewriting a command

    func testTheQuotedFormIsRebuiltWithTheNewFolderAndKeepsItsArguments() {
        XCTAssertEqual(MigrationRules.rewrittenCommand("\"\(oldBin)/tend-hook.sh\" Stop", binDir: bin),
                       "\"\(bin)/keel-hook.sh\" Stop")
        XCTAssertEqual(MigrationRules.rewrittenCommand("\"\(oldBin)/tend-guard.sh\" claude PreToolUse", binDir: bin),
                       "\"\(bin)/keel-guard.sh\" claude PreToolUse")
        XCTAssertEqual(MigrationRules.rewrittenCommand("\"\(oldBin)/tend-statusline.sh\"", binDir: bin),
                       "\"\(bin)/keel-statusline.sh\"")
    }

    func testTheQuotedFormIsExactlyWhatConnectWrites() {
        // An ordinary folder: the same double-quoted text as before this change.
        XCTAssertEqual(MigrationRules.rewrittenCommand("\"\(oldBin)/tend-hook.sh\" Stop", binDir: bin),
                       ClaudeSettingsEditor.hookCommand(binDir: bin, event: "Stop"))
        XCTAssertEqual(MigrationRules.rewrittenCommand("\"\(oldBin)/tend-guard.sh\" claude PreToolUse", binDir: bin),
                       ClaudeSettingsEditor.guardCommand(binDir: bin, event: "PreToolUse"))
        // A home folder with a character a shell expands inside double quotes: single quotes, as Connect writes.
        let odd = "/Users/a$b\"c/Library/Application Support/Keel/bin"
        XCTAssertEqual(MigrationRules.rewrittenCommand("\"\(oldBin)/tend-hook.sh\" Stop", binDir: odd),
                       ClaudeSettingsEditor.hookCommand(binDir: odd, event: "Stop"))
        XCTAssertEqual(MigrationRules.rewrittenCommand("\"\(oldBin)/tend-statusline.sh\"", binDir: odd),
                       "'/Users/a$b\"c/Library/Application Support/Keel/bin/keel-statusline.sh'")
        XCTAssertEqual(MigrationRules.rewrittenCommand("\"\(oldBin)/tend-statusline.sh\"", binDir: odd),
                       ClaudeSettingsEditor.statusLineCommand(binDir: odd))
        let once = MigrationRules.rewrittenCommand("\"\(oldBin)/tend-guard.sh\" codex PreToolUse", binDir: odd) ?? ""
        XCTAssertEqual(once, CodexHooksEditor.command(binDir: odd, event: "PreToolUse"))
        XCTAssertNil(MigrationRules.rewrittenCommand(once, binDir: odd), "rewriting twice changes nothing")
    }

    func testAHandEditedCommandOnlyHasTheNamesSwapped() {
        let edited = "HOME_X=1 /Users/me/Library/Application Support/Tend/bin/tend-hook.sh Stop"
        XCTAssertEqual(MigrationRules.rewrittenCommand(edited, binDir: bin),
                       "HOME_X=1 /Users/me/Library/Application Support/Keel/bin/keel-hook.sh Stop")
    }

    func testAWrapperAroundAnOldScriptKeepsItsWrapper() {
        let wrapped = "\"/opt/timeit.sh\" \"\(oldBin)/tend-hook.sh\" Stop"
        XCTAssertEqual(MigrationRules.rewrittenCommand(wrapped, binDir: bin),
                       "\"/opt/timeit.sh\" \"/Users/me/Library/Application Support/Keel/bin/keel-hook.sh\" Stop")
    }

    func testRewritingTwiceChangesNothing() {
        let once = MigrationRules.rewrittenCommand("\"\(oldBin)/tend-hook.sh\" Stop", binDir: bin) ?? ""
        XCTAssertNil(MigrationRules.rewrittenCommand(once, binDir: bin))
        XCTAssertNil(MigrationRules.rewrittenCommand("/usr/local/bin/my-hook.sh Stop", binDir: bin))
    }

    // MARK: - The support folder

    func testTheSupportFolderPlan() {
        typealias Rules = MigrationRules
        func plan(_ legacy: Rules.PathKind, _ current: Rules.PathKind, target: Bool = true, same: Bool = false,
                  copied: Bool = false) -> Rules.SupportFolderPlan {
            Rules.supportFolderPlan(legacy: legacy, current: current, legacyTargetExists: target, same: same, copiedEarlier: copied)
        }
        XCTAssertEqual(plan(.missing, .missing), .nothingToMove)
        XCTAssertEqual(plan(.missing, .folder), .nothingToMove)
        XCTAssertEqual(plan(.file, .missing), .nothingToMove, "a stray file is left alone")
        // A link Keel made (same folder as Keel's): nothing to do.
        XCTAssertEqual(plan(.symlink, .folder, same: true), .alreadyLinked)
        // The user's own link, Keel has no folder yet: the link itself moves to Keel.
        XCTAssertEqual(plan(.symlink, .missing), .moveLink)
        // The user's own link, Keel has a folder of its own: both are kept.
        XCTAssertEqual(plan(.symlink, .folder, same: false), .keepBoth)
        // A dangling link.
        XCTAssertEqual(plan(.symlink, .missing, target: false), .legacyUnavailable)
        XCTAssertEqual(plan(.symlink, .folder, target: false), .legacyUnavailable)
        XCTAssertEqual(plan(.folder, .missing), .move)
        XCTAssertEqual(plan(.folder, .folder), .keepBoth)
        XCTAssertEqual(plan(.folder, .file), .keepBoth)
        XCTAssertEqual(plan(.folder, .folder, copied: true), .copiedEarlier)
        XCTAssertEqual(plan(.folder, .missing, copied: true), .move, "a Keel folder someone deleted is brought over again")
    }

    func testWhichPlansAreSettled() {
        let settled: [MigrationRules.SupportFolderPlan] = [.nothingToMove, .alreadyLinked, .moveLink, .move, .copiedEarlier]
        for plan in settled { XCTAssertTrue(plan.isSettled, "\(plan)") }
        XCTAssertFalse(MigrationRules.SupportFolderPlan.keepBoth.isSettled)
        XCTAssertFalse(MigrationRules.SupportFolderPlan.legacyUnavailable.isSettled)
    }

    func testTheCompatLinkIsRelativeAndTheConflictNoteSaysWhatToDo() {
        XCTAssertEqual(MigrationRules.compatLinkTarget, "Keel", "relative, so it works wherever the folder is")
        let note = MigrationRules.conflictNote(reason: "both folders exist")
        XCTAssertTrue(note.contains("both folders exist"))
        XCTAssertTrue(note.contains("move the Keel folder to the Trash"))
        XCTAssertTrue(note.contains("left as it is"))
    }

    func testNames() {
        XCTAssertEqual(MigrationRules.legacyBundleId, "app.tend.mac")
        XCTAssertEqual(MigrationRules.legacySupportFolder, "Tend")
        XCTAssertEqual(MigrationRules.supportFolder, "Keel")
        XCTAssertEqual(MigrationRules.legacyLockfileName, "tend-lock.json")
        XCTAssertEqual(MigrationRules.lockfileName, "keel-lock.json")
        XCTAssertEqual(MigrationRules.notice, "Tend is now Keel. Your settings came with it.")
        XCTAssertEqual(MigrationRules.legacyScriptNames, ["tend-statusline.sh", "tend-hook.sh", "tend-guard.sh"])
    }

    // MARK: - UserDefaults keys

    func testOnlyKnownKeysThatAreMissingAreCopied() {
        let legacy: [String: Any] = [
            UpdateStore.lastCheckKey: 1.0,
            UpdateStore.notifiedKey: "0.9.0",
            "idleNotified": true,
            "NSWindow Frame foo": "x",              // not ours: never copied
            "SULastCheckTime": 3.0
        ]
        let copied = MigrationRules.defaultsToCopy(legacyDomain: legacy, existingKeys: [UpdateStore.notifiedKey])
        XCTAssertEqual(Set(copied), [UpdateStore.lastCheckKey, "idleNotified"], "an existing key wins, an unknown key stays")
    }

    func testNoOldDomainMeansNothingToCopy() {
        XCTAssertEqual(MigrationRules.defaultsToCopy(legacyDomain: nil, existingKeys: []), [])
        XCTAssertEqual(MigrationRules.defaultsToCopy(legacyDomain: [:], existingKeys: []), [])
    }

    func testTheKeyListHasNoDuplicatesAndNothingFromLicensing() {
        let keys = MigrationRules.defaultsKeys
        XCTAssertEqual(keys.count, Set(keys).count)
        for retired in RetiredLicenseCleanup.defaultsKeys {
            XCTAssertFalse(keys.contains(retired), "Keel is free: the trial and notice keys are not carried over")
        }
    }

    // MARK: - The notice

    func testTheNoticeIsDueOnceAfterAMigration() {
        XCTAssertTrue(MigrationRules.noticeDue(pending: true, shown: false))
        XCTAssertFalse(MigrationRules.noticeDue(pending: true, shown: true))
        XCTAssertFalse(MigrationRules.noticeDue(pending: false, shown: false), "a new install never sees it")
    }

    func testAnnounceWhenAnythingWasCarriedOver() {
        XCTAssertFalse(MigrationRules.shouldAnnounce(movedFolder: false, copiedKeys: 0, rewrittenFiles: 0))
        XCTAssertTrue(MigrationRules.shouldAnnounce(movedFolder: true, copiedKeys: 0, rewrittenFiles: 0))
        XCTAssertTrue(MigrationRules.shouldAnnounce(movedFolder: false, copiedKeys: 2, rewrittenFiles: 0))
        XCTAssertTrue(MigrationRules.shouldAnnounce(movedFolder: false, copiedKeys: 0, rewrittenFiles: 1))
    }

    // MARK: - The old scripts afterwards

    func testShimContentRunsTheNewScript() {
        let text = MigrationRules.shimContent(forNewName: "keel-hook.sh")
        XCTAssertTrue(text.hasPrefix("#!/bin/sh\n"))
        XCTAssertTrue(text.contains("exec \"$(dirname \"$0\")/keel-hook.sh\" \"$@\""))
        XCTAssertTrue(text.contains("/usr/bin/touch -c \"$0\""), "each use renews the week")
        XCTAssertTrue(text.contains("a week after its last use"))
        let lines = text.components(separatedBy: "\n")
        XCTAssertLessThan(lines.firstIndex(where: { $0.contains("touch") }) ?? 99, lines.firstIndex(where: { $0.hasPrefix("exec") }) ?? 0)
        XCTAssertTrue(MigrationRules.isShim(text))
        XCTAssertFalse(MigrationRules.isShim("#!/bin/sh\necho hi\n"))
    }

    func testWhatHappensToAnOldScript() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let day: TimeInterval = 24 * 3600
        let script = "#!/bin/sh\nexit 0\n"
        let shim = MigrationRules.shimContent(forNewName: "keel-hook.sh")
        typealias Rules = MigrationRules
        // The original script becomes a forwarder.
        XCTAssertEqual(Rules.action(forScript: script, modified: now, stillReferenced: false, now: now), .makeShim)
        // Something still points at it (or a file could not be rewritten): untouched.
        XCTAssertEqual(Rules.action(forScript: script, modified: now, stillReferenced: true, now: now), .leave)
        XCTAssertEqual(Rules.action(forScript: shim, modified: now.addingTimeInterval(-30 * day), stillReferenced: true, now: now), .leave)
        // A forwarder lives a week, then goes.
        XCTAssertEqual(Rules.action(forScript: shim, modified: now.addingTimeInterval(-6 * day), stillReferenced: false, now: now), .leave)
        XCTAssertEqual(Rules.action(forScript: shim, modified: now.addingTimeInterval(-8 * day), stillReferenced: false, now: now), .delete)
        XCTAssertEqual(Rules.action(forScript: shim, modified: nil, stillReferenced: false, now: now), .delete)
        // Not there: nothing to do.
        XCTAssertEqual(Rules.action(forScript: nil, modified: nil, stillReferenced: false, now: now), .leave)
    }

    // MARK: - The notice text

    func testTheNoticeTextJoinsTheMigrationLineAndTheCodexLine() {
        XCTAssertNil(MigrationRules.noticeText(migration: false, codexRetrust: false))
        XCTAssertEqual(MigrationRules.noticeText(migration: true, codexRetrust: false), MigrationRules.notice)
        XCTAssertEqual(MigrationRules.noticeText(migration: false, codexRetrust: true), MigrationRules.codexRetrustNotice)
        let both = MigrationRules.noticeText(migration: true, codexRetrust: true) ?? ""
        XCTAssertTrue(both.hasPrefix(MigrationRules.notice))
        XCTAssertTrue(both.hasSuffix("run /hooks once to trust Keel's guard again."))
    }

    // MARK: - The old Tend.app

    func testNothingRunningAndNothingInstalledMeansNoCard() {
        XCTAssertNil(MigrationRules.legacyAppPlan(running: [], installed: [], ownBundlePath: "/Applications/Keel.app"))
    }

    func testARunningCopyIsAskedToQuitAndItsFolderGoesToTheTrash() {
        let running = [MigrationRules.LegacyAppInstance(pid: 812, bundlePath: "/Applications/Tend.app")]
        let plan = MigrationRules.legacyAppPlan(running: running, installed: ["/Applications/Tend.app"],
                                                ownBundlePath: "/Applications/Keel.app")
        XCTAssertEqual(plan?.quit, running)
        XCTAssertEqual(plan?.trash, ["/Applications/Tend.app"], "a running copy counts as installed, once")
    }

    func testCopiesInTheTrashKeelItselfAndDuplicatesAreIgnored() {
        let plan = MigrationRules.legacyAppPlan(
            running: [],
            installed: ["/Users/me/.Trash/Tend.app", "/Applications/Keel.app", "/Users/me/code/tend/build/Tend.app",
                        "/Users/me/code/tend/build/Tend.app", ""],
            ownBundlePath: "/Applications/Keel.app")
        XCTAssertEqual(plan?.trash, ["/Users/me/code/tend/build/Tend.app"])
        XCTAssertEqual(plan?.quit, [])
        XCTAssertNil(MigrationRules.legacyAppPlan(running: [], installed: ["/Users/me/.Trash/Tend.app"],
                                                  ownBundlePath: "/Applications/Keel.app"))
    }

    func testARunningCopyInTheTrashIsStillAskedToQuitButNotMovedAgain() {
        let running = [MigrationRules.LegacyAppInstance(pid: 5, bundlePath: "/Users/me/.Trash/Tend.app")]
        let plan = MigrationRules.legacyAppPlan(running: running, installed: [], ownBundlePath: "/Applications/Keel.app")
        XCTAssertEqual(plan?.quit, running)
        XCTAssertEqual(plan?.trash, [])
    }

    func testTheRunningCopyIsNeverKeelItself() {
        let own = MigrationRules.LegacyAppInstance(pid: 1, bundlePath: "/Applications/Keel.app")
        XCTAssertNil(MigrationRules.legacyAppPlan(running: [own], installed: [], ownBundlePath: "/Applications/Keel.app"))
    }

    func testEveryOldScriptHasANewOne() {
        XCTAssertEqual(KeelScripts.currentName(forLegacy: "tend-statusline.sh"), "keel-statusline.sh")
        XCTAssertEqual(KeelScripts.currentName(forLegacy: "tend-hook.sh"), "keel-hook.sh")
        XCTAssertEqual(KeelScripts.currentName(forLegacy: "tend-guard.sh"), "keel-guard.sh")
        XCTAssertNil(KeelScripts.currentName(forLegacy: "something-else.sh"))
        XCTAssertEqual(KeelScripts.body(forName: "keel-hook.sh"), KeelScripts.hook)
        XCTAssertEqual(KeelScripts.body(forName: "keel-statusline.sh"), KeelScripts.statusLine)
        XCTAssertEqual(KeelScripts.body(forName: "keel-guard.sh"), KeelScripts.guardScript)
        XCTAssertNil(KeelScripts.body(forName: "tend-hook.sh"))
    }
}

final class BackupFilesTests: XCTestCase {
    private let fm = FileManager.default
    private var folder = ""

    override func setUp() {
        super.setUp()
        folder = NSTemporaryDirectory() + "keel-backup-" + UUID().uuidString
        try? fm.createDirectory(atPath: folder, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? fm.removeItem(atPath: folder)
        super.tearDown()
    }

    func testTheNamesAndOrder() {
        XCTAssertEqual(BackupFiles.path(forFile: "/a/settings.json"), "/a/settings.json.keel-backup")
        XCTAssertEqual(BackupFiles.allPaths(forFile: "/a/settings.json"),
                       ["/a/settings.json.keel-backup", "/a/settings.json.tend-backup"])
    }

    func testABackupUnderEitherNameCounts() {
        let file = folder + "/settings.json"
        XCTAssertFalse(BackupFiles.exists(forFile: file))
        fm.createFile(atPath: file + ".tend-backup", contents: Data("{}".utf8))
        XCTAssertTrue(BackupFiles.exists(forFile: file), "an old Tend backup still means Keel did not create the file")
        try? fm.removeItem(atPath: file + ".tend-backup")
        fm.createFile(atPath: file + ".keel-backup", contents: Data("{}".utf8))
        XCTAssertTrue(BackupFiles.exists(forFile: file))
    }
}

final class KeelMarkDataTests: XCTestCase {
    func testFourPartsEachStartingWithAMoveAndEndingClosed() {
        XCTAssertEqual(KeelMarkData.parts.count, 4)
        for part in KeelMarkData.parts {
            guard case .move = part.first else { return XCTFail("a part must start with a move") }
            XCTAssertEqual(part.last, .close)
        }
    }

    func testEveryPointStaysInsideTheBox() {
        let limit = KeelMarkData.viewBox
        XCTAssertEqual(limit, 64)
        for part in KeelMarkData.parts {
            for segment in part {
                var points: [(Double, Double)] = []
                switch segment {
                case .move(let x, let y), .line(let x, let y): points = [(x, y)]
                case .quad(let cx, let cy, let x, let y): points = [(cx, cy), (x, y)]
                case .close: break
                }
                for (x, y) in points {
                    XCTAssertTrue((0...limit).contains(x), "x \(x)")
                    XCTAssertTrue((0...limit).contains(y), "y \(y)")
                }
            }
        }
    }

    func testTheHullParsesToTheDrawnShape() {
        let hull = KeelMarkData.parse(KeelMarkData.hull)
        XCTAssertEqual(hull.first, .move(x: 5, y: 22.5))
        XCTAssertEqual(hull[1], .line(x: 60, y: 22.5), "H keeps the current y")
        XCTAssertEqual(hull[2], .quad(cx: 57.6, cy: 29.6, x: 51, y: 32.8))
        XCTAssertEqual(hull.count, 7)
    }

    func testCloseReturnsThePenToTheStartOfTheSubpath() {
        let segments = KeelMarkData.parse("M0 0 H10 L10 10 Z H5")
        XCTAssertEqual(segments.last, .line(x: 5, y: 0), "after Z the pen is back at (0, 0)")
    }

    func testParsingStopsAtAnUnknownCommandWithoutCrashing() {
        XCTAssertEqual(KeelMarkData.parse("M1 2 X 3 4"), [.move(x: 1, y: 2)])
        XCTAssertEqual(KeelMarkData.parse("M1"), [], "a move without its second number draws nothing")
        XCTAssertEqual(KeelMarkData.parse("M1 2 H5 Z"), KeelMarkData.parse("M 1,2 H 5 Z"), "spacing does not matter")
        XCTAssertEqual(KeelMarkData.parse(""), [])
    }
}

final class MenuBarGlyphRulesTests: XCTestCase {
    func testLimitsModeShowsBadgesWhenAnyLimitIsKnown() {
        XCTAssertEqual(MenuBarGlyphRules.glyph(mode: .limits, usageCount: 1), .usage)
        XCTAssertEqual(MenuBarGlyphRules.glyph(mode: .limits, usageCount: 3), .usage)
    }

    func testLimitsModeShowsTheKeelMarkWhenNothingIsKnown() {
        XCTAssertEqual(MenuBarGlyphRules.glyph(mode: .limits, usageCount: 0), .keelMark)
    }

    func testMemoryModeIsNeverChanged() {
        XCTAssertEqual(MenuBarGlyphRules.glyph(mode: .memory, usageCount: 0), .memory)
        XCTAssertEqual(MenuBarGlyphRules.glyph(mode: .memory, usageCount: 2), .memory)
    }
}
