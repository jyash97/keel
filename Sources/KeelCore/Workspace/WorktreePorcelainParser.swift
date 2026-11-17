// WorktreePorcelainParser.swift
// Layer: KeelCore / Workspace / rules (pure).
// Parses the output of `git worktree list --porcelain`. Blocks are separated by blank lines;
// the first block is the main worktree and is dropped, only linked worktrees are returned.
import Foundation

public enum WorktreePorcelainParser {
    public static func parse(_ text: String) -> [RawWorktree] {
        // 1. Split the text into blocks of non-empty lines.
        var blocks: [[String]] = []
        var current: [String] = []
        for line in text.components(separatedBy: "\n") {
            // Only a trailing "\r" goes: a folder name may really end in a space.
            let trimmed = line.hasSuffix("\r") ? String(line.dropLast()) : line
            if trimmed.isEmpty {
                if !current.isEmpty {
                    blocks.append(current)
                    current = []
                }
            } else {
                current.append(trimmed)
            }
        }
        if !current.isEmpty { blocks.append(current) }

        // 2. Parse every block, then skip the first one (the main worktree).
        let all = blocks.compactMap { parseBlock($0) }
        return Array(all.dropFirst())
    }

    private static func parseBlock(_ lines: [String]) -> RawWorktree? {
        var result: RawWorktree?
        for line in lines {
            if line.hasPrefix("worktree ") {
                result = RawWorktree(path: String(line.dropFirst("worktree ".count)))
                continue
            }
            guard var wt = result else { continue }
            if line.hasPrefix("HEAD ") {
                wt.head = String(line.dropFirst("HEAD ".count))
            } else if line.hasPrefix("branch ") {
                var name = String(line.dropFirst("branch ".count))
                if name.hasPrefix("refs/heads/") { name = String(name.dropFirst("refs/heads/".count)) }
                wt.branch = name
            } else if line == "detached" {
                wt.isDetached = true
            } else if line == "locked" || line.hasPrefix("locked ") {
                wt.isLocked = true
                let reason = String(line.dropFirst("locked".count)).trimmingCharacters(in: .whitespaces)
                wt.lockReason = reason.isEmpty ? nil : reason
            } else if line == "prunable" || line.hasPrefix("prunable ") {
                wt.isPrunable = true
                let reason = String(line.dropFirst("prunable".count)).trimmingCharacters(in: .whitespaces)
                wt.pruneReason = reason.isEmpty ? nil : reason
            }
            result = wt
        }
        return result
    }
}
