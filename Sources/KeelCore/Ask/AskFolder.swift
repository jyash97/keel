// AskFolder.swift
// Layer: KeelCore / Ask / services (file IO).
// Keel's side of the ask folder (`<Application Support>/Keel/ask`, owner-only), where `keel-ask.sh` and Keel
// talk to each other through tiny files:
//   .alive         Keel's heartbeat (unix seconds, Keel's pid); the script only waits while it is fresh
//   <id>.json      one permission request, written by the script (see AskRules for the format)
//   <id>.answer    Keel's answer: the single word allow, deny or terminal
// Rules, all in this file:
//   - Keel writes only `.alive` and `<id>.answer`, only inside this folder, and an id that is not 1 to 40 of
//     0-9a-f never becomes a path.
//   - Every write goes to a hidden temp file (0600) that is renamed over the real name, so the script never
//     reads half a file.
//   - Requests hold commands and file names, so they are deleted as soon as they are answered, and a sweep
//     deletes whatever a killed script left behind (a request older than ten minutes, an answer older than a
//     minute, temp files, files that are not requests). The whole folder is deleted at launch, at quit and when
//     the setting is turned off. Nothing here is ever logged.
// Call it from ONE queue (AppModel uses `askRuntime.queue`).
import Darwin
import Foundation

public final class AskFolder {
    /// A request file older than this is a leftover of a killed script (the longest wait is 540 s).
    static let staleRequestSeconds: TimeInterval = 600

    private let paths: Paths
    private let fm = FileManager.default

    public init(paths: Paths = .standard) {
        self.paths = paths
    }

    // MARK: - The script

    /// Writes keel-ask.sh next to the other scripts (0755). Throws IntegrationError.writeFailed.
    public static func installScript(paths: Paths) throws {
        do {
            try paths.ensureSupportDirs()
            let path = paths.askScript
            try KeelScripts.askScript.write(toFile: path, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        } catch {
            throw IntegrationError.writeFailed(error.localizedDescription)
        }
    }

    // MARK: - The folder and the heartbeat

    /// Creates the folder (0700) when it is missing. False when it cannot be made.
    @discardableResult
    public func ensureFolder() -> Bool {
        do {
            try fm.createDirectory(atPath: paths.askDir, withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
            try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: paths.askDir)
            return true
        } catch {
            return false
        }
    }

    /// Rewrites the heartbeat: "<unix seconds>\n<pid>\n". Called on every tick while the setting is on.
    @discardableResult
    public func touchHeartbeat(now: Date, pid: Int32) -> Bool {
        guard ensureFolder() else { return false }
        let text = "\(Int(now.timeIntervalSince1970))\n\(pid)\n"
        return writeAtomically(Data(text.utf8), temp: paths.askDir + "/.alive.tmp", target: paths.askHeartbeatFile)
    }

    public func removeHeartbeat() {
        try? fm.removeItem(atPath: paths.askHeartbeatFile)
    }

    // MARK: - Requests

    /// Every readable request in the folder (the live ones and the ones nobody has dropped yet; the caller
    /// filters with `AskRules.live`). Also does the sweep described at the top.
    public func readRequests(now: Date) -> [AskRequest] {
        guard let names = try? fm.contentsOfDirectory(atPath: paths.askDir) else { return [] }
        var requests: [AskRequest] = []
        for name in names {
            let path = paths.askDir + "/" + name
            let age = fileAge(path, now: now)
            if name.hasPrefix(".") {
                if name != ".alive", age > 60 { try? fm.removeItem(atPath: path) }   // an old temp file
                continue
            }
            if name.hasSuffix(".answer") {
                if age > AskRules.answerLifetimeSeconds { try? fm.removeItem(atPath: path) }
                continue
            }
            guard name.hasSuffix(".json") else {
                if age > 60 { try? fm.removeItem(atPath: path) }
                continue
            }
            let id = String(name.dropLast(".json".count))
            // A link, folder or pipe is never a request (only the script writes here, and it writes plain files), and
            // reading a pipe could wait for ever: deleted unread.
            if age > AskFolder.staleRequestSeconds || !AskRules.isValidId(id) || !isRegularFile(path) {
                try? fm.removeItem(atPath: path)
                continue
            }
            guard fileSize(path) <= 512 * 1024, let data = fm.contents(atPath: path) else { continue }
            if let request = AskRules.parse(data: data, fileId: id, now: now) {
                requests.append(request)
            } else if age > 30 {
                try? fm.removeItem(atPath: path)   // not a request, and not being written any more
            }
        }
        return requests
    }

    // MARK: - Answers

    /// Writes `<id>.answer` (0600, atomic). False when the id is not a request id or the file could not be written.
    @discardableResult
    public func writeAnswer(_ answer: AskAnswer, forId id: String) -> Bool {
        guard AskRules.isValidId(id) else { return false }
        let data = Data((answer.rawValue + "\n").utf8)
        return writeAtomically(data, temp: paths.askDir + "/." + id + ".answer.tmp",
                               target: paths.askDir + "/" + id + ".answer")
    }

    /// Deletes a request's file (the script has its answer, or the request is over).
    public func removeRequest(id: String) {
        guard AskRules.isValidId(id) else { return }
        try? fm.removeItem(atPath: paths.askDir + "/" + id + ".json")
    }

    // MARK: - Clearing

    /// Deletes everything in the folder (at launch and at quit). The folder stays.
    public func removeAll() {
        for name in (try? fm.contentsOfDirectory(atPath: paths.askDir)) ?? [] {
            try? fm.removeItem(atPath: paths.askDir + "/" + name)
        }
    }

    /// Deletes the folder too (the setting was turned off).
    public func removeEverything() {
        removeAll()
        try? fm.removeItem(atPath: paths.askDir)
    }

    /// The names of the files in the folder now (for tests and checks), sorted. Hidden files are left out.
    public func currentNames() -> [String] {
        ((try? fm.contentsOfDirectory(atPath: paths.askDir)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
    }

    // MARK: - Private

    private func writeAtomically(_ data: Data, temp: String, target: String) -> Bool {
        guard fm.createFile(atPath: temp, contents: data, attributes: [.posixPermissions: 0o600]) else { return false }
        // rename(2) replaces the old file in one step.
        if Darwin.rename(temp, target) != 0 {
            try? fm.removeItem(atPath: temp)
            return false
        }
        return true
    }

    private func fileAge(_ path: String, now: Date) -> TimeInterval {
        guard let modified = (try? fm.attributesOfItem(atPath: path))?[.modificationDate] as? Date else { return 0 }
        return now.timeIntervalSince(modified)
    }

    /// True for a plain file; false for a link (never followed), a folder or a pipe.
    private func isRegularFile(_ path: String) -> Bool {
        ((try? fm.attributesOfItem(atPath: path))?[.type] as? FileAttributeType) == .typeRegular
    }

    private func fileSize(_ path: String) -> Int {
        ((try? fm.attributesOfItem(atPath: path))?[.size] as? NSNumber)?.intValue ?? 0
    }
}
