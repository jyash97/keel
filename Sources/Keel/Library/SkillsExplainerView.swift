// SkillsExplainerView.swift
// Layer: UI (SwiftUI). The "How skills work" box at the top of the Skills tab: three short numbered lines and a
// small "Learn more" that adds one sentence on where the folders are. Open on the first visit; the person can
// close it and Keel remembers: the choice is the UserDefaults key `skillsExplainerCollapsed.v1`, read through the
// `AppModel.skillsExplainerCollapsed` instance property and written by `setSkillsExplainerCollapsed(_:)` (both in
// Library/AppModel+Library.swift). Pure rendering of SkillsExplainerModel.
// House rules: the box opens and closes like every fold (DisclosureRow: the chevron turns, the lines fade in),
// every Button has a contentShape, no colour.
import SwiftUI

struct SkillsExplainerView: View {
    let model: SkillsExplainerModel
    let onToggle: () -> Void
    /// Whether "Learn more" is open. A glance-and-close choice, so it is not remembered.
    @State private var learnMoreOpen = false

    var body: some View {
        RowGroup {
            VStack(alignment: .leading, spacing: 0) {
                DisclosureRow(title: model.title, expanded: !model.isCollapsed, action: onToggle)
                if !model.isCollapsed {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(model.lines.enumerated()), id: \.offset) { index, line in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("\(index + 1)")
                                    .font(Typo.caption)
                                    .foregroundStyle(Tk.text3)
                                    // Numbers end on one edge, like every other column of numbers.
                                    .frame(width: 10, alignment: .trailing)
                                Text(line)
                                    .font(Typo.meta)
                                    .foregroundStyle(Tk.text2)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        TextButton(title: learnMoreOpen ? model.learnLessTitle : model.learnMoreTitle) {
                            learnMoreOpen.toggle()
                        }
                        if learnMoreOpen {
                            Text(model.learnMore)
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
