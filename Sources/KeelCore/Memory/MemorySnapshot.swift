// MemorySnapshot.swift
// Layer: KeelCore / Memory / models (plain data, no behaviour).
// A point-in-time reading of system memory plus the OS "memory pressure" level.
import Foundation

/// The kernel's own judgement of how stressed memory is.
public enum Pressure: String, Equatable {
    case normal
    case warning
    case critical

    /// Human readable label shown in the UI.
    public var label: String {
        switch self {
        case .normal: return "Normal"
        case .warning: return "Getting tight"
        case .critical: return "Very tight"
        }
    }

    /// One plain sentence for a tooltip: "Memory is getting tight".
    public var sentence: String {
        switch self {
        case .normal: return "Memory is normal"
        case .warning: return "Memory is getting tight"
        case .critical: return "Memory is very tight"
        }
    }

    /// Maps the value of `kern.memorystatus_vm_pressure_level` (1 normal, 2 warning, 4 critical).
    public static func fromKernelLevel(_ level: Int32) -> Pressure {
        switch level {
        case 4: return .critical
        case 2: return .warning
        default: return .normal
        }
    }
}

public struct MemorySnapshot: Equatable {
    /// Installed RAM in bytes.
    public var total: UInt64
    /// Memory used by apps (anonymous pages minus purgeable).
    public var app: UInt64
    /// Memory the kernel pins; cannot be compressed or swapped.
    public var wired: UInt64
    /// Memory occupied by the compressor.
    public var compressed: UInt64
    /// File cache + purgeable pages; the system gives this back when needed.
    public var cached: UInt64
    /// Swap currently in use.
    public var swapUsed: UInt64
    public var pressure: Pressure

    /// "Used" the way Activity Monitor counts it: app + wired + compressed.
    public var used: UInt64 { app + wired + compressed }

    public init(total: UInt64, app: UInt64, wired: UInt64, compressed: UInt64,
                cached: UInt64, swapUsed: UInt64, pressure: Pressure) {
        self.total = total
        self.app = app
        self.wired = wired
        self.compressed = compressed
        self.cached = cached
        self.swapUsed = swapUsed
        self.pressure = pressure
    }

    /// Placeholder shown before the first sample arrives. It does not read the machine
    /// (models are plain data); `MemoryMonitor` fills the real total.
    public static var empty: MemorySnapshot {
        MemorySnapshot(total: 0, app: 0, wired: 0,
                       compressed: 0, cached: 0, swapUsed: 0, pressure: .normal)
    }
}
