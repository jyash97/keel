// SetupNaming.swift
// Layer: Features (a helper of the view models, not a screen). The "Name this account" card:
// which card to show, all of its wording, and the taps that go with it.
//
// Keel used to name a Claude Code + Codex setup it found ("Default", ".claude-work" gives "Work")
// without asking. Now it asks: the card is one sentence with name chips, a field and Save / Later, and it
// saves through the existing rename path. Only the label changes. The id never changes, no folder is
// created, moved or touched. The email Keel already reads for the account list is used only for the
// organisation chip and is never saved or shown here.
//
// Two places show it: the card at the top of the Now tab (first run: NowViewModel) and the naming step of
// "Found on this Mac > Add" (AccountsViewModel). Renaming an account that already has a name happens in
// its open row in Settings, nowhere else. In React terms: a small custom hook shared by two screens.
import Foundation
import KeelCore

struct SetupNaming {
    private let app: AppModel

    init(app: AppModel) {
        self.app = app
    }

    /// For the account new terminals use now.
    static let title = "Name this account"
    /// For a folder found on this Mac (it is not "current").
    static let titleOther = "Name this account"
    static let explanation = "Pick a name so you can tell your accounts apart. Nothing else changes."

    // MARK: - Which card

    /// The card at the top of the Now tab: the first account that still carries a name Keel chose (the
    /// default account first, then the list order). "Later" hides every naming card until the next
    /// launch, so the next account's card does not appear the moment one is set aside. nil when there is
    /// none. At most one card at a time.
    func nowCard() -> NameSetupCardModel? {
        if !app.namingLater.isEmpty { return nil }
        if let account = app.accountsNeedingName.first { return accountCard(account) }
        return nil
    }

    /// The card opened under a folder in "Found on this Mac" (nil unless "Add..." was pressed for it).
    func foundCard(forDir dir: String) -> NameSetupCardModel? {
        guard let info = app.namingFound, info.dir == dir else { return nil }
        return foundCard(info)
    }

    // MARK: - Building a card

    private func accountCard(_ account: Account) -> NameSetupCardModel {
        let identity = app.accountIdentities[account.id]
        let email = identity?.emailAddress
        let chips = chipList(email: email, current: account.label, exceptId: account.id)
        let isActive = account.id == app.config.activeAccount?.id
        return NameSetupCardModel(
            key: account.id,
            title: isActive ? SetupNaming.title : SetupNaming.titleOther,
            explanation: SetupNaming.explanation,
            chips: chips,
            prefill: orgChip(email: email, among: chips),
            saveLabel: "Save",
            dismissLabel: "Later")
    }

    private func foundCard(_ info: FoundSetupInfo) -> NameSetupCardModel {
        let email = info.identity?.emailAddress
        let home = app.paths.home
        let listed = app.profiles.first(where: { $0.dir == info.dir })?.label ?? ""
        var automatic = AccountRules.cleanLabel(listed)
        if automatic.isEmpty {
            automatic = AccountRules.automaticLabel(claudeDir: info.dir, isDefault: info.dir == home + "/.claude")
        }
        let chips = chipList(email: email, current: automatic, exceptId: nil)
        return NameSetupCardModel(
            key: "found:" + info.dir,
            title: SetupNaming.titleOther,
            explanation: SetupNaming.explanation,
            chips: chips,
            prefill: AccountRules.uniqueLabel(automatic, accounts: app.accounts),
            saveLabel: "Save",
            dismissLabel: "Cancel")
    }

    /// The chips: Work, Personal, the organisation, the current name. A name another account already
    /// has is left out (saving it would be refused).
    private func chipList(email: String?, current: String, exceptId: String?) -> [String] {
        let all = AccountRules.nameSuggestions(email: email, currentLabel: current)
        return all.filter { !AccountRules.labelIsTaken($0, accounts: app.accounts, exceptId: exceptId) }
    }

    /// The field starts with the organisation chip when there is one (and it is still offered).
    private func orgChip(email: String?, among chips: [String]) -> String {
        guard let org = AccountRules.orgName(fromEmail: email) else { return "" }
        return chips.first(where: { $0.lowercased() == org.lowercased() }) ?? ""
    }

    // MARK: - Taps

    func save(accountId: String, name: String) { app.saveAccountName(accountId, name: name) }
    func later(accountId: String) { app.postponeAccountName(accountId) }
    func requestFound(dir: String) { app.requestNameFoundProfile(dir: dir) }
    func saveFound(dir: String, name: String) { app.saveFoundName(dir: dir, name: name) }
    func cancelFound() { app.cancelFoundNaming() }
}
