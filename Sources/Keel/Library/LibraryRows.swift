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
    /// Empty while the group is closed (rows are only built for open groups).
    var rows: [LibraryItemRowModel]
    /// Rows left out of `rows` to keep the screen light ("and 40 more").
    var hiddenCount: Int
}

/// "Skill files by tool", or one of the other lists (Connected tools, Plugins, Commands and helpers, Hooks).
struct LibrarySectionModel: Identifiable {
    var id: String
    var title: String
    /// One plain line on what is in the list.
    var subtitle: String
    /// "24 items".
    var trailing: String
    /// Every list starts closed.
    var isExpanded: Bool
    /// Empty while the section is closed (nothing below a closed section is built).
    var groups: [LibraryGroupModel]
}

// MARK: - Needs attention, suggestions, instructions

/// One item the security scan noticed something about (one row of "Needs attention").
struct LibraryAttentionRowModel: Identifiable {
    var id: String
    var name: String
    var badge: AgentBadge
    /// True for a skill (the title of "Needs attention" says "skills" when every row is one).
    var isSkill: Bool
    /// "Critical" or "Warning" (always a word; the tone only backs it up).
    var levelWord: String
    var tone: Tone
    var firstReason: String
    /// "Show me" (opens the findings), "Hide" when they are open.
    var buttonTitle: String
    /// Every finding as "SKILL.md:12 · Pipes a download straight into a shell".
    var details: [String]
    var path: String?
    var isExpanded: Bool
}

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
    /// Security findings, for "Needs attention" (the skills in a problem state are in GlobalSkillsContent).
    var attention: [LibraryAttentionRowModel]
    /// Items with findings that are left out of `attention` ("and 3 more").
    var attentionMore: Int
    var suggestions: [LibrarySuggestionRowModel]
    /// The closed list "Skill files by tool" (nil when no skill folder was found). Its groups and rows are
    /// built only while it is open.
    var skillFiles: LibrarySectionModel?
    /// True when the other lists (connected tools, plugins, ...) are drawn: there is something besides skills.
    var addOnsOpen: Bool
    /// True when there is anything to put in the other lists (a list of items, or instruction files).
    var hasAddOns: Bool
    /// The other lists (each closed to start with); empty when there is nothing besides skills.
    var sections: [LibrarySectionModel]
    /// Empty while "Instruction files" is closed (the default).
    var instructions: [LibraryInstructionRowModel]
    /// How many rows that section holds, for its header (0 when there are no other lists).
    var instructionsCount: Int
    var instructionsOpen: Bool
    /// Repos with instruction files that are left out of `instructions`.
    var instructionsMore: Int
    /// Quiet one-line remarks from the scan ("~/.claude.json is larger than 64 MB ...").
    var notes: [String]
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
