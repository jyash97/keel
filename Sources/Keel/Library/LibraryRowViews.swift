// LibraryRowViews.swift
// Layer: UI (SwiftUI rows for the Library tab). They draw display models from LibraryRows.swift and
// call closures; they know nothing about the AppModel or KeelCore.
// House rules: a fold's toggle runs inside Motion.animate (the chevron turns, the content fades in), nothing else
// animates; every Button covers its whole visible area with a contentShape, no Button inside a Button, a colour is
// always next to a word.
import SwiftUI

// MARK: - A group row ("Claude Code · Work  24")

/// The header of one group inside a section. The whole row opens or closes the group.
struct LibraryGroupHeaderView: View {
    let model: LibraryGroupModel
    let onToggle: () -> Void

    var body: some View {
        if model.isStatic {
            // The only group of its list: a plain label, nothing to open or close.
            line
        } else {
            Button(action: { Motion.animate(opening: !model.isExpanded, onToggle) }) { line }
                .buttonStyle(.plain)
                .accessibilityValue(model.isExpanded ? "Expanded" : "Collapsed")
        }
    }

    private var line: some View {
        // One baseline for the 12 pt title, the pill and the 11 pt count; the badge and the chevron sit on the
        // middle of the title's capital letters.
        HStack(alignment: .firstTextBaseline, spacing: Sp.leadGap) {
            AgentBadgeView(badge: model.badge)
                .centeredOnCapHeight(Typo.labelSize)
            Text(model.title)
                .font(Typo.label)
                .foregroundStyle(Tk.text)
                .lineLimit(1)
            Spacer(minLength: 8)
            if let review = model.reviewText {
                Pill(text: review)
                    .fixedSize()
            }
            Text(model.countText)
                .font(Typo.caption)
                .foregroundStyle(Tk.text3)
                .lineLimit(1)
            if !model.isStatic {
                DisclosureChevron(isOpen: model.isExpanded)
                    .centeredOnCapHeight(Typo.labelSize)
            }
        }
        .padding(.horizontal, Sp.rowH)
        .padding(.vertical, Sp.rowV)
        // Hit area rule: the whole row, including the empty space, is clickable.
        .contentShape(Rectangle())
    }
}

// MARK: - A section header ("Connected tools (MCP)  5  v")

/// The header row of one section of the tab: the title, a "Needs a look" pill when something inside needs a look,
/// one plain line on what the kind is, the count and a chevron. The whole row is the button.
struct LibraryKindHeaderView: View {
    let model: LibrarySectionModel
    let onToggle: () -> Void

    var body: some View {
        Button(action: { Motion.animate(opening: !model.isExpanded, onToggle) }) {
            // The count and the chevron sit on the title's line (its baseline and capital letters), whatever the
            // line under it does.
            HStack(alignment: .firstTextBaseline, spacing: Sp.leadGap) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: Sp.buttonGap) {
                        Text(model.title)
                            .font(Typo.name)
                            .foregroundStyle(Tk.text)
                            .lineLimit(1)
                        if model.problemCount > 0 {
                            Pill(text: LibraryContentBuilder.needsALook, tone: .warn)
                                .fixedSize()
                        }
                    }
                    Text(model.subtitle)
                        .font(Typo.caption)
                        .foregroundStyle(Tk.text3)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Spacer(minLength: 4)
                Text(model.trailing)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text2)
                    .lineLimit(1)
                DisclosureChevron(isOpen: model.isExpanded)
                    .centeredOnCapHeight(Typo.bodySize)
            }
            .padding(.horizontal, Sp.rowH)
            .padding(.vertical, Sp.rowV)
            // Hit area rule: the whole row, including the empty space, is clickable.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(spokenLabel))
        .accessibilityValue(model.isExpanded ? "Expanded" : "Collapsed")
    }

    /// "Connected tools (MCP), 5, Needs a look": what VoiceOver reads for the row.
    private var spokenLabel: String {
        var text = model.title + ", " + model.trailing
        if model.problemCount > 0 { text += ", " + LibraryContentBuilder.needsALook }
        return text
    }
}

// MARK: - An item row

/// One skill, MCP server, plugin, command, sub-agent or hook: name, one line about it, a status
/// word when it differs from the saved snapshot, and a folder button. The hash is in the tooltip only.
struct LibraryItemRowView: View {
    let model: LibraryItemRowModel
    let onReveal: (String) -> Void
    /// The item's findings open or close (the item's id).
    var onToggleFinding: (String) -> Void = { _ in }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(model.name)
                        .font(Typo.name)
                        .foregroundStyle(model.isMissing ? Tk.text3 : Tk.text)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let status = model.statusText {
                        Pill(text: status, tone: model.statusTone)
                            .fixedSize()
                    }
                    if let tag = model.tag {
                        Pill(text: tag)
                            .fixedSize()
                    }
                }
                if !model.detail.isEmpty {
                    Text(model.detail)
                        .font(model.detailIsCode ? Typo.monoSmall : Typo.caption)
                        .foregroundStyle(model.isMissing ? Tk.text3 : Tk.text2)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                if let footnote = model.footnote {
                    Text(footnote)
                        .font(Typo.caption)
                        .foregroundStyle(Tk.text3)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                if let finding = model.finding { findingView(finding) }
            }
            // The tooltip holds the full description and the path.
            .help(model.help)
            Spacer(minLength: 4)
            reveal
        }
        .padding(.leading, Sp.rowH)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
    }

    /// What the security scan noticed, on the row it is about: the level as a word, the first reason and Show me,
    /// which lists every finding (file and line). Keel only reads these files, it never runs them.
    private func findingView(_ finding: LibraryFindingModel) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Pill(text: finding.levelWord, tone: finding.tone)
                    .fixedSize()
                Text(finding.firstReason)
                    .font(Typo.caption)
                    .foregroundStyle(Tk.text2)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                TextButton(title: finding.buttonTitle) { onToggleFinding(finding.itemId) }
            }
            if finding.isExpanded {
                ForEach(Array(finding.details.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(Typo.caption)
                        .foregroundStyle(Tk.text3)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.top, 2)
    }

    /// The folder button (a missing item has nothing to show).
    @ViewBuilder
    private var reveal: some View {
        if let path = model.path {
            IconButton(systemName: "folder", help: "Show in Finder", isDestructive: false) {
                onReveal(path)
            }
        }
    }
}

// MARK: - Suggestions

struct LibrarySuggestionRowView: View {
    let model: LibrarySuggestionRowModel

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "lightbulb")
                .font(.system(size: 11))
                .foregroundStyle(Tk.text3)
                .frame(width: 14)
            Text(model.text)
                .font(Typo.meta)
                .foregroundStyle(Tk.text2)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Sp.rowH)
        .padding(.vertical, 8)
    }
}

// MARK: - Instruction files

/// One place with CLAUDE.md / AGENTS.md / GEMINI.md files: which files, whether they agree, and
/// which tools read them.
struct LibraryInstructionRowView: View {
    let model: LibraryInstructionRowModel
    let onReveal: (String) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: Sp.buttonGap) {
                    Text(model.title)
                        .font(Typo.name)
                        .foregroundStyle(Tk.text)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    // The quiet "repos with one instruction file" line has no drift word.
                    if !model.driftWord.isEmpty {
                        Pill(text: model.driftWord, tone: model.driftTone)
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
                Text(model.filesLine)
                    .font(Typo.caption)
                    .foregroundStyle(Tk.text2)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if let readBy = model.readBy {
                    Text(readBy)
                        .font(Typo.caption)
                        .foregroundStyle(Tk.text3)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .help(model.help)
            Spacer(minLength: 4)
            if let path = model.path {
                IconButton(systemName: "folder", help: "Show in Finder", isDestructive: false) {
                    onReveal(path)
                }
            }
        }
        .padding(.leading, Sp.rowH)
        .padding(.trailing, 6)
        .padding(.vertical, 8)
    }
}
