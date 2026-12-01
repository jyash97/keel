// AccountDiscovery.swift
// Layer: KeelCore / Accounts (service: looks at folders, creates two empty ones).
// The disk side of the account rules in AccountRules:
//   - `migrate`: first run, Claude profiles → accounts (the pairing rule asks this file whether
//     ~/.codex-<x> exists);
//   - `codexFolders`: the Codex folders the user can pick when changing an account's pairing;
//   - `createFolders`: "Add account", after the confirm card. It creates the two EMPTY folders
//     `~/.claude-<slug>` and `~/.codex-<slug>` (mode 0700, because logins end up in them). It never
//     deletes or changes a folder, and it refuses any path that is not a dot-folder in your home.
import Foundation

public struct AccountDiscovery {
    private let paths: Paths

    public init(paths: Paths = .standard) {
        self.paths = paths
    }

    // MARK: - Looking

    public func folderExists(_ path: String) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }

    /// Accounts for the Claude profiles found on this Mac (first run only).
    public func migrate(profiles: [ClaudeProfile]) -> [Account] {
        AccountRules.migrate(profiles: profiles, home: paths.home, codexFolderExists: { self.folderExists($0) })
    }

    /// Files and folders Codex creates in its home. A `~/.codex-*` folder without any of them
    /// probably belongs to another tool and is not offered.
    private static let codexMarkers = ["auth.json", "config.toml", "sessions", "history.jsonl", "AGENTS.md"]

    /// ~/.codex (when it exists) and every ~/.codex-* folder that looks like a Codex home, sorted.
    public func codexFolders() -> [String] {
        var result: [String] = []
        if folderExists(paths.defaultCodexDir) { result.append(paths.defaultCodexDir) }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: paths.home)) ?? []
        for name in names.sorted() where name.hasPrefix(".codex-") {
            let path = paths.home + "/" + name
            guard folderExists(path) else { continue }
            let looksRight = AccountDiscovery.codexMarkers.contains { marker in
                FileManager.default.fileExists(atPath: path + "/" + marker)
            }
            if looksRight { result.append(path) }
        }
        return result
    }

    // MARK: - Creating (after the confirm card)

    /// True for `<home>/.<name>`: one hidden folder directly in the home folder, not "~/.", "~/.." or
    /// anything deeper. Pure (no disk).
    static func isHiddenFolderInHome(_ path: String, home: String) -> Bool {
        guard !home.isEmpty, path.hasPrefix(home + "/.") else { return false }
        let name = String(path.dropFirst(home.count + 1))
        return name != "." && name != ".." && !name.contains("/")
    }

    /// Before CODEX_HOME is written or exported for an account (the active-account files, "Open terminal",
    /// launchctl): if its Codex folder is gone, make it again, empty, with mode 0700, so `codex login` has a
    /// place to write and Codex does not fail on a missing CODEX_HOME. Only a hidden folder directly in the home
    /// folder (the same check as Add account); ~/.codex is never made (it is not exported). Returns true when the
    /// folder was made now (the caller says "sign in to Codex" once), false when it existed or is not Keel's to make.
    @discardableResult
    public func recreateMissingCodexFolder(_ path: String?) -> Bool {
        guard let folder = path, !folder.isEmpty else { return false }
        let clean = ProfileDiscovery.normalize(folder)
        if ProfileDiscovery.matchKey(clean) == ProfileDiscovery.matchKey(paths.defaultCodexDir) { return false }
        guard AccountDiscovery.isHiddenFolderInHome(clean, home: paths.home) else { return false }
        // Something already there (a folder, a file, a link) is never touched.
        if FileManager.default.fileExists(atPath: clean) { return false }
        var isLink = false
        if let attributes = try? FileManager.default.attributesOfItem(atPath: clean),
           attributes[.type] as? FileAttributeType == .typeSymbolicLink { isLink = true }
        if isLink { return false }   // a dangling link: not Keel's to replace
        do {
            try FileManager.default.createDirectory(atPath: clean, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
            return true
        } catch {
            return false
        }
    }

    /// Creates the folders the proposal says are new. Existing folders are never touched.
    public func createFolders(for proposal: AccountProposal) throws {
        var toCreate: [String] = []
        if proposal.createClaudeDir { toCreate.append(proposal.claudeDir) }
        if proposal.createCodexHome { toCreate.append(proposal.codexHome) }
        let fm = FileManager.default
        for path in toCreate {
            // Defence in depth: only a dot-folder directly inside the home folder ("." and ".." are not
            // folders of their own: "~/.." is the folder above home).
            guard AccountDiscovery.isHiddenFolderInHome(path, home: paths.home) else {
                throw AccountError.foldersFailed("\(path) is not a hidden folder in your home folder")
            }
            do {
                try fm.createDirectory(atPath: path, withIntermediateDirectories: false,
                                       attributes: [.posixPermissions: 0o700])
            } catch {
                throw AccountError.foldersFailed(error.localizedDescription)
            }
        }
    }
}
