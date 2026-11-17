// LibraryLockfileTests.swift
// Unit tests for the lockfile: building it from items, comparing it with what is installed,
// the "~" rewriting (no absolute home path may reach the file), reading files back tolerantly, and
// the two small stores (the saved lockfile and the last-scan cache).
import XCTest
@testable import KeelCore

final class LibraryLockfileTests: XCTestCase {
    private let home = "/Users/jane"

    private func item(_ name: String, kind: LibraryKind = .skill, agent: LibraryAgent = .claude,
                      profile: String = "Default", source: String = "user", hash: String = "sha256:aa",
                      path: String? = nil) -> LibraryItem {
        LibraryItem(kind: kind, agent: agent, profile: profile, name: name, source: source,
                    path: path ?? "/Users/jane/.claude/skills/" + name, hash: hash)
    }

    private func build(_ items: [LibraryItem], now: Date = Date(timeIntervalSince1970: 1_800_000_000)) -> Lockfile {
        LockfileRules.build(items: items, now: now, appVersion: "0.3.0", home: home)
    }

    // MARK: - Build

    func testBuildHeaderAndFields() {
        let date = ISO8601DateFormatter().date(from: "2026-10-20T09:30:00Z") ?? Date()
        var one = item("pdf", hash: "sha256:abc")
        one.version = "1.2.0"
        one.description = "Use when working with PDF files"
        let lock = LockfileRules.build(items: [one], now: date, appVersion: "0.3.0", home: home)
        XCTAssertEqual(lock.lockVersion, 1)
        XCTAssertEqual(lock.createdAt, "2026-10-20T09:30:00Z")
        XCTAssertEqual(lock.appVersion, "0.3.0")
        XCTAssertEqual(lock.items.count, 1)
        let entry = lock.items[0]
        XCTAssertEqual(entry.kind, "skill")
        XCTAssertEqual(entry.agent, "claude")
        XCTAssertEqual(entry.profile, "Default")
        XCTAssertEqual(entry.name, "pdf")
        XCTAssertEqual(entry.source, "user")
        XCTAssertEqual(entry.path, "~/.claude/skills/pdf")
        XCTAssertEqual(entry.hash, "sha256:abc")
        XCTAssertFalse(entry.approximate)
        XCTAssertEqual(entry.version, "1.2.0")
        XCTAssertEqual(entry.description, "Use when working with PDF files")
        XCTAssertNil(entry.envKeys)
        XCTAssertNil(entry.command)
    }

    func testItemsAreSortedAndUnique() {
        let lock = build([item("b"), item("a"), item("a"), item("c", profile: "Work")])
        XCTAssertEqual(lock.items.map { $0.name }, ["a", "b", "c"])
        // Same input in another order gives the same file.
        let again = build([item("c", profile: "Work"), item("a"), item("b")])
        XCTAssertEqual(lock.items, again.items)
    }

    func testHomeFolderNeverReachesTheOutput() {
        var mcp = item("github", kind: .mcp, source: "project:/Users/jane/code/app",
                       path: "/Users/jane/.claude.json")
        mcp.command = "node /Users/jane/bin/server.js --root /Users/jane/code"
        mcp.envKeys = ["ZED_KEY", "ALPHA_TOKEN"]
        mcp.description = "Reads /Users/jane/notes"
        var skill = item("pdf")
        skill.description = "Lives in /Users/jane/.claude"
        let lock = build([mcp, skill])
        guard let data = LockfileRules.encode(lock) else {
            XCTFail("expected JSON")
            return
        }
        let json = String(decoding: data, as: UTF8.self)
        XCTAssertFalse(json.contains("/Users/jane"))
        XCTAssertFalse(json.contains("jane"))
        XCTAssertTrue(json.contains("~/.claude/skills/pdf"))
        XCTAssertTrue(json.contains("~/.claude.json"))
        XCTAssertTrue(json.contains("project:~/code/app"))
        XCTAssertTrue(json.contains("node ~/bin/server.js --root ~/code"))
    }

    func testOnlyEnvKeyNamesAreKept() {
        var mcp = item("github", kind: .mcp)
        mcp.envKeys = ["ZED_KEY", "ALPHA_TOKEN"]
        mcp.command = "npx -y server"
        let lock = build([mcp])
        XCTAssertEqual(lock.items[0].envKeys, ["ALPHA_TOKEN", "ZED_KEY"])
        XCTAssertEqual(lock.items[0].command, "npx -y server")
        // A skill never gets these fields.
        let plain = build([item("pdf")])
        XCTAssertNil(plain.items[0].envKeys)
        XCTAssertNil(plain.items[0].command)
    }

    func testDescriptionIsCutTo200Characters() {
        var long = item("pdf")
        long.description = String(repeating: "word ", count: 100)
        let text = build([long]).items[0].description ?? ""
        XCTAssertEqual(text.count, 200)
    }

    func testJsonIsPrettyPrintedWithSortedKeys() {
        let lock = build([item("pdf")])
        guard let data = LockfileRules.encode(lock) else {
            XCTFail("expected JSON")
            return
        }
        let json = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(json.contains("\n"))
        let order = ["\"appVersion\"", "\"createdAt\"", "\"items\"", "\"lockVersion\""]
        var last = json.startIndex
        for key in order {
            guard let range = json.range(of: key, range: last..<json.endIndex) else {
                XCTFail("missing or out of order: " + key)
                return
            }
            last = range.upperBound
        }
        // Slashes are not escaped, so paths stay readable.
        XCTAssertFalse(json.contains("\\/"))
    }

    func testRoundTrip() {
        var mcp = item("github", kind: .mcp)
        mcp.envKeys = ["A"]
        mcp.command = "npx -y server"
        let lock = build([item("pdf"), mcp])
        guard let data = LockfileRules.encode(lock) else {
            XCTFail("expected JSON")
            return
        }
        switch LockfileRules.decode(data) {
        case .success(let back):
            XCTAssertEqual(back, lock)
        case .failure(let error):
            XCTFail("unexpected error: \(error)")
        }
    }

    // MARK: - Compare

    func testCompareSameChangedNewMissing() {
        let lock = build([item("same", hash: "sha256:1"),
                          item("changed", hash: "sha256:2"),
                          item("gone", hash: "sha256:4")])
        let installed = [item("same", hash: "sha256:1"),
                         item("changed", hash: "sha256:3"),
                         item("fresh", hash: "sha256:5")]
        let result = LockfileRules.compare(installed: installed, lock: lock)
        XCTAssertEqual(result.statuses[installed[0].id], LibraryStatus.same)
        XCTAssertEqual(result.statuses[installed[1].id], LibraryStatus.changed)
        XCTAssertEqual(result.statuses[installed[2].id], LibraryStatus.new)
        XCTAssertEqual(result.missing.map { $0.name }, ["gone"])
        XCTAssertEqual(result.sameCount, 1)
        XCTAssertEqual(result.changedCount, 1)
        XCTAssertEqual(result.newCount, 1)
        XCTAssertEqual(result.missingCount, 1)
        XCTAssertTrue(result.hasDifferences)
    }

    func testCompareWithIdenticalStateHasNoDifferences() {
        let items = [item("a"), item("b", kind: .mcp)]
        let result = LockfileRules.compare(installed: items, lock: build(items))
        XCTAssertFalse(result.hasDifferences)
        XCTAssertEqual(result.sameCount, 2)
    }

    func testIdentityIncludesKindAgentProfileAndSource() {
        let lock = build([item("pdf", profile: "Work")])
        // Same name in another profile, another agent, another source or another kind is a different thing.
        let installed = [item("pdf", profile: "Personal"),
                         item("pdf", agent: .codex, profile: "Work"),
                         item("pdf", profile: "Work", source: "plugin:x@y"),
                         item("pdf", kind: .command, profile: "Work")]
        let result = LockfileRules.compare(installed: installed, lock: lock)
        XCTAssertEqual(result.newCount, 4)
        XCTAssertEqual(result.missingCount, 1)
        XCTAssertEqual(result.sameCount, 0)
    }

    func testMissingItemsAreSortedByName() {
        let lock = build([item("zeta"), item("Alpha"), item("mid")])
        let result = LockfileRules.compare(installed: [], lock: lock)
        XCTAssertEqual(result.missing.map { $0.name }, ["Alpha", "mid", "zeta"])
    }

    func testPathDoesNotMatterForIdentity() {
        // The same item found at another path (another Mac, another user name) is still the same item.
        let lock = build([item("pdf", path: "/Users/jane/.claude/skills/pdf")])
        let installed = [item("pdf", path: "/Users/bob/.claude/skills/pdf")]
        let result = LockfileRules.compare(installed: installed, lock: lock)
        XCTAssertEqual(result.sameCount, 1)
    }

    // MARK: - Identity by profile key, not label

    private func keyed(_ name: String, label: String, key: String, hash: String = "sha256:aa") -> LibraryItem {
        LibraryItem(kind: .skill, agent: .claude, profile: label, name: name, source: "user",
                    path: "/Users/jane/" + key + "/skills/" + name, hash: hash, profileKey: key)
    }

    func testRenamingAProfileLabelKeepsItemsTheSame() {
        let lock = build([keyed("pdf", label: "Work", key: ".claude-work")])
        let installed = [keyed("pdf", label: "Job", key: ".claude-work")]
        let result = LockfileRules.compare(installed: installed, lock: lock)
        XCTAssertEqual(result.statuses[installed[0].id], LibraryStatus.same)
        XCTAssertEqual(result.sameCount, 1)
        XCTAssertEqual(result.newCount, 0)
        XCTAssertEqual(result.missingCount, 0)
        XCTAssertFalse(result.hasDifferences)
    }

    func testTwoMacsWithDifferentLabelsMatchOnTheFolder() {
        let mine = build([keyed("pdf", label: "Work", key: ".claude-work")])
        let theirs = [keyed("pdf", label: "Client", key: ".claude-work"),
                      keyed("pdf", label: "Client", key: ".claude-client")]
        let result = LockfileRules.compare(installed: theirs, lock: mine)
        XCTAssertEqual(result.sameCount, 1)
        // A different folder is a different thing, whatever it is called.
        XCTAssertEqual(result.newCount, 1)
        XCTAssertEqual(result.missingCount, 0)
    }

    func testTheProfileKeyIsWrittenToTheLockfileAndSurvivesARoundTrip() {
        let lock = build([keyed("pdf", label: "Work", key: ".claude-work")])
        XCTAssertEqual(lock.items[0].profile, "Work")
        XCTAssertEqual(lock.items[0].profileKey, ".claude-work")
        guard let data = LockfileRules.encode(lock) else {
            XCTFail("expected JSON")
            return
        }
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("\"profileKey\" : \".claude-work\""))
        switch LockfileRules.decode(data) {
        case .success(let back):
            XCTAssertEqual(back, lock)
        case .failure(let error):
            XCTFail("unexpected error: \(error)")
        }
    }

    func testALockfileFromBeforeProfileKeysIsMatchedByLabel() {
        var lock = build([keyed("pdf", label: "Work", key: ".claude-work"), item("plain")])
        for index in 0..<lock.items.count { lock.items[index].profileKey = nil }
        // Same label: still the same item.
        let installed = [keyed("pdf", label: "Work", key: ".claude-work"), item("plain")]
        let same = LockfileRules.compare(installed: installed, lock: lock)
        XCTAssertEqual(same.sameCount, 2)
        XCTAssertFalse(same.hasDifferences)
        // A changed hash is reported as changed, not as new plus missing.
        let edited = [keyed("pdf", label: "Work", key: ".claude-work", hash: "sha256:bb"), item("plain")]
        let changed = LockfileRules.compare(installed: edited, lock: lock)
        XCTAssertEqual(changed.changedCount, 1)
        XCTAssertEqual(changed.missingCount, 0)
        // A label that was renamed since cannot be matched with an old lockfile; nothing is lost silently.
        let renamed = [keyed("pdf", label: "Job", key: ".claude-work"), item("plain")]
        let result = LockfileRules.compare(installed: renamed, lock: lock)
        XCTAssertEqual(result.newCount, 1)
        XCTAssertEqual(result.missingCount, 1)
    }

    func testAMatchedLegacyEntryIsNotAlsoReportedMissing() {
        var lock = build([keyed("pdf", label: "Work", key: ".claude-work")])
        lock.items[0].profileKey = nil
        let result = LockfileRules.compare(installed: [keyed("pdf", label: "Work", key: ".claude-work")], lock: lock)
        XCTAssertEqual(result.missing.count, 0)
    }

    func testAHooksCommandStaysOutOfTheLockfile() {
        var hook = item("PreToolUse · Bash · a1b2c3", kind: .hook)
        hook.command = "/usr/local/bin/audit.sh --some-long-script-line"
        var mcp = item("github", kind: .mcp)
        mcp.command = "npx -y server"
        let lock = build([hook, mcp])
        XCTAssertNil(lock.items.first(where: { $0.kind == "hook" })?.command)
        XCTAssertEqual(lock.items.first(where: { $0.kind == "mcp" })?.command, "npx -y server")
    }

    // MARK: - Empty baseline

    func testAnEmptyInventoryMakesAnEmptyLockfileThatRoundTrips() {
        let lock = build([])
        XCTAssertTrue(lock.items.isEmpty)
        guard let data = LockfileRules.encode(lock) else {
            XCTFail("expected JSON")
            return
        }
        switch LockfileRules.decode(data) {
        case .success(let back):
            XCTAssertEqual(back, lock)
        case .failure(let error):
            XCTFail("unexpected error: \(error)")
        }
    }

    func testComparingWithAnEmptyBaseline() {
        let empty = build([])
        // Nothing installed and nothing locked: no differences.
        XCTAssertFalse(LockfileRules.compare(installed: [], lock: empty).hasDifferences)
        // Something installed against an empty baseline: everything is new.
        let installed = [item("a"), item("b")]
        let result = LockfileRules.compare(installed: installed, lock: empty)
        XCTAssertEqual(result.newCount, 2)
        XCTAssertEqual(result.sameCount, 0)
        XCTAssertEqual(result.missingCount, 0)
        // Everything removed against a full baseline: everything is missing.
        let removed = LockfileRules.compare(installed: [], lock: build(installed))
        XCTAssertEqual(removed.missingCount, 2)
    }

    // MARK: - Reading files back

    func testDecodeRejectsWhatIsNotALockfile() {
        XCTAssertEqual(LockfileRules.decode(Data("not json".utf8)), Result<Lockfile, LockfileError>.failure(.invalid))
        XCTAssertEqual(LockfileRules.decode(Data("{\"lockVersion\": 1}".utf8)), Result<Lockfile, LockfileError>.failure(.invalid))
        XCTAssertEqual(LockfileRules.decode(Data("[]".utf8)), Result<Lockfile, LockfileError>.failure(.invalid))
    }

    func testDecodeRejectsNewerFormats() {
        let result = LockfileRules.decode(Data("{\"lockVersion\": 2, \"items\": []}".utf8))
        XCTAssertEqual(result, Result<Lockfile, LockfileError>.failure(.newerFormat(2)))
    }

    func testDecodeIsTolerant() {
        let json = """
        {"lockVersion": 1, "createdAt": "2026-10-20T09:30:00Z", "futureField": true,
         "items": [{"kind": "skill"},
                   {"kind": "skill", "agent": "claude", "name": "ok", "hash": "sha256:1", "extra": [1]},
                   {"kind": "gadget", "agent": "robot", "name": "future", "hash": "sha256:2"}]}
        """
        switch LockfileRules.decode(Data(json.utf8)) {
        case .success(let lock):
            // The broken item is skipped; the unknown kind and agent are kept as written.
            XCTAssertEqual(lock.items.map { $0.name }, ["ok", "future"])
            XCTAssertEqual(lock.items[0].profile, "")
            XCTAssertEqual(lock.items[0].source, "user")
            XCTAssertEqual(lock.appVersion, "")
            XCTAssertNotNil(lock.createdDate)
        case .failure(let error):
            XCTFail("unexpected error: \(error)")
        }
    }

    func testTheVersionIsWrittenAsAppVersionAndNeverAsTheOldKey() {
        guard let data = LockfileRules.encode(build([item("pdf")])) else {
            XCTFail("expected JSON")
            return
        }
        let json = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(json.contains("\"appVersion\""))
        XCTAssertFalse(json.contains("tendVersion"))   // old name, kept so files from Tend still load
    }

    func testAFileFromTendWithTheOldVersionKeyIsStillRead() {
        let old = "{\"lockVersion\": 1, \"tendVersion\": \"0.3.0\", \"items\": []}"   // old name, kept so files from Tend still load
        switch LockfileRules.decode(Data(old.utf8)) {
        case .success(let lock): XCTAssertEqual(lock.appVersion, "0.3.0")
        case .failure(let error): XCTFail("unexpected error: \(error)")
        }
        // The new key wins when both are present.
        let both = "{\"lockVersion\": 1, \"appVersion\": \"0.11.0\", \"tendVersion\": \"0.3.0\", \"items\": []}"   // old name, kept so files from Tend still load
        switch LockfileRules.decode(Data(both.utf8)) {
        case .success(let lock): XCTAssertEqual(lock.appVersion, "0.11.0")
        case .failure(let error): XCTFail("unexpected error: \(error)")
        }
    }

    func testDateHelpers() {
        let text = LockfileRules.isoString(Date(timeIntervalSince1970: 0))
        XCTAssertEqual(text, "1970-01-01T00:00:00Z")
        XCTAssertEqual(LockfileRules.date(fromISO: text), Date(timeIntervalSince1970: 0))
        XCTAssertNil(LockfileRules.date(fromISO: "yesterday"))
    }
}

// MARK: - The stores

final class LibraryStoreTests: XCTestCase {
    private var home = ""

    override func setUpWithError() throws {
        let base = NSTemporaryDirectory() + "tend-store-tests-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: base, withIntermediateDirectories: true)
        home = (base as NSString).resolvingSymlinksInPath
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(atPath: home)
    }

    private func permissions(_ path: String) -> Int? {
        let attrs = try? FileManager.default.attributesOfItem(atPath: path)
        return (attrs?[.posixPermissions] as? NSNumber)?.intValue
    }

    private func sampleLock() -> Lockfile {
        let item = LibraryItem(kind: .skill, agent: .claude, profile: "Default", name: "pdf", source: "user",
                               path: home + "/.claude/skills/pdf", hash: "sha256:abc")
        return LockfileRules.build(items: [item], now: Date(timeIntervalSince1970: 1_800_000_000),
                                   appVersion: "0.3.0", home: home)
    }

    // MARK: Lockfile store

    func testBaselineSaveAndLoad() {
        let paths = Paths(home: home)
        let store = LockfileStore(paths: paths)
        XCTAssertNil(store.loadBaseline())

        let lock = sampleLock()
        XCTAssertTrue(store.saveBaseline(lock))
        XCTAssertEqual(store.loadBaseline(), lock)
        XCTAssertEqual(permissions(paths.lockfileFile), 0o600)
        XCTAssertTrue(paths.lockfileFile.hasSuffix("/Library/Application Support/Keel/library/keel-lock.json"))
        // No absolute home path inside the saved file.
        let text = String(decoding: FileManager.default.contents(atPath: paths.lockfileFile) ?? Data(), as: UTF8.self)
        XCTAssertFalse(text.contains(home))
    }

    func testLoadFromAnyPath() {
        let store = LockfileStore(paths: Paths(home: home))
        let file = home + "/elsewhere.json"
        XCTAssertTrue(store.write(sampleLock(), toPath: file))
        switch store.load(fromPath: file) {
        case .success(let lock):
            XCTAssertEqual(lock, sampleLock())
        case .failure(let error):
            XCTFail("unexpected error: \(error)")
        }
    }

    func testLoadFailuresAreNamed() {
        let store = LockfileStore(paths: Paths(home: home))
        let junk = home + "/junk.json"
        FileManager.default.createFile(atPath: junk, contents: Data("hello".utf8))
        XCTAssertEqual(store.load(fromPath: junk), Result<Lockfile, LockfileError>.failure(.invalid))
        XCTAssertEqual(store.load(fromPath: home + "/missing.json"), Result<Lockfile, LockfileError>.failure(.unreadable))
        XCTAssertFalse(store.write(sampleLock(), toPath: home + "/no-such-folder/x.json"))
    }

    func testErrorMessagesAreCalmSentences() {
        for error in [LockfileError.unreadable, LockfileError.tooBig, LockfileError.invalid, LockfileError.newerFormat(2)] {
            XCTAssertTrue(error.message.hasSuffix("."))
            XCTAssertFalse(error.message.contains("!"))
        }
    }

    // MARK: Last-scan cache

    private func sampleSnapshot() -> LibrarySnapshot {
        let item = LibraryItem(kind: .mcp, agent: .codex, profile: "Default", name: "docs", source: "user",
                               path: "~/.codex/config.toml", hash: "sha256:1", envKeys: ["DOCS_KEY"],
                               command: "npx -y docs@1.0.0")
        let finding = SecurityFinding(level: .warning, itemId: item.id, file: "config.toml", line: 0, reason: "Test")
        let file = InstructionFile(name: "AGENTS.md", path: "~/.codex/AGENTS.md", size: 10,
                                   modified: Date(timeIntervalSince1970: 1_700_000_000), contentHash: "sha256:2",
                                   agent: .codex)
        let group = InstructionRules.makeGroup(id: "global", title: "Global", isGlobal: true, files: [file])
        return LibrarySnapshot(items: [item], findings: [finding], instructions: [group],
                               suggestions: [LibrarySuggestion(id: "s", text: "Hello", priority: 1)],
                               notes: ["note"], scannedAt: Date(timeIntervalSince1970: 1_700_000_100))
    }

    func testCacheRoundTripAndPermissions() {
        let paths = Paths(home: home)
        let cache = LibraryCacheStore(paths: paths)
        XCTAssertNil(cache.load())
        let snapshot = sampleSnapshot()
        cache.save(snapshot)
        XCTAssertEqual(cache.load(), snapshot)
        XCTAssertEqual(permissions(paths.libraryScanFile), 0o600)
    }

    func testCacheLoadsWhatItCanFromAnOlderOrDamagedFile() throws {
        let paths = Paths(home: home)
        try paths.ensureSupportDirs()
        let cache = LibraryCacheStore(paths: paths)

        let damaged = """
        {"version": 1, "snapshot": {"items": [{"bogus": 1},
          {"kind": "skill", "agent": "claude", "profile": "Default", "name": "ok", "source": "user",
           "path": "~/x", "hash": "sha256:1"}], "scannedAt": 0}}
        """
        FileManager.default.createFile(atPath: paths.libraryScanFile, contents: Data(damaged.utf8))
        XCTAssertEqual(cache.load()?.items.map { $0.name }, ["ok"])

        // A file from a future layout is ignored, and so is garbage.
        FileManager.default.createFile(atPath: paths.libraryScanFile,
                                       contents: Data("{\"version\": 99, \"snapshot\": {}}".utf8))
        XCTAssertNil(cache.load())
        FileManager.default.createFile(atPath: paths.libraryScanFile, contents: Data("garbage".utf8))
        XCTAssertNil(cache.load())
    }

    func testCacheKeepsEnvironmentKeyNames() {
        let paths = Paths(home: home)
        let cache = LibraryCacheStore(paths: paths)
        cache.save(sampleSnapshot())
        let text = String(decoding: FileManager.default.contents(atPath: paths.libraryScanFile) ?? Data(), as: UTF8.self)
        XCTAssertTrue(text.contains("DOCS_KEY"))
    }
}
