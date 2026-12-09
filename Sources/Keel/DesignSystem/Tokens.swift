// Tokens.swift
// Layer: UI / DesignSystem. Colours, fonts, spacing and radii.
// In web terms these are the CSS variables / theme tokens: `Tk.bg` is `var(--bg)`, `Typo.body` is a
// text style class, `Sp` and `Rad` are the spacing and radius scales.
//
// Design idea: "quiet until it matters". Graphite and white; colour only for meaning (green is
// healthy, amber needs a look, red needs action now) and always paired with a word. No brand accent:
// the primary button simply inverts the neutrals.
//
// Every colour is a dark / light PAIR. A `pair(dark, light)` colour looks at the appearance of the
// window it is drawn in and picks one value. The App layer puts a dark or light appearance on the
// popover from the Appearance setting (Settings > Appearance), so flipping the setting re-themes
// every view at once. Nothing in the views has to know which theme is active.
//
// Motion has its own tokens in Motion.swift (250 ms open, 150 ms close, one ease-out curve, Reduce Motion fades).
import SwiftUI
import AppKit

// MARK: - Colour helpers (private to this file)

private func isDarkAppearance(_ appearance: NSAppearance) -> Bool {
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
}

private func rgb(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha)
}

/// A SwiftUI Color that resolves to `dark` or `light` depending on the current appearance.
private func dynamicColor(dark: NSColor, light: NSColor) -> Color {
    let ns = NSColor(name: nil) { appearance in
        isDarkAppearance(appearance) ? dark : light
    }
    return Color(nsColor: ns)
}

private func pair(_ dark: UInt32, _ light: UInt32) -> Color {
    dynamicColor(dark: rgb(dark), light: rgb(light))
}

// MARK: - Colour tokens

enum Tk {
    // Surfaces. bg = the panel, raise = row groups, raise2 = controls and tracks.
    static let bg = pair(0x17181B, 0xF7F7F5)
    static let raise = pair(0x1F2024, 0xFFFFFF)
    static let raise2 = pair(0x292B30, 0xECECE8)
    /// One step above raise2: hover on a control, the "off" switch track.
    static let raise3 = pair(0x34363C, 0xDEDEDA)
    /// Pressed state of a control.
    static let pressed = pair(0x3E4148, 0xD3D5D9)
    static let line = dynamicColor(dark: NSColor(white: 1, alpha: 0.07), light: NSColor(white: 0, alpha: 0.07))
    static let track = dynamicColor(dark: NSColor(white: 1, alpha: 0.10), light: NSColor(white: 0, alpha: 0.09))
    /// Colour of the one shadow floating surfaces (confirm card, toast) cast.
    static let shadow = dynamicColor(dark: NSColor(white: 0, alpha: 0.50), light: NSColor(white: 0, alpha: 0.20))
    /// The dimmed layer behind the confirm card.
    static let scrim = dynamicColor(dark: NSColor(white: 0, alpha: 0.55), light: NSColor(white: 0, alpha: 0.28))

    // Segmented controls: the tab bar sits on the panel (track = raise), the in-row ones sit on a
    // row group (track = bg). The chosen segment is a step lighter than its track.
    static let segTrack = pair(0x1F2024, 0xECECE8)
    static let segInset = pair(0x17181B, 0xECECE8)
    static let segOn = pair(0x34363C, 0xFFFFFF)

    // The setup's small drawn terminal (StatusLinePreviewBox): dark in both appearances, as a terminal is. Its text
    // keeps 4.5:1 or more on its background in both.
    static let terminalBg = pair(0x0F1012, 0x1C1D21)
    static let terminalText = pair(0xEDEEF0, 0xEDEEF0)
    static let terminalDim = pair(0x9296A0, 0xA3A6AE)

    // Text
    static let text = pair(0xEDEEF0, 0x16171A)
    static let text2 = pair(0xA3A6AE, 0x4F535C)
    static let text3 = pair(0x9296A0, 0x676B74)   // dark: 6.0:1 on bg, 5.5 on raise, 4.8 on raise2

    // Meaning colours. "Fill" is for shapes (dots, bars, rings), "text" is for words: the light
    // theme uses a deeper tone for words so they pass 4.5:1 on white.
    static let goodFill = pair(0x3FD47A, 0x2FA862)
    static let goodText = pair(0x3FD47A, 0x16703B)
    // Light warnFill is deeper (3.3:1 on bg, 3.5 on raise) because it only draws icons, dots and bars, never words.
    static let warnFill = pair(0xF5B53D, 0xB57F12)
    static let warnText = pair(0xF5B53D, 0x8F5A0A)
    static let critFill = pair(0xFF6B5E, 0xC43328)   // light: white label on it is 5.5:1
    static let critText = pair(0xFF6B5E, 0xB52E24)   // light: 5.8:1 on bg, 6.2 on raise
    /// Soft tinted backgrounds behind a row or card that needs a look / action.
    static let warnSoft = dynamicColor(dark: rgb(0xF5B53D, alpha: 0.10), light: rgb(0xD99A1E, alpha: 0.12))
    static let critSoft = dynamicColor(dark: rgb(0xFF6B5E, alpha: 0.14), light: rgb(0xD94A3D, alpha: 0.10))
    static let goodSoft = dynamicColor(dark: rgb(0x3FD47A, alpha: 0.14), light: rgb(0x2FA862, alpha: 0.12))

    // Primary button: inverted neutrals (white on dark, graphite on light).
    static let primaryLabel = pair(0x111214, 0xFFFFFF)
    static let primaryHover = pair(0xFFFFFF, 0x2A2C31)
    static let primaryPressed = pair(0xC9CACE, 0x4A4C52)
    /// Label on the red destructive button.
    static let critLabel = pair(0x1A0B09, 0xFFFFFF)
    /// Pressed state of a destructive button (a slightly darker red).
    static let critPressed = pair(0xE5584B, 0xA82B21)

    /// The switch knob: white in both themes and both states, like macOS and iOS switches.
    static let switchThumb = pair(0xFFFFFF, 0xFFFFFF)
    /// The switch track when off: a neutral grey (iOS-style), lighter than text so the white knob stands out.
    static let switchTrackOff = pair(0x48484A, 0xD1D1D6)

    // By-owner memory colours (the user asked for colour on the Memory tab, which overrides the
    // spec's neutral ramp). Used by the owner bar, its legend and the dot before each group row;
    // the legend and the row always name the owner, so the hue never carries meaning alone.
    // The 4 largest apps get a category colour by size rank. Leftovers: striped red (see OwnerBar).
    static let category: [Color] = [pair(0xA5B4FC, 0x4F46E5),   // indigo
                                    pair(0x93C5FD, 0x2563EB),   // blue
                                    pair(0xC4B5FD, 0x7C3AED),   // violet
                                    pair(0x5EEAD4, 0x0D9488)]   // teal
    static let agentsOwner = pair(0xFDBA74, 0xC2410C)           // orange: AI agents
    static let otherOwner = pair(0x5E626B, 0xB9BCC4)            // neutral grey: everything else

    static func swatch(_ swatch: Swatch) -> Color {
        switch swatch {
        case .category(let rank): return category[min(max(rank, 0), category.count - 1)]
        case .agents: return agentsOwner
        case .leftovers: return critFill
        case .other: return otherOwner
        case .none: return Color.clear
        }
    }

    /// Profile colours: Office blue, Personal purple, Client pink. One 8 pt dot per profile, never a fill behind text.
    /// The menu bar draws the same six values in AppKit (MenuBarIcon.accountHexDark / accountHexLight): change both.
    static let profile: [Color] = [pair(0x5B9DFF, 0x2563D0), pair(0xB48CFF, 0x7A4FD6), pair(0xFF7EB6, 0xB8336F)]

    static func profileColor(_ index: Int?) -> Color {
        guard let index = index, index >= 0, index < profile.count else { return text3 }
        return profile[index]
    }

    // Tone -> colour
    static func fill(_ tone: Tone) -> Color {
        switch tone {
        case .neutral: return text
        case .good: return goodFill
        case .warn: return warnFill
        case .crit: return critFill
        }
    }

    static func textColor(_ tone: Tone) -> Color {
        switch tone {
        case .neutral: return text
        case .good: return goodText
        case .warn: return warnText
        case .crit: return critText
        }
    }

    /// Soft background for a tone (pills, alert cards).
    static func soft(_ tone: Tone) -> Color {
        switch tone {
        case .neutral: return raise2
        case .good: return goodSoft
        case .warn: return warnSoft
        case .crit: return critSoft
        }
    }
}

// MARK: - Type

/// Fonts: SF Pro (the system font). Scale from the design spec: 28 display, 15 title, 13 body,
/// 12 label, 11 caption (the floor). All use tabular digits so numbers do not jitter when they change,
/// except nameText, metaText and captionText (numbers inside a sentence, see below).
enum Typo {
    /// The three text sizes a mark (a dot, a checkbox, a small bar) is lined up with: see `centeredOnCapHeight(_:)`.
    static let bodySize: CGFloat = 13
    static let labelSize: CGFloat = 12
    static let captionSize: CGFloat = 11

    /// The height of a capital letter of the system font at `size` points (about 0.7 of the size).
    static func capHeight(_ size: CGFloat) -> CGFloat {
        NSFont.systemFont(ofSize: size).capHeight
    }

    /// 28 / 600: the one big number on a screen ("14.2 GB can be freed").
    static let big = Font.system(size: 28, weight: .semibold).monospacedDigit()
    /// 15 / 600: screen and card titles.
    static let title = Font.system(size: 15, weight: .semibold).monospacedDigit()
    /// 13 / 600: section headings.
    static let section = Font.system(size: bodySize, weight: .semibold).monospacedDigit()
    /// 13 / 400: running text.
    static let body = Font.system(size: bodySize).monospacedDigit()
    /// 13 / 500: names of things (rows, buttons).
    static let name = Font.system(size: bodySize, weight: .medium).monospacedDigit()
    /// 12 / 500: values, button labels, tags.
    static let label = Font.system(size: labelSize, weight: .medium).monospacedDigit()
    /// 12 / 400: the second line of a row.
    static let meta = Font.system(size: labelSize).monospacedDigit()
    /// 11 / 400: the smallest text allowed.
    static let caption = Font.system(size: captionSize).monospacedDigit()
    /// The same sizes with the font's own (proportional) digits, for numbers inside a sentence ("Keel 1.0.1 is out",
    /// "Keel uses 59 MB memory"): equal-width digits leave gaps around a 1 there. The fonts above keep equal-width
    /// digits for numbers that line up in columns or change while you look (meters, sizes, percentages).
    static let nameText = Font.system(size: bodySize, weight: .medium)
    static let metaText = Font.system(size: labelSize)
    static let captionText = Font.system(size: captionSize)

    /// Monospaced only for paths, branches and commands (12, or 11 inside dense process rows).
    static let mono = Font.system(size: labelSize, design: .monospaced)
    static let monoSmall = Font.system(size: captionSize, design: .monospaced)
}

extension View {
    /// The quiet wrapping line used for captions, hints and footnotes: `Typo.meta` in `color` (`Tk.text3` by default,
    /// `Tk.text2` for one a little stronger), 2 pt between lines, and never cut: it wraps to as many lines as it needs.
    func noteStyle(_ color: Color = Tk.text3) -> some View {
        font(Typo.meta)
            .foregroundStyle(color)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Puts the middle of a small mark (a dot, a checkbox, a bar, a meter) on the middle of the capital letters of
    /// the first line of text beside it, so it sits on the words and not on their line box (which has room for
    /// descenders and so looks low), and stays on the FIRST line when the text wraps. Use it inside an
    /// `HStack(alignment: .firstTextBaseline)` and pass the size of that text (`Typo.bodySize`, `labelSize`,
    /// `captionSize`). `DotLabel` does this for a dot and its words.
    func centeredOnCapHeight(_ textSize: CGFloat) -> some View {
        alignmentGuide(.firstTextBaseline) { d in d.height / 2 + Typo.capHeight(textSize) / 2 }
    }
}

// MARK: - Spacing and shape (4 pt grid)

enum Sp {
    static let panelWidth: CGFloat = 380
    static let panelHeight: CGFloat = 600
    /// Panel padding around scrolling content.
    static let pad: CGFloat = 16
    /// Row padding: left / right and top / bottom.
    static let rowH: CGFloat = 12
    static let rowV: CGFloat = 10
    /// Space between sections.
    static let section: CGFloat = 20
    /// Space between a section heading and its content.
    static let heading: CGFloat = 10
    /// Width of the scrolling content (panel - 2 * pad).
    static let contentWidth: CGFloat = 380 - 32

    // Gaps inside a line, from the tightest. Pick by what sits before the words, never a raw number.
    /// Between a title and the quiet line under it.
    static let lineGap: CGFloat = 2
    /// Between an 8 pt dot (or a small inline glyph: a credit card, a lock) and the words it belongs to:
    /// "● Work", "● Memory is fine". `DotLabel` uses it.
    static let dotGap: CGFloat = 6
    /// Between buttons side by side, between a pill and the text before it, and between a title and a "● word"
    /// pair after it.
    static let buttonGap: CGFloat = 8
    /// Between a row's leading mark (a state dot, a chevron, a checkbox's column) and the row's text column.
    static let leadGap: CGFloat = 10
    /// Between a 30 pt icon tile, a 16 pt checkbox or a footer's 18 pt icon column and the text beside it.
    static let tileGap: CGFloat = 12
    /// The gap around the chosen segment inside a segmented control's track (see `Rad.segment`).
    static let trackInset: CGFloat = 3
}

/// Corner radii from the spec: 14 panel, 12 sheets, 10 row groups, 8 buttons; pills are `Capsule()`.
/// Corners stay concentric: an inner radius is the outer one minus the padding between them.
enum Rad {
    /// The outer step of the scale. The popover's own corner is drawn by macOS, so no view uses this; it stays as
    /// the number the smaller radii are measured from.
    static let panel: CGFloat = 14
    static let sheet: CGFloat = 12
    static let group: CGFloat = 10
    static let button: CGFloat = 8
    /// Compact buttons inside rows (28 pt high).
    static let compact: CGFloat = 7
    /// Segmented control track and the chosen segment inside it: concentric, the segment is the track minus the
    /// 3 pt inset between them (`Sp.trackInset`).
    static let track: CGFloat = 9
    static let segment: CGFloat = track - Sp.trackInset
    static let checkbox: CGFloat = 5
}
