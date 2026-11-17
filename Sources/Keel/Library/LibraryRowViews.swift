// LibraryRowViews.swift
// Layer: UI (SwiftUI rows for the Library tab). They draw display models from LibraryRows.swift and
// call closures; they know nothing about the AppModel or KeelCore.
// House rules: no animation (the chevron is swapped, never rotated), every Button covers its whole
// visible area with a contentShape, no Button inside a Button, a colour is always next to a word.
import SwiftUI

// MARK: - A group row ("Claude Code · Work  24")

/// The header of one group inside a section. The whole row opens or closes the group.
struct LibraryGroupHeaderView: View {
    let model: LibraryGroupModel
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 10) {
                AgentBadgeView(badge: model.badge)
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
                Image(systemName: model.isExpanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Tk.text2)
                    .frame(width: 12)
            }
            .padding(.horizontal, Sp.rowH)
            .padding(.vertical, Sp.rowV)
            // Hit area rule: the whole row, including the empty space, is clickable.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - A section header that opens and closes the whole list

/// "Connected tools (MCP servers)  6  v" with one plain line under the title: the title, how many there are, a
/// chevron, and what the list is. The whole block is the button. Used by every list under the skills and
/// "Skill files by tool".
struct LibrarySectionHeaderView: View {
    let title: String
    var subtitle: String = ""
    let trailing: String
    let isExpanded: Bool
    /// The font of the title: a section heading for the top lists, the smaller label for lists inside another.
    var titleFont: Font = Typo.section
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(title)
                        .font(titleFont)
                        .foregroundStyle(Tk.text)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    if !trailing.isEmpty {
                        Text(trailing)
                            .font(Typo.meta)
                            .foregroundStyle(Tk.text3)
                            .lineLimit(1)
                    }
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Tk.text2)
                        .frame(width: 12)
                }
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(Typo.caption)
                        .foregroundStyle(Tk.text3)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.bottom, Sp.heading)
            // Hit area rule: the whole block, including the empty space.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title + (isExpanded ? ", open" : ", closed")))
    }
}

// MARK: - An item row

/// One skill, MCP server, plugin, command, sub-agent or hook: name, one line about it, a status
/// word when it differs from the saved snapshot, and a folder button. The hash is in the tooltip only.
struct LibraryItemRowView: View {
    let model: LibraryItemRowModel
    let onReveal: (String) -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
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

// MARK: - Needs attention: a security finding

/// An item the security scan noticed something about: its level as a word, the first reason, and one button,
/// Show me, that lists every finding (file and line). The folder button shows the item in Finder.
struct LibraryAttentionRowView: View {
    let model: LibraryAttentionRowModel
    let onToggle: () -> Void
    let onReveal: (String) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Pill(text: model.levelWord, tone: model.tone)
                        .fixedSize()
                    Text(model.name)
                        .font(Typo.name)
                        .foregroundStyle(Tk.text)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    AgentBadgeView(badge: model.badge)
                    Spacer(minLength: 4)
                    TextButton(title: model.buttonTitle, action: onToggle)
                }
                Text(model.firstReason)
                    .font(Typo.caption)
                    .foregroundStyle(Tk.text2)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if model.isExpanded {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(model.details.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(Typo.caption)
                                .foregroundStyle(Tk.text3)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, Sp.rowH)
            .padding(.vertical, Sp.rowV)
            if let path = model.path {
                // A sibling of the text block, not inside a button.
                IconButton(systemName: "folder", help: "Show in Finder", isDestructive: false) {
                    onReveal(path)
                }
                .padding(.top, 6)
                .padding(.horizontal, 6)
            } else {
                Color.clear.frame(width: 12, height: 1)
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
                HStack(spacing: 8) {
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
