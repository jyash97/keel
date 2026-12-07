// BlockedFoldersTests.swift
// Folders the Cleanup scan could not read: which protected place a path is in, the tccutil service and arguments,
// which blocked folders are reported, the card's words, that the cache never stores them, and the discovery walk
// with a real unreadable folder (chmod 000).
import XCTest
@testable import KeelCore

final class ProtectedFolderKindTests: XCTestCase {
    private let home = "/Users/yash"

    func testHomePlacesAndWhatIsInsideThem() {
        XCTAssertEqual(ProtectedFolderKind.of(path: "/Users/yash/Desktop", home: home), .desktop)
        XCTAssertEqual(ProtectedFolderKind.of(path: "/Users/yash/Desktop/code/app", home: home), .desktop)
        XCTAssertEqual(ProtectedFolderKind.of(path: "/Users/yash/Documents", home: home), .documents)
        XCTAssertEqual(ProtectedFolderKind.of(path: "/Users/yash/Downloads/x", home: home), .downloads)
        XCTAssertEqual(ProtectedFolderKind.of(path: "/Users/yash/Library/Mobile Documents/com~apple~CloudDocs",
                                              home: home), .iCloudDrive)
    }

    func testLookalikesAndOtherFoldersAreNotProtected() {
        XCTAssertEqual(ProtectedFolderKind.of(path: "/Users/yash/DesktopOld", home: home), .other)
        XCTAssertEqual(ProtectedFolderKind.of(path: "/Users/yash/code", home: home), .other)
        XCTAssertEqual(ProtectedFolderKind.of(path: "/Users/other/Desktop", home: home), .other)
        XCTAssertEqual(ProtectedFolderKind.of(path: "/Users/yash", home: home), .other)
    }

    func testTrailingSlashesDoNotMatter() {
        XCTAssertEqual(ProtectedFolderKind.of(path: "/Users/yash/Desktop/", home: home + "/"), .desktop)
    }

    func testVolumes() {
        XCTAssertEqual(ProtectedFolderKind.of(path: "/Volumes/USB", home: home), .removableVolume)
        XCTAssertEqual(ProtectedFolderKind.of(path: "/Volumes/USB/code", home: home), .removableVolume)
        XCTAssertEqual(ProtectedFolderKind.of(path: "/Volumes/Share/code", home: home, isNetworkVolume: true),
                       .networkVolume)
        // The startup disk is not removable.
        XCTAssertEqual(ProtectedFolderKind.of(path: "/Volumes/Macintosh HD/x", home: home,
                                              bootVolumeName: "Macintosh HD"), .other)
        XCTAssertEqual(ProtectedFolderKind.of(path: "/Volumes", home: home), .other)
        XCTAssertEqual(ProtectedFolderKind.of(path: "/Volumes/", home: home), .other)
        XCTAssertEqual(ProtectedFolderKind.volumeName(of: "/Volumes/My Drive/a/b"), "My Drive")
        XCTAssertNil(ProtectedFolderKind.volumeName(of: "/Users/yash"))
    }

    func testTCCServices() {
        XCTAssertEqual(ProtectedFolderKind.desktop.tccService, "SystemPolicyDesktopFolder")
        XCTAssertEqual(ProtectedFolderKind.documents.tccService, "SystemPolicyDocumentsFolder")
        XCTAssertEqual(ProtectedFolderKind.downloads.tccService, "SystemPolicyDownloadsFolder")
        XCTAssertEqual(ProtectedFolderKind.removableVolume.tccService, "SystemPolicyRemovableVolumes")
        XCTAssertEqual(ProtectedFolderKind.networkVolume.tccService, "SystemPolicyNetworkVolumes")
        XCTAssertNil(ProtectedFolderKind.iCloudDrive.tccService)
        XCTAssertNil(ProtectedFolderKind.other.tccService)
    }

    func testLocation() {
        XCTAssertEqual(ProtectedFolderKind.desktop.location(of: "/Users/yash/Desktop/a", home: home), "/Users/yash/Desktop")
        XCTAssertEqual(ProtectedFolderKind.removableVolume.location(of: "/Volumes/USB/a", home: home), "/Volumes/USB")
        XCTAssertNil(ProtectedFolderKind.other.location(of: "/x", home: home))
    }
}

final class FolderAccessRulesTests: XCTestCase {
    private let home = "/Users/yash"

    func testPermissionErrorsAreRecognised() {
        let noPermission = NSError(domain: NSCocoaErrorDomain, code: CocoaError.Code.fileReadNoPermission.rawValue)
        XCTAssertTrue(FolderAccessRules.isPermissionDenied(noPermission))
        XCTAssertTrue(FolderAccessRules.isPermissionDenied(NSError(domain: NSPOSIXErrorDomain, code: Int(EPERM))))
        XCTAssertTrue(FolderAccessRules.isPermissionDenied(NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES))))
        // Only the underlying error says it.
        let wrapped = NSError(domain: NSCocoaErrorDomain, code: 256,
                              userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(EPERM))])
        XCTAssertTrue(FolderAccessRules.isPermissionDenied(wrapped))
    }

    func testOtherErrorsAreNot() {
        let missing = NSError(domain: NSCocoaErrorDomain, code: CocoaError.Code.fileReadNoSuchFile.rawValue,
                              userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(ENOENT))])
        XCTAssertFalse(FolderAccessRules.isPermissionDenied(missing))
        XCTAssertFalse(FolderAccessRules.isPermissionDenied(NSError(domain: NSPOSIXErrorDomain, code: Int(ENOTDIR))))
    }

    func testWhatIsReported() {
        // A scan folder is always reported, protected or not.
        XCTAssertTrue(FolderAccessRules.shouldReport(path: "/Users/yash/code", isScanRoot: true, kind: .other, home: home))
        XCTAssertTrue(FolderAccessRules.shouldReport(path: "/Users/yash/Desktop/code", isScanRoot: true,
                                                     kind: .desktop, home: home))
        // A protected place itself, met under a wider scan folder.
        XCTAssertTrue(FolderAccessRules.shouldReport(path: "/Users/yash/Desktop", isScanRoot: false,
                                                     kind: .desktop, home: home))
        XCTAssertTrue(FolderAccessRules.shouldReport(path: "/Volumes/USB", isScanRoot: false,
                                                     kind: .removableVolume, home: home))
        // Deeper unreadable folders are file permissions, not macOS privacy: left out.
        XCTAssertFalse(FolderAccessRules.shouldReport(path: "/Users/yash/Desktop/secret", isScanRoot: false,
                                                      kind: .desktop, home: home))
        XCTAssertFalse(FolderAccessRules.shouldReport(path: "/Users/yash/code/private", isScanRoot: false,
                                                      kind: .other, home: home))
    }

    func testDeduplicatedKeepsTheFirstOfEachFolder() {
        let a = BlockedFolder(path: "/a", root: "/a", kind: .other)
        let b = BlockedFolder(path: "/b", root: "/b", kind: .other)
        let again = BlockedFolder(path: "/a", root: "/x", kind: .other)
        XCTAssertEqual(FolderAccessRules.deduplicated([a, b, again]), [a, b])
    }

    func testResetArgumentsOnlyForKnownServicesAndAnOwnBundleId() {
        XCTAssertEqual(FolderAccessRules.resetArguments(service: "SystemPolicyDesktopFolder", bundleId: "app.keel.mac"),
                       ["reset", "SystemPolicyDesktopFolder", "app.keel.mac"])
        XCTAssertNil(FolderAccessRules.resetArguments(service: "All", bundleId: "app.keel.mac"))
        XCTAssertNil(FolderAccessRules.resetArguments(service: "Accessibility", bundleId: "app.keel.mac"))
        // No bundle id (`swift run`): a reset without one would clear the answer for every app.
        XCTAssertNil(FolderAccessRules.resetArguments(service: "SystemPolicyDesktopFolder", bundleId: nil))
        XCTAssertNil(FolderAccessRules.resetArguments(service: "SystemPolicyDesktopFolder", bundleId: ""))
        XCTAssertNil(FolderAccessRules.resetArguments(service: "SystemPolicyDesktopFolder", bundleId: "-h"))
        XCTAssertNil(FolderAccessRules.resetArguments(service: "SystemPolicyDesktopFolder", bundleId: "a b"))
        XCTAssertEqual(FolderAccessRules.resettableServices.count, 5)
    }

    func testCanAskAgain() {
        XCTAssertTrue(FolderAccessRules.canAskAgain(kind: .desktop, bundleId: "app.keel.mac"))
        XCTAssertFalse(FolderAccessRules.canAskAgain(kind: .desktop, bundleId: nil))
        XCTAssertFalse(FolderAccessRules.canAskAgain(kind: .iCloudDrive, bundleId: "app.keel.mac"))
        XCTAssertFalse(FolderAccessRules.canAskAgain(kind: .other, bundleId: "app.keel.mac"))
    }

    func testResetFailureText() {
        XCTAssertEqual(FolderAccessRules.resetFailureText(exitCode: 1, output: "", timedOut: true), "tccutil did not answer")
        XCTAssertEqual(FolderAccessRules.resetFailureText(exitCode: -1, output: "", timedOut: false),
                       "tccutil could not be started")
        XCTAssertEqual(FolderAccessRules.resetFailureText(exitCode: 70, output: "\n", timedOut: false),
                       "tccutil stopped with code 70")
        XCTAssertEqual(FolderAccessRules.resetFailureText(exitCode: 1, output: "tccutil: No such bundle identifier\nmore",
                                                          timedOut: false),
                       "tccutil: No such bundle identifier")
        let long = String(repeating: "x", count: 300)
        XCTAssertEqual(FolderAccessRules.resetFailureText(exitCode: 1, output: long, timedOut: false).count, 120)
    }

    func testSettingsAddress() {
        XCTAssertEqual(FolderAccessRules.settingsAddress,
                       "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")
    }
}

final class BlockedFolderTextTests: XCTestCase {
    private let home = "/Users/yash"

    func testNames() {
        func name(_ path: String, _ kind: ProtectedFolderKind) -> String {
            WorkspaceText.blockedName(BlockedFolder(path: path, root: path, kind: kind), home: home)
        }
        XCTAssertEqual(name("/Users/yash/Desktop", .desktop), "Desktop")
        XCTAssertEqual(name("/Users/yash/Desktop/code", .desktop), "Desktop")
        XCTAssertEqual(name("/Users/yash/Documents", .documents), "Documents")
        XCTAssertEqual(name("/Users/yash/Downloads", .downloads), "Downloads")
        XCTAssertEqual(name("/Users/yash/Library/Mobile Documents", .iCloudDrive), "iCloud Drive")
        XCTAssertEqual(name("/Volumes/USB/code", .removableVolume), "USB")
        XCTAssertEqual(name("/Users/yash/code/private", .other), "~/code/private")
        XCTAssertEqual(name("/opt/code", .other), "/opt/code")
    }

    func testCardWords() {
        XCTAssertEqual(WorkspaceText.blockedTitle(name: "Desktop"), "macOS isn't letting Keel read Desktop")
        XCTAssertEqual(WorkspaceText.blockedBody(kind: .desktop, canAskAgain: true),
                       "Keel can't look for worktrees there, so anything in it is missing from this list. "
                       + "If you pressed Don't Allow, ask again, or turn Keel on in System Settings.")
        XCTAssertFalse(WorkspaceText.blockedBody(kind: .desktop, canAskAgain: false).contains("ask again"))
        XCTAssertTrue(WorkspaceText.blockedBody(kind: .other, canAskAgain: false).contains("Finder"))
        XCTAssertEqual(WorkspaceText.blockedShortLine(names: ["Desktop"]), "Keel can't read Desktop")
        XCTAssertEqual(WorkspaceText.blockedShortLine(names: ["Desktop", "Documents"]),
                       "Keel can't read Desktop and Documents")
    }
}

final class BlockedFolderReportTests: XCTestCase {
    func testBlockedFoldersAreNeverCached() throws {
        let blocked = [BlockedFolder(path: "/Users/yash/Desktop", root: "/Users/yash/Desktop", kind: .desktop)]
        let report = WorktreeReport(worktrees: [], repoCount: 0, repoPaths: ["/r"], scannedAt: Date(timeIntervalSince1970: 5),
                                    blocked: blocked)
        let data = try JSONEncoder().encode(report)
        let text = String(data: data, encoding: .utf8) ?? ""
        XCTAssertFalse(text.contains("blocked"))
        XCTAssertFalse(text.contains("Desktop"))
        let back = try JSONDecoder().decode(WorktreeReport.self, from: data)
        XCTAssertEqual(back.repoPaths, ["/r"])
        XCTAssertTrue(back.blocked.isEmpty)
    }

    func testDefaultIsNone() {
        XCTAssertTrue(WorktreeReport.empty.blocked.isEmpty)
        XCTAssertTrue(WorktreeReport(worktrees: [], repoCount: 0, scannedAt: Date()).blocked.isEmpty)
    }
}

/// The discovery walk with real folders that cannot be listed (chmod 000 gives EACCES). Skipped as root, who can
/// read anything.
final class RepoDiscoveryBlockedTests: XCTestCase {
    private var base: URL!
    private var locked: [String] = []

    override func setUpWithError() throws {
        try XCTSkipIf(getuid() == 0, "root can read a chmod 000 folder")
        let temp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("keel-blocked-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        // The real path (/private/var/...), which is what the scan reports. resolvingSymlinksInPath() would give
        // /var/... back on macOS, and the paths would never match.
        base = URL(fileURLWithPath: GitFixture.realPath(temp.path))
    }

    override func tearDown() {
        for path in locked { chmod(path, 0o755) }
        if let base = base { try? FileManager.default.removeItem(at: base) }
        super.tearDown()
    }

    private func folder(_ relative: String) throws -> String {
        let path = base.appendingPathComponent(relative).path
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        return path
    }

    private func lock(_ path: String) {
        XCTAssertEqual(chmod(path, 0o000), 0)
        locked.append(path)
    }

    func testAnUnreadableScanFolderIsReported() throws {
        let readable = try folder("code")
        let repo = try folder("code/app")
        try FileManager.default.createDirectory(atPath: repo + "/.git", withIntermediateDirectories: true)
        let blockedRoot = try folder("private")
        lock(blockedRoot)

        let result = RepoDiscovery.discover(roots: [readable, blockedRoot], home: base.path)

        XCTAssertEqual(result.repos, [repo])
        XCTAssertEqual(result.blocked, [BlockedFolder(path: blockedRoot, root: blockedRoot, kind: .other)])
        XCTAssertEqual(result.blocked.first?.isScanRoot, true)
    }

    func testAProtectedPlaceUnderAWiderScanFolderIsReported() throws {
        // The temp folder plays the home folder; its Desktop cannot be read, like after "Don't Allow".
        let desktop = try folder("Desktop")
        lock(desktop)

        let result = RepoDiscovery.discover(roots: [base.path], home: base.path)

        XCTAssertEqual(result.blocked, [BlockedFolder(path: desktop, root: base.path, kind: .desktop)])
        XCTAssertEqual(result.blocked.first?.isScanRoot, false)
    }

    func testAnUnreadableFolderDeeperDownIsLeftOut() throws {
        let root = try folder("code")
        let secret = try folder("code/secret")
        let insideDesktop = try folder("Desktop/sub")   // inside a readable Desktop: file permissions, not macOS privacy
        lock(secret)
        lock(insideDesktop)

        let result = RepoDiscovery.discover(roots: [root, base.path + "/Desktop"], home: base.path)

        XCTAssertTrue(result.blocked.isEmpty)
    }

    func testAMissingScanFolderIsNotBlocked() {
        let result = RepoDiscovery.discover(roots: [base.path + "/nope"], home: base.path)
        XCTAssertTrue(result.blocked.isEmpty)
    }

    func testTheSameFolderTwiceIsReportedOnce() throws {
        let blockedRoot = try folder("private")
        lock(blockedRoot)
        let result = RepoDiscovery.discover(roots: [blockedRoot, blockedRoot], home: base.path)
        XCTAssertEqual(result.blocked.count, 1)
    }
}
