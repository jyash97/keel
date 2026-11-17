// LibraryView.swift
// Layer: Library / UI. The "Skills" tab, in plain words: what a skill is, which skills need a look, every skill with
// one switch (Use everywhere) and where it works, and, folded away, the other things agents use. Pure rendering
// from LibraryViewModel (no KeelCore, no AppModel).
// Order, top to bottom: header (title, one-line subtitle, Rescan, Snapshot menu), How skills work, Needs attention
// (only when something needs a look), Your skills (the list, with Skill files by tool closed under it), Suggestions,
// the other lists (each closed: connected tools, plugins, commands, hooks, instruction files), Details, notes.
// Technical detail (hashes, lockfile, ~/.agents/skills) lives in "Details", "Learn more" or tooltips.
// There are no animations: lists open and close instantly.
import SwiftUI

struct LibraryView: View {
    @ObservedObject var vm: LibraryViewModel

    var body: some View {
        let content = vm.content
        let skills = vm.globalSkills
        VStack(alignment: .leading, spacing: Sp.section) {
            VStack(alignment: .leading, spacing: Sp.heading) {
                header(content)
                if content.phase != .loading { explainer }
            }
            if content.phase == .loading {
                loading
            } else {
                if content.phase == .empty { empty }
                attention(content, skills: skills)
                yourSkills(content, skills: skills)
                suggestions(content)
                addOns(content)
                scanDetails(content)
                notes(content)
            }
        }
    }

    // MARK: - Header

    /// "Skills", the one-line subtitle that is always visible, a small Rescan and the Snapshot menu
    /// (Save a snapshot, Export…, Compare with a file…).
    private func header(_ content: LibraryContent) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(content.summary.title)
                    .font(Typo.section)
                    .foregroundStyle(Tk.text)
                Spacer(minLength: 8)
                if vm.isScanning {
                    Text("Scanning\u{2026}")
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text3)
                        .lineLimit(1)
                } else {
                    TextButton(title: "Rescan", action: { vm.rescan() })
                }
                moreMenu(content)
            }
            Text(content.summary.subtitle)
                .font(Typo.meta)
                .foregroundStyle(Tk.text2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// A native menu (SwiftUI `Menu`). Each item keeps its confirm card: Save a snapshot asks before it
    /// replaces a different one.
    private func moreMenu(_ content: LibraryContent) -> some View {
        Menu {
            Button("Save a snapshot") { vm.saveLockfile() }
                .disabled(!content.summary.canSave)
            Button("Export\u{2026}") { vm.exportLockfile() }
                .disabled(!content.summary.canExport)
            Button("Compare with a file\u{2026}") { vm.compareWithFile() }
                .disabled(!content.summary.canCompare)
        } label: {
            Text("Snapshot")
                .font(Typo.label)
                .foregroundStyle(Tk.text2)
                .padding(.vertical, 4)
                // Hit area rule: the padded label, not only the letters.
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    // MARK: - How skills work

    private var explainer: some View {
        SkillsExplainerView(model: vm.explainer, onToggle: { vm.toggleExplainer() })
    }

    // MARK: - Empty and in-progress states

    private var loading: some View {
        RowGroup {
            EmptyNote(icon: "magnifyingglass", title: "Reading your agent folders",
                      subtitle: "Reading the folders your agents keep their skills and settings in. Nothing is changed.")
        }
    }

    private var empty: some View {
        RowGroup {
            EmptyNote(icon: "shippingbox", title: "Nothing installed yet",
                      subtitle: "Skills, connected tools, plugins, commands, sub-agents and hooks for Claude Code, Codex, Gemini CLI and Cursor appear here once you add them. Keel only reads these folders.")
        }
    }

    // MARK: - Needs attention

    /// Skills that need a fix (one sentence and Fix or Show me) and items the security scan noticed something
    /// about (Show me lists the findings). Not drawn when nothing needs a look.
    @ViewBuilder
    private func attention(_ content: LibraryContent, skills: GlobalSkillsContent) -> some View {
        if let title = vm.attentionTitle(content: content, skills: skills) {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: title)
                RowGroup {
                    if !skills.attention.isEmpty {
                        DividedList(items: skills.attention, inset: Sp.rowH) { row in
                            SkillAttentionRowView(model: row, isBusy: skills.isBusy,
                                                  onFix: { vm.globalSkillButton(name: $0, kind: $1) },
                                                  onShow: { vm.showSkill(name: $0) })
                        }
                    }
                    if !skills.attention.isEmpty && !content.attention.isEmpty { Hairline(inset: Sp.rowH) }
                    if !content.attention.isEmpty {
                        DividedList(items: content.attention, inset: Sp.rowH) { row in
                            LibraryAttentionRowView(model: row,
                                                    onToggle: { vm.toggleFinding(row.id) },
                                                    onReveal: { vm.reveal(path: $0) })
                        }
                    }
                }
                if skills.attentionMore > 0 {
                    Text("and \(skills.attentionMore) more marked in the list below")
                        .font(Typo.caption)
                        .foregroundStyle(Tk.text3)
                        .padding(.top, 6)
                }
                if content.attentionMore > 0 {
                    Text("and \(content.attentionMore) more with findings")
                        .font(Typo.caption)
                        .foregroundStyle(Tk.text3)
                        .padding(.top, 6)
                }
                if !content.attention.isEmpty {
                    Text("Keel scanned these files for risky instructions. It only reads them, never runs them.")
                        .font(Typo.caption)
                        .foregroundStyle(Tk.text3)
                        .padding(.top, 6)
                }
            }
        }
    }

    // MARK: - Your skills

    /// The main list, and under it the closed "Skill files by tool". The files stay where they are; Keel only adds
    /// links when Use everywhere is turned on.
    @ViewBuilder
    private func yourSkills(_ content: LibraryContent, skills: GlobalSkillsContent) -> some View {
        if skills.isReady && (skills.totalCount > 0 || content.phase != .empty) {
            VStack(alignment: .leading, spacing: Sp.section) {
                GlobalSkillsSection(content: skills,
                                    onSync: { vm.setKeepInSync($0) },
                                    onMakeAll: { vm.makeAllGlobal() },
                                    onButton: { vm.globalSkillButton(name: $0, kind: $1) },
                                    onUse: { vm.useVersion(name: $0, path: $1) },
                                    onSwitch: { vm.setUseEverywhere(name: $0, on: $1) },
                                    onToggleDetails: { vm.toggleSkillDetails(name: $0) },
                                    onShowDetails: { vm.showSkill(name: $0) },
                                    onShowAll: { vm.showAllGlobal($0) })
                if let files = content.skillFiles {
                    itemList(files, titleFont: Typo.section)
                }
            }
        }
    }

    // MARK: - Suggestions

    @ViewBuilder
    private func suggestions(_ content: LibraryContent) -> some View {
        if !content.suggestions.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: "Suggestions")
                RowGroup(verticalPad: 4) {
                    ForEach(content.suggestions) { row in
                        LibrarySuggestionRowView(model: row)
                    }
                }
            }
        }
    }

    // MARK: - The other lists

    /// Connected tools, plugins, commands and helpers, hooks and instruction files, one under the other, right
    /// below the skills (there is no parent fold). Each list starts closed, and a list's groups and rows are
    /// built only when it is open.
    @ViewBuilder
    private func addOns(_ content: LibraryContent) -> some View {
        if content.hasAddOns {
            VStack(alignment: .leading, spacing: Sp.section) {
                ForEach(content.sections) { section in
                    itemList(section, titleFont: Typo.label)
                }
                instructions(content)
            }
        }
    }

    /// One list of items (skill folders, MCP servers, plugins, commands and agents, hooks) with its groups by tool
    /// and profile. Rows are only built for an open list and an open group.
    @ViewBuilder
    private func itemList(_ section: LibrarySectionModel, titleFont: Font) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            LibrarySectionHeaderView(title: section.title, subtitle: section.subtitle, trailing: section.trailing,
                                     isExpanded: section.isExpanded, titleFont: titleFont,
                                     onToggle: { vm.toggleSection(section.id) })
            // Nothing below a closed list is built.
            if section.isExpanded {
                RowGroup {
                    ForEach(Array(section.groups.enumerated()), id: \.element.id) { index, group in
                        if index > 0 { Hairline() }
                        LibraryGroupHeaderView(model: group, onToggle: { vm.toggleGroup(group.id) })
                        // Rows are only built for an open group, to keep the view tree small.
                        if group.isExpanded {
                            Hairline()
                            DividedList(items: group.rows, inset: Sp.rowH) { row in
                                LibraryItemRowView(model: row, onReveal: { vm.reveal(path: $0) })
                            }
                            if group.hiddenCount > 0 {
                                Text("and \(group.hiddenCount) more")
                                    .font(Typo.caption)
                                    .foregroundStyle(Tk.text3)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, Sp.rowH)
                                    .padding(.bottom, 8)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Instruction files

    @ViewBuilder
    private func instructions(_ content: LibraryContent) -> some View {
        if content.instructionsCount > 0 {
            VStack(alignment: .leading, spacing: 0) {
                LibrarySectionHeaderView(title: LibraryContentBuilder.instructionsTitle,
                                         subtitle: LibraryContentBuilder.instructionsSubtitle,
                                         trailing: "\(content.instructionsCount)",
                                         isExpanded: content.instructionsOpen, titleFont: Typo.label,
                                         onToggle: { vm.toggleSection(LibraryContentBuilder.instructionsId) })
                if content.instructionsOpen {
                    RowGroup {
                        DividedList(items: content.instructions, inset: Sp.rowH) { row in
                            LibraryInstructionRowView(model: row, onReveal: { vm.reveal(path: $0) })
                        }
                    }
                    if content.instructionsMore > 0 {
                        Text("and \(content.instructionsMore) more")
                            .font(Typo.caption)
                            .foregroundStyle(Tk.text3)
                            .padding(.top, 6)
                    }
                }
            }
        }
    }

    // MARK: - Scan details

    /// When it was scanned, the saved snapshot's state and what a snapshot is. Closed by default.
    @ViewBuilder
    private func scanDetails(_ content: LibraryContent) -> some View {
        if content.phase == .ready {
            RowGroup {
                VStack(alignment: .leading, spacing: 0) {
                    DisclosureRow(title: LibraryContentBuilder.detailsTitle, expanded: content.summary.detailsOpen,
                                  action: { vm.toggleSummaryDetails() })
                    if content.summary.detailsOpen {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(content.summary.detailsLines.enumerated()), id: \.offset) { _, line in
                                Text(line)
                                    .font(Typo.caption)
                                    .foregroundStyle(Tk.text3)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(.horizontal, Sp.rowH)
                        .padding(.bottom, Sp.rowV)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    // MARK: - Notes

    @ViewBuilder
    private func notes(_ content: LibraryContent) -> some View {
        if !content.notes.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(content.notes.enumerated()), id: \.offset) { _, note in
                    Text(note)
                        .font(Typo.caption)
                        .foregroundStyle(Tk.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
