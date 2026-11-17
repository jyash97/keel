// OnboardingWater.swift
// Layer: UI / Onboarding. The calm water from the website along the bottom of the introduction: a soft blue
// glow that fades with depth, four thin wave lines drifting at different speeds, and the little boat rocking
// on the surface with its hull and keel faintly visible under the water.
// It is part of the introduction's one allowed animation (docs/DECISIONS.md): every value is a function of
// `time`, drawn in a Canvas inside the introduction's TimelineView, so it stops when that timeline pauses
// (the last step has settled) and is gone when the panel closes. With Reduce motion it is a still picture.
import SwiftUI

struct OnboardingWater: View {
    /// Seconds on any clock that never goes back (the TimelineView's date).
    let time: TimeInterval
    /// False with Reduce motion: the picture holds still.
    let moving: Bool
    @Environment(\.colorScheme) private var scheme

    /// Height of the whole strip, and where the surface sits in it.
    static let height: CGFloat = 92
    private static let surface: CGFloat = 54
    /// The boat is drawn at half the website's size (100 × 86 pt).
    private static let boatScale: CGFloat = 0.5

    /// The website's four lines: wavelength, height, offset from the surface, width, opacity, seconds per loop.
    private struct Wave {
        let length: CGFloat
        let amplitude: CGFloat
        let offset: CGFloat
        let width: CGFloat
        let opacity: Double
        let seconds: Double
    }

    private static let waves: [Wave] = [
        Wave(length: 60, amplitude: 3, offset: 0, width: 1.3, opacity: 0.85, seconds: 7),
        Wave(length: 40, amplitude: 2, offset: 1, width: 1, opacity: 0.55, seconds: 10),
        Wave(length: 88, amplitude: 3.6, offset: -0.5, width: 0.9, opacity: 0.4, seconds: 13),
        Wave(length: 32, amplitude: 1.4, offset: 2, width: 0.8, opacity: 0.35, seconds: 9),
    ]

    var body: some View {
        let colors = BoatColors.forScheme(scheme)
        let t = moving ? time : 0
        Canvas { context, size in
            OnboardingWater.drawWater(in: &context, size: size, colors: colors)
            OnboardingWater.drawWaves(in: &context, size: size, colors: colors, time: t)
            OnboardingWater.drawBoat(in: &context, size: size, colors: colors, time: t)
        }
        .frame(height: OnboardingWater.height)
        .accessibilityHidden(true)
    }

    // MARK: - Water

    /// From the surface down: the deep colour fading into the panel, with a soft glow under the middle.
    private static func drawWater(in context: inout GraphicsContext, size: CGSize, colors: BoatColors) {
        let water = CGRect(x: 0, y: surface, width: size.width, height: size.height - surface)
        context.fill(Path(water), with: .linearGradient(
            Gradient(stops: [.init(color: colors.waterTop, location: 0),
                             .init(color: colors.background, location: 0.88)]),
            startPoint: CGPoint(x: 0, y: water.minY), endPoint: CGPoint(x: 0, y: water.maxY)))
        // An ellipse 60 % of the width wide and 75 % of the water deep, centred on the surface (the
        // website's radial-gradient), drawn as a circle squashed vertically.
        let rx = size.width * 0.6
        let ry = water.height * 0.75
        var glow = context
        glow.clip(to: Path(water))
        glow.translateBy(x: size.width / 2, y: surface)
        glow.scaleBy(x: 1, y: ry / rx)
        glow.fill(Path(ellipseIn: CGRect(x: -rx, y: -rx, width: rx * 2, height: rx * 2)), with: .radialGradient(
            Gradient(stops: [.init(color: colors.glow, location: 0),
                             .init(color: colors.glow.opacity(0), location: 0.72)]),
            center: .zero, startRadius: 0, endRadius: rx))
    }

    // MARK: - Wave lines

    private static func drawWaves(in context: inout GraphicsContext, size: CGSize, colors: BoatColors,
                                  time: TimeInterval) {
        for wave in waves {
            // Two wavelengths per loop, moving left, so the loop joins up without a jump.
            let travel = 2 * wave.length
            let shift = CGFloat((time / wave.seconds).truncatingRemainder(dividingBy: 1)) * travel
            var path = Path()
            var x: CGFloat = -wave.length
            var first = true
            while x <= size.width + wave.length {
                let phase = (x + shift) / wave.length * 2 * .pi
                let y = surface + wave.offset + wave.amplitude * sin(phase)
                if first {
                    path.move(to: CGPoint(x: x, y: y))
                    first = false
                } else {
                    path.addLine(to: CGPoint(x: x, y: y))
                }
                x += 2
            }
            context.stroke(path, with: .color(colors.wave.opacity(wave.opacity)),
                           style: StrokeStyle(lineWidth: wave.width, lineCap: .round, lineJoin: .round))
        }
    }

    // MARK: - The boat

    /// The website's float: down 2.2 pt and tilted 1.2° at a quarter, nearly level at half, down 2.6 pt and
    /// tilted -1° at three quarters, over 6.4 seconds, eased between the keyframes.
    private static func float(at time: TimeInterval) -> (dy: CGFloat, degrees: Double) {
        let keys: [(dy: Double, deg: Double)] = [(0, 0), (2.2, 1.2), (0.5, -0.15), (2.6, -1), (0, 0)]
        let cycle = (time / 6.4).truncatingRemainder(dividingBy: 1) * 4
        let index = min(Int(cycle), 3)
        let f = cycle - Double(index)
        let eased = f * f * (3 - 2 * f)
        let a = keys[index]
        let b = keys[index + 1]
        return (CGFloat(a.dy + (b.dy - a.dy) * eased), a.deg + (b.deg - a.deg) * eased)
    }

    private static func drawBoat(in context: inout GraphicsContext, size: CGSize, colors: BoatColors,
                                 time: TimeInterval) {
        let scale = boatScale
        let motion = float(at: time)
        var boat = context
        // Place the boat about two thirds across, its waterline on the surface, then rock it around the pivot.
        let originX = size.width * 0.66 - KeelBoat.size.width * scale / 2
        let originY = surface - KeelBoat.waterline * scale + motion.dy
        boat.translateBy(x: originX, y: originY)
        boat.scaleBy(x: scale, y: scale)
        boat.translateBy(x: KeelBoat.pivot.x, y: KeelBoat.pivot.y)
        boat.rotate(by: .degrees(motion.degrees))
        boat.translateBy(x: -KeelBoat.pivot.x, y: -KeelBoat.pivot.y)

        // Over the water.
        var above = boat
        above.clip(to: Path(CGRect(x: -20, y: -20, width: 240, height: KeelBoat.waterline + 20)))
        draw(KeelBoat.above, in: &above, colors: colors)

        // Under the water: clipped to below the line and fading out with depth (the website's mask).
        var below = boat
        below.clip(to: Path(CGRect(x: -20, y: KeelBoat.waterline, width: 240, height: 80)))
        below.clipToLayer { mask in
            mask.fill(Path(CGRect(x: -20, y: KeelBoat.waterline, width: 240, height: 62)), with: .linearGradient(
                Gradient(colors: [.white, .white.opacity(0)]),
                startPoint: CGPoint(x: 0, y: KeelBoat.waterline),
                endPoint: CGPoint(x: 0, y: KeelBoat.waterline + 62)))
        }
        draw(KeelBoat.below, in: &below, colors: colors)
    }

    private static func draw(_ parts: [BoatPart], in context: inout GraphicsContext, colors: BoatColors) {
        for part in parts {
            if let fill = part.fill {
                context.fill(part.path, with: .color(colors.color(fill).opacity(part.opacity)))
            }
            if let stroke = part.stroke, part.lineWidth > 0 {
                context.stroke(part.path, with: .color(colors.color(stroke).opacity(part.opacity)),
                               style: StrokeStyle(lineWidth: part.lineWidth, lineCap: .round, lineJoin: .round))
            }
        }
    }
}
