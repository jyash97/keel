// OnboardingView.swift
// Layer: UI / Onboarding. The first-launch setup: the content of the normal menu bar panel the first time Keel
// opens. A header (the Keel mark and "Skip for now") over one of three screens the person moves through at their
// own pace (nothing advances by itself, there is no timer and no playback):
//
//   1 goals    what Keel found, five goals to tick, "Set up N things"
//   2 changes  one consent screen: a plain bullet per change, the exact files under Details, Back / Turn on
//   3 done     the real result of each goal, Open at login, usage stats, Open Keel
//
// Screens 1 and 3 end with the website's still water and boat (OnboardingWater); the boat settles once on
// screen 1 and everything is a still picture with Reduce motion. Which screen is shown is `AppModel.onboardingFlow`
// (it survives the panel closing); this view only draws it. See OnboardingScenes.swift for the screens.
import SwiftUI
import KeelCore

struct OnboardingView: View {
    @ObservedObject var vm: OnboardingViewModel

    var body: some View {
        VStack(spacing: 0) {
            header
            switch vm.screen {
            case .goals: GoalsScreen(vm: vm)
            case .changes: ChangesScreen(vm: vm)
            case .done: DoneScreen(vm: vm)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Tk.bg)
        .onAppear { vm.appeared() }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 6) {
            KeelMark()
                .fill(Tk.text)
                .frame(width: 15, height: 15)
                .accessibilityHidden(true)
            Text("Keel")
                .font(Typo.title)
                .foregroundStyle(Tk.text)
            Spacer(minLength: 0)
            if vm.showsSkip { skipButton }
        }
        .frame(height: 30)
        .padding(.top, 12)
        .padding(.horizontal, 16)
    }

    /// "Skip for now" writes nothing and marks the setup seen. Esc is Skip on the first screen (on the second it is Back).
    @ViewBuilder
    private var skipButton: some View {
        if vm.screen == .goals {
            TextButton(title: OnboardingModel.skipWord, action: { vm.skip() })
                .keyboardShortcut(.cancelAction)
                .accessibilityHint("Closes the setup without changing anything")
        } else {
            TextButton(title: OnboardingModel.skipWord, action: { vm.skip() })
                .accessibilityHint("Closes the setup without changing anything")
        }
    }
}
