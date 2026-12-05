// Indicators.swift
// Layer: UI / DesignSystem. Small read-only shapes that show a value: status dots, thin bars, the limit
// meter, the little label pills and the agent badge. Everything is drawn with SwiftUI shapes (no
// image files) and has a fixed size. The one motion here: a bar's fill glides to its new length when the
// number behind it changes (250 ms, Motion.open; never on first appear, instant with Reduce Motion).
//
// Colour rule (from the spec): bars are neutral until 70 % (amber) and 90 % (red), and a
// colour never appears alone; screens always put a word or number next to it. The view models decide
// the `Tone`; these views only map a tone to a colour.
import AppKit
import SwiftUI

/// A filled dot (8 pt by default): session state, profile colour, memory pressure.
struct StatusDot: View {
    let color: Color
    var size: CGFloat = 8

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
    }
}

/// A hollow dot: an idle session. Hollow (not just grey) so it differs from the filled ones by shape.
struct HollowDot: View {
    var size: CGFloat = 8

    var body: some View {
        Circle()
            .strokeBorder(Tk.text3, lineWidth: 1.5)
            .frame(width: size, height: size)
    }
}

/// A dot and the words it belongs to: "● Work", "● Memory is fine", "● Passed". The one way Keel puts a dot
/// before text, so every dot sits the same way: `Sp.dotGap` (6 pt) between an 8 pt dot and the words, and the dot
/// centred on the capital letters of the FIRST line (`centeredOnCapHeight`), so it lines up with 11, 12 or 13 pt
/// text alike and stays beside the first line when the words wrap. Pass the size of the words (`Typo.labelSize`
/// for `Typo.label` / `Typo.meta`, `Typo.bodySize` for `Typo.name` / `Typo.body`). A row whose dot is its leading
/// column (a session, a Memory group) passes `spacing: Sp.leadGap`, so its text column lines up with the rows
/// around it. The dot never carries the meaning alone: the label always says it in words.
///
///     DotLabel(textSize: Typo.labelSize) { StatusDot(color: Tk.goodFill) } label: { Text("Memory is fine") }
struct DotLabel<Dot: View, Label: View>: View {
    private let textSize: CGFloat
    private let spacing: CGFloat
    private let dot: Dot
    private let label: Label

    init(textSize: CGFloat = Typo.labelSize, spacing: CGFloat = Sp.dotGap,
         @ViewBuilder dot: () -> Dot, @ViewBuilder label: () -> Label) {
        self.textSize = textSize
        self.spacing = spacing
        self.dot = dot()
        self.label = label()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: spacing) {
            dot.centeredOnCapHeight(textSize)
            label
        }
    }
}

/// A thin fixed-width bar (4 pt high). Colour is neutral unless the tone says otherwise.
struct MiniBar: View {
    let fraction: Double
    var tone: Tone = .neutral
    var width: CGFloat = 56
    /// Overrides the tone colour (a quieter neutral in the Memory group rows, for example).
    var color: Color? = nil
    // Not private: a private property would make the memberwise init private.
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    var body: some View {
        let clamped = CGFloat(min(max(fraction, 0), 1))
        ZStack(alignment: .leading) {
            Capsule()
                .fill(Tk.track)
                .frame(width: width, height: 4)
            Capsule()
                .fill(color ?? Tk.fill(tone))
                .frame(width: max(clamped * width, clamped > 0 ? 3 : 0), height: 4)
                // Only the fill, only when the drawn length changes by a visible step (not on first appear, not on a
                // redraw, and not for the few bytes a size moves on every refresh: the Memory rows' bars are a share
                // of the biggest row, which changes a little every 2 s, and each 250 ms glide re-renders the row).
                .animation(reduceMotion ? nil : Motion.open,
                           value: MiniBar.animationStep(fraction: fraction, width: width))
        }
        .frame(width: width, height: 4)
    }

    /// The fill's length in half points (one device pixel on a Retina screen), the value the glide is keyed on: a
    /// change smaller than that cannot be seen, so it is drawn at once instead of starting an animation.
    static func animationStep(fraction: Double, width: CGFloat) -> Int {
        guard fraction.isFinite, width.isFinite else { return 0 }
        let clamped = min(max(fraction, 0), 1)
        return Int((clamped * Double(width) * 2).rounded())
    }
}

/// A small label capsule such as "Connected" or "Leftover". The word carries the meaning; the tint
/// only backs it up.
struct Pill: View {
    let text: String
    var tone: Tone = .neutral

    var body: some View {
        Text(text)
            .font(Typo.caption)
            .foregroundStyle(tone == .neutral ? Tk.text2 : Tk.textColor(tone))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(Capsule().fill(Tk.soft(tone)))
    }
}

/// The monogram that marks whose usage a number is: a filled square for Claude Code, an outlined
/// square for Codex, with a letter (see Usage/UsageProviders). Matches the menu bar drawing.
struct AgentBadgeView: View {
    let badge: AgentBadge

    var body: some View {
        // Drawn by the same code as the menu bar (glyph outline, centred on its ink), then tinted.
        Image(nsImage: MenuBarIcon.badgeImage(badge, side: 16))
            .renderingMode(.template)
            .foregroundStyle(Tk.text)
            .frame(width: 16, height: 16)
            .accessibilityHidden(true)
    }
}

/// A fixed-width usage bar for one limit window, with an optional 1.5 x 10 pt tick at the level where Keel
/// pauses agents (`pauseAt`, 0 ... 1; nil draws no tick). It is a `MiniBar` plus the tick: neutral until 70 %,
/// amber, red from 90 %, and the number always sits next to it on the screen. The meter itself is hidden from
/// VoiceOver: the row that uses it reads the number, the window and the pause level in words.
struct LimitMeter: View {
    let fraction: Double
    var tone: Tone = .neutral
    var pauseAt: Double? = nil
    var width: CGFloat = 128

    var body: some View {
        ZStack(alignment: .leading) {
            MiniBar(fraction: fraction, tone: tone, width: width)
            if let level = pauseAt, level > 0 {
                RoundedRectangle(cornerRadius: 0.5, style: .continuous)
                    .fill(Tk.text2)
                    .frame(width: 1.5, height: 10)
                    .offset(x: CGFloat(min(max(level, 0), 1)) * width - 0.75)
            }
        }
        .frame(width: width, height: 10)
        .accessibilityHidden(true)
    }
}
