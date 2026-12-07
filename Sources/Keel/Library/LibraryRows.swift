// LibraryRows.swift
// Layer: Features (display models for the Library tab).
// Plain values the SwiftUI views draw: strings, a badge, a tone. No KeelCore types leak out of
// here (apart from the badge helper below), so the view files never need to import KeelCore.
// `LibraryContentBuilder.swift` turns a scan result into these.
//
// In React terms: these are the props of the row components, already formatted as text.
import Foundation
import KeelCore

// MARK: - Badges

/// Which badge marks which tool. Claude Code and Codex reuse the ones from the menu bar and the
/// Now tab (see UsageProviders.swift); Gemini CLI and Cursor get outlined ones of their own. They
/// are letters in a square, not logos. The menu bar code is not touched.
enum LibraryBadges {
    static func badge(for agent: LibraryAgent) -> AgentBadge {
        switch agent {
        case .claude: return AgentBadge(letter: "C", style: .filled)
        case .codex: return AgentBadge(letter: "X", style: .outlined)
        case .gemini: return AgentBadge(letter: "G", style: .outlined)
        case .cursor: return AgentBadge(letter: "Cu", style: .outlined)
        }
    }
}

// MARK: - Header and scan details

/// The header (title and the always-visible subtitle), the "Details" at the bottom, and which items of the "Snapshot"
/// menu work.
struct LibrarySummaryModel {
    /// "Skills".
    var title: String
    /// "Instructions your agents can use, like 'how we write tests here'."
    var subtitle: String
    /// "12 skills · 5 connected tools · 2 commands": the compact summary under the title (empty while loading).
    var line: String
    /// How many things need a look, over every section (0 = nothing).
    var problemCount: Int
    /// "2 need a look"; nil when nothing needs a look. The view draws it as a button that opens those sections.
    var problemText: String?
    /// True when the "Details" disclosure at the bottom is open.
    var detailsOpen: Bool
    /// The technical lines inside Details: when it was scanned, and what the lockfile says
    /// ("Lockfile saved 2 d ago · 2 changed · 1 new · 1 missing", or "No lockfile yet"), then one
    /// sentence on what a snapshot is. Only built while Details is open.
    var detailsLines: [String]
    /// "Save a snapshot" needs a finished scan with something to write (or a saved snapshot to replace).
    var canSave: Bool
    /// "Export…" needs a finished scan with something installed.
    var canExport: Bool
    /// "Compare with a file…" only needs a finished scan (a fresh Mac with nothing installed can compare too).
    var canCompare: Bool
}

/// The "How skills work" box: three numbered lines and a "Learn more". Built from the words in KeelCore and the
/// remembered collapsed state (UserDefaults); not part of the cached content.
struct SkillsExplainerModel {
    var title: String
    var lines: [String]
    var isCollapsed: Bool
    var learnMoreTitle: String
    var learnLessTitle: String
    /// The one sentence "Learn more" opens (where the folders are).
    var learnMore: String
}

// MARK: - Items

/// One installed item (or one "missing" item from the lockfile).
struct LibraryItemRowModel: Identifiable {
    var id: String
    var name: String
    /// The second line: the description, or for MCP servers and hooks the masked command line.
    var detail: String
    /// True when `detail` is a command line (drawn in the monospaced font).
    var detailIsCode: Bool
    /// An optional third line: "needs GITHUB_TOKEN · From plugin pdf@tools".
    var footnote: String?
    /// "New", "Changed" or "Missing"; nil when the item matches the lockfile (or there is none).
    var statusText: String?
    var statusTone: Tone
    /// "Keel" for the hooks Keel installs, "Disabled" for a plugin that is switched off.
    var tag: String?
    /// "~/…" path to show in Finder; nil when there is nothing to reveal (a missing item).
    var path: String?
    /// The whole description, path, short hash and notes, for the tooltip (the hash is not drawn in the row).
    var help: String
    var isMissing: Bool
    /// A security finding of warning level or worse, shown on the row (nil = none).
    var finding: LibraryFindingModel?
}

/// What the security scan noticed about one item: its level as a word, the first reason, and a button that lists
/// every finding (file and line). Drawn on the item's own row, never in a separate list.
struct LibraryFindingModel {
    /// "Critical" or "Warning" (always a word; the tone only backs it up).
    var levelWord: String
    var tone: Tone
    var firstReason: String
    /// "Show me" (opens the findings), "Hide" when they are open.
    var buttonTitle: String
    /// Every finding as "SKILL.md:12 · Pipes a download straight into a shell".
    var details: [String]
    var isExpanded: Bool
    /// The item's id (the key that opens the findings).
    var itemId: String
}

/// One group row inside a section: a tool and profile ("Claude Code · Work") with its items.
struct LibraryGroupModel: Identifiable {
    var id: String
    var title: String
    var badge: AgentBadge
    /// "24".
    var countText: String
    /// "3 to review" when some item is new, changed or missing against the lockfile.
    var reviewText: String?
    var isExpanded: Bool
    /// The only group of its list: always open, drawn without a chevron.
    var isStatic: Bool
    /// Empty while the group is closed (rows are only built for open groups).
    var rows: [LibraryItemRowModel]
    /// Rows left out of `rows` ("Show all 24"): all but the first few, until Show all.
    var hiddenCount: Int
    /// Every row the group holds, for "Show all N".
    var rowTotal: Int
    /// True when every row is shown and there are more than the first few ("Show fewer").
    var canShowFewer: Bool
}

/// One section of the tab: Skills, Connected tools, Commands, Sub-agents, Hooks, Plugins or Instruction files.
/// Its header (title, count, one-line meaning, "Needs a look" pill) is always built; everything below is built
/// only while the section is open.
struct LibrarySectionModel: Identifiable {
    var id: String
    var title: String
    /// One plain line on what the kind is ("Apps and services your agents can call.").
    var subtitle: String
    /// "24", or "3 · 1 missing".
    var trailing: String
    /// How many are installed.
    var count: Int
    /// Things in this section that need a look (a security finding, or for Skills a skill that needs a fix).
    var problemCount: Int
    /// Skills starts open and the rest closed; a section with a problem opens itself (see PanelUIState).
    var isExpanded: Bool
    /// A one-line empty state, nil when there is something in the section.
    var emptyText: String?
    /// The items by tool and profile. Empty while the section is closed (nothing below a closed section is built).
    /// For Skills these are the files of "Skill files by tool", built only while that nested list is open.
    var groups: [LibraryGroupModel]
    /// Instruction files only: the rows (empty while closed).
    var instructions: [LibraryInstructionRowModel]
    /// Instruction rows left out ("Show all N").
    var instructionsMore: Int
    /// Skills only: the nested "Skill files by tool" list is open.
    var filesOpen: Bool
    /// Instruction files only: every row is shown and there are more than the first few.
    var canShowFewer: Bool
    /// One quiet line under the list: how many of Keel's own items were left out (Hooks); nil otherwise.
    var note: String? = nil
}

// MARK: - Suggestions, instructions

struct LibrarySuggestionRowModel: Identifiable {
    var id: String
    var text: String
}

/// One place with instruction files: the global ones, or one repo.
struct LibraryInstructionRowModel: Identifiable {
    var id: String
    /// "Global", "Claude Code · Work" or the repo name.
    var title: String
    /// "CLAUDE.md + AGENTS.md · edited 3 d ago".
    var filesLine: String
    /// "In sync", "Different" or "Only CLAUDE.md"; empty on the quiet "repos with one instruction file" line.
    var driftWord: String
    var driftTone: Tone
    /// "Read by: Claude Code, Codex"; nil when no tool is known to read these files.
    var readBy: String?
    /// "dunder · CLAUDE.md + AGENTS.md · different", plus the size and path of each file.
    var help: String
    /// The first file's "~/…" path, to show in Finder.
    var path: String?
}

// MARK: - Whole screen

enum LibraryPhase {
    /// No saved copy and no scan result yet.
    case loading
    /// A scan finished and found nothing.
    case empty
    case ready
}

struct LibraryContent {
    var phase: LibraryPhase
    var summary: LibrarySummaryModel
    var suggestions: [LibrarySuggestionRowModel]
    /// The seven sections in order (empty while loading). Security findings are on the rows inside them.
    var sections: [LibrarySectionModel]
    /// Quiet one-line remarks from the scan ("~/.claude.json is larger than 64 MB ...").
    var notes: [String]

    /// The section with this id.
    func section(_ id: String) -> LibrarySectionModel? { sections.first { $0.id == id } }
    /// The first section, top to bottom, that has something to look at (where "Needs a look" jumps to).
    var firstProblemSectionId: String? { sections.first { $0.problemCount > 0 }?.id }
}

// MARK: - Compare card

/// One list on the compare card: "Missing · 3" with its lines.
struct LibraryCompareGroupModel: Identifiable {
    var id: String
    var title: String
    /// One calm sentence under the title ("In the lockfile, not installed here").
    var note: String
    /// "pdf · skill · Claude Code · Work".
    var lines: [String]
    /// Lines left out ("and 12 more").
    var moreCount: Int
}

/// The overlay card that shows how this Mac compares with a lockfile the user picked.
struct LibraryCompareCardModel {
    var title: String
    var subtitle: String
    var groups: [LibraryCompareGroupModel]
    /// Shown instead of the groups when everything matches.
    var matchText: String?

    /// How many lines the groups hold (decides whether the card scrolls).
    var lineCount: Int {
        groups.reduce(0) { $0 + $1.lines.count + ($1.moreCount > 0 ? 1 : 0) + 2 }
    }
}
