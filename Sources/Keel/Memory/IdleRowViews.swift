// IdleRowViews.swift
// Layer: UI / Memory. The rows of the "Quiet for a while" section on the Memory tab.
// Pure rendering of IdleRowModel; the stop icon calls the closure it is given.
//
// Look: the same spacing as the container rows (12 pt on the left, the stop icon in a 28 pt slot at
// the end of the first line). The kind of thing is a word in a pill ("Session", "Dev server"), the
// name comes next, and the memory sits at the end; underneath: where it came from and "idle 3 h".
//
// A row whose processes Keel never stops (all protected) keeps its stop icon but switches it off; its
// tooltip says "Kept safe: Keel will not stop this".
//
// Hit-area rule: the only button is the IconButton, whose whole 28 pt circle is clickable. Buttons
// are never nested.
import SwiftUI

struct IdleRowView: View {
    let model: IdleRowModel
    let isStopping: Bool
    let onStop: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            VStack(alignment: .leading, spacing: 4) {
                // One baseline for the 13 pt name, the 11 pt pill and the 12 pt size.
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(model.name)
                        .font(Typo.name)
                        .foregroundStyle(Tk.text)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Pill(text: model.kindWord)
                        .fixedSize()
                    Spacer(minLength: 4)
                    Text(model.memoryText)
                        .font(Typo.label)
                        .foregroundStyle(Tk.text2)
                        .lineLimit(1)
                        .fixedSize()
                }
                Text(model.detailLine)
                    .font(Typo.caption)
                    .foregroundStyle(Tk.text3)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 4)   // centres the first line on the 28 pt icon

            IconButton(systemName: "stop.circle", help: model.stopHelp, action: onStop)
                .disabled(isStopping || !model.canStop)
        }
        .padding(.leading, Sp.rowH)
        .padding(.trailing, 6 + jumpExtra)   // the room a group header leaves for its Jump icon
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
