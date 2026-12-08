// PanelView.swift
// Layer: UI / Panel. The root view inside the popover (380 x 600 pt):
// header (name, account pill, memory state in plain words, Settings button), the tab bar, scrollable content, the
// Cleanup tab's sticky action bar (Cleanup tab only), the Agent Awake footer (Keel's own memory use moved to the Settings footer), plus the confirm card, the Add account card, survivor card, account dropdown, editor restart card and
// toast overlays. It only renders PanelViewModel state and forwards taps to its intent methods. The panel's colours come from the tokens, so it
// follows the Appearance setting (the App layer sets the popover's appearance).
// Motion (DesignSystem/Motion.swift): a tab switch crossfades the content only (150 ms; the header, tab bar and
// footer stay still), a toast rises and fades in, the confirm card fades in with its scrim while the card rises.
// A new screen (another tab, or Settings) starts at its top; a link to a section scrolls there instead (fresh-7 P1).
// Keys on cards (ux-6 #2): every card keeps Tab inside itself first and Return presses its main button (never a
// destructive one); the setup behind a card takes no keys meanwhile. The "Move Keel to Applications?" card
// (Settings/AppModel+AppMove.swift) is drawn like the confirm card.
// The popover itself never animates. With Reduce Motion everything here is a plain fade.
import SwiftUI
import KeelCore

struct PanelView: View {
    @ObservedObject var vm: PanelViewModel
    /// The measured height of the Cleanup tab's sticky bar; the toast and cards are lifted by it while it shows.
    @State private var actionBarHeight: CGFloat = 0
    /// The screen the content was last scrolled for ("now", "settings", ...): a different one starts at its top.
    @State private var scrolledScreen: String?
    /// The zero-height mark at the top of the scrolling content.
    private static let topId = "panel-top"
    // Not private: a private property could make the memberwise init private.
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    var body: some View {
        ZStack {
            if vm.showsOnboarding {
                // The first time Keel opens: the introduction instead of the tabs. The overlays below
                // still apply (the Connect button's confirm card, a toast).
                OnboardingView(vm: vm.onboarding)
                    // While a card asks something, Return and Tab are the card's, not the setup's buttons'.
                    .disabled(vm.modalCardShown)
            } else {
                tabsAndFooter
            }
            overlays
        }
        .frame(width: Sp.panelWidth, height: Sp.panelHeight)
        .background(Tk.bg)
    }

    /// The normal panel: header, tabs, content and the footer lines.
    private var tabsAndFooter: some View {
        VStack(spacing: 0) {
            header
            TabBar(choices: vm.tabChoices, onSelect: { vm.selectTab(id: $0) })
            content
            // The Cleanup tab's removal buttons stay in view under the scrolling list (and above the Agent Awake
            // footer). It is outside the ScrollView, so it never covers the last rows; it draws nothing when
            // there is nothing to remove.
            if vm.cleanupBarVisible {
                WorkspaceActionBar(vm: vm.workspace)
                    .background(GeometryReader { proxy in
                        Color.clear.preference(key: ActionBarHeightKey.self, value: proxy.size.height)
                    })
                    .onPreferenceChange(ActionBarHeightKey.self) { actionBarHeight = $0 }
            }
            Hairline()
            AwakeFooter(isOn: vm.awakeOn, isHolding: vm.awakeHolding, line: vm.awakeLine,
                        subline: vm.awakeSubline, help: vm.awakeHelp, onChange: { vm.setAwake($0) },
                        actionTitle: vm.lidOfferTitle, onAction: { vm.startLidRunNow() })
            // One quiet line, only when a newer version is out.
            if let text = vm.updates.updateFooter {
                UpdateFooterStrip(text: text, onDetails: { vm.updates.openSettingsForUpdate() })
            }
        }
    }

    // MARK: - Pieces

    /// "Keel" on the left; memory state and the Settings button on the right (spec: 12 / 12 / 10 / 12 padding).
    private var header: some View {
        HStack(spacing: 4) {
            // The Keel mark (15 pt) before the name.
            KeelMark()
                .fill(Tk.text)
                .frame(width: 15, height: 15)
                .padding(.leading, 4)
                .accessibilityHidden(true)
            Text("Keel")
                .font(Typo.title)
                .foregroundStyle(Tk.text)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.leading, 2)
            // The account new terminals use. Its name is cut with "..." before the memory words are.
            if let pill = vm.accounts.pill {
                AccountPill(model: pill, isOpen: vm.accounts.dropdownOpen,
                            onTap: { vm.accounts.toggleDropdown() })
                    .padding(.leading, 4)
                    .layoutPriority(1)
            }
            Spacer(minLength: 4)
            // The dot takes the memory pressure colour: green, amber, red. The words stay. The same 8 pt dot, 6 pt gap
            // and centring as the account pill beside it (DotLabel).
            DotLabel(textSize: Typo.labelSize) {
                StatusDot(color: Tk.fill(vm.headerStatusTone))
            } label: {
                Text(vm.headerStatusText)
                    .font(Typo.meta)
                    .foregroundStyle(Tk.text2)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .fixedSize(horizontal: true, vertical: false)
            // One VoiceOver line, "Memory is fine": the dot only backs up the words.
            .accessibilityElement(children: .combine)
            settingsButton
        }
        .frame(height: 30)
        .padding(.top, 12)
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }

    private var settingsButton: some View {
        headerIconButton(systemName: "slider.horizontal.3", help: "Settings", isOn: vm.showingSettings) {
            vm.toggleSettings()
        }
    }

    /// A 30 x 30 square icon button for the header (Settings; the theme lives in Settings > Appearance).
    private func headerIconButton(systemName: String, help: String, isOn: Bool,
                                  action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 14))
                .foregroundStyle(isOn ? Tk.text : Tk.text2)
                .frame(width: 30, height: 30)
                .background(
                    RoundedRectangle(cornerRadius: Rad.button, style: .continuous)
                        .fill(isOn ? Tk.raise2 : Color.clear)
                )
                // Hit area rule: the whole 30 x 30 square is clickable, not just the icon.
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
        // While Settings is open the button reads as selected (it is drawn raised then).
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }

    private var content: some View {
        // No scroll bar: keeps the content width fixed at exactly 380 - 2 * padding.
        // ScrollViewReader lets a notification action (or the Now tab) jump to a Memory section.
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                // A ZStack so the old and the new tab overlap while they crossfade (a stack would put one under
                // the other for those 150 ms).
                VStack(alignment: .leading, spacing: 0) {
                    // Where a new screen scrolls to (it has no height, so nothing moves).
                    Color.clear
                        .frame(height: 0)
                        .id(PanelView.topId)
                    ZStack(alignment: .topLeading) {
                        screen
                    }
                }
                .padding(EdgeInsets(top: 4, leading: Sp.pad, bottom: Sp.pad, trailing: Sp.pad))
                .frame(maxWidth: .infinity, alignment: .leading)
                // Only when the tab (or Settings) changes: a short crossfade of the content, never a slide. The same
                // fade with Reduce Motion, which has no movement to remove.
                .animation(Motion.fade, value: screenKey)
            }
            // Runs when the panel appears and whenever the screen or the link target changes (one task, so a link
            // and the jump to the top cannot race; no onChange: its single-parameter form is deprecated on macOS 14).
            // With the macOS 14 SDK this closure is not main-actor isolated, so hop to the main actor before touching
            // the proxy and the view model (it changes @Published state).
            .task(id: screenKey + "|" + (vm.pendingScrollTarget ?? "")) {
                await MainActor.run { scrollIfNeeded(proxy) }
            }
        }
    }

    /// One ScrollView holds every tab and Settings, so without this a new screen would open at the old one's offset
    /// (the Memory tab scrolled down, then Settings opens part way down with "Keel X is out" and Done out of sight).
    private func scrollIfNeeded(_ proxy: ScrollViewProxy) {
        if let target = vm.pendingScrollTarget {
            proxy.scrollTo(target, anchor: .top)   // no withAnimation: the jump is instant
            vm.didScroll()
            scrolledScreen = screenKey
            return
        }
        guard scrolledScreen != screenKey else { return }
        // The first screen after the panel opens is already at its top.
        if scrolledScreen != nil { proxy.scrollTo(PanelView.topId, anchor: .top) }
        scrolledScreen = screenKey
    }

    /// Which screen the content area shows: a tab, or Settings.
    private var screenKey: String {
        vm.showingSettings ? "settings" : vm.selectedTab.rawValue
    }

    @ViewBuilder
    private var screen: some View {
        if vm.showingSettings {
            SettingsView(vm: vm.settings, accounts: vm.accounts, updates: vm.updates, analytics: vm.analytics)
        } else {
            switch vm.selectedTab {
            case .now: NowView(vm: vm.now)
            case .memory: MemoryView(vm: vm.memory)
            case .workspace: WorkspaceView(vm: vm.workspace)
            case .library: LibraryView(vm: vm.library)
            }
        }
    }

    @ViewBuilder
    private var overlays: some View {
        VStack(spacing: 8) {
            Spacer()
            if let card = vm.survivorCard {
                SurvivorCardView(title: card.title, lines: card.lines, buttonLabel: card.buttonLabel,
                                 dismissLabel: card.dismissLabel,
                                 onForceQuit: { vm.forceQuit() }, onDismiss: { vm.dismissSurvivors() })
            }
            if vm.lidLeftoverVisible {
                LidLeftoverCard(message: vm.lidLeftoverMessage, buttonLabel: vm.lidLeftoverButton,
                                isBusy: vm.lidRestoreBusy, canDismiss: vm.lidLeftoverCanDismiss,
                                onRestore: { vm.restoreLeftoverSleep() },
                                onDismiss: { vm.dismissLidLeftover() })
            }
            // Sleep is normal, but an earlier lid-closed run left its startup file: a soft card that can be set aside.
            if vm.lidStartupFileVisible {
                LidLeftoverCard(message: LidModeRules.startupFileMessage, buttonLabel: LidModeRules.startupFileButton,
                                isBusy: vm.lidRestoreBusy, canDismiss: true,
                                onRestore: { vm.removeLidStartupFile() },
                                onDismiss: { vm.dismissLidStartupFile() })
            }
            if let editors = vm.accounts.editorRestart {
                EditorRestartCard(model: editors,
                                  onRestart: { vm.accounts.restartEditor($0) },
                                  onDismiss: { vm.accounts.dismissEditorRestart() })
            }
            if let text = vm.toastText {
                // An error toast can be clicked away (and stays 12 s); a plain one lets clicks through.
                Toast(text: text, isError: vm.toastIsError, onDismiss: { vm.dismissToast() })
                    .keelTransition(.rise)
            }
        }
        // Only when the toast comes, goes or changes: it rises 6 pt as it fades in and fades out in 150 ms.
        .animation(Motion.opening(reduceMotion: reduceMotion), value: vm.toastText)
        // 64 pt clears the Agent Awake footer; the Cleanup tab's sticky bar sits above that footer, so while it
        // shows everything lifts by its height.
        .padding(.bottom, 64 + (vm.cleanupBarVisible ? actionBarHeight : 0))
        if vm.accounts.dropdownOpen {
            AccountDropdown(rows: vm.accounts.dropdownRows,
                            switching: vm.accounts.switchingHelp,
                            onSelect: { vm.accounts.switchTo($0) },
                            onTerminal: { vm.accounts.openTerminal($0) },
                            onCopyCommand: { vm.accounts.copyTerminalCommand($0) },
                            onSignIn: { vm.accounts.signIn($0, codex: $1) },
                            onRemove: { vm.accounts.removeFromDropdown($0) },
                            onManage: { vm.accounts.manageAccounts() },
                            onTurnOnTerminals: { vm.turnOnNewTerminals() },
                            onClose: { vm.accounts.closeDropdown() })
        }
        if let card = vm.accounts.addCard {
            AddAccountCard(model: card,
                           onToggle: { vm.accounts.toggleAddCopy($0) },
                           onCancel: { vm.accounts.cancelAddAccount() },
                           onConfirm: { vm.accounts.confirmAddAccount() })
                .cardKeys(returnEnabled: !card.isBusy && vm.confirm == nil,
                          onReturn: { vm.accounts.confirmAddAccount() })
                .accessibilityAddTraits(.isModal)
        }
        if let card = vm.libraryCompareCard {
            LibraryCompareCard(model: card, onClose: { vm.closeLibraryCompare() })
                .cardKeys(returnEnabled: vm.confirm == nil, onReturn: { vm.closeLibraryCompare() })
                .accessibilityAddTraits(.isModal)
        }
        if let card = vm.globalSkillsCard {
            GlobalSkillsCard(model: card,
                             onToggle: { vm.library.toggleGlobalDraft($0) },
                             onCancel: { vm.library.cancelGlobalDraft() },
                             onConfirm: { vm.library.confirmGlobalDraft() })
                .cardKeys(returnEnabled: card.canConfirm, onReturn: { vm.library.confirmGlobalDraft() })
                .accessibilityAddTraits(.isModal)
        }
        // The confirm card and its scrim fade in (the card also rises 6 pt) and fade out in 150 ms. The ZStack is
        // the parent the animation needs; it draws nothing while there is no card.
        ZStack {
            if let request = vm.confirm {
                ConfirmCard(title: request.title,
                            message: request.message,
                            details: request.details,
                            confirmLabel: request.confirmLabel,
                            isDestructive: request.isDestructive,
                            isPermanent: request.isPermanent,
                            alternateLabel: request.onAlternate == nil ? nil : request.alternateLabel,
                            cancelIsDefault: request.cancelIsDefault,
                            onCancel: { vm.cancelConfirm() },
                            onConfirm: { vm.acceptConfirm() },
                            onAlternate: { vm.acceptConfirmAlternate() })
                    .keelTransition(.fade)
            } else if let move = vm.appMoveCard {
                // "Move Keel to Applications?" (and Replace / Open it / Show in Finder / Try again). Return is the
                // main button, Esc (or the scrim) is Not now / Close.
                ConfirmCard(title: move.title,
                            message: move.message,
                            details: move.details,
                            confirmLabel: vm.appMoveBusy ? AppMoveText.working : move.confirmLabel,
                            cancelLabel: move.cancelLabel,
                            confirmEnabled: !vm.appMoveBusy,
                            onCancel: { vm.declineAppMove() },
                            onConfirm: { vm.acceptAppMove() })
                    .keelTransition(.fade)
            }
        }
        .animation(Motion.opening(reduceMotion: reduceMotion), value: vm.confirm != nil || vm.appMoveCard != nil)
    }
}

/// Carries the height of the Cleanup tab's sticky bar up to PanelView.
private struct ActionBarHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// The Now | Memory | Cleanup | Skills tabs (cases now, memory, workspace, library): one full-width segmented control (a pill track, 26 pt segments).
private struct TabBar: View {
    let choices: [ChoiceModel]
    let onSelect: (String) -> Void

    var body: some View {
        SegmentedChoice(choices: choices, style: .bar, fullWidth: true, label: "Tabs", onSelect: onSelect)
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
    }
}
