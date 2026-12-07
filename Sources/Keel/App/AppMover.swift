// AppMover.swift
// Layer: App (AppKit and the file system). "Move Keel to Applications?" (owner's decision 7): the IO behind the card.
// The decisions and the words are KeelCore's AppMoveRules; the card and its state are Settings/AppModel+AppMove.swift.
//
// The usual way a Mac app moves itself (as LetsMove and others do): find the copy the person opened (for a copy macOS
// translocated, ask Security where the original is), put it in Applications, check it, take the download quarantine
// off that copy (or macOS would translocate it again and Open at login would still not work), open it as a new
// instance and quit this one. The new copy also asks this one to quit at launch (AppDelegate), so only one runs.
//
// What happens to the person's files, and nothing else:
//   - From Downloads: a plain move, one rename(2) of the app bundle the person opened. Nothing is copied and deleted;
//     if the rename cannot work (another disk), Keel copies instead and the download stays.
//   - From a disk image (or anywhere else): ditto into a hidden name next to the destination, check it, then rename it
//     into place. The original is never touched. A half-made copy is Keel's own and is removed.
//   - An older Keel already in Applications: only after the person said Replace, and it goes to the Trash (it can be
//     put back). If anything fails after that, it is moved back from the Trash.
// Runs on the action queue, never on the main thread (ditto of a 15 MB bundle takes a moment).
import AppKit
import Darwin
import Security
import KeelCore

/// A failed move, with a sentence for the card.
struct AppMoveFailure: LocalizedError {
    let reason: String
    var errorDescription: String? { reason }
}

enum AppMover {

    /// SecTranslocateCreateOriginalPathForURL's C signature (declared at type level, not inside the function).
    private typealias OriginalPath = @convention(c) (CFURL, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFURL>?

    // MARK: - Reading where Keel is

    /// For a copy macOS translocated, where the person's own copy is (Security's SecTranslocate call, looked up at run
    /// time as other apps do: it is not in Swift's view of the SDK). nil when not translocated or not known.
    static func originalPath(ofTranslocated url: URL) -> String? {
        guard LoginItemRules.isTranslocated(path: url.path),
              let handle = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_LAZY),
              let symbol = dlsym(handle, "SecTranslocateCreateOriginalPathForURL") else { return nil }
        let function = unsafeBitCast(symbol, to: OriginalPath.self)
        guard let result = function(url as CFURL, nil) else { return nil }
        let path = (result.takeRetainedValue() as URL).path
        return FileManager.default.fileExists(atPath: path) ? path : nil
    }

    /// What the volume of `path` says about writing (a disk image is read-only); nil when unknown.
    static func volumeIsReadOnly(_ path: String) -> Bool? {
        (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly
    }

    static func applicationsWritable() -> Bool {
        FileManager.default.isWritableFile(atPath: "/Applications")
    }

    /// ~/Applications counts only when it is there already (Keel does not make folders in the home folder).
    static func userApplicationsWritable(home: String) -> Bool {
        guard !home.isEmpty else { return false }
        var isDir: ObjCBool = false
        let path = home + "/Applications"
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
            && FileManager.default.isWritableFile(atPath: path)
    }

    /// The short version of the Keel at `path` ("1.0.0"), nil when it cannot be read.
    static func version(at path: String) -> String? {
        let info = NSDictionary(contentsOfFile: path + "/Contents/Info.plist") as? [String: Any]
        return info?["CFBundleShortVersionString"] as? String
    }

    /// True when another running Keel is the one at `path` (it cannot be replaced while it runs).
    static func isRunning(at path: String) -> Bool {
        let me = ProcessInfo.processInfo.processIdentifier
        return NSWorkspace.shared.runningApplications.contains { app in
            app.processIdentifier != me && app.bundleURL?.standardizedFileURL.path == path
        }
    }

    // MARK: - Moving

    /// Puts Keel in Applications by `plan` and returns where it is now. `replacing`: the person said Replace, so a
    /// Keel already there goes to the Trash first. Action queue.
    static func install(_ plan: AppMovePlan, replacing: Bool) throws -> String {
        let fm = FileManager.default
        let destination = plan.destination
        if fm.fileExists(atPath: destination) {
            guard replacing else { throw AppMoveFailure(reason: "Applications already has a Keel.") }
            if isRunning(at: destination) { throw AppMoveFailure(reason: AppMoveText.existingRunning) }
        }
        if plan.method == .move {
            if let moved = try moveInPlace(plan) { return moved }
            // Another disk: fall through to a copy; the download stays where it is.
        }
        return try copyIn(plan)
    }

    /// The plain move: one rename of the bundle the person opened. nil when the rename cannot cross to that disk (then
    /// the caller copies). An older Keel in the way is trashed first and put back if the rename fails.
    private static func moveInPlace(_ plan: AppMovePlan) throws -> String? {
        let destination = plan.destination
        let trashed = try trashIfThere(destination)
        if Darwin.rename(plan.source, destination) != 0 {
            let code = errno
            putBack(trashed, to: destination)
            if code == EXDEV { return nil }
            throw AppMoveFailure(reason: String(cString: strerror(code)))
        }
        removeQuarantine(destination)
        if let problem = problem(with: destination) {
            // The person's own bundle: back where it was, and the older copy back from the Trash.
            _ = Darwin.rename(destination, plan.source)
            putBack(trashed, to: destination)
            throw AppMoveFailure(reason: problem)
        }
        return destination
    }

    /// The copy: ditto into a hidden name next to the destination, checked, then renamed into place.
    private static func copyIn(_ plan: AppMovePlan) throws -> String {
        let fm = FileManager.default
        let destination = plan.destination
        let temporary = plan.folder + "/.keel-moving-" + UUID().uuidString + ".app"
        func dropTemporary() { try? fm.removeItem(atPath: temporary) }   // Keel's own half-made copy
        guard run("/usr/bin/ditto", [plan.source, temporary]) else {
            dropTemporary()
            throw AppMoveFailure(reason: "The copy could not be made.")
        }
        removeQuarantine(temporary)
        if let problem = problem(with: temporary) {
            dropTemporary()
            throw AppMoveFailure(reason: problem)
        }
        let trashed: URL?
        do {
            trashed = try trashIfThere(destination)
        } catch {
            dropTemporary()
            throw error
        }
        if Darwin.rename(temporary, destination) != 0 {
            let reason = String(cString: strerror(errno))
            putBack(trashed, to: destination)
            dropTemporary()
            throw AppMoveFailure(reason: reason)
        }
        return destination
    }

    /// Moves what is at `path` to the Trash (where the person can put it back) and says where it went.
    private static func trashIfThere(_ path: String) throws -> URL? {
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        var result: NSURL?
        do {
            try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: &result)
        } catch {
            throw AppMoveFailure(reason: "The Keel in Applications could not go to the Trash: "
                                 + error.localizedDescription)
        }
        return result as URL?
    }

    private static func putBack(_ trashed: URL?, to path: String) {
        guard let trashed = trashed, !FileManager.default.fileExists(atPath: path) else { return }
        try? FileManager.default.moveItem(at: trashed, to: URL(fileURLWithPath: path))
    }

    /// The download mark on the copy in Applications comes off, so macOS opens it from there instead of from another
    /// temporary copy (the person opened this build already). Nothing else about the bundle changes.
    private static func removeQuarantine(_ path: String) {
        _ = run("/usr/bin/xattr", ["-d", "-r", "com.apple.quarantine", path])
    }

    /// Why the copy at `path` is not this Keel, or nil when it is: the same app id and versions, its program there,
    /// and a signature that checks out whenever this copy's does.
    static func problem(with path: String) -> String? {
        guard let info = NSDictionary(contentsOfFile: path + "/Contents/Info.plist") as? [String: Any] else {
            return "The copy in Applications could not be read."
        }
        let mine = Bundle.main.infoDictionary ?? [:]
        for key in ["CFBundleIdentifier", "CFBundleShortVersionString", "CFBundleVersion"] {
            if (info[key] as? String) != (mine[key] as? String) { return "The copy in Applications is not this Keel." }
        }
        guard let program = info["CFBundleExecutable"] as? String,
              FileManager.default.isExecutableFile(atPath: path + "/Contents/MacOS/" + program) else {
            return "The copy in Applications is incomplete."
        }
        if signatureChecksOut(Bundle.main.bundleURL.path) && !signatureChecksOut(path) {
            return "The copy in Applications does not match this one."
        }
        return nil
    }

    private static func signatureChecksOut(_ path: String) -> Bool {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, SecCSFlags(), &code) == errSecSuccess,
              let staticCode = code else { return false }
        return SecStaticCodeCheckValidity(staticCode, SecCSFlags(), nil) == errSecSuccess
    }

    /// Runs a system tool and waits; true when it ended with 0.
    private static func run(_ tool: String, _ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return false
        }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }

    // MARK: - Opening the copy

    /// Opens the Keel at `path` as a new instance (it has the same app id as this one, so without that macOS would
    /// only bring this one forward) with `AppMoveRules.movedArgument`. `done` (main thread): true when it started.
    static func open(_ path: String, done: @escaping (Bool) -> Void) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.arguments = [AppMoveRules.movedArgument]
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: configuration) { app, error in
            DispatchQueue.main.async { done(app != nil && error == nil) }
        }
    }
}
