// LoginAgentFile.swift
// Layer: KeelCore / Core / services.
// The launch agent behind Open at login: one small file in ~/Library/LaunchAgents. It runs
// `/usr/bin/open -b app.keel.mac` at the next login, so it does not care where Keel is or which build it is.
// An ad-hoc build uses it as the way to open at login; a Developer ID build only when macOS refuses the login
// item. Removed when Open at login is turned off. Takes Paths, so tests use a temporary home.
import Foundation

public struct LoginAgentFile {
    private let paths: Paths

    public init(paths: Paths = .standard) {
        self.paths = paths
    }

    public var path: String { paths.loginAgentFile }

    public var isInstalled: Bool { FileManager.default.fileExists(atPath: paths.loginAgentFile) }

    /// Missing, current (today's command for this bundle id) or stale (an older file, written again on repair).
    public func state(bundleId: String) -> LoginAgentState {
        LoginItemRules.agentState(data: FileManager.default.contents(atPath: paths.loginAgentFile), bundleId: bundleId)
    }

    /// Writes the file (atomically, 0644, creating ~/Library/LaunchAgents when it is missing). Writing it
    /// again replaces the old text.
    public func install(bundleId: String) throws {
        let data = try LoginItemRules.agentPlistData(bundleId: bundleId)
        try FileManager.default.createDirectory(atPath: paths.loginAgentDir, withIntermediateDirectories: true)
        try data.write(to: URL(fileURLWithPath: paths.loginAgentFile), options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: paths.loginAgentFile)
    }

    /// Deletes the file. Nothing to do (and no error) when it is not there.
    public func remove() throws {
        guard isInstalled else { return }
        try FileManager.default.removeItem(atPath: paths.loginAgentFile)
    }
}
