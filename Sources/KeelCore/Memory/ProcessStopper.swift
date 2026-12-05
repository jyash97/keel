// ProcessStopper.swift
// Layer: KeelCore / Memory / services.
// Sends signals to processes the user confirmed: SIGTERM first, then a separate Force quit.
//   1. terminate(): SIGTERM only (a polite "please quit").
//   2. The app waits 3 seconds, then asks survivors(): who is still running as the SAME process?
//   3. If any survived, the user can press "Force quit": forceKill() sends SIGKILL.
// Before EVERY signal the process is re-verified (pid + start time + owner + name), because the OS
// reuses pids and we must never signal an unrelated program. The decisions live in StopPlan.
// These calls are quick (no waiting inside), but run them off the main thread anyway.
import Darwin
import Foundation

public protocol ProcessStopping {
    /// Verifies each target and sends SIGTERM. Returns the targets that were actually signalled.
    func terminate(_ targets: [StopTarget]) -> [StopTarget]
    /// Which of the signalled targets are still alive and still the same process.
    func survivors(of sent: [StopTarget]) -> [StopTarget]
    /// Verifies each target again and sends SIGKILL. Returns the targets that were signalled.
    func forceKill(_ targets: [StopTarget]) -> [StopTarget]
}

public final class ProcessStopper: ProcessStopping {
    public init() {}

    public func terminate(_ targets: [StopTarget]) -> [StopTarget] {
        send(targets, SIGTERM)
    }

    public func forceKill(_ targets: [StopTarget]) -> [StopTarget] {
        send(targets, SIGKILL)
    }

    public func survivors(of sent: [StopTarget]) -> [StopTarget] {
        StopPlan.survivors(of: sent, myUid: getuid(), lookup: ProcessStopper.identity)
    }

    private func send(_ targets: [StopTarget], _ sig: Int32) -> [StopTarget] {
        let verified = StopPlan.verified(targets, ownPid: getpid(), myUid: getuid(), lookup: ProcessStopper.identity)
        var signalled: [StopTarget] = []
        for target in verified {
            // Re-check immediately before each signal: another stop may have taken a moment.
            if StopPlan.isSameProcess(target, current: ProcessStopper.identity(target.pid), myUid: getuid()),
               kill(target.pid, sig) == 0 {
                signalled.append(target)
            }
        }
        return signalled
    }

    /// What the OS says about a pid now. nil when it is gone or only a zombie (already dead).
    static func identity(_ pid: Int32) -> ProcIdentity? {
        guard let info = Libproc.bsdInfo(pid), !info.isZombie else { return nil }
        return ProcIdentity(startSec: info.startSec, uid: info.uid, name: info.name)
    }
}
