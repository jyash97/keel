// AgentAwakeController.swift
// Layer: KeelCore / Awake / services.
// Holds or releases an IOKit power assertion. "PreventUserIdleSystemSleep" stops the Mac from
// going to sleep because of inactivity while the lid is open. Closing the lid still sleeps the
// Mac. Keeping it running with the lid closed is a separate, opt-in mode that asks for the admin
// password (see LidModeCommand); this assertion never changes any system setting.
import Foundation
import IOKit.pwr_mgt

public protocol AwakeHolding: AnyObject {
    var isHolding: Bool { get }
    func hold()
    func release()
}

public final class AgentAwakeController: AwakeHolding {
    private var assertionID: IOPMAssertionID = 0
    public private(set) var isHolding = false

    public init() {}

    /// Idempotent: calling twice does not create two assertions.
    public func hold() {
        guard !isHolding else { return }
        var id = IOPMAssertionID(0)
        let result = IOPMAssertionCreateWithName(
            "PreventUserIdleSystemSleep" as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Keel: AI agents are running" as CFString,
            &id)
        if result == kIOReturnSuccess {
            assertionID = id
            isHolding = true
        }
    }

    /// Idempotent. Also called when the app quits (the OS would also drop it with the process).
    public func release() {
        guard isHolding else { return }
        IOPMAssertionRelease(assertionID)
        assertionID = 0
        isHolding = false
    }

    deinit { release() }
}
