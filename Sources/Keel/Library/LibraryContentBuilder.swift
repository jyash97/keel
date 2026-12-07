// LibraryContentBuilder.swift
// Layer: Features. Turns a scan result (plus the lockfile comparison and which rows are open) into
// the display models in LibraryRows.swift. Pure functions: no AppModel, no IO, no UI framework.
// LibraryViewModel caches its result (see there), so it runs only when the scan, the lockfile or the
// open rows change.
//
// The Skills tab is one collapsible section per kind, in this order (SkillsScreenText.sectionOrder): Skills,
// Connected tools (MCP), Commands, Sub-agents, Hooks, Plugins, Instruction files. Each section has a count, a
// one-line meaning and a "Needs a look" count (security findings of warning level or worse, on the items of that
// kind; for Skills also the skills that need a fix, which GlobalSkillsContentBuilder works out and the view model
// passes in). Which sections are open lives in PanelUIState: Skills starts open, the rest closed, and a section
// with a problem opens itself unless the person closed it. It builds nothing below a closed section or group.
// Skill rows (Use everywhere, Works in) are built by GlobalSkillsContentBuilder, not here; this file builds the
// "Skill files by tool" list under them, the other kinds' rows, and the instruction files.
//
// In React terms: this is the selector that maps store state to props (like a `mapStateToProps`).
import Foundation
import KeelCore

enum LibraryContentBuilder {

    /// Rows built per open group, at most (the rest are summarised as "and N more").
    static let maxRowsPerGroup = 200
    /// Rows a group or list shows before "Show all N".
    static let firstRows = 8
    /// Repos listed under instruction files.
    static let maxInstructionRows = 40
    /// Lines per list on the compare card.
    static let maxCompareLines = 15

    // MARK: - Ids of the rows that can be opened (stored in PanelUIState.libraryExpanded)

    static func groupKey(_ groupId: String) -> String { "group:" + groupId }
    static func findingKey(_ itemId: String) -> String { "find:" + itemId }
    /// The nested "Skill files by tool" list inside the Skills section. Stored while it is open.
    static func sectionKey(_ sectionId: String) -> String { "section:" + sectionId }
    /// A group or list shows every row instead of the first few.
    static func allKey(_ listId: String) -> String { "all:" + listId }
    /// The "Details" disclosure at the bottom of the tab.
    static let detailsKey = "details:summary"
    /// The id of the instruction files section.
    static let instructionsId = "instructions"
    /// The title of the scan "Details" at the bottom of the tab.
    static let detailsTitle = SkillsScreenText.detailsTitle
    /// The id of the Skills section (and of the nested list of every skill folder).
    static let skillsId = "skills"
    static let skillFilesId = "skills"

    /// The title of the closed list of every skill folder, under the skills.
    static let skillFilesTitle = SkillsScreenText.skillFilesTitle

    /// "Show all 24".
    static func showAllTitle(_ count: Int) -> String { SkillsScreenText.showAll(count) }

    /// The pill on a section header that has something to look at.
    static let needsALook = SkillsScreenText.needsALook

    /// The panel scroll target of a section header ("library:mcp"), so "Needs a look" can jump to it.
    static let scrollPrefix = "library:"

    /// Skills is open the first time; every other section is closed.
    static let defaultOpenSections: Set<String> = [skillsId]

    /// Open when the person opened it, or when it has a problem and the person has not closed it.
    static func isSectionOpen(_ sectionId: String, hasProblem: Bool, open openSet: Set<String>,
                             closed: Set<String>) -> Bool {
        if openSet.contains(sectionId) { return true }
        return hasProblem && !closed.contains(sectionId)
    }

    /// The section a kind of item is listed in.
    static func sectionId(for kind: LibraryKind) -> String {
        switch kind {
        case .skill: return "skills"
        case .mcp: return "mcp"
        case .command: return "commands"
        case .agent: return "agents"
        case .hook: return "hooks"
        case .plugin: return "plugins"
        }
    }

    // MARK: - The whole tab

    /// - openSections / closedSections: which sections the person opened or closed (PanelUIState).
    /// - skillCount: how many skills there are by name (a skill in two tools counts once); nil = count the folders.
    /// - skillProblems: skills that need a fix (two versions, a broken link, not in every account); they add to the
    ///   Skills section's "Needs a look".
    static func build(snapshot: LibrarySnapshot, hasSnapshot: Bool, scanning: Bool, baseline: Lockfile?,
                      comparison: LockComparison?, expanded: Set<String>,
                      openSections: Set<String> = LibraryContentBuilder.defaultOpenSections,
                      closedSections: Set<String> = [], skillCount: Int? = nil, skillProblems: Int = 0,
                      now: Date) -> LibraryContent {
        if !hasSnapshot {
            let summary = summaryModel(snapshot: snapshot, hasSnapshot: false, scanning: scanning, baseline: baseline,
                                       comparison: comparison, expanded: expanded, sections: [], now: now)
            return LibraryContent(phase: .loading, summary: summary, suggestions: [], sections: [], notes: [])
        }

        let missing: [LockItem] = comparison?.missing ?? []
        let nothingFound = snapshot.items.isEmpty && snapshot.instructions.isEmpty && missing.isEmpty
        let findings = findingModels(snapshot: snapshot, expanded: expanded)
        let all = sections(snapshot: snapshot, comparison: comparison, missing: missing, expanded: expanded,
                           findings: findings, openSections: openSections, closedSections: closedSections,
                           skillCount: skillCount, skillProblems: skillProblems, now: now)
        let summary = summaryModel(snapshot: snapshot, hasSnapshot: true, scanning: scanning, baseline: baseline,
                                   comparison: comparison, expanded: expanded, sections: all, now: now)
        return LibraryContent(
            phase: nothingFound ? .empty : .ready,
            summary: summary,
            suggestions: snapshot.suggestions.map { LibrarySuggestionRowModel(id: $0.id, text: $0.text) },
            sections: all,
            notes: snapshot.notes)
    }

    /// "12 skills · 5 connected tools · 2 commands": what is installed, kind by kind, only the kinds that have
    /// something. Instruction files are not counted (they are files, not things agents use).
    static func summaryLine(_ sections: [LibrarySectionModel]) -> String {
        var parts: [String] = []
        for section in sections where section.id != instructionsId && section.count > 0 {
            let kind = LibraryKind.allCases.first { sectionId(for: $0) == section.id }
            parts.append("\(section.count) " + (kind?.noun(section.count) ?? section.title.lowercased()))
        }
        return parts.isEmpty ? "Nothing installed yet" : parts.joined(separator: " \u{00B7} ")
    }

    /// The title, the subtitle, the technical lines of Details and what the "Snapshot" menu may do. The technical
    /// lines (scan time, lockfile state, what a snapshot is) are built only while Details is open.
    private static func summaryModel(snapshot: LibrarySnapshot, hasSnapshot: Bool, scanning: Bool, baseline: Lockfile?,
                                     comparison: LockComparison?, expanded: Set<String>,
                                     sections: [LibrarySectionModel], now: Date) -> LibrarySummaryModel {
        let hasItems = !snapshot.items.isEmpty
        let detailsOpen = hasSnapshot && expanded.contains(detailsKey)
        var details: [String] = []
        if detailsOpen {
            details.append("Scanned " + Fmt.relative(from: snapshot.scannedAt, now: now))
            // Before the first result there is nothing to compare, so the lockfile line says nothing
            // rather than "No lockfile yet" about a lockfile that has not been looked for.
            details.append(lockLine(baseline: baseline, comparison: comparison, now: now))
            details.append("A snapshot is a lockfile: a list of what is installed, with a hash (a fingerprint) of each item, so Keel can tell what changed. Saving one never touches your agent folders.")
        }
        // An empty inventory can still be saved over an existing lockfile (to clear the baseline),
        // but not exported (an empty file helps nobody).
        let problems = sections.reduce(0) { $0 + $1.problemCount }
        return LibrarySummaryModel(
            title: SkillsScreenText.title,
            subtitle: SkillsScreenText.subtitle,
            line: hasSnapshot ? summaryLine(sections) : "",
            problemCount: problems,
            problemText: problems > 0 ? SkillsScreenText.needLookCount(problems) : nil,
            detailsOpen: detailsOpen,
            detailsLines: details,
            canSave: hasSnapshot && !scanning && (hasItems || baseline != nil),
            canExport: hasSnapshot && hasItems && !scanning,
            canCompare: hasSnapshot && !scanning)
    }

    // MARK: - Lockfile line

    /// "Lockfile saved 2 d ago · 2 changed · 1 new · 1 missing", or "No lockfile yet".
    static func lockLine(baseline: Lockfile?, comparison: LockComparison?, now: Date) -> String {
        guard let lock = baseline else { return "No lockfile yet" }
        var line = "Lockfile saved"
        if let created = lock.createdDate { line += " " + Fmt.relative(from: created, now: now) }
        guard let comparison = comparison else { return line }
        var parts: [String] = []
        if comparison.changedCount > 0 { parts.append("\(comparison.changedCount) changed") }
        if comparison.newCount > 0 { parts.append("\(comparison.newCount) new") }
        if comparison.missingCount > 0 { parts.append("\(comparison.missingCount) missing") }
        if parts.isEmpty { parts.append("no changes") }
        return line + " · " + parts.joined(separator: " · ")
    }

    // MARK: - Sections of items

    private struct SectionSpec {
        let id: String
        let kinds: [LibraryKind]
    }

    /// The sections that hold items, by id (titles and one-line meanings are in SkillsScreenText). Instruction files
    /// are built separately. "skills" holds the nested "Skill files by tool" list.
    private static let sectionSpecs: [SectionSpec] = [
        SectionSpec(id: "skills", kinds: [.skill]),
        SectionSpec(id: "mcp", kinds: [.mcp]),
        SectionSpec(id: "commands", kinds: [.command]),
        SectionSpec(id: "agents", kinds: [.agent]),
        SectionSpec(id: "hooks", kinds: [.hook]),
        SectionSpec(id: "plugins", kinds: [.plugin])
    ]

    /// One entry of a group: an installed item, or a lockfile item that is not installed.
    private struct Entry {
        var item: LibraryItem?
        var locked: LockItem?
        var name: String
        var kindOrder: Int
        var path: String
    }

    private struct GroupBucket {
        var agent: LibraryAgent
        var profile: String
        var entries: [Entry]
    }

    /// All seven sections in order. A closed section builds no groups and no rows: only its count is worked out.
    private static func sections(snapshot: LibrarySnapshot, comparison: LockComparison?, missing: [LockItem],
                                 expanded: Set<String>, findings: FindingSummary, openSections: Set<String>,
                                 closedSections: Set<String>, skillCount: Int?, skillProblems: Int,
                                 now: Date) -> [LibrarySectionModel] {
        // Info-level findings are not shown on the row; they show in the item's tooltip.
        var notesByItem: [String: [String]] = [:]
        for finding in snapshot.findings where finding.level == .info {
            notesByItem[finding.itemId, default: []].append(finding.displayLine)
        }

        let labels = currentLabels(items: snapshot.items)
        var result: [LibrarySectionModel] = []
        for id in SkillsScreenText.sectionOrder {
            let words = SkillsScreenText.addOn(id: id)
            if id == instructionsId {
                let isOpen = isSectionOpen(id, hasProblem: false, open: openSections, closed: closedSections)
                let showAll = expanded.contains(allKey(id))
                let built = instructionRows(snapshot.instructions, now: now, build: isOpen, showAll: showAll)
                result.append(LibrarySectionModel(
                    id: id, title: words.title, subtitle: words.subtitle, trailing: "\(built.count)",
                    count: built.count, problemCount: 0, isExpanded: isOpen,
                    emptyText: built.count == 0 ? SkillsScreenText.emptySection(id: id) : nil,
                    groups: [], instructions: built.rows, instructionsMore: built.more, filesOpen: false,
                    canShowFewer: isOpen && showAll && built.count > firstRows))
                continue
            }
            guard let spec = sectionSpecs.first(where: { $0.id == id }) else { continue }
            let kindSet = Set(spec.kinds)
            var buckets: [String: GroupBucket] = [:]

            // Keel's own hooks (its status line, limits and question entries) are not the person's: they are left out
            // of the rows and the counts, and one quiet line says how many there are (ux-6 #6).
            var keelHooks = 0
            for item in snapshot.items where kindSet.contains(item.kind) {
                if item.isTend {
                    keelHooks += 1
                    continue
                }
                let key = bucketKey(agent: item.agent, profile: item.profile)
                var bucket = buckets[key] ?? GroupBucket(agent: item.agent, profile: item.profile, entries: [])
                bucket.entries.append(Entry(item: item, locked: nil, name: item.name,
                                            kindOrder: item.kind.order, path: item.path))
                buckets[key] = bucket
            }
            for lock in missing {
                guard let kind = LibraryKind(rawValue: lock.kind), kindSet.contains(kind),
                      let agent = LibraryAgent(rawValue: lock.agent) else { continue }
                // Under the profile's name today, not the name it had when the lockfile was saved.
                let label = currentLabel(of: lock, labels: labels)
                let key = bucketKey(agent: agent, profile: label)
                var bucket = buckets[key] ?? GroupBucket(agent: agent, profile: label, entries: [])
                bucket.entries.append(Entry(item: nil, locked: lock, name: lock.name,
                                            kindOrder: kind.order, path: lock.path))
                buckets[key] = bucket
            }

            let ordered = buckets.values.sorted { a, b in
                if a.agent.order != b.agent.order { return a.agent.order < b.agent.order }
                let pa = a.profile.lowercased()
                let pb = b.profile.lowercased()
                if pa != pb { return pa < pb }
                return a.profile < b.profile
            }

            let problems = (findings.problems[id] ?? 0) + (id == skillsId ? skillProblems : 0)
            let isOpen = isSectionOpen(id, hasProblem: problems > 0, open: openSections, closed: closedSections)
            // Skills: the groups are the nested "Skill files by tool" list, which has its own open state.
            // It stays open while a skill folder has a finding, so the row that says what is wrong is in view.
            let filesOpen = id == skillsId && (expanded.contains(sectionKey(skillFilesId)) || (findings.problems[id] ?? 0) > 0)
            let buildGroups = isOpen && (id != skillsId || filesOpen)
            var groups: [LibraryGroupModel] = []
            var installedTotal = 0
            for bucket in ordered {
                if buildGroups {
                    groups.append(groupModel(spec: spec, bucket: bucket, single: ordered.count == 1,
                                             comparison: comparison, notesByItem: notesByItem,
                                             findings: findings.byItem, expanded: expanded))
                }
                installedTotal += bucket.entries.filter { $0.item != nil }.count
            }
            let missingTotal = ordered.reduce(0) { total, bucket in
                total + bucket.entries.filter { $0.locked != nil }.count
            }
            let count = id == skillsId ? (skillCount ?? installedTotal) : installedTotal
            var trailing = "\(count)"
            if missingTotal > 0 { trailing += " \u{00B7} \(missingTotal) missing" }
            result.append(LibrarySectionModel(
                id: id, title: words.title, subtitle: words.subtitle, trailing: trailing, count: count,
                problemCount: problems, isExpanded: isOpen,
                emptyText: (count == 0 && missingTotal == 0) ? SkillsScreenText.emptySection(id: id) : nil,
                groups: groups, instructions: [], instructionsMore: 0, filesOpen: filesOpen,
                canShowFewer: false, note: keelItemsNote(keelHooks)))
        }
        return result
    }

    /// "Keel's own hooks are not listed here (16): they let Keel read limits and see when an agent needs you." nil
    /// when there are none.
    static func keelItemsNote(_ count: Int) -> String? {
        guard count > 0 else { return nil }
        return "Keel's own hooks are not listed here (\(count)): they let Keel read limits and see when an agent needs you."
    }

    /// The name each profile has now, by agent and stable profile key. A profile renamed in Settings
    /// ("Work" to "Job") keeps its key, so a lockfile item saved as "Work" can be shown as "Job".
    static func currentLabels(items: [LibraryItem]) -> [String: String] {
        var labels: [String: String] = [:]
        for item in items {
            labels[item.agent.rawValue + "\u{1F}" + item.profileKey] = item.profile
        }
        return labels
    }

    /// The label to show for a lockfile item: today's name for its profile when there is one, the
    /// name written in the lockfile otherwise (a profile with nothing installed any more).
    static func currentLabel(of lock: LockItem, labels: [String: String]) -> String {
        let key = lock.agent + "\u{1F}" + (lock.profileKey ?? lock.profile)
        return labels[key] ?? lock.profile
    }

    private static func bucketKey(agent: LibraryAgent, profile: String) -> String {
        agent.rawValue + "|" + profile
    }

    private static func groupModel(spec: SectionSpec, bucket: GroupBucket, single: Bool, comparison: LockComparison?,
                                   notesByItem: [String: [String]], findings: [String: LibraryFindingModel],
                                   expanded: Set<String>) -> LibraryGroupModel {
        let groupId = spec.id + "|" + bucketKey(agent: bucket.agent, profile: bucket.profile)
        // The only group of a list is always open and has no chevron: there is nothing to choose between. A group with
        // a finding on one of its rows stays open too, so the row that says what is wrong is in view.
        let hasFindingRow = bucket.entries.contains { entry in
            guard let item = entry.item else { return false }
            return findings[item.id] != nil
        }
        let isOpen = single || hasFindingRow || expanded.contains(groupKey(groupId))
        let showAll = expanded.contains(allKey(groupId))
        var title = bucket.agent.displayName
        if !bucket.profile.isEmpty { title += " \u{00B7} " + bucket.profile }

        var installed = 0
        var toReview = 0
        for entry in bucket.entries {
            if let item = entry.item {
                installed += 1
                if let status = comparison?.statuses[item.id], status != LibraryStatus.same { toReview += 1 }
            } else {
                toReview += 1
            }
        }

        var rows: [LibraryItemRowModel] = []
        var hidden = 0
        if isOpen {
            let sorted = bucket.entries.sorted { a, b in
                if a.kindOrder != b.kindOrder { return a.kindOrder < b.kindOrder }
                let na = a.name.lowercased()
                let nb = b.name.lowercased()
                if na != nb { return na < nb }
                return a.path < b.path
            }
            // Items that need a look come first, so they are among the first rows.
            func hasFinding(_ entry: Entry) -> Bool {
                guard let item = entry.item else { return false }
                return findings[item.id] != nil
            }
            let ordered = sorted.filter { hasFinding($0) } + sorted.filter { !hasFinding($0) }
            let limit = showAll ? maxRowsPerGroup : firstRows
            for entry in ordered.prefix(limit) {
                if let item = entry.item {
                    rows.append(itemRow(item, status: comparison?.statuses[item.id], showKind: false,
                                        notes: notesByItem[item.id] ?? [], finding: findings[item.id]))
                } else if let lock = entry.locked {
                    rows.append(missingRow(lock))
                }
            }
            hidden = max(0, ordered.count - rows.count)
        }

        return LibraryGroupModel(id: groupId, title: title, badge: LibraryBadges.badge(for: bucket.agent),
                                 countText: "\(installed)",
                                 reviewText: toReview > 0 ? "\(toReview) to review" : nil,
                                 isExpanded: isOpen, isStatic: single, rows: rows, hiddenCount: hidden,
                                 rowTotal: bucket.entries.count,
                                 canShowFewer: isOpen && showAll && bucket.entries.count > firstRows)
    }

    // MARK: - Item rows

    static func itemRow(_ item: LibraryItem, status: LibraryStatus?, showKind: Bool, notes: [String],
                        finding: LibraryFindingModel? = nil) -> LibraryItemRowModel {
        // The second line: a command line for MCP servers and hooks, the description otherwise.
        var detail = ""
        var detailIsCode = false
        switch item.kind {
        case .mcp, .hook:
            if let command = item.command, !command.isEmpty {
                detail = command
                detailIsCode = true
            } else {
                detail = item.description ?? ""
            }
        case .skill, .plugin, .command, .agent:
            detail = item.description ?? "No description"
        }

        var footnote: [String] = []
        if showKind { footnote.append(item.kind == .agent ? "Sub-agent" : "Command") }
        if item.kind == .mcp, let keys = item.envKeys, !keys.isEmpty {
            var needs = "needs " + keys.prefix(4).joined(separator: ", ")
            if keys.count > 4 { needs += " +\(keys.count - 4)" }
            footnote.append(needs)
        }
        if let origin = originText(item.source) { footnote.append(origin) }

        var statusText: String? = nil
        var statusTone = Tone.neutral
        if let status = status {
            switch status {
            case .changed:
                statusText = "Changed"
                statusTone = .warn
            case .new:
                statusText = "New"
            case .missing:
                statusText = "Missing"
            case .same:
                break
            }
        }

        var tag: String? = nil
        if item.isTend {
            tag = "Keel"
        } else if item.enabled == false {
            tag = "Disabled"
        }

        var help: [String] = []
        help.append(item.name + (item.version.map { " " + $0 } ?? ""))
        if let description = item.description, !description.isEmpty { help.append(description) }
        if let command = item.command, !command.isEmpty, item.kind == .mcp || item.kind == .hook { help.append(command) }
        if item.source.hasPrefix("project:") { help.append("Project: " + String(item.source.dropFirst("project:".count))) }
        if !item.path.isEmpty { help.append(item.path) }
        help.append("Hash: " + (item.approximate ? "~" : "") + item.shortHash)
        if item.approximate { help.append("Some files were too big to read, so the hash is approximate.") }
        help.append(contentsOf: notes)

        return LibraryItemRowModel(
            id: item.id, name: item.name, detail: detail, detailIsCode: detailIsCode,
            footnote: footnote.isEmpty ? nil : footnote.joined(separator: " · "),
            statusText: statusText, statusTone: statusTone, tag: tag,
            path: item.path.isEmpty ? nil : item.path,
            help: help.joined(separator: "\n"), isMissing: false, finding: finding)
    }

    /// An item the lockfile lists that is not installed: greyed, "Missing", nothing to reveal.
    static func missingRow(_ lock: LockItem) -> LibraryItemRowModel {
        var detail = lock.description ?? ""
        var detailIsCode = false
        if detail.isEmpty, let command = lock.command, !command.isEmpty {
            detail = command
            detailIsCode = true
        }
        var footnote: [String] = []
        if let origin = originText(lock.source) { footnote.append(origin) }
        var help = ["In your saved snapshot, not installed now."]
        if lock.source.hasPrefix("project:") { help.append("Project: " + String(lock.source.dropFirst("project:".count))) }
        if !lock.path.isEmpty { help.append(lock.path) }
        return LibraryItemRowModel(
            id: "missing" + "\u{1F}" + lock.key, name: lock.name, detail: detail, detailIsCode: detailIsCode,
            footnote: footnote.isEmpty ? nil : footnote.joined(separator: " · "),
            statusText: "Missing", statusTone: .neutral, tag: nil, path: nil,
            help: help.joined(separator: "\n"), isMissing: true, finding: nil)
    }

    /// "From plugin pdf@tools" or "Project ~/code/dunder" (the whole path, so two repos with the
    /// same folder name stay apart); nil for the user's own items.
    static func originText(_ source: String) -> String? {
        if source.hasPrefix("plugin:") { return "From plugin " + String(source.dropFirst("plugin:".count)) }
        if source.hasPrefix("project:") { return "Project " + String(source.dropFirst("project:".count)) }
        return nil
    }

    // MARK: - Needs a look (security findings, shown on the row they are about)

    /// The findings that put an item on "Needs a look", by item id, and how many items that is per section.
    private struct FindingSummary {
        var byItem: [String: LibraryFindingModel] = [:]
        var problems: [String: Int] = [:]
    }

    private static func findingModels(snapshot: LibrarySnapshot, expanded: Set<String>) -> FindingSummary {
        var itemsById: [String: LibraryItem] = [:]
        for item in snapshot.items { itemsById[item.id] = item }

        var byItem: [String: [SecurityFinding]] = [:]
        for finding in snapshot.findings { byItem[finding.itemId, default: []].append(finding) }

        var summary = FindingSummary()
        for (itemId, findings) in byItem {
            guard let item = itemsById[itemId] else { continue }
            var top = SecurityLevel.info
            for finding in findings where finding.level > top { top = finding.level }
            // Only warnings and critical findings put an item on "Needs a look".
            if top < SecurityLevel.warning { continue }
            // Most serious first, then file and line.
            let sorted = findings.sorted { a, b in
                if a.level != b.level { return a.level > b.level }
                if a.file != b.file { return a.file < b.file }
                return a.line < b.line
            }
            let opened = expanded.contains(findingKey(item.id))
            summary.byItem[itemId] = LibraryFindingModel(
                levelWord: top.word, tone: top == .critical ? .crit : .warn,
                firstReason: sorted.first?.reason ?? "",
                buttonTitle: opened ? "Hide" : SkillsScreenText.showMeTitle,
                details: sorted.map { $0.displayLine }, isExpanded: opened, itemId: item.id)
            summary.problems[sectionId(for: item.kind), default: 0] += 1
        }
        return summary
    }

    // MARK: - Instruction files

    /// The global and per-profile files always get a row. A repo gets one when its files can be
    /// compared (they are in sync or different). The many repos that have a single instruction file
    /// have nothing to say, so they are folded into one quiet line at the end.
    /// - build: false while the section is closed (the default): only the count is worked out.
    /// - showAll: every row (up to maxInstructionRows) instead of the first few; the quiet line stays last.
    private static func instructionRows(_ groups: [InstructionGroup], now: Date, build: Bool,
                                        showAll: Bool) -> (rows: [LibraryInstructionRowModel], count: Int, more: Int) {
        var shown: [InstructionGroup] = []
        var single: [InstructionGroup] = []
        for group in groups {
            if !group.isGlobal && group.drift == .onlyOne {
                single.append(group)
            } else {
                shown.append(group)
            }
        }
        let count = min(shown.count, maxInstructionRows) + (single.isEmpty ? 0 : 1)
        if !build { return (rows: [], count: count, more: 0) }
        var rows: [LibraryInstructionRowModel] = []
        let limit = showAll ? maxInstructionRows : firstRows
        for group in shown.prefix(limit) {
            rows.append(instructionRow(group, now: now))
        }
        if !single.isEmpty { rows.append(singleFileRow(single)) }
        // Rows left out: past the first few, or past the cap.
        return (rows: rows, count: count, more: max(0, min(shown.count, maxInstructionRows) - min(shown.count, limit)))
    }

    /// "12 repos with one instruction file": no drift word, the repo names in the tooltip.
    private static func singleFileRow(_ groups: [InstructionGroup]) -> LibraryInstructionRowModel {
        var perName: [String: Int] = [:]
        for group in groups {
            var seen = Set<String>()
            for file in group.files where seen.insert(file.name).inserted { perName[file.name, default: 0] += 1 }
        }
        let filesLine = perName.keys.sorted().map { "\($0) in \(perName[$0] ?? 0)" }.joined(separator: " · ")
        let noun = groups.count == 1 ? "repo" : "repos"
        var help: [String] = ["Nothing to compare in these repos: each has one instruction file."]
        for group in groups.prefix(40) { help.append(group.title) }
        if groups.count > 40 { help.append("and \(groups.count - 40) more") }
        return LibraryInstructionRowModel(
            id: "repos-one-file", title: "\(groups.count) \(noun) with one instruction file", filesLine: filesLine,
            driftWord: "", driftTone: .neutral, readBy: nil, help: help.joined(separator: "\n"), path: nil)
    }

    static func instructionRow(_ group: InstructionGroup, now: Date) -> LibraryInstructionRowModel {
        var names: [String] = []
        for file in group.files where !names.contains(file.name) { names.append(file.name) }
        var filesLine = names.joined(separator: " + ")
        var totalSize: UInt64 = 0
        for file in group.files { totalSize += file.size }
        filesLine += " · " + Fmt.bytes(totalSize)
        if let newest = group.files.compactMap({ $0.modified }).max() {
            filesLine += " · edited " + Fmt.relative(from: newest, now: now)
        }

        let word = InstructionRules.driftWord(group.drift, files: group.files)
        let tone: Tone
        switch group.drift {
        case .inSync: tone = .good
        case .different: tone = .warn
        case .onlyOne: tone = .neutral
        }

        var help: [String] = [group.title + " · " + names.joined(separator: " + ") + " · " + word]
        for file in group.files {
            var line = file.name + " · " + Fmt.bytes(file.size)
            if let modified = file.modified { line += " · edited " + Fmt.relative(from: modified, now: now) }
            if file.isSymlink { line += " · link" }
            help.append(line)
            help.append(file.path)
        }

        return LibraryInstructionRowModel(
            id: group.id, title: group.title, filesLine: filesLine,
            driftWord: capitalized(word), driftTone: tone,
            readBy: group.readers.isEmpty ? nil : "Read by: " + group.readers.joined(separator: ", "),
            help: help.joined(separator: "\n"), path: group.files.first?.path)
    }

    /// "in sync" becomes "In sync" (only the first letter; file names keep their case).
    private static func capitalized(_ text: String) -> String {
        guard let first = text.first else { return text }
        return String(first).uppercased() + String(text.dropFirst())
    }

    // MARK: - Compare card

    static func compareCard(_ result: LibraryCompareResult, now: Date) -> LibraryCompareCardModel {
        var subtitle: [String] = []
        if let created = result.createdAt { subtitle.append("Saved " + Fmt.relative(from: created, now: now)) }
        if !result.appVersion.isEmpty { subtitle.append("Keel " + result.appVersion) }
        subtitle.append("\(result.sameCount) match")

        var groups: [LibraryCompareGroupModel] = []
        if !result.missing.isEmpty {
            let lines = result.missing.map {
                describe(name: $0.name, kind: $0.kind, agent: $0.agent, profile: $0.profile)
            }
            groups.append(compareGroup(id: "missing", title: "Missing", note: "In the file, not installed here.", lines: lines))
        }
        if !result.changed.isEmpty {
            let lines = result.changed.map {
                describe(name: $0.name, kind: $0.kind.rawValue, agent: $0.agent.rawValue, profile: $0.profile)
            }
            groups.append(compareGroup(id: "changed", title: "Changed", note: "Installed here with different content.", lines: lines))
        }
        if !result.added.isEmpty {
            let lines = result.added.map {
                describe(name: $0.name, kind: $0.kind.rawValue, agent: $0.agent.rawValue, profile: $0.profile)
            }
            groups.append(compareGroup(id: "new", title: "New", note: "Installed here, not in the file.", lines: lines))
        }

        return LibraryCompareCardModel(
            title: "Compared with " + result.fileName,
            subtitle: subtitle.joined(separator: " · "),
            groups: groups,
            matchText: groups.isEmpty ? "Everything in that file matches what is installed here." : nil)
    }

    private static func compareGroup(id: String, title: String, note: String, lines: [String]) -> LibraryCompareGroupModel {
        let shown = Array(lines.prefix(maxCompareLines))
        return LibraryCompareGroupModel(id: id, title: "\(title) · \(lines.count)", note: note, lines: shown,
                                        moreCount: max(0, lines.count - shown.count))
    }

    /// "pdf · skill · Claude Code · Work". Unknown kinds or tools from a newer lockfile show as written.
    private static func describe(name: String, kind: String, agent: String, profile: String) -> String {
        let kindText = LibraryKind(rawValue: kind)?.noun(1) ?? kind
        let agentText = LibraryAgent(rawValue: agent)?.displayName ?? agent
        var parts = [name, kindText, agentText]
        if !profile.isEmpty { parts.append(profile) }
        return parts.joined(separator: " · ")
    }
}
