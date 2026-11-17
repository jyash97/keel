// PanelUIState.swift
// Layer: Features.
// The small bits of "where was I" state that must survive the panel closing and opening again:
// which worktrees the user un-ticked, which protected ones they ticked, and which groups are open.
//
// Why it exists: the panel's SwiftUI tree and its view models are thrown away on every close (to
// save memory), so state stored in a view model was lost. After un-ticking five of 69 stale
// worktrees, any close, even one caused by switching to another app, would silently tick them all
// again and re-arm "Move 69 to Trash". This object is owned by AppModel (so it lives as long as the
// app), the view models read and write it, and it is never saved to disk.
//
// For a React developer: think of it as a tiny store that sits outside the components. It is not
// @Published on purpose; the view models call `objectWillChange.send()` themselves when they change
// it, which keeps this file free of Combine.
import Foundation

final class PanelUIState {
    /// Stale worktrees the user un-ticked (everything stale is ticked by default, so only the
    /// exceptions are stored). Keyed by `Worktree.id`.
    var deselectedWorktrees = Set<String>()
    /// Protected worktrees the user explicitly ticked for removal. Empty by default.
    var protectedSelected = Set<String>()
    /// Whether the "N protected worktrees" list is open.
    var protectedExpanded = false
    /// Memory tab groups that are open ("agent:123", "app:Cursor", "origin:Terminal").
    var expandedGroups = Set<String>()
    /// Whether the "N idle sessions" group on the Now tab is open.
    var idleExpanded = false
    /// Now tab folds that are open, one entry per account card: "idle:<card id>" (its idle sessions) and
    /// "usage:<card id>" (its daily-usage chart shows 14 days instead of the compact one). "idle:other" is the
    /// idle group of "Other sessions".
    var nowOpen = Set<String>()
    /// Library tab rows that are open: groups ("group:skills|claude|Work"), findings ("find:<item id>"), the nested
    /// "Skill files by tool" ("section:skills") and lists that show every row ("all:<list id>").
    var libraryExpanded = Set<String>()
    /// Skills tab sections the person opened ("skills", "mcp", "commands", "agents", "hooks", "plugins",
    /// "instructions"). Skills starts open; the rest start closed.
    var librarySectionsOpen: Set<String> = ["skills"]
    /// Skills tab sections the person closed. Only matters for a section with a problem: it opens itself
    /// unless it is in here.
    var librarySectionsClosed = Set<String>()
    /// Whether the "Advanced" fold at the bottom of Settings is open. Kept here so it does not close each
    /// time the panel is reopened, and so a link into Advanced can open it first.
    var advancedExpanded = false
    /// Whether "What's using memory" (the explorer folded at the bottom of the Memory tab) is open.
    var memoryExplorerExpanded = false
    /// Whether "What's sent" in Settings > Usage stats is open.
    var analyticsSentExpanded = false

    init() {}

    /// After each refresh: forget Memory groups that are no longer listed ("agent:<pid>",
    /// "app:<name>", "origin:<name>", and the command trees of the Codex service "tree:<pid>:<start>"),
    /// so a process id that is used again later does not open already expanded.
    func pruneExpanded(agentPids: [Int32], appNames: [String], origins: [String], treeIds: [String] = []) {
        if expandedGroups.isEmpty { return }
        var keep = Set<String>()
        for pid in agentPids { keep.insert("agent:\(pid)") }
        for name in appNames { keep.insert("app:\(name)") }
        for origin in origins { keep.insert("origin:\(origin)") }
        for id in treeIds { keep.insert(id) }
        expandedGroups.formIntersection(keep)
    }

    /// After a worktree scan: forget ids that no longer exist, so the sets cannot grow forever
    /// and a removed worktree's old tick cannot attach itself to a new one.
    func prune(toWorktreeIds ids: Set<String>) {
        deselectedWorktrees.formIntersection(ids)
        protectedSelected.formIntersection(ids)
    }
}
