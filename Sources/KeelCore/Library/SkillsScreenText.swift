// SkillsScreenText.swift
// Layer: KeelCore / Library (pure words). No files, no UI, no clock.
// The words of the Skills tab that are not about one skill: the title and subtitle, the "How skills work"
// explainer and its "Learn more", "Needs attention", and the one-line meaning of each
// list under the skills (connected tools, plugins, commands, hooks, instruction files). They live here (not in the SwiftUI files) so a test can check them for jargon. The words about
// one skill (Use everywhere, Works in, the toasts) are in GlobalSkillsRules.swift (`GlobalSkillsText`).
//
// The rule for the main screen: plain words. "global", "ledger", "lockfile", "hash" and paths such as
// ~/.agents/skills appear only inside a row's Details, a confirm card's list, or the "Learn more" sentence.
// (The explainer's third line says "link" on purpose: it is the one word that tells what Use everywhere does.)
import Foundation

public enum SkillsScreenText {

    // MARK: Header

    /// The tab's title (the tab bar says the same).
    public static let title = "Skills"

    /// Always visible under the title.
    public static let subtitle = "Instructions your agents can use, like 'how we write tests here'."

    // MARK: How skills work

    /// The title of the explainer; it opens and closes.
    public static let explainerTitle = "How skills work"

    /// The three numbered lines, in order.
    public static let explainerLines: [String] = [
        "A skill is a folder with a SKILL.md file: a name, when to use it, and the steps.",
        "Claude Code and Codex each look in their own folders, so a skill made for one is invisible to the other.",
        "Keel shows all of them here. Turn on Use everywhere and Keel adds a link so every agent and every account can use it. The original stays where it is."
    ]

    /// The small button under the lines, and what it says when it is open.
    public static let learnMoreTitle = "Learn more"
    public static let learnLessTitle = "Show less"

    /// The one sentence "Learn more" adds: where the folders are. The only place paths appear outside Details.
    public static let learnMore = "Claude Code reads ~/.claude/skills (each Claude account has its own skills folder) and .claude/skills inside a project; Codex reads ~/.agents/skills and ~/.codex/skills; Use everywhere adds a link in ~/.agents/skills and in each Claude account's skills folder."

    // MARK: Needs attention

    /// "2 skills need a look", "1 skill needs a look"; "things" when something else (an MCP server, a hook)
    /// is on the list too.
    /// - skillsOnly: every item on the list is a skill.
    public static func attentionTitle(count: Int, skillsOnly: Bool) -> String {
        let noun = skillsOnly ? (count == 1 ? "skill" : "skills") : (count == 1 ? "thing" : "things")
        return "\(count) \(noun) \(count == 1 ? "needs" : "need") a look"
    }

    /// The button of a problem row that opens the row in the list instead of fixing it at once.
    public static let showMeTitle = "Show me"
    public static let fixTitle = "Fix"

    // MARK: Skill files

    /// The closed list of every skill folder Keel found, by tool and account (with what changed since the snapshot).
    public static let skillFilesTitle = "Skill files by tool"
    public static let skillFilesSubtitle = "Every skill folder Keel found, by tool and account."

    // MARK: Other lists (shown directly under the skills, each one closed)

    /// (title, one plain line) of each list under the skills (Connected tools, Plugins, ...), by the id of the list.
    public static func addOn(id: String) -> (title: String, subtitle: String) {
        switch id {
        case "mcp":
            return ("Connected tools (MCP)", "Apps and services an agent can call.")
        case "plugins":
            return ("Plugins", "Bundles of skills and tools you installed.")
        case "commands":
            return ("Commands and helpers", "Shortcuts you type, and helper agents.")
        case "hooks":
            return ("Hooks", "Scripts that run at certain moments.")
        case "instructions":
            return ("Instruction files", "The notes each agent reads first (CLAUDE.md, AGENTS.md).")
        default:
            return (id, "")
        }
    }

    // MARK: Scan details

    public static let detailsTitle = "Scan details"
}
