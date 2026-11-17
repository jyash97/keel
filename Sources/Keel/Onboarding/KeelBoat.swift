// KeelBoat.swift
// Layer: UI / Onboarding. The little boat from the website (coral hull, cream sails, navy outline, an
// outboard motor), as native shapes so the introduction can draw it in a Canvas. The paths are the
// website's SVG (viewBox 0 0 200 172), converted one to one: y = 110 is the waterline. `above` is drawn
// over the water, `below` (the hull, keel and motor under the surface) in one translucent colour.
import SwiftUI

/// Which colour a part of the boat takes (see `BoatColors`).
enum BoatPaint {
    case sail, sail2, ink, flag, metal, hull, trim, under
}

struct BoatPart {
    let path: Path
    let fill: BoatPaint?
    let stroke: BoatPaint?
    let lineWidth: CGFloat
    let opacity: Double
}

/// The colours of the website, dark and light.
struct BoatColors {
    let sail, sail2, ink, flag, metal, hull, trim, under, wave, waterTop, glow, background: Color

    static func forScheme(_ scheme: ColorScheme) -> BoatColors {
        if scheme == .dark {
            return BoatColors(sail: hex(0xEBD3C6), sail2: hex(0xD8B3A2), ink: hex(0x06123A), flag: hex(0xE9B43C),
                              metal: hex(0x8E9BC4), hull: hex(0xE8694A), trim: hex(0xF6E9E0),
                              under: Color(red: 206 / 255, green: 214 / 255, blue: 228 / 255).opacity(0.5),
                              wave: hex(0x8EC1FF), waterTop: hex(0x173A5E),
                              glow: Color(red: 52 / 255, green: 110 / 255, blue: 178 / 255).opacity(0.42),
                              background: hex(0x17181B))
        }
        return BoatColors(sail: hex(0xFFEDE3), sail2: hex(0xFFD2BE), ink: hex(0x0B2A72), flag: hex(0xFFC43D),
                          metal: hex(0xC5D0F2), hull: hex(0xFF7550), trim: hex(0xFFFFFF),
                          under: Color(red: 26 / 255, green: 32 / 255, blue: 44 / 255).opacity(0.24),
                          wave: hex(0x3D7CC4), waterTop: hex(0xD7E5F3),
                          glow: Color(red: 150 / 255, green: 196 / 255, blue: 240 / 255).opacity(0.45),
                          background: hex(0xF7F7F5))
    }

    func color(_ paint: BoatPaint) -> Color {
        switch paint {
        case .sail: return sail
        case .sail2: return sail2
        case .ink: return ink
        case .flag: return flag
        case .metal: return metal
        case .hull: return hull
        case .trim: return trim
        case .under: return under
        }
    }

    private static func hex(_ value: UInt32) -> Color {
        Color(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
              blue: Double(value & 0xFF) / 255)
    }
}

enum KeelBoat {
    /// The boat's coordinate box (the website's SVG viewBox).
    static let size = CGSize(width: 200, height: 172)
    /// The waterline in boat coordinates.
    static let waterline: CGFloat = 110
    /// The point the boat rocks around (the website's transform-origin).
    static let pivot = CGPoint(x: 100, y: 128)

    private static func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    private static func part(fill: BoatPaint?, stroke: BoatPaint?, width: CGFloat, opacity: Double,
                             _ build: (inout Path) -> Void) -> BoatPart {
        var path = Path()
        build(&path)
        return BoatPart(path: path, fill: fill, stroke: stroke, lineWidth: width, opacity: opacity)
    }

    /// Sails, mast, flag, motor and hull: drawn over the water (clipped to y < 110).
    static let above: [BoatPart] = [
        part(fill: .sail, stroke: .ink, width: 1.4, opacity: 1) { p in
            p.move(to: P(110.6, 17))
            p.addCurve(to: P(47, 96.6), control1: P(97, 41), control2: P(72, 76))
            p.addLine(to: P(110.6, 96.6))
            p.closeSubpath()
        },
        part(fill: nil, stroke: .ink, width: 0.8, opacity: 0.3) { p in
            p.move(to: P(110.6, 44))
            p.addCurve(to: P(74, 89), control1: P(101, 60), control2: P(88, 77))
        },
        part(fill: nil, stroke: .ink, width: 0.8, opacity: 0.3) { p in
            p.move(to: P(110.6, 70))
            p.addCurve(to: P(92, 91), control1: P(105, 78), control2: P(99, 85))
        },
        part(fill: .sail2, stroke: .ink, width: 1.4, opacity: 1) { p in
            p.move(to: P(115.4, 21))
            p.addCurve(to: P(175.4, 94.6), control1: P(128.6, 47), control2: P(151, 74))
            p.addLine(to: P(116.8, 96))
            p.closeSubpath()
        },
        part(fill: .ink, stroke: nil, width: 0, opacity: 1) { p in
            p.move(to: P(111.6, 8))
            p.addLine(to: P(113.4, 8))
            p.addLine(to: P(113.6, 101))
            p.addLine(to: P(111.4, 101))
            p.closeSubpath()
        },
        part(fill: .flag, stroke: .ink, width: 1, opacity: 1) { p in
            p.move(to: P(113.4, 8.6))
            p.addCurve(to: P(127, 11.8), control1: P(118, 9.4), control2: P(122, 10.2))
            p.addCurve(to: P(113.4, 15), control1: P(122, 13.2), control2: P(118, 14.2))
            p.closeSubpath()
        },
        part(fill: .ink, stroke: nil, width: 0, opacity: 1) { p in
            p.move(to: P(18, 90.6))
            p.addLine(to: P(31, 93.2))
            p.addCurve(to: P(31, 94.6), control1: P(31.8, 93.4), control2: P(31.8, 94.6))
            p.addLine(to: P(18, 92.6))
            p.closeSubpath()
        },
        part(fill: .ink, stroke: nil, width: 0, opacity: 1) { p in
            p.move(to: P(18.6, 96.4))
            p.addLine(to: P(23.4, 96.8))
            p.addLine(to: P(23.8, 102))
            p.addLine(to: P(19.2, 101.6))
            p.closeSubpath()
        },
        part(fill: .metal, stroke: .ink, width: 1, opacity: 1) { p in
            p.move(to: P(10.6, 98.4))
            p.addLine(to: P(15.8, 98.4))
            p.addLine(to: P(15.2, 121))
            p.addLine(to: P(11.2, 121))
            p.closeSubpath()
        },
        part(fill: .hull, stroke: .ink, width: 1.2, opacity: 1) { p in
            p.move(to: P(20.4, 90.4))
            p.addCurve(to: P(15.6, 86), control1: P(20.4, 87.6), control2: P(18.6, 86))
            p.addLine(to: P(9.6, 86.4))
            p.addCurve(to: P(5.8, 91), control1: P(7, 86.6), control2: P(5.6, 88.4))
            p.addLine(to: P(6.4, 95.8))
            p.addCurve(to: P(9.6, 98.6), control1: P(6.6, 97.6), control2: P(7.8, 98.6))
            p.addLine(to: P(18.4, 98.6))
            p.addCurve(to: P(20.4, 96.4), control1: P(19.8, 98.6), control2: P(20.4, 97.8))
            p.closeSubpath()
        },
        part(fill: nil, stroke: .trim, width: 1, opacity: 0.8) { p in
            p.move(to: P(8, 90.4))
            p.addCurve(to: P(11.6, 88.1), control1: P(8.6, 88.8), control2: P(9.8, 88.2))
            p.addLine(to: P(15.6, 88))
        },
        part(fill: .hull, stroke: .ink, width: 1.4, opacity: 1) { p in
            p.move(to: P(20, 99))
            p.addCurve(to: P(182, 94), control1: P(70, 102.4), control2: P(130, 102.4))
            p.addCurve(to: P(170, 113), control1: P(181.2, 101.6), control2: P(177.4, 108.6))
            p.addCurve(to: P(36, 113), control1: P(140, 120.4), control2: P(70, 120.4))
            p.addLine(to: P(20, 99))
            p.closeSubpath()
        },
        part(fill: nil, stroke: .trim, width: 2.2, opacity: 1) { p in
            p.move(to: P(24.5, 104.4))
            p.addCurve(to: P(179.4, 99.8), control1: P(70, 106.8), control2: P(132, 106.6))
        },
        part(fill: nil, stroke: .ink, width: 0.8, opacity: 0.25) { p in
            p.move(to: P(30, 109.6))
            p.addCurve(to: P(174, 106.2), control1: P(70, 112.6), control2: P(132, 112.2))
        },
    ]

    /// The hull, keel, rudder and motor under the surface: one translucent colour, fading with depth.
    static let below: [BoatPart] = [
        part(fill: .under, stroke: nil, width: 0, opacity: 1) { p in
            p.move(to: P(20, 99))
            p.addCurve(to: P(182, 94), control1: P(70, 102.4), control2: P(130, 102.4))
            p.addCurve(to: P(170, 113), control1: P(181.2, 101.6), control2: P(177.4, 108.6))
            p.addCurve(to: P(36, 113), control1: P(140, 120.4), control2: P(70, 120.4))
            p.addLine(to: P(20, 99))
            p.closeSubpath()
        },
        part(fill: .under, stroke: nil, width: 0, opacity: 1) { p in
            p.move(to: P(101, 117.6))
            p.addLine(to: P(117, 117))
            p.addLine(to: P(108.6, 152.4))
            p.addLine(to: P(101.4, 152.4))
            p.closeSubpath()
        },
        part(fill: .under, stroke: nil, width: 0, opacity: 1) { p in
            p.move(to: P(123, 156))
            p.addCurve(to: P(111, 151), control1: P(123, 152.2), control2: P(117, 151))
            p.addLine(to: P(92, 152))
            p.addCurve(to: P(81, 156), control1: P(87.5, 152.6), control2: P(84, 154.6))
            p.addCurve(to: P(92, 160), control1: P(84, 157.4), control2: P(87.5, 159.4))
            p.addLine(to: P(111, 161))
            p.addCurve(to: P(123, 156), control1: P(117, 161), control2: P(123, 159.8))
            p.closeSubpath()
        },
        part(fill: .under, stroke: nil, width: 0, opacity: 1) { p in
            p.move(to: P(46, 115))
            p.addLine(to: P(54, 115))
            p.addLine(to: P(52.2, 138))
            p.addCurve(to: P(48.2, 138), control1: P(51.8, 140.6), control2: P(48.6, 140.6))
            p.closeSubpath()
        },
        part(fill: .under, stroke: nil, width: 0, opacity: 1) { p in
            p.move(to: P(10.6, 98.4))
            p.addLine(to: P(15.8, 98.4))
            p.addLine(to: P(15.2, 121))
            p.addLine(to: P(11.2, 121))
            p.closeSubpath()
        },
        part(fill: .under, stroke: nil, width: 0, opacity: 1) { p in
            p.move(to: P(6.2, 120.6))
            p.addLine(to: P(19, 120.6))
            p.addLine(to: P(19, 122))
            p.addLine(to: P(6.2, 122))
            p.closeSubpath()
        },
        part(fill: .under, stroke: nil, width: 0, opacity: 1) { p in
            p.move(to: P(8.4, 123.6))
            p.addCurve(to: P(12.4, 122), control1: P(8.4, 122.6), control2: P(10, 122))
            p.addLine(to: P(18.6, 122.3))
            p.addCurve(to: P(21.4, 125), control1: P(20.6, 122.6), control2: P(21.4, 123.8))
            p.addCurve(to: P(18.6, 127.6), control1: P(21.4, 126.2), control2: P(20.6, 127.3))
            p.addLine(to: P(12.4, 127.9))
            p.addCurve(to: P(8.4, 126.4), control1: P(10, 127.9), control2: P(8.4, 127.4))
            p.closeSubpath()
        },
        part(fill: .under, stroke: nil, width: 0, opacity: 1) { p in
            p.move(to: P(13.2, 127.6))
            p.addLine(to: P(16.4, 127.6))
            p.addLine(to: P(15, 133.6))
            p.addLine(to: P(14, 133.6))
            p.closeSubpath()
        },
        part(fill: .under, stroke: nil, width: 0, opacity: 1) { p in
            p.move(to: P(7.4, 125))
            p.addCurve(to: P(7, 119.4), control1: P(6.2, 122.6), control2: P(6, 120.4))
            p.addCurve(to: P(7.8, 125), control1: P(7.6, 120.6), control2: P(8, 122.8))
            p.addCurve(to: P(7, 130.6), control1: P(8, 127.2), control2: P(7.6, 129.4))
            p.addCurve(to: P(7.4, 125), control1: P(6, 129.6), control2: P(6.2, 127.4))
            p.closeSubpath()
        },
        BoatPart(path: Path(ellipseIn: CGRect(x: 6.7, y: 123.9, width: 2.2, height: 2.2)), fill: .under, stroke: nil,
                 lineWidth: 0, opacity: 1),
    ]
}
