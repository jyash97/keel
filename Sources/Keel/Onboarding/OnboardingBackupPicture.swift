// OnboardingBackupPicture.swift
// Layer: UI / Onboarding. The small picture above the title of the setup's backup step: two round characters of
// Keel's own (a warm sand one and a sea-teal one, two dot eyes each; nothing like any product's mascot or logo) take
// turns tossing paper sheets in an arc into an open box marked with a lock and "On this Mac". When the backup is
// done the lid closes, a check appears and the two give a small hop.
//
// Decoration only: hidden from VoiceOver (the step's words say everything). Plain SwiftUI shapes in Keel's colours,
// no images. The toss loops every `loopSeconds` while the step is on screen and waits for the backup (a TimelineView
// at 30 frames a second, which stops with the view: nothing keeps running once the step is gone); once the box has
// closed the timeline is paused and the picture is still. With Reduce motion it is a still picture from the start:
// the loop's first frame (a sheet in the air), or the closed box with its check once the backup is done.
import SwiftUI
import KeelCore

struct BackupTossPicture: View {
    let isDone: Bool
    /// When the picture appeared; the loop is measured from here.
    @State private var start = Date()
    /// When the backup was seen done (the lid closes from here); nil before.
    @State private var doneAt: Date?
    /// True while nothing moves: Reduce motion, or the box has closed. The timeline is paused then.
    @State private var still: Bool
    private let reduceMotion: Bool

    // Explicit init: a private @State would make the memberwise init private.
    init(isDone: Bool, reduceMotion: Bool) {
        self.isDone = isDone
        self.reduceMotion = reduceMotion
        // Already done when the step is shown again: the closed box, still.
        _still = State(initialValue: reduceMotion || isDone)
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: still)) { context in
            BackupTossScene(pose: pose(at: context.date))
        }
        .frame(width: BackupTossScene.width, height: BackupTossScene.height)
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
        // The backup came back done while the step is on screen: the lid closes, then the picture stops.
        .task(id: isDone) {
            guard isDone, !still else { return }
            await MainActor.run { doneAt = Date() }
            try? await Task.sleep(nanoseconds: UInt64(BackupTossPose.doneSeconds * 1_000_000_000))
            if Task.isCancelled { return }
            await MainActor.run { still = true }
        }
    }

    private func pose(at date: Date) -> BackupTossPose {
        if isDone {
            // Still (Reduce motion, or the lid has closed): the end of the closing.
            if still { return .done(since: BackupTossPose.doneSeconds) }
            return .done(since: date.timeIntervalSince(doneAt ?? date))
        }
        if still { return .loop(at: 0) }
        return .loop(at: date.timeIntervalSince(start))
    }
}

/// Where everything in the picture is at one moment. Pure numbers; `BackupTossScene` draws them.
struct BackupTossPose {
    /// One sheet in the air: its centre, how far it has turned, how visible it is.
    struct Sheet: Identifiable {
        let id: Int
        let center: CGPoint
        let degrees: Double
        let opacity: Double
    }

    /// One toss each, one after the other.
    static let loopSeconds: Double = 3
    /// The loop starts here, so its first frame (the still picture with Reduce motion) has a sheet in the air.
    static let firstFrame: Double = 0.75
    /// From the backup done to the picture still: the lid closes, the check appears, the hop ends.
    static let doneSeconds: Double = 1.2

    /// How squashed each character is (+ squashed, - stretched), and how high it hops (points).
    var sandSquash: CGFloat = 0
    var tealSquash: CGFloat = 0
    var hop: CGFloat = 0
    var sheets: [Sheet] = []
    /// How squashed the box is when a sheet lands or the lid shuts.
    var boxSquash: CGFloat = 0
    /// The lid's height as a share of its open height: 1 open (standing up behind the box), below 0 shut (lying on top,
    /// seen from the front).
    var lid: CGFloat = 1
    /// 0 no check, 1 the check fully shown.
    var check: Double = 0

    /// Smooth start and end (smoothstep), clamped to 0...1.
    static func ease(_ x: Double) -> Double {
        let t = min(max(x, 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// The toss loop `elapsed` seconds after the picture appeared: the sand character throws, then the teal one.
    static func loop(at elapsed: Double) -> BackupTossPose {
        let t = (max(elapsed, 0) + firstFrame).truncatingRemainder(dividingBy: loopSeconds)
        var pose = BackupTossPose()
        let half = loopSeconds / 2
        for thrower in 0..<2 {
            let local = t - Double(thrower) * half
            guard local >= 0, local < half else { continue }
            // Wind up (squash), then a small stretch as the sheet leaves.
            var squash: Double = 0
            if local < 0.3 {
                squash = 0.12 * sin(Double.pi * local / 0.3)
            } else if local < 0.45 {
                squash = -0.06 * sin(Double.pi * (local - 0.3) / 0.15)
            }
            if thrower == 0 { pose.sandSquash = CGFloat(squash) } else { pose.tealSquash = CGFloat(squash) }
            // The flight: an arc from the thrower's head down into the box.
            if local >= 0.25 && local < 1.05 {
                let u = ease((local - 0.25) / 0.8)
                let from = thrower == 0 ? BackupTossScene.sandHand : BackupTossScene.tealHand
                let to = BackupTossScene.boxMouth
                let x = from.x + (to.x - from.x) * CGFloat(u)
                let y = from.y + (to.y - from.y) * CGFloat(u) - CGFloat(4 * BackupTossScene.arcHeight * u * (1 - u))
                let turn = (thrower == 0 ? 1.0 : -1.0) * 280 * u
                // Fades in its last moment, as it drops behind the front of the box.
                let opacity = u > 0.9 ? max(0, (1 - u) / 0.1) : 1
                pose.sheets.append(Sheet(id: thrower, center: CGPoint(x: x, y: y), degrees: turn, opacity: opacity))
            }
            // The box gives a little as the sheet lands.
            if local >= 1.05 && local < 1.35 {
                pose.boxSquash = CGFloat(0.07 * sin(Double.pi * (local - 1.05) / 0.3))
            }
        }
        return pose
    }

    /// The end: `since` seconds after the backup was done. The lid swings shut, the check appears, both hop once.
    static func done(since: Double) -> BackupTossPose {
        var pose = BackupTossPose()
        pose.lid = CGFloat(1 + (BackupTossScene.lidShut - 1) * ease(since / 0.45))
        if since >= 0.45 && since < 0.7 {
            pose.boxSquash = CGFloat(0.05 * sin(Double.pi * (since - 0.45) / 0.25))
        }
        pose.check = ease((since - 0.35) / 0.3)
        if since >= 0.5 && since < 0.9 {
            pose.hop = CGFloat(7 * sin(Double.pi * (since - 0.5) / 0.4))
        }
        return pose
    }
}

/// Draws one pose. Sizes in points; the picture is 240 × 92 and centred in the step.
struct BackupTossScene: View {
    let pose: BackupTossPose
    @Environment(\.colorScheme) private var scheme

    static let width: CGFloat = 240
    static let height: CGFloat = 92
    /// The ground the characters and the box stand on.
    private static let ground: CGFloat = 82
    private static let sandX: CGFloat = 32
    private static let tealX: CGFloat = 208
    private static let bodySize = CGSize(width: 30, height: 27)
    /// Where a sheet leaves each character and where it ends, inside the box behind its front.
    static let sandHand = CGPoint(x: 40, y: 54)
    static let tealHand = CGPoint(x: 200, y: 54)
    static let boxMouth = CGPoint(x: 120, y: 60)
    /// How far above the straight line the arc rises.
    static let arcHeight: Double = 46
    /// The lid's height share when shut (negative: it has swung over the hinge onto the box, towards the viewer).
    static let lidShut: Double = -0.36
    private static let boxWidth: CGFloat = 84
    private static let boxHeight: CGFloat = 30
    private static let lidHeight: CGFloat = 22
    /// The box squashes and the lid turns around the middle of the box's bottom edge and the back rim.
    private static var boxAnchor: UnitPoint { UnitPoint(x: 0.5, y: ground / height) }
    private static let rimY: CGFloat = 50

    var body: some View {
        ZStack {
            groundShadow(x: Self.sandX)
            groundShadow(x: Self.tealX)
            // Behind the sheets: the lid standing open, and the inside of the box.
            ZStack {
                if pose.lid >= 0 { lid }
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(Tk.raise3)
                    .frame(width: Self.boxWidth - 4, height: 8)
                    .position(x: Self.width / 2, y: Self.rimY + 2)
            }
            .frame(width: Self.width, height: Self.height)
            .scaleEffect(x: 1 + pose.boxSquash * 0.5, y: 1 - pose.boxSquash, anchor: Self.boxAnchor)
            ForEach(pose.sheets) { sheet in
                PaperSheet()
                    .frame(width: 14, height: 18)
                    .rotationEffect(.degrees(sheet.degrees))
                    .opacity(sheet.opacity)
                    .position(sheet.center)
            }
            // In front of the sheets: the front of the box with its label, and the lid once it is shut.
            ZStack {
                front
                if pose.lid < 0 { lid }
            }
            .frame(width: Self.width, height: Self.height)
            .scaleEffect(x: 1 + pose.boxSquash * 0.5, y: 1 - pose.boxSquash, anchor: Self.boxAnchor)
            character(color: sand, x: Self.sandX, squash: pose.sandSquash, looksRight: true)
            character(color: Tk.category[3], x: Self.tealX, squash: pose.tealSquash, looksRight: false)
            if pose.check > 0 { check }
        }
        .frame(width: Self.width, height: Self.height)
    }

    // MARK: - Pieces

    /// The warm sand of the boat's sail (deeper on the light panel, so it reads on it).
    private var sand: Color {
        scheme == .dark ? Color(red: 216 / 255, green: 179 / 255, blue: 162 / 255)
                        : Color(red: 226 / 255, green: 180 / 255, blue: 138 / 255)
    }

    /// The dot eyes: the boat's dark ink in both themes, so they read on the sand and the teal alike.
    private var ink: Color { BoatColors.forScheme(scheme).ink }

    private func groundShadow(x: CGFloat) -> some View {
        Ellipse()
            .fill(Tk.line)
            .frame(width: 26, height: 4)
            .position(x: x, y: Self.ground + 1)
    }

    /// A round, soft body with two dot eyes looking towards the box. It squashes from its feet.
    private func character(color: Color, x: CGFloat, squash: CGFloat, looksRight: Bool) -> some View {
        let look: CGFloat = looksRight ? 2 : -2
        return ZStack {
            Ellipse()
                .fill(color)
            HStack(spacing: 7) {
                Circle().fill(ink).frame(width: 3.4, height: 3.4)
                Circle().fill(ink).frame(width: 3.4, height: 3.4)
            }
            .offset(x: look, y: -2)
        }
        .frame(width: Self.bodySize.width, height: Self.bodySize.height)
        .scaleEffect(x: 1 + squash * 0.6, y: 1 - squash, anchor: .bottom)
        .position(x: x, y: Self.ground - Self.bodySize.height / 2 - pose.hop)
    }

    /// The front of the box: a small lock and "On this Mac".
    private var front: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Tk.raise2)
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Tk.text3.opacity(0.45), lineWidth: 1)
            HStack(spacing: 4) {
                LockGlyph()
                    .frame(width: 8, height: 10)
                Text(OnboardingBackup.boxLabel)
                    .font(Typo.caption)
                    .foregroundStyle(Tk.text2)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .frame(width: Self.boxWidth, height: Self.boxHeight)
        .position(x: Self.width / 2, y: Self.ground - Self.boxHeight / 2)
    }

    /// The lid, hinged on the back rim: standing up behind the box while open, lying on it once shut (its height
    /// passes through zero as it swings over, which reads as a turn seen from the front).
    private var lid: some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(Tk.raise3)
            .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous).strokeBorder(Tk.text3.opacity(0.45),
                                                                                        lineWidth: 1))
            .frame(width: Self.boxWidth + 2, height: Self.lidHeight)
            .scaleEffect(x: 1, y: pose.lid, anchor: .bottom)
            .position(x: Self.width / 2, y: Self.rimY - Self.lidHeight / 2)
    }

    /// The check above the shut box.
    private var check: some View {
        ZStack {
            Circle().fill(Tk.goodFill)
            CheckMark()
                .stroke(Tk.bg, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .frame(width: 8, height: 6)
        }
        .frame(width: 18, height: 18)
        .scaleEffect(0.6 + 0.4 * pose.check)
        .opacity(pose.check)
        .position(x: Self.width / 2, y: 24)
    }
}

/// A sheet of paper: a rounded page with three lines of writing.
private struct PaperSheet: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .fill(Tk.raise)
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .strokeBorder(Tk.text3, lineWidth: 1)
            VStack(alignment: .leading, spacing: 2.5) {
                Capsule().fill(Tk.text3).frame(width: 8, height: 1.2)
                Capsule().fill(Tk.text3).frame(width: 7, height: 1.2)
                Capsule().fill(Tk.text3).frame(width: 5, height: 1.2)
            }
            .padding(.top, 4)
            .padding(.leading, 3)
        }
    }
}

/// A small padlock: a body and its shackle.
private struct LockGlyph: View {
    var body: some View {
        VStack(spacing: -1) {
            Circle()
                .trim(from: 0.5, to: 1)
                .stroke(Tk.text2, lineWidth: 1.3)
                .frame(width: 5, height: 5)
                .offset(y: 1.5)
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(Tk.text2)
                .frame(width: 8, height: 6)
        }
    }
}

/// A tick: down to the bottom left third, up to the top right.
private struct CheckMark: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.36, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return path
    }
}
