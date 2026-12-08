// OnboardingView.swift
// Layer: UI / Onboarding. The first-launch setup: the content of the normal menu bar panel the first time Keel
// opens (or the steps that are new after an update, or Run setup again). A header (the Keel mark and "Skip for now", or
// "Later" after an update) over one of four screens the person moves through at their
// own pace (nothing advances by itself, there is no timer and no playback), plus the folders step when Keel found
// Claude folders besides ~/.claude:
//
//   1 goals    what Keel found, five goals to tick, "Set up N things"
//  (2 folders  one row per Claude folder and account: who it is signed in to, its sessions, Separate account / Part of /
//              Ignore)
//  (  terminals "Should new terminals use the account you pick?": only with two or more accounts and the hook off;
//              the exact lines and file, Not now / Turn on)
//   2 backup   "Back up your settings first": what is in the backup and what never is, Back up now / Skip
//  (  statusline "Turn on Keel's status line": not in the first setup; an account's status line off or lost:
//              one row each, the drawn status line, Not now / Turn on for N accounts)
//   3 changes  one consent screen: a plain bullet per change, the exact files under Details, Back / Turn on
//   4 done     the real result of each goal, Open at login, usage stats, Open Keel
//
// The first and last screens end with the website's still water and boat (OnboardingWater); the boat settles once on
// screen 1 and everything is a still picture with Reduce motion. Moving to another screen crossfades with a 4 pt
// drop (250 ms; a plain fade with Reduce motion), see DesignSystem/Motion.swift. Which screen is shown is
// `AppModel.onboardingFlow` (it survives the panel closing); this view only draws it. See OnboardingScenes.swift for the screens.
import SwiftUI
import KeelCore

struct OnboardingView: View {
    @ObservedObject var vm: OnboardingViewModel
    // Not private: a private property could make the memberwise init private.
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            header
            // A ZStack so the old and the new screen overlap while they crossfade. Only the screen changes animate:
            // the header stays still.
            ZStack(alignment: .top) {
                switch vm.screen {
                case .goals: GoalsScreen(vm: vm).keelTransition(.reveal)
                case .folders: FoldersScreen(vm: vm).keelTransition(.reveal)
                case .backup: BackupScreen(vm: vm).keelTransition(.reveal)
                case .terminals: TerminalsScreen(vm: vm).keelTransition(.reveal)
                case .statusline: StatusLineScreen(vm: vm).keelTransition(.reveal)
                case .tabtitles: TabTitlesScreen(vm: vm).keelTransition(.reveal)
                case .changes: ChangesScreen(vm: vm).keelTransition(.reveal)
                case .done: DoneScreen(vm: vm).keelTransition(.reveal)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .animation(Motion.opening(reduceMotion: reduceMotion), value: vm.screen)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Tk.bg)
        .onAppear { vm.appeared() }
    }

    // MARK: - Header

    private var header: some View {
        // The same mark, gap and 16 pt edge as the panel header (PanelView), so nothing jumps when setup ends.
        HStack(spacing: Sp.dotGap) {
            KeelMark()
                .fill(Tk.text)
                .frame(width: 15, height: 15)
                .accessibilityHidden(true)
            Text("Keel")
                .font(Typo.title)
                .foregroundStyle(Tk.text)
            Spacer(minLength: 0)
            if vm.showsLeave { leaveButton }
        }
        .frame(height: 30)
        .padding(.top, 12)
        .padding(.horizontal, Sp.pad)
    }

    /// "Skip for now" writes nothing but the steps seen and marks the setup done; "Later" (a run after an update) puts
    /// the steps off until the next launch. Esc is the same on the first screen (on the folders step and the consent
    /// screen it is Back; on the backup step it is that step's own Skip): StatusItemController's Esc monitor, from
    /// `OnboardingModel.escape`.
    private var leaveButton: some View {
        TextButton(title: vm.leaveTitle, action: { vm.leave() })
            .accessibilityHint(vm.leaveHint)
    }
}
