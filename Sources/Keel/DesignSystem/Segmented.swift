// Segmented.swift
// Layer: UI / DesignSystem. A segmented choice control ("Dark | Light | Match system", and the
// Now | Memory | Cleanup | Skills tab bar). The selected pill slides to the chosen segment (250 ms, Motion.open; one
// shared matchedGeometryEffect id); with Reduce Motion it crossfades instead. Each segment's whole area
// is clickable. The display value it renders, ChoiceModel, lives in Store/Presentation.swift.
// A danger choice (`ChoiceModel.isDestructive`, "Delete for good") has its words in the crit colour; chosen, its pill
// is tinted red (critSoft on the raised surface, a 1 px critFill outline) with a small warning sign before the words.
// Contrast: critText on the track 5.2:1 light / 6.4:1 dark, on the red pill 5.4:1 / 4.8:1.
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
    /// Where the selected pill's geometry is shared between the segments.
    @Namespace private var pillSpace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Explicit init: the private namespace and environment would make the memberwise init private.
    init(choices: [ChoiceModel], style: Style = .inset, fullWidth: Bool = false, label: String = "",
         onSelect: @escaping (String) -> Void) {
        self.choices = choices
        self.style = style
        self.fullWidth = fullWidth
        self.label = label
        self.onSelect = onSelect
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(choices) { choice in
                Button { onSelect(choice.id) } label: {
                    HStack(spacing: 4) {
                        // The warning sign is decoration: the words (and VoiceOver's "permanent") carry the meaning.
                        if choice.isDestructive && choice.isSelected {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 9, weight: .semibold))
                                .accessibilityHidden(true)
                        }
                        Text(choice.title)
                            .font(Typo.label)
                            .lineLimit(1)
                    }
                    .foregroundStyle(labelColor(choice))
                    // Full-width bars (the four tabs) need the room for their equal segments.
                    .padding(.horizontal, fullWidth ? 4 : 10)
                    .frame(maxWidth: fullWidth ? .infinity : nil)
                    .frame(height: style == .bar ? 26 : 24)
                    .background {
                        if choice.isSelected { selectedPill(choice.id, destructive: choice.isDestructive) }
                    }
                    // Hit area rule: the whole segment, not just the text.
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .optionalHelp(choice.help)
                .accessibilityLabel(Text(choice.spoken ?? choice.title))
                .accessibilityAddTraits(choice.isSelected ? [.isButton, .isSelected] : .isButton)
            }
        }
        // Only when the choice changes: the pill slides and the label colours follow (a crossfade with Reduce Motion).
        .animation(Motion.opening(reduceMotion: reduceMotion), value: selectedId)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label.isEmpty ? "Choices" : label)
        // The track's inset; the chosen pill's corner is the track's minus this, so the two stay concentric.
        .padding(Sp.trackInset)
        .frame(maxWidth: fullWidth ? .infinity : nil)
        .background(RoundedRectangle(cornerRadius: Rad.track, style: .continuous)
            .fill(style == .bar ? Tk.segTrack : Tk.segInset))
    }
}

private extension SegmentedChoice {
    var selectedId: String? { choices.first(where: { $0.isSelected })?.id }

    /// A danger choice speaks in the crit colour, chosen or not; the others are text (chosen) or text2.
    func labelColor(_ choice: ChoiceModel) -> Color {
        if choice.isDestructive { return Tk.critText }
        return choice.isSelected ? Tk.text : Tk.text2
    }

    /// The chosen segment's raised pill, with a 1 px outline so it does not rely on a small fill difference.
    /// A danger choice's pill is tinted red: critSoft over the raised surface (not segOn: red words on it would be
    /// 3.6:1 in dark) with a critFill outline. One shared id moves it from segment to segment (its colour follows);
    /// with Reduce Motion every segment has its own id, so the old pill fades out and the new one fades in.
    func selectedPill(_ id: String, destructive: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: Rad.segment, style: .continuous)
        return shape
            .fill(destructive ? Tk.raise : Tk.segOn)
            .overlay(shape.fill(destructive ? Tk.critSoft : Color.clear))
            .overlay(shape.strokeBorder(destructive ? Tk.critFill : Tk.line, lineWidth: 1))
            .matchedGeometryEffect(id: reduceMotion ? id : "selectedPill", in: pillSpace)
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
