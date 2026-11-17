// GlobalSkillsOwner.swift
// Layer: KeelCore / Library (pure rules). No files, no processes, no clock: git's answers are handed in.
// Whose is a skill? "Make all skills global" starts only the user's own skills ticked, because a global
// skill loads in every project for every agent and changes when its project changes. A skill that came
// with a cloned repo is somebody else's, even though it sits in a repo on this Mac.
//
//   - A skill in one of the user's own agent folders (a Claude account, a Codex home) is theirs: they put it there.
//   - A project skill is theirs when the newest commit that touched its folder has their git email, or when
//     no commit ever touched it (it was made on this Mac, not cloned).
//   - The git email counts only from the `global` or `system` scope. A downloaded repo can write its own
//     `.git/config` (scope `local`), so that can never claim to be the user. `includeIf` files are `global`.
//   - Anything git cannot answer (no email, an error, no git) is `unknown`, which starts unticked.
//
// GlobalSkillsService.owners(of:) runs the two read-only git calls and hands the answers to this rule.
import Foundation

public enum SkillOwnerRules {

    /// - kind: where the skill lives.
    /// - scopeLine: stdout of `git config --show-scope --get user.email` ("global\tme@x.com"), nil on error.
    /// - author: stdout of `git log -1 --format=%ae -- <skill>`, nil when that git call failed. An empty
    ///   string is a skill that no commit ever touched.
    public static func owner(kind: SkillSourceKind, scopeLine: String?, author: String?) -> SkillOwner {
        if kind != SkillSourceKind.project { return SkillOwner.you }        // in the user's own agent folder
        guard let line = scopeLine?.split(separator: "\n").first else { return SkillOwner.unknown }
        let parts = line.split(separator: "\t", maxSplits: 1).map { String($0) }
        guard parts.count == 2, parts[0] == "global" || parts[0] == "system" else { return SkillOwner.unknown }
        let email = parts[1].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !email.isEmpty, let raw = author else { return SkillOwner.unknown }
        let who = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if who.isEmpty { return SkillOwner.you }                             // never committed: made on this Mac
        return who == email ? SkillOwner.you : SkillOwner.someoneElse
    }
}
