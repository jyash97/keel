// StopPlan.swift
// Layer: KeelCore / Memory / rules (pure).
// Decides WHICH processes may be stopped and whether a pid still belongs to the process the user
// confirmed. The process table is passed in as a closure, so tests can fake it.
// Rules: never zombies, never protected processes, never Keel itself, never pid <= 1, and always
// re-check pid + start time + owner + name right before a signal (pids get reused).
import Foundation

/// What the OS says about a pid right now.
public struct ProcIdentity: Equatable {
    public var startSec: UInt64
    public var uid: UInt32
    public var name: String

    public init(startSec: UInt64, uid: UInt32, name: String) {
        self.startSec = startSec
        self.uid = uid
        self.name = name
    }
}

public enum StopPlan {
    /// The targets Keel is allowed to offer for stopping.
    public static func stoppable(_ targets: [StopTarget], ownPid: Int32) -> [StopTarget] {
        targets.filter { $0.pid > 1 && $0.pid != ownPid && !$0.isZombie && $0.protectedReason == nil }
    }

    /// True when `current` is still the process the user confirmed.
    public static func isSameProcess(_ target: StopTarget, current: ProcIdentity?, myUid: UInt32) -> Bool {
        guard let current = current else { return false }
        return current.startSec == target.startSec && current.uid == myUid && current.name == target.name
    }

    /// The stoppable targets that are still the same process (the ones that get SIGTERM / SIGKILL).
    public static func verified(_ targets: [StopTarget], ownPid: Int32, myUid: UInt32,
                                lookup: (Int32) -> ProcIdentity?) -> [StopTarget] {
        stoppable(targets, ownPid: ownPid).filter {
            isSameProcess($0, current: lookup($0.pid), myUid: myUid)
        }
    }

    /// Targets that were asked to quit but are still running as the same process.
    public static func survivors(of sent: [StopTarget], myUid: UInt32,
                                 lookup: (Int32) -> ProcIdentity?) -> [StopTarget] {
        sent.filter { isSameProcess($0, current: lookup($0.pid), myUid: myUid) }
    }

    /// "Stopped 5 · freed 1.2 GB" (the byte text is formatted by the caller).
    public static func resultText(stopped: Int, freedText: String) -> String {
        "Stopped \(stopped) · freed \(freedText)"
    }

    /// "2 didn't stop. Force quit?"
    public static func survivorTitle(count: Int) -> String {
        count == 1 ? "1 didn't stop. Force quit?" : "\(count) didn't stop. Force quit?"
    }
}
