// Shell.swift
// Layer: KeelCore / Core / services.
// Runs a command and captures its standard output, with a timeout. Used for git.
// Never uses a shell: arguments are passed as an array, so there is no quoting to get wrong.
// The timeout is firm: SIGTERM at the limit, SIGKILL a second later, and the caller is released
// within two seconds after that even if a helper process keeps the output pipe open.
import Foundation

public struct ShellResult {
    public var exitCode: Int32
    public var stdout: String
    public var timedOut: Bool

    public var ok: Bool { exitCode == 0 && !timedOut }
    /// Standard output with surrounding whitespace removed.
    public var trimmed: String { stdout.trimmingCharacters(in: .whitespacesAndNewlines) }
}

public enum Shell {
    /// A tiny thread-safe boolean (the timeout runs on another thread).
    private final class Flag {
        private let lock = NSLock()
        private var value = false
        func set() { lock.lock(); value = true; lock.unlock() }
        func get() -> Bool { lock.lock(); defer { lock.unlock() }; return value }
    }

    /// What has been read from the child so far (filled on a background queue, read here).
    private final class OutputBuffer {
        private let lock = NSLock()
        private var data = Data()
        func append(_ chunk: Data) { lock.lock(); data.append(chunk); lock.unlock() }
        func snapshot() -> Data { lock.lock(); defer { lock.unlock() }; return data }
    }

    /// - environment: extra variables for the child, added over Keel's own (the Accounts feature
    ///   runs `codex login status` with CODEX_HOME and PATH set). Empty by default.
    /// - mergeStderr: true to read the child's error output together with its normal output
    ///   (`codex login status` prints its answer there). False by default: errors are dropped.
    /// - unsetting: variables of Keel's own environment the child must NOT get (`claude auth status` for the
    ///   default account runs without CLAUDE_CONFIG_DIR, as a terminal of that account would). Applied after
    ///   `environment`. Empty by default.
    public static func run(executable: String, args: [String], cwd: String? = nil,
                           timeout: TimeInterval = 20,
                           environment: [String: String] = [:],
                           mergeStderr: Bool = false,
                           unsetting: [String] = []) -> ShellResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = args
        if let cwd = cwd { process.currentDirectoryURL = URL(fileURLWithPath: cwd) }

        // GIT_TERMINAL_PROMPT=0: never wait for a password.
        // GIT_OPTIONAL_LOCKS=0: `git status` must not refresh (write) the index while we only look.
        var env = ProcessInfo.processInfo.environment
        env["GIT_TERMINAL_PROMPT"] = "0"
        env["GIT_OPTIONAL_LOCKS"] = "0"
        for (key, value) in environment { env[key] = value }
        for key in unsetting { env.removeValue(forKey: key) }
        process.environment = env

        let pipe = Pipe()
        process.standardOutput = pipe
        if mergeStderr {
            process.standardError = pipe
        } else {
            process.standardError = FileHandle.nullDevice
        }
        process.standardInput = FileHandle.nullDevice

        // The child's output is read as it arrives and its exit is reported by a handler, so this
        // function can stop waiting on its own. (It used to wait for the pipe to close: a command
        // that started a helper which kept the pipe open could then block a serial queue for good.)
        let buffer = OutputBuffer()
        let outputEnded = DispatchSemaphore(value: 0)
        let exited = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in exited.signal() }

        do {
            try process.run()
        } catch {
            return ShellResult(exitCode: -1, stdout: "", timedOut: false)
        }
        let pid = process.processIdentifier
        // True when the child leads a process group of its own: then a hard stop reaches its helpers.
        let leadsOwnGroup = getpgid(pid) == pid

        let reader = pipe.fileHandleForReading
        reader.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil   // end of output
                outputEnded.signal()
            } else {
                buffer.append(chunk)
            }
        }

        // Too slow: ask it to stop (SIGTERM); a second later, if it is still there, force it (SIGKILL).
        // The timer holds the process only weakly: a cancelled DispatchWorkItem keeps its closure until
        // its deadline, and a strong capture would keep every finished Process, its pipe and its
        // environment alive for the whole timeout (hundreds of them during a workspace scan).
        let timedOut = Flag()
        let box = WeakProcess(process)
        let killer = DispatchWorkItem {
            guard let running = box.process, running.isRunning else { return }
            timedOut.set()
            running.terminate()
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1) {
                // Gone means run(...) has returned and already cleaned up: the pid may be reused by now.
                guard let still = box.process else { return }
                if still.isRunning { kill(pid, SIGKILL) }
                if leadsOwnGroup { kill(-pid, SIGKILL) }
            }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: killer)

        // Wait for the end of the output, then for the exit, but never longer than the timeout plus
        // the two seconds the forced stop needs.
        let deadline = DispatchTime.now() + timeout + 2
        let outputResult = outputEnded.wait(timeout: deadline)
        reader.readabilityHandler = nil
        if outputResult == .timedOut { timedOut.set() }   // output cut short: a helper kept the pipe open
        let exitResult = exited.wait(timeout: max(deadline, DispatchTime.now() + 1))
        killer.cancel()

        var exitCode: Int32 = -1
        if exitResult == .success {
            exitCode = process.terminationStatus
        } else {
            // Still running after all of that: make sure it does not stay behind.
            timedOut.set()
            kill(pid, SIGKILL)
            if leadsOwnGroup { kill(-pid, SIGKILL) }
        }

        return ShellResult(exitCode: exitCode,
                           stdout: String(decoding: buffer.snapshot(), as: UTF8.self),
                           timedOut: timedOut.get())
    }

    /// Starts a program and does not wait for it: no input, no output, never read, never killed by Keel. It
    /// keeps running if Keel quits or crashes (a child is not stopped with its parent). Used for the freeze
    /// watchdog only. Returns false when the program could not be started.
    @discardableResult
    public static func startDetached(executable: String, args: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = args
        process.currentDirectoryURL = URL(fileURLWithPath: "/")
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

    /// `git -C <dir> <args...>`, with repo-configured programs switched off.
    /// Keel runs git in the background in every repo it finds. A repo's own .git/config can name
    /// programs git should run: an fsmonitor daemon, hooks, and (when `log.showSignature` is on)
    /// the `gpg.program` that verifies signatures in `git log`. Keel turns those off so that
    /// looking at a repo, for example one unpacked from a downloaded zip, does not run them.
    /// Clean/smudge FILTERS (`filter.<name>.clean`) cannot be switched off this way; the worktree
    /// scan avoids them instead (see GitFilterRules and WorktreeService).
    /// `submodule.recurse=false` keeps commands from descending into submodules, whose own config
    /// Keel has not checked; `status` is also run with `--ignore-submodules=all`
    /// (GitFilterRules.statusArguments), so no git process starts inside a submodule.
    public static let safeGitConfig = ["-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null",
                                       "-c", "log.showSignature=false", "-c", "submodule.recurse=false"]

    /// Keel's git calls never need the network: `GIT_NO_LAZY_FETCH` stops a partial (treeless or
    /// blobless) clone from fetching missing objects during `git log`, and `GIT_TERMINAL_PROMPT=0`
    /// keeps git from ever waiting on a password prompt.
    public static let gitEnvironment = ["GIT_NO_LAZY_FETCH": "1", "GIT_TERMINAL_PROMPT": "0"]

    public static func git(_ dir: String, _ args: [String], timeout: TimeInterval = 20) -> ShellResult {
        run(executable: "/usr/bin/git", args: safeGitConfig + ["-C", dir] + args, timeout: timeout,
            environment: gitEnvironment)
    }
}

/// A weak reference to a running Process, for timers that must not keep it alive.
private final class WeakProcess {
    weak var process: Process?
    init(_ process: Process) { self.process = process }
}
