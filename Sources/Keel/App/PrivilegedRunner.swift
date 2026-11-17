// PrivilegedRunner.swift
// Layer: App (AppKit glue; it needs only Foundation).
// Runs ONE shell command as root through AppleScript's `do shell script ... with administrator
// privileges`, which makes macOS show its own password prompt. Used only by lid-closed mode, and only
// with text built by KeelCore's LidModeCommand (the constant root script with validated numbers and
// one validated path, or the constant restore command). This file never builds a command.
//
//  - The AppleScript runs in a child `/usr/bin/osascript` process, not in Keel. NSAppleScript is only
//    safe on the main thread, and there it would freeze the panel while the password dialog is open.
//  - The child gets a CLEAN environment (a fixed PATH and a few harmless paths). `do shell script`
//    starts its root shell with the environment of its parent, so Keel's own environment (SHELLOPTS,
//    PS4, BASH_FUNC_* ...) must never reach it. LidModeCommand.build adds `env -i` as the second guard.
//  - One command at a time, and no queue and no timer: the wait for the password is open-ended and
//    holds nothing. `cancel()` ends the child, which closes the dialog; the completion then answers
//    `.cancelled`.
//  - Cancelling the prompt is AppleScript error -128. A script that exits with status 5 (a watchdog is
//    already running) is `.busy`. Anything else is `.failed(code:message:)` with a fixed message: the
//    command text is never logged or returned.
//  - The prompt text is passed with `with prompt`. If this macOS does not accept that clause, osascript
//    reports a syntax error (-2740 or -2741) before anything runs, and the same command is run again
//    without it.
import Foundation
import KeelCore

enum PrivilegedRunner {

    /// The running osascript while a prompt is open. Main thread only.
    private static var current: Process?
    /// True after `cancel()` until the child has ended, so a killed child is answered `.cancelled`.
    /// Main thread only.
    private static var cancelRequested = false

    /// Starts the prompt. `completion` is called exactly once, on the main thread, and never before this
    /// function returns.
    static func run(command: String, prompt: String, completion: @escaping (Result<Void, AdminError>) -> Void) {
        dispatchPrecondition(condition: .onQueue(.main))
        if current != nil {
            DispatchQueue.main.async { completion(.failure(.busy)) }
            return
        }
        guard let withPrompt = LidModeCommand.appleScript(command: command, prompt: prompt),
              let withoutPrompt = LidModeCommand.appleScript(command: command, prompt: nil)
        else {
            DispatchQueue.main.async {
                completion(.failure(.failed(code: -1, message: "The command was not accepted")))
            }
            return
        }
        cancelRequested = false
        start(source: withPrompt, fallback: withoutPrompt, completion: completion)
    }

    /// Ends the running osascript (the password dialog closes). Nothing happens when none is running.
    static func cancel() {
        if !Thread.isMainThread {
            DispatchQueue.main.async { PrivilegedRunner.cancel() }
            return
        }
        guard let process = current else { return }
        cancelRequested = true
        process.terminate()
    }

    // MARK: - Running one script

    private static func start(source: String, fallback: String?,
                              completion: @escaping (Result<Void, AdminError>) -> Void) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", source]
        process.environment = cleanEnvironment()
        process.currentDirectoryURL = URL(fileURLWithPath: "/")
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        let errorPipe = Pipe()
        process.standardError = errorPipe
        let buffer = ErrorBuffer()
        errorPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
            } else {
                buffer.append(data)
            }
        }
        process.terminationHandler = { finished in
            let status = finished.terminationStatus
            let signalled = finished.terminationReason == .uncaughtSignal
            // The handler runs on a background queue. Wait a moment so the last bytes of stderr arrive,
            // then finish on the main thread.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                errorPipe.fileHandleForReading.readabilityHandler = nil
                PrivilegedRunner.current = nil
                let wasCancelled = PrivilegedRunner.cancelRequested
                PrivilegedRunner.cancelRequested = false
                let code = LidModeCommand.appleScriptErrorNumber(fromStderr: buffer.text)
                if status != 0, !wasCancelled, let again = fallback, code == -2741 || code == -2740 {
                    // This macOS did not accept `with prompt`: nothing ran, so run it again without.
                    PrivilegedRunner.start(source: again, fallback: nil, completion: completion)
                    return
                }
                completion(PrivilegedRunner.result(status: status, signalled: signalled,
                                                   cancelled: wasCancelled, code: code))
            }
        }
        do {
            try process.run()
            current = process
        } catch {
            errorPipe.fileHandleForReading.readabilityHandler = nil
            DispatchQueue.main.async {
                completion(.failure(.failed(code: -1, message: "osascript could not start")))
            }
        }
    }

    /// Maps how osascript ended to the answer. The message is fixed text, never the command or stderr.
    private static func result(status: Int32, signalled: Bool, cancelled: Bool, code: Int?) -> Result<Void, AdminError> {
        if status == 0 && !signalled { return .success(()) }
        if cancelled || code == -128 { return .failure(.cancelled) }
        if code == 5 { return .failure(.busy) }
        return .failure(.failed(code: code ?? Int(status), message: "osascript ended with status \(status)"))
    }

    /// What the child runs with: a fixed PATH, the home and temporary folders the system gave this
    /// process, and the user's text-encoding hint (so a non-ASCII home folder in the command reaches the
    /// script as typed). Nothing else is passed on.
    private static func cleanEnvironment() -> [String: String] {
        var env: [String: String] = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "HOME": NSHomeDirectory()]
        let temporary = NSTemporaryDirectory()
        if temporary.hasPrefix("/") { env["TMPDIR"] = temporary }
        if let encoding = ProcessInfo.processInfo.environment["__CF_USER_TEXT_ENCODING"],
           !encoding.isEmpty, encoding.allSatisfy({ $0.isHexDigit || $0 == "x" || $0 == ":" }) {
            env["__CF_USER_TEXT_ENCODING"] = encoding
        }
        return env
    }
}

/// The text osascript writes to stderr, collected from a background queue. The first 16 KB only.
private final class ErrorBuffer {
    private let lock = NSLock()
    private var data = Data()

    func append(_ chunk: Data) {
        lock.lock()
        if data.count < 16_384 { data.append(chunk) }
        lock.unlock()
    }

    var text: String {
        lock.lock()
        let copy = data
        lock.unlock()
        return String(data: copy, encoding: .utf8) ?? ""
    }
}
