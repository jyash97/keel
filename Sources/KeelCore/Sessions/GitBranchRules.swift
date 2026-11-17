// GitBranchRules.swift
// Layer: KeelCore / Sessions / rules (pure, no I/O).
// Reads the two tiny text files that say which branch a folder is on, without running git:
//   .git/HEAD  "ref: refs/heads/feat/login"      -> "feat/login"
//              "4f2c9d1e8a...(40 hex digits)"     -> "4f2c9d1" (detached HEAD: a short commit id)
//   .git       "gitdir: /repo/.git/worktrees/x"   -> a linked worktree: the folder named here holds
//                                                    the HEAD for this worktree
// The file reading and the walk up the folders live in GitBranchReader.
import Foundation

public enum GitBranchRules {

    /// How many characters of a commit id are shown for a detached HEAD.
    public static let shortShaLength = 7

    /// The branch (or short commit id) a HEAD file's text names, or nil when it is neither.
    public static func parseHead(_ text: String) -> String? {
        let line = firstLine(text)
        if line.hasPrefix("ref:") {
            var ref = String(line.dropFirst(4)).trimmingCharacters(in: .whitespaces)
            if ref.hasPrefix("refs/heads/") {
                ref = String(ref.dropFirst("refs/heads/".count))
            } else if ref.hasPrefix("refs/") {
                ref = String(ref.dropFirst("refs/".count))
            }
            return ref.isEmpty ? nil : ref
        }
        if isCommitId(line) { return String(line.prefix(shortShaLength)) }
        return nil
    }

    /// The folder a `.git` FILE points to ("gitdir: ../.git/worktrees/x"), or nil when the text is
    /// not a gitdir line. A relative path is resolved against `baseDir`, the folder holding the file.
    public static func parseGitdirFile(_ text: String, baseDir: String) -> String? {
        let line = firstLine(text)
        guard line.hasPrefix("gitdir:") else { return nil }
        let path = String(line.dropFirst("gitdir:".count)).trimmingCharacters(in: .whitespaces)
        if path.isEmpty { return nil }
        if path.hasPrefix("/") { return path }
        return (baseDir as NSString).appendingPathComponent(path)
    }

    // MARK: - Helpers

    /// The first non-empty line, without surrounding white space.
    static func firstLine(_ text: String) -> String {
        for piece in text.split(whereSeparator: { $0.isNewline }) {
            let trimmed = piece.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty { return trimmed }
        }
        return ""
    }

    /// 40 (SHA-1) or 64 (SHA-256) hexadecimal digits.
    static func isCommitId(_ text: String) -> Bool {
        guard text.count == 40 || text.count == 64 else { return false }
        return text.allSatisfy { $0.isHexDigit }
    }
}
