// PowerInfo.swift
// Layer: KeelCore / Awake / services.
// Reads battery level, AC power and thermal state using IOKit's power-source API (IOPS*).
import Foundation
import IOKit.ps

public struct PowerState: Equatable {
    public var onAC: Bool
    public var batteryPercent: Int?
    /// 0 nominal, 1 fair, 2 serious, 3 critical.
    public var thermal: Int

    public init(onAC: Bool, batteryPercent: Int?, thermal: Int) {
        self.onAC = onAC
        self.batteryPercent = batteryPercent
        self.thermal = thermal
    }
}

public protocol PowerSampling {
    func read() -> PowerState
}

public final class PowerInfo: PowerSampling {
    public init() {}

    public func read() -> PowerState {
        var onAC = true               // desktops have no battery: treat as plugged in
        var percent: Int?

        // IOPSCopyPowerSourcesInfo returns a "snapshot" object; the list of sources is read from it.
        // The "Copy" functions return retained objects, hence takeRetainedValue().
        // Local optional variables keep this compiling whether the SDK imports these results as
        // implicitly-unwrapped optionals or as plain values.
        let infoRef: Unmanaged<CFTypeRef>? = IOPSCopyPowerSourcesInfo()
        if let snapshot = infoRef?.takeRetainedValue() {
            let listRef: Unmanaged<CFArray>? = IOPSCopyPowerSourcesList(snapshot)
            // CFArray -> NSArray is toll-free; mapping each element to AnyObject avoids relying on
            // optional bridging casts.
            var sources: [AnyObject] = []
            if let list = listRef?.takeRetainedValue() {
                sources = (list as NSArray).map { $0 as AnyObject }
            }
            for source in sources {
                // "Get" functions return unretained objects, hence takeUnretainedValue().
                let descRef: Unmanaged<CFDictionary>? = IOPSGetPowerSourceDescription(snapshot, source)
                guard let description = descRef?.takeUnretainedValue() as? [String: Any] else { continue }
                // Only the internal battery matters (an external UPS would also show up here).
                guard (description["Type"] as? String) == "InternalBattery" else { continue }

                let current = description["Current Capacity"] as? Int
                let maxCapacity = description["Max Capacity"] as? Int
                if let current = current, let maxCapacity = maxCapacity, maxCapacity > 0 {
                    percent = Int((Double(current) / Double(maxCapacity) * 100).rounded())
                }
                if let state = description["Power Source State"] as? String {
                    onAC = (state == "AC Power")
                }
                break
            }
        }
        return PowerState(onAC: onAC, batteryPercent: percent,
                          thermal: ProcessInfo.processInfo.thermalState.rawValue)
    }
}
