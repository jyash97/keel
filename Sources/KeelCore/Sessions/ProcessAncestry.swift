// ProcessAncestry.swift
// Layer: KeelCore / Sessions / services.
// Finds which GUI app (Terminal, iTerm, Cursor ...) owns a command-line process by walking up the
// parent chain until a process lives inside an ".app" bundle. The AppKit layer then activates it.
import Darwin
import Foundation

public enum ProcessAncestry {
    /// Path like "/Applications/iTerm.app", or nil if no ancestor (within 32 hops) is an app.
    public static func owningAppBundlePath(of pid: Int32) -> String? {
        var current = pid
        var hops = 0
        while current > 1 && hops < 32 {
            let path = Libproc.path(current)
            if let range = path.range(of: ".app/") {
                return String(path[path.startIndex..<range.lowerBound]) + ".app"
            }
            // sysctl, not proc_pidinfo: the chain passes through root-owned /usr/bin/login, which
            // proc_pidinfo refuses to describe. That used to stop the walk before reaching Terminal.
            guard let parent = Libproc.parentPid(current) else { return nil }
            current = parent
            hops += 1
        }
        return nil
    }
}
