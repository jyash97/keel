// SettingsText.swift
// Layer: KeelCore / Core / words (pure).
// The words of Settings that are computed from state (owner's decision 6: Settings by subject), so they can be
// tested without the app: the honest line under "An agent needs you" (ux-5 N2: never "always" when Keel can't), the
// "Watching ..." line of Usage limits, the choice titles shared by the two memory rows, the Open at login approval
// caption and the one Codex step. Fixed row titles and captions live next to the rows (Settings/SettingsViewModel).
import Foundation

public enum SettingsText {

    // MARK: - Agents > An agent needs you

    public static let needsYouTitle = "An agent needs you"

    /// The line under "An agent needs you". It says "Keel tells you" only when that is true: notifications reach the
    /// person and every account's Claude Code is watched. Otherwise it names the gap.
    /// - reach: what macOS allows (nil before the first read).
    /// - unwatched: the names of the accounts whose Claude Code has Show limits and status off (its hooks are the only
    ///   way Keel sees "needs you"); empty names mean "Claude Code" with one account.
    /// - showsNames: two or more accounts (with one account no account name is shown).
    public static func needsYouCaption(reach: NoticeReach?, unwatched: [String], showsNames: Bool) -> String {
        switch reach {
        case .some(.off):
            return "Notifications are off for Keel, so it can't tell you. Turn them on in System Settings."
        case .some(.noBanners):
            return "Keel's notifications show no banner, so you see them only in Notification Center."
        case .some(.notAsked):
            return "macOS hasn't been asked yet. Allow notifications so Keel can tell you."
        case .some(.unavailable):
            return "This copy of Keel can't send notifications (it runs without its app)."
        case .some(.banners), .none:
            break
        }
        if !unwatched.isEmpty {
            if !showsNames {
                return "Keel can't see when Claude Code needs you: Show limits and status is off."
            }
            return "Keel can't see when Claude Code in \(list(unwatched)) needs you: Show limits and status is off there."
        }
        return "Right away, with a sound: a question, a permission prompt, or a session that stops for you."
    }

    // MARK: - Agents > notifications that can wait

    public static let laterTitle = "Other notifications"
    public static let laterCaption = "Finished turns, resets, quiet processes and updates come silently, at most one summary an hour. Off: only the ones above."
    public static let quietTitle = "Quiet hours"
    public static let quietFromLabel = "From"
    public static let quietUntilLabel = "Until"
    /// "2 waiting until 8 am" while Later notices are held, nil when none wait.
    public static func heldLine(count: Int, until hour: Int?) -> String? {
        guard count > 0 else { return nil }
        let what = count == 1 ? "1 notification waits" : "\(count) notifications wait"
        guard let hour = hour else { return what + " for the next summary." }
        return what + " until \(NoticeSchedule.hourText(hour))."
    }

    // MARK: - Usage limits

    public static let pauseAtTitle = "Pause agents at"
    public static let pauseOff = "Don\u{2019}t pause"
    public static let pauseAt90 = "At 90%"
    public static let pauseDifferent = "Different"

    /// The caption under "Pause agents at" for the choice that is on.
    public static func pauseCaption(off: Bool, different: Bool) -> String {
        if off { return "Agents run until Claude or Codex stops them at the limit." }
        if different { return "Pick a level for the 5-hour and the weekly limit. Agents finish their step and wait. Resume on the Now tab." }
        return "At 90% of the 5-hour or weekly limit, agents finish their step and wait. Resume on the Now tab."
    }

    /// "Watching Work and Personal", "Watching Claude Code and Codex", "Not watching anything yet".
    /// - claudeNames: the accounts whose Claude Code has the guard (Keel's pause check) in place.
    /// - codexOn: Codex has it too.
    /// - showsNames: two or more accounts; with one, Claude Code is named instead of its account.
    public static func watchLine(claudeNames: [String], codexOn: Bool, showsNames: Bool) -> String {
        var parts: [String] = []
        if !claudeNames.isEmpty { parts += showsNames ? claudeNames : ["Claude Code"] }
        if codexOn { parts.append("Codex") }
        return parts.isEmpty ? "Not watching anything yet" : "Watching " + list(parts)
    }

    public static let creditsTitle = "At 100%, pause instead of using paid credits"
    public static let creditsCaption = "If your plan can carry on past a limit on paid credits, agents pause there instead."

    // MARK: - Memory

    /// The same three words for both memory rows (ux-4 F10): "Off | Very tight | Getting tight".
    public static let memoryOff = "Off"
    public static let memoryVeryTight = "Very tight"
    public static let memoryGettingTight = "Getting tight"

    // MARK: - Mac

    /// Under Open at login while macOS waits for the person (the switch shows on: it is what they asked for).
    public static let loginApprovalCaption = "Waiting for you to allow Keel in System Settings > Login Items."

    // MARK: - Codex

    /// The one Codex step, said once (ux-4 F7): it covers the permission prompts and the pause.
    public static let codexTrustHint = "If Codex still asks in its terminal or does not pause: in a Codex session, type /hooks and choose Trust for Keel."

    // MARK: - Helpers

    /// "A", "A and B", "A, B and C".
    public static func list(_ items: [String]) -> String {
        switch items.count {
        case 0: return ""
        case 1: return items[items.startIndex]
        default: return items.dropLast().joined(separator: ", ") + " and " + (items.last ?? "")
        }
    }
}
