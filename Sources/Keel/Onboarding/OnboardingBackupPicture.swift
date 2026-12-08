// OnboardingBackupPicture.swift
// Layer: UI / Onboarding. The small picture above the title of the setup's backup step, drawn like a precise
// instrument: two folders in hairlines inside one thin frame named "On this Mac" — "~/.claude" on the left (its
// settings as four short rows) and "Backups" on the right, with a small lock in a ring on its corner — joined by a
// dotted path.
//   idle     still; the dotted path draws in once (1.4 s) when the step appears, then nothing moves.
//   running  small file outlines travel the path one after another, the name of each under the path (mono: it is a
//            path); their copies fill Backups as tidy rows; the ring around the lock fills slowly. The only loop.
//   done     the files clear, the last rows fill, the ring closes and turns green, the lock becomes a check; it rests.
//   failed   the files clear, the ring stops where it was and turns amber; it rests. No drama: the words say why.
// Reduce motion: one still per state (running: a file half way, two rows copied), changed with Keel's 150 ms fade.
//
// Decoration only: hidden from VoiceOver (the step's words say everything). Plain SwiftUI shapes in Keel's tokens, no
// images. The TimelineView runs at 30 frames a second only while something moves (the idle draw-in, running, the
// first second of done or failed) and is paused otherwise, so a resting picture costs nothing.
import SwiftUI
import KeelCore

/// What the picture shows. From the step's `OnboardingBackupState`.
enum BackupPicturePhase: Hashable {
    case idle, running, done, failed

    init(_ state: OnboardingBackupState) {
        switch state {
        case .notStarted: self = .idle
        case .running: self = .running
        case .done: self = .done
        case .failed: self = .failed
        }
    }
}

struct BackupTossPicture: View {
    private let phase: BackupPicturePhase
    private let reduceMotion: Bool
    /// The phase the picture is drawing, and when it began (the motion is measured from here).
    @State private var shown: BackupPicturePhase
    @State private var since = Date()
    /// How long the backup ran, for done / failed (they start from the running picture at that moment).
    @State private var runLength: Double = BackupLinePose.stillRun
    /// True while nothing moves: the timeline is paused.
    @State private var resting: Bool

    /// The full picture: idle, running, done and failed. BackupScreen passes the state it shows (with a backup that
    /// Settings started counting as running).
    init(state: OnboardingBackupState, reduceMotion: Bool) {
        let phase = BackupPicturePhase(state)
        self.phase = phase
        self.reduceMotion = reduceMotion
        _shown = State(initialValue: phase)
        // Already done or failed when the step is shown again, or Reduce motion: a still from the start.
        _resting = State(initialValue: reduceMotion || phase == .done || phase == .failed)
    }

    /// The current call site's interface: idle until the backup is done (no running or failed picture).
    init(isDone: Bool, reduceMotion: Bool) {
        self.init(state: isDone ? .done(folder: "", when: Date(), fileCount: 0) : .notStarted, reduceMotion: reduceMotion)
    }

    var body: some View {
        scene
            .frame(width: BackupLineScene.width, height: BackupLineScene.height)
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
            .onChange(of: phase) { next in
                let now = Date()
                if shown == .running {
                    runLength = now.timeIntervalSince(since)
                } else if next == .done || next == .failed {
                    runLength = BackupLinePose.stillRun
                }
                if reduceMotion {
                    withAnimation(Motion.fade) { shown = next }
                } else {
                    shown = next
                    since = now
                    resting = false
                }
            }
            // Pause the timeline once the phase has settled (running never settles: it loops until the result).
            .task(id: shown) {
                guard !reduceMotion, let settle = BackupLinePose.settleSeconds(shown) else { return }
                try? await Task.sleep(nanoseconds: UInt64((settle + 0.05) * 1_000_000_000))
                if Task.isCancelled { return }
                await MainActor.run { resting = true }
            }
    }

    /// Reduce motion: one still per phase, outside any timeline, so a change is a plain crossfade (the old still fades
    /// out as the new one fades in, both in the ZStack for the 150 ms). Otherwise the timeline draws the motion.
    @ViewBuilder private var scene: some View {
        if reduceMotion {
            ZStack {
                BackupLineScene(pose: .still(shown, runLength: runLength))
                    .id(shown)
                    .transition(.opacity)
            }
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: resting)) { context in
                BackupLineScene(pose: pose(at: context.date))
            }
        }
    }

    private func pose(at date: Date) -> BackupLinePose {
        // At rest: the settled end of the phase (a large `since` is past every movement).
        let elapsed = resting ? 99 : max(0, date.timeIntervalSince(since))
        return .at(shown, since: elapsed, runLength: runLength)
    }
}

// MARK: - Pose: where everything is at one moment (pure numbers; BackupLineScene draws them)

struct BackupLinePose {
    struct File: Identifiable {
        let id: Int
        let x: CGFloat
        let opacity: Double
    }

    struct Name: Identifiable {
        let id: Int
        let text: String
        let opacity: Double
        let rise: CGFloat
    }

    /// 0...1: how much of the dotted path is drawn (the idle draw-in), and how strong its dots are.
    var path: Double = 1
    var dots: Double = BackupLinePose.dotsRest
    var files: [File] = []
    var names: [Name] = []
    /// The four rows in Backups: 0 not there, 1 there.
    var rows: [Double] = [0, 0, 0, 0]
    /// The ring around the lock: how far round it is, and how green (done) or amber (failed).
    var ring: Double = 0
    var green: Double = 0
    var warn: Double = 0
    var lock: Double = 1
    var check: Double = 0

    // Timing, in seconds.
    static let intro = 1.4
    static let slot = 0.55
    static let travel = 0.75
    static let fill = 0.25
    /// Reduce motion's "running" still, and the run length assumed when done / failed follow no running picture.
    static let stillRun = 1.48
    static let dotsRest = 0.5
    static let dotsRun = 0.85

    /// The files' names under the path, in turn (Claude Code's settings as the backup saves them).
    static let fileNames = ["settings.json", "CLAUDE.md", "keybindings.json", "skills/", "commands/", "agents/",
                        "~/.claude.json", "output-styles/"]

    /// How long a phase moves before it rests; nil: it loops.
    static func settleSeconds(_ phase: BackupPicturePhase) -> Double? {
        switch phase {
        case .idle: return intro
        case .running: return nil
        case .done: return 0.95
        case .failed: return 0.3
        }
    }

    static func at(_ phase: BackupPicturePhase, since: Double, runLength: Double) -> BackupLinePose {
        switch phase {
        case .idle:
            var pose = BackupLinePose()
            pose.path = out(since / intro)
            return pose
        case .running:
            return running(since)
        case .done, .failed:
            var pose = running(runLength)
            let leave = 1 - out(since / 0.15)
            pose.files = pose.files.map { File(id: $0.id, x: $0.x, opacity: $0.opacity * leave) }
            pose.names = pose.names.map { Name(id: $0.id, text: $0.text, opacity: $0.opacity * leave, rise: $0.rise) }
            pose.dots += (dotsRest - pose.dots) * out(since / 0.4)
            if phase == .done {
                for i in 0..<4 {
                    let delay: Double = 0.05 + Double(i) * 0.06
                    let landed: Double = out((since - delay) / fill)
                    pose.rows[i] = max(pose.rows[i], landed)
                }
                pose.ring += (1 - pose.ring) * out(since / 0.5)
                pose.green = out((since - 0.2) / 0.35)
                pose.lock = 1 - out((since - 0.45) / 0.18)
                pose.check = out((since - 0.5) / 0.35)
            } else {
                pose.warn = out(since / 0.25)
            }
            return pose
        }
    }

    /// Reduce motion: one meaningful still per phase.
    static func still(_ phase: BackupPicturePhase, runLength: Double) -> BackupLinePose {
        switch phase {
        case .idle: return at(.idle, since: 99, runLength: 0)
        case .running: return running(stillRun)
        case .done, .failed: return at(phase, since: 99, runLength: runLength)
        }
    }

    /// The running loop `s` seconds after "Back up now".
    static func running(_ s: Double) -> BackupLinePose {
        var pose = BackupLinePose()
        pose.dots = dotsRest + (dotsRun - dotsRest) * out(s / 0.3)
        // Slow, honest-looking progress that never completes by itself: the result closes it.
        pose.ring = 0.92 * (1 - exp(-s / 1.4))
        let nowSlot: Double = (s / slot).rounded(.down)
        let now = max(0, Int(nowSlot))
        let oldestSlot: Double = ((s - travel) / slot).rounded(.down)
        let oldest = max(0, Int(oldestSlot))
        for k in oldest...max(0, now) {
            let local = s - Double(k) * slot
            guard local >= 0, local < travel else { continue }
            let u = glide(local / travel)
            let x = BackupLineScene.pathX0 + (BackupLineScene.pathX1 - BackupLineScene.pathX0) * CGFloat(u)
            pose.files.append(File(id: k, x: x, opacity: clamp01(local / 0.12) * clamp01((travel - local) / 0.14)))
        }
        // The name of the file now on its way: the new one rises 2 pt as it fades in, the last one fades out.
        let local = s - Double(now) * slot
        let shown = out(local / 0.22)
        pose.names.append(Name(id: now, text: fileNames[now % fileNames.count], opacity: shown, rise: CGFloat(2 * (1 - shown))))
        if now > 0 {
            pose.names.append(Name(id: now - 1, text: fileNames[(now - 1) % fileNames.count], opacity: 1 - out(local / 0.12),
                                   rise: 0))
        }
        // Row i of Backups fills as file i lands.
        for i in 0..<4 {
            let lands: Double = Double(i) * slot + travel * 0.86
            pose.rows[i] = out((s - lands) / fill)
        }
        return pose
    }

    // MARK: Curves

    static func clamp01(_ x: Double) -> Double { min(max(x, 0), 1) }

    /// Keel's one curve, cubic-bezier(0.22, 1, 0.36, 1) (Motion.swift), as a function of time 0...1.
    static func out(_ x: Double) -> Double {
        let t = clamp01(x)
        let (x1, y1, x2, y2) = (0.22, 1.0, 0.36, 1.0)
        let cx = 3 * x1, bx = 3 * (x2 - x1) - cx, ax = 1 - cx - bx
        let cy = 3 * y1, by = 3 * (y2 - y1) - cy, ay = 1 - cy - by
        var u = t
        for _ in 0..<8 {
            let err = ((ax * u + bx) * u + cx) * u - t
            let slope = (3 * ax * u + 2 * bx) * u + cx
            if abs(err) < 1e-6 || abs(slope) < 1e-6 { break }
            u -= err / slope
        }
        u = clamp01(u)
        return ((ay * u + by) * u + cy) * u
    }

    /// Travel along the path: half steady, half smoothstep, so a file neither lingers at the ends nor jerks.
    static func glide(_ x: Double) -> Double {
        let t = clamp01(x)
        return 0.5 * t + 0.5 * t * t * (3 - 2 * t)
    }
}

// MARK: - Scene: draws one pose. Points; the picture is 320 x 112, centred in the step.

struct BackupLineScene: View {
    let pose: BackupLinePose

    static let width: CGFloat = 320
    static let height: CGFloat = 112
    static let pathY: CGFloat = 58
    static let pathX0: CGFloat = 102
    static let pathX1: CGFloat = 218
    private static let dotGap: CGFloat = 6
    private static let frameRect = CGRect(x: 0.5, y: 8.5, width: 319, height: 103)
    private static let left = CGRect(x: 28, y: 30, width: 64, height: 50)
    private static let right = CGRect(x: 228, y: 30, width: 64, height: 50)
    private static let rowLengths: [CGFloat] = [30, 22, 36, 18]
    private static let ring = CGPoint(x: 291, y: 35)
    private static let ringRadius: CGFloat = 9

    /// The words in the picture (decoration only). The folder names are the usual ones, not this Mac's.
    private static let sourceName = "~/.claude"
    private static let backupsName = "Backups"

    var body: some View {
        // In Groups: before macOS 14 a ViewBuilder takes at most 10 children. A Group adds no layout of its own.
        ZStack {
            Group {
                frameAndName
                folder(Self.left)
                folder(Self.right)
                rows(in: Self.left, opacities: [1, 1, 1, 1], color: Tk.text3)
                rows(in: Self.right, opacities: pose.rows, color: Tk.text2)
            }
            Group {
                dottedPath
                filesOnTheWay
                folderNames
                lockRing
            }
        }
        .frame(width: Self.width, height: Self.height)
    }

    // MARK: Pieces

    /// "On this Mac": one hairline round everything, its name on the top edge.
    @ViewBuilder private var frameAndName: some View {
        RoundedRectangle(cornerRadius: Rad.group, style: .continuous)
            .stroke(Tk.track, lineWidth: 1)
            .frame(width: Self.frameRect.width, height: Self.frameRect.height)
            .position(x: Self.frameRect.midX, y: Self.frameRect.midY)
        Text(OnboardingBackup.boxLabel)
            .font(Typo.caption)
            .foregroundStyle(Tk.text3)
            .fixedSize()
            .padding(.horizontal, 6)
            .background(Tk.bg)
            .position(x: Self.width / 2, y: Self.frameRect.minY)
    }

    /// The files crossing the path, and the name of each under it.
    @ViewBuilder private var filesOnTheWay: some View {
        ForEach(pose.files) { file in
            FileGlyph()
                .frame(width: 10, height: 13)
                .opacity(file.opacity)
                .position(x: file.x, y: Self.pathY)
        }
        ForEach(pose.names) { name in
            Text(name.text)
                .font(Typo.monoSmall)
                .foregroundStyle(Tk.text3)
                .fixedSize()
                .opacity(name.opacity)
                .position(x: Self.width / 2, y: Self.pathY + 18 + name.rise)
        }
    }

    @ViewBuilder private var folderNames: some View {
        Text(Self.sourceName)
            .font(Typo.monoSmall)
            .foregroundStyle(Tk.text2)
            .fixedSize()
            .position(x: Self.left.midX, y: Self.left.maxY + 12)
        Text(Self.backupsName)
            .font(Typo.caption.weight(.medium))
            .foregroundStyle(Tk.text2)
            .fixedSize()
            .position(x: Self.right.midX, y: Self.right.maxY + 12)
    }

    private func folder(_ rect: CGRect) -> some View {
        ZStack {
            FolderOutline()
                .stroke(Tk.text3, style: StrokeStyle(lineWidth: 1, lineJoin: .round))
            // The pocket's top edge, a little fainter.
            Rectangle()
                .fill(Tk.text3.opacity(0.5))
                .frame(height: 1)
                .position(x: rect.width / 2, y: 12)
        }
        .frame(width: rect.width, height: rect.height)
        .position(x: rect.midX, y: rect.midY)
    }

    /// Four short rows (a dot and a bar): the settings in ~/.claude, or their copies as they land in Backups.
    private func rows(in rect: CGRect, opacities: [Double], color: Color) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(0..<4, id: \.self) { i in
                let slide: CGFloat = 3 * CGFloat(1 - opacities[i])
                let top: CGFloat = 21 + CGFloat(i) * 7 - 1.1
                HStack(spacing: 2.8) {
                    Circle().fill(color).frame(width: 2.2, height: 2.2)
                    Capsule().fill(color).frame(width: Self.rowLengths[i] + 1.5, height: 1.5)
                }
                .opacity(opacities[i])
                .offset(x: 9.9 - slide, y: top)
            }
        }
        .frame(width: rect.width, height: rect.height, alignment: .topLeading)
        .position(x: rect.midX, y: rect.midY)
    }

    private var dottedPath: some View {
        let count = Int(((Self.pathX1 - Self.pathX0) / Self.dotGap).rounded())
        return ForEach(0...count, id: \.self) { i in
            let along: Double = Double(i) / Double(count)
            let reach = BackupLinePose.clamp01((pose.path * 1.25 - along) / 0.25)
            Circle()
                .fill(Tk.text3)
                .frame(width: 1.7, height: 1.7)
                .opacity(pose.dots * reach)
                .position(x: Self.pathX0 + CGFloat(i) * Self.dotGap, y: Self.pathY)
        }
    }

    /// The lock in its ring on the corner of Backups. The ring is the progress: it closes green when the backup is
    /// done (and the lock becomes a check), or stops amber when it failed.
    private var lockRing: some View {
        let size = Self.ringRadius * 2
        let arc = Circle().trim(from: 0, to: pose.ring)
        let arcStyle = StrokeStyle(lineWidth: 1.25, lineCap: .round)
        let lockScale: CGFloat = 0.85 + 0.15 * CGFloat(pose.lock)
        return ZStack {
            Circle().fill(Tk.bg).frame(width: size + 5, height: size + 5)
            Circle().stroke(Tk.track, lineWidth: 1).frame(width: size, height: size)
            if pose.ring > 0.001 {
                ZStack {
                    arc.stroke(Tk.text2, style: arcStyle).opacity(1 - max(pose.green, pose.warn))
                    arc.stroke(Tk.goodFill, style: arcStyle).opacity(pose.green)
                    arc.stroke(Tk.warnFill, style: arcStyle).opacity(pose.warn)
                }
                .rotationEffect(.degrees(-90))
                .frame(width: size, height: size)
            }
            if pose.lock > 0.001 {
                LockGlyph()
                    .frame(width: 7, height: 8.6)
                    .offset(y: -0.2)
                    .scaleEffect(lockScale)
                    .opacity(pose.lock)
            }
            if pose.check > 0.001 {
                CheckMark()
                    .trim(from: 0, to: pose.check)
                    .stroke(Tk.goodFill, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                    .frame(width: 7.4, height: 5.4)
                    .offset(x: 0.1, y: 0.1)
            }
        }
        .position(Self.ring)
    }
}

/// A Finder folder in outline: a tab on the left, rounded corners.
private struct FolderOutline: Shape {
    func path(in rect: CGRect) -> Path {
        let r: CGFloat = 3, tab: CGFloat = 24, step: CGFloat = 5
        let x = rect.minX + 0.5, y = rect.minY + 0.5, w = rect.width - 1, h = rect.height - 1
        var p = Path()
        p.move(to: CGPoint(x: x, y: y + r))
        p.addQuadCurve(to: CGPoint(x: x + r, y: y), control: CGPoint(x: x, y: y))
        p.addLine(to: CGPoint(x: x + tab - 4, y: y))
        p.addCurve(to: CGPoint(x: x + tab + 3, y: y + step), control1: CGPoint(x: x + tab - 1, y: y),
                   control2: CGPoint(x: x + tab, y: y + step))
        p.addLine(to: CGPoint(x: x + w - r, y: y + step))
        p.addQuadCurve(to: CGPoint(x: x + w, y: y + step + r), control: CGPoint(x: x + w, y: y + step))
        p.addLine(to: CGPoint(x: x + w, y: y + h - r))
        p.addQuadCurve(to: CGPoint(x: x + w - r, y: y + h), control: CGPoint(x: x + w, y: y + h))
        p.addLine(to: CGPoint(x: x + r, y: y + h))
        p.addQuadCurve(to: CGPoint(x: x, y: y + h - r), control: CGPoint(x: x, y: y + h))
        p.closeSubpath()
        return p
    }
}

/// A file on its way: a page with a folded corner and two lines, filled with the panel so the dots stop behind it.
private struct FileGlyph: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            PageOutline().fill(Tk.bg)
            PageOutline().stroke(Tk.text, style: StrokeStyle(lineWidth: 1, lineJoin: .round))
            PageFold().stroke(Tk.text, style: StrokeStyle(lineWidth: 1, lineJoin: .round))
            VStack(alignment: .leading, spacing: 2) {
                Capsule().fill(Tk.text2).frame(width: 6, height: 1)
                Capsule().fill(Tk.text2).frame(width: 4.5, height: 1)
            }
            .padding(.top, 6)
            .padding(.leading, 2)
        }
    }
}

private struct PageOutline: Shape {
    func path(in rect: CGRect) -> Path {
        let c: CGFloat = 3.2, r: CGFloat = 1.5
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + r, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - c, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + c))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - r, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - r), control: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        p.addQuadCurve(to: CGPoint(x: rect.minX + r, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

private struct PageFold: Shape {
    func path(in rect: CGRect) -> Path {
        let c: CGFloat = 3.2
        var p = Path()
        p.move(to: CGPoint(x: rect.maxX - c, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - c, y: rect.minY + c))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + c))
        return p
    }
}

/// A small closed padlock: a shackle and a body.
private struct LockGlyph: View {
    var body: some View {
        VStack(spacing: -1.4) {
            Circle()
                .trim(from: 0.5, to: 1)
                .stroke(Tk.text2, lineWidth: 1.2)
                .frame(width: 4.2, height: 4.2)
                .offset(y: 1.2)
            RoundedRectangle(cornerRadius: 1.2, style: .continuous)
                .fill(Tk.text2)
                .frame(width: 6.8, height: 5.2)
        }
    }
}

/// A tick: down to the bottom left third, up to the top right.
private struct CheckMark: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.35, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return p
    }
}
