// AccountTextTests.swift
// The Accounts wording that takes values: plurals, names and the "which sentence" choices. Plain strings in,
// plain strings out, so nothing here needs a clock, a disk or a time zone.
import XCTest
@testable import KeelCore

final class AccountTextTests: XCTestCase {

    // MARK: - Plurals

    func testFoundTitleSaysAccountOrAccounts() {
        XCTAssertEqual(AccountText.foundTitle(count: 1), "Found 1 more Claude account on this Mac")
        XCTAssertEqual(AccountText.foundTitle(count: 2), "Found 2 more Claude accounts on this Mac")
    }

    func testEditorsKeepAccountAgreesWithTheNumberOfEditors() {
        XCTAssertEqual(AccountText.editorsKeepAccount(names: ["VS Code"]),
                       "VS Code keeps its account until restarted.")
        XCTAssertEqual(AccountText.editorsKeepAccount(names: ["VS Code", "Cursor"]),
                       "VS Code and Cursor keep their account until restarted.")
        XCTAssertEqual(AccountText.editorsKeepAccount(names: ["VS Code", "Cursor", "Windsurf"]),
                       "VS Code, Cursor and Windsurf keep their account until restarted.")
        // With the shell hook on, terminals opened inside the editor already follow; only the editor waits.
        XCTAssertEqual(AccountText.editorsKeepAccount(names: ["VS Code"], terminalsFollow: true),
                       "VS Code keeps its account until restarted. New terminals inside it already use the new account.")
        XCTAssertEqual(AccountText.editorsKeepAccount(names: ["VS Code", "Cursor"], terminalsFollow: true),
                       "VS Code and Cursor keep their account until restarted. New terminals inside them already use the new account.")
    }

    func testDisconnectToastSaysOnlyWhatIsTrueAboutBackups() {
        XCTAssertEqual(AccountText.hookDisconnected(backups: 0),
                       "Turned off. New terminals no longer follow the selected account.")
        XCTAssertEqual(AccountText.hookDisconnected(backups: 1),
                       "Turned off. New terminals no longer follow the selected account. Your backup is still there.")
        XCTAssertEqual(AccountText.hookDisconnected(backups: 2),
                       "Turned off. New terminals no longer follow the selected account. Your backups are still there.")
    }

    // MARK: - Names

    func testNameTakenAndAlreadyCurrentNameTheAccount() {
        XCTAssertEqual(AccountText.nameTaken(name: "Work"), "There is already an account called Work.")
        XCTAssertEqual(AccountText.alreadyCurrent(label: "Work"), "Work is already the current account.")
    }

    func testSwitchToastFollowsTheShellHookSetting() {
        XCTAssertEqual(AccountText.switched(label: "Work", terminalsFollow: true),
                       "Switched to Work. New terminals use Work; open ones keep their account.")
        XCTAssertEqual(AccountText.switched(label: "Work", terminalsFollow: false),
                       "Switched to Work. Open terminals keep their account. New terminals follow it once you turn on \"New terminals use the selected account\".")
    }

    func testFailedSwitchSaysWhichAccountNewTerminalsUse() {
        XCTAssertEqual(AccountText.switchFailedRestored(target: "Work", previous: "Home"),
                       "Could not switch to Work. New terminals still use Home.")
        XCTAssertTrue(AccountText.switchFailedUnwritten(target: "Work").hasSuffix("so new terminals may use Work."))
    }

    func testTerminalTitleAddsTheCodexLogin() {
        XCTAssertEqual(AccountText.terminalTitle(label: "Work", codexLogin: false), "Work")
        XCTAssertEqual(AccountText.terminalTitle(label: "Work", codexLogin: true), "Work \u{00B7} Codex login")
    }

    func testRemovedToastNamesTheNextAccountOnlyWhenThereIsOne() {
        XCTAssertEqual(AccountText.removed(label: "Work", nowUsing: nil),
                       "Removed Work from Keel. Its folders were not touched.")
        XCTAssertEqual(AccountText.removed(label: "Work", nowUsing: "Home"),
                       "Removed Work from Keel. Now using Home. Its folders were not touched.")
    }

    func testRemoveDetailsListTheCodexFolderAndTheSwitchOnlyWhenTheyApply() {
        XCTAssertEqual(AccountText.removeDetails(label: "Work", claudePath: "~/.claude-work", codexPath: nil, switchesTo: nil),
                       ["Claude Code folder stays: ~/.claude-work",
                        "Logins are not touched. You can add the folder back later."])
        XCTAssertEqual(AccountText.removeDetails(label: "Work", claudePath: "~/.claude-work", codexPath: "~/.codex-work",
                                                 switchesTo: "Home"),
                       ["Claude Code folder stays: ~/.claude-work",
                        "Codex folder stays: ~/.codex-work",
                        "Logins are not touched. You can add the folder back later.",
                        "Work is the active account, so Keel switches to Home."])
    }

    func testCodexChoiceNamesTheOtherAccountsUsingTheFolder() {
        XCTAssertEqual(AccountText.codexChoiceTitle(path: "~/.codex-work", alsoUsedBy: []), "~/.codex-work")
        XCTAssertEqual(AccountText.codexChoiceTitle(path: "~/.codex-work", alsoUsedBy: ["Home", "Client X"]),
                       "~/.codex-work (also Home, Client X)")
    }

    // MARK: - The shell hook

    func testHookMarkersMentionTheOlderBlockOnlyWhenTheFileHasOne() {
        XCTAssertEqual(AccountText.hookMarkers(begin: "A", end: "B", legacyBegin: "C", hasOldBlock: false),
                       "the lines between A and B")
        XCTAssertEqual(AccountText.hookMarkers(begin: "A", end: "B", legacyBegin: "C", hasOldBlock: true),
                       "the lines between A and B, or the older C block")
    }

    func testDisconnectStepSaysWhoseFileIsDeleted() {
        XCTAssertEqual(AccountText.disconnectStep(path: "~/f", deletes: true, isKeelFile: true), "Deletes ~/f (Keel's own file)")
        XCTAssertEqual(AccountText.disconnectStep(path: "~/f", deletes: true, isKeelFile: false),
                       "Deletes ~/f (Keel created it and it holds only Keel's block)")
        XCTAssertEqual(AccountText.disconnectStep(path: "~/f", deletes: false, isKeelFile: false),
                       "Removes Keel's block from ~/f")
    }

    func testHookUserExportDiffersForFish() {
        XCTAssertEqual(AccountText.hookUserExport(path: "~/.zshrc", names: ["CLAUDE_CONFIG_DIR", "CODEX_HOME"], shellIsFish: false),
                       "Your ~/.zshrc also sets CLAUDE_CONFIG_DIR and CODEX_HOME. Keel's block comes last, so the active account wins.")
        XCTAssertTrue(AccountText.hookUserExport(path: "~/f", names: ["CODEX_HOME"], shellIsFish: true)
            .hasSuffix("so your line wins and switching will not change it."))
    }

    func testHookConnectedToastSaysIfAnythingChanged() {
        XCTAssertEqual(AccountText.hookConnected(name: "Work", changedAnything: true),
                       "New terminals now use Work. Open ones are not changed.")
        XCTAssertEqual(AccountText.hookConnected(name: "Work", changedAnything: false),
                       "Already on. New terminals use Work; open ones are not changed.")
    }

    func testOtherShellNoteNamesTheShellWhenKnown() {
        XCTAssertEqual(AccountText.hookNoteOtherShell(shellName: "fish"),
                       "Keel's lines are in a file that fish does not read. Turn this off, then on again for fish.")
        XCTAssertTrue(AccountText.hookNoteOtherShell(shellName: nil).hasPrefix("Keel's lines are in a file that your shell does not read."))
    }

    // MARK: - Dock and switching help

    func testDockCaptionAddsTheTerminalNoteOnlyWithoutTheHook() {
        XCTAssertFalse(AccountText.dockSwitchCaption(terminalsFollow: true).contains("Terminal and iTerm2"))
        XCTAssertTrue(AccountText.dockSwitchCaption(terminalsFollow: false).hasSuffix(AccountText.terminalAppsNote))
    }

    func testSwitchingHelpFollowsTheTwoSettings() {
        let both = AccountText.switchingHelp(terminalsFollow: true, dockFollows: true)
        XCTAssertEqual(both.summary, "Pick an account here. New terminals use it; open ones keep theirs.")
        XCTAssertEqual(both.detail.count, 5)
        XCTAssertTrue(both.detail[3].hasSuffix("(that setting is on)."))

        let neither = AccountText.switchingHelp(terminalsFollow: false, dockFollows: false)
        XCTAssertTrue(neither.summary.hasPrefix("Pick an account here. Open terminals keep theirs; new ones follow once you turn on"))
        XCTAssertTrue(neither.detail[0].hasSuffix("Until then they use whatever your shell files set."))
        XCTAssertTrue(neither.detail[2].hasPrefix("VS Code and Cursor keep their account:"))
        XCTAssertTrue(neither.detail[3].hasSuffix("(that setting is off)."))

        let dockOnly = AccountText.switchingHelp(terminalsFollow: false, dockFollows: true)
        XCTAssertTrue(dockOnly.detail[2].hasPrefix("VS Code and Cursor follow it after a restart"))
    }

    // MARK: - The Add account card

    func testAddFoldersNameWhatIsCreated() {
        XCTAssertEqual(AccountText.addFolders(claudePath: "~/.claude-work", claudeCreated: true,
                                              codexPath: "~/.codex-work", codexCreated: false),
                       "~/.claude-work (new, empty) and ~/.codex-work (already there, used as it is)")
    }

    func testHistoryNoteNamesTheSourceWhenThereIsOne() {
        XCTAssertTrue(AccountText.addHistoryNote(sourceLabel: "").contains("stay in the account they ran in"))
        XCTAssertTrue(AccountText.addHistoryNote(sourceLabel: "Home").contains("Past sessions in Home stay there"))
    }

    func testAddStepsKeepTheirOrder() {
        let steps = AccountText.addSteps(folders: "F", history: "H", switchingSummary: "S")
        XCTAssertEqual(steps.count, 5)
        XCTAssertEqual(steps[0], "Keel sets up two folders: F. Only you can open the new ones. Your current account is not changed.")
        XCTAssertEqual(steps[2], "H")
        XCTAssertEqual(steps[3], "S")
    }

    func testSettingsNoteNamesAtMostThreeKeysAndCountsTheRest() {
        let base = "Permissions, hooks and model choice. Keys and Keel's own hooks are left out."
        XCTAssertEqual(AccountText.copySettingsNote(keysLeftOut: []), base)
        XCTAssertEqual(AccountText.copySettingsNote(keysLeftOut: ["env", "apiKeyHelper"]),
                       base + " Left out here: env, apiKeyHelper.")
        XCTAssertEqual(AccountText.copySettingsNote(keysLeftOut: ["a", "b", "c", "d", "e"]),
                       base + " Left out here: a, b, c and 2 more.")
    }

    func testCopyLabelsNameTheSource() {
        XCTAssertEqual(AccountText.copyAllLabel(source: "Home"), "Copy my commands and instructions from Home")
        XCTAssertEqual(AccountText.copyHeading(source: "Home"), "Copy from Home")
        XCTAssertEqual(AccountText.copyRowTitle("Skills", count: 12), "Skills \u{00B7} 12")
        XCTAssertEqual(AccountText.addTitle(label: "Work"), "Add \"Work\"?")
        XCTAssertEqual(AccountText.adding(name: "Work"), "Adding \"Work\"\u{2026}")
    }

    // MARK: - Status lines

    func testStatusLineLeavesCodexOutForAnAccountWithoutItsOwnFolder() {
        XCTAssertEqual(AccountText.statusLine(claudeSignedIn: true, codex: .noFolder), "Claude signed in")
        XCTAssertEqual(AccountText.statusLine(claudeSignedIn: false, codex: .noFolder), "Claude not signed in")
        XCTAssertEqual(AccountText.statusLine(claudeSignedIn: true, codex: .signedIn), "Claude signed in \u{00B7} Codex signed in")
        XCTAssertEqual(AccountText.statusLine(claudeSignedIn: true, codex: .notSignedIn), "Claude signed in \u{00B7} Codex not signed in")
        XCTAssertEqual(AccountText.statusLine(claudeSignedIn: true, codex: .checking), "Claude signed in \u{00B7} Checking Codex")
        XCTAssertEqual(AccountText.statusLine(claudeSignedIn: false, codex: .unknown), "Claude not signed in \u{00B7} Codex not detected")
    }

    func testSignedInAsJoinsEmailAndOrganisation() {
        XCTAssertEqual(AccountText.signedInAs(["me@work.com", "Acme"]), "Signed in as me@work.com \u{00B7} Acme")
        XCTAssertEqual(AccountText.signedInAs(["me@work.com"]), "Signed in as me@work.com")
    }
}
