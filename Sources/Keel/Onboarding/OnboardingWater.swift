// OnboardingWater.swift
// Layer: UI / Onboarding. The calm water from the website along the bottom of the setup's first and last
// screens: a soft blue glow that fades with depth, four thin still wave lines, and the little boat on the
// surface with its hull and keel faintly visible under the water.
// The picture is still. The only movement is the boat settling ONCE when the first screen appears (a damped
// rock that comes to rest after `OnboardingModel.boatSettleSeconds`; no loop). `OnboardingWaterStrip` runs a
// TimelineView only for those few seconds and then stops; with Reduce motion (or on the last screen) it is
// a still picture from the start. It is the only motion in Keel that runs for more than a fraction of a second
// (docs/DECISIONS.md); everything else follows DesignSystem/Motion.swift.
import SwiftUI
import KeelCore

/// The strip as the screens use it: the boat settles once if `settles`, else the picture is still.
struct OnboardingWaterStrip: View {
    let settles: Bool
    /// When the strip appeared; the boat's settling is measured from here.
    @State private var start = Date()
    /// True once the boat is at rest: the timeline is paused and nothing redraws.
    @State private var atRest: Bool

    // Explicit init: a private @State would make the memberwise init private.
    init(settles: Bool, reduceMotion: Bool) {
        self.settles = settles
        _atRest = State(initialValue: !settles || reduceMotion)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: atRest)) { context in
            OnboardingWater(elapsed: atRest ? OnboardingModel.boatSettleSeconds
                                            : context.date.timeIntervalSince(start))
        }
        .frame(height: OnboardingWater.height)
        .task {
            guard !atRest else { return }
            try? await Task.sleep(nanoseconds: UInt64((OnboardingModel.boatSettleSeconds + 0.2) * 1_000_000_000))
            if Task.isCancelled { return }
            await MainActor.run { atRest = true }
        }
    }
}

struct OnboardingWater: View {
    /// Seconds since the strip appeared. From `OnboardingModel.boatSettleSeconds` on the boat is at rest.
    let elapsed: TimeInterval
    @Environment(\.colorScheme) private var scheme

    /// Height of the whole strip, and where the surface sits in it.
    static let height: CGFloat = 92
    private static let surface: CGFloat = 54
    /// The boat is drawn at half the website's size (100 × 86 pt).
    private static let boatScale: CGFloat = 0.5

    /// The website's four lines: wavelength, height, offset from the surface, width, opacity, and where in its
    /// wavelength each starts (a still picture, so the four do not all start at the same phase).
    private struct Wave {
        let length: CGFloat
        let amplitude: CGFloat
        let offset: CGFloat
        let width: CGFloat
        let opacity: Double
        let shift: CGFloat
    }

    private static let waves: [Wave] = [
        Wave(length: 60, amplitude: 3, offset: 0, width: 1.3, opacity: 0.85, shift: 14),
        Wave(length: 40, amplitude: 2, offset: 1, width: 1, opacity: 0.55, shift: 31),
        Wave(length: 88, amplitude: 3.6, offset: -0.5, width: 0.9, opacity: 0.4, shift: 52),
        Wave(length: 32, amplitude: 1.4, offset: 2, width: 0.8, opacity: 0.35, shift: 7),
    ]

    var body: some View {
        let colors = BoatColors.forScheme(scheme)
        let t = elapsed
        Canvas { context, size in
            OnboardingWater.drawWater(in: &context, size: size, colors: colors)
            OnboardingWater.drawWaves(in: &context, size: size, colors: colors)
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

    private static func drawWaves(in context: inout GraphicsContext, size: CGSize, colors: BoatColors) {
        for wave in waves {
            let shift = wave.shift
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

    /// The boat's settling: a damped rock from 2.6 pt low and a 1.2° tilt to rest over
    /// `OnboardingModel.boatSettleSeconds` (a pure function in KeelCore, tested). At rest it is (0, 0).
    private static func float(at time: TimeInterval) -> (dy: CGFloat, degrees: Double) {
        let move = OnboardingModel.boatSettle(at: time)
        return (CGFloat(move.dy), move.degrees)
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
