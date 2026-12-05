// GlobalSkillsText.swift
// Layer: KeelCore / Library (pure rules). No files, no processes, no clock.
// Every word Global skills shows about one skill (on screen: "Use everywhere"): the heading and switch
// names, Works in, status, problem and attention lines, the owner reasons, the Add account line, the
// lines of every confirm card (`GlobalSkillsText`), and the one-sentence result of a run
// (`GlobalSkillReport`). Pure, so the tests can check the words for jargon. The words of the Skills tab
// that are not about one skill are in SkillsScreenText.swift; the link rules are in GlobalSkillsRules.swift.
import Foundation

// MARK: - Words

public enum GlobalSkillsText {

    /// The heading of the skills section ("Your skills").
    public static let heading = "Your skills"

    /// The title of the pick-and-confirm card behind "Use all mine everywhere\u{2026}".
    public static let cardTitle = "Use your skills everywhere"

    /// Under the title of the card: what using a skill everywhere means for the skill's own project.
    public static let makeAllWarning = "A skill used everywhere loads in every project and changes when its original changes."

    /// Under the warning: which skills start ticked.
    public static let makeAllTickRule = "Yours are ticked. Tick the others only if you trust them."

    /// The name of the one switch on a row (on = the skill is shared with every agent and account).
    public static let switchTitle = "Use everywhere"

    /// The sync switch's name. What it does (see `GlobalSkillsPlan` `.syncAccounts`): it adds each skill that is on
    /// Use everywhere (and that Keel made, or that you added to Claude once) to every Claude account that lacks it, now
    /// and after each scan, so also to an account added later. It does not turn on Use everywhere for anything new.
    public static let syncTitle = "Keep every account up to date"

    /// The one line under the sync switch.
    public static let syncExplanation = "Adds the skills you use everywhere to any Claude account that lacks them, including accounts you add later."

    /// "Use everywhere is on for 4 of 23 skills."
    public static func useEverywhereLine(on: Int, total: Int) -> String {
        "Use everywhere is on for \(on) of \(total) \(total == 1 ? "skill" : "skills")."
    }

    /// The text button above the list; it opens the pick-and-confirm card.
    public static let makeAllTitle = "Use all mine everywhere\u{2026}"

    /// Shown instead of the list when no skill was found.
    public static let emptyNote = "No skills found yet. When you add one for Claude Code or Codex, it shows up here."

    /// The line Add account shows where the Skills row used to be.
    /// - sync on: "Skills you use everywhere (12) are added to the new account automatically."
    /// - sync on, nothing shared yet: said without the number
    /// - sync off: "Turn on Keep every account up to date in Skills to add them to new accounts."
    public static func addAccountLine(syncOn: Bool, globalCount: Int) -> String {
        if !syncOn { return "Turn on \(syncTitle) in Skills to add shared skills to new accounts." }
        if globalCount <= 0 { return "Skills you use everywhere are added to the new account automatically." }
        return "Skills you use everywhere (\(globalCount)) are added to the new account automatically."
    }

    // MARK: Works in

    /// "Works in: Claude Code (Work), Codex" or "Works in: only Claude Code (Personal)": the tools and accounts that
    /// can use the skill right now, in words.
    /// - Shared (in ~/.agents/skills): Codex reads that folder by itself; Claude Code only in the accounts that have
    ///   the entry (`missingIn` lists the ones that lack it).
    /// - Not shared: each place the skill lives (a Claude account, a Codex home, a project).
    /// - accountCount: how many Keel accounts have a Claude folder; 0 = not known.
    public static func worksIn(for entry: GlobalSkillEntry, accountCount: Int = 0) -> String {
        var places: [String] = []
        switch entry.status {
        case .global:
            if entry.missingIn.isEmpty {
                places.append(accountCount > 1 ? "Claude Code (every account)" : "Claude Code")
            } else if accountCount > 0 && entry.missingIn.count >= accountCount {
                // Not in any Claude account yet.
            } else {
                places.append("Claude Code (not yet in " + join(entry.missingIn) + ")")
            }
            places.append("Codex")
        case .brokenLink:
            break
        case .notGlobal, .conflict, .blocked:
            for source in entry.sources {
                let place = placeName(source)
                if !places.contains(place) { places.append(place) }
            }
        }
        if places.isEmpty { return "Works in: nowhere right now" }
        let shown = places.prefix(3).joined(separator: ", ")
        let more = places.count > 3 ? " and \(places.count - 3) more" : ""
        return "Works in: " + (places.count == 1 ? "only " : "") + shown + more
    }

    /// "Claude Code (Work)", "Claude Code", "Codex (Work)", "Claude Code (project dunder)".
    static func placeName(_ source: SkillSource) -> String {
        switch source.kind {
        case .account:
            var profile = source.label
            if profile.hasSuffix(" \u{00B7} Claude") { profile = String(profile.dropLast(" \u{00B7} Claude".count)) }
            return profile.isEmpty || profile == "Default" ? "Claude Code" : "Claude Code (" + profile + ")"
        case .codex:
            return source.label.isEmpty ? "Codex" : source.label
        case .project:
            // A project keeps Claude Code's skills in .claude/skills and Codex's in .agents/skills.
            let agent = source.path.contains("/.agents/skills/") ? "Codex" : "Claude Code"
            return agent + " (" + phrase(source) + ")"
        case .global:
            return "Codex"
        }
    }

    /// One plain line for a row in a problem state, or nil when the row is fine. A problem row shows
    /// "Needs a fix" (or "Check first" for a critical finding) next to it.
    public static func problemLine(for entry: GlobalSkillEntry) -> String? {
        switch entry.status {
        case .conflict:
            return "Two different versions. Choose the one to use everywhere."
        case .brokenLink:
            return entry.globalLinkMadeByKeel ? "Stopped working: the skill's folder moved or is gone."
                                          : "Stopped working. Remove it in Finder."
        case .blocked:
            return "Critical finding: " + (entry.primary?.blockedReasons.first ?? "see details")
        case .global:
            if entry.hasCriticalFinding { return "Critical finding: " + entry.criticalReasons[0] }
            if !entry.missingIn.isEmpty { return "Not available in every Claude account yet." }
            return nil
        case .notGlobal:
            return nil
        }
    }

    /// One plain sentence naming the skill, for "Needs attention" at the top of the tab; nil when the skill is fine.
    /// "'deploy' has two different versions. Choose the one to use everywhere."
    public static func attentionLine(for entry: GlobalSkillEntry) -> String? {
        switch entry.status {
        case .conflict:
            return "'\(entry.name)' has two different versions. Choose the one to use everywhere."
        case .brokenLink:
            return entry.globalLinkMadeByKeel ? "'\(entry.name)' stopped working: its folder moved or is gone."
                                          : "'\(entry.name)' stopped working. Remove it in Finder."
        case .global:
            return entry.missingIn.isEmpty ? nil : "'\(entry.name)' is not in every Claude account yet."
        case .notGlobal, .blocked:
            return nil
        }
    }

    /// Why a skill is not ticked on the share card (nil for yours, which start ticked).
    public static func ownerReason(_ owner: SkillOwner) -> String? {
        switch owner {
        case .you: return nil
        case .someoneElse: return "Changed by someone else"
        case .unknown: return "Could not tell who changed it"
        }
    }

    /// "project dunder", "Work · Claude", "Codex (Work)".
    public static func phrase(_ source: SkillSource) -> String {
        if source.kind == SkillSourceKind.project {
            return "project " + LibraryPathRules.lastComponent(source.repoPath ?? source.path)
        }
        return source.label
    }

    /// "link to project dunder/.claude/skills/skill-1" (a project) or "link to ~/.claude-work/skills/pdf".
    public static func linkLine(for source: SkillSource, home: String) -> String {
        if source.kind == SkillSourceKind.project, let repo = source.repoPath, source.path.hasPrefix(repo + "/") {
            let relative = String(source.path.dropFirst(repo.count + 1))
            return "link to project " + LibraryPathRules.lastComponent(repo) + "/" + relative
        }
        return "link to " + LibraryPathRules.tildify(source.path, home: home)
    }

    /// The status of one skill in words: "Used everywhere · linked from project dunder", "Only in project api",
    /// "Two versions: pick one", "Link broken: project moved".
    public static func statusLine(for entry: GlobalSkillEntry, home: String) -> String {
        switch entry.status {
        case .global:
            if entry.hasCriticalFinding { return "Used everywhere \u{00B7} critical finding: " + entry.criticalReasons[0] }
            if let from = entry.linkedFrom { return "Used everywhere \u{00B7} linked from " + phrase(from) }
            if let global = entry.global, global.isLink { return "Used everywhere \u{00B7} a link in ~/.agents/skills" }
            return "Used everywhere \u{00B7} a folder in ~/.agents/skills"
        case .notGlobal:
            guard let first = entry.primary else { return "Not used everywhere" }
            return entry.sameElsewhere.isEmpty ? "Only in " + phrase(first) : "In " + phrase(first)
        case .conflict:
            return "Two versions: pick one"
        case .brokenLink:
            if !entry.globalLinkMadeByKeel { return "Link broken (not made by Keel): remove it in Finder" }
            let target = entry.global?.linkTarget ?? ""
            let base = normalize(home)
            let inAgentFolder = target.hasPrefix(base + "/.claude") || target.hasPrefix(base + "/.codex")
            return inAgentFolder ? "Link broken: the skill folder is gone" : "Link broken: project moved"
        case .blocked:
            let reason = entry.primary?.blockedReasons.first ?? "a critical finding"
            return "Not shared: " + reason
        }
    }

    private static func normalize(_ path: String) -> String {
        ProfileDiscovery.normalize(path)
    }

    /// Quiet extra lines under a row: "also in project B (same)", "also in Codex (Work), loaded twice",
    /// "not linked into Claude yet".
    /// - accountCount: how many Keel accounts have a Claude folder; 0 = not known. When `missingIn` covers
    ///   all of them the line says "Claude" instead of naming every account.
    public static func notes(for entry: GlobalSkillEntry, accountCount: Int = 0) -> [String] {
        var out: [String] = []
        switch entry.status {
        case .notGlobal, .blocked:
            let shown = entry.sameElsewhere.prefix(3).map { "also in " + phrase($0) + " (same)" }
            out.append(contentsOf: shown)
            if entry.sameElsewhere.count > 3 { out.append("and \(entry.sameElsewhere.count - 3) more places (same)") }
        case .global:
            // A project with its own version: Claude Code prefers a personal skill over a project skill of
            // the same name, so the global one runs there. Other places just have another version.
            for source in entry.differing.prefix(2) {
                if source.kind == SkillSourceKind.project {
                    out.append(phrase(source) + " has its own version; Claude Code runs the global one there")
                } else {
                    out.append("also in " + phrase(source) + " (a different version)")
                }
            }
            if !entry.alsoInCodex.isEmpty {
                out.append("also in " + join(entry.alsoInCodex) + ", loaded twice")
            }
            if !entry.missingIn.isEmpty {
                if accountCount > 0 && entry.missingIn.count >= accountCount {
                    out.append("not linked into Claude yet")
                } else {
                    out.append("not linked into " + join(entry.missingIn) + " yet")
                }
            }
        case .conflict, .brokenLink:
            break
        }
        return out
    }

    /// "a", "a and b", "a, b and c".
    static func join(_ parts: [String]) -> String {
        if parts.count <= 1 { return parts.first ?? "" }
        if parts.count == 2 { return parts[0] + " and " + parts[1] }
        return parts.dropLast().joined(separator: ", ") + " and " + (parts.last ?? "")
    }

    /// The reason a conflicting skill is skipped: "two different 'deploy' skills".
    public static func conflictReason(name: String) -> String {
        "two different '\(name)' skills"
    }

    // MARK: Confirm card lines

    /// The lines a confirm card shows for a plan: one line per link to add or remove, in plan order, then
    /// what is skipped and why ("Skipped: ..."). Cut to `limit` lines with "and N more".
    /// "Add ~/.agents/skills/pdf -> ~/code/a/.claude/skills/pdf", "Add ~/.claude/skills/pdf -> ~/.agents/skills/pdf",
    /// "Remove ~/.claude/skills/pdf".
    public static func previewLines(plan: GlobalSkillPlan, home: String, limit: Int = 400) -> [String] {
        var lines: [String] = []
        var skips: [String] = []
        for action in plan.actions {
            switch action {
            case .linkGlobal(let name, let target):
                lines.append("Add ~/.agents/skills/\(name) \u{2192} " + LibraryPathRules.tildify(target, home: home))
            case .linkIntoClaude(let account, let name):
                let link = SkillLinkRules.claudeLinkPath(claudeDir: account.claudeDir, name: name)
                lines.append("Add " + LibraryPathRules.tildify(link, home: home) + " \u{2192} ~/.agents/skills/\(name)")
            case .removeLink(let path):
                lines.append("Remove " + LibraryPathRules.tildify(path, home: home))
            case .skip(let reason):
                if !skips.contains(reason) { skips.append(reason) }
            }
        }
        for reason in skips { lines.append("Skipped: " + reason) }
        if lines.count > limit {
            let rest = lines.count - limit
            lines = Array(lines.prefix(limit))
            lines.append("and \(rest) more")
        }
        return lines
    }

    /// The confirm card's one-sentence message: sharing (adding links), or only removing Keel's own.
    public static func confirmMessage(plan: GlobalSkillPlan) -> String {
        var adds = false
        for action in plan.actions {
            switch action {
            case .linkGlobal, .linkIntoClaude:
                adds = true
            case .removeLink, .skip:
                break
            }
        }
        if adds {
            return "These skills will work in every agent, and nothing is moved, copied or deleted."
        }
        return "Keel removes only what it added. The skills stay where they are."
    }

    /// "'risky' has a critical finding: Pipes a download straight into a shell", one per name that the plan
    /// links (linkGlobal or linkIntoClaude), with the first reason only.
    /// - usePath: the chosen version for "Use this one" (its own findings count, not the first source's).
    public static func criticalLines(plan: GlobalSkillPlan, inventory: SkillInventory, usePath: String?) -> [String] {
        var names: [String] = []
        var seen = Set<String>()
        for action in plan.actions {
            var found: String? = nil
            switch action {
            case .linkGlobal(let name, _):
                found = name
            case .linkIntoClaude(_, let name):
                found = name
            case .removeLink, .skip:
                break
            }
            if let name = found, seen.insert(name.lowercased()).inserted { names.append(name) }
        }
        var out: [String] = []
        for name in names {
            guard let entry = inventory.entry(named: name) else { continue }
            var reasons: [String] = []
            if let path = usePath, let chosen = entry.sources.first(where: { (source: SkillSource) -> Bool in source.path == path }) {
                reasons = chosen.blockedReasons
            } else if entry.status == GlobalSkillStatus.global {
                reasons = entry.criticalReasons
            } else {
                reasons = entry.primary?.blockedReasons ?? []
            }
            if let first = reasons.first { out.append("'\(name)' has a critical finding: " + first) }
        }
        return out
    }

    /// For "Use this one": one line per project that has the same name with other content than the chosen
    /// version. Claude Code prefers a personal (global) skill over a project one, so it runs the chosen one
    /// there; Codex keeps both.
    /// "In project b, Claude Code will run this version instead of that project's own 'deploy'. Codex lists both there."
    public static func shadowLines(entry: GlobalSkillEntry, chosenPath: String) -> [String] {
        guard let chosen = entry.sources.first(where: { (source: SkillSource) -> Bool in source.path == chosenPath }) else {
            return []
        }
        var out: [String] = []
        for source in entry.sources where source.kind == SkillSourceKind.project
            && source.path != chosenPath && source.hash != chosen.hash {
            out.append("In " + phrase(source) + ", Claude Code will run this version instead of that project's own '"
                       + entry.name + "'. Codex lists both there.")
        }
        return out
    }
}

// MARK: - The result sentence

public enum GlobalSkillReport {

    private static func skillWord(_ count: Int) -> String { count == 1 ? "skill" : "skills" }
    private static func accountWord(_ count: Int) -> String { count == 1 ? "account" : "accounts" }

    /// One name as it is ("test-writer"), several as a count ("3 skills").
    private static func named(_ names: [String]) -> String {
        names.count == 1 ? names[0] : "\(names.count) \(skillWord(names.count))"
    }

    /// "Now available everywhere: 3 skills." / "No longer shared: test-writer. The original stays where it is."
    /// One skill is named, several are counted. Skipped ones are told with their reason:
    /// "Now available everywhere: 9 skills. Skipped 1 (two different 'deploy' skills)."
    public static func sentence(_ outcome: GlobalSkillOutcome) -> String {
        var parts: [String] = []
        let accounts = Set(outcome.claudeLinks.map { $0.account }).count
        // A broken link removed and made again in one run is a repair ("Find it"), told as one thing.
        let repaired: [String] = outcome.madeGlobal.filter { outcome.removedBroken.contains($0) }
        let made: [String] = outcome.madeGlobal.filter { !repaired.contains($0) }
        let broken: [String] = outcome.removedBroken.filter { !repaired.contains($0) }
        if !repaired.isEmpty {
            parts.append("Fixed \(GlobalSkillsText.join(repaired)). \(repaired.count == 1 ? "It works" : "They work") again.")
        }
        if !made.isEmpty {
            parts.append("Now available everywhere: \(named(made)).")
        } else if !outcome.claudeLinks.isEmpty {
            let names = Set(outcome.claudeLinks.map { $0.name }).count
            parts.append("Added \(names) \(skillWord(names)) to \(accounts) Claude \(accountWord(accounts)).")
        }
        if !broken.isEmpty {
            parts.append("Cleaned up \(broken.count) \(skillWord(broken.count)) that had stopped working.")
        }
        if !outcome.removedGlobal.isEmpty {
            let count = outcome.removedGlobal.count
            parts.append("No longer shared: \(named(outcome.removedGlobal)). The \(count == 1 ? "original stays" : "originals stay") where \(count == 1 ? "it is" : "they are").")
        } else if outcome.removedClaude > 0 && broken.isEmpty {
            let removed = outcome.removedClaude
            parts.append("Removed from \(removed) Claude \(accountWord(removed)).")
        }
        if !outcome.skipped.isEmpty {
            var reasons: [String] = []
            for reason in outcome.skipped where !reasons.contains(reason) { reasons.append(reason) }
            var shown = reasons.prefix(2).joined(separator: "; ")
            if reasons.count > 2 { shown += " and \(reasons.count - 2) more" }
            parts.append("Skipped \(outcome.skipped.count) (\(shown)).")
        }
        if !outcome.failed.isEmpty {
            let shown = outcome.failed.prefix(3).joined(separator: ", ")
            let more = outcome.failed.count > 3 ? " and \(outcome.failed.count - 3) more" : ""
            parts.append("\(outcome.failed.count) \(skillWord(outcome.failed.count)) couldn't be changed: " + shown + more + ".")
        }
        if parts.isEmpty {
            return outcome.satisfied > 0 ? "Already available everywhere." : "Nothing to change."
        }
        return parts.joined(separator: " ")
    }
}
