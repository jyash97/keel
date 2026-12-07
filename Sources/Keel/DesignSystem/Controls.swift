// Controls.swift
// Layer: UI / DesignSystem. Things you click: the button style, text buttons, the disclosure row,
// the checkbox, the on/off switch, the "- 7 +" stepper, `InlineMenu` (a setting inside a sentence) and "Details" (DetailsDisclosure, a quiet fold for
// file names and commands). (Segmented choices are in Segmented.swift.)
// In React terms these are the Button, Checkbox and Switch components.
//
// Two rules apply to every control here and to any new one:
//  - QUIET MOTION (Motion.swift). A pressed KeelButtonStyle button scales to 96 % over 100 ms; hover only
//    changes colour, instantly. A disclosure chevron turns from right to down (0 to 90 degrees) and the fold's
//    content fades in as it opens. With Reduce Motion nothing moves or scales (a fold opens at once and its
//    content only fades in).
//  - HIT AREA. The whole visible shape is clickable: each Button gets a `.contentShape` that covers
//    its full padded area, because SwiftUI otherwise ignores clicks on transparent parts.
import SwiftUI

// MARK: - Buttons

/// Button looks: primary (inverted neutrals), secondary (raised), ghost (text only) and
/// destructive (red, for stopping or removing). Use it as `.buttonStyle(KeelButtonStyle(kind: .primary))`.
/// Compact buttons (28 pt) live inside rows; `large` ones (34 pt, 13 pt text) are the main action of
/// a block, and `fullWidth` stretches them (it implies `large`).
struct KeelButtonStyle: ButtonStyle {
    enum Kind {
        case primary
        case secondary
        case ghost
        /// Red fill: removing protected work, stopping processes.
        case destructive
    }

    var kind: Kind = .secondary
    var fullWidth = false
    var large = false

    func makeBody(configuration: ButtonStyleConfiguration) -> some View {
        KeelButtonBody(configuration: configuration, kind: kind, fullWidth: fullWidth, large: large || fullWidth)
    }
}

/// The button's look. A separate View (not inline in `makeBody`) because it holds `@State` for
/// hover, which a ButtonStyle cannot do itself.
private struct KeelButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let kind: KeelButtonStyle.Kind
    let fullWidth: Bool
    let large: Bool
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    // Explicit init: a `private` @State would make the memberwise init private.
    init(configuration: ButtonStyleConfiguration, kind: KeelButtonStyle.Kind, fullWidth: Bool, large: Bool) {
        self.configuration = configuration
        self.kind = kind
        self.fullWidth = fullWidth
        self.large = large
    }

    var body: some View {
        let radius = large ? Rad.button : Rad.compact
        configuration.label
            .font(large ? Typo.name : Typo.label)
            .foregroundStyle(foreground)
            .lineLimit(1)
            .padding(.horizontal, large ? 14 : 10)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .frame(height: large ? 34 : 28)
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(background))
            // Hit area rule: the whole button shape is clickable (ghost buttons have a clear
            // background, which SwiftUI would otherwise not hit-test).
            .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .onHover { hovering = $0 }
            // Press feedback: 96 % while pressed, 100 ms (none with Reduce Motion). Hover stays an instant colour change.
            .pressFeedback(configuration.isPressed)
    }

    private var foreground: Color {
        if !isEnabled { return Tk.text3 }
        switch kind {
        case .primary: return Tk.primaryLabel
        case .secondary: return Tk.text
        case .ghost: return Tk.text2
        case .destructive: return Tk.critLabel
        }
    }

    private var background: Color {
        // Disabled: a flat raised chip with grey text, like the spec's "nothing to clean" button.
        if !isEnabled { return kind == .ghost ? Color.clear : Tk.raise2 }
        let pressed = configuration.isPressed
        switch kind {
        case .primary:
            return pressed ? Tk.primaryPressed : (hovering ? Tk.primaryHover : Tk.text)
        case .secondary:
            return pressed ? Tk.pressed : (hovering ? Tk.raise3 : Tk.raise2)
        case .ghost:
            return pressed ? Tk.raise3 : (hovering ? Tk.raise2 : Color.clear)
        case .destructive:
            return pressed ? Tk.critPressed : Tk.critFill
        }
    }
}

/// A quiet text-only action ("Select all", "Turn on") at the end of a heading or a hint line.
struct TextButton: View {
    let title: String
    let action: () -> Void
    @State private var hovering = false

    // Explicit init: a `private` @State would make the memberwise init private, and other files create this view.
    init(title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Typo.label)
                .foregroundStyle(hovering ? Tk.text : Tk.text2)
                .padding(.vertical, 4)
                // Hit area rule: the padded text box, not only the letters, and never under 24 pt high.
                .frame(minHeight: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

/// A small round icon button: the stop icon on a process row, the stop / quit icon on a group
/// header. 28 x 28 hit area around a 14 pt symbol. Quiet grey until hovered; destructive ones turn
/// red on hover (instantly). The meaning is always in the tooltip and accessibility label,
/// because an icon alone is not enough.
struct IconButton: View {
    let systemName: String
    let help: String
    let isDestructive: Bool
    let action: () -> Void
    @State private var hovering = false

    // Explicit init: a private @State would make the memberwise init private (used from other files).
    init(systemName: String, help: String, isDestructive: Bool = true, action: @escaping () -> Void) {
        self.systemName = systemName
        self.help = help
        self.isDestructive = isDestructive
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(hovering ? (isDestructive ? Tk.critText : Tk.text) : Tk.text3)
                .frame(width: 28, height: 28)
                .background(Circle().fill(hovering ? Tk.raise3 : Color.clear))
                // Hit area rule: the whole 28 x 28 circle, not only the glyph.
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

// MARK: - Disclosure, checkbox, switch, stepper

/// A full-width row that opens or closes a group ("3 idle sessions"). The whole row is clickable.
/// Its action runs inside the fold animation (Motion.animate: 250 ms open, 150 ms close; with Reduce Motion no
/// animation, only the content's own fade-in), so what the action shows or hides fades in and out; give that content
/// `.keelTransition(.reveal)` for the small drop into place. The chevron turns from right (closed) to down (open).
struct DisclosureRow: View {
    /// What sits before the title: nothing, a hollow dot (idle) or an icon (a lock for protected items).
    enum Leading {
        case none
        case hollowDot
        case icon(String)
    }

    let title: String
    let expanded: Bool
    var leading: Leading = .none
    var trailing: String?
    let action: () -> Void

    var body: some View {
        Button(action: { Motion.animate(opening: !expanded, action) }) {
            // The leading mark and the chevron sit on the title's capital letters (see `centeredOnCapHeight`), the
            // same way a session row's dot does, so the "3 idle" fold lines up with the rows above it.
            HStack(alignment: .firstTextBaseline, spacing: Sp.leadGap) {
                leadingView
                Text(title)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text2)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let trailing = trailing {
                    Text(trailing)
                        .font(Typo.caption)
                        .foregroundStyle(Tk.text3)
                        .lineLimit(1)
                }
                DisclosureChevron(isOpen: expanded)
                    .centeredOnCapHeight(Typo.labelSize)
            }
            .padding(.horizontal, Sp.rowH)
            .padding(.vertical, Sp.rowV)
            // Hit area rule: the whole row, including the empty space, is clickable.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(expanded ? "Expanded" : "Collapsed")
    }

    @ViewBuilder
    private var leadingView: some View {
        switch leading {
        case .none:
            EmptyView()
        case .hollowDot:
            HollowDot()
                .centeredOnCapHeight(Typo.labelSize)
        case .icon(let name):
            Image(systemName: name)
                .font(.system(size: 11))
                .foregroundStyle(Tk.warnFill)
                .frame(width: 8)
                .centeredOnCapHeight(Typo.labelSize)
                .accessibilityHidden(true)
        }
    }
}

/// The one disclosure chevron every fold uses (DisclosureRow, DetailsDisclosure, the Skills tab's section and group
/// rows, the Memory tab's group and command rows): by default 10 pt semibold in the second text colour, 12 pt wide so
/// titles beside it line up (the Memory rows pass their smaller look). It points right when closed and turns to point
/// down when open: 250 ms opening, 150 ms closing, no turn at all with Reduce Motion. Hidden from VoiceOver: the row
/// it sits in says Expanded or Collapsed.
struct DisclosureChevron: View {
    let isOpen: Bool
    var size: CGFloat = 10
    var weight: Font.Weight = .semibold
    var color: Color = Tk.text2
    var width: CGFloat = 12
    // Not private: a private property would make the memberwise init private.
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: size, weight: weight))
            .foregroundStyle(color)
            .rotationEffect(.degrees(isOpen ? 90 : 0))
            // Scoped to the turn, so it animates however the fold was opened (a click, a link that opens it).
            .animation(reduceMotion ? nil : (isOpen ? Motion.open : Motion.close), value: isOpen)
            .frame(width: width)
            .accessibilityHidden(true)
    }
}

/// A square tick box (16 pt). Wrap it in a Button to make it clickable.
/// Off: an outline. On: filled with the primary colour (white on dark, graphite on light).
struct Checkbox: View {
    let isOn: Bool
    /// Some, not all, of a list is ticked (the "Select all" box): filled, with a dash.
    var isMixed: Bool = false

    var body: some View {
        ZStack {
            if isOn || isMixed {
                RoundedRectangle(cornerRadius: Rad.checkbox, style: .continuous)
                    .fill(Tk.text)
                Image(systemName: isMixed && !isOn ? "minus" : "checkmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Tk.primaryLabel)
            } else {
                RoundedRectangle(cornerRadius: Rad.checkbox, style: .continuous)
                    .strokeBorder(Tk.text3, lineWidth: 1.5)
            }
        }
        .frame(width: 16, height: 16)
        .accessibilityValue(isMixed && !isOn ? "Some selected" : (isOn ? "Selected" : "Not selected"))
    }
}

/// An on/off switch, 36 x 22, with a green "on" state. The thumb jumps; it does not slide (the switch is
/// clicked often and its colour already confirms the change).
struct Switch: View {
    let isOn: Bool
    /// What the switch controls, read by VoiceOver ("Keep my Mac awake"). Pass the row's title.
    var label: String = ""
    let onChange: (Bool) -> Void
    /// `.disabled(...)` on the switch or a parent: the plain button style draws the capsule at full strength, so the
    /// switch dims itself (ux-4 F15) and a switch that cannot be used looks it.
    // Not private: a private property would make the memberwise init private.
    @Environment(\.isEnabled) var isEnabled

    var body: some View {
        Button {
            onChange(!isOn)
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn ? Tk.goodFill : Tk.switchTrackOff)
                // A white knob in both states, as on macOS and iOS; its small shadow keeps it visible on the
                // light grey off track. The word On / Off is still given to VoiceOver below.
                Circle()
                    .fill(Tk.switchThumb)
                    .frame(width: 18, height: 18)
                    .shadow(color: Color.black.opacity(0.25), radius: 1, x: 0, y: 1)
                    .padding(2)
            }
            .frame(width: 36, height: 22)
            .opacity(isEnabled ? 1 : 0.4)
            // Hit area rule: the whole switch, and a 24 pt high target (1 pt above and below the track).
            .padding(.vertical, 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label.isEmpty ? "Switch" : label)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isButton)
    }
}

/// A "- 7 +" control for whole numbers. `label` is the setting it changes ("Counts as old after"): VoiceOver reads
/// it with the value ("Counts as old after, 14 d") and names the two buttons ("Decrease Counts as old after").
struct StepperControl: View {
    var label: String = ""
    let valueText: String
    let canDecrease: Bool
    let canIncrease: Bool
    let onDecrease: () -> Void
    let onIncrease: () -> Void

    var body: some View {
        HStack(spacing: Sp.dotGap) {
            Button(action: onDecrease) {
                Image(systemName: "minus").font(.system(size: 10, weight: .bold)).frame(width: 12, height: 12)
            }
            .buttonStyle(KeelButtonStyle(kind: .secondary))
            .disabled(!canDecrease)
            .help("Decrease")
            .accessibilityLabel(Text(label.isEmpty ? "Decrease" : "Decrease \(label)"))
            Text(valueText)
                .font(Typo.name)
                .foregroundStyle(Tk.text)
                .frame(minWidth: 48)
                .accessibilityLabel(Text(label.isEmpty ? valueText : label))
                .accessibilityValue(Text(label.isEmpty ? "" : valueText))
            Button(action: onIncrease) {
                Image(systemName: "plus").font(.system(size: 10, weight: .bold)).frame(width: 12, height: 12)
            }
            .buttonStyle(KeelButtonStyle(kind: .secondary))
            .disabled(!canIncrease)
            .help("Increase")
            .accessibilityLabel(Text(label.isEmpty ? "Increase" : "Increase \(label)"))
        }
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Details

/// "Details" with a chevron: a quiet text button that opens or closes the exact, technical
/// version of what the screen said in one plain sentence (file names, the lines Keel adds, the full
/// list). Closed by default. The whole line is the button; the chevron turns and the content fades in with a
/// small drop (`.keelTransition(.reveal)`), and fades out faster when it closes.
struct DetailsDisclosure<Content: View>: View {
    let title: String
    private let content: Content
    @State private var isOpen = false

    // Explicit init: a private @State would make the memberwise init private.
    init(title: String = "Details", @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { Motion.animate(opening: !isOpen) { isOpen.toggle() } } label: {
                HStack(spacing: Sp.dotGap) {
                    Text(title)
                        .font(Typo.label)
                        .foregroundStyle(Tk.text2)
                    DisclosureChevron(isOpen: isOpen)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 4)
                // Hit area rule: the whole line, never under 24 pt high.
                .frame(minHeight: 24)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isOpen ? "Expanded" : "Collapsed")
            if isOpen {
                content.keelTransition(.reveal)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Inline menu

/// One line of an `InlineMenu`: a choice (a check mark when it is the current one) or a divider.
struct InlineMenuEntry: Identifiable, Equatable {
    let id: String
    let title: String
    var isSelected = false
    var isDivider = false

    static func item(_ id: String, _ title: String, selected: Bool = false) -> InlineMenuEntry {
        InlineMenuEntry(id: id, title: title, isSelected: selected, isDivider: false)
    }

    static func divider(_ id: String = "divider") -> InlineMenuEntry {
        InlineMenuEntry(id: id, title: "", isSelected: false, isDivider: true)
    }
}

/// A setting written as part of a sentence: "Pause at 90%" with a small chevron, which opens a menu of
/// choices. Quiet text, no box, so a line of settings reads as words ("Pause at 90% · Budget $5 a chat").
/// The label is the CURRENT choice; `accessibilityLabel` names the setting ("Pause agents at") and
/// VoiceOver reads the current choice as its value. `help` is the tooltip. The chevron is a fixed symbol (the
/// system menu opens in its own way). The whole padded label is the hit area.
struct InlineMenu: View {
    let title: String
    let accessibilityLabel: String
    var help: String = ""
    let entries: [InlineMenuEntry]
    let onSelect: (String) -> Void

    var body: some View {
        Menu {
            ForEach(entries) { entry in
                if entry.isDivider {
                    Divider()
                } else {
                    Button(action: { onSelect(entry.id) }) {
                        if entry.isSelected {
                            Label(entry.title, systemImage: "checkmark")
                        } else {
                            Text(entry.title)
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(title)
                    .font(Typo.label)
                    .foregroundStyle(Tk.text)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(Tk.text3)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 4)
            // Hit area rule: the padded label, not only the letters, and never under 24 pt high.
            .frame(minHeight: 24)
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(help)
        .accessibilityLabel(Text(accessibilityLabel))
        .accessibilityValue(Text(title))
    }
}
