// CodexCommandProbe.swift
// Layer: KeelCore / Codex / services (reads process environments through sysctl; work queue only).
// For the processes below a Codex session or a Codex background service, reads TWO environment
// variables and the folder, once per process:
//   CODEX_THREAD_ID      the conversation the process belongs to
//   CODEX_TOOL_CALL_ID   the tool call that started it
// Codex puts them in the environment of every command it starts (checked against the Codex source,
// `protocol/src/shell_environment.rs`). CodexCommandRules uses them to tell whether the command of a
// waiting call is running.
//
// Privacy and cost:
//   - Only these two names are kept from the environment (ProcArgsParser `keepEnv`); the arguments
//     the same call returns are dropped on the spot, and the values are cut to 80 characters.
//   - It runs only for processes below a Codex session or service, only while some Codex session has a
//     call waiting that could be an approval (the caller asks no earlier), and reads at most 64 NEW
//     processes per tick. A process is read once (kept by pid + start time) and forgotten when it ends.
//   - A read that fails is not kept: it says `readOK: false` and is tried again next time.
import Foundation

public final class CodexCommandProbe {
    /// The only environment variables looked at.
    public static let envKeys: Set<String> = ["CODEX_THREAD_ID", "CODEX_TOOL_CALL_ID"]
    /// The most processes read per tick.
    public static let maxReadsPerTick = 64
    /// The longest id kept (the rollout side cuts ids at the same length).
    static let maxValueLength = 80

    /// What a read of one process gave: the two values and the folder.
    struct Reading {
        var env: [String: String]
        var cwd: String?
    }

    private let reader: (Int32) -> Reading?
    private var cache: [ProcKey: CodexProbedProc] = [:]
    private var readsThisTick = 0

    /// Reads the real processes.
    public convenience init() {
        self.init(reader: { pid in
            guard let bytes = Libproc.rawArgs(pid),
                  let parsed = ProcArgsParser.parse(bytes: bytes, keepEnv: CodexCommandProbe.envKeys) else { return nil }
            return CodexCommandProbe.Reading(env: parsed.env, cwd: Libproc.cwd(pid))
        })
    }

    /// Tests pass the readings in.
    init(reader: @escaping (Int32) -> Reading?) {
        self.reader = reader
    }

    /// Call once at the start of every tick: the read budget starts again.
    public func beginTick() {
        readsThisTick = 0
    }

    /// What is known about each process, in the order given. A process not read yet is read now (while
    /// the tick's budget lasts); one beyond the budget, or one that cannot be read, comes back with
    /// `readOK: false`, which the rules treat as "cannot tell".
    public func probe(_ keys: [ProcKey]) -> [CodexProbedProc] {
        var out: [CodexProbedProc] = []
        out.reserveCapacity(keys.count)
        for key in keys {
            if let hit = cache[key] {
                out.append(hit)
                continue
            }
            if readsThisTick >= Self.maxReadsPerTick {
                out.append(CodexProbedProc(key: key, threadId: nil, toolCallId: nil, cwd: nil, readOK: false))
                continue
            }
            readsThisTick += 1
            guard let reading = reader(key.pid) else {
                out.append(CodexProbedProc(key: key, threadId: nil, toolCallId: nil, cwd: nil, readOK: false))
                continue
            }
            let probed = CodexProbedProc(key: key, threadId: Self.value(reading.env["CODEX_THREAD_ID"]),
                                         toolCallId: Self.value(reading.env["CODEX_TOOL_CALL_ID"]),
                                         cwd: reading.cwd, readOK: true)
            cache[key] = probed
            out.append(probed)
        }
        return out
    }

    /// Forgets processes that are gone.
    public func prune(alive: Set<ProcKey>) {
        cache = cache.filter { alive.contains($0.key) }
    }

    /// Number of processes remembered (tests check that dead ones are dropped).
    public var trackedCount: Int { cache.count }

    private static func value(_ raw: String?) -> String? {
        guard let text = raw, !text.isEmpty else { return nil }
        return text.count > maxValueLength ? String(text.prefix(maxValueLength)) : text
    }
}
