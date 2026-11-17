// FreezeSnapshotReader.swift
// Layer: KeelCore / Memory / services (libproc).
// Reads the process table for `FreezeRules.select`, only while a freeze stretch is on (so never in a quiet
// tick). One cheap call per process for pid, parent, start time, owner and state; then, for the processes
// BELOW a working session only, the program path and (for shells and programs that could be an MCP server
// or an agent) the arguments, to classify them with the same `ProcessClassifier` the process scan uses.
// The result per process is cached by (pid, start time, name), so the 1 MB argument buffer is not
// allocated again on every tick. Arguments are classified and dropped; nothing is kept but the verdict.
// Not thread safe: call it from one queue (AppModel uses the work queue).
import Darwin
import Foundation

public final class FreezeSnapshotReader {
    /// What was worked out once for a process.
    private struct Facts {
        var startSec: UInt64
        var name: String
        var path: String
        var kind: ProcKind
        var isKeelScript: Bool
    }

    private var cache: [pid_t: Facts] = [:]

    public init() {}

    /// The processes below `roots` (the working sessions), plus the roots themselves so that
    /// `FreezeRules.select` can check their identity.
    public func snapshot(roots: [ProcKey]) -> [FreezeProc] {
        if roots.isEmpty {
            cache = [:]
            return []
        }
        var infos: [pid_t: Libproc.BSDInfo] = [:]
        var parentOf: [Int32: Int32] = [:]
        for pid in Libproc.listPids() {
            guard let bsd = Libproc.bsdInfo(pid) else { continue }
            infos[pid] = bsd
            parentOf[pid] = bsd.ppid
        }
        let rootPids = roots.map { $0.pid }
        let below = FreezeRules.descendantPids(of: rootPids, parentOf: parentOf)
        let myUid = getuid()

        var out: [FreezeProc] = []
        var alive = Set<pid_t>()
        for pid in below {
            guard let bsd = infos[pid] else { continue }
            var path = ""
            var kind = ProcKind.other
            var isKeelScript = false
            // Only our own, live processes are read further: others are excluded by owner anyway.
            if bsd.uid == myUid, !bsd.isZombie {
                let facts = factsFor(pid: pid, bsd: bsd)
                path = facts.path
                kind = facts.kind
                isKeelScript = facts.isKeelScript
                alive.insert(pid)
            }
            out.append(FreezeProc(pid: pid, ppid: bsd.ppid, startSec: bsd.startSec, uid: bsd.uid, name: bsd.name,
                                  path: path, kind: kind, isKeelScript: isKeelScript, isZombie: bsd.isZombie,
                                  isStopped: bsd.isStopped))
        }
        // The roots themselves, only to confirm "same pid, same start time" (not classified).
        for root in roots where !below.contains(root.pid) {
            guard let bsd = infos[root.pid] else { continue }
            out.append(FreezeProc(pid: root.pid, ppid: bsd.ppid, startSec: bsd.startSec, uid: bsd.uid,
                                  name: bsd.name, isZombie: bsd.isZombie, isStopped: bsd.isStopped))
        }
        cache = cache.filter { alive.contains($0.key) }
        return out
    }

    private func factsFor(pid: pid_t, bsd: Libproc.BSDInfo) -> Facts {
        if let cached = cache[pid], cached.startSec == bsd.startSec, cached.name == bsd.name { return cached }
        let path = Libproc.path(pid)
        var args: [String] = []
        if ProcessClassifier.isArgsCandidate(name: bsd.name, path: path) || FreezeRules.isShell(name: bsd.name),
           let bytes = Libproc.rawArgs(pid),
           let parsed = ProcArgsParser.parse(bytes: bytes) {
            args = parsed.args
        }
        let facts = Facts(startSec: bsd.startSec, name: bsd.name, path: path,
                          kind: ProcessClassifier.classify(name: bsd.name, path: path, args: args),
                          isKeelScript: FreezeRules.isKeelScript(name: bsd.name, args: args))
        cache[pid] = facts
        return facts
    }
}
