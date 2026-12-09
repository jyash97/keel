// UpdateInstallRulesTests.swift
// "Update now" (UpdateInstallRules): when Keel may replace itself, the addresses it may download from, the checksum
// file, the code requirement, the version check, the staging folder, the swap script and the words.
import XCTest
@testable import KeelCore

final class UpdateInstallRulesTests: XCTestCase {
    private typealias R = UpdateInstallRules
    private let dmg = URL(string: "https://github.com/jyash97/keel/releases/download/v1.2.0/Keel-1.2.0.dmg")!

    func testOnlyASignedInstalledCopyInAWritableFolderUpdatesItself() {
        XCTAssertNil(R.blocker(teamID: "AB12CD34EF", appPath: "/Applications/Keel.app", folderWritable: true,
                               downloadURL: dmg))
        XCTAssertEqual(R.blocker(teamID: nil, appPath: "/Applications/Keel.app", folderWritable: true,
                                 downloadURL: dmg), .notSigned, "ad hoc signed: nothing to compare the new copy with")
        XCTAssertEqual(R.blocker(teamID: " ", appPath: "/Applications/Keel.app", folderWritable: true,
                                 downloadURL: dmg), .notSigned)
        XCTAssertEqual(R.blocker(teamID: "AB12CD34EF", appPath: "/Volumes/Keel/Keel.app", folderWritable: true,
                                 downloadURL: dmg), .notInstalled, "running from the disk image")
        XCTAssertEqual(R.blocker(teamID: "AB12CD34EF",
                                 appPath: "/private/var/folders/x/AppTranslocation/1234/d/Keel.app",
                                 folderWritable: true, downloadURL: dmg), .notInstalled, "translocated")
        XCTAssertEqual(R.blocker(teamID: "AB12CD34EF", appPath: "/Users/y/code/keel/.build/debug/Keel",
                                 folderWritable: true, downloadURL: dmg), .notInstalled, "not a .app")
        XCTAssertEqual(R.blocker(teamID: "AB12CD34EF", appPath: "/Applications/Keel.app", folderWritable: false,
                                 downloadURL: dmg), .folderNotWritable)
        XCTAssertEqual(R.blocker(teamID: "AB12CD34EF", appPath: "/Applications/Keel.app", folderWritable: true,
                                 downloadURL: URL(string: "https://github.com/jyash97/keel/releases/latest")!),
                       .notADiskImage)
        XCTAssertEqual(R.blocker(teamID: "AB12CD34EF", appPath: "/Applications/Keel.app", folderWritable: true,
                                 downloadURL: URL(string: "https://example.com/Keel.dmg")!), .notADiskImage)
        XCTAssertNil(R.blocker(teamID: "AB12CD34EF", appPath: "/Users/y/Applications/Keel.app", folderWritable: true,
                               downloadURL: dmg), "~/Applications works too")
    }

    func testDownloadsGoOnlyToGitHubsReleaseHostsOverHttps() {
        XCTAssertTrue(R.isAllowedDownloadHost(dmg))
        XCTAssertTrue(R.isAllowedDownloadHost(URL(string: "https://objects.githubusercontent.com/x/Keel.dmg")))
        XCTAssertTrue(R.isAllowedDownloadHost(URL(string: "https://release-assets.githubusercontent.com/x?sig=1")))
        XCTAssertFalse(R.isAllowedDownloadHost(URL(string: "http://github.com/a/Keel.dmg")))
        XCTAssertFalse(R.isAllowedDownloadHost(URL(string: "https://evil.example/Keel.dmg")))
        XCTAssertFalse(R.isAllowedDownloadHost(URL(string: "https://user:pw@github.com/a/Keel.dmg")))
        XCTAssertFalse(R.isAllowedDownloadHost(nil))
    }

    func testTheChecksumFileSitsNextToTheDiskImageAndItsFirstWordIsTheHash() {
        XCTAssertEqual(R.checksumURL(for: dmg)?.absoluteString,
                       "https://github.com/jyash97/keel/releases/download/v1.2.0/Keel-1.2.0.dmg.sha256")
        let hash = String(repeating: "aB", count: 32)
        XCTAssertEqual(R.parseChecksum(hash + "  Keel-1.2.0.dmg\n"), hash.lowercased())
        XCTAssertEqual(R.parseChecksum(hash), hash.lowercased())
        XCTAssertNil(R.parseChecksum(""))
        XCTAssertNil(R.parseChecksum("not-a-hash  Keel.dmg"))
        XCTAssertNil(R.parseChecksum(String(repeating: "a", count: 63)))
        XCTAssertNil(R.parseChecksum(String(repeating: "g", count: 64)))
    }

    func testTheRequirementNamesTheTeamAndBundleIdAndRefusesOddTeamIds() {
        XCTAssertEqual(R.requirement(teamID: "AB12CD34EF"),
                       "anchor apple generic and identifier \"app.keel.mac\" and certificate leaf[subject.OU] = \"AB12CD34EF\"")
        XCTAssertNil(R.requirement(teamID: "AB12\" or true"), "never put into the text")
        XCTAssertNil(R.requirement(teamID: "SHORT"))
        XCTAssertNil(R.requirement(teamID: ""))
    }

    func testTheNewCopyMustBeTheOfferedVersionAndNewer() {
        XCTAssertTrue(R.isExpectedVersion("1.2.0", offered: "1.2.0", running: "1.0.2"))
        XCTAssertFalse(R.isExpectedVersion("1.1.0", offered: "1.2.0", running: "1.0.2"), "not the offered one")
        XCTAssertFalse(R.isExpectedVersion("1.0.2", offered: "1.0.2", running: "1.0.2"), "not newer")
        XCTAssertFalse(R.isExpectedVersion(nil, offered: "1.2.0", running: "1.0.2"))
        XCTAssertFalse(R.isExpectedVersion("x", offered: "1.2.0", running: "1.0.2"))
    }

    func testTheStagingFolderIsNextToTheAppAndRecognisedAtLaunch() {
        XCTAssertEqual(R.stagingFolder(appPath: "/Applications/Keel.app", id: "abc"), "/Applications/.keel-update-abc")
        XCTAssertEqual(R.stagingFolder(appPath: "/Applications/Keel.app/", id: "abc"), "/Applications/.keel-update-abc")
        XCTAssertTrue(R.isStagingFolderName(".keel-update-abc"))
        XCTAssertFalse(R.isStagingFolderName(".keel-update-"))
        XCTAssertFalse(R.isStagingFolderName("Keel.app"))
        XCTAssertFalse(R.isStagingFolderName(".keel-update-a/b"))
    }

    func testTheSwapScriptWaitsMovesAsideAndPutsTheOldCopyBackOnFailure() throws {
        let s = R.swapScript
        XCTAssertTrue(s.hasPrefix("#!/bin/sh\n"))
        XCTAssertTrue(s.contains("kill -0 \"$pid\""))
        XCTAssertTrue(s.contains("mv \"$app\" \"$old\""))
        XCTAssertTrue(s.contains("mv \"$new\" \"$app\""))
        XCTAssertTrue(s.contains("mv \"$old\" \"$app\""), "the old copy goes back when the new one cannot move in")
        XCTAssertEqual(s.components(separatedBy: "rm -rf").count, 2, "one delete: the staging folder, after a good swap")
    }

    /// The script, run for real with a fake app and a stand-in for `open`.
    func testTheSwapScriptSwapsTheCopies() throws {
        let fm = FileManager.default
        let root = NSTemporaryDirectory() + "keel-swap-" + UUID().uuidString
        defer { try? fm.removeItem(atPath: root) }
        let app = root + "/Applications/Keel.app"
        let stage = root + "/Applications/.keel-update-1"
        let newApp = stage + "/Keel.app"
        let bin = root + "/bin"
        for dir in [app, newApp, bin] { try fm.createDirectory(atPath: dir, withIntermediateDirectories: true) }
        try "old".write(toFile: app + "/v", atomically: true, encoding: .utf8)
        try "new".write(toFile: newApp + "/v", atomically: true, encoding: .utf8)
        try "#!/bin/sh\necho \"$1\" > \"\(root)/opened\"\n".write(toFile: bin + "/open", atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin + "/open")
        let script = root + "/swap.sh"
        try R.swapScript.write(toFile: script, atomically: true, encoding: .utf8)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        // A pid that is not running: the script goes on at once.
        process.arguments = [script, "999999", app, newApp, stage]
        process.environment = ["PATH": bin + ":/usr/bin:/bin"]
        try process.run()
        process.waitUntilExit()

        XCTAssertEqual(process.terminationStatus, 0)
        XCTAssertEqual(try String(contentsOfFile: app + "/v", encoding: .utf8), "new")
        XCTAssertFalse(fm.fileExists(atPath: stage), "the old copy and the folder are gone")
        XCTAssertEqual(try String(contentsOfFile: root + "/opened", encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines), app)
    }

    func testTheWords() {
        XCTAssertEqual(UpdateInstallText.status(.idle), nil)
        XCTAssertEqual(UpdateInstallText.status(.downloading(fraction: nil)), "Downloading\u{2026}")
        XCTAssertEqual(UpdateInstallText.status(.downloading(fraction: 0.426)), "Downloading\u{2026} 42%")
        XCTAssertEqual(UpdateInstallText.status(.downloading(fraction: 1.7)), "Downloading\u{2026} 100%")
        XCTAssertEqual(UpdateInstallText.status(.checking), "Checking the update\u{2026}")
        XCTAssertTrue(UpdateInstallText.status(.failed(.signature))?.contains("nothing was changed") ?? false)
        XCTAssertTrue(UpdateInstallState.downloading(fraction: nil).isBusy)
        XCTAssertFalse(UpdateInstallState.failed(.download).isBusy)
        XCTAssertNil(UpdateInstallText.blockerLine(.notSigned), "an ad hoc copy just shows Download, as before")
        XCTAssertEqual(UpdateInstallText.blockerLine(.notInstalled), "Move Keel to Applications to update it in place.")
    }
}
