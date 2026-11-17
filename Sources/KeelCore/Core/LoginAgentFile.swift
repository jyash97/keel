// LoginAgentFile.swift
// Layer: KeelCore / Core / services.
// The fallback for Open at login: one small launch agent file in ~/Library/LaunchAgents, written only
// when macOS refuses the login item, and removed when the item is turned off (or the system takes it).
// It runs `/usr/bin/open -a <Keel.app>` at the next login. Takes Paths, so tests use a temporary home.
import Foundation

public struct LoginAgentFile {
    private let paths: Paths

    public init(paths: Paths = .standard) {
        self.paths = paths
    }

    public var path: String { paths.loginAgentFile }

    public var isInstalled: Bool { FileManager.default.fileExists(atPath: paths.loginAgentFile) }

    /// Writes the file (atomically, 0644, creating ~/Library/LaunchAgents when it is missing). Writing it
    /// again with a new app path replaces the old text.
    public func install(bundlePath: String) throws {
        let data = try LoginItemRules.agentPlistData(bundlePath: bundlePath)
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
