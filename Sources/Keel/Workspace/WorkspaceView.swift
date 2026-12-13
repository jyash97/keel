// WorkspaceView.swift
// Layer: UI / Workspace. The "Workspace" tab (named Cleanup on the tab bar): finds old git worktrees
// (copies of a project that agents made) and offers to move them to the Trash (or delete them for good, a choice).
// Pure rendering from WorkspaceViewModel; every destructive button only asks the view model to show the confirm card.
// Look (from the design spec): a plain one-line subtitle, one big number ("4.2 GB in 6 old worktrees"),
// a raised list of branches with checkboxes, then buttons that name the action and the amount. Worktrees
// Keel keeps ("Kept safe: 3 — they have unsaved work") are marked with a lock and stay behind a collapsed row.
// The removal buttons are not in the scrolling list: WorkspaceActionBar pins them to the bottom of the tab.
// Under the results a closed "Folders and age" disclosure holds the folders Keel looks in and the days after which
// a worktree counts as old (the one home of both). The removal mode, "Move to Trash | Delete for good" (the Trash by
// default), is a segmented choice right above the main button; deleting for good draws that button in the destructive colour.
// Motion (DesignSystem/Motion.swift): removed worktrees fade and shrink out of the list (and come back with a small
// drop if a removal skipped them); the main button's words crossfade when the selection changes; "Folders and age"
// and "Kept safe" open with a turning chevron and a fade. Reduce Motion: fades only.
// Folders macOS does not let Keel read (a "Don't Allow" on Desktop, say) get a warning card above the results:
// "macOS isn't letting Keel read Desktop", with Ask again, Open System Settings and Remove folder.
import SwiftUI

struct WorkspaceView: View {
    @ObservedObject var vm: WorkspaceViewModel
    // Not private: a private property could make the memberwise init private.
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Sp.heading) {
            TabSubtitle(text: vm.tabSubtitle)
            VStack(alignment: .leading, spacing: Sp.section) {
                switch vm.phase {
                case .noFolders:
                    noFolders
                case .neverScanned:
                    neverScanned
                case .scanning:
                    scanning
                case .scanned:
                    scanned
                }
            }
        }
        // Only when worktree rows arrive or leave (a removal, a row put back); sizes coming in do not animate.
        .animation(Motion.opening(reduceMotion: reduceMotion), value: vm.staleIds)
    }

    // MARK: - Empty and in-progress states

    private var noFolders: some View {
        RowGroup {
            VStack(alignment: .leading, spacing: 0) {
                EmptyNote(icon: "folder.badge.plus", title: "No folders chosen yet",
                          subtitle: vm.noFoldersSubtitle)
                Button(vm.addFolderLabel) { vm.addFolder() }
                    .buttonStyle(KeelButtonStyle(kind: .primary))
                    // Under the note's words (row padding, icon column, gap).
                    .padding(.leading, EmptyNote.textInset)
                    .padding(.bottom, Sp.rowH)
            }
        }
    }

    private var neverScanned: some View {
        VStack(alignment: .leading, spacing: Sp.section) {
            RowGroup {
                VStack(alignment: .leading, spacing: 0) {
                    EmptyNote(icon: "square.stack.3d.up", title: "Find old copies of your projects",
                              subtitle: "Keel looks for worktrees you no longer use. Looking only reads; nothing is changed.")
                    Button("Find old copies") { vm.scan() }
                        .buttonStyle(KeelButtonStyle(kind: .primary))
                        .padding(.leading, EmptyNote.textInset)
                        .padding(.bottom, Sp.rowH)
                }
            }
            foldersAndAge
        }
    }

    // MARK: - Folders and age

    /// A closed disclosure: the folders Keel looks in (add, remove) and the days after which a worktree counts as
    /// old. Nothing in it is built while it is closed.
    private var foldersAndAge: some View {
        DetailsDisclosure(title: vm.foldersTitle) {
            RowGroup {
                ForEach(vm.folderRows) { row in
                    HStack {
                        Text(row.display)
                            .font(Typo.mono)
                            .foregroundStyle(Tk.text)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 8)
                        Button("Remove") { vm.removeFolder(row.id) }
                            .buttonStyle(KeelButtonStyle(kind: .ghost))
                    }
                    .padding(.horizontal, Sp.rowH)
                    .padding(.vertical, 4)
                    Hairline(inset: Sp.rowH)
                }
                HStack {
                    Button(vm.addFolderLabel) { vm.addFolder() }
                        .buttonStyle(KeelButtonStyle(kind: .secondary))
                    Spacer()
                }
                .padding(Sp.rowH)
                Hairline(inset: Sp.rowH)
                SettingRow(title: vm.staleDaysTitle, caption: vm.staleDaysCaption) {
                    StepperControl(label: vm.staleDaysTitle, valueText: vm.staleDaysText,
                                   canDecrease: vm.canDecreaseStaleDays, canIncrease: vm.canIncreaseStaleDays,
                                   onDecrease: { vm.stepStaleDays(-1) },
                                   onIncrease: { vm.stepStaleDays(1) })
                }
            }
        }
    }

    private var scanning: some View {
        RowGroup {
            EmptyNote(icon: "magnifyingglass", title: "Looking…",
                      subtitle: "Going through your project folders. This can take a minute.")
        }
    }

    // MARK: - Results

    private var scanned: some View {
        VStack(alignment: .leading, spacing: Sp.section) {
            // What the results below cannot include, before the results themselves.
            blockedSection
            summary
            // One quiet line while an action runs in the background; the list above is already updated. While the
            // sticky action bar is on screen the line is in the bar instead.
            if !vm.showsActionBar, let note = vm.actionNote {
                Text(note)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text3)
            }
            staleSection
            if vm.prunableCount > 0 { pruneRow }
            protectedSection
            // Settings come after the results, so the list is the first thing under the number.
            foldersAndAge
        }
    }

    /// One warning card per place macOS keeps Keel out of. Nothing is drawn when every folder could be read.
    @ViewBuilder
    private var blockedSection: some View {
        let cards = vm.blockedCards
        if !cards.isEmpty {
            VStack(alignment: .leading, spacing: Sp.heading) {
                ForEach(cards) { card in
                    BlockedFolderCard(model: card, askEnabled: vm.canAskAgain,
                                      onAskAgain: { vm.askAgain(card) },
                                      onOpenSettings: { vm.openFolderSettings() },
                                      onRemove: { vm.removeBlockedFolder($0) })
                }
            }
        }
    }

    /// "4.2 GB in 6 old worktrees" (28 pt number, 15 pt words) with the scan facts underneath. When nothing
    /// is old it says "Nothing to clean up" and why.
    private var summary: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                if vm.hasStale {
                    bigLine
                } else {
                    Text(vm.nothingToCleanText)
                        .font(Typo.title)
                        .foregroundStyle(Tk.text)
                    Text(vm.nothingToCleanReason)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text2)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(vm.subtitle)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button(vm.scanButtonLabel) { vm.scan() }
                .buttonStyle(KeelButtonStyle(kind: .secondary))
                .disabled(vm.isScanning || vm.isBusy)
        }
    }

    /// "4.2 GB in 6 old worktrees", or just "Measuring sizes…" (smaller) while the sizes are coming in.
    private var bigLine: Text {
        guard let suffix = vm.bigSuffix else {
            return Text(vm.bigNumber).font(Typo.title).foregroundColor(Tk.text2)
        }
        return Text(vm.bigNumber).font(Typo.big).foregroundColor(Tk.text)
            + Text(suffix).font(Typo.title).foregroundColor(Tk.text2)
    }

    /// The list of old worktrees and its buttons. Nothing is drawn when there are none: the summary above
    /// already says "Nothing to clean up".
    @ViewBuilder
    private var staleSection: some View {
        let rows = vm.staleRows
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: "Old worktrees")
                // Space, not hairlines, separates these rows (spec: hairlines last). The first row is the
                // "Select all" box: ticked when all are, a dash when some are; a click ticks all, or clears
                // all when everything is already ticked.
                RowGroup(verticalPad: 4) {
                    SelectAllRow(isOn: vm.allSelected, isMixed: vm.someSelected,
                                 detail: vm.selectionCountText, onToggle: { vm.toggleAll() })
                    Hairline()
                        .padding(.horizontal, Sp.rowH)
                    ForEach(rows) { row in
                        StaleRowView(model: row, onToggle: { vm.toggle(row.id) })
                            .keelTransition(.listItem)
                    }
                }
                // What the buttons in the sticky bar (WorkspaceActionBar, pinned under the list by PanelView) do.
                VStack(alignment: .leading, spacing: 4) {
                    Text(vm.removalFootnote)
                    Text(vm.nodeModulesCaption)
                }
                .font(Typo.meta)
                .foregroundStyle(Tk.text3)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, Sp.heading)
            }
        }
    }

    private var pruneRow: some View {
        RowGroup {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(vm.prunableTitle)
                        .font(Typo.name)
                        .foregroundStyle(Tk.text)
                    Text(vm.pruneExplanation)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text3)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Button(vm.pruneButtonLabel) { vm.requestPrune() }
                    .buttonStyle(KeelButtonStyle(kind: .secondary))
                    .disabled(vm.isBusy)
            }
            .padding(Sp.rowH)
        }
    }

    @ViewBuilder
    private var protectedSection: some View {
        let rows = vm.protectedRows
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                RowGroup {
                    DisclosureRow(title: vm.protectedDisclosureTitle, expanded: vm.protectedExpanded,
                                  leading: .icon("lock")) {
                        vm.toggleProtectedExpanded()
                    }
                    // Only build the rows when open, to keep the view tree small.
                    if vm.protectedExpanded {
                        VStack(spacing: 0) {
                            Hairline()
                            DividedList(items: rows, inset: Sp.rowH) { row in
                                ProtectedRowView(model: row,
                                                 onToggle: { vm.toggleProtected(row.id) },
                                                 onReveal: { vm.reveal(path: row.path) },
                                                 onTerminal: { vm.openInTerminal(path: row.path) })
                            }
                        }
                        .keelTransition(.reveal)
                    }
                }
                // "Remove N anyway" for the ticked ones is in the sticky bar (WorkspaceActionBar), so it stays in
                // view however long the list is. Separate from the main button, never pre-selected, never part of
                // "Select all".
            }
        }
    }
}

// MARK: - The sticky action bar

/// The main Move / Delete button, pinned to the bottom of the Cleanup tab so it is always in view while the list
/// scrolls. PanelView draws it between the scrolling content and the Agent Awake footer (only for the Cleanup tab),
/// so it never covers the last rows. It draws nothing when there is nothing to remove.
///
/// Kept to one row so the list gets the height: the full-width main button and, beside it, an Options menu with the
/// choices that change it (Move to Trash | Delete for good, Delete merged PR branches) and Remove node_modules. One
/// quiet line under them says what the button will do with those choices ("Moves to the Trash · branches stay"), so
/// nothing in the menu is a hidden setting; the confirm card then spells it out again before anything happens.
/// "Removing N worktrees…" shows above the row while a removal runs.
///
/// Ticked kept-safe worktrees get their red "Remove N anyway" here too, so it never scrolls out of view: in the main
/// button's place when no old worktree is ticked, or as its own row above when both are.
struct WorkspaceActionBar: View {
    @ObservedObject var vm: WorkspaceViewModel

    var body: some View {
        if vm.showsActionBar {
            VStack(spacing: 0) {
                Hairline()
                VStack(spacing: 6) {
                    if let note = vm.actionNote {
                        Text(note)
                            .font(Typo.meta)
                            .foregroundStyle(Tk.text2)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                    // Kept-safe worktrees ticked as well as old ones: their own red button sits above the main row.
                    if vm.hasProtectedSelection && vm.hasStaleSelection {
                        removeAnywayButton
                        Text(vm.protectedBarSummary)
                            .font(Typo.meta)
                            .foregroundStyle(Tk.critText)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.bottom, 4)
                    }
                    HStack(spacing: 8) {
                        if vm.hasProtectedSelection && !vm.hasStaleSelection {
                            // Only kept-safe ones ticked: their button takes the main place, rather than a
                            // disabled "Select old worktrees first" beside it.
                            removeAnywayButton
                        } else {
                            mainButton
                        }
                        WorkspaceOptionsMenu(vm: vm)
                    }
                    Text(summaryText)
                        .font(Typo.meta)
                        .foregroundStyle(summaryIsDestructive ? Tk.critText : Tk.text3)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .animation(Motion.fade, value: summaryText)
                }
                // The panel's 16 pt edges, so the button lines up with the list scrolling above it.
                .padding(.horizontal, Sp.pad)
                .padding(.vertical, 10)
            }
            .background(Tk.raise)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Cleanup actions")
        }
    }

    /// The line under the main row: what its button does.
    private var protectedInMainPlace: Bool { vm.hasProtectedSelection && !vm.hasStaleSelection }
    private var summaryText: String { protectedInMainPlace ? vm.protectedBarSummary : vm.removalSummary }
    private var summaryIsDestructive: Bool { protectedInMainPlace || vm.removalIsDestructive }

    /// "Remove 1 anyway · 1.3 GB" for the ticked kept-safe worktrees; the confirm card lists what is at stake.
    private var removeAnywayButton: some View {
        Button(vm.removeProtectedLabel) { vm.requestRemoveProtected() }
            .buttonStyle(KeelButtonStyle(kind: .destructive, fullWidth: true))
            .animation(Motion.fade, value: vm.removeProtectedLabel)
            .disabled(!vm.canRemoveProtected)
    }

    private var mainButton: some View {
        Button(vm.trashButtonLabel) { vm.requestTrash() }
            .buttonStyle(KeelButtonStyle(kind: vm.removalIsDestructive ? .destructive : .primary,
                                         fullWidth: true))
            // A new count or amount and the red / neutral switch crossfade in 150 ms instead of
            // snapping, so the change is noticed. Nothing moves.
            .animation(Motion.fade, value: vm.trashButtonLabel)
            .animation(Motion.fade, value: vm.removalIsDestructive)
            .disabled(!vm.canTrash)
    }
}

/// "Options" beside the main button: a native menu with the removal choice (a tick on the current one), the
/// branch choice (a tick when on) and Remove node_modules with its size. Locked while a removal runs or waits for a
/// scan, so a removal does what its card said.
private struct WorkspaceOptionsMenu: View {
    @ObservedObject var vm: WorkspaceViewModel

    var body: some View {
        Menu {
            Section("Old worktrees") {
                ForEach(vm.removalChoices) { choice in
                    Button(action: { vm.chooseRemoval(choice.id) }) {
                        if choice.isSelected {
                            Label(choice.title, systemImage: "checkmark")
                        } else {
                            Text(choice.title)
                        }
                    }
                }
            }
            Section {
                Button(action: { vm.toggleDeleteBranches() }) {
                    if vm.deleteBranchesOn {
                        Label(vm.deleteBranchesMenuTitle, systemImage: "checkmark")
                    } else {
                        Text(vm.deleteBranchesMenuTitle)
                    }
                }
            }
            Section {
                Button(vm.nodeModulesButtonLabel) { vm.requestTrashNodeModules() }
                    .disabled(!vm.canTrashNodeModules)
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Tk.text)
                // The main button's height (34 pt, full width implies large), so the row reads as one control.
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: Rad.button, style: .continuous).fill(Tk.raise2))
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(vm.removalChoiceLocked)
        .help("Move to Trash or delete for good, merged branches, node_modules")
        .accessibilityLabel(Text("Cleanup options"))
    }
}

// MARK: - Folders macOS does not let Keel read

/// "macOS isn't letting Keel read Desktop": a warning sign (the title says it in words too), one sentence, then
/// Ask again (only when it can work) and Open System Settings, and under them each scan folder in that place with a
/// quiet "Remove folder". Same look as the other alert cards: warn tint, group radius, no shadow.
private struct BlockedFolderCard: View {
    let model: BlockedFolderCardModel
    /// False while tccutil runs or a scan is reading the folders again.
    let askEnabled: Bool
    let onAskAgain: () -> Void
    let onOpenSettings: () -> Void
    let onRemove: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // The sign sits on the title's capital letters, so it stays on the first line when the title wraps.
            HStack(alignment: .firstTextBaseline, spacing: Sp.leadGap) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 13))
                    .foregroundStyle(Tk.warnText)
                    .frame(width: 16, height: 16)
                    .centeredOnCapHeight(Typo.bodySize)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.title)
                        .font(Typo.name)
                        .foregroundStyle(Tk.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(model.body)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text2)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                if model.canAskAgain {
                    Button("Ask again", action: onAskAgain)
                        .buttonStyle(KeelButtonStyle(kind: .primary))
                        .disabled(!askEnabled)
                }
                Button("Open System Settings", action: onOpenSettings)
                    .buttonStyle(KeelButtonStyle(kind: model.canAskAgain ? .secondary : .primary))
                Spacer(minLength: 0)
            }
            // Under the words: the 16 pt icon column and its gap.
            .padding(.leading, 16 + Sp.leadGap)
            ForEach(model.scanFolders) { folder in
                HStack(spacing: 8) {
                    Text(folder.display)
                        .font(Typo.mono)
                        .foregroundStyle(Tk.text2)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 8)
                    Button("Remove folder") { onRemove(folder.id) }
                        .buttonStyle(KeelButtonStyle(kind: .ghost))
                        .accessibilityLabel(Text("Remove folder \(folder.display)"))
                }
                .padding(.leading, 16 + Sp.leadGap)
            }
        }
        .padding(Sp.rowH)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Rad.group, style: .continuous).fill(Tk.warnSoft))
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Rows

/// "[x] Select all              9 of 12 selected". The whole row is the click target.
private struct SelectAllRow: View {
    let isOn: Bool
    let isMixed: Bool
    let detail: String
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(alignment: .firstTextBaseline, spacing: Sp.tileGap) {
                Checkbox(isOn: isOn, isMixed: isMixed)
                    .centeredOnCapHeight(Typo.bodySize)
                Text("Select all")
                    .font(Typo.name)
                    .foregroundStyle(Tk.text)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(detail)
                    .font(Typo.caption)
                    .foregroundStyle(Tk.text3)
                    .lineLimit(1)
            }
            .padding(.horizontal, Sp.rowH)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // The label stays "Select all"; the state is the value, as on every other tick box.
        .accessibilityLabel(Text("Select all, \(detail)"))
        .accessibilityValue(Text(isMixed && !isOn ? "Some selected" : (isOn ? "Selected" : "Not selected")))
    }
}

/// An old worktree: checkbox, branch (monospaced), "repo · why" and the size at the end.
private struct StaleRowView: View {
    let model: WorktreeRowModel
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            // The box and the size sit on the branch line, whatever the reason under it does.
            HStack(alignment: .firstTextBaseline, spacing: Sp.tileGap) {
                Checkbox(isOn: model.isSelected)
                    .centeredOnCapHeight(Typo.labelSize)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.title)
                        .font(Typo.mono)
                        .foregroundStyle(Tk.text)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(model.subtitle)
                        .font(Typo.caption)
                        .foregroundStyle(Tk.text3)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Text(model.sizeText)
                    .font(Typo.label)
                    .foregroundStyle(Tk.text)
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.horizontal, Sp.rowH)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text([model.title, model.subtitle, model.sizeText].filter { !$0.isEmpty }.joined(separator: ", ")))
        .accessibilityValue(Text(model.isSelected ? "Selected" : "Not selected"))
    }
}

/// A kept-safe worktree (unsaved changes, unpushed commits, locked or in use). A lock marks it;
/// it can only be removed through the explicit opt-in tick, and never when something runs inside.
private struct ProtectedRowView: View {
    let model: ProtectedRowModel
    let onToggle: () -> Void
    let onReveal: () -> Void
    let onTerminal: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            summary
            HStack(spacing: 4) {
                Button("Show in Finder", action: onReveal)
                    .buttonStyle(KeelButtonStyle(kind: .ghost))
                Button("Open in Terminal", action: onTerminal)
                    .buttonStyle(KeelButtonStyle(kind: .ghost))
            }
            // Under the branch: the 16 pt box column and its gap (the same text column as the old worktrees).
            .padding(.leading, 16 + Sp.tileGap)
        }
        .padding(.horizontal, Sp.rowH)
        .padding(.vertical, Sp.rowV)
        .background(model.isSelected ? Tk.raise2 : Color.clear)
    }

    /// Checkbox (or lock when something runs inside), name and the reason line.
    @ViewBuilder
    private var summary: some View {
        if model.isSelectable {
            Button(action: onToggle) { summaryContent }
                .buttonStyle(.plain)
                .accessibilityValue(Text(model.isSelected ? "Selected" : "Not selected"))
        } else {
            summaryContent
        }
    }

    private var summaryContent: some View {
        HStack(alignment: .firstTextBaseline, spacing: Sp.tileGap) {
            Group {
                if model.isSelectable {
                    Checkbox(isOn: model.isSelected)
                } else {
                    Image(systemName: "lock")
                        .font(.system(size: 12))
                        .foregroundStyle(Tk.warnFill)
                        .frame(width: 16, height: 16)
                        .accessibilityHidden(true)
                }
            }
            .centeredOnCapHeight(Typo.labelSize)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.title)
                    .font(Typo.mono)
                    .foregroundStyle(Tk.text)
                    .lineLimit(1)
                    .truncationMode(.middle)
                // The reason may wrap to two lines so it is never cut off.
                Text(model.reason)
                    .font(Typo.caption)
                    .foregroundStyle(Tk.text3)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if !model.meta.isEmpty {
                    Text(model.meta)
                        .font(Typo.caption)
                        .foregroundStyle(Tk.text3)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if let blocked = model.blockedText {
                    Text(blocked)
                        .font(Typo.caption)
                        .foregroundStyle(Tk.warnText)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Hit area rule: the whole row line toggles the checkbox.
        .contentShape(Rectangle())
    }
}
