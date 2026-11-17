// CodexLoginStatus.swift
// Layer: KeelCore / Accounts (pure parsing, plus one small service that runs the official CLI).
// Settings → Accounts and the account dropdown say whether each Codex folder is logged in. Keel asks
// Codex itself, with the command Codex provides for that:
//
//     CODEX_HOME=<folder> codex login status        (3 second limit)
//
// and reads ONLY the state from its first line ("Logged in using ChatGPT", "Not logged in"). The
// line can name how you logged in or show a masked key, so it is parsed and thrown away: it is never
// stored, shown or logged. If the command is missing, fails or says something unexpected, Keel falls
// back to "Logged in" when `<folder>/auth.json` exists. That is an existence check only: Keel never
// opens, reads or copies auth.json (or any token file, or the Keychain).
import Foundation

public enum CodexLoginStatus {

    /// The state in the output of `codex login status`: the first line that says "logged in" or
    /// "not logged in" decides (a warning line printed before it is skipped). Anything else is unknown.
    public static func parse(_ output: String) -> CodexLoginState {
        for line in output.split(whereSeparator: { $0.isNewline }) {
            let lower = line.lowercased()
            if lower.contains("not logged in") { return .notLoggedIn }
            if lower.contains("logged in") { return .loggedIn }
        }
        return .unknown
    }

    /// When the command could not answer: "Logged in" if auth.json exists, else unknown (a login
    /// kept in the Keychain leaves no file, so a missing file does not prove a logout).
    public static func fallback(authFileExists: Bool) -> CodexLoginState {
        authFileExists ? .loggedIn : .unknown
    }

    /// Where `codex` may live. A menu bar app does not see the PATH of your shell, so the usual
    /// install places are tried in this order. `nodeVersions` are the folder names inside
    /// ~/.nvm/versions/node ("v22.1.0"); the newest version is tried first, compared as numbers
    /// ("v22.1.0" is newer than "v9.0.0").
    public static func candidatePaths(home: String, nodeVersions: [String]) -> [String] {
        var list = ["/opt/homebrew/bin/codex",
                    "/usr/local/bin/codex",
                    home + "/.local/bin/codex",
                    home + "/.npm-global/bin/codex",
                    home + "/.volta/bin/codex",
                    home + "/.bun/bin/codex"]
        for version in newestFirst(nodeVersions) {
            list.append(home + "/.nvm/versions/node/" + version + "/bin/codex")
        }
        return list
    }

    /// "v22.1.0" as [22, 1, 0]; a part that is not a number counts as 0.
    static func versionNumbers(_ name: String) -> [Int] {
        let trimmed = name.hasPrefix("v") ? String(name.dropFirst()) : name
        return trimmed.split(separator: ".", omittingEmptySubsequences: false).map { Int(String($0)) ?? 0 }
    }

    /// Version folder names, the highest number first. Equal numbers fall back to the plain text order,
    /// so the result never depends on the order of the input.
    static func newestFirst(_ versions: [String]) -> [String] {
        versions.sorted { (a: String, b: String) -> Bool in
            let left = versionNumbers(a)
            let right = versionNumbers(b)
            let count = max(left.count, right.count)
            for index in 0..<count {
                let x = index < left.count ? left[index] : 0
                let y = index < right.count ? right[index] : 0
                if x != y { return x > y }
            }
            return a > b
        }
    }
}

public struct CodexLoginChecker {
    private let paths: Paths
    private let locate: (() -> String?)?

    /// `locate` replaces the search for the `codex` program (a test passes `{ nil }` to say "not
    /// installed"); nil means the usual search.
    public init(paths: Paths = .standard, locate: (() -> String?)? = nil) {
        self.paths = paths
        self.locate = locate
    }

    /// The login state of one Codex folder. Runs a process (3 s limit): call it off the main thread.
    public func check(codexHome: String) -> CodexLoginState {
        if let executable = findCodex() {
            let binDir = (executable as NSString).deletingLastPathComponent
            // npm installs of Codex start with `#!/usr/bin/env node`, so node must be on the PATH.
            let environment = ["CODEX_HOME": codexHome,
                               "PATH": binDir + ":/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"]
            let result = Shell.run(executable: executable, args: ["login", "status"], timeout: 3,
                                   environment: environment, mergeStderr: true)
            if !result.timedOut {
                let state = CodexLoginStatus.parse(result.stdout)
                if state != .unknown { return state }
            }
        }
        let authFile = codexHome + "/auth.json"
        return CodexLoginStatus.fallback(authFileExists: FileManager.default.fileExists(atPath: authFile))
    }

    private func findCodex() -> String? {
        if let custom = locate { return custom() }
        return locateCodex()
    }

    /// The first `codex` program found in the usual places, or nil.
    func locateCodex() -> String? {
        let fm = FileManager.default
        let nvmRoot = paths.home + "/.nvm/versions/node"
        let versions = (try? fm.contentsOfDirectory(atPath: nvmRoot)) ?? []
        for path in CodexLoginStatus.candidatePaths(home: paths.home, nodeVersions: versions) {
            if fm.isExecutableFile(atPath: path) { return path }
        }
        return nil
    }
}
