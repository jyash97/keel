// SignInText.swift
// Layer: KeelCore / Accounts (pure rules and words: values in, words out).
// The "not signed in" lines outside Settings: the top of an account card on the Now tab, the folded "Other accounts"
// line, the warn line of a row in the account dropdown and the menu bar tooltip. Owner: "If a Personal account hasn't
// logged in to Claude or anything, show on the screen itself that you are not logged in."
//
// Keel says "not signed in" only when it KNOWS (`SignInRules`), from what it already reads, never from a guess:
//   - Claude Code's own answer (`claude auth status`, ClaudeAuthStatus.swift) said "not logged in", and nothing changed
//     for the account since (a sign-in terminal, a new email in `.claude.json`); or
//   - the `.claude.json` Claude Code reads for the account does not exist (Claude Code was never run there, so nothing
//     was signed in there), on a Claude Code that keeps a separate sign-in per folder (2.1.88 or later).
// And never while a credential variable or an apiKeyHelper applies to the account (AccountEnvironmentScan.swift):
// Claude Code may use that instead of a sign-in ("or anything"), so Keel cannot tell and says nothing. Keel does not
// know that before its environment scan has run, so until then it says nothing either.
// Codex: `codex login status` said "Not logged in" for the account's own Codex folder (CodexLoginStatus.swift). Keel
// never opens auth.json; that answer needs Codex on the Mac, so a Mac without Codex never gets a Codex line.
// Nothing here runs a program or reads a file: the app passes what it already has.
import Foundation

public enum SignInRules {

    /// True only when Keel knows the account's Claude folder has no login. False when it is signed in AND when Keel
    /// cannot tell: Keel never guesses "not signed in".
    /// - answer: what `claude auth status` said for the account (nil: not asked, or not understood).
    /// - answerIsCurrent: false when something changed for the account after that answer (a Keel sign-in terminal, a
    ///   new email in `.claude.json`): the answer may be old, so it does not count.
    /// - loginFileExists: whether any `.claude.json` Claude Code may read for the account exists (`loginFiles`); nil
    ///   while Keel has not looked.
    /// - versionOutput: `claude --version` (nil: not read yet, or Claude Code not found).
    /// - keyInUse: a credential variable or an apiKeyHelper applies to the account (`keyInUse(_:accountId:)`); nil
    ///   while the environment scan has not run. Either way Keel cannot tell, so false.
    public static func claudeSignedOut(answer: ClaudeAuthStatus?, answerIsCurrent: Bool, loginFileExists: Bool?,
                                       versionOutput: String?, keyInUse: Bool?) -> Bool {
        guard keyInUse == false else { return false }
        if answerIsCurrent, let loggedIn = answer?.loggedIn { return !loggedIn }
        // No `.claude.json`: nothing was ever signed in there. Only on a Claude Code that keeps one sign-in per folder;
        // an older one shares the default folder's sign-in with every folder, and an unknown version proves nothing.
        guard loginFileExists == false, let output = versionOutput,
              let version = ClaudeLoginRules.parseVersion(output) else { return false }
        return ClaudeLoginRules.isAtLeast(version, ClaudeLoginRules.minimumVersion)
    }

    /// True when the account's own Codex folder is known to have no sign-in: `codex login status` said "Not logged in".
    /// An account without a Codex folder of its own (none, or one it shares with another account, whose sign-in it is)
    /// never says so: that sign-in is not its to fix.
    public static func codexSignedOut(_ state: CodexLoginState?, hasOwnFolder: Bool) -> Bool {
        hasOwnFolder && state == .notLoggedIn
    }

    /// True when a credential variable (every account) or an apiKeyHelper of this account was found.
    public static func keyInUse(_ overrides: [CredentialOverride], accountId: String) -> Bool {
        overrides.contains { $0.accountId == nil || $0.accountId == accountId }
    }

    /// Every `.claude.json` Claude Code may read for an account: the one its environment names
    /// (`ClaudeLoginRules.loginFile`) and the ones Keel reads the email from (`AccountIdentityReader.candidatePaths`).
    /// "No login file" means none of them exists. Existence only: Keel looks at no other file of the folder.
    public static func loginFiles(for account: Account, home: String, keepDefaultConfigDir: String?) -> [String] {
        let env = AccountRules.environment(for: account, home: home, keepDefaultConfigDir: keepDefaultConfigDir)
        var paths = [ClaudeLoginRules.loginFile(environment: env, home: home)]
        for path in AccountIdentityReader.candidatePaths(claudeDir: account.claudeDir, isDefault: account.isDefault,
                                                         home: home) where !paths.contains(path) {
            paths.append(path)
        }
        return paths
    }
}

public enum SignInText {

    /// The button next to each line (the word Settings uses next to "Not signed in").
    public static let button = AccountText.signInButton

    /// The top of a Claude card on the Now tab. `account` is the account's name, nil with one account:
    /// "Personal isn't signed in to Claude yet." / "Claude isn't signed in yet."
    public static func claudeCard(account: String?) -> String {
        guard let name = account, !name.isEmpty else { return "Claude isn't signed in yet." }
        return "\(name) isn't signed in to Claude yet."
    }

    /// The top of a Codex card: "Codex isn't signed in for Personal yet." / "Codex isn't signed in yet."
    public static func codexCard(account: String?) -> String {
        guard let name = account, !name.isEmpty else { return "Codex isn't signed in yet." }
        return "Codex isn't signed in for \(name) yet."
    }

    /// What the card shows: the sign-in line wins over the usage hint ("Keel can't see Personal's usage yet...",
    /// "Limits appear after Claude's next reply.", a status line problem), because no usage can arrive before a
    /// sign-in. One line, never both.
    public static func cardLines(signIn: String?, hint: String?) -> (signIn: String?, hint: String?) {
        if let line = signIn { return (line, nil) }
        return (nil, hint)
    }

    /// The words a folded "Other accounts" line ends with: "Claude · Personal · not signed in".
    public static let foldedShort = "not signed in"

    /// The warn line of an account dropdown row. The same words as the row's status line (`AccountText.statusLine`).
    public static let claudeRow = "Claude not signed in"
    public static let codexRow = "Codex not signed in"

    /// What a Sign in button tells VoiceOver and the tooltip: "Sign in to Claude as Personal", or "Sign in to Claude"
    /// with one account (`label` nil).
    public static func rowHelp(label: String?, codex: Bool) -> String {
        let tool = codex ? "Codex" : "Claude"
        guard let name = label, !name.isEmpty else { return "Sign in to \(tool)" }
        return "Sign in to \(tool) as \(name)"
    }

    /// A dropdown row's quiet status line without the parts its warn line says ("Claude not signed in · Codex signed
    /// in · Limits on" becomes "Codex signed in · Limits on"). For Claude both words go, so the quiet line can never
    /// contradict the warn line. Empty when nothing is left.
    public static func statusWithoutSignIn(_ line: String, claude: Bool, codex: Bool) -> String {
        let separator = " \u{00B7} "
        var dropped: Set<String> = []
        if claude { dropped.formUnion([claudeRow, "Claude signed in"]) }
        if codex { dropped.formUnion([codexRow, "Codex signed in"]) }
        let parts = line.components(separatedBy: separator).filter { !dropped.contains($0) }
        return parts.joined(separator: separator)
    }

    /// The menu bar tooltip while the account in use has no Claude login, instead of "No limits yet...":
    /// "Claude isn't signed in for Personal" / "Claude isn't signed in yet" (one account).
    public static func menuBarLine(account: String?) -> String {
        guard let name = account, !name.isEmpty else { return "Claude isn't signed in yet" }
        return "Claude isn't signed in for \(name)"
    }
}
