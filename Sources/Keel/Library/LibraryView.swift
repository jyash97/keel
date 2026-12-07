// LibraryView.swift
// Layer: Library / UI. The "Skills" tab, in plain words: one collapsible section per kind of thing agents use.
// Pure rendering from LibraryViewModel (no KeelCore, no AppModel).
// Order, top to bottom:
//   - the top: "Skills" with Rescan and the Snapshot menu, the one-line "what is a skill", a compact summary line
//     ("12 skills · 5 connected tools") with "2 need a look" (opens the sections that have a problem), and the
//     "How skills work" box (open on the first visit, collapsed after)
//   - the sections: Skills (open), Connected tools (MCP), Commands, Sub-agents, Hooks, Plugins, Instruction files
//     (closed). Each header row has the name, a "Needs a look" pill when something inside has a problem (such a
//     section opens itself), the count and one line on what the kind is. A section with nothing in it shows one line.
//   - Suggestions, the scan Details (closed) and quiet notes
// Skills holds the per-skill Use everywhere switch and "Works in" line, one row at the end for "Keep every account
// up to date" and "Use all mine everywhere…", and the closed "Skill files by tool". A security finding is shown on
// the row it is about. Long lists show their first 8 rows and "Show all N".
// Technical detail (hashes, lockfile, ~/.agents/skills) lives in "Details", "Learn more" or tooltips.
// Sections, groups and "Skill files by tool" open with a turning chevron and a fade-in (Motion.animate and
// `.keelTransition(.reveal)`); 150 ms to close; a plain fade with Reduce Motion.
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
                if content.phase == .empty {
                    empty
                } else {
                    sections(content, skills: skills)
                }
                suggestions(content)
                scanDetails(content)
                notes(content)
            }
        }
        // The "How skills work" box is open on the first visit and collapsed after it (the choice is remembered).
        .onDisappear { vm.explainerWasSeen() }
    }

    // MARK: - The top

    /// "Skills", a small Rescan and the Snapshot menu (Save a snapshot, Export…, Compare with a file…), the one-line
    /// "what is a skill", and the summary line with "N need a look".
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
            if !content.summary.line.isEmpty {
                summaryLine(content.summary)
                    .padding(.top, 2)
            }
        }
    }

    /// "12 skills · 5 connected tools" and, when something has a problem, a "2 need a look" button that opens
    /// those sections and scrolls to the first.
    private func summaryLine(_ summary: LibrarySummaryModel) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(summary.line)
                .font(Typo.caption)
                .foregroundStyle(Tk.text3)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if let problems = summary.problemText {
                Button(action: { vm.showProblems() }) {
                    Pill(text: problems, tone: .warn)
                        .fixedSize()
                        // Hit area rule: the padded pill.
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Open the sections that need a look")
                .accessibilityLabel(Text(problems + ". Show them"))
            }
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
            // The small chevron says it opens a menu (the same look as the inline menus on the Now tab).
            HStack(spacing: 4) {
                Text("Snapshot")
                    .font(Typo.label)
                    .foregroundStyle(Tk.text2)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(Tk.text3)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 4)
            // Hit area rule: the padded label, not only the letters, and never under 24 pt high.
            .frame(minHeight: 24)
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Save, export or compare a snapshot of what is installed")
        .accessibilityLabel(Text("Snapshot"))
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

    // MARK: - The sections

    /// One raised card per kind, 8 pt apart. Only the header row of a closed section is built. The card's id is
    /// "library:<section id>", which is what "N need a look" scrolls to.
    private func sections(_ content: LibraryContent, skills: GlobalSkillsContent) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(content.sections) { section in
                RowGroup {
                    VStack(alignment: .leading, spacing: 0) {
                        LibraryKindHeaderView(model: section,
                                              onToggle: { vm.toggleKindSection(section.id, isOpen: section.isExpanded) })
                        if section.isExpanded {
                            VStack(alignment: .leading, spacing: 0) {
                                Hairline()
                                sectionBody(section, skills: skills)
                            }
                            .keelTransition(.reveal)
                        }
                    }
                }
                .id(LibraryContentBuilder.scrollPrefix + section.id)
            }
        }
    }

    /// What is inside an open section: a one-line empty state, or the kind's own list.
    @ViewBuilder
    private func sectionBody(_ section: LibrarySectionModel, skills: GlobalSkillsContent) -> some View {
        if section.id == LibraryContentBuilder.skillsId {
            skillsBody(section, skills: skills)
        } else if section.id == LibraryContentBuilder.instructionsId {
            if let text = section.emptyText {
                emptyLine(text)
            } else {
                instructionsBody(section)
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                if let text = section.emptyText {
                    emptyLine(text)
                } else {
                    groupsBody(section.groups)
                }
                if let note = section.note { emptyLine(note) }
            }
        }
    }

    private func emptyLine(_ text: String) -> some View {
        Text(text)
            .font(Typo.caption)
            .foregroundStyle(Tk.text3)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Sp.rowH)
            .padding(.vertical, Sp.rowV)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Skills

    /// Every skill with its Use everywhere switch (Needs a fix and Fix on a row with a problem), the end row, and under
    /// them the closed "Skill files by tool".
    @ViewBuilder
    private func skillsBody(_ section: LibrarySectionModel, skills: GlobalSkillsContent) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if skills.isReady && skills.totalCount > 0 {
                GlobalSkillsSection(content: skills,
                                    onSync: { vm.setKeepInSync($0) },
                                    onMakeAll: { vm.makeAllGlobal() },
                                    onButton: { vm.globalSkillButton(name: $0, kind: $1) },
                                    onUse: { vm.useVersion(name: $0, path: $1) },
                                    onSwitch: { vm.setUseEverywhere(name: $0, on: $1) },
                                    onToggleDetails: { vm.toggleSkillDetails(name: $0) },
                                    onShowDetails: { vm.showSkill(name: $0) },
                                    onShowAll: { vm.showAllGlobal($0) })
            } else if let text = section.emptyText {
                emptyLine(text)
            } else if !skills.isReady {
                emptyLine("Reading your skills\u{2026}")
            }
            if section.emptyText == nil {
                Hairline()
                skillFiles(section)
            }
        }
    }

    /// The closed "Skill files by tool": every skill folder Keel found, by tool and account. A small header inside
    /// the Skills card; its groups are built only while it is open.
    private func skillFiles(_ section: LibrarySectionModel) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: {
                Motion.animate(opening: !section.filesOpen) { vm.toggleSection(LibraryContentBuilder.skillFilesId) }
            }) {
                HStack(spacing: Sp.leadGap) {
                    Text(LibraryContentBuilder.skillFilesTitle)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text2)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    DisclosureChevron(isOpen: section.filesOpen)
                }
                .padding(.horizontal, Sp.rowH)
                .padding(.vertical, Sp.rowV)
                // Hit area rule: the whole row, including the empty space, is clickable.
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(section.filesOpen ? "Expanded" : "Collapsed")
            if section.filesOpen {
                VStack(alignment: .leading, spacing: 0) {
                    Hairline()
                    groupsBody(section.groups)
                }
                .keelTransition(.reveal)
            }
        }
    }

    // MARK: Items by tool

    /// The groups of one section ("Claude Code · Work" and its rows). A group that is the only one has no header.
    /// Rows are built only for an open group: the first 8, then "Show all N".
    private func groupsBody(_ groups: [LibraryGroupModel]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                if index > 0 { Hairline() }
                LibraryGroupHeaderView(model: group, onToggle: { vm.toggleGroup(group.id) })
                if group.isExpanded {
                    VStack(alignment: .leading, spacing: 0) {
                        Hairline()
                        DividedList(items: group.rows, inset: Sp.rowH) { row in
                            LibraryItemRowView(model: row, onReveal: { vm.reveal(path: $0) },
                                               onToggleFinding: { vm.toggleFinding($0) })
                        }
                        if group.hiddenCount > 0 {
                            Hairline(inset: Sp.rowH)
                            DisclosureRow(title: LibraryContentBuilder.showAllTitle(group.rowTotal), expanded: false,
                                          action: { vm.toggleShowAll(group.id) })
                        } else if group.canShowFewer {
                            Hairline(inset: Sp.rowH)
                            DisclosureRow(title: "Show fewer", expanded: true, action: { vm.toggleShowAll(group.id) })
                        }
                    }
                    .keelTransition(.reveal)
                }
            }
        }
    }

    // MARK: Instruction files

    private func instructionsBody(_ section: LibrarySectionModel) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            DividedList(items: section.instructions, inset: Sp.rowH) { row in
                LibraryInstructionRowView(model: row, onReveal: { vm.reveal(path: $0) })
            }
            if section.instructionsMore > 0 {
                Hairline(inset: Sp.rowH)
                DisclosureRow(title: LibraryContentBuilder.showAllTitle(section.count), expanded: false,
                              action: { vm.toggleShowAll(LibraryContentBuilder.instructionsId) })
            } else if section.canShowFewer {
                Hairline(inset: Sp.rowH)
                DisclosureRow(title: "Show fewer", expanded: true,
                              action: { vm.toggleShowAll(LibraryContentBuilder.instructionsId) })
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
