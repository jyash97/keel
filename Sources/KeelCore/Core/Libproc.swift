// Libproc.swift
// Layer: KeelCore / Core / services (low-level macOS wrappers).
// Thin, safe-to-call wrappers around the libproc and sysctl C APIs. Everything that touches raw
// pointers lives here so the rest of the code stays ordinary Swift. All functions return nil or
// empty values on failure instead of throwing, because processes can exit at any moment.
import Darwin
import Foundation

enum Libproc {

    /// Fields of `proc_bsdinfo` that Keel needs.
    struct BSDInfo {
        var uid: uid_t
        var ppid: pid_t
        /// Process start time in seconds since 1970; (pid, start time) uniquely identifies a process.
        var startSec: UInt64
        var name: String
        /// proc_bsdinfo.pbi_status. 5 (SZOMB) means zombie.
        var status: UInt32
        /// proc_bsdinfo.e_tdev: device number of the controlling terminal, or NODEV.
        var ttyDev: UInt32
        /// proc_bsdinfo.pbi_flags (PROC_FLAG_* from <sys/proc_info.h>).
        var flags: UInt32

        /// SZOMB from <sys/proc.h>. Written out so we do not depend on the macro being imported.
        var isZombie: Bool { status == 5 }
        /// SSTOP from <sys/proc.h>: stopped by a signal (SIGSTOP, Ctrl-Z). Written out for the same reason.
        var isStopped: Bool { status == 4 }
        /// NODEV is (dev_t)-1; dev_t is a 32-bit Int32 on macOS, e_tdev is uint32_t, so 0xFFFFFFFF.
        /// The kernel fills e_tdev from the session's terminal, and clears that terminal for the whole
        /// session when the session leader (a tab's login shell) exits (xnu kern_exit.c, proc_info.c).
        var hasTTY: Bool { ttyDev != UInt32.max }
        /// The controlling terminal's device number, nil without one. Every process of a terminal tab
        /// has the same one.
        var tty: UInt32? { hasTTY ? ttyDev : nil }
        /// PROC_FLAG_SLEADER (0x20): the process leads its own session (its session id is its pid). launchd
        /// starts its jobs that way; a command typed in a shell joins the shell's session instead.
        var isSessionLeader: Bool { flags & 0x20 != 0 }
    }

    // MARK: - Process list

    /// All process ids on the system.
    /// proc_listpids is called twice: first with no buffer to learn the size, then to fill it.
    static func listPids() -> [pid_t] {
        let bytesNeeded = proc_listpids(UInt32(PROC_ALL_PIDS), 0, nil, 0)
        guard bytesNeeded > 0 else { return [] }
        // A little spare room in case processes start between the two calls.
        let capacity = Int(bytesNeeded) / MemoryLayout<pid_t>.size + 64
        var pids = [pid_t](repeating: 0, count: capacity)
        let filledBytes = pids.withUnsafeMutableBytes { raw -> Int32 in
            proc_listpids(UInt32(PROC_ALL_PIDS), 0, raw.baseAddress, Int32(raw.count))
        }
        guard filledBytes > 0 else { return [] }
        let count = Int(filledBytes) / MemoryLayout<pid_t>.size
        return pids.prefix(count).filter { $0 > 0 }
    }

    // MARK: - Per-process info

    /// Owner, parent, start time and name of a process.
    static func bsdInfo(_ pid: pid_t) -> BSDInfo? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        // proc_pidinfo returns the number of bytes written; anything else means failure.
        let written = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size)
        guard written == size else { return nil }
        // pbi_name is the long name (up to 32 chars), pbi_comm the short one (up to 16 chars).
        var name = string(fromTuple: info.pbi_name)
        if name.isEmpty { name = string(fromTuple: info.pbi_comm) }
        return BSDInfo(uid: info.pbi_uid, ppid: pid_t(info.pbi_ppid), startSec: info.pbi_start_tvsec, name: name,
                       status: info.pbi_status, ttyDev: info.e_tdev, flags: info.pbi_flags)
    }

    /// Executable path of a process ("" when it cannot be read).
    static func path(_ pid: pid_t) -> String {
        var buffer = [CChar](repeating: 0, count: 4096) // PROC_PIDPATHINFO_MAXSIZE
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return "" }
        let bytes = buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// Memory footprint (what Activity Monitor calls "Memory") and total CPU time in mach ticks.
    static func usage(_ pid: pid_t) -> (footprint: UInt64, cpuTicks: UInt64)? {
        var info = rusage_info_v4()
        // proc_pid_rusage wants a pointer to an `rusage_info_t` (itself a pointer type), so the
        // struct pointer has to be re-interpreted ("rebound") before the call.
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        guard result == 0 else { return nil }
        return (info.ri_phys_footprint, info.ri_user_time + info.ri_system_time)
    }

    /// Current working directory of a process.
    static func cwd(_ pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        let written = proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size)
        guard written == size else { return nil }
        let path = string(fromTuple: info.pvi_cdir.vip_path)
        return path.isEmpty ? nil : path
    }

    // MARK: - Open files

    /// Look at no more than this many descriptors of one process.
    private static let maxOpenDescriptors = 2048

    /// The paths of the regular files a process has open, filtered by `accept` (which sees each
    /// path; only accepted ones are returned). Uses the same size-then-fill pattern as the socket
    /// check: proc_pidinfo(PROC_PIDLISTFDS) lists the descriptors, then proc_pidfdinfo(
    /// PROC_PIDFDVNODEPATHINFO) names each file descriptor's path. Empty when the process is gone
    /// or cannot be read. Costs one call per file descriptor, so call it rarely.
    static func openFilePaths(_ pid: pid_t, _ accept: (String) -> Bool) -> [String] {
        let bytesNeeded = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard bytesNeeded > 0 else { return [] }
        let recordSize = MemoryLayout<proc_fdinfo>.stride
        // A little spare room: descriptors may be opened between the two calls.
        let capacity = min(Int(bytesNeeded) / recordSize + 8, maxOpenDescriptors)
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: capacity)
        let filledBytes = fds.withUnsafeMutableBytes { raw -> Int32 in
            proc_pidinfo(pid, PROC_PIDLISTFDS, 0, raw.baseAddress, Int32(raw.count))
        }
        guard filledBytes > 0 else { return [] }
        let count = min(Int(filledBytes) / recordSize, capacity)

        var out: [String] = []
        let infoSize = Int32(MemoryLayout<vnode_fdinfowithpath>.size)
        for index in 0..<count {
            let fd = fds[index]
            // Only files (PROX_FDTYPE_VNODE = 1); skip sockets, pipes, kqueues ...
            guard fd.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) else { continue }
            var info = vnode_fdinfowithpath()
            let written = proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDVNODEPATHINFO, &info, infoSize)
            guard written == infoSize else { continue }
            let path = string(fromTuple: info.pvip.vip_path)
            if !path.isEmpty && accept(path) { out.append(path) }
        }
        return out
    }

    // MARK: - Arguments and environment (sysctl KERN_PROCARGS2)

    /// Maximum size of the argument buffer on this system (usually 1 MB). Read once.
    private static let argMax: Int = {
        var mib: [Int32] = [CTL_KERN, KERN_ARGMAX]
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctl(&mib, 2, &value, &size, nil, 0) == 0, value > 0 { return Int(value) }
        return 256 * 1024
    }()

    /// Room added to the asked-for size, so a normal read never fills its buffer to the last byte.
    private static let argsSlack = 1024

    /// Raw KERN_PROCARGS2 bytes for a process. See ProcArgsParser for the format.
    ///
    /// The kernel is asked for the size first (`sysctl` with no buffer reports the process's argument length plus
    /// the 4-byte argc), and only that much (plus `argsSlack`) is allocated, without zero-filling; before, every call
    /// allocated and zeroed `kern.argmax` (1 MB). The result is the same bytes as a read into a 1 MB buffer:
    /// - a read that returns more than the probe said (the process ran exec in between, or the kernel cut the
    ///   arguments to the buffer) is retried once into an `argMax` buffer;
    /// - a probe that fails (other than "no such process"), reports nothing, or reports `argMax` or more (it does for
    ///   some processes) goes straight to the `argMax` buffer, as every read did before;
    /// - a sized read that fails is retried once into the `argMax` buffer, so no read fails that used to work.
    /// The `argMax` buffer is not zero-filled either (untouched pages are never committed), and its used part is
    /// copied out so no 1 MB array outlives the call.
    static func rawArgs(_ pid: pid_t) -> [UInt8]? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var probed = 0
        if sysctl(&mib, 3, nil, &probed, nil, 0) != 0 {
            if errno == ESRCH { return nil }   // gone: the full read would fail the same way
            probed = 0
        }
        if probed > 0, probed < argMax {
            if let bytes = readArgs(pid, capacity: min(probed + argsSlack, argMax)), bytes.count <= probed {
                return bytes
            }
        }
        guard let bytes = readArgs(pid, capacity: argMax) else { return nil }
        return Array(bytes[...])   // a copy of just the used bytes: the 1 MB buffer is freed here
    }

    /// One KERN_PROCARGS2 read into an uninitialised buffer of `capacity` bytes; nil when the call fails or returns
    /// nothing. The array's count is the size the kernel reported.
    private static func readArgs(_ pid: pid_t, capacity: Int) -> [UInt8]? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var ok = false
        let bytes = [UInt8](unsafeUninitializedCapacity: capacity) { buffer, initialized in
            var size = capacity
            ok = sysctl(&mib, 3, buffer.baseAddress, &size, nil, 0) == 0 && size > 0
            initialized = ok ? min(size, capacity) : 0
        }
        return ok ? bytes : nil
    }

    // MARK: - Parent of any process (sysctl KERN_PROC_PID)

    /// Parent pid via sysctl, the call `ps` uses. Unlike proc_pidinfo it also works for processes
    /// owned by root, such as the /usr/bin/login that Terminal and iTerm put between the app and
    /// your shell. nil if the process is gone.
    static func parentPid(_ pid: pid_t) -> pid_t? {
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.size
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return info.kp_eproc.e_ppid
    }

    /// "/dev/ttys003" for a controlling-terminal device number, nil when there is none.
    static func ttyPath(_ dev: UInt32) -> String? {
        guard dev != UInt32.max else { return nil }
        guard let name = devname(dev_t(bitPattern: dev), mode_t(S_IFCHR)) else { return nil }
        let text = String(cString: name)
        return text.isEmpty || text == "??" ? nil : "/dev/" + text
    }

    // MARK: - Helpers

    /// Converts a fixed-size C char array (which Swift imports as a big tuple of Int8) into a
    /// String, stopping at the first NUL byte.
    static func string<T>(fromTuple tuple: T) -> String {
        withUnsafeBytes(of: tuple) { raw in
            String(decoding: raw.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
    }

    /// Mach time units -> nanoseconds. On Intel the factor is 1; on Apple silicon it is 125/3.
    private static let timebase: mach_timebase_info_data_t = {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        return info
    }()

    static func ticksToNanoseconds(_ ticks: UInt64) -> UInt64 {
        let denom = UInt64(max(timebase.denom, 1))
        return ticks * UInt64(timebase.numer) / denom
    }
}
