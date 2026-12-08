// OnboardingNewStepsTests.swift
// The setup steps added on 2026-12-08 after the steps became remembered one by one: the terminals step ("Should new
// terminals use the account you pick?", id "terminals") and the status line step ("Turn on Keel's status line", id
// "statusline"); the drawn status line on the consent screen and that step (StatusLinePreview, checked against the real
// keel-statusline.sh); and the plain "Not signed in to Claude yet" on the folders step's rows. Pure rules only, plus one
// run of the real script with /bin/sh in a temp home.
import XCTest
@testable import KeelCore

final class OnboardingNewStepsTests: XCTestCase {
    private typealias M = OnboardingModel
    private typealias S = SetupSteps

    // MARK: - The terminals step: when it applies

    func testTheTerminalsStepAppliesOnlyWithTwoAccountsAShellKeelCanSetUpAndTheHookOff() {
        XCTAssertFalse(S.applies(.terminals, facts: SetupStepFacts(accounts: 1, shell: .zsh)), "one account")
        XCTAssertTrue(S.applies(.terminals, facts: SetupStepFacts(accounts: 2, shell: .zsh)), "two accounts")
        XCTAssertTrue(S.applies(.terminals, facts: SetupStepFacts(accounts: 3, shell: .bash)))
        XCTAssertTrue(S.applies(.terminals, facts: SetupStepFacts(accounts: 2, shell: .fish)))
        XCTAssertFalse(S.applies(.terminals, facts: SetupStepFacts(accounts: 2, shell: .zsh, terminalsHookOn: true)),
                       "the hook is already on")
        XCTAssertFalse(S.applies(.terminals, facts: SetupStepFacts(accounts: 2, shell: .zsh, terminalsHookOn: nil)),
                       "the shell files were not read yet (right after launch): not on a guess")
        XCTAssertFalse(S.applies(.terminals, facts: SetupStepFacts(accounts: 2, shell: .other)),
                       "a shell Keel cannot set up")
        XCTAssertFalse(S.applies(.terminals, facts: SetupStepFacts()), "the defaults: one account")
    }

    func testTheFoldersStepsChoicesCountTowardTheAccounts() {
        // One account (~/.claude) and a found folder ticked "Separate account": a second account is coming.
        let separate = S.accountsAfterChoices(accounts: 1, accountsLeaving: 0, foundChoices: [.separate])
        XCTAssertEqual(separate, 2)
        XCTAssertTrue(S.applies(.terminals, facts: SetupStepFacts(hasFoldersToChoose: true, accounts: separate)))
        // "Part of" or Ignore adds none.
        XCTAssertEqual(S.accountsAfterChoices(accounts: 1, accountsLeaving: 0, foundChoices: [.partOf, .ignore]), 1)
        // An account counted as part of another (or ignored) on the step leaves the list.
        XCTAssertEqual(S.accountsAfterChoices(accounts: 2, accountsLeaving: 1, foundChoices: []), 1)
        XCTAssertEqual(S.accountsAfterChoices(accounts: 2, accountsLeaving: 1, foundChoices: [.separate]), 2)
        // ~/.claude's account always stays.
        XCTAssertEqual(S.accountsAfterChoices(accounts: 1, accountsLeaving: 3, foundChoices: []), 1)
    }

    // MARK: - The status line step: when it applies

    private func folder(_ dir: String, _ account: String?, connected: Bool,
                        _ problem: StatusLineProblem? = nil) -> OnboardingStatusLineFolder {
        OnboardingStatusLineFolder(dir: dir, account: account, connected: connected, problem: problem)
    }

    private func statusLineFacts(_ folders: [OnboardingStatusLineFolder], firstSetup: Bool = false) -> SetupStepFacts {
        SetupStepFacts(firstSetup: firstSetup, statusLineAccountsToFix: OnboardingStatusLine.rows(folders).count)
    }

    func testTheStatusLineStepAppliesWhenAnAccountsStatusLineIsOffOrLost() {
        let allOn = [folder("/h/.claude", "Work", connected: true), folder("/h/.claude-p", "Personal", connected: true)]
        XCTAssertFalse(S.applies(.statusline, facts: statusLineFacts(allOn)), "all on")

        let oneOff = [folder("/h/.claude", "Work", connected: true), folder("/h/.claude-p", "Personal", connected: false)]
        XCTAssertTrue(S.applies(.statusline, facts: statusLineFacts(oneOff)), "one off")
        XCTAssertFalse(S.applies(.statusline, facts: statusLineFacts(oneOff, firstSetup: true)),
                       "the first setup: screen 1's goal covers it")

        let override = [folder("/h/.claude", "Work", connected: true,
                               .projectOverride(folder: "/w/api", file: ".claude/settings.json"))]
        XCTAssertFalse(S.applies(.statusline, facts: statusLineFacts(override)),
                       "a project's own status line is the Now tab's to say")
        let notRunning = [folder("/h/.claude", "Work", connected: true, .notRunning(folder: "api")),
                          folder("/h/.claude-x", "Side", connected: true, .noLimits)]
        XCTAssertFalse(S.applies(.statusline, facts: statusLineFacts(notRunning)), "nothing Keel can fix")

        let ignored = [folder("/h/.claude", "Work", connected: true), folder("/h/.claude-old", nil, connected: false)]
        XCTAssertFalse(S.applies(.statusline, facts: statusLineFacts(ignored)), "an ignored folder never counts")

        let partOff = [folder("/h/.claude", "Work", connected: true), folder("/h/.claude-2", "Work", connected: false)]
        XCTAssertTrue(S.applies(.statusline, facts: statusLineFacts(partOff)), "a folder that is part of Work")
        XCTAssertEqual(OnboardingStatusLine.rows(partOff),
                       [OnboardingStatusLineRow(account: "Work", state: .off, dirs: ["/h/.claude-2"])])

        let replaced = [folder("/h/.claude", "Work", connected: false, .lostFromSettings(replaced: true))]
        XCTAssertTrue(S.applies(.statusline, facts: statusLineFacts(replaced)))
        let missing = [folder("/h/.claude", "Work", connected: true, .scriptMissing)]
        XCTAssertTrue(S.applies(.statusline, facts: statusLineFacts(missing)))
    }

    func testEachFoldersStateAndTheRows() {
        typealias L = OnboardingStatusLine
        XCTAssertEqual(L.state(connected: true, problem: nil), .on)
        XCTAssertEqual(L.state(connected: true, problem: .scriptMissing), .scriptMissing)
        XCTAssertEqual(L.state(connected: true, problem: .noLimits), .on)
        XCTAssertEqual(L.state(connected: false, problem: nil), .off)
        XCTAssertEqual(L.state(connected: false, problem: .lostFromSettings(replaced: true)), .replaced)
        XCTAssertEqual(L.state(connected: false, problem: .lostFromSettings(replaced: false)), .off,
                       "removed, not replaced: it is off")
        let rows = L.rows([folder("/h/.claude", "Work", connected: false, .lostFromSettings(replaced: true)),
                           folder("/h/.claude-p", "Personal", connected: false),
                           folder("/h/.claude-w2", "Work", connected: false)])
        XCTAssertEqual(rows.map { $0.account }, ["Work", "Personal"], "one row per account, in the folders' order")
        XCTAssertEqual(rows.first?.state, .replaced, "the state of the account's first folder that is not on")
        XCTAssertEqual(rows.first?.dirs, ["/h/.claude", "/h/.claude-w2"], "Turn on fixes every folder of the account")
    }

    // MARK: - Order, ids, eyebrows, Back and Esc

    func testTheNewStepsPlaces() {
        XCTAssertEqual(M.setupOrder, [.goals, .folders, .terminals, .tabtitles, .backup, .statusline, .changes, .done])
        XCTAssertEqual(M.Screen.terminals.id, "terminals")
        XCTAssertEqual(M.Screen.statusline.id, "statusline")
        XCTAssertEqual(M.number(.terminals), 6, "added at the end: no other analytics number moves")
        XCTAssertEqual(M.number(.statusline), 7)
        XCTAssertEqual(AnalyticsEvent.onboardingStepViewed(step: M.number(.statusline)).properties["step"],
                       AnalyticsValue.int(7), "counted under its own number")
        XCTAssertEqual(M.escape(.terminals), .skipStep, "Esc is Not now")
        XCTAssertEqual(M.escape(.statusline), .skipStep, "Esc is Not now")
        // Back never lands on them: neither holds a choice for the screens after it.
        let full = M.order(showsFolders: true, showsTerminals: true, showsStatusLine: true, showsTabTitles: true)
        XCTAssertEqual(full, M.setupOrder)
        XCTAssertEqual(M.previous(before: .changes, in: full), .folders)
        XCTAssertEqual(M.previous(before: .changes, in: [.goals, .terminals, .backup, .changes, .done]), .goals)
        XCTAssertEqual(M.next(after: .folders, in: full), .terminals)
        XCTAssertEqual(M.next(after: .backup, in: full), .statusline)
    }

    func testTheEyebrowsCountTheNewSteps() {
        // Run setup again with two accounts, a found folder and an account whose status line is off.
        let replay = M.order(showsFolders: true, showsTerminals: true, showsStatusLine: true)
        XCTAssertEqual(M.eyebrow(.goals, steps: replay), "1 of 7")
        XCTAssertEqual(M.eyebrow(.terminals, steps: replay), "3 of 7")
        XCTAssertEqual(M.eyebrow(.backup, steps: replay), "4 of 7")
        XCTAssertEqual(M.eyebrow(.statusline, steps: replay), "5 of 7")
        XCTAssertEqual(M.eyebrow(.done, steps: replay), "7 of 7")
        // The first setup with two accounts and no folder to choose for: the status line step never comes there.
        let first = S.stepsToShow(seen: [], applying: S.applying(facts: SetupStepFacts(
            accounts: 2, shell: .zsh, firstSetup: true, statusLineAccountsToFix: 1)))
        XCTAssertEqual(first, [.goals, .terminals, .tabtitles, .backup, .changes, .done])
        XCTAssertEqual(M.eyebrow(.terminals, steps: first), "2 of 6")
        XCTAssertEqual(M.eyebrow(.tabtitles, steps: first), "3 of 6")
        XCTAssertEqual(M.eyebrow(.done, steps: first), "6 of 6")
        // One account: the setup it always had.
        XCTAssertEqual(M.order(), [.goals, .backup, .changes, .done])
        XCTAssertEqual(M.eyebrow(.backup), "2 of 4")
    }

    // MARK: - People who update

    func testAnUpgraderWithTwoAccountsSeesTheTerminalsStepOnce() {
        // The setup of the build before: every step of that time seen.
        let seen = ["goals", "changes", "done", "folders", "backup"]
        let applying = S.applying(facts: SetupStepFacts(hasFoldersToChoose: true, accounts: 2, shell: .zsh,
                                                        tabTitlesOn: true))
        let steps = S.stepsToShow(seen: seen, applying: applying)
        XCTAssertEqual(steps, [.terminals])
        XCTAssertEqual(S.newEyebrow(.terminals, steps: steps), "New in Keel \u{00B7} 1 of 1")
        // Turn on or Not now: seen, and never shown again.
        let after = S.seen(after: .passed(.terminals, next: nil), steps: steps, seen: seen)
        XCTAssertEqual(after, seen + ["terminals"])
        XCTAssertEqual(S.stepsToShow(seen: after, applying: applying), [])
        // Later: it comes back.
        XCTAssertEqual(S.seen(after: .later, steps: steps, seen: seen), seen)
        // One account: nothing new.
        XCTAssertEqual(S.stepsToShow(seen: seen, applying: S.applying(facts: SetupStepFacts(accounts: 1))), [])
    }

    func testAnUpdateFrom100WithPersonalsStatusLineOffShowsFoldersTerminalsBackupAndStatusLine() {
        // Keel 1.0.0's file: the setup was done, no list of steps seen. Two accounts (Default and Personal), zsh, the hook
        // off, Personal's "Show limits and status" off.
        let seen = S.migratedSeen(onboardingDone: true, foldersReviewed: false)
        let personalOff = OnboardingStatusLine.rows([folder("/h/.claude", "Work", connected: true),
                                                     folder("/h/.claude-personal", "Personal", connected: false)])
        let facts = SetupStepFacts(hasFoldersToChoose: true, accounts: 2, shell: .zsh, terminalsHookOn: false,
                                   firstSetup: false, statusLineAccountsToFix: personalOff.count, tabTitlesOn: true)
        let steps = S.stepsToShow(seen: seen, applying: S.applying(facts: facts))
        XCTAssertEqual(steps, [.folders, .terminals, .backup, .statusline])
        XCTAssertEqual(S.newEyebrow(.statusline, steps: steps), "New in Keel \u{00B7} 4 of 4")
        // With the shell hook already on: the folders step, the backup step and the status line step.
        var hookOn = facts
        hookOn.terminalsHookOn = true
        XCTAssertEqual(S.stepsToShow(seen: seen, applying: S.applying(facts: hookOn)), [.folders, .backup, .statusline])
        // Its last step ends the run ("All set."): there is no consent screen without screen 1.
        XCTAssertNil(M.next(after: .statusline, in: steps))
    }

    func testTheTabTitlesStepIsOptionalAndComesOnceWithTwoAccounts() {
        XCTAssertFalse(S.applies(.tabtitles, facts: SetupStepFacts(accounts: 1)), "one account")
        XCTAssertTrue(S.applies(.tabtitles, facts: SetupStepFacts(accounts: 2)), "two accounts, the setting off")
        XCTAssertTrue(S.applies(.tabtitles, facts: SetupStepFacts(accounts: 2, shell: .other)), "any shell")
        XCTAssertFalse(S.applies(.tabtitles, facts: SetupStepFacts(accounts: 2, tabTitlesOn: true)), "already on")
        XCTAssertEqual(M.Screen.tabtitles.id, "tabtitles")
        XCTAssertEqual(M.number(.tabtitles), 8, "added at the end: no other analytics number moves")
        XCTAssertEqual(M.escape(.tabtitles), .skipStep, "Esc is Not now")
        XCTAssertTrue(M.passedOverByBack.contains(.tabtitles), "Back never lands on it")
        // Someone who updates with two accounts and the hook on already: only this step, once.
        let seen = ["goals", "changes", "done", "folders", "backup", "terminals"]
        let applying = S.applying(facts: SetupStepFacts(accounts: 2, terminalsHookOn: true))
        let steps = S.stepsToShow(seen: seen, applying: applying)
        XCTAssertEqual(steps, [.tabtitles])
        XCTAssertEqual(S.newEyebrow(.tabtitles, steps: steps), "New in Keel \u{00B7} 1 of 1")
        let after = S.seen(after: .passed(.tabtitles, next: nil), steps: steps, seen: seen)
        XCTAssertEqual(S.stepsToShow(seen: after, applying: applying), [])
        // With the hook off too: both, terminals first.
        XCTAssertEqual(S.stepsToShow(seen: ["goals", "changes", "done", "folders", "backup"],
                                     applying: S.applying(facts: SetupStepFacts(accounts: 2))),
                       [.terminals, .tabtitles])
    }

    func testTheTabTitlesStepsWords() {
        XCTAssertEqual(OnboardingTabTitles.optionalTag, "Optional")
        XCTAssertTrue(OnboardingTabTitles.laterLine.hasPrefix("Off unless you turn it on."))
        XCTAssertTrue(OnboardingTabTitles.laterLine.contains("Settings \u{203A} Advanced"))
        XCTAssertEqual(OnboardingTabTitles.previewTitles(accountNames: ["Personal", "Work", "Lab"]),
                       ["Personal \u{00B7} fix-login", "Work \u{00B7} api"])
        XCTAssertEqual(OnboardingTabTitles.previewTitles(accountNames: ["Yash"]),
                       ["Yash \u{00B7} fix-login", "Personal \u{00B7} api"], "fewer than two: a stand-in fills in")
        XCTAssertEqual(OnboardingTabTitles.previewTitles(accountNames: []),
                       ["Personal \u{00B7} fix-login", "Work \u{00B7} api"])
        XCTAssertEqual(OnboardingTabTitles.previewTitles(accountNames: ["Line\nbreak", "Work"]).first,
                       "Linebreak \u{00B7} fix-login", "cleaned as a real title")
    }

    func testAnUpgraderWhoseStatusLineWasReplacedSeesTheStepOnce() {
        let seen = ["goals", "changes", "done", "folders", "backup"]
        let facts = SetupStepFacts(statusLineAccountsToFix: 1)
        XCTAssertEqual(S.stepsToShow(seen: seen, applying: S.applying(facts: facts)), [.statusline])
        XCTAssertEqual(S.stepsToShow(seen: seen + ["statusline"], applying: S.applying(facts: facts)), [])
        XCTAssertEqual(S.stepsToShow(seen: seen, applying: S.applying(facts: SetupStepFacts())), [], "all on")
    }

    func testTheFlowStartsWithNothingPressed() {
        let flow = OnboardingFlowState(run: .newSteps, steps: [.terminals, .statusline])
        XCTAssertEqual(flow.screen, .terminals)
        XCTAssertEqual(flow.terminals, .notStarted)
        XCTAssertEqual(flow.statusLine, .notStarted)
        XCTAssertEqual(flow.selection(found: OnboardingFound(claudeAccounts: ["Work"], codex: false, agentsRunning: 0),
                                      physicalMemoryBytes: 8 * 1_073_741_824), [], "no goal is set up without screen 1")
    }

    // MARK: - Words

    func testTheTerminalsStepsWords() {
        typealias T = OnboardingTerminals
        XCTAssertEqual(T.title, "Should new terminals use the account you pick?")
        XCTAssertEqual(T.turnOnWord, "Turn on")
        XCTAssertEqual(T.notNowWord, "Not now")
        XCTAssertTrue(T.subtitle.contains("Open terminal as"))
        XCTAssertEqual(T.fileLine(shell: .zsh, files: ["~/.zshrc"]), "Keel adds these lines to ~/.zshrc:")
        XCTAssertEqual(T.fileLine(shell: .bash, files: ["~/.bash_profile", "~/.bashrc"]),
                       "Keel adds these lines to ~/.bash_profile and ~/.bashrc:")
        XCTAssertEqual(T.undoLine(shell: .zsh, fileCount: 1),
                       "Keel backs the file up first and takes these lines out again when you turn this off.")
        XCTAssertEqual(T.blockLines(for: .zsh),
                       [ShellHookRules.beginMarker, ShellHookRules.posixSourceLine, ShellHookRules.endMarker],
                       "exactly the block ShellHookRules.insert adds")
        XCTAssertEqual(ShellHookRules.insert(into: ""), T.blockLines(for: .bash).joined(separator: "\n") + "\n")
        XCTAssertEqual(T.blockLines(for: .fish).joined(separator: "\n") + "\n", ShellHookRules.fishFileContent())
        XCTAssertTrue(T.fileLine(shell: .fish, files: ["~/.config/fish/conf.d/keel-accounts.fish"]).hasPrefix("Keel adds a file of its own"))
        for text in [T.title, T.subtitle, T.undoLine(shell: .fish, fileCount: 1), T.undoLine(shell: .bash, fileCount: 2),
                     T.unknownProblem, OnboardingStatusLine.title, OnboardingStatusLine.subtitle,
                     OnboardingStatusLine.allOnLine, StatusLinePreview.caption, OnboardingSignIn.laterHint] {
            XCTAssertFalse(text.contains("!"), text)
            XCTAssertFalse(text.lowercased().contains("simply"), text)
            XCTAssertFalse(text.lowercased().contains("just "), text)
            XCTAssertFalse(text.contains(" we "), text)
        }
    }

    func testTheStatusLineStepsWords() {
        typealias L = OnboardingStatusLine
        XCTAssertEqual(L.title, "Turn on Keel\u{2019}s status line")
        XCTAssertEqual(L.subtitle,
                       "Keel reads your usage limits from Claude Code\u{2019}s status line, and these accounts don\u{2019}t have it yet:")
        XCTAssertEqual(L.stateWords(.off), "off")
        XCTAssertEqual(L.stateWords(.replaced), "replaced by another status line")
        XCTAssertEqual(L.stateWords(.scriptMissing), "Keel\u{2019}s script is missing")
        XCTAssertEqual(L.primaryTitle(accounts: ["Personal"]), "Turn on for Personal")
        XCTAssertEqual(L.primaryTitle(accounts: ["Work", "Personal"]), "Turn on for 2 accounts")
        XCTAssertEqual(L.names(["Work"]), "Work")
        XCTAssertEqual(L.names(["Work", "Personal", "Side"]), "Work, Personal and Side")
        XCTAssertEqual(L.failureLine(account: "Personal", reason: "Keel could not save the change: disk full"),
                       "Personal: Keel could not save the change: disk full")
    }

    func testTheRowsSayPlainlyWhenAFolderHasNoSignIn() {
        typealias I = OnboardingSignIn
        XCTAssertEqual(OnboardingFolders.loginLine(.notSignedIn), "Not signed in to Claude yet")
        XCTAssertEqual(I.codexLine(codexOnMac: true, state: .notLoggedIn), "Codex: not signed in yet")
        XCTAssertNil(I.codexLine(codexOnMac: true, state: .unknown), "unknown says nothing")
        XCTAssertNil(I.codexLine(codexOnMac: true, state: nil), "not checked says nothing")
        XCTAssertNil(I.codexLine(codexOnMac: true, state: .loggedIn))
        XCTAssertNil(I.codexLine(codexOnMac: false, state: .notLoggedIn), "no Codex on this Mac")
        XCTAssertEqual(I.hint(claude: .notSignedIn, codexLine: nil),
                       "You can sign in after setup: Settings \u{203A} Accounts, or the account\u{2019}s checklist.")
        XCTAssertNotNil(I.hint(claude: .signedIn(email: "a@b.c"), codexLine: I.codexNotSignedIn))
        XCTAssertNil(I.hint(claude: .signedIn(email: nil), codexLine: nil))
        XCTAssertNil(I.hint(claude: .unknown, codexLine: nil), "Keel could not tell: nothing is guessed")
        XCTAssertNil(I.hint(claude: .checking, codexLine: nil))
    }

    func testARowTheCheckCouldNotAnswerSaysWhatTheNowTabSays() {
        typealias I = OnboardingSignIn
        // An account Keel knows is signed out (e.g. no .claude.json on 2.1.88+): the same words as the Now tab.
        let row = I.rowLogin(.unknown, accountSignedOut: true)
        XCTAssertEqual(OnboardingFolders.loginLine(row), "Not signed in to Claude yet")
        XCTAssertEqual(I.hint(claude: row, codexLine: nil), I.laterHint)
        // Keel cannot tell: still "Couldn't check", no hint.
        XCTAssertEqual(OnboardingFolders.loginLine(I.rowLogin(.unknown, accountSignedOut: false)), "Couldn\u{2019}t check")
        // The check's own answer always wins.
        XCTAssertEqual(I.rowLogin(.signedIn(email: "a@b.c"), accountSignedOut: true), .signedIn(email: "a@b.c"))
        XCTAssertEqual(I.rowLogin(.checking, accountSignedOut: true), .checking)
        XCTAssertEqual(I.rowLogin(.notSignedIn, accountSignedOut: false), .notSignedIn)
    }

    // MARK: - The drawn status line

    func testTheSampleLineHasTheScriptsFormat() {
        XCTAssertEqual(StatusLinePreview.sample(account: "Personal"),
                       "Personal \u{00B7} Opus 4.5 \u{00B7} Worktree: fix-login \u{00B7} 5-hour: 38% \u{00B7} Week: 12% \u{00B7} Context used: 41%")
        XCTAssertEqual(StatusLinePreview.sample(account: nil),
                       "Opus 4.5 \u{00B7} Worktree: fix-login \u{00B7} 5-hour: 38% \u{00B7} Week: 12% \u{00B7} Context used: 41%")
        XCTAssertEqual(StatusLinePreview.sample(account: "  "), StatusLinePreview.sample(account: nil),
                       "an empty name is left out")
        XCTAssertEqual(StatusLinePreview.caption,
                       "Claude Code shows this line under your prompt. If you already have your own status line, yours stays and Keel reads the limits behind it.")
        XCTAssertTrue(StatusLinePreview.accessibilityLabel(account: "Work").hasSuffix(StatusLinePreview.sample(account: "Work")))
    }

    /// The real keel-statusline.sh, run as Claude Code runs it, prints exactly the sample for the sample's values, so the
    /// picture in the setup cannot drift from the line people get.
    func testTheRealScriptPrintsTheSample() throws {
        let fm = FileManager.default
        try XCTSkipUnless(fm.isExecutableFile(atPath: "/usr/bin/plutil"), "/usr/bin/plutil is not on this machine")
        let base = NSTemporaryDirectory() + "keel-preview-" + UUID().uuidString
        try fm.createDirectory(atPath: base, withIntermediateDirectories: true)
        let home = GitFixture.realPath(base)
        defer { try? fm.removeItem(atPath: home) }
        // The sample's values: Opus 4.5, the worktree fix-login, 38% of the 5-hour limit (under 70%: no reset time),
        // 12% of the week, 41% of the context.
        let json = #"{"session_id":"preview","model":{"display_name":"Opus 4.5"},"worktree":{"name":"fix-login"},"context_window":{"used_percentage":41},"rate_limits":{"five_hour":{"used_percentage":38,"resets_at":1738426200},"seven_day":{"used_percentage":12,"resets_at":1738857600}}}"#
        XCTAssertEqual(try runPreviewScript(json, account: "Personal", home: home),
                       StatusLinePreview.sample(account: "Personal"))
        XCTAssertEqual(try runPreviewScript(json, account: nil, home: home), StatusLinePreview.sample(account: nil))
    }

    /// Runs KeelScripts.statusLine with /bin/sh in `home`, `json` on stdin, TZ fixed; returns what it printed.
    private func runPreviewScript(_ json: String, account: String?, home: String) throws -> String {
        let path = home + "/" + KeelScripts.statusLineName
        try KeelScripts.statusLine.write(toFile: path, atomically: true, encoding: .utf8)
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
        var text = String(decoding: data, as: UTF8.self)
        while text.hasSuffix("\n") { text.removeLast() }
        return text
    }
}
