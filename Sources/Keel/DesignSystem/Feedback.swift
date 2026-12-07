// Feedback.swift
// Layer: UI / DesignSystem. Messages and questions that appear on top of, or instead of, content:
// empty states, the confirm card shown before anything destructive, the "didn't stop" card and the
// toast. Think of them as the Modal, Alert and Snackbar components of a React library.
//
// Only these floating surfaces cast a shadow (the card and the toast); rows and groups are flat.
// Motion (Motion.swift): the toast rises 6 pt as it fades in and fades out (PanelView gives it
// `.keelTransition(.rise)`); the confirm card fades in with its scrim while the card itself rises 6 pt, and fades
// out. With Reduce Motion both only fade.
import SwiftUI

// MARK: - Empty states

/// An icon, a title and one calm sentence, left-aligned inside a row group ("All clear").
/// The icon takes a tone (a green check for "all good"); the title is always a word, so the colour
/// never carries the meaning alone.
struct EmptyNote: View {
    let icon: String
    let title: String
    var subtitle: String?
    var tone: Tone = .neutral

    /// Where the title starts inside the row group (row padding, the 16 pt icon column, the gap): a button placed
    /// under the note uses it so it lines up with the words.
    static let textInset: CGFloat = Sp.rowH + 16 + Sp.leadGap

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Sp.leadGap) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(tone == .neutral ? Tk.text3 : Tk.fill(tone))
                .frame(width: 16, height: 16)
                // On the title's capital letters, so it stays on the first line when the title wraps.
                .centeredOnCapHeight(Typo.bodySize)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Sp.lineGap) {
                Text(title)
                    .font(Typo.name)
                    .foregroundStyle(Tk.text)
                if let subtitle = subtitle {
                    Text(subtitle).noteStyle(Tk.text2)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Sp.rowH)
    }
}

// MARK: - Cards and toast

/// The card that stays on screen after a stop when some processes ignored SIGTERM.
struct SurvivorCardView: View {
    let title: String
    let lines: [String]
    let buttonLabel: String
    var dismissLabel = "Dismiss"
    let onForceQuit: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(Typo.name)
                .foregroundStyle(Tk.text)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(lines.prefix(4).enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text2)
                        .lineLimit(1)
                }
                if lines.count > 4 {
                    Text("and \(lines.count - 4) more")
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text3)
                }
            }
            HStack(spacing: 8) {
                Button(buttonLabel, action: onForceQuit)
                    .buttonStyle(KeelButtonStyle(kind: .destructive))
                Button(dismissLabel, action: onDismiss)
                    .buttonStyle(KeelButtonStyle(kind: .ghost))
            }
        }
        .padding(Sp.rowH)
        .frame(maxWidth: 340, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Rad.group, style: .continuous).fill(Tk.raise))
        .overlay(RoundedRectangle(cornerRadius: Rad.group, style: .continuous).stroke(Tk.critFill.opacity(0.5), lineWidth: 1))
        .shadow(color: Tk.shadow, radius: 16, x: 0, y: 8)   // floating surface
    }
}

/// The confirm step shown before anything destructive. Dims the panel behind it.
/// It lists exactly what will happen, and the confirm button names the action and the amount
/// ("Remove 6 · 14.2 GB"). Destructive confirms are red; the rest invert the neutrals. A permanent one (deleting for
/// good: `isPermanent`) also has a red title after a small warning sign (critText on the card: 6.2:1 light, 5.8:1 dark).
struct ConfirmCard: View {
    let title: String
    let message: String
    let details: [String]
    let confirmLabel: String
    var isDestructive = false
    /// Cannot be undone: the title is red too. The button is red through `isDestructive`.
    var isPermanent = false
    /// A second way to say yes, drawn as a secondary button between Cancel and the confirm button. nil: none.
    var alternateLabel: String? = nil
    /// Return presses Cancel. For a destructive card whose mistake is costly (it ends running sessions): a destructive
    /// card never lets Return confirm, and with this Return also closes it without doing anything. Ignored on a card
    /// that is not destructive, where Return confirms as usual.
    var cancelIsDefault = false
    /// The word on the button that says no ("Cancel"; "Not now" on the Move Keel to Applications card).
    var cancelLabel = "Cancel"
    /// False while the work runs (the card stays, the button says so and does nothing).
    var confirmEnabled = true
    let onCancel: () -> Void
    let onConfirm: () -> Void
    var onAlternate: () -> Void = {}

    /// A request whose details start with this marker shows them behind a closed "Details" disclosure
    /// instead of open under the message: one plain sentence first, every line still one click away.
    /// Build such a list with `ConfirmCard.folded(lines)`. (A flag on `ConfirmRequest` would be the
    /// plainer way; the marker keeps the change inside the design system until that struct can grow one.)
    static let foldMarker = "\u{E000}keel-folded-details"

    /// `lines` behind a closed "Details" disclosure on the confirm card (empty stays empty).
    static func folded(_ lines: [String]) -> [String] {
        lines.isEmpty ? [] : [foldMarker] + lines
    }

    /// VoiceOver lands on the title when the card opens (see `body`).
    @AccessibilityFocusState private var titleFocused: Bool
    /// The button keyboard focus moves to when the card opens (ux-6 #2): the safest one. Cancel on a destructive card,
    /// the confirm button otherwise (Return confirms there anyway). Only seen with keyboard navigation on.
    @FocusState private var focusedButton: CardButton?
    private enum CardButton: Hashable { case cancel, confirm }
    /// False for the first frame: the card starts 6 pt low and rises into place while the whole card fades in.
    @State private var settled = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Explicit init: the private focus state would make the memberwise init private.
    init(title: String, message: String, details: [String], confirmLabel: String, isDestructive: Bool = false,
         isPermanent: Bool = false, alternateLabel: String? = nil, cancelIsDefault: Bool = false,
         cancelLabel: String = "Cancel", confirmEnabled: Bool = true,
         onCancel: @escaping () -> Void, onConfirm: @escaping () -> Void, onAlternate: @escaping () -> Void = {}) {
        self.title = title
        self.message = message
        self.details = details
        self.confirmLabel = confirmLabel
        self.isDestructive = isDestructive
        self.isPermanent = isPermanent
        self.alternateLabel = alternateLabel
        self.cancelIsDefault = cancelIsDefault
        self.cancelLabel = cancelLabel
        self.confirmEnabled = confirmEnabled
        self.onCancel = onCancel
        self.onConfirm = onConfirm
        self.onAlternate = onAlternate
    }

    private var folds: Bool { details.first == ConfirmCard.foldMarker }
    private var lines: [String] { folds ? Array(details.dropFirst()) : details }

    var body: some View {
        ZStack {
            Tk.scrim
                .onTapGesture { onCancel() }
                .accessibilityHidden(true)
            card
                // Only the card rises; the scrim behind it just fades (PanelView's transition).
                .offset(y: settled || reduceMotion ? 0 : Motion.riseDistance)
                // Tab moves between the card's own buttons first.
                .focusSection()
                .accessibilityElement(children: .contain)
                .accessibilityAddTraits(.isModal)
        }
        .onAppear {
            // Moves the VoiceOver cursor to the card's title once it is on screen (no-op when VoiceOver is off).
            titleFocused = true
            // And keyboard focus to the safest button, off the control behind the scrim.
            focusedButton = isDestructive ? .cancel : .confirm
            if reduceMotion {
                settled = true
            } else {
                withAnimation(Motion.open) { settled = true }
            }
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: Sp.rowH) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: Sp.dotGap) {
                    // Decoration only: the title itself says "permanently".
                    if isPermanent {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .accessibilityHidden(true)
                    }
                    Text(title)
                        .font(Typo.title)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($titleFocused)
                }
                .foregroundStyle(isPermanent ? Tk.critText : Tk.text)
                Text(message)
                    .font(Typo.body)
                    .foregroundStyle(Tk.text2)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !lines.isEmpty {
                if folds {
                    DetailsDisclosure { detailList }
                } else {
                    detailList
                }
            }
            if let alternate = alternateLabel {
                // Three buttons may not fit on one line of the 332 pt card: then the second way to say yes sits
                // on its own line above Cancel and the confirm button.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        Spacer()
                        cancelButton
                        alternateButton(alternate)
                        confirmButton
                    }
                    VStack(alignment: .trailing, spacing: 8) {
                        alternateButton(alternate)
                        HStack(spacing: 8) {
                            Spacer()
                            cancelButton
                            confirmButton
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
            } else {
                HStack(spacing: 8) {
                    Spacer()
                    cancelButton
                    confirmButton
                }
            }
        }
        .padding(Sp.pad)
        .frame(width: 332)
        .floatingSheet()
    }

    /// Esc cancels. Return confirms only when the action is not destructive: a destructive card has no default,
    /// unless `cancelIsDefault` gives Return to Cancel.
    @ViewBuilder
    private var cancelButton: some View {
        let button = Button(cancelLabel, action: onCancel)
            .buttonStyle(KeelButtonStyle(kind: .secondary, large: true))
            .keyboardShortcut(.cancelAction)
            .focused($focusedButton, equals: .cancel)
        if isDestructive && cancelIsDefault {
            // Return as well as Esc. A view takes one shortcut, so Return goes on a hidden twin of the button.
            button.background(
                Button("", action: onCancel)
                    .keyboardShortcut(.defaultAction)
                    .opacity(0)
                    .accessibilityHidden(true)
            )
        } else {
            button
        }
    }

    private func alternateButton(_ label: String) -> some View {
        Button(label, action: onAlternate)
            .buttonStyle(KeelButtonStyle(kind: .secondary, large: true))
    }

    /// Return confirms a card that is not destructive. A destructive one confirms with Command-Delete (the Finder's
    /// "this deletes" keys), never with Return, so a keyboard user does not have to Tab through the panel to reach it.
    @ViewBuilder
    private var confirmButton: some View {
        let button = Button(confirmLabel, action: onConfirm)
            .buttonStyle(KeelButtonStyle(kind: isDestructive ? .destructive : .primary, large: true))
            .disabled(!confirmEnabled)
            .focused($focusedButton, equals: .confirm)
        if isDestructive {
            button
                .keyboardShortcut(.delete, modifiers: .command)
                .help("\u{2318}\u{232B}")
        } else {
            button.keyboardShortcut(.defaultAction)
        }
    }

    private var detailList: some View {
        Group {
            if lines.count <= 4 {
                detailLines
            } else {
                // Long lists scroll inside a fixed-height box.
                ScrollView { detailLines }
                    .frame(height: 120)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Rad.button, style: .continuous).fill(Tk.bg))
        // Scrolled lines stay inside the rounded box.
        .clipShape(RoundedRectangle(cornerRadius: Rad.button, style: .continuous))
    }

    private var detailLines: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("•").foregroundStyle(Tk.text3)
                    Text(line)
                        .foregroundStyle(Tk.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(Typo.meta)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A short message at the bottom of the panel. A plain toast ignores the pointer (clicks go through to what is
/// under it). An error toast (`isError`, with an `onDismiss`) starts with a small red mark, shows a small x and a
/// click anywhere on it hides it.
struct Toast: View {
    let text: String
    var isError = false
    var onDismiss: (() -> Void)?

    var body: some View {
        if isError, let onDismiss = onDismiss {
            Button(action: onDismiss) {
                // Both marks sit on the first line's capital letters, so a two-line message keeps them on line one.
                HStack(alignment: .firstTextBaseline, spacing: Sp.buttonGap) {
                    // The red mark tells an error from a plain message at a glance; the words still say what failed.
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Tk.critFill)
                        .frame(width: 14, height: 14)
                        .centeredOnCapHeight(Typo.labelSize)
                        .accessibilityHidden(true)
                    label
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Tk.text2)
                        .frame(width: 12, height: 12)
                        .centeredOnCapHeight(Typo.labelSize)
                }
                .modifier(ToastSurface())
                // Hit area rule: the whole toast.
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Dismiss")
            .accessibilityLabel(text)
            .accessibilityHint("Dismiss")
        } else {
            label
                .modifier(ToastSurface())
                .allowsHitTesting(false)
        }
    }

    private var label: some View {
        Text(text)
            .font(Typo.meta)
            .foregroundStyle(Tk.text)
            .multilineTextAlignment(.leading)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension View {
    /// The look of a card that floats over the panel and asks something (the confirm card; the Add account, Make
    /// all skills global and Library compare cards and the account dropdown use the same look): the raised surface,
    /// `Rad.sheet` corners, a 1 px line and the one big shadow. Set the padding and the width before it.
    func floatingSheet() -> some View {
        background(Tk.raise)
            .clipShape(RoundedRectangle(cornerRadius: Rad.sheet, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Rad.sheet, style: .continuous).stroke(Tk.line, lineWidth: 1))
            .shadow(color: Tk.shadow, radius: 24, x: 0, y: 12)   // floating surface
    }
}

extension View {
    /// The keyboard contract of a card drawn by another folder (Add account, Compare, Use everywhere) that has no
    /// keys of its own (ux-6 #2): Tab stays inside the card first (`.focusSection()`), and Return presses its main
    /// button while `returnEnabled` (a hidden twin of that button carries the key, as ConfirmCard does for Cancel).
    /// Esc is the panel's (StatusItemController cancels each card). Never on a destructive card.
    func cardKeys(returnEnabled: Bool = true, onReturn: @escaping () -> Void) -> some View {
        focusSection()
            .background(
                Button("", action: onReturn)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!returnEnabled)
                    .opacity(0)
                    .accessibilityHidden(true)
            )
    }
}

/// The toast's padding, raised background and shadow.
private struct ToastSurface: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, Sp.rowH)
            .padding(.vertical, 8)
            .frame(maxWidth: 340, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Rad.button, style: .continuous).fill(Tk.raise3))
            .shadow(color: Tk.shadow, radius: 12, x: 0, y: 6)   // floating surface
    }
}
