// DockerRowViews.swift
// Layer: UI / Memory. The rows of the Docker section on the Memory tab: the "Docker VM" row and
// one row per running container.
// Pure rendering of DockerVMRowModel / ContainerRowModel; the stop icon calls the closure it is given.
//
// Look: the same spacing as the process rows in MemoryGroups.swift (12 pt on the left, the stop
// icon in a 28 pt slot at the end of the first line). A container row shows name, image, memory,
// CPU, uptime and the compose project (or "Standalone"). "Quiet" and "Folder gone" are words in a pill,
// with the reason underneath: colour is never the only signal.
//
// Hit-area rule: the only button is the IconButton, whose whole 28 pt circle is clickable.
// Buttons are never nested.
import SwiftUI

/// The first row: the virtual machine every container runs in, with its memory.
struct DockerVMRowView: View {
    let model: DockerVMRowModel

    var body: some View {
        // The size sits on the title's baseline, like the size of every container row below it.
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.title)
                    .font(Typo.name)
                    .foregroundStyle(Tk.text)
                Text(model.caption)
                    .font(Typo.caption)
                    .foregroundStyle(Tk.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Text(model.sizeText)
                .font(Typo.label)
                .foregroundStyle(Tk.text)
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.leading, Sp.rowH)
        // Ends where the container rows end (6 + 6 + the 28 pt stop slot), plus the Jump room of a group header.
        .padding(.trailing, 6 + 6 + actionSlot + jumpExtra)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(model.spoken)
    }
}

/// One running container. The stop icon asks the view model for a confirm card; it never stops
/// anything by itself.
struct ContainerRowView: View {
    let model: ContainerRowModel
    let isStopping: Bool
    let onStop: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            VStack(alignment: .leading, spacing: 4) {
                // One baseline for the 13 pt name, the 11 pt pills and the 12 pt size.
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(model.name)
                        .font(Typo.name)
                        .foregroundStyle(Tk.text)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    ForEach(model.tags) { tag in
                        Pill(text: tag.text, tone: tag.tone)
                            .fixedSize()
                    }
                    Spacer(minLength: 4)
                    Text(model.memoryText)
                        .font(Typo.label)
                        .foregroundStyle(Tk.text2)
                        .lineLimit(1)
                        .fixedSize()
                }
                Text(model.imageText)
                    .font(Typo.monoSmall)
                    .foregroundStyle(Tk.text2)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text("\(model.cpuText) · \(model.uptimeText) · \(model.projectText)")
                    .font(Typo.caption)
                    .foregroundStyle(Tk.text3)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(model.reasonLines, id: \.self) { line in
                    Text(line)
                        .font(Typo.caption)
                        .foregroundStyle(Tk.text2)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.top, 4)   // centres the first line on the 28 pt icon

            IconButton(systemName: "stop.circle", help: model.stopHelp, action: onStop)
                .disabled(isStopping)
        }
        .padding(.leading, Sp.rowH)
        .padding(.trailing, 6 + jumpExtra)   // the room a group header leaves for its Jump icon
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
