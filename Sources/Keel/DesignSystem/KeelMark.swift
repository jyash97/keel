// KeelMark.swift
// Layer: UI / DesignSystem. The Keel mark as a SwiftUI shape: a sailing hull seen from the side, the
// keel fin and bulb below it, a small rudder. Four parts in a square; the shape is centred in whatever
// frame it gets and scales to fit. The path data is KeelMarkData (KeelCore), the same data the menu bar
// drawing (MenuBarIcon.keelMark) reads, so the two are one mark.
//
//   KeelMark().fill(Tk.text).frame(width: 15, height: 15)          // the panel header
//   KeelMark(part: 0).trim(from: 0, to: 0.5).stroke(...)            // one part, for the intro's drawing-in
//
// There is no animation here: the intro (Sources/Keel/Onboarding) drives `trim` from its timeline.
import SwiftUI
import KeelCore

struct KeelMark: Shape {
    /// 0 hull, 1 fin, 2 bulb, 3 rudder. nil draws all four.
    var part: Int?

    init(part: Int? = nil) {
        self.part = part
    }

    func path(in rect: CGRect) -> Path {
        let side = CGFloat(KeelMarkData.viewBox)
        let scale = min(rect.width, rect.height) / side
        // Centre the square in the rect.
        let originX = rect.minX + (rect.width - side * scale) / 2
        let originY = rect.minY + (rect.height - side * scale) / 2
        func point(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: originX + CGFloat(x) * scale, y: originY + CGFloat(y) * scale)
        }
        var path = Path()
        let parts: [[KeelMarkData.Segment]]
        if let index = part, KeelMarkData.parts.indices.contains(index) {
            parts = [KeelMarkData.parts[index]]
        } else {
            parts = KeelMarkData.parts
        }
        for segments in parts {
            for segment in segments {
                switch segment {
                case .move(let x, let y):
                    path.move(to: point(x, y))
                case .line(let x, let y):
                    path.addLine(to: point(x, y))
                case .quad(let cx, let cy, let x, let y):
                    path.addQuadCurve(to: point(x, y), control: point(cx, cy))
                case .close:
                    path.closeSubpath()
                }
            }
        }
        return path
    }
}
