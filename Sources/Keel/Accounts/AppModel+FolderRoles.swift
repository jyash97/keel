// AppModel+FolderRoles.swift
// Layer: Features. "Who is this Claude folder" and "is there more than one account", asked the same way by every
// screen. One login is one account: a folder that is part of an account (Config.linkedFolders) belongs to it in the
// switcher, the menu bar, the Now tab, Memory, Skills and the pauses, exactly like the account's own folder. The rule
// itself is KeelCore's `FolderRoles` (pure, tested); this file only feeds it the config.
//
// No account UI until a second account: while there is one account, Keel shows no header pill, no dropdown, no
// "Account" or "Open terminal as" menus, no terminals switch, no colour dot and no account names in card titles.
// Every view asks `showsAccountUI` instead of counting accounts itself.
//
// For a React/TypeScript reader: selectors over the `accounts` slice, used by every screen.
import Foundation
import KeelCore

extension AppModel {

    /// What a Claude folder is to Keel: an account's own folder, part of an account, ignored, or not chosen yet. An
    /// empty folder is ~/.claude (a session started without CLAUDE_CONFIG_DIR).
    func folderRole(_ dir: String) -> FolderRole {
        FolderRoles.role(of: dir, accounts: config.accounts, linked: config.linkedFolders,
                         ignored: config.ignoredFolders, defaultClaudeDir: paths.defaultClaudeDir)
    }

    /// The account a Claude folder's sessions and limits belong to: the account whose folder it is, or the account it is
    /// part of. nil for an ignored folder or one nobody chose for yet. Pass `session.configDir ?? ""` for a session.
    func owningAccount(ofClaudeFolder dir: String) -> Account? {
        folderRole(dir).owner
    }

    /// Every Claude folder of an account: its own first, then the folders that are part of it.
    func claudeFolders(of account: Account) -> [String] {
        FolderRoles.folders(of: account, accounts: config.accounts, linked: config.linkedFolders)
    }

    /// True once there are two accounts: only then does Keel show anything about accounts (the pill, the dropdown,
    /// the account menus, the terminals switch, the colour dots and account names on cards).
    var showsAccountUI: Bool { config.accounts.count > 1 }

    /// ~/.claude's account: always in the list (`AccountRules.ensuringDefault`), the one a folder of the same login is
    /// part of in the setup. nil only before the first launch built the list.
    var mainAccount: Account? { config.accounts.first { $0.isDefault } }

    /// The name a Claude folder is shown with: its account's name (own or part of), else the folder's own label.
    func folderDisplayName(_ dir: String) -> String {
        if let owner = owningAccount(ofClaudeFolder: dir) { return AccountText.displayName(owner) }
        let key = ProfileDiscovery.matchKey(dir)
        return profiles.first { ProfileDiscovery.matchKey($0.dir) == key }?.label
            ?? ProfileDiscovery.defaultLabel(forDir: ProfileDiscovery.normalize(dir), home: paths.home)
    }

    /// "Count <account> as part of <account>" offers: accounts signed in to one Claude login, as Claude Code (when it
    /// answered) or `.claude.json` says (`AccountRules.loginIdentities`).
    func partOfSuggestions() -> [AccountMerge] {
        let identities = AccountRules.loginIdentities(fileIdentities: accountIdentities, authStatuses: claudeAuthStates)
        return AccountRules.partOfSuggestions(groups: AccountRules.sharedLoginGroups(accounts: config.accounts,
                                                                                  identities: identities))
    }
}
