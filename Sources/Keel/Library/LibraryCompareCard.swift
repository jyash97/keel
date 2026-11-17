// LibraryCompareCard.swift
// Layer: UI (SwiftUI overlay). The card that opens after "Compare…": how this Mac differs from a
// lockfile the user picked. It looks like the confirm card (dimmed panel behind it, one Close
// button) but asks nothing: comparing never changes anything.
// Appears and disappears instantly (no animation). Pure rendering of LibraryCompareCardModel.
import SwiftUI

struct LibraryCompareCard: View {
    let model: LibraryCompareCardModel
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Tk.scrim
                .onTapGesture { onClose() }
            card
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(model.title)
                    .font(Typo.title)
                    .foregroundStyle(Tk.text)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .fixedSize(horizontal: false, vertical: true)
                Text(model.subtitle)
                    .font(Typo.body)
                    .foregroundStyle(Tk.text2)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            content(of: model)
            HStack {
                Spacer()
                Button("Close", action: onClose)
                    .buttonStyle(KeelButtonStyle(kind: .primary, large: true))
            }
        }
        .padding(16)
        .frame(width: 332)
        .background(Tk.raise)
        .clipShape(RoundedRectangle(cornerRadius: Rad.sheet, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Rad.sheet, style: .continuous).stroke(Tk.line, lineWidth: 1))
        .shadow(color: Tk.shadow, radius: 24, x: 0, y: 12)   // floating surface
    }

    /// The lists, or one calm sentence when everything matches. Long lists scroll in a fixed box.
    @ViewBuilder
    private func content(of model: LibraryCompareCardModel) -> some View {
        if let match = model.matchText {
            Text(match)
                .font(Typo.meta)
                .foregroundStyle(Tk.text2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Rad.button, style: .continuous).fill(Tk.bg))
        } else if model.lineCount <= 12 {
            lists(model)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Rad.button, style: .continuous).fill(Tk.bg))
        } else {
            ScrollView {
                lists(model)
                    .padding(10)
            }
            .frame(height: 260)
            .background(RoundedRectangle(cornerRadius: Rad.button, style: .continuous).fill(Tk.bg))
        }
    }

    private func lists(_ model: LibraryCompareCardModel) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(model.groups) { group in
                VStack(alignment: .leading, spacing: 4) {
                    Text(group.title)
                        .font(Typo.label)
                        .foregroundStyle(Tk.text)
                    Text(group.note)
                        .font(Typo.caption)
                        .foregroundStyle(Tk.text3)
                    ForEach(Array(group.lines.enumerated()), id: \.offset) { _, line in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("•").foregroundStyle(Tk.text3)
                            Text(line)
                                .foregroundStyle(Tk.text2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .font(Typo.meta)
                    }
                    if group.moreCount > 0 {
                        Text("and \(group.moreCount) more")
                            .font(Typo.caption)
                            .foregroundStyle(Tk.text3)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
