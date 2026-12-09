// UpdateInstaller.swift
// Layer: Features / Updates (services: network, files, processes, Security framework).
// The work behind "Update now" (the rules and words are KeelCore UpdateInstallRules). Runs on a background queue,
// never on main; `prepare` blocks until the new copy is ready next to the app, or fails having changed nothing but
// its own staging folder (which it deletes).
//
//   1. download the disk image and its .sha256 into the staging folder next to the app (URLSession download task:
//      https only, only GitHub's release hosts, redirects checked, at most 300 MB, progress reported)
//   2. compare the SHA-256
//   3. mount the image read-only and hidden (hdiutil), copy Keel.app out with ditto, unmount
//   4. check the copy: signed by this copy's Team ID with Keel's bundle id, valid for every file, the offered version
// `finish` then starts the swap script (it outlives Keel) and the app quits.
// What is sent: two GETs to GitHub, for the release's two files. Nothing about the Mac or the person.
import Foundation
import CryptoKit
import Security
import KeelCore

final class UpdateInstaller {

    struct Prepared {
        let appPath: String
        let newAppPath: String
        let stagingFolder: String
    }

    // MARK: - This copy

    /// This copy's Team ID; nil when it is ad hoc signed (no Developer ID) or unsigned.
    static func runningTeamID() -> String? {
        var selfCode: SecCode?
        guard SecCodeCopySelf(SecCSFlags(), &selfCode) == errSecSuccess, let code = selfCode else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, SecCSFlags(), &staticCode) == errSecSuccess, let sc = staticCode else {
            return nil
        }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(sc, SecCSFlags(rawValue: UInt32(kSecCSSigningInformation)), &info)
                == errSecSuccess,
              let dict = info as? [String: Any] else { return nil }
        return dict[kSecCodeInfoTeamIdentifier as String] as? String
    }

    /// Where this copy runs from ("/Applications/Keel.app").
    static var appPath: String { Bundle.main.bundleURL.standardizedFileURL.path }

    /// True when the folder that holds the app, and the app itself, can be written.
    static func folderWritable(appPath: String) -> Bool {
        let parent = (appPath as NSString).deletingLastPathComponent
        let fm = FileManager.default
        return fm.isWritableFile(atPath: parent) && fm.isWritableFile(atPath: appPath)
    }

    /// Deletes staging folders an update left behind (an update that never finished). Only folders named by
    /// `UpdateInstallRules.stagingFolder`, directly next to the app.
    static func removeLeftovers(appPath: String) {
        let parent = (appPath as NSString).deletingLastPathComponent
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: parent) else { return }
        for name in names where UpdateInstallRules.isStagingFolderName(name) {
            try? fm.removeItem(atPath: (parent as NSString).appendingPathComponent(name))
        }
    }

    // MARK: - Prepare

    /// Downloads and checks the update. `progress` is called (on any queue) with the download's fraction, or nil when
    /// its size is unknown, and with `.checking` once the download is done.
    static func prepare(_ info: UpdateInfo, runningVersion: String, teamID: String,
                        progress: @escaping (UpdateInstallState) -> Void) -> Result<Prepared, UpdateInstallFailure> {
        let app = appPath
        guard let requirementText = UpdateInstallRules.requirement(teamID: teamID),
              let checksumURL = UpdateInstallRules.checksumURL(for: info.url) else { return .failure(.signature) }
        let stage = UpdateInstallRules.stagingFolder(appPath: app, id: UUID().uuidString)
        let fm = FileManager.default
        do {
            try fm.createDirectory(atPath: stage, withIntermediateDirectories: false)
        } catch {
            return .failure(.copy)
        }
        func fail(_ failure: UpdateInstallFailure) -> Result<Prepared, UpdateInstallFailure> {
            try? fm.removeItem(atPath: stage)
            return .failure(failure)
        }

        // 1. The two files.
        let dmg = (stage as NSString).appendingPathComponent("Keel.dmg")
        let sum = (stage as NSString).appendingPathComponent("Keel.dmg.sha256")
        progress(.downloading(fraction: nil))
        guard Download.file(checksumURL, to: sum, maxBytes: UpdateInstallRules.maxChecksumBytes, progress: nil),
              Download.file(info.url, to: dmg, maxBytes: UpdateInstallRules.maxDiskImageBytes,
                            progress: { progress(.downloading(fraction: $0)) }) else { return fail(.download) }
        progress(.checking)

        // 2. The checksum.
        guard let text = try? String(contentsOfFile: sum, encoding: .utf8),
              let expected = UpdateInstallRules.parseChecksum(text),
              let actual = sha256(ofFile: dmg), actual == expected else { return fail(.checksum) }

        // 3. Keel.app out of the image.
        let mount = (stage as NSString).appendingPathComponent("mnt")
        let newApp = (stage as NSString).appendingPathComponent("Keel.app")
        guard (try? fm.createDirectory(atPath: mount, withIntermediateDirectories: false)) != nil,
              run("/usr/bin/hdiutil", ["attach", dmg, "-readonly", "-nobrowse", "-noautoopen",
                                       "-mountpoint", mount]) else { return fail(.diskImage) }
        let source = (mount as NSString).appendingPathComponent("Keel.app")
        // Read before the detach: once the image is unmounted, `source` is gone either way.
        let hasApp = fm.fileExists(atPath: source)
        let copied = hasApp && run("/usr/bin/ditto", [source, newApp])
        _ = run("/usr/bin/hdiutil", ["detach", mount, "-force"])
        try? fm.removeItem(atPath: dmg)
        guard copied else { return fail(hasApp ? .copy : .diskImage) }

        // 4. The new copy itself.
        guard isSigned(newApp, requirement: requirementText) else { return fail(.signature) }
        let bundle = Bundle(path: newApp)
        guard bundle?.bundleIdentifier == UpdateInstallRules.bundleID,
              UpdateInstallRules.isExpectedVersion(
                bundle?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
                offered: info.version, running: runningVersion) else { return fail(.version) }
        return .success(Prepared(appPath: app, newAppPath: newApp, stagingFolder: stage))
    }

    /// Starts the swap script, which waits for Keel to quit. True when it started; the caller then quits.
    static func finish(_ prepared: Prepared) -> Bool {
        let script = (prepared.stagingFolder as NSString).appendingPathComponent("swap.sh")
        do {
            try UpdateInstallRules.swapScript.write(toFile: script, atomically: true, encoding: .utf8)
        } catch {
            return false
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [script, String(ProcessInfo.processInfo.processIdentifier), prepared.appPath,
                             prepared.newAppPath, prepared.stagingFolder]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            return true
        } catch {
            return false
        }
    }

    /// Gives up the prepared copy (the person closed Settings, or starting the script failed).
    static func discard(_ prepared: Prepared) {
        try? FileManager.default.removeItem(atPath: prepared.stagingFolder)
    }

    // MARK: - Helpers

    /// True when the app at `path` meets `requirement` and its signature is valid for every file and architecture.
    private static func isSigned(_ path: String, requirement text: String) -> Bool {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, SecCSFlags(), &staticCode)
                == errSecSuccess, let code = staticCode else { return false }
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(text as CFString, SecCSFlags(), &requirement) == errSecSuccess,
              let req = requirement else { return false }
        let flags = SecCSFlags(rawValue: UInt32(kSecCSCheckAllArchitectures) | UInt32(kSecCSStrictValidate)
                                   | UInt32(kSecCSCheckNestedCode))
        return SecStaticCodeCheckValidityWithErrors(code, flags, req, nil) == errSecSuccess
    }

    /// The file's SHA-256 in lower-case hex, read in 1 MB pieces.
    private static func sha256(ofFile path: String) -> String? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = handle.readData(ofLength: 1 << 20)
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Runs a tool and waits (at most 2 minutes). True when it exited 0.
    private static func run(_ tool: String, _ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }
        do { try process.run() } catch { return false }
        if done.wait(timeout: .now() + 120) == .timedOut {
            process.terminate()
            return false
        }
        return process.terminationStatus == 0
    }
}

// MARK: - The download

/// One file over https from GitHub's release hosts, written to `path`. Blocks; never on main.
private enum Download {

    static func file(_ url: URL, to path: String, maxBytes: Int64, progress: ((Double?) -> Void)?) -> Bool {
        guard UpdateInstallRules.isAllowedDownloadHost(url) else { return false }
        let delegate = DownloadDelegate(destination: path, maxBytes: maxBytes, progress: progress)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 15 * 60
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.waitsForConnectivity = false
        configuration.httpAdditionalHeaders = ["User-Agent": "Keel", "Accept-Language": "en"]
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.httpShouldHandleCookies = false
        session.downloadTask(with: request).resume()
        if delegate.done.wait(timeout: .now() + 16 * 60) == .timedOut {
            session.invalidateAndCancel()
            return false
        }
        return delegate.succeeded
    }
}

private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate {
    let destination: String
    let maxBytes: Int64
    let progress: ((Double?) -> Void)?
    let done = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var ok = false
    private var finished = false

    var succeeded: Bool {
        lock.lock()
        defer { lock.unlock() }
        return ok
    }

    init(destination: String, maxBytes: Int64, progress: ((Double?) -> Void)?) {
        self.destination = destination
        self.maxBytes = maxBytes
        self.progress = progress
    }

    /// A redirect only to GitHub's release hosts, over https.
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(UpdateInstallRules.isAllowedDownloadHost(request.url) ? request : nil)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesWritten > maxBytes || totalBytesExpectedToWrite > maxBytes {
            downloadTask.cancel()
            return
        }
        if let report = progress {
            report(totalBytesExpectedToWrite > 0 ? Double(totalBytesWritten) / Double(totalBytesExpectedToWrite) : nil)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // The temporary file is gone once this returns: move it now.
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        let size = ((try? FileManager.default.attributesOfItem(atPath: location.path))?[.size] as? NSNumber)?
            .int64Value ?? 0
        var moved = false
        if status == 200, size > 0, size <= maxBytes {
            try? FileManager.default.removeItem(atPath: destination)
            moved = (try? FileManager.default.moveItem(at: location, to: URL(fileURLWithPath: destination))) != nil
        }
        lock.lock()
        ok = moved
        lock.unlock()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        if error != nil { ok = false }
        let first = !finished
        finished = true
        lock.unlock()
        if first { done.signal() }
    }
}
