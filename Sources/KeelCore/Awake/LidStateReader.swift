// LidStateReader.swift
// Layer: KeelCore / Awake / services.
// Reads whether the lid of a MacBook is closed: IOKit's `AppleClamshellState` property of the
// IOPMrootDomain service. Read-only, no admin rights, nothing leaves the Mac. A Mac without a lid has no
// such property, so it reads as nil ("no answer"), never as closed.
import Foundation
import IOKit

public protocol LidStateReading {
    /// true: closed, false: open, nil: not readable (a desktop, or the registry did not answer).
    func isLidClosed() -> Bool?
}

public final class ClamshellReader: LidStateReading {
    public init() {}

    public func isLidClosed() -> Bool? {
        // kIOMainPortDefault exists from macOS 12; Keel needs macOS 13.
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard let property = IORegistryEntryCreateCFProperty(service, "AppleClamshellState" as CFString,
                                                             kCFAllocatorDefault, 0) else { return nil }
        let value = property.takeRetainedValue()
        guard CFGetTypeID(value) == CFBooleanGetTypeID() else { return nil }
        return (value as? NSNumber)?.boolValue
    }
}
