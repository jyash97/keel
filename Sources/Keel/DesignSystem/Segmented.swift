// Segmented.swift
// Layer: UI / DesignSystem. A segmented choice control ("Dark | Light | Match system", and the
// Now | Memory | Workspace tab bar). Instant state changes, no animation. Each segment's whole area
// is clickable. The display value it renders, ChoiceModel, lives in Store/Presentation.swift.
// In React terms: a radio group styled as a pill switcher.
import SwiftUI

struct SegmentedChoice: View {
    /// Where the control sits decides the track colour so it stays visible.
    enum Style {
        /// On the panel itself (the tab bar): the track is one step above the panel colour.
        case bar
        /// Inside a row group (Settings): the track is one step below the group colour.
        case inset
    }

    let choices: [ChoiceModel]
    var style: Style = .inset
    /// Stretch to the full width with equal segments (the tab bar, stacked settings).
    var fullWidth = false
    /// What the control chooses, read by VoiceOver ("Appearance", "Tabs"). Pass the row's title.
    var label: String = ""
    let onSelect: (String) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(choices) { choice in
                Button { onSelect(choice.id) } label: {
                    Text(choice.title)
                        .font(Typo.label)
                        .foregroundStyle(choice.isSelected ? Tk.text : Tk.text2)
                        .lineLimit(1)
                        // Full-width bars (the four tabs) need the room for their equal segments.
                        .padding(.horizontal, fullWidth ? 4 : 10)
                        .frame(maxWidth: fullWidth ? .infinity : nil)
                        .frame(height: style == .bar ? 26 : 24)
                        .background(
                            RoundedRectangle(cornerRadius: Rad.segment, style: .continuous)
                                .fill(choice.isSelected ? Tk.segOn : Color.clear)
                        )
                        // The chosen segment gets a 1 px outline so it does not rely on a small fill difference.
                        .overlay(
                            RoundedRectangle(cornerRadius: Rad.segment, style: .continuous)
                                .strokeBorder(choice.isSelected ? Tk.line : Color.clear, lineWidth: 1)
                        )
                        // Hit area rule: the whole segment, not just the text.
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .optionalHelp(choice.help)
                .accessibilityAddTraits(choice.isSelected ? [.isButton, .isSelected] : .isButton)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label.isEmpty ? "Choices" : label)
        .padding(3)
        .frame(maxWidth: fullWidth ? .infinity : nil)
        .background(RoundedRectangle(cornerRadius: Rad.track, style: .continuous)
            .fill(style == .bar ? Tk.segTrack : Tk.segInset))
    }
}

private extension View {
    /// A tooltip only when there is one (an empty `.help("")` would still register an empty tooltip).
    @ViewBuilder
    func optionalHelp(_ text: String?) -> some View {
        if let text = text, !text.isEmpty {
            self.help(text)
        } else {
            self
        }
    }
}
