// GlobalSkillsInventory.swift
// Layer: KeelCore / Library (pure rules). No files, no processes, no clock.
// Builds the inventory of Global skills from what the Library scan already found (skills in Claude
// account folders, Codex homes and repos), what is in ~/.agents/skills, and the ledger.
//
//   - Skills are grouped by the NAME OF THEIR FOLDER, because that is the name a link gets. Names are
//     compared without case (APFS), so `Deploy` and `deploy` are one name.
//   - One real folder is one source, however many links lead to it. A link Keel made is never a
//     source. A skill that is only a link into ~/.agents/skills is covered by the global entry.
//   - The same name with the same content in several places is ONE skill. The first place in the
//     stable order is the one a link points at: a project before an account before a Codex home; among
//     projects the one that changed last first, then alphabetical; among accounts ~/.claude first.
//   - A project skill that sits in a linked worktree is read as the same skill in the repo's main
//     checkout (a worktree can be pruned); when the main checkout does not have it, it is left out.
//   - Status per name: global (it is in ~/.agents/skills) > brokenLink > conflict (two contents, not
//     global yet) > blocked (a critical finding) > notGlobal. A name that is global with another
//     version somewhere else stays global and says so in `differing`.
import Foundation

public enum SkillInventoryRules {

    /// - items / findings: the skills and findings of the last Library scan.
    /// - global: the entries of ~/.agents/skills.
    /// - facts: real paths, which skill folders are links, and when each repo last changed.
    /// - worktrees: linked worktrees and their repos (from the Workspace scan).
    /// - codexLabels: Codex folder key (".codex-work") -> the account's name, for "Codex (Work)".
    /// - exists: asks whether a path exists (a closure, so this stays free of the disk).
    public static func build(items: [LibraryItem], findings: [SecurityFinding], home: String,
                             global: [GlobalFolderEntry], ledger: SkillLedger, facts: SkillFacts,
                             worktrees: [SkillWorktreeRef] = [], codexLabels: [String: String] = [:],
                             exists: (String) -> Bool) -> SkillInventory {
        let globalFolder = SkillLinkRules.globalDir(home: home)
        let ownSkills = SkillLinkRules.claudeSkillsDir(claudeDir: SkillLinkRules.normalize(home) + "/.claude")
        var findingsByItem: [String: [SecurityFinding]] = [:]
        for finding in findings { findingsByItem[finding.itemId, default: []].append(finding) }

        // 1. One source per skill folder.
        var best: [String: SkillSource] = [:]
        for item in items where item.kind == LibraryKind.skill {
            guard let kind = sourceKind(of: item) else { continue }
            let original = SkillLinkRules.normalize(LibraryPathRules.expand(item.path, home: home))
            if ledger.link(at: original) != nil { continue }   // a link Keel made is not a skill of its own
            var path = original
            var repoPath: String? = nil
            var label = ""
            var mapped = false
            switch kind {
            case .project:
                let shown = String(item.source.dropFirst("project:".count))
                var repo = SkillLinkRules.normalize(LibraryPathRules.expand(shown, home: home))
                if let main = SkillLinkRules.mainCheckout(of: original, worktrees: worktrees) {
                    if !exists(main.path) { continue }   // only in a worktree: it cannot be linked safely
                    path = main.path
                    repo = main.repoPath
                    mapped = true
                }
                repoPath = repo
                label = "Project " + LibraryPathRules.lastComponent(repo)
            case .account:
                label = item.profile + " \u{00B7} Claude"
            case .codex:
                label = codexLabel(item, labels: codexLabels)
            case .global:
                continue
            }
            var isLink = facts.linkPaths.contains(original)
            var resolved = facts.realPaths[original] ?? path
            if mapped {
                isLink = false
                resolved = path
            } else if isLink && facts.realPaths[original] == nil {
                continue   // a broken link cannot be linked to
            }
            // Reached through ~/.agents/skills: the global entry stands for it.
            if resolved == globalFolder || AccountCopyPlan.isInside(resolved, folder: globalFolder) { continue }
            let source = SkillSource(kind: kind, label: label, path: path, linkTarget: isLink ? resolved : path,
                                     hash: item.hash, findings: findingsByItem[item.id] ?? [],
                                     repoPath: repoPath, lastCommit: repoPath.flatMap { facts.repoDates[$0] },
                                     isLink: isLink, description: item.description)
            if let existing = best[resolved] {
                if prefers(source, over: existing, ownSkills: ownSkills) { best[resolved] = source }
            } else {
                best[resolved] = source
            }
        }

        // 2. Group by folder name, without case: on APFS `Deploy` and `deploy` are the same name, so the
        //    same link path. Two contents under such names show up as a conflict through the hash set.
        var grouped: [String: [SkillSource]] = [:]
        for source in best.values {
            grouped[LibraryPathRules.lastComponent(source.path).lowercased(), default: []].append(source)
        }
        var names = Set(grouped.keys)
        for entry in global { names.insert(entry.name.lowercased()) }

        // 3. One entry per name. The shown name is the global folder's, else the first place's.
        var entries: [GlobalSkillEntry] = []
        for key in names.sorted(by: nameOrder) {
            let sources = (grouped[key] ?? []).sorted { (a: SkillSource, b: SkillSource) -> Bool in
                sourceOrder(a, b, ownSkills: ownSkills)
            }
            let globalEntry = global.first { $0.name.lowercased() == key }
            let name = globalEntry?.name ?? LibraryPathRules.lastComponent(sources.first?.path ?? key)
            entries.append(makeEntry(name: name, sources: sources, globalEntry: globalEntry, ledger: ledger))
        }
        return SkillInventory(entries: entries)
    }

    // MARK: - One entry

    private static func makeEntry(name: String, sources: [SkillSource], globalEntry: GlobalFolderEntry?,
                                  ledger: SkillLedger) -> GlobalSkillEntry {
        var status = GlobalSkillStatus.notGlobal
        if let entry = globalEntry {
            status = entry.isBroken ? GlobalSkillStatus.brokenLink : GlobalSkillStatus.global
        } else {
            let hashes = Set(sources.map { $0.hash })
            if hashes.count > 1 {
                status = GlobalSkillStatus.conflict
            } else if let first = sources.first, first.isBlocked {
                status = GlobalSkillStatus.blocked
            }
        }

        var isLinkMadeByKeel = false
        var linkedFrom: SkillSource? = nil
        if let entry = globalEntry, entry.isLink {
            if let recorded = ledger.globalLink(named: name), entry.linkTarget == recorded.target {
                isLinkMadeByKeel = true
            }
            let written = entry.linkTarget ?? ""
            let real = entry.realPath ?? ""
            linkedFrom = sources.first { source in
                source.path == written || source.linkTarget == written || (!real.isEmpty && source.linkTarget == real)
            }
        }

        // The place the global entry stands for, or (nothing global yet) the first place.
        let primary: SkillSource? = globalEntry == nil ? sources.first : linkedFrom
        var others = sources
        if let chosen = primary { others = sources.filter { $0.path != chosen.path } }
        let reference = globalEntry?.hash ?? sources.first?.hash ?? ""
        let same = others.filter { $0.hash == reference }
        let different = others.filter { $0.hash != reference }

        // "Loaded twice" only for a Codex copy at ANOTHER real folder: Codex dedupes by the real path of
        // SKILL.md, so the Codex folder the global link points at is listed once.
        var codex: [String] = []
        let globalReal: String = globalEntry?.realPath ?? ""
        let linkedPath: String = linkedFrom?.path ?? ""
        for source in sources where source.kind == SkillSourceKind.codex
            && source.path != linkedPath && source.linkTarget != globalReal {
            if !codex.contains(source.label) { codex.append(source.label) }
        }
        codex.sort()

        // A global entry's critical reasons: its source's findings when it is a link to a source the scan
        // knows, else the scan of its own SKILL.md (a real folder, or a link to an unknown place).
        // The status precedence is unchanged: this only adds the reason.
        var reasons: [String] = []
        if status == GlobalSkillStatus.global {
            var raw: [String] = []
            if let from = linkedFrom {
                raw = from.blockedReasons
            } else if let entry = globalEntry {
                raw = entry.findings.filter { $0.level == SecurityLevel.critical }.map { $0.reason }
            }
            for reason in raw where !reasons.contains(reason) { reasons.append(reason) }
        }

        let description = globalEntry?.description ?? sources.first?.description
        return GlobalSkillEntry(name: name, description: description, status: status, sources: sources,
                                global: globalEntry, globalLinkMadeByKeel: isLinkMadeByKeel, linkedFrom: linkedFrom,
                                sameElsewhere: same, differing: different, alsoInCodex: codex,
                                claudeLinkCount: ledger.claudeLinks(named: name).count,
                                criticalReasons: reasons)
    }

    // MARK: - Sources

    private static func sourceKind(of item: LibraryItem) -> SkillSourceKind? {
        if item.source.hasPrefix("project:") {
            switch item.agent {
            case .claude, .codex: return SkillSourceKind.project
            case .gemini, .cursor: return nil
            }
        }
        if item.source == "user" {
            switch item.agent {
            case .claude: return SkillSourceKind.account
            case .codex: return SkillSourceKind.codex
            case .gemini, .cursor: return nil
            }
        }
        return nil
    }

    private static func codexLabel(_ item: LibraryItem, labels: [String: String]) -> String {
        if item.profile == "Default" || item.profileKey == ".codex" { return "Codex" }
        let shown = labels[item.profileKey] ?? item.profile
        return "Codex (" + shown + ")"
    }

    /// Two sources with the same real folder: the one that is not a link wins, then the stable order.
    private static func prefers(_ candidate: SkillSource, over existing: SkillSource, ownSkills: String) -> Bool {
        if candidate.isLink != existing.isLink { return !candidate.isLink }
        return sourceOrder(candidate, existing, ownSkills: ownSkills)
    }

    /// The stable order of the places one skill lives in: project, account, Codex, global; among
    /// projects the newest first (an unknown date last), then by label and path.
    /// - ownSkills: `~/.claude/skills`. Among Claude folders it comes first: Claude Code's own folder always stays,
    ///   so when another folder holds the same skill (an old copy of ~/.claude, a folder set to Ignore or "Part of"
    ///   an account, another account) the link goes to ~/.claude and edits made there reach every agent. Without this,
    ///   "Backup · Claude" would win over "Default · Claude" by its label.
    static func sourceOrder(_ a: SkillSource, _ b: SkillSource, ownSkills: String = "") -> Bool {
        if a.kind.order != b.kind.order { return a.kind.order < b.kind.order }
        if a.kind == SkillSourceKind.account && !ownSkills.isEmpty {
            let aOwn = AccountCopyPlan.isInside(a.path, folder: ownSkills)
            let bOwn = AccountCopyPlan.isInside(b.path, folder: ownSkills)
            if aOwn != bOwn { return aOwn }
        }
        if a.kind == SkillSourceKind.project {
            if let x = a.lastCommit, let y = b.lastCommit {
                if x != y { return x > y }
            } else if a.lastCommit != nil {
                return true
            } else if b.lastCommit != nil {
                return false
            }
        }
        let la = a.label.lowercased()
        let lb = b.label.lowercased()
        if la != lb { return la < lb }
        return a.path < b.path
    }

    private static func nameOrder(_ a: String, _ b: String) -> Bool {
        let la = a.lowercased()
        let lb = b.lowercased()
        if la != lb { return la < lb }
        return a < b
    }
}
