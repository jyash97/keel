// LibraryHashTests.swift
// Unit tests for the file walker and the hasher, using a temporary folder.
// They check the hash recipe from the spec: sha256 over `relativePath + "\0" + hex(sha256(content)) + "\n"`
// for every file in path order, with .git / node_modules / .DS_Store / __pycache__ skipped, big files
// described by size and date, and symbolic links never followed.
import XCTest
@testable import KeelCore

final class LibraryHashTests: XCTestCase {
    private var root = ""

    override func setUpWithError() throws {
        let base = NSTemporaryDirectory() + "tend-hash-tests-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: base, withIntermediateDirectories: true)
        root = (base as NSString).resolvingSymlinksInPath
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(atPath: root)
    }

    // MARK: - Helpers

    private func write(_ text: String, _ relative: String) {
        write(Data(text.utf8), relative)
    }

    private func write(_ data: Data, _ relative: String) {
        let path = root + "/" + relative
        let dir = (path as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: path, contents: data)
    }

    private func digest(_ relative: String, hasher: LibraryHasher = LibraryHasher()) -> ItemDigest {
        hasher.hash(walk: LibraryFileWalker.walk(root: root + "/" + relative))
    }

    // MARK: - Hex helpers

    func testKnownSha256Values() {
        XCTAssertEqual(LibraryHasher.sha256Hex(""),
                       "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        XCTAssertEqual(LibraryHasher.sha256Hex("abc"),
                       "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        XCTAssertEqual(LibraryHasher.hex([0x00, 0x0F, 0xA5, 0xFF]), "000fa5ff")
    }

    func testShortForm() {
        XCTAssertEqual(LibraryHasher.short("sha256:a1b2c3d4e5f60718"), "a1b2c3d4")
        XCTAssertEqual(LibraryHasher.short("a1b2c3d4e5f60718"), "a1b2c3d4")
        XCTAssertEqual(LibraryHasher.short("abc"), "abc")
    }

    // MARK: - The recipe

    func testHashFollowsTheSpecRecipe() {
        write("hi", "skill/hello.txt")
        let expected = "sha256:" + LibraryHasher.sha256Hex("hello.txt\0" + LibraryHasher.sha256Hex("hi") + "\n")
        let result = digest("skill")
        XCTAssertEqual(result.hash, expected)
        XCTAssertFalse(result.approximate)
        XCTAssertEqual(result.fileCount, 1)
        XCTAssertEqual(result.totalBytes, 2)
        XCTAssertEqual(result.hash.count, "sha256:".count + 64)
    }

    func testTwoFilesAreHashedInPathOrder() {
        write("B", "skill/b.txt")
        write("A", "skill/a.txt")
        let first = "a.txt\0" + LibraryHasher.sha256Hex("A") + "\n"
        let second = "b.txt\0" + LibraryHasher.sha256Hex("B") + "\n"
        XCTAssertEqual(digest("skill").hash, "sha256:" + LibraryHasher.sha256Hex(first + second))
    }

    func testDeterministic() {
        write("one", "skill/SKILL.md")
        write("two", "skill/scripts/run.sh")
        let a = digest("skill")
        let b = digest("skill")
        XCTAssertEqual(a, b)
    }

    func testCreationOrderDoesNotMatter() {
        write("x", "first/a.txt")
        write("y", "first/b.txt")
        write("y", "second/b.txt")
        write("x", "second/a.txt")
        XCTAssertEqual(digest("first").hash, digest("second").hash)
    }

    func testContentChangeChangesTheHash() {
        write("one", "skill/SKILL.md")
        let before = digest("skill").hash
        write("two", "skill/SKILL.md")
        XCTAssertNotEqual(digest("skill").hash, before)
    }

    func testRenamingAFileChangesTheHash() {
        write("same", "one/a.txt")
        write("same", "two/b.txt")
        XCTAssertNotEqual(digest("one").hash, digest("two").hash)
    }

    func testAddingAFileChangesTheHash() {
        write("one", "skill/SKILL.md")
        let before = digest("skill").hash
        write("extra", "skill/notes.md")
        XCTAssertNotEqual(digest("skill").hash, before)
    }

    func testSingleFileItem() {
        write("# a command", "commands/review.md")
        let result = digest("commands/review.md")
        let expected = "sha256:" + LibraryHasher.sha256Hex("review.md\0" + LibraryHasher.sha256Hex("# a command") + "\n")
        XCTAssertEqual(result.hash, expected)
    }

    func testMissingItemHasAnEmptyWalk() {
        let walk = LibraryFileWalker.walk(root: root + "/does-not-exist")
        XCTAssertTrue(walk.files.isEmpty)
        XCTAssertFalse(walk.truncated)
    }

    // MARK: - Skipped folders

    func testSkippedNamesAreNotListedOrHashed() {
        write("keep", "skill/SKILL.md")
        let before = digest("skill").hash
        write("x", "skill/.git/config")
        write("x", "skill/node_modules/pkg/index.js")
        write("x", "skill/__pycache__/mod.pyc")
        write("x", "skill/.DS_Store")
        write("x", "skill/scripts/.DS_Store")
        write("x", "skill/scripts/node_modules/dep.js")
        let walk = LibraryFileWalker.walk(root: root + "/skill")
        XCTAssertEqual(walk.files.map { $0.relativePath }, ["SKILL.md"])
        XCTAssertEqual(digest("skill").hash, before)
    }

    func testToolFoldersAreSkippedWhateverTheirSize() {
        write("body", "skill/SKILL.md")
        let before = digest("skill").hash
        for index in 0..<2100 { write("x", "skill/.venv/lib/pkg\(index).py") }
        for folder in [".tox", ".mypy_cache", ".pytest_cache", ".ruff_cache"] {
            write("x", "skill/\(folder)/data.bin")
        }
        let walk = LibraryFileWalker.walk(root: root + "/skill")
        // SKILL.md is still listed (and the walk is not cut short) next to a huge .venv.
        XCTAssertEqual(walk.files.map { $0.relativePath }, ["SKILL.md"])
        XCTAssertFalse(walk.truncated)
        XCTAssertFalse(LibraryHasher().hash(walk: walk).approximate)
        XCTAssertEqual(digest("skill").hash, before)
        // And the hash still follows SKILL.md.
        write("changed body", "skill/SKILL.md")
        XCTAssertNotEqual(digest("skill").hash, before)
    }

    func testAnyFolderWithAPyvenvCfgIsSkipped() {
        write("body", "skill/SKILL.md")
        write("home = /usr/bin", "skill/env/pyvenv.cfg")
        write("x", "skill/env/lib/a.py")
        write("x", "skill/tools/run.py")
        let walk = LibraryFileWalker.walk(root: root + "/skill")
        XCTAssertEqual(walk.files.map { $0.relativePath }, ["SKILL.md", "tools/run.py"])
    }

    func testTopFilesComeBeforeDeepFoldersWhenTheCapBites() {
        write("body", "skill/SKILL.md")
        for index in 0..<(LibraryFileWalker.maxFiles + 100) { write("x", "skill/aaa/f\(index).txt") }
        let walk = LibraryFileWalker.walk(root: root + "/skill")
        XCTAssertTrue(walk.truncated)
        XCTAssertEqual(walk.files.count, LibraryFileWalker.maxFiles)
        XCTAssertTrue(walk.files.contains(where: { $0.relativePath == "SKILL.md" }))
    }

    func testFoldersAreEnteredOnlyToTheDepthLimit() {
        let deep = (1...LibraryFileWalker.maxDepth).map { "d\($0)" }.joined(separator: "/")
        let tooDeep = deep + "/d\(LibraryFileWalker.maxDepth + 1)"
        write("x", "skill/\(deep)/inside.txt")
        write("x", "skill/\(tooDeep)/outside.txt")
        let names = LibraryFileWalker.walk(root: root + "/skill").files.map { $0.relativePath }
        XCTAssertEqual(names, ["\(deep)/inside.txt"])
    }

    // MARK: - Big files and many files

    func testLargeFileIsDescribedBySizeAndMarkedApproximate() {
        write("small", "skill/SKILL.md")
        let big = Data(count: Int(LibraryHasher.maxFileBytes) + 1)
        write(big, "skill/model.bin")
        let result = digest("skill")
        XCTAssertTrue(result.approximate)
        XCTAssertEqual(result.fileCount, 2)
        // The big file is not read: it is described by its size and date in the hash payload.
        let walk = LibraryFileWalker.walk(root: root + "/skill")
        guard let file = walk.files.first(where: { $0.relativePath == "model.bin" }) else {
            XCTFail("model.bin should be listed")
            return
        }
        XCTAssertEqual(file.size, LibraryHasher.maxFileBytes + 1)
        let described = "size:\(file.size),mtime:\(Int64(file.mtime))"
        let smallLine = "SKILL.md\0" + LibraryHasher.sha256Hex("small") + "\n"
        let bigLine = "model.bin\0" + described + "\n"
        XCTAssertEqual(result.hash, "sha256:" + LibraryHasher.sha256Hex(smallLine + bigLine))
    }

    func testFileAtTheLimitIsStillRead() {
        let exact = Data(count: Int(LibraryHasher.maxFileBytes))
        write(exact, "skill/data.bin")
        XCTAssertFalse(digest("skill").approximate)
    }

    func testMoreThan2000FilesIsCutAndApproximate() {
        for index in 0..<(LibraryFileWalker.maxFiles + 1) {
            write("x", "skill/f\(index).txt")
        }
        let walk = LibraryFileWalker.walk(root: root + "/skill")
        XCTAssertTrue(walk.truncated)
        XCTAssertEqual(walk.files.count, LibraryFileWalker.maxFiles)
        XCTAssertTrue(LibraryHasher().hash(walk: walk).approximate)
    }

    // MARK: - Symbolic links

    func testSymlinkIsNotFollowed() throws {
        write("outside one", "outside.txt")
        write("body", "skill/SKILL.md")
        try FileManager.default.createSymbolicLink(atPath: root + "/skill/link.txt",
                                                   withDestinationPath: root + "/outside.txt")
        let walk = LibraryFileWalker.walk(root: root + "/skill")
        let link = walk.files.first(where: { $0.relativePath == "link.txt" })
        XCTAssertEqual(link?.isSymlink, true)
        XCTAssertEqual(link?.linkTarget, root + "/outside.txt")

        let before = digest("skill").hash
        // The target's content changes: the item hash does not (only the link's text counts).
        write("outside two, quite different", "outside.txt")
        XCTAssertEqual(digest("skill").hash, before)
    }

    func testPointingALinkElsewhereChangesTheHash() throws {
        write("a", "one.txt")
        write("b", "two.txt")
        write("body", "skill/SKILL.md")
        try FileManager.default.createSymbolicLink(atPath: root + "/skill/link.txt",
                                                   withDestinationPath: root + "/one.txt")
        let before = digest("skill").hash
        try FileManager.default.removeItem(atPath: root + "/skill/link.txt")
        try FileManager.default.createSymbolicLink(atPath: root + "/skill/link.txt",
                                                   withDestinationPath: root + "/two.txt")
        XCTAssertNotEqual(digest("skill").hash, before)
    }

    func testLinkedFolderInsideAnItemIsNotEntered() throws {
        write("secret", "elsewhere/private.txt")
        write("body", "skill/SKILL.md")
        try FileManager.default.createSymbolicLink(atPath: root + "/skill/linked-dir",
                                                   withDestinationPath: root + "/elsewhere")
        let walk = LibraryFileWalker.walk(root: root + "/skill")
        XCTAssertEqual(walk.files.map { $0.relativePath }, ["SKILL.md", "linked-dir"])
        XCTAssertFalse(walk.files.contains(where: { $0.relativePath.contains("private.txt") }))
    }

    func testASingleFileLinkIsNamedAfterTheLinkNotItsTarget() throws {
        write("# a command", "real/target.md")
        try FileManager.default.createDirectory(atPath: root + "/commands", withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: root + "/commands/review.md",
                                                   withDestinationPath: root + "/real/target.md")
        let walk = LibraryFileWalker.walk(root: root + "/commands/review.md")
        XCTAssertEqual(walk.files.map { $0.relativePath }, ["review.md"])
        let expected = "sha256:" + LibraryHasher.sha256Hex("review.md\0" + LibraryHasher.sha256Hex("# a command") + "\n")
        XCTAssertEqual(LibraryHasher().hash(walk: walk).hash, expected)
    }

    func testANamedPipeIsNeverListedOrOpened() throws {
        write("body", "skill/SKILL.md")
        try XCTSkipIf(mkfifo(root + "/skill/pipe", 0o644) != 0, "could not make a named pipe here")
        let walk = LibraryFileWalker.walk(root: root + "/skill")
        XCTAssertEqual(walk.files.map { $0.relativePath }, ["SKILL.md"])
        // As the item itself, too.
        XCTAssertTrue(LibraryFileWalker.walk(root: root + "/skill/pipe").files.isEmpty)
    }

    func testAFileSwappedForALinkAfterTheListingIsNotFollowed() throws {
        write("secret", "outside.txt")
        write("one", "skill/a.txt")
        let walk = LibraryFileWalker.walk(root: root + "/skill")
        // Between the listing and the read, the file becomes a link to something outside the item.
        try FileManager.default.removeItem(atPath: root + "/skill/a.txt")
        try FileManager.default.createSymbolicLink(atPath: root + "/skill/a.txt",
                                                   withDestinationPath: root + "/outside.txt")
        let result = LibraryHasher().hash(walk: walk)
        XCTAssertTrue(result.approximate)
        XCTAssertEqual(result.hash, "sha256:" + LibraryHasher.sha256Hex("a.txt\0unreadable\n"))
    }

    func testReadPlainFileReadsOnlyAPlainFile() throws {
        write("hello", "plain.txt")
        write("", "empty.txt")
        try FileManager.default.createSymbolicLink(atPath: root + "/link.txt", withDestinationPath: root + "/plain.txt")
        XCTAssertEqual(LibraryFileWalker.readPlainFile(atPath: root + "/plain.txt", maxBytes: 100), Data("hello".utf8))
        XCTAssertEqual(LibraryFileWalker.readPlainFile(atPath: root + "/plain.txt", maxBytes: 2), Data("he".utf8))
        XCTAssertEqual(LibraryFileWalker.readPlainFile(atPath: root + "/empty.txt", maxBytes: 100), Data())
        XCTAssertNil(LibraryFileWalker.readPlainFile(atPath: root + "/link.txt", maxBytes: 100))
        XCTAssertNil(LibraryFileWalker.readPlainFile(atPath: root + "/missing.txt", maxBytes: 100))
        XCTAssertNil(LibraryFileWalker.readPlainFile(atPath: root, maxBytes: 100))
        // A named pipe with no writer: refused at once, never waited on.
        try XCTSkipIf(mkfifo(root + "/pipe", 0o644) != 0, "could not make a named pipe here")
        XCTAssertNil(LibraryFileWalker.readPlainFile(atPath: root + "/pipe", maxBytes: 100))
    }

    func testTheItemRootItselfMayBeALink() throws {
        write("body", "real/SKILL.md")
        try FileManager.default.createSymbolicLink(atPath: root + "/wired",
                                                   withDestinationPath: root + "/real")
        XCTAssertEqual(digest("wired").hash, digest("real").hash)
    }

    // MARK: - Cache

    func testCacheRemembersFilesAndForgetsRemovedOnes() {
        write("one", "skill/a.txt")
        write("two", "skill/b.txt")
        let hasher = LibraryHasher()
        hasher.beginScan()
        _ = hasher.hash(walk: LibraryFileWalker.walk(root: root + "/skill"))
        hasher.finishScan()
        XCTAssertEqual(hasher.cachedFileCount, 2)

        try? FileManager.default.removeItem(atPath: root + "/skill/b.txt")
        hasher.beginScan()
        _ = hasher.hash(walk: LibraryFileWalker.walk(root: root + "/skill"))
        hasher.finishScan()
        XCTAssertEqual(hasher.cachedFileCount, 1)
    }

    func testCachedAndFreshHashesAgree() {
        write("one", "skill/a.txt")
        let hasher = LibraryHasher()
        hasher.beginScan()
        let first = hasher.hash(walk: LibraryFileWalker.walk(root: root + "/skill"))
        hasher.finishScan()
        hasher.beginScan()
        let second = hasher.hash(walk: LibraryFileWalker.walk(root: root + "/skill"))
        hasher.finishScan()
        XCTAssertEqual(first, second)
        XCTAssertEqual(first, digest("skill"))
    }

    func testChangedFileIsReadAgainEvenWithTheCache() {
        write("one", "skill/a.txt")
        let hasher = LibraryHasher()
        hasher.beginScan()
        let first = hasher.hash(walk: LibraryFileWalker.walk(root: root + "/skill"))
        hasher.finishScan()
        // A different size is a different cache key.
        write("one and more", "skill/a.txt")
        hasher.beginScan()
        let second = hasher.hash(walk: LibraryFileWalker.walk(root: root + "/skill"))
        hasher.finishScan()
        XCTAssertNotEqual(first.hash, second.hash)
    }
}
