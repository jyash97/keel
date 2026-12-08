// MemoryRows.swift
// Layer: Features. Display values for the Memory tab. Plain structs: every string, tone and
// colour choice (as a Swatch / Tone, never a Color) is decided in MemoryViewModel, so the SwiftUI
// views only draw what they are given.
import Foundation

/// Which legend colour something uses. The UI maps it to a colour token (Tk.swatch).
enum Swatch: Equatable {
    case category(Int)   // one of the 4 largest apps, by size rank
    case agents
    case leftovers
    case other
    case none
}

struct OwnerSegmentModel: Identifiable {
    var id: String { name }
    var name: String
    var fraction: Double
    var bytesText: String
    var swatch: Swatch
}

struct OverviewModel {
    var pressureWord: String
    var pressureTone: Tone
    /// "62.1" followed by " of 64 GB used".
    var usedNumber: String
    var usedRest: String
    var segments: [OwnerSegmentModel]
    /// "App 6.7 · Wired 2.1 · Compressed 2.9 · Cached 5.5 GB · Swap 3.8 GB"
    var caption: String

    /// "62.1 of 64 GB used", shown at the end of the heading.
    var usedText: String { usedNumber + usedRest }
}

/// One process row: two lines by default (line 1 name, pill, size and the stop icon; line 2 the one most useful
/// fact), the rest behind the row's own small "Details" fold.
struct ProcessRowModel: Identifiable {
    var id: Int32
    var name: String
    /// Monospaced only when the name is a command.
    var nameIsCommand: Bool
    var tagText: String
    var tagTone: Tone
    var memoryText: String
    /// Line 2, always shown. A leftover: "Quiet for 1h 36m · port 3000" (or its kind instead of the port); a live
    /// process: "CPU 4% · running 1h 40m".
    var summaryLine: String
    /// Behind Details, in order: for a leftover "CPU 0% · running 2h 5m", "Dev server :3000 · Started by node" and the
    /// reason ("Claude Code has closed · quiet for 1h 36m"); for a live process "Started by node" and a protection
    /// reason. May wrap to two lines each.
    var detailLines: [String]
    /// The command, cut for the row (behind Details, monospaced); the full text is its tooltip.
    var commandShort: String
    var commandFull: String
    /// True when the row gets a stop button (not protected, not a zombie, not Keel).
    var canStop: Bool
    /// Tooltip and accessibility label of the stop button: "Stop caffeinate (PID 82260)".
    var stopHelp: String
    /// Zombies and protected rows show a lock where the stop button would be.
    var showsLock: Bool
    /// Tooltip on the lock ("Zombie: already exited; only its parent can clear it").
    var lockHelp: String

    /// True when the row has anything behind its Details fold.
    var hasDetails: Bool { !detailLines.isEmpty || !commandShort.isEmpty }

    /// What VoiceOver reads for the row, whether or not Details is open: every line, folded or not, with the full
    /// command ("node, Left running, 412 MB, Quiet for 1h 36m · port 3000, CPU 0% · running 2h 5m, …, command: …").
    var spokenLabel: String {
        var parts = [name, tagText, memoryText, summaryLine] + detailLines
        if !commandFull.isEmpty { parts.append("command: \(commandFull)") }
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// The one icon button at the end of a group header.
enum GroupActionKind {
    /// Stop every stoppable process in the group (stop icon).
    case stopAll
    /// Quit the app the normal way, like Cmd-Q (power icon).
    case quitApp
}

struct GroupActionModel {
    var kind: GroupActionKind
    /// Tooltip and accessibility label: "Stop this session · 2 processes · 376 MB", "Quit Cursor".
    var help: String
}

/// The Jump icon on an agent group header: bring the session's tab, terminal, editor window or app to the front.
/// Only there when KeelCore `JumpTargetRules` found somewhere to jump to.
struct GroupJumpModel {
    /// Tooltip and accessibility label (`JumpText.help`): "Running in iTerm2. Bring its tab to the front".
    var help: String
}

struct GroupModel: Identifiable {
    var id: String
    var title: String
    var subtitle: String
    /// A short word that explains why the size is highlighted ("over 2 GB", "growing fast"), shown
    /// after the subtitle in the size's colour. nil while the size is unremarkable.
    var flag: String?
    var bytesText: String
    var bytesTone: Tone
    var fraction: Double
    var swatch: Swatch
    var isExpanded: Bool
    /// Only filled when the group is expanded (keeps the SwiftUI tree small).
    var rows: [ProcessRowModel]
    /// "and 3 more"
    var moreText: String?
    /// The icon button at the end of the header (nil: nothing in the group can be stopped).
    var action: GroupActionModel?
    /// The full text of the title and subtitle, shown as a tooltip. When set, the header shows the title
    /// and the subtitle on ONE line each (cut with "…"); nil keeps the subtitle free to wrap to two lines.
    var help: String? = nil
    /// The Jump icon, drawn before the action icon. nil: there is nothing to jump to (the app let go of the
    /// session, or none is known), or the group is not a session; the place of the icon stays empty then. Every group header keeps that place, so
    /// the sizes of all sections line up.
    var jump: GroupJumpModel? = nil
    /// A third line under the title, wrapping to at most three lines: the breakdown of the Codex
    /// background service ("Service 321 MB · 3 dev servers 9.6 GB (idle 3 h) · 2 MCP servers 70 MB").
    var extraLine: String? = nil
    /// When set, the subtitle may use this many lines instead of the usual rule (one line with `help`,
    /// two without). The Codex background service uses it so its words are not cut.
    var subtitleLines: Int? = nil
    /// A text button on its own line under the header, beside the toggle ("Stop 3 idle dev servers · 9.6 GB").
    var bulk: GroupBulkModel? = nil
    /// The command trees of the Codex background service, one row each, shown after the group's own rows.
    var treeRows: [ServiceTreeRowModel] = []
}

/// A text action under a group header (never inside the toggle area, so buttons are not nested).
struct GroupBulkModel {
    /// "Stop 3 idle dev servers · 9.6 GB"
    var label: String
    /// Tooltip and accessibility label.
    var help: String
}

/// One command the Codex background service started, with everything it started, as one row.
struct ServiceTreeRowModel: Identifiable {
    /// "tree:<pid>:<start>"
    var id: String
    /// Line 1: "Dev server · :3241".
    var title: String
    /// "idle 3 h" when no process of the tree used CPU for the idle threshold, else nil.
    var idleText: String?
    /// Line 2: the folder with ~ ("~/code/dunder"), nil when it is not known.
    var folderText: String?
    /// Line 3: "3.3 GB · 3 processes".
    var totalText: String
    /// "Started by Codex in dunder · Fix login".
    var startedByText: String
    /// "Possibly stuck: no CPU or network for 4 h" for a package install that did nothing for a long time.
    var stuckText: String?
    var isExpanded: Bool
    /// Only filled when the tree is open.
    var rows: [ProcessRowModel]
    /// "and 3 more"
    var moreText: String?
    var canStop: Bool
    /// Tooltip and accessibility label of the stop icon: "Stop this Dev server · 3 processes · 3.3 GB".
    var stopHelp: String
}

struct LeftoversModel {
    /// "Left running by agents"
    var title: String
    /// The plain line under the heading: what these are.
    var subtitle: String
    /// "2.4 GB can be freed"
    var trailing: String
    /// True when nothing is left running (the section is then not drawn at all).
    var isEmpty: Bool
    var groups: [GroupModel]
    /// "Stop 3 processes · 2.4 GB" (nil when nothing is stale)
    var cleanUpLabel: String?
    /// "2 more were left running recently. Keel waits until they are quiet before offering to stop them."
    var recentNote: String?
    /// "Keel stopped 12 chats Cursor left behind · 2.4 GB freed" (the opt-in automatic stop), nil when nothing was.
    var stoppedNote: String? = nil
    /// The line under the buttons: what is not stopped without a confirm (LeftBehindText.stopPromise).
    var promise: String = "Nothing is stopped until you confirm."
}

// MARK: - Quiet for a while

/// One row of "Quiet for a while": what it is, where it came from, how long it has been quiet.
struct IdleRowModel: Identifiable {
    var id: String
    /// "Session", "Dev server" ...: a word in a pill.
    var kindWord: String
    var name: String
    /// "Claude Code · iTerm2" or "Terminal", then "quiet for 3 h".
    var detailLine: String
    var memoryText: String
    /// Tooltip and accessibility label of the stop icon.
    var stopHelp: String
    /// False when every process of the row is one Keel never stops (protected, a zombie ...): the
    /// row stays listed, because it is still information, but the stop icon is switched off.
    var canStop: Bool = true
}

struct IdleSectionModel {
    /// "Quiet for a while"
    var title: String
    /// The plain line under the heading: what these are.
    var subtitle: String
    /// "2.4 GB"
    var trailing: String
    var rows: [IdleRowModel]
    /// One calm sentence under the list.
    var note: String
    /// The rest of the explanation, behind a closed "Details".
    var noteDetail: String
}

// MARK: - Docker

/// A word on a container row ("Quiet", "Folder gone"). The word is the signal; the tone only tints it.
struct ContainerTag: Identifiable {
    var id: String { text }
    var text: String
    var tone: Tone
}

struct ContainerRowModel: Identifiable {
    /// The short container id (12 hex characters).
    var id: String
    var name: String
    /// "postgres:16"
    var imageText: String
    /// "412 MB", or "no data" when Docker gave no numbers.
    var memoryText: String
    /// "CPU 0.4%"
    var cpuText: String
    /// "up 3 hours" (Docker's own words for how long it has run)
    var uptimeText: String
    /// "Compose: shop" or "Standalone"
    var projectText: String
    var tags: [ContainerTag]
    /// Why the tags are there ("Doing nothing · CPU under 1% for 1h 12m"). May wrap.
    var reasonLines: [String]
    /// Tooltip and accessibility label of the stop icon: "Stop shop-db-1 (container a1b2c3d4e5f6)".
    var stopHelp: String
}

/// The first row of the Docker section: the virtual machine all containers share.
struct DockerVMRowModel {
    /// "Docker VM"
    var title: String
    /// "4.1 GB"
    var sizeText: String
    var caption: String

    /// "Docker VM · 4.1 GB", read out as one phrase.
    var spoken: String { "\(title) · \(sizeText)" }
}

struct DockerSectionModel {
    var title: String
    /// "3 containers", plus "as of 4 min ago" when the reading is old.
    var trailing: String
    var vmRow: DockerVMRowModel?
    var rows: [ContainerRowModel]
    /// "and 3 more"
    var moreText: String?
    /// Shown when no container is running.
    var emptyText: String
    /// The reading is old (from an earlier visit to this tab): the stop icons are switched off
    /// until a fresh one arrives.
    var isStale: Bool = false
}
