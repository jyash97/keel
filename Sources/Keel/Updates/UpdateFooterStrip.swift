// UpdateFooterStrip.swift
// Layer: UI / Updates. The "Update available" line in the panel footer: an icon, the words, and one text
// button (Details, which opens Settings). Same look as the strip with Keel's own memory use: 16 pt edge,
// 18 pt icon column, 12 pt gap. Shown only while a newer version is known. Nothing animates.
import SwiftUI

struct UpdateFooterStrip: View {
    let text: String
    let onDetails: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Hairline()
            HStack(spacing: Sp.tileGap) {
                Image(systemName: "arrow.down.circle")
                    .font(.system(size: 11))
                    .foregroundStyle(Tk.text3)
                    .frame(width: 18)
                    .accessibilityHidden(true)
                Text(text)
                    .font(Typo.caption)
                    .foregroundStyle(Tk.text3)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 8)
                TextButton(title: "Details", action: onDetails)
            }
            // The panel's 16 pt edges, like the Agent Awake row above it.
            .padding(EdgeInsets(top: 2, leading: Sp.pad, bottom: 2, trailing: Sp.pad))
            .background(Tk.bg)
        }
    }
}
