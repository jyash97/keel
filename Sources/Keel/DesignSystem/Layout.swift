// Layout.swift
// Layer: UI / DesignSystem. The building blocks that arrange a screen: section headings, the
// raised box that holds rows ("row group"), hairlines and lists of rows.
// Think of these as the layout components of a React component library (Stack, Card, Divider).
// They know nothing about Keel's data: screens pass in plain values and closures.
//
// The spec's rule for grouping: separate things by SPACE first, then by a shared background
// (a row group), and use a hairline only as a last resort.
import SwiftUI

/// "Limits ............ outer week · inner 5 h". A 13 pt semibold heading with an optional quiet
/// note on the right. `word` is an optional coloured word after the title ("Memory pressure · Normal"):
/// colour is always paired with a word. Give `actionTitle` + `action` for a text button on the right
/// instead of the note ("Select all").
struct SectionHeader: View {
    let title: String
    var trailing: String?
    var word: String?
    var wordTone: Tone = .neutral
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            headline
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let actionTitle = actionTitle, let action = action {
                TextButton(title: actionTitle, action: action)
            } else if let trailing = trailing, !trailing.isEmpty {
                Text(trailing)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text3)
                    .lineLimit(1)
            }
        }
        .padding(.bottom, Sp.heading)
    }

    /// Title plus the optional coloured word, drawn as one line of text.
    private var headline: Text {
        let base = Text(title).font(Typo.section).foregroundColor(Tk.text)
        guard let word = word, !word.isEmpty else { return base }
        return base + Text(" · \(word)").font(Typo.section).foregroundColor(Tk.textColor(wordTone))
    }
}

/// A rounded raised box that holds rows. Flat: no border and no shadow (only floating surfaces
/// cast shadows). `verticalPad` adds the 4 pt breathing room the spec gives to plain lists.
struct RowGroup<Content: View>: View {
    private let verticalPad: CGFloat
    private let content: Content

    init(verticalPad: CGFloat = 0, @ViewBuilder content: () -> Content) {
        self.verticalPad = verticalPad
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) { content }
            .padding(.vertical, verticalPad)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Tk.raise)
            .clipShape(RoundedRectangle(cornerRadius: Rad.group, style: .continuous))
    }
}

/// A 1 pt divider line. `inset` leaves a gap at both ends (the spec's 12 pt inset between rows).
struct Hairline: View {
    var inset: CGFloat = 0

    var body: some View {
        Rectangle()
            .fill(Tk.line)
            .frame(height: 1)
            .padding(.horizontal, inset)
    }
}

/// Rows with a hairline between them.
struct DividedList<Item: Identifiable, Row: View>: View {
    let items: [Item]
    let inset: CGFloat
    let row: (Item) -> Row

    init(items: [Item], inset: CGFloat = 0, @ViewBuilder row: @escaping (Item) -> Row) {
        self.items = items
        self.inset = inset
        self.row = row
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 { Hairline(inset: inset) }
                row(item)
            }
        }
    }
}

/// A 30 pt rounded tile with an icon, used at the start of a Cleanup row.
struct IconTile: View {
    let systemName: String

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 14, weight: .regular))
            .foregroundStyle(Tk.text2)
            .frame(width: 30, height: 30)
            .background(RoundedRectangle(cornerRadius: Rad.button, style: .continuous).fill(Tk.raise2))
    }
}
