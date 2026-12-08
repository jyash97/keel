// SetupSteps.swift
// Layer: KeelCore / Onboarding / rules (pure: lists of ids in, lists of steps out; no files, no clock).
// The setup remembers which steps the person has been through, one by one (`Config.setupStepsSeen`, a list of the
// steps' fixed ids: "goals", "folders", "backup", "changes", "done", "terminals", "statusline", "tabtitles"). That is what lets a later version show ONLY a new
// step to people who already did the setup:
//
//   first launch      every step that applies, as before (the panel opens by itself)
//   after an update   the steps not seen yet that apply now, and nothing else, the next time the person opens the
//                     panel (never popped up uninvited): eyebrow "New in Keel · 1 of 2", "Later" in the header
//   Run setup again   every step that applies, as a replay (nothing ticked; only what the person confirms is applied)
//
// A step is added to the list when the person gets past it: Continue, the step's own Skip, the setup going on without
// it (the consent screen when no goal edits a file), finishing, or "Skip for now" (the whole setup, so every step of it).
// "Later" adds nothing: the steps still ahead come back on the next launch. Ids this version does not know (written by
// a newer Keel) are kept as they are.
//
// Older files have no list. Keel 1.0.0's setup had goals, changes and done, so a file with `onboardingDone` true counts
// those three as seen (`migratedSeen`); the folders step counts as seen too when the one-time folders review of the
// builds before this one was closed (`foldersReviewed`, read only for this). An update from 1.0.0 therefore shows
// exactly the folders step (when it applies) and the backup step.
import Foundation

/// What decides whether a step applies on this Mac now (read by the app; see `SetupSteps.applies`). A new step that
/// depends on something new adds its fact here.
public struct SetupStepFacts: Equatable {
    /// There is a Claude folder or an account besides ~/.claude to choose for (`OnboardingFolders.showsStep`).
    public var hasFoldersToChoose: Bool
    /// How many accounts the person has, or will have once the folders step's choices are applied
    /// (`SetupSteps.accountsAfterChoices`). ~/.claude's account always counts.
    public var accounts: Int
    /// The person's login shell (the terminals step: Keel can set up zsh, bash and fish).
    public var shell: ShellKind
    /// New terminals already use the selected account: Keel's block is in a shell file (any shell's, or a damaged one
    /// Keel leaves alone), or the person added the line by hand. Then the terminals step has nothing to offer.
    /// nil while Keel has not looked at the shell files yet (the moment after launch): the step does not show yet,
    /// so someone whose hook is on never sees it on a guess; it can still come once the answer is in.
    public var terminalsHookOn: Bool?
    /// The first setup (`Config.onboardingDone` false): the status line step does not apply there (screen 1's
    /// "Don't run out of usage" covers it).
    public var firstSetup: Bool
    /// The accounts whose Keel status line is off, replaced or missing its script (`OnboardingStatusLine.rows`).
    public var statusLineAccountsToFix: Int
    /// "Show the account in terminal tab titles" is on already (`Config.accountInTabTitles`): the tab titles step has
    /// nothing to offer.
    public var tabTitlesOn: Bool

    public init(hasFoldersToChoose: Bool = false, accounts: Int = 1, shell: ShellKind = .zsh,
                terminalsHookOn: Bool? = false, firstSetup: Bool = false, statusLineAccountsToFix: Int = 0,
                tabTitlesOn: Bool = false) {
        self.hasFoldersToChoose = hasFoldersToChoose
        self.accounts = accounts
        self.shell = shell
        self.terminalsHookOn = terminalsHookOn
        self.firstSetup = firstSetup
        self.statusLineAccountsToFix = statusLineAccountsToFix
        self.tabTitlesOn = tabTitlesOn
    }
}

/// How the person left a step, and so what counts as seen (`SetupSteps.seen(after:steps:seen:)`).
public enum SetupStepEnd: Equatable {
    /// Continue, the step's own Skip, or Open Keel on the last screen: the step, and the steps passed over on the way to
    /// `next` (the consent screen when no ticked goal edits a file). `next` nil: the run ends after it.
    case passed(OnboardingModel.Screen, next: OnboardingModel.Screen?)
    /// "Skip for now" in the header: the whole setup is skipped, so every step of the run counts as seen.
    case skipSetup
    /// "Later" in a run after an update: nothing is marked; the steps come back on the next launch.
    case later
}

public enum SetupSteps {

    // MARK: - Which steps apply

    /// True when a step has something to show on this Mac now. The backup step always applies; the folders step only
    /// with a folder or an account to choose for; the terminals step only with two or more accounts (a choice of
    /// account for new terminals means nothing with one), a shell Keel can set up (zsh, bash, fish) and the hook known
    /// to be off (not while Keel has not read the shell files yet); the tab titles step only with two or more accounts (the
    /// account in a tab's name tells nothing with one) and the setting off; the status line step only outside the first setup, with an account whose Keel status line is off or lost.
    /// The consent screen always counts (it is skipped at run time when no ticked goal edits a file, and keeps its
    /// place in the count).
    public static func applies(_ step: OnboardingModel.Screen, facts: SetupStepFacts) -> Bool {
        switch step {
        case .goals, .backup, .changes, .done: return true
        case .folders: return facts.hasFoldersToChoose
        case .terminals: return facts.accounts >= 2 && facts.shell != .other && facts.terminalsHookOn == false
        case .statusline: return !facts.firstSetup && facts.statusLineAccountsToFix > 0
        case .tabtitles: return facts.accounts >= 2 && !facts.tabTitlesOn
        }
    }

    /// The number of accounts once the folders step's choices are applied: the accounts there are now (~/.claude's
    /// included), less the ones set to "Part of" or Ignore on that step (`accountsLeaving`), plus one for each found
    /// folder chosen "Separate account" (a found folder "Part of" an account, or ignored, adds none).
    public static func accountsAfterChoices(accounts: Int, accountsLeaving: Int,
                                            foundChoices: [ClaudeFolderChoice]) -> Int {
        let staying = max(accounts - accountsLeaving, 1)
        return staying + foundChoices.filter { $0 == .separate }.count
    }

    /// The steps that apply now.
    public static func applying(facts: SetupStepFacts) -> Set<OnboardingModel.Screen> {
        Set(OnboardingModel.setupOrder.filter { applies($0, facts: facts) })
    }

    // MARK: - Which steps to show

    /// The steps of a run after an update: the ones not seen yet that apply now, in the order of the full setup. Empty
    /// means there is nothing new and the panel shows as usual. (A first launch shows every step that applies: it does
    /// not look at the list.) Screen 1 never comes without the two screens that finish its work: the consent screen
    /// (nothing that edits a file is set up without it) and "You're set." (where the results are).
    public static func stepsToShow(seen: [String], applying: Set<OnboardingModel.Screen>) -> [OnboardingModel.Screen] {
        let unseen = OnboardingModel.setupOrder.filter { applying.contains($0) && !seen.contains($0.id) }
        // Without screen 1 nothing is ticked, so the consent screen would be passed over at run time: it is not a step
        // of such a run (it would only make the count say "1 of 2" for one screen).
        guard unseen.contains(.goals) else { return unseen.filter { $0 != .changes } }
        return OnboardingModel.setupOrder.filter { step in
            unseen.contains(step) || (applying.contains(step) && (step == .changes || step == .done))
        }
    }

    /// The list after one way out of a step (see `SetupStepEnd`), for a run with these steps.
    public static func seen(after end: SetupStepEnd, steps: [OnboardingModel.Screen], seen: [String]) -> [String] {
        switch end {
        case .later:
            return seen
        case .skipSetup:
            return marking(steps, seen: seen)
        case .passed(let step, let next):
            guard let from = steps.firstIndex(of: step) else { return marking([step], seen: seen) }
            let to = next.flatMap { steps.firstIndex(of: $0) } ?? steps.count
            return marking(from < to ? Array(steps[from..<to]) : [step], seen: seen)
        }
    }

    /// The list after the person got past these steps: each id added once, at the end, and everything that was there
    /// (ids this version does not know too) kept as it is.
    public static func marking(_ steps: [OnboardingModel.Screen], seen: [String]) -> [String] {
        var result = seen
        for step in steps where !result.contains(step.id) { result.append(step.id) }
        return result
    }

    /// The steps Keel 1.0.0's setup had: what a file without `setupStepsSeen` has seen once its setup was done.
    public static let keel100Steps: [OnboardingModel.Screen] = [.goals, .changes, .done]

    /// The list for a file written before `setupStepsSeen` existed: nothing while the setup was never finished or
    /// skipped; otherwise Keel 1.0.0's three steps, and the folders step when its one-time review was closed.
    public static func migratedSeen(onboardingDone: Bool, foldersReviewed: Bool) -> [String] {
        guard onboardingDone else { return [] }
        let steps = keel100Steps + (foldersReviewed ? [.folders] : [])
        return marking(steps, seen: [])
    }

    // MARK: - Words

    /// The header's text button in a run after an update: the steps come back on the next launch, nothing is marked.
    public static let laterWord = "Later"

    /// "New in Keel · 1 of 2": the eyebrow of a run after an update (its own count: only its steps).
    public static func newEyebrow(position: Int, count: Int) -> String {
        "New in Keel \u{00B7} \(position) of \(max(count, position))"
    }

    /// The eyebrow of `step` in a run after an update with these steps.
    public static func newEyebrow(_ step: OnboardingModel.Screen, steps: [OnboardingModel.Screen]) -> String {
        newEyebrow(position: OnboardingModel.position(step, in: steps), count: steps.count)
    }

    /// The small line a run after an update ends with when "You're set." is not one of its steps (a toast over the
    /// normal panel), so the person knows the steps are done.
    public static func allSetLine(accountsChanged: Bool) -> String {
        accountsChanged ? "All set. Keel\u{2019}s account list is updated." : "All set."
    }

    /// Settings > Advanced and the menu bar icon's right-click menu ("Run setup again…" there): every step again.
    public static let runAgainWord = "Run setup again"
    /// The Settings row's line under it.
    public static let runAgainCaption = "Every step of the setup again. Nothing is changed until you confirm it."
}
