// AskRuntime.swift
// Layer: Keel / Ask / glue. The moving parts of "Answer permission prompts in Keel" that are not rules:
// the folder service, its own serial queue, the watcher on the folder and the heartbeat. AppModel owns one.
// `AppModel+Ask.swift` decides what the requests mean; this file only reads the folder and says when.
//
// Threading: `queue`, `watcher`, `active` and `deliver` are touched on `queue` only (`deliver` is set once at
// launch, before the first tick). `known`, `answered`, `installed`, `codexRequestSeen`, `reconcileKey`, `heldNeeds`
// and `released` are main thread only.
import Foundation
import KeelCore

final class AskRuntime {
    static let installedKey = "askInstalled.v1"
    /// Saved: a permission request from Codex reached Keel since Keel last added its entry to a new Codex folder.
    static let codexRequestSeenKey = "askCodexRequestSeen.v1"

    let folder: AskFolder
    let queue = DispatchQueue(label: "app.keel.ask", qos: .userInitiated)
    private let dir: String

    // queue only
    private var watcher: DispatchSourceFileSystemObject?
    var active = false
    /// Called on `queue` with every read of the folder; AppModel hops to the main thread.
    var deliver: (([AskRequest], Date) -> Void)?

    // main thread only
    /// The requests that are on screen (id -> request with its session), to find what vanished and what is new.
    var known: [String: AskPending] = [:]
    /// Ids Keel answered, until their file is gone: the next read must not show them again.
    var answered = Set<String>()
    /// The folders the hook was added to ("claude:<dir>", "codex:<dir>"), saved so a folder that stops being
    /// Keel's can still be cleaned.
    var installed = Set<String>()
    /// True once a request from Codex reached Keel: Codex runs Keel's hook, so the person trusted it with `/hooks`
    /// and the hint about that step can go. False again when Keel adds its entry to a Codex folder it had none in.
    var codexRequestSeen = false
    var reconcileKey = "?"   // never equal to a real key, so the first tick reconciles
    /// Session key ("pid:start") -> the "needs you" event whose banner was held back because Keel was asking
    /// about that session (see `AskRules.sendsHeldNeedsYou`). Pruned to live sessions on every tick.
    var heldNeeds: [String: String] = [:]
    /// Session pids whose request ran out its wait unanswered (the script gave up): their held banner may go.
    var released = Set<Int32>()

    init(paths: Paths) {
        self.folder = AskFolder(paths: paths)
        self.dir = paths.askDir
    }

    // MARK: - On `queue`

    /// One heartbeat, the watcher if it is missing, and a read of the folder.
    func beat(now: Date) {
        guard active else { return }
        folder.touchHeartbeat(now: now, pid: ProcessInfo.processInfo.processIdentifier)
        if watcher == nil { startWatcher() }
        readNow()
    }

    func readNow() {
        guard active else { return }
        let now = Date()
        deliver?(folder.readRequests(now: now), now)
    }

    /// Stops watching, removes the heartbeat and refuses further beats (the setting is off, or Keel quits).
    func stop() {
        active = false
        watcher?.cancel()
        watcher = nil
        folder.removeHeartbeat()
    }

    private func startWatcher() {
        guard watcher == nil, folder.ensureFolder() else { return }
        let fd = open(dir, O_EVTONLY)
        guard fd >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .delete, .rename],
                                                                queue: queue)
        source.setEventHandler { [weak self, weak source] in
            guard let self = self else { return }
            if let source = source, !source.data.intersection([.delete, .rename]).isEmpty {
                // The folder itself went away (or was replaced): watch the new one on the next beat.
                source.cancel()
                self.watcher = nil
            }
            self.readNow()
        }
        source.setCancelHandler { close(fd) }
        watcher = source
        source.resume()
    }
}
