// Motion.swift
// Layer: UI / DesignSystem. Keel's motion: the timing tokens and the few reusable pieces built on them (the
// press feedback, the fold animation, the standard transitions). In web terms these are the `--ease-out` and
// `--duration-*` CSS variables plus a handful of utility classes.
//
// The rules (docs/DECISIONS.md has the why):
//  - Motion only says something: where a thing came from or went, that a press landed, or that a state changed.
//    Nothing decorative, nothing that loops, nothing that runs on every refresh.
//  - Only position (a few points), scale and opacity move. Folds may grow in height through SwiftUI's own
//    transitions. No bounce, no overshoot: one curve, cubic-bezier(0.22, 1, 0.36, 1) (fast start, soft landing).
//  - Opening or arriving takes 250 ms (`Motion.open`), closing or leaving 150 ms (`Motion.close`), a press 100 ms.
//  - Reduce Motion (System Settings > Accessibility > Display): nothing moves or scales; a change is a 150 ms
//    crossfade (`Motion.fade`) or instant. A fold opens and closes at once (no height animation, so nothing slides);
//    only its content fades in. Views read `@Environment(\.accessibilityReduceMotion)`; code outside a view (a
//    button action) reads `Motion.reduceMotion`.
//
// How to use it:
//   Button press        nothing to do: KeelButtonStyle already scales to 96 % while pressed (`.pressFeedback`).
//   A fold              DisclosureRow animates its own action; elsewhere wrap the toggle in
//                       `Motion.animate(opening: !isOpen) { ... }` and use `DisclosureChevron`.
//   Content that appears  `.keelTransition(.reveal)` (folds), `.listItem` (rows that come and go), `.rise`
//                       (toasts), `.fade` (the confirm card and its scrim). The change itself must happen inside an animation:
//                       `Motion.animate`, or `.animation(Motion.opening(reduceMotion:), value: ids)` on a parent.
//   A bar that changes  `.animation(reduceMotion ? nil : Motion.open, value: fraction)` on the fill only.
import SwiftUI
import AppKit

enum Motion {
    /// Something opening or arriving: 250 ms, fast start, soft landing, no overshoot.
    static let open = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.25)
    /// Something closing or leaving: 150 ms on the same curve.
    static let close = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.15)
    /// A button press (and its release): 100 ms.
    static let press = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.10)
    /// The Reduce Motion stand-in for any movement, and the tab switch: a 150 ms crossfade.
    static let fade = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.15)

    /// How far revealed content (fold content, a new row) travels into place.
    static let revealDistance: CGFloat = 4
    /// How far a toast or a floating card rises into place.
    static let riseDistance: CGFloat = 6
    /// A pressed button's scale. Never below 0.95: more reads as a wobble.
    static let pressScale: CGFloat = 0.96
    /// A row that leaves shrinks this little while it fades.
    static let leaveScale: CGFloat = 0.98

    /// The system Reduce Motion setting, for code outside a view (button actions). Views read
    /// `@Environment(\.accessibilityReduceMotion)` instead, so they redraw when it changes.
    static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// The animation for something opening or arriving: `open`, or the crossfade with Reduce Motion.
    static func opening(reduceMotion: Bool) -> Animation { reduceMotion ? Motion.fade : Motion.open }

    /// The animation for something closing or leaving: `close`, or the crossfade with Reduce Motion.
    static func closing(reduceMotion: Bool) -> Animation { reduceMotion ? Motion.fade : Motion.close }

    /// Runs `change` inside the opening or the closing animation. For a button action that opens or closes a fold:
    /// everything the change inserts or removes animates with it. With Reduce Motion the change happens without an
    /// animation, so the rows below the fold do not slide (a crossfade would still animate the height); content with
    /// a `.keelTransition` fades in by itself, and closing is instant.
    static func animate(opening isOpening: Bool, _ change: () -> Void) {
        if reduceMotion {
            change()
        } else {
            withAnimation(isOpening ? Motion.open : Motion.close, change)
        }
    }
}

// MARK: - Transitions

/// The ways content arrives and leaves. Apply with `.keelTransition(_:)`; with Reduce Motion each one is a
/// plain fade (in: 150 ms by itself, even when the change was not animated, as when a fold opens; out: with the
/// change's animation, or at once when there is none).
enum KeelTransition {
    /// Fold content: fades in while it drops 4 pt into place; fades out quickly.
    case reveal
    /// A row that comes or goes while you look (a session, a question, a removed worktree): arrives like `reveal`,
    /// leaves with a quick fade and a shrink to 98 %.
    case listItem
    /// A toast or a floating card: fades in while it rises 6 pt; fades out quickly.
    case rise
    /// Something that only fades: in with the change's animation, out quickly (the confirm card and its scrim; the
    /// card itself rises on its own, see ConfirmCard).
    case fade

    fileprivate var transition: AnyTransition {
        switch self {
        case .reveal:
            return AnyTransition.asymmetric(
                insertion: AnyTransition.opacity.combined(with: AnyTransition.offset(y: -Motion.revealDistance)),
                removal: AnyTransition.opacity.animation(Motion.close))
        case .listItem:
            return AnyTransition.asymmetric(
                insertion: AnyTransition.opacity.combined(with: AnyTransition.offset(y: -Motion.revealDistance)),
                removal: AnyTransition.opacity.combined(with: AnyTransition.scale(scale: Motion.leaveScale))
                    .animation(Motion.close))
        case .rise:
            return AnyTransition.asymmetric(
                insertion: AnyTransition.opacity.combined(with: AnyTransition.offset(y: Motion.riseDistance)),
                removal: AnyTransition.opacity.animation(Motion.close))
        case .fade:
            return AnyTransition.asymmetric(
                insertion: AnyTransition.opacity,
                removal: AnyTransition.opacity.animation(Motion.close))
        }
    }
}

/// Picks the transition, or a plain fade when Reduce Motion is on. The modified view must be the one that is
/// inserted or removed (the content of an `if`, or a `ForEach` row), not something inside it.
private struct KeelTransitionModifier: ViewModifier {
    let kind: KeelTransition
    // Not private: a private property would make the memberwise init private.
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    func body(content: Content) -> some View {
        content.transition(reduceMotion ? Self.reducedMotion : kind.transition)
    }

    /// Fades in by itself (a fold opened with Reduce Motion has no animation of its own); fades out only with the
    /// change's animation, so a fold that closes at once does not leave its content fading over the rows below.
    private static var reducedMotion: AnyTransition {
        AnyTransition.asymmetric(insertion: AnyTransition.opacity.animation(Motion.fade),
                                 removal: AnyTransition.opacity)
    }
}

/// Scales a pressed control to 96 % over 100 ms. With Reduce Motion it does nothing (the pressed colour is enough).
struct PressFeedback: ViewModifier {
    let isPressed: Bool
    // Not private: a private property would make the memberwise init private.
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(isPressed && !reduceMotion ? Motion.pressScale : 1)
            .animation(reduceMotion ? nil : Motion.press, value: isPressed)
    }
}

extension View {
    /// How this view arrives and leaves when an animated change inserts or removes it (see `KeelTransition`).
    func keelTransition(_ kind: KeelTransition) -> some View {
        modifier(KeelTransitionModifier(kind: kind))
    }

    /// The press feedback of a button style: 96 % while pressed (see `PressFeedback`).
    func pressFeedback(_ isPressed: Bool) -> some View {
        modifier(PressFeedback(isPressed: isPressed))
    }
}
