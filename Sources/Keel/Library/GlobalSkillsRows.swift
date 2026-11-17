// GlobalSkillsRows.swift
// Layer: Features (display models for the "Your skills" section of the Skills tab, the "Needs attention" skill
// rows, and the "Use your skills everywhere" card).
// Plain values the SwiftUI views draw: strings, a tone, a few button choices. No KeelCore types leak out
// (the builder below is the only place that reads them), so the view files never import KeelCore.
// In React terms: the props of GlobalSkillsSection and GlobalSkillsCard, already formatted as text.
//
// Words: the screen says "Use everywhere", "Works in", "Needs a fix" and "Fix". The technical words (link, hash,
// ~/.agents/skills, "Two versions", "Unlink from Claude") appear only inside a row's Details. The code keeps
// its first names (global, makeGlobal, removeFromGlobal).
import Foundation
import KeelCore

// MARK: - Section

/// What a row's button does. The view sends this back to the view model.
enum GlobalSkillButton: String {
    /// The Use everywhere switch turned on (was "Make global").
    case makeGlobal
    /// The Use everywhere switch turned off (was "Remove from global").
    case removeFromGlobal
    case removeLink
    case findIt
    /// "Link into Claude": a skill in use everywhere that Keel did not add to every account yet (opens the confirm card).
    case linkIntoClaude
    /// "Unlink from Claude": only the Claude links Keel made for a skill that is not Keel's.
    case unlinkFromClaude
}

/// One button of a row (the "Fix" button, or one inside Details). A `kind` of nil opens the row's Details (the
/// fix needs a choice there: which of two versions to use).
struct GlobalSkillButtonModel: Identifiable {
    var id: String
    var title: String
    var kind: GlobalSkillButton?
}

/// One version of a skill that exists in two different versions ("Use this one", inside Details).
struct GlobalSkillVersionModel: Identifiable {
    /// The folder path (the version's identity).
    var id: String
    /// "Project dunder", "Work · Claude".
    var label: String
    /// "a1b2c3d4 · ~/code/dunder/.claude/skills/deploy".
    var detail: String
}

/// What the right end of a row shows.
enum GlobalSkillSwitchState {
    /// Use everywhere is off; turning it on opens the confirm card.
    case off
    /// Use everywhere is on; turning it off opens the confirm card.
    case on
    /// On, but the folder in ~/.agents/skills is the user's own: Keel does not remove it, so the switch is fixed.
    case lockedOn
    /// A problem row: "Needs a fix" and a Fix button take the switch's place.
    case hidden
}

/// One skill name.
struct GlobalSkillRowModel: Identifiable {
    var id: String
    var name: String
    /// The one-line description ("" when the skill has none).
    var detail: String
    /// "Works in: Claude Code (Work), Codex".
    var worksIn: String
    /// "Needs a fix" or "Check first" (a critical finding); "" otherwise. Always a word; the tone only backs it up.
    var statusWord: String
    var statusTone: Tone
    /// One plain sentence about the problem, nil when the row is fine.
    var problemLine: String?
    /// A quiet extra sentence (why the switch cannot be turned off), nil mostly.
    var note: String?
    var switchState: GlobalSkillSwitchState
    /// The Fix button of a problem row. nil when there is nothing safe to offer here.
    var fix: GlobalSkillButtonModel?
    /// Whether Details is open (kept in PanelUIState, so "Show me" can open it).
    var detailsOpen: Bool
    /// The technical lines inside Details: where it lives, how it is linked, "also in project B (same)".
    /// Only built while Details is open.
    var detailLines: [String]
    /// The actions under Details (Remove link, Find it, Link into Claude, ...). Use everywhere is the switch.
    var buttons: [GlobalSkillButtonModel]
    var versions: [GlobalSkillVersionModel]
}

/// One line of "Needs attention": a skill in a problem state, in one sentence, with one button.
struct SkillAttentionRowModel: Identifiable {
    /// The skill's name.
    var id: String
    /// "'deploy' has two different versions. Choose the one to use everywhere."
    var text: String
    /// "Fix" when one tap starts the fix (it opens its confirm card), "Show me" when a choice comes first.
    var buttonTitle: String
    /// nil = "Show me": open the skill's row in the list, with its Details.
    var kind: GlobalSkillButton?
}

/// Everything the section draws.
struct GlobalSkillsContent {
    /// False until a Library scan has produced the numbers (the section is not drawn).
    var isReady: Bool
    /// "Your skills".
    var heading: String
    /// "Use everywhere is on for 4 of 23 skills."
    var useLine: String
    /// "Use all mine everywhere…"; nil when there is nothing left to turn on.
    var makeAllTitle: String?
    /// "Keep every account up to date".
    var syncTitle: String
    /// One line on what it does.
    var syncExplanation: String
    var syncOn: Bool
    /// "No skills found yet..." when the list is empty, else nil.
    var emptyNote: String?
    /// The word beside each switch ("Use everywhere").
    var switchTitle: String
    var rows: [GlobalSkillRowModel]
    /// Skills in a problem state, for "Needs attention" (at most `maxAttention`).
    var attention: [SkillAttentionRowModel]
    /// Problem skills left out of `attention`.
    var attentionMore: Int
    /// All the skills there are, shown or not ("Show all 34").
    var totalCount: Int
    /// Rows left out to keep the screen light.
    var moreCount: Int
    /// True when every row is shown and there are more than the usual cap: "Show fewer" is offered.
    var canCollapse: Bool
    /// True while a change or a scan runs: the switches and buttons wait.
    var isBusy: Bool

    static let hidden = GlobalSkillsContent(isReady: false, heading: "", useLine: "", makeAllTitle: nil, syncTitle: "",
                                            syncExplanation: "", syncOn: false, emptyNote: nil, switchTitle: "",
                                            rows: [], attention: [], attentionMore: 0, totalCount: 0, moreCount: 0,
                                            canCollapse: false, isBusy: false)
}

// MARK: - The "Use your skills everywhere" card

/// One checkbox row: yours ticked, the others unticked with a plain reason.
struct GlobalSkillsCardRowModel: Identifiable {
    var id: String
    var name: String
    /// "Project dunder", or "Project dunder · Changed by someone else".
    var detail: String
    /// The technical link line ("link to project dunder/.claude/skills/skill-1"), for the row's tooltip.
    var help: String
    var isOn: Bool
    var canTick: Bool
}

struct GlobalSkillsCardModel {
    /// "Use your skills everywhere".
    var title: String
    /// What using a skill everywhere means for the skill's own project (GlobalSkillsText.makeAllWarning).
    var warning: String
    /// Which skills start ticked (GlobalSkillsText.makeAllTickRule).
    var tickRule: String
    /// One list: yours (ticked) first, then the others, then the ones that need a choice first.
    var rows: [GlobalSkillsCardRowModel]
    /// "Nothing is moved or copied. You see the details before anything changes."
    var footer: String
    /// "Use 9 skills everywhere…" (the next step is the confirm card).
    var confirmLabel: String
    var canConfirm: Bool
}

// MARK: - Builder

enum GlobalSkillsContentBuilder {

    /// Rows past this many are not drawn ("Show all N"); the screen stays light with hundreds of skills.
    static let maxRows = 10
    /// Problem skills listed under "Needs attention" (the rest are marked in the list).
    static let maxAttention = 12

    /// The key in PanelUIState.libraryExpanded that says a skill's Details are open.
    static func detailsKey(_ name: String) -> String { "skill:" + name }

    /// - showAll: every row is drawn (the list is long); false keeps the first `maxRows`.
    /// - openDetails: the `detailsKey`s that are open (the technical lines are only built for those rows).
    static func build(state: GlobalSkillsState, isReady: Bool, isBusy: Bool, showAll: Bool,
                      openDetails: Set<String>, home: String) -> GlobalSkillsContent {
        guard isReady else { return GlobalSkillsContent.hidden }
        let entries = state.inventory.entries.sorted { (a: GlobalSkillEntry, b: GlobalSkillEntry) -> Bool in
            let ra = rank(a)
            let rb = rank(b)
            if ra != rb { return ra < rb }
            return a.name.lowercased() < b.name.lowercased()
        }
        var rows: [GlobalSkillRowModel] = []
        let shown: [GlobalSkillEntry] = showAll ? entries : Array(entries.prefix(maxRows))
        for entry in shown {
            rows.append(row(for: entry, state: state, home: home,
                            detailsOpen: openDetails.contains(detailsKey(entry.name))))
        }
        let ready = state.inventory.readyToMake.count
        let problems = entries.filter { (entry: GlobalSkillEntry) -> Bool in needsFix(entry) }
        var attention: [SkillAttentionRowModel] = []
        for entry in problems.prefix(maxAttention) {
            if let line = attentionRow(for: entry, state: state) { attention.append(line) }
        }
        return GlobalSkillsContent(
            isReady: true,
            heading: GlobalSkillsText.heading,
            useLine: GlobalSkillsText.useEverywhereLine(on: state.inventory.globalCount, total: entries.count),
            makeAllTitle: ready > 0 ? GlobalSkillsText.makeAllTitle : nil,
            syncTitle: GlobalSkillsText.syncTitle,
            syncExplanation: GlobalSkillsText.syncExplanation,
            syncOn: state.syncOn,
            emptyNote: entries.isEmpty ? GlobalSkillsText.emptyNote : nil,
            switchTitle: GlobalSkillsText.switchTitle,
            rows: rows,
            attention: attention,
            attentionMore: max(0, problems.count - attention.count),
            totalCount: entries.count,
            moreCount: max(0, entries.count - rows.count),
            canCollapse: showAll && entries.count > maxRows,
            isBusy: isBusy)
    }

    /// Skills in use everywhere that are not in every Claude account yet, two versions and a broken link: each
    /// shows "Needs a fix". (A critical finding says "Check first" and is not counted here.)
    static func needsFix(_ entry: GlobalSkillEntry) -> Bool {
        switch entry.status {
        case .conflict, .brokenLink: return true
        case .global: return !entry.missingIn.isEmpty
        case .notGlobal, .blocked: return false
        }
    }

    /// Skills that need a fix first, then the ones that can be turned on, then the ones already on.
    private static func rank(_ entry: GlobalSkillEntry) -> Int {
        if needsFix(entry) { return 0 }
        switch entry.status {
        case .blocked: return 2
        case .notGlobal: return 3
        case .global: return 4
        case .conflict, .brokenLink: return 0
        }
    }

    /// The Fix action of a problem skill: what one tap does (nil = a choice is needed first, so "Show me").
    private static func fixKind(for entry: GlobalSkillEntry, state: GlobalSkillsState) -> GlobalSkillButton? {
        switch entry.status {
        case .global:
            return entry.missingIn.isEmpty ? nil : .linkIntoClaude
        case .brokenLink:
            guard entry.globalLinkMadeByKeel else { return nil }
            return state.moved[entry.name] != nil ? .findIt : .removeLink
        case .conflict, .notGlobal, .blocked:
            return nil
        }
    }

    /// One line of "Needs attention" for a problem skill.
    private static func attentionRow(for entry: GlobalSkillEntry, state: GlobalSkillsState) -> SkillAttentionRowModel? {
        guard let text = GlobalSkillsText.attentionLine(for: entry) else { return nil }
        let kind = fixKind(for: entry, state: state)
        return SkillAttentionRowModel(id: entry.name, text: text,
                                      buttonTitle: kind == nil ? SkillsScreenText.showMeTitle : SkillsScreenText.fixTitle,
                                      kind: kind)
    }

    private static func row(for entry: GlobalSkillEntry, state: GlobalSkillsState, home: String,
                            detailsOpen: Bool) -> GlobalSkillRowModel {
        var word = ""
        var tone = Tone.neutral
        var switchState = GlobalSkillSwitchState.off
        var note: String? = nil
        var buttons: [GlobalSkillButtonModel] = []
        var versions: [GlobalSkillVersionModel] = []
        let stop = GlobalSkillButtonModel(id: "stop", title: "Stop using everywhere", kind: .removeFromGlobal)
        switch entry.status {
        case .global:
            switchState = entry.globalLinkMadeByKeel ? .on : .lockedOn
            if entry.hasCriticalFinding {
                word = "Check first"
                tone = Tone.warn
            }
            if !entry.globalLinkMadeByKeel {
                note = "You added this yourself, so Keel leaves it on."
                if entry.claudeLinkCount > 0 {
                    buttons.append(GlobalSkillButtonModel(id: "unlink", title: "Unlink from Claude", kind: .unlinkFromClaude))
                }
            }
            if !entry.missingIn.isEmpty {
                // In use everywhere, but not in every Claude account: one plain "Needs a fix" with a Fix button.
                // The switch steps aside, so Stop using everywhere stays reachable in Details.
                word = "Needs a fix"
                tone = Tone.warn
                switchState = .hidden
                if entry.globalLinkMadeByKeel { buttons.insert(stop, at: 0) }
                buttons.append(GlobalSkillButtonModel(id: "link", title: "Link into Claude", kind: .linkIntoClaude))
            }
        case .notGlobal:
            switchState = .off
        case .blocked:
            word = "Check first"
            tone = Tone.warn
            switchState = .off
        case .conflict:
            word = "Needs a fix"
            tone = Tone.warn
            switchState = .hidden
            for source in entry.sources.prefix(4) {
                // Two versions in two projects often sit at the same path inside their repo: show that
                // folder (".agents/skills/deploy"), because the end of a long path is what gets cut.
                var place = LibraryPathRules.tildify(source.path, home: home)
                if source.kind == SkillSourceKind.project, let repo = source.repoPath,
                   source.path.hasPrefix(repo + "/") {
                    place = String(source.path.dropFirst(repo.count + 1))
                }
                versions.append(GlobalSkillVersionModel(id: source.path, label: source.label,
                                                        detail: LibraryHasher.short(source.hash) + " \u{00B7} " + place))
            }
        case .brokenLink:
            word = "Needs a fix"
            tone = Tone.warn
            switchState = .hidden
            if entry.globalLinkMadeByKeel {
                buttons.append(GlobalSkillButtonModel(id: "removeLink", title: "Remove link", kind: .removeLink))
                if state.moved[entry.name] != nil {
                    buttons.append(GlobalSkillButtonModel(id: "find", title: "Find it", kind: .findIt))
                }
            }
        }
        // The Fix button: one tap starts the fix (a confirm card follows). Two versions need a choice, so Fix
        // opens Details, where each version has "Use this one".
        var fix: GlobalSkillButtonModel? = nil
        if switchState == .hidden {
            switch entry.status {
            case .conflict:
                fix = GlobalSkillButtonModel(id: "fix", title: SkillsScreenText.fixTitle, kind: nil)
            case .global, .brokenLink:
                if let kind = fixKind(for: entry, state: state) {
                    fix = GlobalSkillButtonModel(id: "fix", title: SkillsScreenText.fixTitle, kind: kind)
                }
            case .notGlobal, .blocked:
                break
            }
        }
        var detail = ""
        if let text = entry.description, !text.isEmpty { detail = text }
        var lines: [String] = []
        if detailsOpen {
            lines.append(GlobalSkillsText.statusLine(for: entry, home: home))
            lines.append(contentsOf: GlobalSkillsText.notes(for: entry, accountCount: state.accountCount))
        }
        return GlobalSkillRowModel(id: entry.name, name: entry.name, detail: detail,
                                   worksIn: GlobalSkillsText.worksIn(for: entry, accountCount: state.accountCount),
                                   statusWord: word, statusTone: tone,
                                   problemLine: GlobalSkillsText.problemLine(for: entry), note: note,
                                   switchState: switchState, fix: fix, detailsOpen: detailsOpen,
                                   detailLines: lines, buttons: buttons, versions: versions)
    }

    // MARK: Card

    static func card(draft: GlobalSkillsDraft) -> GlobalSkillsCardModel {
        let all = draft.rows + draft.others + draft.held
        let chosen = all.filter { $0.isOn }.count
        let noun = chosen == 1 ? "skill" : "skills"
        return GlobalSkillsCardModel(
            title: GlobalSkillsText.cardTitle,
            warning: GlobalSkillsText.makeAllWarning,
            tickRule: GlobalSkillsText.makeAllTickRule,
            rows: all.map { (row: GlobalSkillsDraftRow) -> GlobalSkillsCardRowModel in cardRow(row) },
            footer: "Nothing is moved or copied. You see the details before anything changes.",
            confirmLabel: chosen == 0 ? "Nothing ticked" : "Use \(chosen) \(noun) everywhere\u{2026}",
            canConfirm: chosen > 0)
    }

    private static func cardRow(_ row: GlobalSkillsDraftRow) -> GlobalSkillsCardRowModel {
        var parts: [String] = []
        if !row.sourceLabel.isEmpty { parts.append(row.sourceLabel) }
        if !row.reason.isEmpty { parts.append(row.reason) }
        return GlobalSkillsCardRowModel(id: row.id, name: row.name, detail: parts.joined(separator: " \u{00B7} "),
                                        help: row.detail, isOn: row.isOn, canTick: row.canTick)
    }
}
