// OwnerBar.swift
// Layer: UI / DesignSystem. The by-owner memory bar and its legend, plus the hatched fill used
// for "Leftovers". No images: stripes are drawn with a SwiftUI Canvas. Fixed width, no GeometryReader.
// Owners have their own hue (indigo / blue / violet / teal for the largest apps, orange for AI
// agents, grey for the rest, striped red for Leftovers) and are always named in the legend.
import SwiftUI

/// A rectangle filled with diagonal stripes of one colour (the "Leftovers" segment).
struct HatchedFill: View {
    let color: Color

    var body: some View {
        Canvas { context, size in
            // Light base so the stripes read as "hatched" and not as a solid block.
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(color.opacity(0.35)))
            var path = Path()
            var x: CGFloat = -size.height
            while x < size.width {
                path.move(to: CGPoint(x: x, y: size.height))
                path.addLine(to: CGPoint(x: x + size.height, y: 0))
                x += 4
            }
            context.stroke(path, with: .color(color), lineWidth: 1.2)
        }
    }
}

/// One fill for a swatch: solid colour, or stripes for leftovers.
struct SwatchFill: View {
    let swatch: Swatch

    var body: some View {
        if swatch == .leftovers {
            HatchedFill(color: Tk.critFill)
        } else {
            Rectangle().fill(Tk.swatch(swatch))
        }
    }
}

/// Small colour square used in the legend.
struct SwatchSquare: View {
    let swatch: Swatch
    var size: CGFloat = 8

    var body: some View {
        SwatchFill(swatch: swatch)
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
    }
}

/// Small colour dot before a group name on the Memory tab. Same fill as the legend swatch
/// (striped red for leftovers), so a row and its legend entry always match.
struct SwatchDot: View {
    let swatch: Swatch
    var size: CGFloat = 8

    var body: some View {
        SwatchFill(swatch: swatch)
            .frame(width: size, height: size)
            .clipShape(Circle())
    }
}

/// One horizontal bar split by owner (10 pt high, 2 pt gaps). Widths are fractions of installed RAM;
/// the empty rest is free memory.
struct OwnerBar: View {
    let segments: [OwnerSegmentModel]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(segments) { segment in
                SwatchFill(swatch: segment.swatch)
                    .frame(width: max(Sp.contentWidth * CGFloat(segment.fraction) - 2, 2))
            }
            Spacer(minLength: 0)
        }
        .frame(width: Sp.contentWidth, height: 10, alignment: .leading)
        .background(Tk.track)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}

/// Colour square + name + size, wrapped over several lines by a simple flow of rows of two.
struct OwnerLegend: View {
    let segments: [OwnerSegmentModel]

    var body: some View {
        // Two columns keep the legend compact without GeometryReader or custom layout.
        let columns = [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)]
        LazyVGrid(columns: columns, alignment: .leading, spacing: 6) {
            ForEach(segments) { segment in
                // The swatch is the owner's dot: the same gap and centring as every other dot and its words.
                DotLabel(textSize: Typo.labelSize) {
                    SwatchSquare(swatch: segment.swatch)
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(segment.name)
                            .font(Typo.meta)
                            .foregroundStyle(Tk.text2)
                            .lineLimit(1)
                        Text(segment.bytesText)
                            .font(Typo.meta)
                            .foregroundStyle(Tk.text3)
                            .lineLimit(1)
                            .layoutPriority(1)
                    }
                }
                // One VoiceOver line per owner: "Cursor 2.1 GB".
                .accessibilityElement(children: .combine)
            }
        }
    }
}
