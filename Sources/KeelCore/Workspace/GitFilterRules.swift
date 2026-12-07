// GitFilterRules.swift
// Layer: KeelCore / Workspace / rules (pure).
// Decides whether a git worktree is subject to "filters" that its OWN repo defines
// (`filter.<name>.clean`, `.smudge`, `.process`): programs that git runs on files when it compares
// them with the index.
//
// Why it matters: Keel runs `git status` and `git stash` in repos it finds. `status` re-hashes any
// file whose timestamp looks stale, and `stash push --include-untracked` handles every changed
// file; both run a clean filter if the repo's attributes name one. A repo's own config
// (".git/config", or the per-worktree "config.worktree") can point that filter at any program, so a
// repo from a downloaded zip could run code. Filters from YOUR OWN git config (git-lfs is the usual
// one) are fine: you installed them.
//
// How it is decided: Keel asks git, from inside the worktree, for the names of all `filter.*`
// settings together with their SCOPE
// (`git config --show-scope --includes --name-only --get-regexp '^filter\.'`; reading config never
// runs anything). Scope is `system`, `global`, `local`, `worktree` or `command`. A file pulled in
// with `[include]` / `[includeIf]` has the scope of the file that includes it, so everything reached
// from ~/.gitconfig or $XDG_CONFIG_HOME/git/config is `global` (trusted), while anything reached
// from the repo's own config is `local` / `worktree` (not trusted). Running inside the worktree
// also makes git read that worktree's `config.worktree`, exactly as `git status` will.
//
// Submodules: a submodule has a config and attributes of its own that Keel does not check. So
// `status` is always run with `--ignore-submodules=all` (no git process starts in a submodule), and
// a worktree with checked-out submodules is protected (see WorktreeService).
//
// Output lines look like:  global<TAB>filter.lfs.clean
import Foundation

public enum GitFilterRules {
    /// The git arguments that list every `filter.*` setting with its scope.
    public static let listFiltersArguments = ["config", "--show-scope", "--includes", "--name-only",
                                              "--get-regexp", "^filter\\."]

    /// `git status` as Keel runs it: machine-readable, never looking inside submodules, and always listing
    /// untracked files. `--untracked-files=normal` is git's default, written out because a
    /// `status.showUntrackedFiles=no` in the user's or the repo's config would hide an agent's new files that were
    /// never added, and the worktree would then read as clean and could be removed with them.
    public static let statusArguments = ["status", "--porcelain", "--untracked-files=normal", "--ignore-submodules=all"]

    /// Lists the submodule folders a worktree's `.gitmodules` names (run with `-C <worktree>`).
    /// Reading config never runs anything.
    public static let submodulePathsArguments = ["config", "--file", ".gitmodules", "--get-regexp",
                                                 "^submodule\\..*\\.path$"]

    /// Scopes the user controls: their own global config and the system config.
    static let trustedScopes: Set<String> = ["system", "global"]

    /// True when at least one `filter.*` setting comes from a scope other than `system` or `global`.
    /// A line that cannot be read counts as "own filters" (the safe answer).
    public static func definesOwnFilters(configOutput: String) -> Bool {
        for line in configOutput.split(whereSeparator: { $0 == "\n" }) {
            let text = String(line)
            if text.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            guard let tab = text.firstIndex(of: "\t") else { return true }
            let scope = String(text[text.startIndex..<tab])
            if !trustedScopes.contains(scope) { return true }
        }
        return false
    }

    /// The folders named by the output of `submodulePathsArguments` (lines like
    /// `submodule.a.path vendor/a`). Empty, absolute and `..` paths are dropped.
    public static func submodulePaths(configOutput: String) -> [String] {
        var result: [String] = []
        for line in configOutput.split(whereSeparator: { $0 == "\n" }) {
            let text = String(line)
            // The key is "submodule.<name>.path" (a name may contain spaces), then one space, then the value.
            guard let marker = text.range(of: ".path ") else { continue }
            let value = String(text[marker.upperBound...]).trimmingCharacters(in: .whitespaces)
            if value.isEmpty || value.hasPrefix("/") { continue }
            if value.split(separator: "/").contains("..") { continue }
            result.append(value)
        }
        return result
    }
}
