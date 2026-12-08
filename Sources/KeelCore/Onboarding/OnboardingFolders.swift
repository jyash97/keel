// OnboardingFolders.swift
// Layer: KeelCore / Onboarding / rules (pure: no IO, no clock).
// The folders step of the setup: when Keel finds Claude folders besides ~/.claude (~/.claude-personal, or a
// CLAUDE_CONFIG_DIR seen in a running process), or there are accounts besides ~/.claude's, it asks how to use each one
// before the plan screen:
//
//   Separate account   the folder becomes a Keel account with its own name and its own limits
//   Part of <account>  no account of its own: Keel counts the folder as part of that account (one card, one set of
//                      limits). One Claude login is one account in Keel.
//   Ignore             Keel leaves it alone (`Config.ignoredFolders`; it stays listed under Settings > Accounts)
//
// An account that is already in Keel's list gets the same three choices, for what it is now: Separate account (it
// stays as it is, the choice ticked at first), Part of <account> (the "Count X as part of Y" of Settings: ticked at
// first only when Keel thinks the two share a Claude login, with the reason on the row) and Ignore (it leaves Keel's
// list, as Settings' Remove). Those two are applied on Continue behind one confirm card (`accountChanges`); the folder is
// never touched.
//
// ~/.claude is always an account (named from its login, "Always kept") and has no choice. Settings > Accounts > Other
// Claude folders offers the same three choices later (`ClaudeFolderChoice`, `ClaudeFolderLinks`, FolderRoles.swift). A
// choice never creates, moves or touches a folder: "Separate account" adds a line to Keel's account list, "Part of"
// adds one entry to `Config.linkedFolders`, "Ignore" one entry to `Config.ignoredFolders`.
//
// Why this step exists: a friend had ~/.claude and ~/.claude-personal signed in to the SAME Claude login and Keel
// showed two accounts with the same limits. Who a folder is signed in to decides the choice Keel ticks at first
// (`defaultChoice`); the person can change every row.
import Foundation

// MARK: - The three choices

/// How Keel uses a Claude folder that is not ~/.claude. The raw value is the id of the choice's segment ("same" is
/// kept from the time this choice was "Same as Default", so a segment id never changes meaning).
public enum ClaudeFolderChoice: String, CaseIterable, Equatable, Hashable {
    case separate
    /// Part of an account: the folder counts as that account (Config.linkedFolders). In the setup the account is
    /// ~/.claude's; in Settings it can be any account (the one signed in to the same Claude login).
    case partOf = "same"
    case ignore
}

// MARK: - What Keel knows about a folder's login

/// Who a folder is signed in to, as far as Keel can tell: `claude auth status` (signed in or not) with the email in
/// the folder's `.claude.json` (who). Memory only, while the setup is open.
public enum OnboardingFolderLogin: Equatable {
    /// Being checked (`claude auth status` can take a few seconds). The step never waits for it.
    case checking
    /// Signed in. `email` is nil when Keel does not know as whom (an API key, a token, no email in `.claude.json`).
    case signedIn(email: String?)
    case notSignedIn
    /// Claude Code is not installed, did not answer in time, or said nothing Keel understands.
    case unknown

    /// The email, cleaned, when Keel knows it.
    public var email: String? {
        guard case .signedIn(let email) = self else { return nil }
        let clean = email?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return clean.isEmpty ? nil : clean
    }
}

/// The folder the person's own shell files set CLAUDE_CONFIG_DIR to (any folder, not only ~/.claude).
public struct OnboardingShellFolder: Equatable {
    /// The file that sets it, as shown: "~/.zshrc".
    public var source: String
    /// The folder, with "~" expanded and no trailing slash.
    public var dir: String

    public init(source: String, dir: String) {
        self.source = source
        self.dir = dir
    }
}

/// One row of the folders step.
public struct OnboardingFolder: Equatable, Identifiable {
    public var dir: String
    /// "Default", "Personal".
    public var label: String
    /// ~/.claude: always the Default account, no choice.
    public var isDefault: Bool
    /// Already a Keel account (added earlier, in Settings or on an older Keel): its choices are about what it is now
    /// (stays, counted as part of another account, or taken off Keel's list).
    public var isAccount: Bool
    /// Claude Code sessions running in it now.
    public var sessions: Int

    public var id: String { dir }

    public init(dir: String, label: String, isDefault: Bool = false, isAccount: Bool = false, sessions: Int = 0) {
        self.dir = dir
        self.label = label
        self.isDefault = isDefault
        self.isAccount = isAccount
        self.sessions = sessions
    }

    /// The person picks how Keel uses it: every row but ~/.claude's.
    public var hasChoice: Bool { !isDefault }

    /// A folder Keel found that is not an account: its choice adds it, links it or leaves it alone.
    public var isFound: Bool { !isDefault && !isAccount }
}

/// One account's row on the folders step (an account besides ~/.claude's): what is chosen, the account "Part of" means,
/// and why Keel ticked "Part of" at first.
public struct OnboardingAccountRow: Equatable {
    public var account: Account
    public var choice: ClaudeFolderChoice
    /// The account "Part of" counts it as: the one Keel thinks shares its login, else ~/.claude's. nil only before the
    /// first launch built the list (then "Part of" is not applied).
    public var into: Account?
    /// "Signed in as the same login as Work" when Keel thinks it shares a login with `into` (shown whatever is chosen).
    public var reason: String?

    public init(account: Account, choice: ClaudeFolderChoice, into: Account?, reason: String?) {
        self.account = account
        self.choice = choice
        self.into = into
        self.reason = reason
    }
}

/// What Continue on the folders step does to an account, after its confirm card.
public struct OnboardingAccountChange: Equatable {
    public enum Kind: Equatable {
        /// Counted as part of the account with this id (Settings' "Count X as part of Y").
        case partOf(intoId: String)
        /// Taken off Keel's list (Settings' Remove); its folder is then Ignored.
        case remove
    }

    public var account: Account
    public var kind: Kind

    public init(account: Account, kind: Kind) {
        self.account = account
        self.kind = kind
    }
}

// MARK: - The rules

public enum OnboardingFolders {

    // MARK: Words

    public static let title = "Keel found more Claude folders"
    /// The title when every other Claude folder is an account already (no new folder to add).
    public static let accountsTitle = "Your Claude folders"
    public static let subtitle = "Pick how Keel uses each one. One Claude login is one account. No folder is moved or deleted."
    public static let continueWord = "Continue"

    /// The step's title: "Keel found more Claude folders" while a folder Keel found is not an account yet, else "Your
    /// Claude folders".
    public static func stepTitle(for folders: [OnboardingFolder]) -> String {
        folders.contains { $0.isFound } ? title : accountsTitle
    }

    /// Why an account's row starts as "Part of <into>": Keel thinks it is signed in to the same login.
    public static func sameLoginLine(as into: String) -> String { "Signed in as the same login as \(into)" }

    /// The Default row (and, when only ~/.claude exists, a small block on screen 1).
    public static func defaultFoundLine(path: String) -> String { "Keel found your Claude Code folder: \(path)" }
    /// The Default row when ~/.claude does not exist yet (Claude Code makes it on first use).
    public static func defaultNotYetLine(path: String) -> String { "Claude Code\u{2019}s own folder: \(path)" }
    /// Why the Default row has no choice: ~/.claude is permanent in Keel, and Keel never moves or deletes what the person
    /// made in it (Remove is not offered for it anywhere). The one sentence every screen uses (`AccountText.alwaysKeptLine`).
    public static let defaultStaysLine = AccountText.alwaysKeptLine
    /// The row of the folder the person's shell sets CLAUDE_CONFIG_DIR to.
    public static func shellUsesLine(source: String) -> String {
        "Your terminals use this folder today (CLAUDE_CONFIG_DIR in \(source))."
    }
    /// The row of a folder whose name looks like a copy (`looksLikeCopy`).
    public static let looksLikeCopyLine = "Looks like a copy or a backup, so Keel leaves it alone unless you choose otherwise."

    public static let checkingWord = "Checking\u{2026}"
    public static let signedInWord = "Signed in"
    /// Said plainly, so a folder with no sign-in is clear on the row itself (OnboardingSignIn.swift).
    public static let notSignedInWord = OnboardingSignIn.claudeNotSignedIn
    public static let couldNotCheckWord = "Couldn\u{2019}t check"

    /// "Checking...", "Signed in as me@work.com", "Signed in", "Not signed in to Claude yet", "Couldn't check".
    public static func loginLine(_ login: OnboardingFolderLogin) -> String {
        switch login {
        case .checking: return checkingWord
        case .signedIn:
            if let email = login.email { return "Signed in as \(email)" }
            return signedInWord
        case .notSignedIn: return notSignedInWord
        case .unknown: return couldNotCheckWord
        }
    }

    /// "No sessions running", "1 session running", "3 sessions running".
    public static func sessionsLine(_ count: Int) -> String {
        if count <= 0 { return "No sessions running" }
        return "\(count) session\(count == 1 ? "" : "s") running"
    }

    /// A segment's words. A long account name is cut so the three segments fit the panel's width.
    /// - defaultLabel: the account a "Part of" folder counts as.
    public static func choiceTitle(_ choice: ClaudeFolderChoice, defaultLabel: String) -> String {
        switch choice {
        case .separate: return "Separate account"
        case .partOf: return "Part of \(shortName(defaultLabel))"
        case .ignore: return "Ignore"
        }
    }

    /// The quiet line under the segments: what the chosen one means.
    /// - inSettings: Settings has no "later in Settings" to point at.
    public static func choiceCaption(_ choice: ClaudeFolderChoice, label: String, defaultLabel: String,
                                     inSettings: Bool = false) -> String {
        switch choice {
        case .separate: return "\(label) becomes its own account in Keel, with its own limits."
        case .partOf: return "Keel counts \(label) as part of \(defaultLabel): one account, one set of limits."
        case .ignore:
            return inSettings ? "Keel leaves \(label) alone." : "Keel leaves \(label) alone. You can choose later in Settings > Accounts."
        }
    }

    /// The quiet line under an account's segments: what the chosen one does to Keel's list.
    public static func accountCaption(_ choice: ClaudeFolderChoice, label: String, into: String) -> String {
        switch choice {
        case .separate: return "\(label) stays its own account, with its own limits."
        case .partOf: return "Keel counts \(label) as part of \(into): one account, one set of limits. You confirm it next."
        case .ignore: return "Keel takes \(label) off its list. No folder or sign-in is deleted. You confirm it next."
        }
    }

    /// The line under a folder in Settings nobody has chosen for yet (no segment is selected).
    public static let notChosenCaption = "Not chosen yet. Nothing changes until you pick one."

    /// The toast after a choice made in Settings (a separate account has its own "Added ... to Keel.").
    public static func choiceToast(_ choice: ClaudeFolderChoice, label: String, defaultLabel: String) -> String? {
        switch choice {
        case .separate: return nil
        case .partOf: return "Keel now counts \(label) as part of \(defaultLabel)."
        case .ignore: return "Keel leaves \(label) alone."
        }
    }

    /// At most 12 characters of a name, then "...".
    static func shortName(_ label: String) -> String {
        let clean = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count > 12 else { return clean }
        return String(clean.prefix(11)).trimmingCharacters(in: .whitespaces) + "\u{2026}"
    }

    // MARK: When the step shows

    /// The step shows while some row has a choice: a Claude folder besides ~/.claude, found or already an account.
    /// With only ~/.claude there is nothing to ask (screen 1 names it instead). This is the step's rule in
    /// `SetupSteps.applies` (`SetupStepFacts.hasFoldersToChoose`).
    public static func showsStep(_ folders: [OnboardingFolder]) -> Bool {
        folders.contains { $0.hasChoice }
    }

    // MARK: Who a folder is signed in to

    /// Puts together what Keel read. `authLoggedIn` is `claude auth status` (nil: not asked, not installed, timed out
    /// or not understood); `email` is the one in the folder's `.claude.json`; `hasLogin` is
    /// `AccountIdentityReader.hasLogin` (false: the file was read whole and holds no login).
    /// Claude Code's own answer wins: a stale email after a logout must not count as signed in. Without an answer the
    /// email stands in, as it does in Settings.
    public static func login(authLoggedIn: Bool?, email: String?, hasLogin: Bool?) -> OnboardingFolderLogin {
        let clean = email?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let known: String? = clean.isEmpty ? nil : clean
        if authLoggedIn == false { return .notSignedIn }
        if authLoggedIn == true { return .signedIn(email: known) }
        if let known = known { return .signedIn(email: known) }
        if hasLogin == false { return .notSignedIn }
        return .unknown
    }

    /// True when both are signed in and Keel knows both emails and they are the same (case does not matter).
    /// nil when Keel cannot tell.
    public static func sameLogin(_ folder: OnboardingFolderLogin, _ defaultLogin: OnboardingFolderLogin) -> Bool? {
        guard let a = folder.email, let b = defaultLogin.email else { return nil }
        return a.lowercased() == b.lowercased()
    }

    /// True when the setup may run `claude auth status` for a folder (it never has to: the email in `.claude.json`
    /// stands in, see `login`). Only on a Claude Code known to be 2.1.317 or later (`ClaudeLoginRules.timedChecksAllowed`,
    /// the rule of the checks Keel runs on its own in Settings: older versions could exit before a slow token refresh
    /// was saved, which signed the folder out), and never while a Claude Code session runs in that folder (it may be
    /// refreshing the same sign-in). The setup opens by itself at the first launch, often with agents running, so it
    /// keeps the same promise as Settings: Keel's own check never signs anyone out.
    public static func mayAskClaude(versionOutput: String?, sessionsRunning: Int) -> Bool {
        sessionsRunning <= 0 && ClaudeLoginRules.timedChecksAllowed(versionOutput: versionOutput)
    }

    // MARK: The choice ticked at first

    /// The choice a row starts with. It decides only until the person picks one (`OnboardingFlowState.folderChoice`).
    ///
    /// - Already linked ("Part of" chosen before): stays "Part of" (a replay never changes a choice by itself).
    /// - A replay, not linked: "Ignore", what it is now. A replay never adds an account by itself.
    /// - The folder the person's own shell sets CLAUDE_CONFIG_DIR to (`usedByShell`): "Separate account". Their
    ///   terminals work in it today (its CLAUDE.md, skills, MCP servers and sign-in), so it must be an account Keel
    ///   can switch to, or that work would look lost once new terminals follow Keel's account. It is never made the
    ///   account in use by itself: switching stays the person's choice.
    /// - A name that looks like a copy (`looksLikeCopy`: ~/.claude-backup, ~/.claude-old ...): "Ignore". Keel must not
    ///   put its status line and hooks into the person's own backup, whatever its login.
    /// - Signed in to the SAME login as ~/.claude: "Part of" ~/.claude's account. This is the friend's case: two folders, one
    ///   login, one set of limits. Two accounts would show the same numbers twice and look like two allowances.
    /// - Signed in to a DIFFERENT login than ~/.claude (both emails known and different, or ~/.claude is known to be
    ///   signed out while this folder is signed in): "Separate account". Its limits are its own, so folding it into
    ///   Default would mix two logins' numbers.
    /// - Anything Keel cannot tell (still checking, not signed in, couldn't check, signed in without an email, or
    ///   ~/.claude's login unknown): "Ignore". Nothing is created on a guess: an ignored folder can be made an account
    ///   or linked later in Settings, while a wrong account or a wrong link would show wrong limits until noticed.
    ///   While the check runs the row says "Checking..." and the tick moves once the answer is in, unless the person
    ///   has already picked.
    public static func defaultChoice(login: OnboardingFolderLogin, defaultLogin: OnboardingFolderLogin,
                                     linked: Bool, isReplay: Bool, usedByShell: Bool = false,
                                     looksLikeCopy: Bool = false) -> ClaudeFolderChoice {
        if linked { return .partOf }
        if isReplay { return .ignore }
        if usedByShell { return .separate }
        if looksLikeCopy { return .ignore }
        if let same = sameLogin(login, defaultLogin) { return same ? .partOf : .separate }
        if login.email != nil && defaultLogin == .notSignedIn { return .separate }
        return .ignore
    }

    // MARK: Accounts on the step

    /// The choice an account's row starts with: what it is now (Separate account), or "Part of" when Keel thinks it
    /// shares a login with another account. A guess only ticks it: nothing changes until the person confirms the card.
    public static func accountDefaultChoice(sharesLogin: Bool) -> ClaudeFolderChoice {
        sharesLogin ? .partOf : .separate
    }

    /// The rows of the accounts besides ~/.claude's, in the order of Keel's list. `merges` are Keel's guesses of one
    /// login (`AccountRules.partOfSuggestions`); `picks` what the person chose (keyed by the account's folder as listed).
    /// "Part of" means the account it shares a login with, else ~/.claude's account (`main`).
    public static func accountRows(accounts: [Account], merges: [AccountMerge],
                                   picks: [String: ClaudeFolderChoice]) -> [OnboardingAccountRow] {
        let main = accounts.first { $0.isDefault }
        return accounts.filter { !$0.isDefault }.map { account -> OnboardingAccountRow in
            let merge = merges.first { $0.account.id == account.id }
            let into = merge?.into ?? main
            var choice = picks[account.claudeDir] ?? accountDefaultChoice(sharesLogin: merge != nil)
            if choice == .partOf && into == nil { choice = .separate }
            return OnboardingAccountRow(account: account, choice: choice, into: into,
                                        reason: merge.map { sameLoginLine(as: AccountText.displayName($0.into)) })
        }
    }

    /// What Continue does to the accounts, in this order: first every "Part of" (into the account that keeps the
    /// login, following a chain such as B part of A part of ~/.claude's account to its end), then every "Ignore" (taken
    /// off Keel's list). A "Part of" whose account is itself being taken off the list is left out (that account stays as
    /// it is rather than land somewhere the person did not pick). ~/.claude's account is never changed.
    public static func accountChanges(_ rows: [OnboardingAccountRow]) -> [OnboardingAccountChange] {
        var partOf: [String: String] = [:]
        var removed = Set<String>()
        for row in rows where !row.account.isDefault {
            switch row.choice {
            case .partOf:
                if let into = row.into, into.id != row.account.id { partOf[row.account.id] = into.id }
            case .ignore:
                removed.insert(row.account.id)
            case .separate:
                break
            }
        }
        func end(of id: String) -> String {
            var current = id
            var steps = 0
            while let next = partOf[current], steps <= partOf.count {
                current = next
                steps += 1
            }
            return current
        }
        var changes: [OnboardingAccountChange] = []
        for row in rows {
            guard let first = partOf[row.account.id] else { continue }
            let target = end(of: first)
            if removed.contains(target) || target == row.account.id { continue }
            changes.append(OnboardingAccountChange(account: row.account, kind: .partOf(intoId: target)))
        }
        for row in rows where removed.contains(row.account.id) {
            changes.append(OnboardingAccountChange(account: row.account, kind: .remove))
        }
        return changes
    }

    // MARK: The card for the account changes

    /// The title of the card that lists several account changes (one change uses its own card's words).
    public static func accountChangesTitle(count: Int) -> String {
        "Change \(count) accounts in Keel\u{2019}s list?"
    }

    public static let accountChangesMessage = "This only changes Keel\u{2019}s list. No folder or sign-in is moved or deleted."
    public static let accountChangesConfirm = "Change"

    /// One line per change on that card.
    public static func accountChangeLine(label: String, into: String?) -> String {
        if let into = into { return "Count \(label) as part of \(into): its sessions and limits show under \(into)." }
        return "Remove \(label) from Keel\u{2019}s list. Its folder stays."
    }
}

extension OnboardingFolders {

    /// The words in a folder's name that mark a copy the person made by hand.
    static let copyWords = ["backup", "bak", "old", "copy", "archive", "tmp"]

    /// True when the folder's name has a word that starts with backup, bak, old, copy, archive or tmp (case does not
    /// matter): ".claude-backup", ".claude-old2", ".claude_copy", ".claude-Archive-2025". Words are split at anything
    /// that is not a letter or a digit, so ".claude-golden" is not a copy.
    public static func looksLikeCopy(_ dir: String) -> Bool {
        let name = URL(fileURLWithPath: ProfileDiscovery.normalize(dir)).lastPathComponent.lowercased()
        let words = name.split(whereSeparator: { !($0.isLetter || $0.isNumber) }).map(String.init)
        return words.contains { word in copyWords.contains { word.hasPrefix($0) } }
    }

    /// The folder the shell files set CLAUDE_CONFIG_DIR to: the LAST assignment in read order (the files in the
    /// order the shell reads them, as `AccountEnvironmentRules.scanFiles` lists them), like
    /// `AccountEnvironmentRules.defaultConfigDir` but for any folder. nil when no file sets it, or when its value
    /// cannot be read without running the shell (`ShellHookRules.literalValue`).
    public static func shellConfigDir(files: [(path: String, text: String)], home: String) -> OnboardingShellFolder? {
        var last: (path: String, word: String)? = nil
        for file in files {
            if let word = ShellHookRules.assignedValueWords(of: "CLAUDE_CONFIG_DIR", in: file.text).last {
                last = (file.path, word)
            }
        }
        guard let found = last, let value = ShellHookRules.literalValue(found.word, home: home), !value.isEmpty
        else { return nil }
        var dir = value
        if dir == "~" || dir.hasPrefix("~/") { dir = home + dir.dropFirst() }
        dir = ProfileDiscovery.normalize(dir)
        return dir.isEmpty ? nil : OnboardingShellFolder(source: found.path, dir: dir)
    }

    /// The quiet note on a row: the shell uses it, or it looks like a copy; nil otherwise.
    public static func rowNote(dir: String, shell: OnboardingShellFolder?) -> String? {
        if let shell = shell, ProfileDiscovery.matchKey(shell.dir) == ProfileDiscovery.matchKey(dir) {
            return shellUsesLine(source: shell.source)
        }
        return looksLikeCopy(dir) ? looksLikeCopyLine : nil
    }
}

// MARK: - Linked folders ("Part of"), shared with Settings and the Now tab

/// `Config.linkedFolders`: a Claude folder (as Keel found it) -> the id of the account it counts as. Lookups match
/// folders by `ProfileDiscovery.matchKey`, so "/Users/me/.claude-x/" and "/Users/me/.claude-x" are one folder.
public enum ClaudeFolderLinks {

    /// The account id a folder is linked to, or nil.
    public static func linkedAccountId(dir: String, linked: [String: String]) -> String? {
        let wanted = ProfileDiscovery.matchKey(dir)
        for (folder, id) in linked where ProfileDiscovery.matchKey(folder) == wanted { return id }
        return nil
    }

    /// What a found folder is now: its own account (Separate), linked to an account that exists (Part of), or neither
    /// (Ignore). A link to an account that was removed counts as Ignore. This does not tell "Ignore" from "not chosen
    /// yet"; `FolderRoles.role` does (it reads `Config.ignoredFolders` too).
    public static func currentChoice(dir: String, accounts: [Account], linked: [String: String]) -> ClaudeFolderChoice {
        let key = ProfileDiscovery.matchKey(dir)
        if accounts.contains(where: { ProfileDiscovery.matchKey($0.claudeDir) == key }) { return .separate }
        if let id = linkedAccountId(dir: dir, linked: linked), accounts.contains(where: { $0.id == id }) {
            return .partOf
        }
        return .ignore
    }

    /// Each linked folder (normalized) -> the Claude folder of the account it counts as. Left out: links to an account
    /// that no longer exists, and folders that are an account themselves (the account wins).
    public static func targets(linked: [String: String], accounts: [Account]) -> [String: String] {
        let accountFolders = Set(accounts.map { ProfileDiscovery.matchKey($0.claudeDir) })
        var result: [String: String] = [:]
        for (folder, id) in linked {
            guard !accountFolders.contains(ProfileDiscovery.matchKey(folder)),
                  let account = accounts.first(where: { $0.id == id }) else { continue }
            result[ProfileDiscovery.normalize(folder)] = ProfileDiscovery.normalize(account.claudeDir)
        }
        return result
    }

    /// The map after one choice for `dir`: "Part of" links it to `accountId`; "Separate account" and "Ignore" remove
    /// the link (an account owns the folder now, or Keel leaves it alone). Every spelling of the folder is replaced.
    public static func applying(_ choice: ClaudeFolderChoice, dir: String, accountId: String,
                                to linked: [String: String]) -> [String: String] {
        let wanted = ProfileDiscovery.matchKey(dir)
        var result = linked.filter { ProfileDiscovery.matchKey($0.key) != wanted }
        if choice == .partOf && !accountId.isEmpty {
            result[ProfileDiscovery.normalize(dir)] = accountId
        }
        return result
    }
}
