// TabSubtitle.swift
// Layer: UI / Panel. The one quiet line at the top of a tab that says, in plain words, what the tab is
// for ("What your agents are doing and how much of your limits is left."). The text lives in
// `PanelTab.subtitle`; the Now, Memory and Cleanup views draw it above their first block.
// It is drawn for the first 5 visits of each tab (counted in UserDefaults by KeelCore's TabSubtitleVisits,
// keyed by the text); after that it is only the tab's tooltip (PanelViewModel.tabChoices).
// It is not a button and never animates; it wraps instead of being cut. When it is hidden it is no view at all,
// so it leaves no gap.
import SwiftUI
import KeelCore

struct TabSubtitle: View {
    let text: String
    /// Decided once, when the tab is shown, so the line does not vanish while the person is reading it.
    @State private var visible: Bool
    @State private var counted = false

    init(text: String) {
        self.text = text
        _visible = State(initialValue: TabSubtitleVisits().shouldShow(text))
    }

    var body: some View {
        if visible && !text.isEmpty {
            Text(text)
                .font(Typo.meta)
                .foregroundStyle(Tk.text3)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onAppear {
                    if !counted {
                        counted = true
                        TabSubtitleVisits().recordVisit(of: text)
                    }
                }
        }
    }
}
