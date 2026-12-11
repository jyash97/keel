// OnboardingScenes.swift
// Layer: UI / Onboarding. The screens of the first-launch setup, drawn from OnboardingViewModel. Nothing
// here keeps state, starts work or moves by itself; the live things are the goal rows (whole row is a button),
// the primary buttons, Back, Try again, the two switches, the folder choices and the Default account's name.
//
//   GoalsScreen    "What do you want Keel to do?"  eyebrow 1 of 4 ("New in Keel · 1 of 2" in a run after an update
//                                                  on every screen), what Keel found (and, with only ~/.claude, its
//                                                  name), five goal rows, a note that macOS may ask about folders,
//                                                  "Set up N things"
//   FoldersScreen  "Keel found more Claude folders" only with a folder or an account besides ~/.claude: one row per
//                  ("Your Claude folders")         folder (who it is signed in to, its sessions, Separate account / Part
//                                                  of / Ignore; an account's row with why "Part of" is ticked;
//                                                  ~/.claude's row names its account, "Always kept"), Back / Continue
//   TerminalsScreen "Should new terminals use the  only with two or more accounts and the shell hook off: what it means,
//                  account you pick?"              the exact lines and file, Not now / Turn on (Settings' path)
//   TabTitlesScreen "Name terminal tabs by        only with two or more accounts and the setting off: tagged Optional,
//                   account?"                      drawn tabs, three lines, Not now / Turn on (Settings' switch)
//   StatusLineScreen "Turn on Keel's status line"  not in the first setup: one row per account whose status line is off
//                                                  or lost, the drawn status line, Not now / Turn on for N accounts
//   BackupScreen   "Back up your settings first"   always: the picture, "Recommended", what is in the backup and what
//                                                  never is, where it is kept, Skip / Back up now (then Continue), the
//                                                  result under the buttons
//   ChangesScreen  "Here's what changes"           one bullet per change, Details (exact files), Back / Turn on
//   DoneScreen     "You're set."                   one row per goal with its result, Open at login, usage stats, Star on GitHub, Open Keel
//
// Keyboard: Return is the primary button on the first and last screens, the folders step and the backup step (it only
// sets up, backs up into Keel's own folder, moves on or closes, nothing destructive; on the consent screen Return is
// deliberately NOT "Turn on": that screen is the consent, so it takes a click). Esc is Skip on screen 1, Back on the
// folders step and the consent screen (Later when the step is the first of a run after an update), and the step's Skip
// on the backup step (OnboardingModel.escape, StatusItemController).
// Colour: neutral, amber for a problem (always with its cause in words) and green for a check.
import SwiftUI
import KeelCore

/// The one type size the app's scale does not have (a 20 pt screen title), and the screens' side margin: the
/// panel's 16 pt, so the words and buttons start on the same edge as the Keel mark in the header above them.
private enum Intro {
    static let title = Font.system(size: 20, weight: .semibold)
    static let side: CGFloat = Sp.pad
}

// MARK: - Pieces

/// "1 of 4" (none when empty), the title (with a tag beside it, like "Recommended") and (optionally) one sentence.
private struct ScreenHeading: View {
    let eyebrow: String
    let title: String
    var subtitle: String? = nil
    /// A small tag beside the title; below it when the two do not fit on one line. (Not named `tag`: that is a
    /// SwiftUI modifier.)
    var titleTag: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !eyebrow.isEmpty {
                Text(eyebrow)
                    .font(Typo.monoSmall)
                    .foregroundStyle(Tk.text3)
                    .padding(.bottom, 6)
                    .accessibilityLabel(Text("Step \(eyebrow)"))
            }
            if let word = titleTag {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: Sp.buttonGap) {
                        titleText.fixedSize()
                        Pill(text: word).fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        titleText
                        Pill(text: word).fixedSize()
                    }
                }
            } else {
                titleText
            }
            if let subtitle = subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(Typo.body)
                    .lineSpacing(2)
                    .foregroundStyle(Tk.text2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var titleText: some View {
        Text(title)
            .font(Intro.title)
            .tracking(-0.3)
            .foregroundStyle(Tk.text)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The raised box the bullets and the switches sit in.
private struct SoftBox<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            // The row padding every other raised group uses.
            .padding(Sp.rowH)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Tk.raise)
            .clipShape(RoundedRectangle(cornerRadius: Rad.group, style: .continuous))
    }
}

/// The scrolling part of a screen. Every screen's content scrolls, so nothing is ever clipped at 380 × 600 (the Codex
/// note, a long found line or a failed result with Try again only make it taller). While more content sits below the
/// visible part, a short fade into the background at the bottom edge says so; it goes away once the end is in view,
/// so the last row is never covered. The system scroll bar shows as macOS is set to show it. The fade is decoration
/// only (no hit testing, hidden from VoiceOver, which scrolls by itself).
private struct IntroScroll<Content: View>: View {
    private let content: Content
    /// Where the content ends, in the scroll view's own coordinates (changes as it scrolls).
    @State private var contentBottom: CGFloat = 0
    /// The visible height of the scroll view.
    @State private var viewportHeight: CGFloat = 0
    // Not private: a private property could make the memberwise init private.
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    private static var space: String { "introScroll" }

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    /// More than a couple of points of content is below the visible part.
    private var moreBelow: Bool { viewportHeight > 0 && contentBottom > viewportHeight + 2 }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            content
                .background(GeometryReader { proxy in
                    Color.clear.preference(key: IntroContentBottomKey.self,
                                           value: proxy.frame(in: .named(Self.space)).maxY)
                })
        }
        .coordinateSpace(name: Self.space)
        .background(GeometryReader { proxy in
            Color.clear.preference(key: IntroViewportHeightKey.self, value: proxy.size.height)
        })
        .onPreferenceChange(IntroContentBottomKey.self) { contentBottom = $0 }
        .onPreferenceChange(IntroViewportHeightKey.self) { viewportHeight = $0 }
        .overlay(alignment: .bottom) {
            // Always there, only its opacity changes (150 ms; at once with Reduce Motion), so the animation touches
            // nothing else in the screen.
            LinearGradient(colors: [Tk.bg.opacity(0), Tk.bg], startPoint: .top, endPoint: .bottom)
                .frame(height: 28)
                .opacity(moreBelow ? 1 : 0)
                .animation(reduceMotion ? nil : Motion.fade, value: moreBelow)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// Where the scrolling content of a setup screen ends (see IntroScroll).
private struct IntroContentBottomKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// The visible height of a setup screen's scroll view (see IntroScroll).
private struct IntroViewportHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

// MARK: - Screen 1: goals

struct GoalsScreen: View {
    @ObservedObject var vm: OnboardingViewModel

    var body: some View {
        VStack(spacing: 0) {
            IntroScroll {
                VStack(alignment: .leading, spacing: 0) {
                    ScreenHeading(eyebrow: vm.eyebrow, title: OnboardingModel.goalsTitle,
                                  subtitle: OnboardingModel.goalsSubtitle)
                    Text(vm.foundLine)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 12)
                    if let name = vm.goalsDefaultName {
                        SoftBox {
                            DefaultNameBlock(model: name, detail: nil, onName: { vm.setDefaultName($0) })
                        }
                        .padding(.top, 10)
                    }
                    RowGroup {
                        DividedList(items: vm.goalRows, inset: Sp.rowH) { row in
                            GoalRowView(row: row, onTap: { vm.toggle(row.goal) })
                        }
                    }
                    .padding(.top, 10)
                    FolderPromptNote()
                        .padding(.top, 14)
                }
                .padding(.horizontal, Intro.side)
                .padding(.top, 16)
                .padding(.bottom, 8)
            }
            Button(action: { vm.continueFromGoals() }) { Text(vm.primaryTitle) }
                .buttonStyle(KeelButtonStyle(kind: .primary, fullWidth: true))
                .keyboardShortcut(.defaultAction)
                .padding(.horizontal, Intro.side)
                .padding(.vertical, 12)
            OnboardingWaterStrip(settles: true, reduceMotion: vm.reduceMotion)
        }
        // Usage stats and VoiceOver: this screen appeared (the view is made new for each screen).
        .task {
            await MainActor.run {
                vm.screenShown(.goals)
                vm.announce(OnboardingModel.goalsTitle)
            }
        }
    }
}

/// Under the goals: macOS may ask to let Keel into Desktop, Documents, Downloads or iCloud Drive, why, and that
/// Don't Allow is fine. Words only, nothing to press; read as one element by VoiceOver.
private struct FolderPromptNote: View {
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "folder")
                .font(Typo.captionText)
                .foregroundStyle(Tk.text3)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(OnboardingModel.folderPromptTitle)
                    .font(Typo.captionText.weight(.medium))
                    .foregroundStyle(Tk.text2)
                Text(OnboardingModel.folderPromptLine)
                    .font(Typo.captionText)
                    .foregroundStyle(Tk.text3)
                    .lineSpacing(2)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// One goal: a checkbox, the title and a quiet line. The whole row is the button.
private struct GoalRowView: View {
    let row: OnboardingGoalRow
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .firstTextBaseline, spacing: Sp.tileGap) {
                // On the title's capital letters, like every other tick box.
                Checkbox(isOn: row.isOn)
                    .centeredOnCapHeight(Typo.bodySize)
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.title)
                        .font(Typo.name)
                        .foregroundStyle(Tk.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(row.caption)
                        .font(Typo.caption)
                        .foregroundStyle(Tk.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                // The words take the rest of the row (no Spacer), so their height is measured at the width they get.
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Sp.rowH)
            .padding(.vertical, Sp.rowV)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Hit area rule: the whole row, not only the words.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(row.accessibilityLabel))
        .accessibilityValue(Text(row.isOn ? "Selected" : "Not selected"))
    }
}

// MARK: - The folders step

/// Shown only when there is a Claude folder or an account besides ~/.claude: how to use each one. Nothing is written
/// while the person picks: a found folder's choice is applied when the setup moves on to the last screen (on Continue in
/// a run after an update), and an account's change on Continue, behind one confirm card.
struct FoldersScreen: View {
    @ObservedObject var vm: OnboardingViewModel

    var body: some View {
        VStack(spacing: 0) {
            IntroScroll {
                VStack(alignment: .leading, spacing: 0) {
                    ScreenHeading(eyebrow: vm.eyebrow, title: vm.foldersTitle, subtitle: vm.foldersSubtitle)
                    RowGroup {
                        DividedList(items: vm.folderRows, inset: Sp.rowH) { row in
                            FolderRowView(row: row,
                                          onChoose: { vm.chooseFolder(row.id, choiceId: $0) },
                                          onName: { vm.setDefaultName($0) })
                        }
                    }
                    .padding(.top, 16)
                }
                .padding(.horizontal, Intro.side)
                .padding(.top, 16)
                .padding(.bottom, 8)
            }
            HStack {
                // No Back when the step is the first of its run (a run after an update): Esc is Later there.
                if vm.canGoBack {
                    Button(action: { vm.back() }) { Text(OnboardingModel.backWord) }
                        .buttonStyle(KeelButtonStyle(kind: .ghost))
                        .keyboardShortcut(.cancelAction)
                }
                Spacer(minLength: 0)
                // Continue asks first (one confirm card) when an account is set to Part of or Ignore.
                Button(action: { vm.continueFromFolders() }) { Text(OnboardingFolders.continueWord) }
                    .buttonStyle(KeelButtonStyle(kind: .primary, large: true))
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, Intro.side)
            .padding(.vertical, 16)
        }
        .task {
            await MainActor.run {
                vm.screenShown(.folders)
                vm.announce(vm.foldersTitle)
                vm.checkFolders()
            }
        }
    }
}

/// One folder: its name, path, who it is signed in to and its sessions, then the three choices with a line saying
/// what the chosen one means. The ~/.claude row names the Default account instead (it has no choice).
private struct FolderRowView: View {
    let row: OnboardingFolderRowModel
    let onChoose: (String) -> Void
    let onName: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let name = row.defaultName {
                DefaultNameBlock(model: name, detail: row.detail.isEmpty ? nil : row.detail, onName: onName)
            } else {
                VStack(alignment: .leading, spacing: Sp.lineGap) {
                    Text(row.title)
                        .font(Typo.name)
                        .foregroundStyle(Tk.text)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(row.path)
                        .font(Typo.monoSmall)
                        .foregroundStyle(Tk.text2)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if !row.detail.isEmpty {
                        Text(row.detail)
                            .font(Typo.caption)
                            .foregroundStyle(Tk.text3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let note = row.note {
                    Text(note)
                        .font(Typo.caption)
                        .foregroundStyle(Tk.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !row.choices.isEmpty {
                    SegmentedChoice(choices: row.choices, style: .inset, label: "How Keel uses \(row.title)",
                                    onSelect: onChoose)
                }
                if let caption = row.caption {
                    Text(caption)
                        .font(Typo.caption)
                        .foregroundStyle(Tk.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            // A folder Keel knows has no sign-in yet (the detail line says so): where to sign in later.
            if let hint = row.signInHint {
                Text(hint)
                    .font(Typo.caption)
                    .foregroundStyle(Tk.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, Sp.rowH)
        .padding(.vertical, Sp.rowV)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "Keel found your Claude Code folder: ~/.claude" with "Always kept", name chips, the name field and the one sentence
/// about why the folder always stays. On
/// the folders step's first row (with its login and sessions line as `detail`) and on screen 1 when ~/.claude is the
/// only Claude folder. The name is kept in the flow and applied when the setup moves on to the last screen.
private struct DefaultNameBlock: View {
    let model: OnboardingDefaultNameModel
    let detail: String?
    let onName: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: Sp.lineGap) {
                Text(model.foundLine)
                    .font(Typo.name)
                    .foregroundStyle(Tk.text)
                    .fixedSize(horizontal: false, vertical: true)
                AlwaysKeptTag()
                if let detail = detail {
                    Text(detail)
                        .font(Typo.caption)
                        .foregroundStyle(Tk.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !model.chips.isEmpty {
                // Two columns, so up to four chips stay inside the box whatever their length.
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)],
                          alignment: .leading, spacing: 6) {
                    ForEach(model.chips, id: \.self) { chip in
                        IntroNameChip(title: chip, isChosen: isChosen(chip), action: { onName(chip) })
                    }
                }
            }
            TextField("Name", text: Binding(get: { model.name }, set: { onName($0) }))
                .textFieldStyle(.plain)
                .font(Typo.body)
                .foregroundStyle(Tk.text)
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(RoundedRectangle(cornerRadius: Rad.compact, style: .continuous).fill(Tk.bg))
                .accessibilityLabel(Text("Name for the account of this folder"))
            Text(model.staysLine)
                .font(Typo.caption)
                .foregroundStyle(Tk.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func isChosen(_ chip: String) -> Bool {
        model.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == chip.lowercased()
    }
}

/// One name chip (as on the "Name this account" card). A chosen chip is a step lighter and carries a tick, so it is
/// not colour only.
private struct IntroNameChip: View {
    let title: String
    let isChosen: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if isChosen {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Tk.text)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .font(Typo.label)
                    .foregroundStyle(Tk.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(minHeight: 28)
            .background(RoundedRectangle(cornerRadius: Rad.compact, style: .continuous)
                .fill(isChosen ? Tk.raise3 : Tk.raise2))
            // Hit area rule: the whole chip.
            .contentShape(RoundedRectangle(cornerRadius: Rad.compact, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Use the name \(title)"))
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - The backup step

/// "Back up your settings first": always, after screen 1 and the folders step, before the consent screen. What is in
/// the backup and what never is, where it is kept, then Skip / Back up now. The backup runs off the main thread (the
/// button reads "Backing up..." and is disabled meanwhile); the result shows under the buttons: "Backed up: ..." with
/// Show in Finder (the button becomes Continue), or the reason in red (the button tries again; Skip still goes on).
/// Nothing here writes outside Keel's Backups folder, and Skip writes nothing.
struct BackupScreen: View {
    @ObservedObject var vm: OnboardingViewModel

    var body: some View {
        VStack(spacing: 0) {
            IntroScroll {
                VStack(alignment: .leading, spacing: 0) {
                    BackupTossPicture(state: vm.backupPictureState, reduceMotion: vm.reduceMotion)
                        .padding(.bottom, 12)
                    ScreenHeading(eyebrow: vm.eyebrow, title: OnboardingBackup.title,
                                  subtitle: OnboardingBackup.subtitle, titleTag: OnboardingBackup.tag)
                    BackupListBox(title: OnboardingBackup.inItTitle, lines: vm.backupInItLines, included: true)
                        .padding(.top, 16)
                    BackupListBox(title: OnboardingBackup.neverTitle, lines: vm.backupNeverLines, included: false)
                        .padding(.top, 10)
                    Text(vm.backupWhereLine)
                        .font(Typo.caption)
                        .foregroundStyle(Tk.text3)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)
                }
                .padding(.horizontal, Intro.side)
                .padding(.top, 16)
                .padding(.bottom, 8)
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    // Esc is Skip here (on without a backup). Once the backup is done there is nothing to skip.
                    if !vm.backupIsDone {
                        Button(action: { vm.skipBackup() }) { Text(OnboardingBackup.skipWord) }
                            .buttonStyle(KeelButtonStyle(kind: .ghost))
                            .keyboardShortcut(.cancelAction)
                    }
                    Spacer(minLength: 0)
                    // Return is the primary: the backup writes only into Keel's own Backups folder.
                    Button(action: { vm.backupPrimary() }) { Text(vm.backupPrimaryTitle) }
                        .buttonStyle(KeelButtonStyle(kind: .primary, large: true))
                        .keyboardShortcut(.defaultAction)
                        .disabled(!vm.backupPrimaryEnabled)
                }
                result
            }
            .padding(.horizontal, Intro.side)
            .padding(.vertical, 16)
        }
        .task {
            await MainActor.run {
                vm.screenShown(.backup)
                vm.announce(OnboardingBackup.title)
            }
        }
    }

    /// "Backed up: 12 files · 3:40 pm" with Show in Finder, or "Couldn't back up: <reason>." in red.
    @ViewBuilder
    private var result: some View {
        if let line = vm.backupDoneLine {
            HStack(spacing: Sp.buttonGap) {
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Tk.goodFill)
                    .accessibilityHidden(true)
                Text(line)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                TextButton(title: OnboardingBackup.showInFinderWord, action: { vm.showBackupInFinder() })
                    .fixedSize()
            }
        } else if let line = vm.backupFailedLine {
            Text(line)
                .font(Typo.meta)
                .foregroundStyle(Tk.critText)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// One group of the backup step: its title, then one line per item with a mark (a check for what is in the backup, a
/// dash for what never is; the words say it too, the mark is not the only sign).
private struct BackupListBox: View {
    let title: String
    let lines: [String]
    let included: Bool

    var body: some View {
        SoftBox {
            Text(title)
                .font(Typo.label)
                .foregroundStyle(Tk.text2)
                .accessibilityAddTraits(.isHeader)
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                HStack(alignment: .firstTextBaseline, spacing: Sp.leadGap) {
                    Image(systemName: included ? "checkmark" : "minus")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(included ? Tk.goodFill : Tk.text3)
                        .frame(width: 10)
                        .centeredOnCapHeight(Typo.labelSize)
                        .accessibilityHidden(true)
                    Text(line)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

// MARK: - The terminals step

/// "Should new terminals use the account you pick?": only with two or more accounts, zsh, bash or fish, and the shell
/// hook not on yet (KeelCore `SetupSteps.applies`). What it means, the exact lines and the file they go in, how it comes
/// out again, then Not now / Turn on. Turn on runs Settings' own path (a backup first; a card only when the person's own
/// CLAUDE_CONFIG_DIR needs a warning); nothing here edits a file before that press. A problem shows under the buttons
/// and the step stays.
struct TerminalsScreen: View {
    @ObservedObject var vm: OnboardingViewModel

    var body: some View {
        VStack(spacing: 0) {
            IntroScroll {
                VStack(alignment: .leading, spacing: 0) {
                    ScreenHeading(eyebrow: vm.eyebrow, title: OnboardingTerminals.title,
                                  subtitle: OnboardingTerminals.subtitle)
                    Text(vm.terminalsFileLine)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.text2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 16)
                    // The exact lines, in mono, as they will sit in the file.
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(vm.terminalsBlockLines.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(Typo.monoSmall)
                                .foregroundStyle(Tk.text)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: Rad.compact, style: .continuous).fill(Tk.raise))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(vm.terminalsBlockLabel))
                    .padding(.top, 6)
                    Text(vm.terminalsUndoLine)
                        .font(Typo.caption)
                        .foregroundStyle(Tk.text3)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 8)
                }
                .padding(.horizontal, Intro.side)
                .padding(.top, 16)
                .padding(.bottom, 8)
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    // Esc is Not now here (on without it, counted as seen).
                    Button(action: { vm.skipTerminals() }) { Text(OnboardingTerminals.notNowWord) }
                        .buttonStyle(KeelButtonStyle(kind: .ghost))
                        .keyboardShortcut(.cancelAction)
                        .disabled(vm.terminalsWorking)
                    Spacer(minLength: 0)
                    // Return is not Turn on: it edits a shell file, so it takes a click (as the consent screen).
                    Button(action: { vm.turnOnTerminals() }) { Text(vm.terminalsPrimaryTitle) }
                        .buttonStyle(KeelButtonStyle(kind: .primary, large: true))
                        .disabled(vm.terminalsWorking)
                }
                if let line = vm.terminalsFailedLine {
                    Text(line)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.critText)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, Intro.side)
            .padding(.vertical, 16)
        }
        .task {
            await MainActor.run {
                vm.screenShown(.terminals)
                vm.announce(OnboardingTerminals.title)
            }
        }
    }
}

// MARK: - The tab titles step

/// "Name terminal tabs by account?": after the terminals step, only with two or more accounts and the setting off
/// (KeelCore `OnboardingTabTitles`). Tagged Optional. Drawn tabs with the person's own account names, three short
/// lines, where to change it later, then Not now / Turn on. Turn on sets the same setting as Settings > Advanced and
/// goes on; nothing waits.
struct TabTitlesScreen: View {
    @ObservedObject var vm: OnboardingViewModel

    var body: some View {
        VStack(spacing: 0) {
            IntroScroll {
                VStack(alignment: .leading, spacing: 0) {
                    ScreenHeading(eyebrow: vm.eyebrow, title: OnboardingTabTitles.title,
                                  subtitle: OnboardingTabTitles.subtitle, titleTag: OnboardingTabTitles.optionalTag)
                    TabTitlesPreviewBox(titles: vm.tabTitlesPreview)
                        .padding(.top, 16)
                    SoftBox {
                        ForEach(Array(OnboardingTabTitles.lines.enumerated()), id: \.offset) { _, text in
                            HStack(alignment: .firstTextBaseline, spacing: Sp.leadGap) {
                                Circle()
                                    .fill(Tk.text3)
                                    .frame(width: 5, height: 5)
                                    .centeredOnCapHeight(Typo.bodySize)
                                    .accessibilityHidden(true)
                                Text(text)
                                    .font(Typo.body)
                                    .foregroundStyle(Tk.text)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(.top, 12)
                    Text(OnboardingTabTitles.laterLine)
                        .font(Typo.caption)
                        .foregroundStyle(Tk.text3)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 8)
                }
                .padding(.horizontal, Intro.side)
                .padding(.top, 16)
                .padding(.bottom, 8)
            }
            HStack {
                // Esc is Not now here (on without it, counted as seen).
                Button(action: { vm.skipTabTitles() }) { Text(OnboardingTabTitles.notNowWord) }
                    .buttonStyle(KeelButtonStyle(kind: .ghost))
                    .keyboardShortcut(.cancelAction)
                Spacer(minLength: 0)
                Button(action: { vm.turnOnTabTitles() }) { Text(OnboardingTabTitles.turnOnWord) }
                    .buttonStyle(KeelButtonStyle(kind: .primary, large: true))
            }
            .padding(.horizontal, Intro.side)
            .padding(.vertical, 16)
        }
        .task {
            await MainActor.run {
                vm.screenShown(.tabtitles)
                vm.announce(OnboardingTabTitles.title)
            }
        }
    }
}

/// A terminal window's tab bar, drawn: one tab per title, the first one selected. Decoration with a label for
/// VoiceOver ("Tabs named Personal · fix-login and Work · api").
private struct TabTitlesPreviewBox: View {
    let titles: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                ForEach(Array(titles.enumerated()), id: \.offset) { index, title in
                    Text(title)
                        .font(Typo.monoSmall)
                        .foregroundStyle(index == 0 ? Tk.terminalText : Tk.terminalDim)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity)
                        .background(index == 0 ? Tk.terminalText.opacity(0.08) : Color.clear)
                    if index < titles.count - 1 {
                        Rectangle().fill(Tk.terminalDim.opacity(0.35)).frame(width: 1)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Rectangle().fill(Tk.terminalDim.opacity(0.35)).frame(height: 1)
            Text("$ claude")
                .font(Typo.monoSmall)
                .foregroundStyle(Tk.terminalText)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Rad.compact, style: .continuous).fill(Tk.terminalBg))
        .clipShape(RoundedRectangle(cornerRadius: Rad.compact, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Tabs named " + titles.joined(separator: " and ")))
    }
}

// MARK: - The status line step

/// "Turn on Keel's status line": not in the first setup; in a run after an update or Run setup again, when an account's
/// Keel status line is off, replaced by another one or missing its script (KeelCore `OnboardingStatusLine`). One row per
/// account with its state in words, the drawn status line, then Not now / Turn on for N accounts. Turn on shows the
/// usual "Show limits and status" card (one for every folder) and then runs the usual connect path for each folder
/// (a backup first; a person's own status line keeps running through Keel's). A problem shows under the buttons, one
/// line per account, and the step stays.
struct StatusLineScreen: View {
    @ObservedObject var vm: OnboardingViewModel

    var body: some View {
        VStack(spacing: 0) {
            IntroScroll {
                VStack(alignment: .leading, spacing: 0) {
                    ScreenHeading(eyebrow: vm.eyebrow, title: OnboardingStatusLine.title,
                                  subtitle: vm.statusLineRows.isEmpty ? OnboardingStatusLine.allOnLine
                                                                      : OnboardingStatusLine.subtitle)
                    if !vm.statusLineRows.isEmpty {
                        RowGroup {
                            DividedList(items: vm.statusLineRows, inset: Sp.rowH) { row in
                                HStack(alignment: .firstTextBaseline, spacing: Sp.buttonGap) {
                                    Text(row.account)
                                        .font(Typo.name)
                                        .foregroundStyle(Tk.text)
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                    Spacer(minLength: 0)
                                    Text(row.stateWords)
                                        .font(Typo.caption)
                                        .foregroundStyle(Tk.text2)
                                        .multilineTextAlignment(.trailing)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(.horizontal, Sp.rowH)
                                .padding(.vertical, Sp.rowV)
                                .accessibilityElement(children: .combine)
                            }
                        }
                        .padding(.top, 16)
                    }
                    StatusLinePreviewBox(account: vm.statusLineStepPreviewName)
                        .padding(.top, 12)
                }
                .padding(.horizontal, Intro.side)
                .padding(.top, 16)
                .padding(.bottom, 8)
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    // Esc is Not now here (on without it, counted as seen).
                    Button(action: { vm.skipStatusLine() }) { Text(OnboardingStatusLine.notNowWord) }
                        .buttonStyle(KeelButtonStyle(kind: .ghost))
                        .keyboardShortcut(.cancelAction)
                        .disabled(vm.statusLineWorking)
                    Spacer(minLength: 0)
                    // Return is not Turn on: it edits settings.json files (a card asks first anyway).
                    Button(action: { vm.turnOnStatusLine() }) { Text(vm.statusLinePrimaryTitle) }
                        .buttonStyle(KeelButtonStyle(kind: .primary, large: true))
                        .disabled(vm.statusLineWorking)
                }
                ForEach(Array(vm.statusLineFailedLines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(Typo.meta)
                        .foregroundStyle(Tk.critText)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, Intro.side)
            .padding(.vertical, 16)
        }
        .task {
            await MainActor.run {
                vm.screenShown(.statusline)
                vm.announce(OnboardingStatusLine.title)
            }
        }
    }
}

/// The small drawn terminal: a Claude Code prompt line and, under it, the status line Keel's script prints when the
/// person has none of their own (KeelCore `StatusLinePreview`), then the caption. About two lines tall, so it sits
/// beside the change without crowding it. The box is a picture: VoiceOver reads it as the sample line, then the caption.
private struct StatusLinePreviewBox: View {
    /// An account's name, shown first in the line when there are two or more accounts; nil leaves it out.
    let account: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 3) {
                Text(StatusLinePreview.promptLine)
                    .font(Typo.monoSmall)
                    .foregroundStyle(Tk.terminalText)
                    .lineLimit(1)
                Text(StatusLinePreview.sample(account: account))
                    .font(Typo.monoSmall)
                    .foregroundStyle(Tk.terminalDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Rad.compact, style: .continuous).fill(Tk.terminalBg))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(StatusLinePreview.accessibilityLabel(account: account)))
            Text(StatusLinePreview.caption)
                .font(Typo.caption)
                .foregroundStyle(Tk.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Screen 2: what changes

struct ChangesScreen: View {
    @ObservedObject var vm: OnboardingViewModel

    var body: some View {
        VStack(spacing: 0) {
            IntroScroll {
                VStack(alignment: .leading, spacing: 0) {
                    ScreenHeading(eyebrow: vm.eyebrow, title: OnboardingModel.changesTitle,
                                  subtitle: OnboardingModel.changesSubtitle)
                    SoftBox {
                        ForEach(Array(vm.changeBullets.enumerated()), id: \.offset) { _, text in
                            // The bullet sits on the first line's capital letters, however the words wrap.
                            HStack(alignment: .firstTextBaseline, spacing: Sp.leadGap) {
                                Circle()
                                    .fill(Tk.text3)
                                    .frame(width: 5, height: 5)
                                    .centeredOnCapHeight(Typo.bodySize)
                                    .accessibilityHidden(true)
                                Text(text)
                                    .font(Typo.body)
                                    .foregroundStyle(Tk.text)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(.top, 16)
                    // How Claude Code will look with Keel's status line, beside the change that sets it ("Show limits
                    // and status"), so it is seen before Turn on.
                    if vm.showsStatusLinePreview {
                        StatusLinePreviewBox(account: vm.statusLinePreviewName)
                            .padding(.top, 12)
                    }
                    DetailsDisclosure(title: OnboardingModel.detailsWord) { details }
                        .padding(.top, 12)
                }
                .padding(.horizontal, Intro.side)
                .padding(.top, 16)
                .padding(.bottom, 8)
            }
            HStack {
                // Esc is Back here. Return is not "Turn on": this screen is the consent, so it takes a click.
                Button(action: { vm.back() }) { Text(OnboardingModel.backWord) }
                    .buttonStyle(KeelButtonStyle(kind: .ghost))
                    .keyboardShortcut(.cancelAction)
                Spacer(minLength: 0)
                Button(action: { vm.turnOn() }) { Text(OnboardingModel.turnOnWord) }
                    .buttonStyle(KeelButtonStyle(kind: .primary, large: true))
            }
            .padding(.horizontal, Intro.side)
            .padding(.vertical, 16)
        }
        .task {
            await MainActor.run {
                vm.screenShown(.changes)
                vm.announce(OnboardingModel.changesTitle)
            }
        }
    }

    /// The exact files, from the lines the confirm cards of each feature build.
    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(OnboardingModel.changesDetailsNote)
                .font(Typo.caption)
                .foregroundStyle(Tk.text3)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(Array(vm.detailGroups.enumerated()), id: \.offset) { _, group in
                VStack(alignment: .leading, spacing: 3) {
                    if !group.title.isEmpty {
                        Text(group.title)
                            .font(Typo.label)
                            .foregroundStyle(Tk.text2)
                    }
                    ForEach(Array(group.lines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(Typo.caption)
                            .foregroundStyle(Tk.text3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }
}

// MARK: - Screen 3: you're set

struct DoneScreen: View {
    @ObservedObject var vm: OnboardingViewModel

    var body: some View {
        VStack(spacing: 0) {
            IntroScroll {
                VStack(alignment: .leading, spacing: 0) {
                    ScreenHeading(eyebrow: vm.eyebrow, title: OnboardingModel.doneTitle, subtitle: vm.doneSubtitle)
                    results
                    if let note = vm.codexNote { codexNote(note) }
                    // 16 pt between the blocks of this screen (the 4 pt grid; inside a block, 4 to 10).
                    switches
                        .padding(.top, 16)
                    Text(OnboardingModel.tabHints)
                        .font(Typo.caption)
                        .foregroundStyle(Tk.text3)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 16)
                    support
                        .padding(.top, 16)
                }
                .padding(.horizontal, Intro.side)
                .padding(.top, 16)
                .padding(.bottom, 8)
            }
            Button(action: { vm.openKeel() }) { Text(OnboardingModel.openKeelWord) }
                .buttonStyle(KeelButtonStyle(kind: .primary, fullWidth: true))
                .keyboardShortcut(.defaultAction)
                // Esc finishes the setup here too (ux-6 #1): a view takes one shortcut, so Esc goes on a hidden twin.
                .background(
                    Button("", action: { vm.openKeel() })
                        .keyboardShortcut(.cancelAction)
                        .opacity(0)
                        .accessibilityHidden(true)
                )
                .padding(.horizontal, Intro.side)
                .padding(.vertical, 12)
            OnboardingWaterStrip(settles: false, reduceMotion: true)
        }
        .task {
            await MainActor.run {
                vm.screenShown(.done)
                vm.announce(OnboardingModel.doneTitle)
            }
        }
    }

    /// "Keel is free and needs no sign-up." and a quiet ask: Star on GitHub (hidden when the build's repository address
    /// is not https). It opens the browser and leaves this screen open; nothing here is needed to finish.
    private var support: some View {
        // Grouped by space: the two lines of words belong together (4 pt), the button stands apart under them (10 pt),
        // its box on the same leading edge as the words.
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(OnboardingModel.freeLine)
                    .font(Typo.caption)
                    .foregroundStyle(Tk.text3)
                    .fixedSize(horizontal: false, vertical: true)
                if vm.showsStar {
                    Text(vm.supportLine)
                        .font(Typo.caption)
                        .foregroundStyle(Tk.text2)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if vm.showsStar {
                Button(action: { vm.openStar() }) {
                    // The star is a small glyph before its words: the same 6 pt gap as a dot, on the words' capital
                    // letters.
                    HStack(alignment: .firstTextBaseline, spacing: Sp.dotGap) {
                        Image(systemName: "star")
                            .font(.system(size: 11, weight: .semibold))
                            .centeredOnCapHeight(Typo.labelSize)
                            .accessibilityHidden(true)
                        Text(vm.starTitle)
                    }
                }
                .buttonStyle(KeelButtonStyle(kind: .secondary))
                .accessibilityHint(Text("Opens Keel\u{2019}s GitHub page in your browser"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// One row per goal that was set up: a check and what is on, or the cause and "Try again".
    @ViewBuilder
    private var results: some View {
        let rows = vm.doneRows
        if !rows.isEmpty {
            RowGroup {
                DividedList(items: rows, inset: Sp.rowH) { row in
                    DoneRowView(row: row, onRetry: { vm.tryAgain(row.goal) })
                }
            }
            .padding(.top, 16)
        }
    }

    /// "One more step for Codex: in a Codex session, type /hooks and choose Trust for Keel."
    private func codexNote(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Sp.buttonGap) {
            Image(systemName: "arrow.right.circle")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Tk.warnText)
                .centeredOnCapHeight(Typo.labelSize)
                .accessibilityHidden(true)
            Text(text)
                .font(Typo.meta)
                .foregroundStyle(Tk.text)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(Sp.rowH)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Tk.warnSoft)
        .clipShape(RoundedRectangle(cornerRadius: Rad.group, style: .continuous))
        .padding(.top, 10)
        .accessibilityElement(children: .combine)
    }

    /// Open at login (on by default; off and disabled where it cannot work, with the place note saying why; the
    /// existing login item path decides what really happens) and, in a build with a PostHog key, "Share anonymous usage
    /// stats" (off by default). Both are applied by Open Keel.
    private var switches: some View {
        RowGroup {
            VStack(alignment: .leading, spacing: 6) {
                switchRow(title: OnboardingModel.openAtLoginTitle, caption: OnboardingModel.openAtLoginCaption,
                          isOn: vm.openAtLoginOn, onChange: { vm.setOpenAtLogin($0) })
                    .disabled(!vm.openAtLoginCanApply)
                if let note = vm.openAtLoginNote {
                    Text(note)
                        .font(Typo.caption)
                        .foregroundStyle(Tk.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, Sp.rowH)
            .padding(.vertical, Sp.rowV)
            if vm.showsStatsSwitch {
                Hairline(inset: Sp.rowH)
                switchRow(title: vm.statsSwitchTitle, caption: vm.statsSwitchCaption,
                          isOn: vm.statsSwitchOn, onChange: { vm.setStatsSwitch($0) })
                    .padding(.horizontal, Sp.rowH)
                    .padding(.vertical, Sp.rowV)
            }
        }
    }

    /// The title and caption take every point the switch leaves (no Spacer, which let the caption be measured at one
    /// width and drawn at a narrower one, cutting its last line: "…so limits are always in view"), and the row is as
    /// tall as its words need at that width.
    private func switchRow(title: String, caption: String, isOn: Bool, onChange: @escaping (Bool) -> Void) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Typo.body)
                    .foregroundStyle(Tk.text)
                    .fixedSize(horizontal: false, vertical: true)
                Text(caption)
                    .font(Typo.caption)
                    .foregroundStyle(Tk.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)
            Switch(isOn: isOn, label: title, onChange: onChange)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// One result: a check (or a warning, or an empty circle while it is being set up), the goal and its words.
private struct DoneRowView: View {
    let row: OnboardingDoneRow
    let onRetry: () -> Void

    var body: some View {
        // The mark sits on the goal's capital letters, and Try again on its baseline, however the words wrap.
        HStack(alignment: .firstTextBaseline, spacing: Sp.leadGap) {
            icon
                .frame(width: 14, height: 14)
                .centeredOnCapHeight(Typo.bodySize)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title)
                    .font(Typo.name)
                    .foregroundStyle(Tk.text)
                    .fixedSize(horizontal: false, vertical: true)
                Text(row.text)
                    .font(Typo.caption)
                    .foregroundStyle(row.state == .failed ? Tk.warnText : Tk.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text(row.accessibilityLabel))
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)
            if row.state == .failed && row.canRetry {
                Button(action: onRetry) { Text(OnboardingModel.tryAgainWord) }
                    .buttonStyle(KeelButtonStyle(kind: .secondary))
                    .accessibilityLabel(Text("\(OnboardingModel.tryAgainWord): \(row.title)"))
                    .fixedSize()
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, Sp.rowH)
        .padding(.vertical, Sp.rowV)
    }

    @ViewBuilder
    private var icon: some View {
        switch row.state {
        case .working:
            // The house 8 pt state dot (hollow: still being set up).
            HollowDot()
        case .done:
            Image(systemName: "checkmark")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Tk.goodFill)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Tk.warnFill)
        }
    }
}
