// MemoryMonitor.swift
// Layer: KeelCore / Memory / services.
// Reads system memory numbers from the Mach kernel (host_statistics64) and sysctl.
import Darwin
import Foundation

public protocol MemorySampling {
    func sample() -> MemorySnapshot
}

public final class MemoryMonitor: MemorySampling {
    /// The Mach port for "this computer". Looked up once and reused.
    private static let host: mach_port_t = mach_host_self()

    public init() {}

    public func sample() -> MemorySnapshot {
        let total = ProcessInfo.processInfo.physicalMemory
        let page = UInt64(vm_kernel_page_size)

        // host_statistics64 fills a vm_statistics64 struct. The API wants a pointer to
        // integer_t and a count of how many integer_t values fit, hence the rebinding.
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(MemoryMonitor.host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard status == KERN_SUCCESS else {
            var empty = MemorySnapshot.empty
            empty.total = total
            empty.pressure = readPressure()
            return empty
        }

        let internalPages = UInt64(stats.internal_page_count)
        let purgeable = UInt64(stats.purgeable_count)
        let appPages = internalPages > purgeable ? internalPages - purgeable : 0

        return MemorySnapshot(
            total: total,
            app: appPages * page,
            wired: UInt64(stats.wire_count) * page,
            compressed: UInt64(stats.compressor_page_count) * page,
            cached: (UInt64(stats.external_page_count) + purgeable) * page,
            swapUsed: readSwapUsed(),
            pressure: readPressure())
    }

    /// Swap in use, from the "vm.swapusage" sysctl.
    private func readSwapUsed() -> UInt64 {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return 0 }
        return usage.xsu_used
    }

    /// Kernel memory pressure level: 1 normal, 2 warning, 4 critical.
    private func readPressure() -> Pressure {
        var level: Int32 = 1
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else { return .normal }
        return Pressure.fromKernelLevel(level)
    }
}
