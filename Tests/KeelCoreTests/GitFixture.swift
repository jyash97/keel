// GitFixture.swift
// Shared helper for the tests that need REAL git repositories: a throwaway folder in the temp directory with
// repos and linked worktrees built by the real `git`, plus a builder for the `Worktree` values the scan would
// have produced. Same pattern as WorktreeRecordsGitTests, so the destructive Workspace services
// (WorktreeActionsTests, ProtectedWorktreeRemoverTests) can be exercised end to end.
// Tests that move folders to the Trash also use `TrashProbe`: they skip when the Trash cannot be used.
import XCTest
@testable import KeelCore

final class GitFixture {
    /// The temp folder everything lives in, as its real path (/var is a link to /private/var on macOS), so the
    /// paths here are the ones git and the process scan print. `resolvingSymlinksInPath()` is not enough: it
    /// strips the /private again.
    let root: URL

    /// Skips the whole test when git is not installed.
    init() throws {
        try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: "/usr/bin/git"), "git is not installed")
        let base = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("keel-fixture-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        root = URL(fileURLWithPath: GitFixture.realPath(base.path))
    }

    /// `realpath(3)`: every link resolved, /private kept. The path itself when it cannot be resolved.
    static func realPath(_ path: String) -> String {
        guard let real = realpath(path, nil) else { return path }
        defer { free(real) }
        return String(cString: real)
    }

    func cleanUp() {
        try? FileManager.default.removeItem(at: root)
    }

    // MARK: - git

    /// Runs git with a fixed identity and no signing, so commits work on a machine with no git config.
    @discardableResult
    func git(_ dir: String, _ args: [String]) -> ShellResult {
        let identity = ["-c", "user.name=Keel Test", "-c", "user.email=test@example.com",
                        "-c", "commit.gpgsign=false"]
        return Shell.git(dir, identity + args)
    }

    /// A repo on branch `main` with one commit (a.txt). The identity is also saved in the repo's own config,
    /// because the code under test runs git without the `-c` flags (a stash needs an author).
    func makeRepo(named name: String = "repo") throws -> String {
        let repo = root.appendingPathComponent(name).path
        try FileManager.default.createDirectory(atPath: repo, withIntermediateDirectories: true)
        XCTAssertTrue(git(repo, ["init", "-q"]).ok)
        XCTAssertTrue(git(repo, ["symbolic-ref", "HEAD", "refs/heads/main"]).ok)
        XCTAssertTrue(git(repo, ["config", "user.name", "Keel Test"]).ok)
        XCTAssertTrue(git(repo, ["config", "user.email", "test@example.com"]).ok)
        XCTAssertTrue(git(repo, ["config", "commit.gpgsign", "false"]).ok)
        try write("one\n", to: repo + "/a.txt")
        XCTAssertTrue(git(repo, ["add", "a.txt"]).ok)
        XCTAssertTrue(git(repo, ["commit", "-q", "-m", "first"]).ok)
        return repo
    }

    /// A linked worktree next to the repo, in a folder called `name` (on a new branch `branch`, or the
    /// same name when none is given; or detached at the current commit).
    func addWorktree(_ repo: String, name: String, branch: String? = nil, detached: Bool = false) -> String {
        let path = root.appendingPathComponent(name).path
        let args = detached ? ["worktree", "add", "-q", "--detach", path]
                            : ["worktree", "add", "-q", "-b", branch ?? name, path]
        XCTAssertTrue(git(repo, args).ok, "git worktree add failed for \(name)")
        return path
    }

    func head(_ dir: String) -> String {
        git(dir, ["rev-parse", "HEAD"]).trimmed
    }

    /// The paths git lists for this repo right now (the main checkout first).
    func listedPaths(_ repo: String) -> [String] {
        git(repo, ["worktree", "list", "--porcelain"]).stdout
            .components(separatedBy: "\n")
            .filter { $0.hasPrefix("worktree ") }
            .map { String($0.dropFirst("worktree ".count)) }
    }

    func branchExists(_ repo: String, _ branch: String) -> Bool {
        git(repo, ["rev-parse", "--verify", "-q", "refs/heads/" + branch]).ok
    }

    /// One line per stash entry, newest first.
    func stashList(_ repo: String) -> [String] {
        git(repo, ["stash", "list"]).stdout.components(separatedBy: "\n").filter { !$0.isEmpty }
    }

    /// Hides a path from `git status` in every worktree of the repo (the repo-wide exclude file).
    func exclude(_ repo: String, _ pattern: String) throws {
        let info = repo + "/.git/info"
        try FileManager.default.createDirectory(atPath: info, withIntermediateDirectories: true)
        let file = info + "/exclude"
        let old = (try? String(contentsOfFile: file, encoding: .utf8)) ?? ""
        try (old + pattern + "\n").write(toFile: file, atomically: true, encoding: .utf8)
    }

    // MARK: - Files

    func write(_ text: String, to path: String) throws {
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent,
                                                withIntermediateDirectories: true)
        try text.write(toFile: path, atomically: true, encoding: .utf8)
    }

    func exists(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: path)
    }

    // MARK: - What the scan would have said

    /// The `Worktree` value for a real worktree as it is right now (its HEAD is read from disk). Defaults are a
    /// stale, merged, clean, unprotected worktree: the kind `trashWorktrees` accepts.
    func scanned(_ path: String, repo: String, branch: String?, merged: Bool = true, stale: Bool = true,
                 dirty: Bool = false, locked: Bool = false, localOnly: Int = 0, protection: String? = nil,
                 sizeBytes: UInt64? = nil, nodeModulesBytes: UInt64? = nil) -> Worktree {
        Worktree(path: path, repoPath: repo, repoName: "repo", branch: branch, head: head(path),
                 isMerged: merged, isDirty: dirty, isLocked: locked, isPrunable: false, inUse: false,
                 localOnlyCommits: localOnly, lastActivity: nil, protectionReason: protection,
                 isStale: stale, staleReason: stale ? "merged \u{00B7} idle 9 d" : nil,
                 sizeBytes: sizeBytes, nodeModulesBytes: nodeModulesBytes, dirtyFileCount: dirty ? 1 : 0,
                 defaultBranch: "refs/heads/main")
    }
}

/// Whether `FileManager.trashItem` works here (it needs a user Trash folder, which a bare CI account may lack).
/// Checked once per test run with a one-file probe that is removed from the Trash again.
enum TrashProbe {
    /// nil when the Trash works, otherwise why it does not.
    static let failure: String? = {
        let fm = FileManager.default
        let probe = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("keel-trash-probe-\(UUID().uuidString)")
        do {
            try Data("probe".utf8).write(to: probe)
            var inTrash: NSURL?
            try fm.trashItem(at: probe, resultingItemURL: &inTrash)
            if let moved = inTrash { try? fm.removeItem(at: moved as URL) }
            return nil
        } catch {
            try? fm.removeItem(at: probe)
            return error.localizedDescription
        }
    }()
}

extension XCTestCase {
    /// Starts a `sleep` whose working directory is `path` and waits until the process scan can see it
    /// (`ProcessScanner.userCwds`, the list the "in use" rules read). The process is stopped when the test ends.
    /// Skips the test when the system does not report it: the test would prove nothing then.
    func startProcess(inside path: String) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sleep")
        process.arguments = ["120"]
        process.currentDirectoryURL = URL(fileURLWithPath: path)
        try process.run()
        addTeardownBlock {
            process.terminate()
            process.waitUntilExit()
        }
        // Polls for up to 20 s: a busy CI runner can be slow to start the process.
        var seen = false
        let deadline = Date().addingTimeInterval(20)
        while !seen && Date() < deadline {
            seen = ProcessScanner.userCwds().contains(path)
            if !seen { Thread.sleep(forTimeInterval: 0.1) }
        }
        try XCTSkipUnless(seen, "The process scan did not report the helper process")
    }
}
