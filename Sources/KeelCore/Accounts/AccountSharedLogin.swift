// AccountSharedLogin.swift
// Layer: KeelCore / Accounts (pure rules).
// Which Claude account each Keel account is really signed in to, for the shared-login warning ("Work and Default are
// signed in to the same Claude account") and the new-account card. The email in `.claude.json` says who signed in
// LAST, and it can outlive a logout or a new sign-in (anthropics/claude-code#23906), so a warning built on it alone
// can stay after the fix, or be missed. When Claude Code itself answered (`claude auth status`, held in memory only),
// its answer wins: signed out means no email, signed in with an email means that email. Otherwise the file stands.
import Foundation

extension AccountRules {

    /// The identities to group and show: `fileIdentities` (from `.claude.json`) corrected by `authStatuses` (from
    /// `claude auth status`, account id -> answer).
    ///   - Not signed in: no identity (a signed-out folder is never "the same account" as another).
    ///   - Signed in with an email: that email; the names from the file stay only when the file has the same email.
    ///   - Anything else (not asked, no email in the answer, a key in use): the file's identity, unchanged.
    public static func loginIdentities(fileIdentities: [String: ClaudeIdentity],
                                       authStatuses: [String: ClaudeAuthStatus]) -> [String: ClaudeIdentity] {
        var result = fileIdentities
        for (id, status) in authStatuses {
            if status.loggedIn == false {
                result.removeValue(forKey: id)
                continue
            }
            guard status.loggedIn == true, let email = status.email else { continue }
            let file = fileIdentities[id]
            let sameEmail = file?.emailAddress.map { $0.lowercased() == email.lowercased() } ?? false
            result[id] = ClaudeIdentity(emailAddress: email,
                                        displayName: sameEmail ? file?.displayName : nil,
                                        organizationName: sameEmail ? file?.organizationName : nil)
        }
        return result
    }

    /// The account `accountId` shares its Claude login with, for the new-account card: the account that keeps the login
    /// in its group (`sharedLoginFixTargets`: the default account, else the first), or the next one when `accountId` is
    /// that keeper. nil when it shares with nobody.
    public static func sharesLogin(accountId: String, groups: [[Account]]) -> Account? {
        guard let group = groups.first(where: { $0.contains { $0.id == accountId } }) else { return nil }
        let keeper = group.first(where: { $0.isDefault }) ?? group.first
        if let keeper = keeper, keeper.id != accountId { return keeper }
        return group.first { $0.id != accountId }
    }
}
