// AccountShellHookTests.swift
// Tests for the shell hook: the pure text rules (detect, insert, remove, quote) and the installer that
// edits real files, run against a throw-away home folder in the temp directory. Nothing here touches
// your own shell files.
import XCTest
@testable import KeelCore

final class AccountShellHookTests: XCTestCase {
    private let fm = FileManager.default
    private var home = ""
    private var paths: Paths { Paths(home: home) }

    override func setUp() {
        super.setUp()
        home = NSTemporaryDirectory() + "keel-hook-" + UUID().uuidString
        try? fm.createDirectory(atPath: home, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? fm.removeItem(atPath: home)
        super.tearDown()
    }

    // MARK: - Helpers

    private func write(_ text: String, to path: String) {
        try? fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        fm.createFile(atPath: path, contents: Data(text.utf8))
    }

    private func read(_ path: String) -> String? {
        guard let data = fm.contents(atPath: path) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func occurrences(of needle: String, in text: String) -> Int {
        text.components(separatedBy: needle).count - 1
    }

    /// An installer that ignores the ZDOTDIR and /etc/zshenv of the machine the tests run on.
    private func makeInstaller() -> ShellHookInstaller {
        ShellHookInstaller(paths: paths, environment: [:], systemZshenv: "")
    }

    private func mode(of path: String) -> Int? {
        ((try? fm.attributesOfItem(atPath: path))?[.posixPermissions] as? NSNumber)?.intValue
    }

    // MARK: - Pure rules: insert, remove, detect

    func testInsertAddsOneBlockAndIsIdempotent() {
        let original = "export PATH=\"$HOME/bin:$PATH\"\nalias ll='ls -l'\n"
        let once = ShellHookRules.insert(into: original)
        XCTAssertEqual(ShellHookRules.state(of: once), .present)
        XCTAssertEqual(occurrences(of: ShellHookRules.beginMarker, in: once), 1)
        XCTAssertTrue(once.hasPrefix(original))
        XCTAssertTrue(once.contains(ShellHookRules.posixSourceLine))
        let twice = ShellHookRules.insert(into: once)
        XCTAssertEqual(twice, once)
    }

    func testRemoveGivesTheOriginalBackForManyShapesOfFile() {
        let samples = ["",
                       "\n",
                       "alias a=b\n",
                       "alias a=b",
                       "alias a=b\n\n\n",
                       "line one\r\nline two\r\n",
                       "# comment only",
                       "one\r\ntwo\nthree\r\n",
                       "echo a\u{000C}echo b\nexport C=3\n",
                       "echo a\u{2028}echo b",
                       "mixed\rold mac\nunix\r\n"]
        for original in samples {
            let inserted = ShellHookRules.insert(into: original)
            XCTAssertEqual(ShellHookRules.state(of: inserted), .present, "sample: \(original.debugDescription)")
            XCTAssertEqual(ShellHookRules.remove(from: inserted), original, "sample: \(original.debugDescription)")
        }
    }

    func testRemoveKeepsEverythingOutsideTheBlock() {
        let text = "before\n" + ShellHookRules.beginMarker + "\n" + ShellHookRules.posixSourceLine + "\n"
            + ShellHookRules.endMarker + "\nafter\n"
        XCTAssertEqual(ShellHookRules.remove(from: text), "before\nafter\n")
    }

    /// A line the user typed between Keel's markers is theirs: Disconnect takes out only the markers and Keel's
    /// source line, and the typed line stays where it was.
    func testRemoveKeepsALineTypedInsideTheBlock() {
        let text = "before\n" + ShellHookRules.beginMarker + "\nexport EDITOR=vim\n" + ShellHookRules.posixSourceLine
            + "\n\n" + ShellHookRules.endMarker + "\nafter\n"
        XCTAssertEqual(ShellHookRules.remove(from: text), "before\nexport EDITOR=vim\n\nafter\n")
        // A comment that names Keel's file is the user's too.
        let commented = ShellHookRules.beginMarker + "\n# Keel/active-account.sh is sourced below\n"
            + ShellHookRules.posixSourceLine + "\n" + ShellHookRules.endMarker + "\n"
        XCTAssertEqual(ShellHookRules.remove(from: commented), "# Keel/active-account.sh is sourced below\n")
    }

    /// The file did not end with a line break when Keel added its block; a line typed inside it stays, and the
    /// break Keel added before its block goes again with the block.
    func testRemoveKeepsATypedLineInABlockThatEndsTheFile() {
        let text = "alias a=b\n" + ShellHookRules.beginMarker + "\nexport X=1\n" + ShellHookRules.posixSourceLine + "\n"
            + ShellHookRules.endMarker
        XCTAssertEqual(ShellHookRules.remove(from: text), "alias a=b\nexport X=1")
    }

    func testRemoveWithNoBlockChangesNothing() {
        let text = "alias a=b\n"
        XCTAssertEqual(ShellHookRules.remove(from: text), text)
    }

    /// A CRLF file still gets an LF block: sh, zsh and bash read "fi\r" as a word that is not `fi`, which
    /// would be a syntax error in every new terminal and leave the account unswitched.
    func testTheBlockInACrlfFileUsesOnlyLineFeeds() {
        let original = "export A=1\r\nalias ll='ls -l'\r\n"
        let expected = original + ShellHookRules.beginMarker + "\n" + ShellHookRules.posixSourceLine + "\n"
            + ShellHookRules.endMarker + "\n"
        XCTAssertEqual(ShellHookRules.insert(into: original), expected)
        XCTAssertEqual(ShellHookRules.remove(from: expected), original)
    }

    func testRemoveKeepsEveryLineEndingOfAMixedFile() {
        let begin = ShellHookRules.beginMarker
        let end = ShellHookRules.endMarker
        // A mostly-LF file with one CRLF line and a block in the middle: nothing may turn into CRLF.
        let text = "one\r\ntwo\n" + begin + "\r\n" + ShellHookRules.posixSourceLine + "\n" + end + "\r\nthree\nfour"
        XCTAssertEqual(ShellHookRules.remove(from: text), "one\r\ntwo\nthree\nfour")
        let mostlyLF = "a\nb\r\nc\n"
        let inserted = ShellHookRules.insert(into: mostlyLF)
        XCTAssertEqual(ShellHookRules.remove(from: inserted), mostlyLF)
    }

    func testAFormFeedOrLineSeparatorInsideALineIsNotALineBreak() {
        let marker = ShellHookRules.beginMarker
        // Not a marker line for a shell: the marker follows other text on the same line.
        XCTAssertEqual(ShellHookRules.state(of: "x\u{000C}" + marker + "\n"), .absent)
        XCTAssertEqual(ShellHookRules.state(of: "x\u{2028}" + marker + "\n"), .absent)
        let original = "a\u{000C}b\u{2028}c\u{0085}d\n"
        let inserted = ShellHookRules.insert(into: original)
        XCTAssertEqual(ShellHookRules.state(of: inserted), .present)
        XCTAssertTrue(inserted.hasPrefix(original))
        XCTAssertEqual(ShellHookRules.remove(from: inserted), original)
    }

    func testABlockFromAnOlderTendIsStillFoundAndRemoved() {
        let oldLine = "[ -f \"$HOME/Library/Application Support/Keel/active-account.sh\" ] && . \"$HOME/Library/Application Support/Keel/active-account.sh\""
        let text = "export A=1\n" + ShellHookRules.beginMarker + "\n" + oldLine + "\n" + ShellHookRules.endMarker + "\n"
        XCTAssertEqual(ShellHookRules.state(of: text), .present)
        XCTAssertEqual(ShellHookRules.remove(from: text), "export A=1\n")
        // The old line inside the block is Keel's own line, not "added by hand".
        XCTAssertFalse(ShellHookRules.hasManualLine(text))
    }

    func testStateDetection() {
        XCTAssertEqual(ShellHookRules.state(of: ""), .absent)
        XCTAssertEqual(ShellHookRules.state(of: "echo hi\n"), .absent)
        let block = ShellHookRules.beginMarker + "\nx\n" + ShellHookRules.endMarker + "\n"
        XCTAssertEqual(ShellHookRules.state(of: block), .present)
        XCTAssertEqual(ShellHookRules.state(of: block + block), .present)
        XCTAssertEqual(ShellHookRules.state(of: ShellHookRules.beginMarker + "\nx\n"), .damaged)
        XCTAssertEqual(ShellHookRules.state(of: "x\n" + ShellHookRules.endMarker + "\n"), .damaged)
        XCTAssertEqual(ShellHookRules.state(of: ShellHookRules.beginMarker + "\n" + ShellHookRules.beginMarker + "\n"
                                            + ShellHookRules.endMarker + "\n"), .damaged)
        XCTAssertTrue(ShellHookRules.isConnected(block))
        XCTAssertFalse(ShellHookRules.isConnected("nothing"))
    }

    func testDamagedTextIsNeverChanged() {
        let damaged = "a\n" + ShellHookRules.beginMarker + "\nb\n"
        XCTAssertEqual(ShellHookRules.insert(into: damaged), damaged)
        XCTAssertEqual(ShellHookRules.remove(from: damaged), damaged)
    }

    func testTheExactLinesShownToTheUser() {
        XCTAssertEqual(ShellHookRules.displayLine(for: .zsh), ShellHookRules.posixSourceLine)
        XCTAssertEqual(ShellHookRules.displayLine(for: .bash), ShellHookRules.posixSourceLine)
        XCTAssertEqual(ShellHookRules.displayLine(for: .fish), ShellHookRules.fishSourceLine)
        XCTAssertEqual(ShellHookRules.posixSourceLine,
                       "if [ -f \"$HOME/Library/Application Support/Keel/active-account.sh\" ]; then . \"$HOME/Library/Application Support/Keel/active-account.sh\"; fi")
        // An `if`, not `&&`: a missing file must not leave exit status 1 in every new terminal.
        XCTAssertFalse(ShellHookRules.posixSourceLine.contains("&&"))
        XCTAssertTrue(ShellHookRules.fishFileContent().hasPrefix(ShellHookRules.fishFileMarker))
        XCTAssertTrue(ShellHookRules.fishFileContent().contains("active-account.fish"))
    }

    // MARK: - Quoting

    func testPosixQuoting() {
        XCTAssertEqual(ShellHookRules.quote("/Users/y/.claude-work"), "'/Users/y/.claude-work'")
        XCTAssertEqual(ShellHookRules.quote("/Users/my name/.claude"), "'/Users/my name/.claude'")
        XCTAssertEqual(ShellHookRules.quote("/Users/o'brien/.claude"), "'/Users/o'\\''brien/.claude'")
        XCTAssertEqual(ShellHookRules.quote("$HOME `x` \\"), "'$HOME `x` \\'")
        XCTAssertEqual(ShellHookRules.quote(""), "''")
    }

    func testFishQuoting() {
        XCTAssertEqual(ShellHookRules.fishQuote("/Users/my name/.claude"), "'/Users/my name/.claude'")
        XCTAssertEqual(ShellHookRules.fishQuote("/Users/o'brien"), "'/Users/o\\'brien'")
        XCTAssertEqual(ShellHookRules.fishQuote("a\\b"), "'a\\\\b'")
    }

    // MARK: - Which files

    func testTargetFilesPerShell() {
        XCTAssertEqual(ShellHookRules.targetFiles(for: .zsh, home: "/h", exists: { _ in false }), ["/h/.zshrc"])
        XCTAssertEqual(ShellHookRules.targetFiles(for: .bash, home: "/h", exists: { _ in false }), ["/h/.bash_profile"])
        // Login bash reads only the first of .bash_profile, .bash_login, .profile that exists.
        XCTAssertEqual(ShellHookRules.targetFiles(for: .bash, home: "/h", exists: { $0 == "/h/.bashrc" }),
                       ["/h/.bash_profile", "/h/.bashrc"])
        XCTAssertEqual(ShellHookRules.targetFiles(for: .bash, home: "/h", exists: { $0 == "/h/.profile" }),
                       ["/h/.profile"])
        XCTAssertEqual(ShellHookRules.targetFiles(for: .bash, home: "/h", exists: { $0 == "/h/.bash_login" }),
                       ["/h/.bash_login"])
        XCTAssertEqual(ShellHookRules.targetFiles(for: .bash, home: "/h",
                                                  exists: { $0 == "/h/.profile" || $0 == "/h/.bashrc" }),
                       ["/h/.profile", "/h/.bashrc"])
        XCTAssertEqual(ShellHookRules.targetFiles(for: .bash, home: "/h",
                                                  exists: { $0 == "/h/.bash_login" || $0 == "/h/.profile" }),
                       ["/h/.bash_login"])
        XCTAssertEqual(ShellHookRules.targetFiles(for: .bash, home: "/h", exists: { _ in true }),
                       ["/h/.bash_profile", "/h/.bashrc"])
        XCTAssertEqual(ShellHookRules.targetFiles(for: .fish, home: "/h", exists: { _ in false }),
                       ["/h/.config/fish/conf.d/keel-accounts.fish"])
        XCTAssertEqual(ShellHookRules.targetFiles(for: .other, home: "/h", exists: { _ in true }), [])
    }

    func testDisconnectLooksAtEveryFileABlockCouldBeIn() {
        let all = ShellHookRules.allFiles(home: "/h")
        for expected in ["/h/.zshrc", "/h/.bash_profile", "/h/.bash_login", "/h/.profile", "/h/.bashrc",
                         "/h/.config/fish/conf.d/keel-accounts.fish"] {
            XCTAssertTrue(all.contains(expected), expected)
        }
    }

    func testShellDetection() {
        XCTAssertEqual(ShellKind.detect(shellPath: "/bin/zsh"), .zsh)
        XCTAssertEqual(ShellKind.detect(shellPath: "/opt/homebrew/bin/bash"), .bash)
        XCTAssertEqual(ShellKind.detect(shellPath: "/bin/sh"), .other)
        XCTAssertEqual(ShellKind.detect(shellPath: "/usr/local/bin/fish"), .fish)
        XCTAssertEqual(ShellKind.detect(shellPath: "/opt/homebrew/bin/nu"), .other)
        XCTAssertEqual(ShellKind.detect(shellPath: nil), .zsh)
        XCTAssertEqual(ShellKind.detect(shellPath: ""), .zsh)
    }

    // MARK: - Installer: zsh

    func testConnectZshEditsTheFileAfterMakingABackup() throws {
        let rc = home + "/.zshrc"
        let original = "export A=1\n"
        write(original, to: rc)
        let installer = makeInstaller()
        XCTAssertEqual(installer.state(), .notConnected)

        let changed = try installer.connect(shell: .zsh)
        XCTAssertEqual(changed, [rc])
        XCTAssertEqual(read(rc + ".keel-backup"), original)
        XCTAssertEqual(read(rc), ShellHookRules.insert(into: original))
        XCTAssertEqual(installer.state(), .connected)
    }

    func testConnectTwiceChangesNothingTheSecondTime() throws {
        let rc = home + "/.zshrc"
        write("export A=1\n", to: rc)
        let installer = makeInstaller()
        _ = try installer.connect(shell: .zsh)
        let after = read(rc)
        let second = try installer.connect(shell: .zsh)
        XCTAssertEqual(second, [])
        XCTAssertEqual(read(rc), after)
        XCTAssertEqual(occurrences(of: ShellHookRules.beginMarker, in: after ?? ""), 1)
    }

    func testAnExistingBackupIsNeverReplaced() throws {
        let rc = home + "/.zshrc"
        write("current\n", to: rc)
        write("older backup\n", to: rc + ".keel-backup")
        _ = try makeInstaller().connect(shell: .zsh)
        XCTAssertEqual(read(rc + ".keel-backup"), "older backup\n")
    }

    func testDisconnectRemovesTheBlockAndKeepsTheBackup() throws {
        let rc = home + "/.zshrc"
        let original = "export A=1\nalias x=y\n"
        write(original, to: rc)
        let installer = makeInstaller()
        _ = try installer.connect(shell: .zsh)
        let changed = try installer.disconnect()
        XCTAssertEqual(changed, [rc])
        XCTAssertEqual(read(rc), original)
        XCTAssertEqual(read(rc + ".keel-backup"), original)
        XCTAssertEqual(installer.state(), .notConnected)
        XCTAssertEqual(try installer.disconnect(), [])
    }

    func testAFileTendCreatedIsRemovedAgainOnDisconnect() throws {
        let rc = home + "/.zshrc"
        let installer = makeInstaller()
        _ = try installer.connect(shell: .zsh)
        XCTAssertTrue(fm.fileExists(atPath: rc))
        XCTAssertFalse(fm.fileExists(atPath: rc + ".keel-backup"))
        XCTAssertEqual(mode(of: rc), 0o644)
        _ = try installer.disconnect()
        XCTAssertFalse(fm.fileExists(atPath: rc))
    }

    func testTheFileKeepsItsPermissions() throws {
        let rc = home + "/.zshrc"
        write("x\n", to: rc)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: rc)
        _ = try makeInstaller().connect(shell: .zsh)
        XCTAssertEqual(mode(of: rc), 0o600)
    }

    func testASymlinkedFileIsEditedThroughTheLinkAndItsBackupSitsNextToTheLink() throws {
        let target = home + "/dotfiles/zshrc"
        write("export A=1\n", to: target)
        let link = home + "/.zshrc"
        try fm.createSymbolicLink(atPath: link, withDestinationPath: target)
        let installer = makeInstaller()
        _ = try installer.connect(shell: .zsh)
        XCTAssertNotNil(try? fm.destinationOfSymbolicLink(atPath: link))
        XCTAssertEqual(ShellHookRules.state(of: read(target) ?? ""), .present)
        // The backup is ~/.zshrc.keel-backup (a real file with the real content), not a file inside
        // the dotfiles folder.
        XCTAssertEqual(read(link + ".keel-backup"), "export A=1\n")
        XCTAssertNil(try? fm.destinationOfSymbolicLink(atPath: link + ".keel-backup"))
        XCTAssertFalse(fm.fileExists(atPath: target + ".keel-backup"))
        XCTAssertEqual(try installer.disconnect(), [link])
        XCTAssertEqual(read(target), "export A=1\n")
        XCTAssertNotNil(try? fm.destinationOfSymbolicLink(atPath: link))
    }

    func testAFileWithOnlyBlankLinesAndNoBackupIsEditedNotDeleted() throws {
        // No backup does not prove Keel made the file. Only a file that is exactly what Keel writes
        // into a new file is removed again; this one is the user's (blank lines), so it stays.
        let rc = home + "/.zshrc"
        write("\n\n" + ShellHookRules.insert(into: ""), to: rc)
        let installer = makeInstaller()
        XCTAssertEqual(installer.state(), .connected)
        XCTAssertEqual(try installer.disconnect(), [rc])
        XCTAssertTrue(fm.fileExists(atPath: rc))
        XCTAssertEqual(read(rc), "\n\n")
    }

    func testAFileWithMixedLineEndingsComesBackUnchangedAfterDisconnect() throws {
        let rc = home + "/.zshrc"
        let original = "export A=1\r\nexport B=2\nexport C=3\n"
        write(original, to: rc)
        let installer = makeInstaller()
        _ = try installer.connect(shell: .zsh)
        _ = try installer.disconnect()
        XCTAssertEqual(read(rc), original)
    }

    func testADamagedFileIsLeftAlone() throws {
        let rc = home + "/.zshrc"
        let damaged = "a\n" + ShellHookRules.beginMarker + "\nb\n"
        write(damaged, to: rc)
        let installer = makeInstaller()
        XCTAssertEqual(installer.state(), .damaged(rc))
        XCTAssertThrowsError(try installer.connect(shell: .zsh)) { error in
            XCTAssertEqual(error as? AccountError, AccountError.damagedBlock(rc))
        }
        XCTAssertEqual(read(rc), damaged)
        XCTAssertFalse(fm.fileExists(atPath: rc + ".keel-backup"))
    }

    // MARK: - Installer: bash, fish, other

    func testBashEditsBothFilesThatExist() throws {
        write("a\n", to: home + "/.bash_profile")
        write("b\n", to: home + "/.bashrc")
        let changed = try makeInstaller().connect(shell: .bash)
        XCTAssertEqual(changed, [home + "/.bash_profile", home + "/.bashrc"])
        XCTAssertEqual(ShellHookRules.state(of: read(home + "/.bash_profile") ?? ""), .present)
        XCTAssertEqual(ShellHookRules.state(of: read(home + "/.bashrc") ?? ""), .present)
    }

    func testBashCreatesBashProfileWhenNeitherExists() throws {
        let changed = try makeInstaller().connect(shell: .bash)
        XCTAssertEqual(changed, [home + "/.bash_profile"])
        XCTAssertFalse(fm.fileExists(atPath: home + "/.bashrc"))
    }

    func testBashWithOnlyProfileEditsProfileAndCreatesNoBashProfile() throws {
        write("export PATH=/x\n", to: home + "/.profile")
        let installer = makeInstaller()
        let changed = try installer.connect(shell: .bash)
        XCTAssertEqual(changed, [home + "/.profile"])
        // A new ~/.bash_profile would hide ~/.profile from every login bash.
        XCTAssertFalse(fm.fileExists(atPath: home + "/.bash_profile"))
        XCTAssertEqual(read(home + "/.profile.keel-backup"), "export PATH=/x\n")
        XCTAssertEqual(ShellHookRules.state(of: read(home + "/.profile") ?? ""), .present)
        XCTAssertEqual(installer.state(), .connected)
        XCTAssertTrue(installer.follows(shell: .bash))
        XCTAssertEqual(try installer.disconnect(), [home + "/.profile"])
        XCTAssertEqual(read(home + "/.profile"), "export PATH=/x\n")
        XCTAssertFalse(installer.follows(shell: .bash))
    }

    func testBashWithOnlyBashLoginEditsBashLogin() throws {
        write("export PATH=/x\n", to: home + "/.bash_login")
        let changed = try makeInstaller().connect(shell: .bash)
        XCTAssertEqual(changed, [home + "/.bash_login"])
        XCTAssertFalse(fm.fileExists(atPath: home + "/.bash_profile"))
        XCTAssertFalse(fm.fileExists(atPath: home + "/.profile"))
    }

    func testBashWithBashProfileAndProfileEditsOnlyBashProfile() throws {
        write("a\n", to: home + "/.bash_profile")
        write("b\n", to: home + "/.profile")
        let changed = try makeInstaller().connect(shell: .bash)
        XCTAssertEqual(changed, [home + "/.bash_profile"])
        XCTAssertEqual(read(home + "/.profile"), "b\n")
    }

    func testBashWithOnlyBashrcGetsALoginFileToo() throws {
        write("b\n", to: home + "/.bashrc")
        let installer = makeInstaller()
        let changed = try installer.connect(shell: .bash)
        XCTAssertEqual(changed, [home + "/.bash_profile", home + "/.bashrc"])
        XCTAssertEqual(read(home + "/.bashrc.keel-backup"), "b\n")
        XCTAssertFalse(fm.fileExists(atPath: home + "/.bash_profile.keel-backup"))
        // Disconnect takes the file Keel made away again and edits the user's one.
        XCTAssertEqual(try installer.disconnect(), [home + "/.bash_profile", home + "/.bashrc"])
        XCTAssertFalse(fm.fileExists(atPath: home + "/.bash_profile"))
        XCTAssertEqual(read(home + "/.bashrc"), "b\n")
    }

    func testDisconnectFindsABlockInProfileAndBashLogin() throws {
        write("p\n" + ShellHookRules.insert(into: ""), to: home + "/.profile")
        write("l\n" + ShellHookRules.insert(into: ""), to: home + "/.bash_login")
        let installer = makeInstaller()
        XCTAssertEqual(installer.state(), .connected)
        XCTAssertEqual(try installer.disconnect(), [home + "/.bash_login", home + "/.profile"])
        XCTAssertEqual(read(home + "/.profile"), "p\n")
        XCTAssertEqual(read(home + "/.bash_login"), "l\n")
    }

    func testFishWritesItsOwnFileAndDisconnectDeletesIt() throws {
        let file = ShellHookRules.fishFile(home: home)
        let installer = makeInstaller()
        let changed = try installer.connect(shell: .fish)
        XCTAssertEqual(changed, [file])
        XCTAssertEqual(read(file), ShellHookRules.fishFileContent())
        XCTAssertEqual(installer.state(), .connected)
        XCTAssertEqual(try installer.disconnect(), [file])
        XCTAssertFalse(fm.fileExists(atPath: file))
        XCTAssertEqual(installer.state(), .notConnected)
    }

    func testFishNeverOverwritesOrDeletesAFileItDidNotMake() throws {
        let file = ShellHookRules.fishFile(home: home)
        write("# my own file\n", to: file)
        let installer = makeInstaller()
        XCTAssertThrowsError(try installer.connect(shell: .fish))
        XCTAssertEqual(read(file), "# my own file\n")
        XCTAssertEqual(try installer.disconnect(), [])
        XCTAssertEqual(read(file), "# my own file\n")
    }

    func testOtherShellsAreNotConnected() {
        XCTAssertThrowsError(try makeInstaller().connect(shell: .other)) { error in
            XCTAssertEqual(error as? AccountError, AccountError.shellUnsupported)
        }
    }

    // MARK: - Does a new terminal follow? (current shell, hand-added line)

    func testFollowsLooksOnlyAtTheCurrentShellsFiles() throws {
        let installer = makeInstaller()
        _ = try installer.connect(shell: .fish)
        XCTAssertEqual(installer.state(), .connected)
        XCTAssertTrue(installer.follows(shell: .fish))
        XCTAssertFalse(installer.follows(shell: .zsh))
        XCTAssertFalse(installer.follows(shell: .bash))
        XCTAssertFalse(installer.follows(shell: .other))
    }

    func testABlockInBashrcCountsBecauseItIsOneOfBashsTargetFiles() throws {
        // The login file exists and has no block: only .bashrc has one.
        write("a\n", to: home + "/.bash_profile")
        write("b\n" + ShellHookRules.insert(into: ""), to: home + "/.bashrc")
        let installer = makeInstaller()
        XCTAssertEqual(installer.state(), .connected)
        // .bashrc is one of bash's target files, so it counts; the card lists both files.
        XCTAssertTrue(installer.follows(shell: .bash))
        XCTAssertFalse(installer.follows(shell: .zsh))
    }

    func testALineAddedByHandCountsAsFollowing() {
        let rc = home + "/.zshrc"
        let installer = makeInstaller()
        write("export A=1\n" + ShellHookRules.posixSourceLine + "\n", to: rc)
        XCTAssertEqual(installer.state(), .notConnected)
        XCTAssertTrue(installer.follows(shell: .zsh))
        write("export A=1\n# " + ShellHookRules.posixSourceLine + "\n", to: rc)
        XCTAssertFalse(installer.follows(shell: .zsh))
        write("[ -f \"$HOME/Library/Application Support/Keel/active-account.sh\" ] && . \"$HOME/Library/Application Support/Keel/active-account.sh\"\n", to: rc)
        XCTAssertTrue(installer.follows(shell: .zsh))
    }

    func testAFishLineInConfigFishCountsAsFollowing() {
        let installer = makeInstaller()
        XCTAssertFalse(installer.follows(shell: .fish))
        write("set -x A 1\n" + ShellHookRules.fishSourceLine + "\n", to: home + "/.config/fish/config.fish")
        XCTAssertTrue(installer.follows(shell: .fish))
        XCTAssertEqual(installer.state(), .notConnected)
    }

    func testHasManualLine() {
        let block = ShellHookRules.insert(into: "")
        XCTAssertFalse(ShellHookRules.hasManualLine(block))
        XCTAssertFalse(ShellHookRules.hasManualLine(""))
        XCTAssertFalse(ShellHookRules.hasManualLine("# source Keel/active-account.sh\n"))
        XCTAssertTrue(ShellHookRules.hasManualLine("alias a=b\n" + ShellHookRules.posixSourceLine))
        XCTAssertTrue(ShellHookRules.hasManualLine("  " + ShellHookRules.fishSourceLine + "\n"))
        // A manual line next to Keel's own block still counts.
        XCTAssertTrue(ShellHookRules.hasManualLine(block + ShellHookRules.posixSourceLine + "\n"))
    }

    // MARK: - ZDOTDIR

    func testZshWithAZdotdirInZshenvIsNotEdited() throws {
        write("export ZDOTDIR=\"$HOME/.config/zsh\"\n", to: home + "/.zshenv")
        write("export A=1\n", to: home + "/.zshrc")
        let installer = makeInstaller()
        XCTAssertEqual(installer.zdotdirSource(), "~/.zshenv")
        XCTAssertThrowsError(try installer.connect(shell: .zsh)) { error in
            XCTAssertEqual(error as? AccountError, AccountError.customZdotdir("~/.zshenv"))
        }
        XCTAssertEqual(read(home + "/.zshrc"), "export A=1\n")
        XCTAssertFalse(fm.fileExists(atPath: home + "/.zshrc.keel-backup"))
        XCTAssertFalse(installer.follows(shell: .zsh))
        // bash is not affected by ZDOTDIR.
        XCTAssertNoThrow(try installer.connect(shell: .bash))
    }

    func testZdotdirFromTheEnvironmentOrZprofileCounts() throws {
        let fromEnv = ShellHookInstaller(paths: paths, environment: ["ZDOTDIR": home + "/zdot"], systemZshenv: "")
        XCTAssertEqual(fromEnv.zdotdirSource(), "the environment")
        XCTAssertThrowsError(try fromEnv.connect(shell: .zsh))
        XCTAssertFalse(fm.fileExists(atPath: home + "/.zshrc"))
        // The folder is known from the environment, so a block there is seen.
        write(ShellHookRules.insert(into: ""), to: home + "/zdot/.zshrc")
        XCTAssertTrue(fromEnv.follows(shell: .zsh))

        write("ZDOTDIR=~/zsh-files\n", to: home + "/.zprofile")
        XCTAssertEqual(makeInstaller().zdotdirSource(), "~/.zprofile")
    }

    func testAZdotdirInTheSystemZshenvCounts() {
        let system = home + "/etc-zshenv"
        write("export ZDOTDIR=/elsewhere\n", to: system)
        let installer = ShellHookInstaller(paths: paths, environment: [:], systemZshenv: system)
        XCTAssertNotNil(installer.zdotdirSource())
    }

    func testNoZdotdirMeansNothingChanges() throws {
        write("# export ZDOTDIR=/x\nexport A=1\n", to: home + "/.zshenv")
        let installer = makeInstaller()
        XCTAssertNil(installer.zdotdirSource())
        XCTAssertEqual(try installer.connect(shell: .zsh), [home + "/.zshrc"])
    }

    func testSetsZdotdir() {
        XCTAssertTrue(ShellHookRules.setsZdotdir("ZDOTDIR=$HOME/z\n"))
        // Pointing ZDOTDIR at home itself does not move .zshrc.
        XCTAssertFalse(ShellHookRules.setsZdotdir("export ZDOTDIR=$HOME\n"))
        XCTAssertFalse(ShellHookRules.setsZdotdir("export ZDOTDIR=\"$HOME\"\n"))
        XCTAssertTrue(ShellHookRules.setsZdotdir("export ZDOTDIR=$HOME/z\n"))
        XCTAssertTrue(ShellHookRules.setsZdotdir("  export ZDOTDIR=\"$HOME/z\"\n"))
        XCTAssertTrue(ShellHookRules.setsZdotdir("a=1; ZDOTDIR=/z"))
        XCTAssertFalse(ShellHookRules.setsZdotdir("# export ZDOTDIR=/z\n"))
        XCTAssertFalse(ShellHookRules.setsZdotdir("MY_ZDOTDIR=/z\n"))
        XCTAssertFalse(ShellHookRules.setsZdotdir("echo $ZDOTDIR\n"))
        XCTAssertFalse(ShellHookRules.setsZdotdir(""))
    }

    // MARK: - The user's own CLAUDE_CONFIG_DIR / CODEX_HOME

    func testUserExportNames() {
        XCTAssertEqual(ShellHookRules.userExportNames(in: "export CLAUDE_CONFIG_DIR=~/.claude-work\n"),
                       ["CLAUDE_CONFIG_DIR"])
        XCTAssertEqual(ShellHookRules.userExportNames(in: "CODEX_HOME=/x\nexport CLAUDE_CONFIG_DIR=/y\n"),
                       ["CLAUDE_CONFIG_DIR", "CODEX_HOME"])
        XCTAssertEqual(ShellHookRules.userExportNames(in: "set -gx CODEX_HOME /x\n"), ["CODEX_HOME"])
        XCTAssertEqual(ShellHookRules.userExportNames(in: "# export CODEX_HOME=/x\nCODEX_HOME_OTHER=1\n"), [])
        XCTAssertEqual(ShellHookRules.userExportNames(in: "echo $CODEX_HOME\n"), [])
        // Lines of Keel's own block do not count.
        let block = ShellHookRules.beginMarker + "\nexport CODEX_HOME=/x\n" + ShellHookRules.endMarker + "\n"
        XCTAssertEqual(ShellHookRules.userExportNames(in: block), [])
    }

    func testTheInstallerNamesTheFileThatSetsTheVariable() {
        write("export CLAUDE_CONFIG_DIR=/x\n", to: home + "/.zshrc")
        let installer = makeInstaller()
        XCTAssertEqual(installer.userExports(for: .zsh),
                       [ShellHookUserExport(path: "~/.zshrc", names: ["CLAUDE_CONFIG_DIR"])])
        XCTAssertEqual(installer.userExports(for: .other), [])
        XCTAssertEqual(installer.userExports(for: .fish), [])
        write("set -gx CODEX_HOME /x\n", to: home + "/.config/fish/config.fish")
        XCTAssertEqual(installer.userExports(for: .fish),
                       [ShellHookUserExport(path: "~/.config/fish/config.fish", names: ["CODEX_HOME"])])
    }

    func testBackupPathAndDisplayPath() {
        XCTAssertEqual(ShellHookInstaller.backupPath(forFile: "/h/.zshrc"), "/h/.zshrc.keel-backup")
        let installer = makeInstaller()
        XCTAssertEqual(installer.displayPath(home + "/.zshrc"), "~/.zshrc")
        XCTAssertEqual(installer.displayPath("/etc/zshenv"), "/etc/zshenv")
        XCTAssertFalse(installer.backupExists(forFile: home + "/.zshrc"))
    }

    func testTargetsMatchWhatConnectWouldTouch() {
        let installer = makeInstaller()
        XCTAssertEqual(installer.targets(for: .zsh), [home + "/.zshrc"])
        XCTAssertEqual(installer.targets(for: .other), [])
    }

    // MARK: - The Disconnect card lists what Disconnect will really do

    func testNothingConnectedMeansAnEmptyPlan() {
        write("export A=1\n", to: home + "/.zshrc")
        XCTAssertEqual(makeInstaller().disconnectPlan(), [])
    }

    func testThePlanNamesAFileThatOnlyLosesItsBlock() throws {
        let rc = home + "/.zshrc"
        write("export A=1\n", to: rc)
        let installer = makeInstaller()
        _ = try installer.connect(shell: .zsh)
        XCTAssertEqual(installer.disconnectPlan(), [ShellHookDisconnectStep(path: rc, deletes: false)])
    }

    func testThePlanSaysWhenAFileTendCreatedWillBeDeleted() throws {
        let rc = home + "/.zshrc"
        let installer = makeInstaller()
        _ = try installer.connect(shell: .zsh)
        XCTAssertEqual(installer.disconnectPlan(), [ShellHookDisconnectStep(path: rc, deletes: true)])
    }

    func testThePlanNamesTendsOwnFishFile() throws {
        let file = ShellHookRules.fishFile(home: home)
        let installer = makeInstaller()
        _ = try installer.connect(shell: .fish)
        XCTAssertEqual(installer.disconnectPlan(), [ShellHookDisconnectStep(path: file, deletes: true, isKeelFile: true)])
    }

    func testThePlanNeverListsAFishFileTendDidNotMake() {
        write("# my own file\n", to: ShellHookRules.fishFile(home: home))
        XCTAssertEqual(makeInstaller().disconnectPlan(), [])
    }

    func testThePlanMatchesWhatDisconnectDoes() throws {
        let rc = home + "/.zshrc"
        let profile = home + "/.profile"
        write("export A=1\n", to: rc)
        write("export B=2\n", to: profile)
        let installer = makeInstaller()
        _ = try installer.connect(shell: .zsh)
        _ = try installer.connect(shell: .bash)
        let planned = installer.disconnectPlan().map { $0.path }
        let changed = try installer.disconnect()
        XCTAssertEqual(Set(planned), Set(changed))
    }
}
