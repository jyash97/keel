// SocketInspector.swift
// Layer: KeelCore / Leftovers / services (raw libproc pointers live here).
// Answers one question about a process: "does it listen on a TCP port, and does anyone use it?"
// Uses libproc only (no lsof, no ps):
//   1. proc_pidinfo(PROC_PIDLISTFDS) lists the open file descriptors (an array of proc_fdinfo).
//   2. For each descriptor that is a socket, proc_pidfdinfo(PROC_PIDFDSOCKETINFO) returns a
//      socket_fdinfo with the TCP state and local port.
// Every failure returns nil, which the caller treats as "no port info". Only called for candidate
// dev-server processes and only every 4th scan, to keep CPU low.
import Darwin
import Foundation

enum SocketInspector {
    // TCP states from <sys/proc_info.h>. Written out as plain numbers (same values as TSI_S_*)
    // so the code does not depend on how Swift imports those macros.
    private static let stateListen: Int32 = 1       // TSI_S_LISTEN
    private static let stateEstablished: Int32 = 4  // TSI_S_ESTABLISHED
    /// Look at no more than this many descriptors, so a process with thousands never costs much.
    private static let maxDescriptors = 2048

    static func inspect(pid: pid_t) -> SocketSnapshot? {
        // Step 1: how many bytes of descriptor records are there? (Call with no buffer.)
        let bytesNeeded = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard bytesNeeded > 0 else { return nil }

        let recordSize = MemoryLayout<proc_fdinfo>.stride
        // A little spare room: descriptors may be opened between the two calls.
        let capacity = min(Int(bytesNeeded) / recordSize + 8, maxDescriptors)
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: capacity)
        let filledBytes = fds.withUnsafeMutableBytes { raw -> Int32 in
            proc_pidinfo(pid, PROC_PIDLISTFDS, 0, raw.baseAddress, Int32(raw.count))
        }
        guard filledBytes > 0 else { return nil }
        let count = min(Int(filledBytes) / recordSize, capacity)

        var listenPort: UInt16?
        var established = 0
        // Every port the process listens on, and the local port of each established socket: a connection
        // on a listening port is a client that connected to it.
        var listening = Set<UInt16>()
        var establishedPorts: [UInt16] = []
        let infoSize = Int32(MemoryLayout<socket_fdinfo>.size)

        for index in 0..<count {
            let fd = fds[index]
            // Only sockets (PROX_FDTYPE_SOCKET = 2); skip files, pipes, kqueues ...
            guard fd.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) else { continue }

            var info = socket_fdinfo()
            let written = proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &info, infoSize)
            guard written == infoSize else { continue }

            // soi_kind tells which member of the soi_proto union is valid; only read the TCP one for TCP.
            guard info.psi.soi_kind == Int32(SOCKINFO_TCP) else { continue }
            let tcp = info.psi.soi_proto.pri_tcp
            if tcp.tcpsi_state == stateListen {
                let port = SocketMath.port(fromNetworkOrder: tcp.tcpsi_ini.insi_lport)
                listening.insert(port)
                if listenPort == nil { listenPort = port }
            } else if tcp.tcpsi_state == stateEstablished {
                established += 1
                establishedPorts.append(SocketMath.port(fromNetworkOrder: tcp.tcpsi_ini.insi_lport))
            }
        }
        let inbound = establishedPorts.filter { listening.contains($0) }.count
        return SocketSnapshot(listenPort: listenPort, established: established, inbound: inbound)
    }
}
