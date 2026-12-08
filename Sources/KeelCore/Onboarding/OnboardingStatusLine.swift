// OnboardingStatusLine.swift
// Layer: KeelCore / Onboarding / rules (pure: values in, rows and words out; no files).
// The setup's status line step, "Turn on Keel's status line" (id "statusline"): after the backup step, before the
// consent screen. Keel reads the 5-hour and weekly limits from Claude Code's status line, so an account whose folder
// does not have Keel's status line shows no limits. The owner's words: "Detect that Keel's status line is missing or
// old and ask in onboarding to fix it; if we find that, show that step automatically."
//
// It applies (`SetupSteps.applies`) when some account (its own Claude folder or a folder counted as part of it; an
// ignored folder never counts) has "Show limits and status" off, or `StatusLineCheck` found a problem Keel can fix
// there: its status line lost from settings.json (replaced or removed) or its script missing. A project's own
// .claude/settings.json is not fixable from here (the Now tab says so). Never in the first setup: screen 1's "Don't
// run out of usage" covers it there. Because steps are remembered, a person who updates with such an account sees it
// once, as "New in Keel". An OLD Keel script needs no step: Keel writes keel-statusline.sh again at every launch.
import Foundation

/// What one Claude folder's status line is, for the step.
public enum StatusLineFolderState: Equatable {
    /// Keel's status line is on and nothing Keel can fix is wrong (a project override is the Now tab's to say).
    case on
    /// "Show limits and status" is off.
    case off
    /// Keel's hooks are there but another status line replaced Keel's.
    case replaced
    /// On, but Keel's keel-statusline.sh is missing or cannot run.
    case scriptMissing
}

/// One Claude folder as the step sees it: the account it belongs to (nil: ignored, or no account's), whether
/// "Show limits and status" is on, and what `StatusLineCheck` found there.
public struct OnboardingStatusLineFolder: Equatable {
    public var dir: String
    /// The account's name (its own folder, or a folder counted as part of it); nil for an ignored folder or one no
    /// account uses: it never counts.
    public var account: String?
    public var connected: Bool
    public var problem: StatusLineProblem?

    public init(dir: String, account: String?, connected: Bool, problem: StatusLineProblem?) {
        self.dir = dir
        self.account = account
        self.connected = connected
        self.problem = problem
    }
}

/// One row of the step: an account and its state in words.
public struct OnboardingStatusLineRow: Equatable {
    public var account: String
    public var state: StatusLineFolderState
    /// The folders of this account the step's Turn on fixes.
    public var dirs: [String]

    public init(account: String, state: StatusLineFolderState, dirs: [String]) {
        self.account = account
        self.state = state
        self.dirs = dirs
    }
}

/// Where the step is. Memory only (OnboardingFlowState).
public enum OnboardingStatusLineState: Equatable {
    case notStarted
    /// Turn on was confirmed: the folders are being connected.
    case working
    /// One line per account that could not be turned on ("Personal: <why>"). The step stays.
    case failed(lines: [String])
}

public enum OnboardingStatusLine {

    // MARK: - Rules

    /// The state of one folder. A connected folder is on unless its script is missing; a folder that is not
    /// connected is off, or replaced when Keel's hooks are there with another status line.
    public static func state(connected: Bool, problem: StatusLineProblem?) -> StatusLineFolderState {
        if connected { return problem == .scriptMissing ? .scriptMissing : .on }
        if case .lostFromSettings(let replaced)? = problem, replaced { return .replaced }
        return .off
    }

    /// The rows: one per account with a folder that is not on, in the order the folders come (an account's own folder
    /// first), with the state of its first such folder. Folders of no account (ignored) are left out.
    public static func rows(_ folders: [OnboardingStatusLineFolder]) -> [OnboardingStatusLineRow] {
        var rows: [OnboardingStatusLineRow] = []
        for folder in folders {
            guard let account = folder.account else { continue }
            let folderState = state(connected: folder.connected, problem: folder.problem)
            guard folderState != .on else { continue }
            if let index = rows.firstIndex(where: { $0.account == account }) {
                rows[index].dirs.append(folder.dir)
            } else {
                rows.append(OnboardingStatusLineRow(account: account, state: folderState, dirs: [folder.dir]))
            }
        }
        return rows
    }

    // MARK: - Words

    public static let title = "Turn on Keel\u{2019}s status line"
    public static let subtitle = "Keel reads your usage limits from Claude Code\u{2019}s status line, and these accounts don\u{2019}t have it yet:"
    /// The subtitle when every account got it meanwhile (the step stays in the run's count; its button goes on).
    public static let allOnLine = "Keel\u{2019}s status line is on for every account now."
    public static let continueWord = "Continue"
    public static let notNowWord = "Not now"
    public static let workingWord = "Turning on\u{2026}"

    /// The state of a row in words.
    public static func stateWords(_ state: StatusLineFolderState) -> String {
        switch state {
        case .on: return "on"
        case .off: return "off"
        case .replaced: return "replaced by another status line"
        case .scriptMissing: return "Keel\u{2019}s script is missing"
        }
    }

    /// "Turn on for Personal", or "Turn on for 2 accounts".
    public static func primaryTitle(accounts: [String]) -> String {
        if accounts.count == 1, let name = accounts.first { return "Turn on for \(name)" }
        return "Turn on for \(accounts.count) accounts"
    }

    /// "Work and Personal", "Work, Personal and Side": the accounts the confirm card names.
    public static func names(_ accounts: [String]) -> String {
        guard accounts.count > 1, let last = accounts.last else { return accounts.first ?? "" }
        return accounts.dropLast().joined(separator: ", ") + " and " + last
    }

    /// "Personal: Keel could not save the change: ..." under the buttons.
    public static func failureLine(account: String, reason: String) -> String {
        "\(account): \(reason)"
    }
}
