// FolderRoles.swift
// Layer: KeelCore / Accounts (pure rules: values in, values out; no files, no clock).
// ONE rule for "who is this Claude folder", so every screen agrees: the switcher, the menu bar, the Now tab, Memory,
// Skills, the limit pauses, Settings and the setup ask `FolderRoles.role` (through AppModel.folderRole and
// AppModel.owningAccount(ofClaudeFolder:) in the app) instead of each matching folders its own way.
//
//   account(A)   the folder is account A's own Claude folder
//   partOf(A)    the folder counts as account A ("Part of A": Config.linkedFolders), because the person said so. Keel
//                never decides this from a guess (the email in .claude.json, `claude auth status`): a guess only warns
//   ignored      the person chose Ignore (Config.ignoredFolders): Keel leaves it alone and counts it as no account
//   unchosen     nobody decided yet (Settings lists it under Other Claude folders)
//
// The order decides when two lists disagree (a hand-edited config.json): an account's own folder wins over a link, a
// link over Ignore. Folders are matched by `ProfileDiscovery.matchKey` ("/a//b/" is "/a/b"). An empty folder is
// ~/.claude (a Claude Code session started without CLAUDE_CONFIG_DIR).
//
// What the roles never do: create, move or touch a folder. A role is a line in Keel's own config.json.
import Foundation

/// What a Claude folder is to Keel. See the file header.
public enum FolderRole: Equatable {
    case account(Account)
    case partOf(Account)
    case ignored
    case unchosen

    /// The account the folder's sessions and limits belong to: its own, or the one it is part of. nil when ignored or
    /// not chosen.
    public var owner: Account? {
        switch self {
        case .account(let account), .partOf(let account): return account
        case .ignored, .unchosen: return nil
        }
    }

    /// The setup's and Settings' choice that gives this role; nil while nobody chose.
    public var choice: ClaudeFolderChoice? {
        switch self {
        case .account: return .separate
        case .partOf: return .partOf
        case .ignored: return .ignore
        case .unchosen: return nil
        }
    }
}

/// "Count Personal as part of Default": an account that is signed in to the same Claude login as another one, and the
/// account it would be part of.
public struct AccountMerge: Equatable {
    public var account: Account
    public var into: Account

    public init(account: Account, into: Account) {
        self.account = account
        self.into = into
    }
}

public enum FolderRoles {

    /// The folders of each account that has two or more (its own folder first, then the folders that are part of
    /// it: `folders(of:)`). The only grouping of Claude folders for usage, limits and pauses: a pause made from one
    /// folder's numbers holds the other folders of the same account, and never a folder of another account, even one
    /// that seems signed in to the same login (that is a warning in Settings, not data).
    public static func folderGroups(accounts: [Account], linked: [String: String]) -> [[String]] {
        accounts.map { folders(of: $0, accounts: accounts, linked: linked) }.filter { $0.count >= 2 }
    }

    /// The role of one Claude folder (see the file header). `defaultClaudeDir` is ~/.claude, what an empty folder means.
    public static func role(of dir: String, accounts: [Account], linked: [String: String], ignored: [String],
                            defaultClaudeDir: String) -> FolderRole {
        let clean = ProfileDiscovery.normalize(dir)
        let folder = clean.isEmpty ? defaultClaudeDir : clean
        let key = ProfileDiscovery.matchKey(folder)
        if let own = accounts.first(where: { ProfileDiscovery.matchKey($0.claudeDir) == key }) { return .account(own) }
        if let id = ClaudeFolderLinks.linkedAccountId(dir: folder, linked: linked),
           let target = accounts.first(where: { $0.id == id }) {
            return .partOf(target)
        }
        if ignored.contains(where: { ProfileDiscovery.matchKey($0) == key }) { return .ignored }
        return .unchosen
    }

    /// Every Claude folder of an account: its own first, then the folders that are part of it (sorted, each once,
    /// without a trailing slash). A linked folder that is an account itself is left out (the account wins).
    public static func folders(of account: Account, accounts: [Account], linked: [String: String]) -> [String] {
        var result = [ProfileDiscovery.normalize(account.claudeDir)]
        var keys: Set<String> = [ProfileDiscovery.matchKey(account.claudeDir)]
        let accountKeys = Set(accounts.map { ProfileDiscovery.matchKey($0.claudeDir) })
        for (folder, id) in linked.sorted(by: { $0.key < $1.key }) where id == account.id {
            let key = ProfileDiscovery.matchKey(folder)
            guard !accountKeys.contains(key), keys.insert(key).inserted else { continue }
            result.append(ProfileDiscovery.normalize(folder))
        }
        return result
    }

    /// Both lists after one choice for `dir`: "Part of" links it to `accountId`, "Ignore" adds it to the ignored list,
    /// and each choice takes the folder out of the other list (every spelling of it). "Separate account" only takes it
    /// out of both (the account itself is added by the caller).
    public static func applying(_ choice: ClaudeFolderChoice, dir: String, accountId: String,
                                linked: [String: String], ignored: [String]) -> (linked: [String: String], ignored: [String]) {
        let key = ProfileDiscovery.matchKey(dir)
        let links = ClaudeFolderLinks.applying(choice, dir: dir, accountId: accountId, to: linked)
        var rest = ignored.filter { ProfileDiscovery.matchKey($0) != key }
        if choice == .ignore {
            let clean = ProfileDiscovery.normalize(dir)
            if !clean.isEmpty { rest.append(clean) }
        }
        return (links, rest)
    }
}

extension AccountRules {

    // MARK: - One login, one account

    /// The accounts to offer "Count <account> as part of <into>" for: in each group of accounts that seem signed in to
    /// one Claude login (`sharedLoginGroups`, a guess), every account but the one that keeps the login (~/.claude's
    /// account when it is in the group, else the first). ~/.claude's account is never offered: it is always an account.
    /// Only an offer: nothing is grouped until the person confirms it.
    public static func partOfSuggestions(groups: [[Account]]) -> [AccountMerge] {
        var result: [AccountMerge] = []
        for group in groups where group.count >= 2 {
            guard let keeper = group.first(where: { $0.isDefault }) ?? group.first else { continue }
            for account in group where account.id != keeper.id && !account.isDefault {
                result.append(AccountMerge(account: account, into: keeper))
            }
        }
        return result
    }

    // MARK: - ~/.claude is always an account

    /// The list with ~/.claude's account in it, or nil when it already is (or the list is empty: the first launch
    /// builds it). Keel 1.0.0 and older let it be removed; the rule now is that it always stays, so at launch an account
    /// whose folder is ~/.claude is marked as it, or a new one is put first. No folder is touched.
    public static func ensuringDefault(accounts: [Account], home: String,
                                       codexFolderExists: (String) -> Bool) -> [Account]? {
        guard !accounts.isEmpty, !accounts.contains(where: { $0.isDefault }) else { return nil }
        let defaultKey = ProfileDiscovery.matchKey(home + "/.claude")
        var list = accounts
        if let index = list.firstIndex(where: { ProfileDiscovery.matchKey($0.claudeDir) == defaultKey }) {
            list[index].isDefault = true
            return list
        }
        guard var main = migrate(profiles: [], home: home, codexFolderExists: codexFolderExists).first else { return nil }
        main.id = uniqueId(main.id, existing: Set(list.map { $0.id }))
        main.label = uniqueLabel(main.label, accounts: list)
        main.colorIndex = nextColorIndex(accounts: list)
        list.insert(main, at: 0)
        return list
    }

    // MARK: - ~/.claude named from its login

    /// The names Keel gives ~/.claude's account by itself: "Default" (Keel 1.0 and the first moments of a launch),
    /// "Personal" and "Claude". Only these are ever renamed by Keel; any other name is the person's.
    public static let generatedDefaultNames = ["Default", "Personal", "Claude"]

    /// What ~/.claude's account is called when nothing better is known (the word "Default" never shows).
    public static let fallbackDefaultName = "Personal"

    /// The organisation a Claude login belongs to, as a name: `organizationName` from `.claude.json` when it names a
    /// real organisation, else the one in the email's domain (`orgName(fromEmail:)`). nil for a personal login: Claude
    /// names a personal account's organisation after its owner ("me@x.com's Organization"), and a personal mail domain
    /// says nothing either.
    public static func loginName(identity: ClaudeIdentity?) -> String? {
        guard let identity = identity else { return nil }
        if let raw = identity.organizationName {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = trimmed.lowercased()
            let ownersOrganization = lower.hasSuffix("organization")
                && (lower.contains("'s ") || lower.contains("\u{2019}s "))
            let clean = cleanLabel(trimmed)
            if !clean.isEmpty && !trimmed.contains("@") && !ownersOrganization
                && !generatedDefaultNames.contains(where: { $0.lowercased() == clean.lowercased() }) {
                return clean
            }
        }
        return orgName(fromEmail: identity.emailAddress)
    }

    /// The name ~/.claude's account should get from its login, or nil to leave its name alone. Only while Keel chose
    /// the name: the account is not in `confirmed` (names the person typed or picked) and is still called one of
    /// `generatedDefaultNames`. The login's organisation first, else "Personal", else "Claude"; a name another account
    /// has is skipped (so an upgrader's "Personal" account never gets a twin).
    public static func loginRename(for account: Account, identity: ClaudeIdentity?, accounts: [Account],
                                   confirmed: [String]) -> String? {
        guard account.isDefault, !confirmed.contains(account.id), generatedDefaultNames.contains(account.label)
        else { return nil }
        var candidates: [String] = []
        if let name = loginName(identity: identity) { candidates.append(name) }
        for name in [fallbackDefaultName, "Claude"] where !candidates.contains(name) { candidates.append(name) }
        let others = accounts.filter { $0.id != account.id }
        let first = candidates.first ?? fallbackDefaultName
        let pick = candidates.first(where: { !labelIsTaken($0, accounts: others) })
            ?? uniqueLabel(first, accounts: others)
        return pick == account.label ? nil : pick
    }
}
