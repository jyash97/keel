// SetupNaming.swift
// Layer: Features (a helper of the view models, not a screen). The "Name this account" card of a Claude
// folder found on this Mac: whether it is open, all of its wording, and the taps that go with it.
//
// Keel suggests a name for a Claude Code + Codex setup it found ("Default", ".claude-work" gives "Work")
// and asks first: the card is one sentence with name chips, a field and Save / Cancel. Save adds the folder
// as an account with that name; no folder is created, moved or touched. The email Keel reads for the chips
// is used for the organisation chip and the "Last signed in as" line above the card, and is never saved.
//
// Drawn in one place: under the folder in "Other Claude folders" after "Separate account" (AccountsViewModel). An
// account that already exists is renamed in its open row in Settings. While there is one account the folder becomes
// the second, so the card asks for the current account's name too (adding the second account names both). In React
// terms: a small custom hook.
import Foundation
import KeelCore

struct SetupNaming {
    private let app: AppModel

    init(app: AppModel) {
        self.app = app
    }

    static let title = "Name this account"
    static let explanation = "Pick a name so you can tell your accounts apart. Nothing else changes."

    // MARK: - The card

    /// The card opened under a folder in "Found on this Mac" (nil unless "Add..." was pressed for it).
    func foundCard(forDir dir: String) -> NameSetupCardModel? {
        guard let info = app.namingFound, info.dir == dir else { return nil }
        let email = info.identity?.emailAddress
        let home = app.paths.home
        let listed = app.profiles.first(where: { $0.dir == info.dir })?.label ?? ""
        var automatic = AccountRules.cleanLabel(listed)
        if automatic.isEmpty {
            automatic = AccountRules.automaticLabel(claudeDir: info.dir, isDefault: info.dir == home + "/.claude")
        }
        // The second account names both.
        let only = app.accounts.count == 1 ? app.accounts.first : nil
        // Work, Personal, the organisation, the current name; a name another account already has is left
        // out (saving it would be refused).
        let chips = AccountRules.nameSuggestions(email: email, currentLabel: automatic)
            .filter { !AccountRules.labelIsTaken($0, accounts: app.accounts) }
        return NameSetupCardModel(
            key: "found:" + info.dir,
            title: SetupNaming.title,
            explanation: SetupNaming.explanation,
            chips: chips,
            prefill: AccountRules.uniqueLabel(automatic, accounts: app.accounts),
            saveLabel: "Save",
            dismissLabel: "Cancel",
            currentName: only.map { AccountText.displayName($0) },
            currentNameLabel: AccountText.currentNameOnCard)
    }

    // MARK: - Taps

    func requestFound(dir: String) { app.requestNameFoundProfile(dir: dir) }
    func saveFound(dir: String, name: String, currentName: String? = nil) {
        app.saveFoundName(dir: dir, name: name, currentName: currentName)
    }
    func cancelFound() { app.cancelFoundNaming() }
}
