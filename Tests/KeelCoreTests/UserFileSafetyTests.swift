// UserFileSafetyTests.swift
// The data-safety rules for every file of yours Keel edits (acct-dataloss audit): Disconnect never removes your
// own status line, an edit never drops a change another program made in between, a read-only, locked, hard-linked,
// pipe, oversized or dangling-link file is refused and left exactly as it was, backups of linked files stay out of
// dotfiles folders, Codex hook groups keep their positions, an edited status line script is kept, lines typed inside
// the shell block stay, and the editor restart card names the sessions it ends. Pure rules first, then the files,
// in a throw-away folder (its real path, so /var and /private/var never differ).
import XCTest
import Darwin
@testable import KeelCore

final class UserFileSafetyRuleTests: XCTestCase {

    // MARK: - Write and read refusals

    func testAPlainWritableFileMayBeWritten() {
        XCTAssertNil(UserFileGuard.writeRefusal(UserFileFacts()))
    }

    func testEachUnsafeFileIsRefusedWithItsOwnReason() {
        XCTAssertEqual(UserFileGuard.writeRefusal(UserFileFacts(isLink: true, linkTargetExists: false, isPlainFile: false)),
                       UserFileGuard.danglingLinkReason)
        XCTAssertEqual(UserFileGuard.writeRefusal(UserFileFacts(isPlainFile: false)), "it is not a plain file")
        XCTAssertTrue(UserFileGuard.writeRefusal(UserFileFacts(isLocked: true))?.contains("locked") == true)
        XCTAssertTrue(UserFileGuard.writeRefusal(UserFileFacts(hardLinks: 2))?.contains("hard link") == true)
        XCTAssertTrue(UserFileGuard.writeRefusal(UserFileFacts(isWritable: false))?.contains("read-only") == true)
        // A link whose target is there is not refused by itself (Keel writes the real file behind it).
        XCTAssertNil(UserFileGuard.writeRefusal(UserFileFacts(isLink: true, linkTargetExists: true, isPlainFile: false)))
    }

    func testReadRefusals() {
        XCTAssertNil(UserFileGuard.readRefusal(isPlainFile: true, size: 10))
        XCTAssertNil(UserFileGuard.readRefusal(isPlainFile: true, size: UserFileGuard.maxBytes))
        XCTAssertNotNil(UserFileGuard.readRefusal(isPlainFile: true, size: UserFileGuard.maxBytes + 1))
        XCTAssertNotNil(UserFileGuard.readRefusal(isPlainFile: false, size: 0))
    }

    func testTheRefusalMessageSaysNothingChanged() {
        let text = UserFileError.refused(path: "/x/settings.json", reason: "it is read-only").errorDescription ?? ""
        XCTAssertTrue(text.contains("/x/settings.json"))
        XCTAssertTrue(text.contains("Nothing was changed"))
    }

    // MARK: - The user's own status line

    func testForeignStatusLineIsTheWholeObjectAndNeverKeels() {
        let line: [String: Any] = ["type": "command", "command": "~/mine.sh", "padding": 2]
        let mine: [String: Any] = ["statusLine": line]
        XCTAssertEqual((ClaudeSettingsEditor.foreignStatusLine(in: mine) ?? [:]) as NSDictionary, line as NSDictionary)
        // A status line of another type, without a command, is the user's too.
        let other: [String: Any] = ["statusLine": ["type": "static", "text": "hi"]]
        XCTAssertNotNil(ClaudeSettingsEditor.foreignStatusLine(in: other))
        let keel: [String: Any] = ["statusLine": ["type": "command", "command": "\"/k/bin/keel-statusline.sh\""]]
        XCTAssertNil(ClaudeSettingsEditor.foreignStatusLine(in: keel))
        XCTAssertNil(ClaudeSettingsEditor.foreignStatusLine(in: ["statusLine": [String: Any]()]))
        XCTAssertNil(ClaudeSettingsEditor.foreignStatusLine(in: [:]))
    }

    func testRestoredStatusLineTakesTypeAndCommandFromTheSavedObjectAndKeepsTodaysOtherKeys() {
        let current: [String: Any] = ["type": "command", "command": "\"/k/bin/keel-statusline.sh\"", "padding": 4]
        let saved: [String: Any] = ["type": "static", "text": "hi", "padding": 0]
        let restored = ClaudeSettingsEditor.restoredStatusLine(current: current, saved: saved)
        XCTAssertEqual(restored as NSDictionary, ["type": "static", "text": "hi", "padding": 4] as NSDictionary)
    }

    func testDisconnectPutsTheWholeObjectBackAndRemovesKeelsOnlyWhenThereIsNone() {
        let connected: [String: Any] = ["statusLine": ["type": "command", "command": "\"/k/bin/keel-statusline.sh\"",
                                                       "text": "hi"]]
        let back = ClaudeSettingsEditor.disconnect(settings: connected,
                                                   originalStatusLineObject: ["type": "static", "text": "hi"])
        XCTAssertEqual(back["statusLine"] as? NSDictionary, ["type": "static", "text": "hi"] as NSDictionary)
        XCTAssertNil(ClaudeSettingsEditor.disconnect(settings: connected, originalStatusLineObject: nil)["statusLine"])
        // The older form (the command only) gives the same as before.
        let old = ClaudeSettingsEditor.disconnect(settings: connected, originalStatusLine: "~/mine.sh")
        XCTAssertEqual((old["statusLine"] as? [String: Any])?["command"] as? String, "~/mine.sh")
        XCTAssertEqual((old["statusLine"] as? [String: Any])?["type"] as? String, "command")
    }

    // MARK: - The status line wrapper

    func testTheCurrentWrapperIsAKnownVersion() {
        XCTAssertTrue(KeelScripts.isKnownStatusLine(Data(KeelScripts.statusLine.utf8)),
                      "add the SHA-256 of the new statusLine body to KeelScripts.knownStatusLineSHA256")
        XCTAssertFalse(KeelScripts.isKnownStatusLine(Data((KeelScripts.statusLine + "\necho mine").utf8)))
    }

    func testTheWrapperAlsoLooksUpTheRealPathOfTheFolder() {
        let script = KeelScripts.statusLine
        XCTAssertTrue(script.contains("pwd -P"))
        XCTAssertTrue(script.contains("CDPATH= cd -P -- \"$cfg\""))
        // The real-path key is tried only when the first one has nothing.
        XCTAssertTrue(script.contains("if [ ! -s \"$orig\" ]; then"))
    }

    // MARK: - Codex hook positions

    private func group(_ command: String) -> [String: Any] {
        ["hooks": [["type": "command", "command": command]]]
    }
    private let guardOld = "\"/old/bin/keel-guard.sh\" codex PreToolUse"
    private let guardNew = "\"/new/bin/keel-guard.sh\" codex PreToolUse"

    private func pre(_ doc: [String: Any]) -> [[String: Any]] {
        ((doc["hooks"] as? [String: Any])?["PreToolUse"] as? [[String: Any]]) ?? []
    }

    private func command(of group: [String: Any]) -> String? {
        ((group["hooks"] as? [[String: Any]])?.first)?["command"] as? String
    }

    func testRemovingKeelsGroupLeavesAPlaceholderSoTheUsersGroupKeepsItsIndex() {
        let before: [String: Any] = ["hooks": ["PreToolUse": [group(guardOld), group("audit.sh")]]]
        let after = CodexHooksEditor.keepingPositions(before: before, after: CodexHooksEditor.removeGuard(doc: before))
        let groups = pre(after)
        XCTAssertEqual(groups.count, 2)
        XCTAssertTrue(groups.first.map { CodexHooksEditor.isPlaceholder($0) } ?? false, "index 0 is {\"hooks\": []}")
        XCTAssertEqual(groups.last.flatMap { command(of: $0) }, "audit.sh", "the user's group is still at index 1")
    }

    func testKeelsGroupAtTheEndIsRemovedOutright() {
        let before: [String: Any] = ["hooks": ["PreToolUse": [group("audit.sh"), group(guardOld)]]]
        let after = CodexHooksEditor.keepingPositions(before: before, after: CodexHooksEditor.removeGuard(doc: before))
        XCTAssertEqual(pre(after).count, 1)
        XCTAssertEqual(pre(after).first.flatMap { command(of: $0) }, "audit.sh")
    }

    func testAnEventOfOnlyKeelsGroupsStillGoes() {
        let before: [String: Any] = ["hooks": ["PreToolUse": [group(guardOld)]]]
        let after = CodexHooksEditor.keepingPositions(before: before, after: CodexHooksEditor.removeGuard(doc: before))
        XCTAssertTrue(after.isEmpty)
    }

    func testAReAddFillsThePlaceholder() {
        let before: [String: Any] = ["hooks": ["PreToolUse": [CodexHooksEditor.placeholder, group("audit.sh")]]]
        let appended: [String: Any] = ["hooks": ["PreToolUse": [group("audit.sh"), group(guardNew)]]]
        let after = CodexHooksEditor.keepingPositions(before: before, after: appended)
        XCTAssertEqual(pre(after).map { command(of: $0) }, [guardNew, "audit.sh"])
    }

    func testAMovedScriptIsRewrittenInItsOldPlace() {
        let before: [String: Any] = ["hooks": ["PreToolUse": [group(guardOld), group("audit.sh")]]]
        let after = CodexHooksEditor.keepingPositions(
            before: before, after: CodexHooksEditor.addGuard(doc: before, binDir: "/new/bin"))
        let commands = pre(after).map { command(of: $0) ?? "" }
        XCTAssertEqual(commands.count, 2)
        XCTAssertTrue(commands.first?.contains("/new/bin/keel-guard.sh") == true)
        XCTAssertEqual(commands.last, "audit.sh")
    }

    func testAnUnchangedKeelGroupKeepsItsOwnPlace() {
        let ask = "\"/k/bin/keel-ask.sh\" codex PermissionRequest"
        let before: [String: Any] = ["hooks": ["PreToolUse": [group(ask), group(guardOld), group("audit.sh")]]]
        // An editor that took the guard out and put both Keel groups at the end.
        let shuffled: [String: Any] = ["hooks": ["PreToolUse": [group("audit.sh"), group(guardNew), group(ask)]]]
        let after = CodexHooksEditor.keepingPositions(before: before, after: shuffled)
        XCTAssertEqual(pre(after).map { command(of: $0) }, [ask, guardNew, "audit.sh"])
    }

    func testClaudeSettingsKeepTheirOldBehaviour() {
        let before: [String: Any] = ["hooks": ["PreToolUse": [group("\"/k/bin/keel-guard.sh\" claude PreToolUse"),
                                                              group("audit.sh")]]]
        let removed = ClaudeSettingsEditor.removeGuard(settings: before)
        XCTAssertEqual(pre(removed).count, 1, "settings.json does not key by position: the group simply goes")
    }

    // MARK: - Shell block

    func testAnOldBlockKeepsALineTypedInsideIt() {
        let text = ShellHookRules.legacyBeginMarker + "\nexport EDITOR=vim\n" + ShellHookRules.legacyPosixSourceLine + "\n"
            + ShellHookRules.legacyEndMarker + "\n"
        let upgraded = ShellHookRules.upgradeLegacy(in: text)
        XCTAssertTrue(upgraded.contains("export EDITOR=vim\n"))
        XCTAssertTrue(upgraded.contains(ShellHookRules.posixSourceLine))
        XCTAssertFalse(upgraded.contains("Tend/active-account.sh"))
        XCTAssertEqual(ShellHookRules.remove(from: upgraded), "export EDITOR=vim\n")
        XCTAssertEqual(ShellHookRules.remove(from: text), "export EDITOR=vim\n")
    }

    // MARK: - Editor restart card

    func testTheRestartCardNamesTheSessionsItEnds() {
        XCTAssertEqual(AccountText.restartEditorMessage(name: "Cursor", account: "Work"),
                       "Cursor will quit and reopen, so it starts with Work.")
        XCTAssertEqual(AccountText.restartEditorMessage(name: "Cursor", account: "Work", sessions: ["Claude Code in keel"]),
                       "Cursor will quit and reopen, so it starts with Work. This ends the agent session running in it: Claude Code in keel.")
        let four = ["A", "B", "C", "D"]
        XCTAssertEqual(AccountText.restartEditorMessage(name: "Cursor", account: "Work", sessions: four),
                       "Cursor will quit and reopen, so it starts with Work. This ends the 4 agent sessions running in it: A, B, C and 1 more.")
    }

    func testASessionIsNamedByAgentAndFolder() {
        XCTAssertEqual(AccountText.editorSessionName(agent: "Claude Code", folder: "/Users/me/code/keel"), "Claude Code in keel")
        XCTAssertEqual(AccountText.editorSessionName(agent: "Codex", folder: nil), "Codex")
        XCTAssertEqual(AccountText.editorSessionName(agent: "Codex", folder: ""), "Codex")
    }

    func testWhichSessionsRunInsideAnEditor() {
        let code = EditorApp(bundleId: "com.microsoft.VSCode", name: "VS Code")
        let insiders = EditorApp(bundleId: "com.microsoft.VSCodeInsiders", name: "VS Code Insiders")
        let cursor = EditorApp(bundleId: "com.todesktop.230313mzl4w4u92", name: "Cursor")
        XCTAssertTrue(AccountText.runsInside(editor: code, host: "VS Code"))
        XCTAssertTrue(AccountText.runsInside(editor: insiders, host: "VS Code"))
        XCTAssertTrue(AccountText.runsInside(editor: cursor, host: "Cursor"))
        XCTAssertFalse(AccountText.runsInside(editor: cursor, host: "Terminal"))
        XCTAssertFalse(AccountText.runsInside(editor: cursor, host: nil))
    }
}

final class UserFileSafetyFileTests: XCTestCase {
    private let fm = FileManager.default
    private var root = ""
    private var home = ""
    private var paths: Paths { Paths(home: home) }

    override func setUp() {
        super.setUp()
        let base = NSTemporaryDirectory() + "keel-safety-" + UUID().uuidString
        try? fm.createDirectory(atPath: base, withIntermediateDirectories: true)
        root = GitFixture.realPath(base)
        home = root + "/home"
        try? fm.createDirectory(atPath: home, withIntermediateDirectories: true)
    }

    override func tearDown() {
        // A test that locked a file unlocks it, but never leave a locked file behind that blocks the clean-up.
        if let names = fm.enumerator(atPath: root) {
            for case let name as String in names {
                try? fm.setAttributes([.immutable: false], ofItemAtPath: root + "/" + name)
            }
        }
        try? fm.removeItem(atPath: root)
        super.tearDown()
    }

    private func write(_ text: String, to path: String) {
        try? fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        fm.createFile(atPath: path, contents: Data(text.utf8))
    }

    private func json(_ path: String) -> NSDictionary? {
        guard let data = fm.contents(atPath: path),
              let object = try? JSONSerialization.jsonObject(with: data) else { return nil }
        return object as? NSDictionary
    }

    private func statusLine(_ path: String) -> NSDictionary? {
        json(path)?["statusLine"] as? NSDictionary
    }

    private let mine = #"{"model":"opus","statusLine":{"type":"command","command":"~/mine.sh","padding":2}}"#
    private let mineLine: NSDictionary = ["type": "command", "command": "~/mine.sh", "padding": 2]

    // MARK: - Item 1: Disconnect never removes your own status line

    func testTwoProfilesThatAreOneFolderGiveTheStatusLineBack() throws {
        let a = home + "/.claude"
        let b = home + "/.claude-work"
        write(mine, to: a + "/settings.json")
        try fm.createSymbolicLink(atPath: b, withDestinationPath: a)
        let integration = ClaudeIntegration(paths: paths)

        try integration.connect(profileDir: a)
        XCTAssertTrue(integration.isConnected(profileDir: b), "B is the same file, so it shows Connected")
        try integration.disconnect(profileDir: b)
        XCTAssertEqual(statusLine(a + "/settings.json"), mineLine, "B finds A's copy under the real path")
        try integration.disconnect(profileDir: a)
        XCTAssertEqual(statusLine(a + "/settings.json"), mineLine)
    }

    func testDisconnectReadsTheStatusLineFromTheBackupWhenKeelsCopyIsGone() throws {
        let dir = home + "/.claude"
        write(mine, to: dir + "/settings.json")
        let integration = ClaudeIntegration(paths: paths)
        try integration.connect(profileDir: dir)
        // Keel's folder cleaned by another app: the saved copies are gone, the backup next to the file is not.
        try fm.removeItem(atPath: paths.origStatusLineDir)

        try integration.disconnect(profileDir: dir)

        XCTAssertEqual(statusLine(dir + "/settings.json"), mineLine)
    }

    func testAStatusLineOfAnotherTypeComesBackWhole() throws {
        let dir = home + "/.claude"
        write(#"{"statusLine":{"type":"static","text":"hello"}}"#, to: dir + "/settings.json")
        let integration = ClaudeIntegration(paths: paths)
        try integration.connect(profileDir: dir)
        XCTAssertTrue(integration.isConnected(profileDir: dir))

        try integration.disconnect(profileDir: dir)

        XCTAssertEqual(statusLine(dir + "/settings.json"), ["type": "static", "text": "hello"] as NSDictionary)
    }

    func testTheSavedCopyIsKeptWhenTheRestoreFails() throws {
        let dir = home + "/.claude"
        let file = dir + "/settings.json"
        write(mine, to: file)
        let integration = ClaudeIntegration(paths: paths)
        try integration.connect(profileDir: dir)
        let keys = integration.savedStatusLineKeys(profileDir: dir)
        let saved = paths.origStatusLineDir + "/" + (keys.first ?? "")
        XCTAssertEqual(try String(contentsOfFile: saved, encoding: .utf8), "~/mine.sh")
        try fm.setAttributes([.posixPermissions: 0o444], ofItemAtPath: file)

        XCTAssertThrowsError(try integration.disconnect(profileDir: dir))

        XCTAssertTrue(fm.fileExists(atPath: saved), "nothing was restored, so the copy stays")
        XCTAssertTrue(fm.fileExists(atPath: saved + ClaudeIntegration.savedObjectSuffix))
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file)
        try integration.disconnect(profileDir: dir)
        XCTAssertEqual(statusLine(file), mineLine)
        XCTAssertFalse(fm.fileExists(atPath: saved), "forgotten once the line is back")
    }

    func testTheSavedCopyIsKeptUnderTheRealPathToo() throws {
        let real = home + "/real-claude"
        let link = home + "/.claude-link"
        write(mine, to: real + "/settings.json")
        try fm.createSymbolicLink(atPath: link, withDestinationPath: real)
        let integration = ClaudeIntegration(paths: paths)
        try integration.connect(profileDir: link)
        let keys = integration.savedStatusLineKeys(profileDir: link)
        XCTAssertEqual(keys, [Paths.origKey(forProfileDir: link), Paths.origKey(forProfileDir: real)])
        for key in keys {
            XCTAssertEqual(try String(contentsOfFile: paths.origStatusLineDir + "/" + key, encoding: .utf8), "~/mine.sh")
        }
        XCTAssertEqual(integration.savedStatusLineCommand(profileDir: link), "~/mine.sh")
    }

    // MARK: - Item 3: a change made in between is never lost

    func testAnEditIsRedoneWhenTheFileChangedBetweenTheReadAndTheWrite() throws {
        let file = root + "/f.txt"
        write("one", to: file)
        var tries = 0
        try UserFileEdit.run(lockPath: FileLock.path(supportDir: paths.supportDir)) {
            tries += 1
            let (data, stamp) = try UserFileGuard.readData(file)
            if tries == 1 { write("one plus theirs", to: file) }   // another program writes in between
            try UserFileGuard.checkUnchanged(file, since: stamp)
            let text = String(decoding: data ?? Data(), as: UTF8.self)
            try Data((text + " plus Keel's").utf8).write(to: URL(fileURLWithPath: file))
        }
        XCTAssertEqual(tries, 2)
        XCTAssertEqual(try String(contentsOfFile: file, encoding: .utf8), "one plus theirs plus Keel's")
    }

    func testAFileThatKeepsChangingIsLeftAloneWithAPlainError() {
        let file = root + "/f.txt"
        write("0", to: file)
        var tries = 0
        XCTAssertThrowsError(try UserFileEdit.run(lockPath: FileLock.path(supportDir: paths.supportDir)) {
            tries += 1
            let (_, stamp) = try UserFileGuard.readData(file)
            write("\(tries)", to: file)
            try UserFileGuard.checkUnchanged(file, since: stamp)
        }) { error in
            XCTAssertEqual(error as? UserFileError, UserFileError.changedWhileEditing(path: file))
        }
        XCTAssertEqual(tries, UserFileGuard.maxEditTries)
    }

    func testTheStampSeesAChangeOfContentOfTheSameSize() throws {
        let file = root + "/f.txt"
        write("aaaa", to: file)
        let (_, stamp) = try UserFileGuard.readData(file)
        XCTAssertNoThrow(try UserFileGuard.checkUnchanged(file, since: stamp))
        write("bbbb", to: file)
        XCTAssertThrowsError(try UserFileGuard.checkUnchanged(file, since: stamp))
        XCTAssertThrowsError(try UserFileGuard.checkUnchanged(root + "/new.txt", since: stamp), "a file that went")
        XCTAssertNoThrow(try UserFileGuard.checkUnchanged(root + "/never.txt", since: nil), "still no file")
    }

    func testTheLockWaitsBrieflyForAnotherHolderThenSaysSo() throws {
        let lockPath = FileLock.path(supportDir: paths.supportDir)
        try fm.createDirectory(atPath: paths.supportDir, withIntermediateDirectories: true)
        // Another copy of Keel: its own descriptor on the same lock file.
        let other = Darwin.open(lockPath, O_RDWR | O_CREAT, mode_t(0o600))
        XCTAssertGreaterThanOrEqual(other, 0)
        defer { Darwin.close(other) }
        XCTAssertEqual(flock(other, LOCK_EX | LOCK_NB), 0)
        var ran = false
        XCTAssertThrowsError(try FileLock.withLock(at: lockPath, timeout: 0.2) { ran = true }) { error in
            XCTAssertEqual(error as? FileLockError, FileLockError.busy)
        }
        XCTAssertFalse(ran)
        flock(other, LOCK_UN)
        XCTAssertNoThrow(try FileLock.withLock(at: lockPath, timeout: 0.2) { ran = true })
        XCTAssertTrue(ran)
    }

    func testANestedEditDoesNotWaitOnItself() throws {
        let lockPath = FileLock.path(supportDir: paths.supportDir)
        var inner = false
        try FileLock.withLock(at: lockPath, timeout: 0.2) {
            try FileLock.withLock(at: lockPath, timeout: 0.2) { inner = true }
        }
        XCTAssertTrue(inner)
    }

    // MARK: - Items 8, 10 and 14: refused, never replaced

    func testAReadOnlyFileIsRefusedAndLeftAsItWas() throws {
        let dir = home + "/.claude"
        let file = dir + "/settings.json"
        write(mine, to: file)
        try fm.setAttributes([.posixPermissions: 0o444], ofItemAtPath: file)
        XCTAssertThrowsError(try ClaudeIntegration(paths: paths).connect(profileDir: dir)) { error in
            guard case UserFileError.refused(_, let reason)? = error as? UserFileError else {
                return XCTFail("expected a refusal, got \(error)")
            }
            XCTAssertTrue(reason.contains("read-only"))
        }
        XCTAssertEqual(try String(contentsOfFile: file, encoding: .utf8), mine)
        XCTAssertFalse(fm.fileExists(atPath: file + ".keel-backup"), "refused before the backup")
    }

    func testAHardLinkedFileIsRefused() throws {
        let dir = home + "/.claude"
        let file = dir + "/settings.json"
        write(mine, to: file)
        try fm.linkItem(atPath: file, toPath: root + "/other-name.json")
        XCTAssertThrowsError(try ClaudeIntegration(paths: paths).connect(profileDir: dir))
        XCTAssertEqual(try String(contentsOfFile: file, encoding: .utf8), mine)
        XCTAssertEqual(try String(contentsOfFile: root + "/other-name.json", encoding: .utf8), mine)
    }

    func testALockedFileIsRefused() throws {
        let dir = home + "/.codex"
        let file = dir + "/hooks.json"
        write("{}", to: file)
        try fm.setAttributes([.immutable: true], ofItemAtPath: file)
        defer { try? fm.setAttributes([.immutable: false], ofItemAtPath: file) }
        XCTAssertThrowsError(try CodexHooksFile(paths: paths).addGuard(codexHome: dir)) { error in
            XCTAssertNotNil(error as? UserFileError)
        }
        XCTAssertEqual(try String(contentsOfFile: file, encoding: .utf8), "{}")
    }

    func testALinkToAFileThatIsGoneIsRefusedAndStaysALink() throws {
        let dir = home + "/.claude"
        try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let link = dir + "/settings.json"
        try fm.createSymbolicLink(atPath: link, withDestinationPath: root + "/dotfiles/moved-away.json")
        let integration = ClaudeIntegration(paths: paths)
        XCTAssertThrowsError(try integration.connect(profileDir: dir))
        XCTAssertThrowsError(try integration.addGuard(profileDir: dir))
        XCTAssertNotNil(try? fm.destinationOfSymbolicLink(atPath: link), "still a link")
        XCTAssertFalse(fm.fileExists(atPath: root + "/dotfiles/moved-away.json"))
    }

    func testAPipeIsRefusedWithoutWaiting() throws {
        let dir = home + "/.claude"
        try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try XCTSkipIf(mkfifo(dir + "/settings.json", 0o600) != 0, "could not make a named pipe here")
        if case .refused = UserFileGuard.read(dir + "/settings.json") {} else { XCTFail("a pipe is never read") }
        XCTAssertThrowsError(try ClaudeIntegration(paths: paths).connect(profileDir: dir))
    }

    func testAHugeFileIsRefused() throws {
        let file = root + "/big.json"
        fm.createFile(atPath: file, contents: Data(count: UserFileGuard.maxBytes + 1))
        if case .refused(let reason) = UserFileGuard.read(file) {
            XCTAssertTrue(reason.contains("larger"))
        } else {
            XCTFail("a file over the limit is never read")
        }
    }

    // MARK: - Item 9: backups of linked files stay out of the dotfiles folder

    func testALinkedFoldersBackupGoesToKeelsFolder() throws {
        let real = root + "/dotfiles/claude"
        let dir = home + "/.claude"
        write(mine, to: real + "/settings.json")
        try fm.createSymbolicLink(atPath: dir, withDestinationPath: real)
        let integration = ClaudeIntegration(paths: paths)
        try integration.connect(profileDir: dir)
        XCTAssertFalse(fm.fileExists(atPath: real + "/settings.json.keel-backup"))
        let backup = integration.linkBackupPath(for: integration.settingsURL(profileDir: dir))
        XCTAssertEqual(try String(contentsOfFile: backup, encoding: .utf8), mine)
    }

    // MARK: - Item 7: an edited status line script is kept

    func testAnEditedWrapperIsKeptBesideItOnce() throws {
        try paths.ensureSupportDirs()
        let wrapper = paths.binDir + "/" + KeelScripts.statusLineName
        write("#!/bin/sh\necho my own line\n", to: wrapper)
        write("#!/bin/sh\n", to: paths.binDir + "/" + KeelScripts.hookName)
        let integration = ClaudeIntegration(paths: paths)

        let kept = try XCTUnwrap(integration.refreshScriptsIfInstalled())

        XCTAssertTrue((kept as NSString).lastPathComponent.hasPrefix(KeelScripts.statusLineName + ".user-edited-"))
        XCTAssertEqual(try String(contentsOfFile: kept, encoding: .utf8), "#!/bin/sh\necho my own line\n")
        XCTAssertEqual(try String(contentsOfFile: wrapper, encoding: .utf8), KeelScripts.statusLine)
        XCTAssertNil(integration.refreshScriptsIfInstalled(), "Keel's own script now: no second copy")
        XCTAssertTrue(ClaudeIntegration.editedStatusLineNotice(copyPath: kept).contains((kept as NSString).lastPathComponent))
    }

    // MARK: - Codex: positions and who made the file

    func testCodexRemoveKeepsTheUsersLaterGroupAtItsIndex() throws {
        let dir = home + "/.codex"
        let file = dir + "/hooks.json"
        write(#"{"hooks":{"PreToolUse":[{"hooks":[{"type":"command","command":"first.sh"}]}]}}"#, to: file)
        let service = CodexHooksFile(paths: paths)
        try service.addGuard(codexHome: dir)
        // The user adds a hook after Keel's (Codex trusts it as PreToolUse:2:0).
        var doc = try XCTUnwrap(json(file) as? [String: Any])
        var hooks = try XCTUnwrap(doc["hooks"] as? [String: Any])
        var groups = try XCTUnwrap(hooks["PreToolUse"] as? [[String: Any]])
        groups.append(["hooks": [["type": "command", "command": "later.sh"]]])
        hooks["PreToolUse"] = groups
        doc["hooks"] = hooks
        try JSONSerialization.data(withJSONObject: doc).write(to: URL(fileURLWithPath: file))

        try service.removeGuard(codexHome: dir)

        let after = try XCTUnwrap(((json(file)?["hooks"] as? NSDictionary)?["PreToolUse"]) as? [[String: Any]])
        XCTAssertEqual(after.count, 3)
        XCTAssertEqual(((after.last?["hooks"] as? [[String: Any]])?.first)?["command"] as? String, "later.sh",
                       "still at index 2")
        XCTAssertTrue(after.count > 1 && CodexHooksEditor.isPlaceholder(after[1]), "Keel's old place is kept")
    }

    func testAFileThatWasThereIsNeverDeletedEvenWithoutItsBackup() throws {
        let dir = home + "/.codex"
        let file = dir + "/hooks.json"
        write("{}", to: file)
        let service = CodexHooksFile(paths: paths)
        try service.addGuard(codexHome: dir)
        try fm.removeItem(atPath: file + ".keel-backup")   // the user tidied up the backup
        XCTAssertFalse(service.madeByKeel(URL(fileURLWithPath: file).resolvingSymlinksInPath()))

        try service.removeGuard(codexHome: dir)

        XCTAssertTrue(fm.fileExists(atPath: file), "Keel's record says the file was the user's")
    }

    func testAFileKeelMadeIsDeletedWhenEmptyAndForgotten() throws {
        let dir = home + "/.codex"
        try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let service = CodexHooksFile(paths: paths)
        try service.addGuard(codexHome: dir)
        let url = URL(fileURLWithPath: dir + "/hooks.json").resolvingSymlinksInPath()
        XCTAssertTrue(service.madeByKeel(url))
        try service.removeGuard(codexHome: dir)
        XCTAssertFalse(fm.fileExists(atPath: dir + "/hooks.json"))
    }

    // MARK: - Shell files

    func testDisconnectKeepsALineTypedInsideTheBlock() throws {
        let rc = home + "/.zshrc"
        write("alias a=b\n", to: rc)
        let installer = ShellHookInstaller(paths: paths, environment: [:], systemZshenv: "")
        _ = try installer.connect(shell: .zsh)
        let connected = try String(contentsOfFile: rc, encoding: .utf8)
        write(connected.replacingOccurrences(of: ShellHookRules.beginMarker + "\n",
                                             with: ShellHookRules.beginMarker + "\nexport MINE=1\n"), to: rc)
        _ = try installer.disconnect()
        XCTAssertEqual(try String(contentsOfFile: rc, encoding: .utf8), "alias a=b\nexport MINE=1\n")
    }

    func testAReadOnlyShellFileIsRefused() throws {
        let rc = home + "/.zshrc"
        write("alias a=b\n", to: rc)
        try fm.setAttributes([.posixPermissions: 0o444], ofItemAtPath: rc)
        let installer = ShellHookInstaller(paths: paths, environment: [:], systemZshenv: "")
        XCTAssertThrowsError(try installer.connect(shell: .zsh))
        XCTAssertEqual(try String(contentsOfFile: rc, encoding: .utf8), "alias a=b\n")
        XCTAssertFalse(fm.fileExists(atPath: rc + ".keel-backup"))
    }
}
