// MenuBarIcon.swift
// Layer: App (AppKit drawing).
// Draws the menu bar item.
//   - "AI limits" mode: one badge + percentage per tool / account, side by side:
//       [C] 86%  [X] 12%      (filled square = Claude Code, outlined square = Codex; see UsageProviders)
//     The percentage is the tighter of that account's 5-hour and weekly windows; hover for both.
//     With no limits known yet, the Keel mark is shown instead (before v0.9.0: an empty two-ring glyph).
//   - "Memory" mode: three blocks.
// Normally a "template" image (macOS tints it to match the menu bar). When a number passes 70 % /
// 90 % or something needs attention, it is drawn in explicit colours (amber / red numbers, plus a
// small mark at the end). The mark has a SHAPE as well as a colour: a plain amber dot means
// "warning", a red disc with a cut-out "!" means "critical". At most 2 providers are drawn, then "+N".
// With two or more Claude accounts side by side, each filled badge takes its account's colour
// (`MenuBarUsage.colorIndex`, `accountColor`; Settings > Appearance can turn it off). The letter stays
// cut out and the numbers keep their ink / amber / red, so the image is explicit-colour then too.
import AppKit
import CoreText
import KeelCore

enum MenuBarIcon {
    /// The Keel mark as a menu bar image: shown in "AI limits" mode while no limit is known yet (it keeps
    /// Keel visible, and says whose icon this is). A template image, so macOS tints it like any other
    /// menu bar icon. It is cropped to the mark's own outline and fitted to `markWidth` points wide, so
    /// it is as large as the 16 pt bar allows. Same drawing data as the panel header (KeelMarkData).
    static let markWidth: CGFloat = 18

    /// What VoiceOver says for the menu bar item (its accessibility value, next to the label "Keel"):
    /// the tooltip lines (each tool's limits, the account when there are several) then the memory state in
    /// words, joined with " · ": "Claude Code: 5 h 41%, week 20% · Memory is fine". The image is a picture
    /// of numbers and a colour, so nothing in it is readable without this.
    static func accessibilitySummary(for state: MenuBarState) -> String {
        var parts = state.tooltip.split(separator: "\n").map(String.init).filter { !$0.isEmpty }
        // The tooltip already starts with the memory sentence when pressure is not normal or in Memory mode.
        if !parts.contains(where: { $0.hasPrefix("Memory is") }) {
            switch state.pressure {
            case .normal: parts.append("Memory is fine")
            case .warning: parts.append("Memory is getting tight")
            case .critical: parts.append("Memory is very tight")
            }
        }
        return parts.joined(separator: " \u{00B7} ")
    }

    static func keelMark(attention: Attention, isDark: Bool) -> NSImage {
        let needsColour = attention != .none
        let markSize = attentionSize(attention)
        let width = needsColour ? markWidth + attentionGap + markSize : markWidth
        let size = NSSize(width: width, height: 16)
        let image = NSImage(size: size, flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return true }
            let ink: NSColor = needsColour ? (isDark ? .white : .black) : .black
            ctx.saveGState()
            ctx.setFillColor(ink.cgColor)
            for part in MenuBarIcon.keelMarkPaths(in: CGRect(x: 0, y: 0, width: markWidth, height: 16)) {
                ctx.addPath(part)
                ctx.fillPath()
            }
            ctx.restoreGState()
            if needsColour {
                let rect = NSRect(x: size.width - markSize, y: (16 - markSize) / 2, width: markSize, height: markSize)
                MenuBarIcon.drawAttention(attention, in: rect)
            }
            return true
        }
        image.isTemplate = !needsColour
        return image
    }

    /// The four parts of the mark (hull, fin, bulb, rudder) as paths in AppKit's y-up space, scaled so
    /// the mark's outline fits `box` (width first; it is centred in both directions).
    static func keelMarkPaths(in box: CGRect) -> [CGPath] {
        // SVG space is y-down: flip while building, then fit.
        let side = KeelMarkData.viewBox
        var paths: [CGMutablePath] = []
        for segments in KeelMarkData.parts {
            let path = CGMutablePath()
            for segment in segments {
                switch segment {
                case .move(let x, let y):
                    path.move(to: CGPoint(x: x, y: side - y))
                case .line(let x, let y):
                    path.addLine(to: CGPoint(x: x, y: side - y))
                case .quad(let cx, let cy, let x, let y):
                    path.addQuadCurve(to: CGPoint(x: x, y: side - y),
                                      control: CGPoint(x: cx, y: side - cy))
                case .close:
                    path.closeSubpath()
                }
            }
            paths.append(path)
        }
        // The outline of all four together.
        var outline = CGRect.null
        for path in paths { outline = outline.union(path.boundingBoxOfPath) }
        guard !outline.isNull, outline.width > 0, outline.height > 0 else { return [] }
        let scale = min(box.width / outline.width, box.height / outline.height)
        // Move the outline's middle onto the box's middle (to a whole half point, so edges stay crisp).
        let dx = ((box.midX - outline.midX * scale) * 2).rounded() / 2
        let dy = ((box.midY - outline.midY * scale) * 2).rounded() / 2
        var transform = CGAffineTransform(translationX: dx, y: dy).scaledBy(x: scale, y: scale)
        return paths.compactMap { $0.copy(using: &transform) }
    }

    /// "AI limits" mode with one badge + percentage per tool / account.
    static func usageImage(usages: [MenuBarUsage], moreCount: Int, attention: Attention, isDark: Bool) -> NSImage {
        // An account-coloured badge is an explicit colour too: a template image would tint it back to one ink.
        let needsColour = attention != .none || usages.contains { $0.tone != .neutral || $0.colorIndex != nil }
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        let badgeSize: CGFloat = 14
        // Gaps on the 4 pt grid: a badge belongs to its number (4), the next pair stands twice as far (8), and the
        // attention mark keeps the badge's 4 from the last number (`attentionGap`).
        let badgeGap: CGFloat = 4      // badge -> number
        let itemGap: CGFloat = 8       // number -> next badge
        let markSize = attentionSize(attention)
        // 11 pt, the smallest text Keel draws anywhere (the caption floor).
        let moreFont = NSFont.systemFont(ofSize: 11, weight: .medium)
        let moreText = moreCount > 0 ? "+\(moreCount)" : ""
        let moreWidth = moreCount > 0 ? ceil((moreText as NSString).size(withAttributes: [.font: moreFont]).width) : 0

        // Measure first so the image is exactly as wide as its content.
        let texts = usages.map { "\($0.percent)%" }
        let widths = texts.map { ceil(($0 as NSString).size(withAttributes: [.font: font]).width) }
        var width: CGFloat = 0
        for (i, w) in widths.enumerated() { width += badgeSize + badgeGap + w + (i < widths.count - 1 ? itemGap : 0) }
        if moreCount > 0 { width += itemGap + moreWidth }
        if attention != .none { width += attentionGap + markSize }
        let size = NSSize(width: max(width, 16), height: 16)

        let image = NSImage(size: size, flipped: false) { _ in
            let ink: NSColor = needsColour ? (isDark ? .white : .black) : .black
            var x: CGFloat = 0
            for (i, usage) in usages.enumerated() {
                // Whole points, so the badge edges land on pixels at 1x and 2x (a half-point offset made
                // the outlined Codex badge look skewed).
                let badgeRect = NSRect(x: x.rounded(), y: ((16 - badgeSize) / 2).rounded(), width: badgeSize, height: badgeSize)
                let badgeInk = usage.colorIndex.flatMap { MenuBarIcon.accountColor($0, isDark: isDark) } ?? ink
                MenuBarIcon.drawBadge(usage.badge, in: badgeRect, ink: badgeInk)
                x += badgeSize + badgeGap

                let colour: NSColor
                switch usage.tone {
                case .crit: colour = MenuBarIcon.red
                case .warn: colour = MenuBarIcon.amber
                default: colour = ink
                }
                let text = texts[i] as NSString
                let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: colour]
                let textHeight = text.size(withAttributes: attrs).height
                text.draw(at: NSPoint(x: x, y: (16 - textHeight) / 2), withAttributes: attrs)
                x += widths[i] + itemGap
            }
            if moreCount > 0 {
                let attrs: [NSAttributedString.Key: Any] = [.font: moreFont, .foregroundColor: ink.withAlphaComponent(0.75)]
                let textHeight = (moreText as NSString).size(withAttributes: attrs).height
                (moreText as NSString).draw(at: NSPoint(x: x, y: (16 - textHeight) / 2), withAttributes: attrs)
            }
            if attention != .none {
                let rect = NSRect(x: size.width - markSize, y: (16 - markSize) / 2, width: markSize, height: markSize)
                MenuBarIcon.drawAttention(attention, in: rect)
            }
            return true
        }
        image.isTemplate = !needsColour
        return image
    }

    static let red = NSColor(srgbRed: 0.94, green: 0.33, blue: 0.29, alpha: 1)
    static let amber = NSColor(srgbRed: 0.96, green: 0.71, blue: 0.24, alpha: 1)

    /// The account colours of Settings > Accounts (blue, purple, pink), for the dark and the light menu bar.
    /// The same values as `Tk.profile` in DesignSystem/Tokens.swift: change both together. (The menu bar
    /// image is drawn with plain NSColors for the menu bar's own appearance, not the panel's theme.)
    static let accountHexDark: [UInt32] = [0x5B9DFF, 0xB48CFF, 0xFF7EB6]
    static let accountHexLight: [UInt32] = [0x2563D0, 0x7A4FD6, 0xB8336F]

    /// One account colour for a badge in the menu bar, picked by the menu bar's appearance. nil for an
    /// index outside the palette (the badge then keeps the ink).
    static func accountColor(_ index: Int, isDark: Bool) -> NSColor? {
        let palette = isDark ? accountHexDark : accountHexLight
        guard palette.indices.contains(index) else { return nil }
        let hex = palette[index]
        return NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                       green: CGFloat((hex >> 8) & 0xFF) / 255,
                       blue: CGFloat(hex & 0xFF) / 255,
                       alpha: 1)
    }

    /// The gap between what the item shows (the mark, the last number, the memory blocks' ink) and the attention mark.
    static let attentionGap: CGFloat = 4

    /// Width and height of the attention mark. The critical disc is bigger so its "!" can be read.
    static func attentionSize(_ attention: Attention) -> CGFloat {
        attention == .critical ? 8 : 5
    }

    /// The attention mark. Warning: a plain amber dot. Critical: a red disc with a "!" cut out of
    /// it. The two differ in shape, not only in colour.
    static func drawAttention(_ attention: Attention, in rect: NSRect) {
        switch attention {
        case .none:
            return
        case .warning:
            amber.setFill()
            NSBezierPath(ovalIn: rect).fill()
        case .critical:
            red.setFill()
            NSBezierPath(ovalIn: rect).fill()
            let font = NSFont.systemFont(ofSize: 7, weight: .heavy)
            let mark = "!" as NSString
            let markSize = mark.size(withAttributes: [.font: font])
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current?.compositingOperation = .destinationOut
            mark.draw(at: NSPoint(x: rect.midX - markSize.width / 2, y: rect.midY - markSize.height / 2),
                      withAttributes: [.font: font, .foregroundColor: NSColor.black])
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    /// Filled square with the letter cut out (Claude Code), or an outlined square with the letter
    /// drawn in (Codex). The cut-out keeps the filled badge readable in a one-colour template image.
    ///
    /// "C" and "X" (the two agent badges) are drawn as strokes, not as font glyphs: even centred on its
    /// ink, a font's X looked off-centre at 14 pt because the glyph's side bearings and optical weight
    /// are not symmetric. The strokes are laid out in a fixed 14 x 14 box (`BadgeSymbol`) and scaled to
    /// the badge, so they are exactly centred at every size. Any other letter (a profile's initial) is
    /// still drawn as its glyph outline, centred on that outline and not on the font's line box.
    static func drawBadge(_ badge: AgentBadge, in rect: NSRect, ink: NSColor) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let box = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
        let scale = min(box.width, box.height) / BadgeSymbol.box
        let symbol = BadgeSymbol(letter: badge.letter)
        let fontSize: CGFloat = badge.letter.count > 1 ? box.height * 0.5 : box.height * 0.64
        let glyph: CGPath? = symbol == nil ? MenuBarIcon.letterPath(badge.letter, size: fontSize, centeredIn: box) : nil

        ctx.saveGState()
        switch badge.style {
        case .filled:
            let corner = BadgeSymbol.filledCorner * scale
            ctx.addPath(CGPath(roundedRect: box, cornerWidth: corner, cornerHeight: corner, transform: nil))
            ctx.setFillColor(ink.cgColor)
            ctx.fillPath()
            if let symbol = symbol {
                ctx.setBlendMode(.destinationOut)
                symbol.stroke(in: box, scale: scale, ctx: ctx)
            } else if let glyph = glyph {
                ctx.setBlendMode(.destinationOut)
                ctx.addPath(glyph)
                ctx.fillPath()
            }
        case .outlined:
            let line = BadgeSymbol.outlineWidth * scale
            let inner = box.insetBy(dx: BadgeSymbol.outlineInset * scale, dy: BadgeSymbol.outlineInset * scale)
            let corner = BadgeSymbol.outlinedCorner * scale
            ctx.addPath(CGPath(roundedRect: inner, cornerWidth: corner, cornerHeight: corner, transform: nil))
            ctx.setStrokeColor(ink.cgColor)
            ctx.setLineWidth(line)
            ctx.strokePath()
            if let symbol = symbol {
                ctx.setStrokeColor(ink.cgColor)
                symbol.stroke(in: box, scale: scale, ctx: ctx)
            } else if let glyph = glyph {
                ctx.addPath(glyph)
                ctx.setFillColor(ink.cgColor)
                ctx.fillPath()
            }
        }
        ctx.restoreGState()
    }

    /// The stroked "C" and "X" of the two agent badges, drawn in a 14 x 14 box with y pointing down (as
    /// the numbers were designed) and flipped into the badge rect when drawn.
    struct BadgeSymbol: Equatable {
        enum Kind { case c, x }
        let kind: Kind

        static let box: CGFloat = 14
        static let filledCorner: CGFloat = 3.5
        static let outlinedCorner: CGFloat = 2.9
        static let outlineInset: CGFloat = 0.65
        static let outlineWidth: CGFloat = 1.3

        init?(letter: String) {
            switch letter {
            case "C": kind = .c
            case "X": kind = .x
            default: return nil
            }
        }

        var lineWidth: CGFloat {
            switch kind {
            case .c: return 1.75
            case .x: return 1.55
            }
        }

        /// The strokes in the 14 x 14 box, y down.
        var path: CGPath {
            let path = CGMutablePath()
            switch kind {
            case .c:
                // An open arc around (7, 7), radius 3.05, from the upper right to the lower right the long
                // way round (through the left). In this y-down box the start is at -45 degrees; going
                // clockwise (decreasing angle) passes 180 degrees, the left side, and ends at +45 degrees.
                path.addArc(center: CGPoint(x: 7, y: 7), radius: 3.05,
                            startAngle: -.pi / 4, endAngle: .pi / 4, clockwise: true)
            case .x:
                path.move(to: CGPoint(x: 4.6, y: 4.6))
                path.addLine(to: CGPoint(x: 9.4, y: 9.4))
                path.move(to: CGPoint(x: 9.4, y: 4.6))
                path.addLine(to: CGPoint(x: 4.6, y: 9.4))
            }
            return path
        }

        /// Strokes the symbol into `box` with round caps, using the current blend mode and stroke colour.
        func stroke(in rect: CGRect, scale: CGFloat, ctx: CGContext) {
            // Scale to the rect, then flip y: SVG-style coordinates are y-down, AppKit's are y-up.
            var transform = CGAffineTransform(translationX: rect.minX, y: rect.maxY)
                .scaledBy(x: scale, y: -scale)
            guard let placed = path.copy(using: &transform) else { return }
            ctx.addPath(placed)
            ctx.setLineWidth(lineWidth * scale)
            ctx.setLineCap(.round)
            ctx.strokePath()
        }
    }

    /// The outline of `text` in SF Pro Rounded Bold, moved so the middle of its ink sits on the middle
    /// of `rect` (rounded to half points). Nil when the font has no glyph for it.
    static func letterPath(_ text: String, size: CGFloat, centeredIn rect: CGRect) -> CGPath? {
        let base = NSFont.systemFont(ofSize: size, weight: .bold)
        let font: NSFont
        if let rounded = base.fontDescriptor.withDesign(.rounded), let f = NSFont(descriptor: rounded, size: size) {
            font = f
        } else {
            font = base
        }
        let ctFont = font as CTFont
        let chars = Array(text.utf16)
        guard !chars.isEmpty else { return nil }
        var glyphs = [CGGlyph](repeating: 0, count: chars.count)
        guard CTFontGetGlyphsForCharacters(ctFont, chars, &glyphs, chars.count) else { return nil }
        var advances = [CGSize](repeating: .zero, count: glyphs.count)
        _ = CTFontGetAdvancesForGlyphs(ctFont, .horizontal, glyphs, &advances, glyphs.count)
        let path = CGMutablePath()
        var x: CGFloat = 0
        for (i, g) in glyphs.enumerated() {
            if let outline = CTFontCreatePathForGlyph(ctFont, g, nil) {
                path.addPath(outline, transform: CGAffineTransform(translationX: x, y: 0))
            }
            x += advances[i].width
        }
        let ink = path.boundingBoxOfPath
        guard !ink.isNull, ink.width > 0, ink.height > 0 else { return nil }
        let dx = ((rect.midX - ink.midX) * 2).rounded() / 2
        let dy = ((rect.midY - ink.midY) * 2).rounded() / 2
        var move = CGAffineTransform(translationX: dx, y: dy)
        return path.copy(using: &move)
    }

    /// The same badge as a template image for SwiftUI (Now tab, Settings), so the panel and the menu bar
    /// draw it identically. Tint it with `.foregroundStyle`.
    static func badgeImage(_ badge: AgentBadge, side: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            MenuBarIcon.drawBadge(badge, in: rect, ink: .black)
            return true
        }
        image.isTemplate = true
        return image
    }

    /// "Memory" mode: three stacked blocks that fill from the bottom as memory is used.
    /// A template image (tinted by macOS) while pressure is Normal and nothing needs attention;
    /// amber at Elevated, red at Critical. When something needs attention the image is a little
    /// wider and ends with the same mark as the AI limits icon (dot = warning, "!" = critical).
    static func memoryImage(fraction: Double, pressure: Pressure, attention: Attention, isDark: Bool) -> NSImage {
        let markSize = attentionSize(attention)
        // The blocks' ink ends 2 pt inside the 16 pt square, so 2 more make the same 4 pt gap to the mark as in the
        // other two images.
        let size = NSSize(width: attention == .none ? 16 : 16 + attentionGap - 2 + markSize, height: 16)
        let tinted = pressure != .normal || attention != .none
        let image = NSImage(size: size, flipped: false) { _ in
            let ink: NSColor
            switch pressure {
            case .normal: ink = tinted ? (isDark ? .white : .black) : .black
            case .warning: ink = MenuBarIcon.amber
            case .critical: ink = MenuBarIcon.red
            }
            let f = min(max(fraction, 0), 1)
            let blockHeight: CGFloat = 3.6
            let gap: CGFloat = 1.6
            let originY: CGFloat = (16 - (3 * blockHeight + 2 * gap)) / 2
            // Block 0 is the bottom one (AppKit's y axis points up).
            for index in 0..<3 {
                let rect = NSRect(x: 2, y: originY + CGFloat(index) * (blockHeight + gap), width: 12, height: blockHeight)
                let outline = NSBezierPath(roundedRect: rect, xRadius: 1.2, yRadius: 1.2)
                ink.withAlphaComponent(0.28).setFill()
                outline.fill()
                // How much of this block is filled: 0 ... 1.
                let part = min(max(f * 3 - Double(index), 0), 1)
                if part > 0 {
                    let filled = NSRect(x: rect.minX, y: rect.minY, width: rect.width * CGFloat(part), height: rect.height)
                    NSGraphicsContext.saveGraphicsState()
                    outline.addClip()
                    ink.setFill()
                    NSBezierPath(rect: filled).fill()
                    NSGraphicsContext.restoreGraphicsState()
                }
            }
            if attention != .none {
                let rect = NSRect(x: size.width - markSize, y: (16 - markSize) / 2, width: markSize, height: markSize)
                MenuBarIcon.drawAttention(attention, in: rect)
            }
            return true
        }
        image.isTemplate = !tinted
        return image
    }
}
