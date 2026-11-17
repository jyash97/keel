// TabSubtitle.swift
// Layer: UI / Panel. The one quiet line at the top of a tab that says, in plain words, what the tab is
// for ("What your agents are doing and how much of your limits is left."). The text lives in
// `PanelTab.subtitle`; the Now, Memory and Cleanup views draw it above their first block.
// It is not a button and never animates; it wraps instead of being cut.
import SwiftUI

struct TabSubtitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Typo.meta)
            .foregroundStyle(Tk.text3)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
