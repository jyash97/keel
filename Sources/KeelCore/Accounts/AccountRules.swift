// AccountRules.swift
// Layer: KeelCore / Accounts (pure rules). No files, no processes, no clock: everything here is a
// function from values to values, so it is unit tested without a disk (Tests/KeelCoreTests/Account*).
// One exception, for matching only: `codexMatchKey` follows symbolic links in a Codex folder's path (it reads
// link targets, never a file's contents), because Codex itself canonicalizes CODEX_HOME.
//
// What lives here: the slug of a name, the first-run migration from Claude profiles to accounts, the
// rules for asking the user to name a setup Keel found (needsNaming, nameSuggestions, orgName), the
// Codex pairing rule, what "Add account" would create, which account a running session belongs to,
// the same-email (shared login) detection and its warning text, and the exact environment an account
// stands for (used by the active-account files, `launchctl` and "Open terminal").
//
// For a React/TypeScript reader: think of this as the selectors and reducers of an `accounts` slice.
import Foundation

/// The environment one account stands for. nil means "unset this variable".
public struct AccountEnvironment: Equatable {
    public var claudeConfigDir: String?
    public var codexHome: String?
    /// The name for KEEL_ACCOUNT (cleaned: no line breaks or control characters).
    public var label: String

    public init(claudeConfigDir: String?, codexHome: String?, label: String) {
        self.claudeConfigDir = claudeConfigDir
        self.codexHome = codexHome
        self.label = label
    }
}

public enum AccountRules {
    public static let defaultAccountId = "default"
    public static let maxLabelLength = 24

    // MARK: - Text

    /// Control characters (Unicode Cc), line breaks and the bidirectional overrides and isolates
    /// (U+202A to U+202E, U+2066 to U+2069) become spaces, runs of spaces collapse, the ends are
    /// trimmed and the result is cut to `limit` characters. Other format characters stay: the
    /// zero-width joiner keeps an emoji such as a woman technologist in one piece.
    public static func cleanText(_ text: String, limit: Int) -> String {
        let mapped = text.unicodeScalars.map { (scalar: Unicode.Scalar) -> Character in
            if isStripped(scalar) { return " " }
            return Character(scalar)
        }
        let flat = String(mapped)
        let words = flat.split(separator: " ", omittingEmptySubsequences: true)
        let joined = words.joined(separator: " ")
        return String(joined.prefix(limit)).trimmingCharacters(in: .whitespaces)
    }

    private static func isStripped(_ scalar: Unicode.Scalar) -> Bool {
        if scalar.properties.generalCategory == .control { return true }
        if CharacterSet.newlines.contains(scalar) { return true }
        let value = scalar.value
        return (0x202A...0x202E).contains(value) || (0x2066...0x2069).contains(value)
    }

    /// A name the user typed ("Client X"), made safe to show and to put in a shell file.
    public static func cleanLabel(_ text: String) -> String {
        cleanText(text, limit: maxLabelLength)
    }

    /// "Client X" gives "client-x". Letters and digits only (accents folded, so "Café" gives "cafe"),
    /// at most 32 characters, never empty ("account" when nothing is left).
    public static func slug(from name: String) -> String {
        let folded = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
        var out = ""
        var lastWasDash = true   // true at the start, so leading separators are dropped
        for scalar in folded.unicodeScalars {
            let value = scalar.value
            let isLetterOrDigit = (value >= 97 && value <= 122) || (value >= 48 && value <= 57)
            if isLetterOrDigit {
                out.unicodeScalars.append(scalar)
                lastWasDash = false
            } else if !lastWasDash {
                out.append("-")
                lastWasDash = true
            }
        }
        if out.count > 32 { out = String(out.prefix(32)) }
        while out.hasSuffix("-") { out.removeLast() }
        return out.isEmpty ? "account" : out
    }

    /// "/Users/y/.claude-client-a" gives "client-a"; "/Users/y/.claude" gives "claude".
    static func slugFromFolder(_ dir: String) -> String {
        var name = URL(fileURLWithPath: dir).lastPathComponent
        if name.hasPrefix(".claude-") {
            name = String(name.dropFirst(".claude-".count))
        } else if name.hasPrefix(".claude") {
            name = String(name.dropFirst(".claude".count))
        }
        return slug(from: name)
    }

    /// `base`, or `base-2`, `base-3` ... when `base` is taken.
    public static func uniqueId(_ base: String, existing: Set<String>) -> String {
        if !existing.contains(base) { return base }
        var n = 2
        while existing.contains(base + "-" + String(n)) { n += 1 }
        return base + "-" + String(n)
    }

    public static func labelIsTaken(_ label: String, accounts: [Account], exceptId: String? = nil) -> Bool {
        let wanted = cleanLabel(label).lowercased()
        return accounts.contains { $0.id != exceptId && $0.label.lowercased() == wanted }
    }

    // MARK: - Which account is active

    /// The account `activeId` names; else the default account; else the first; nil with no accounts.
    public static func active(accounts: [Account], activeId: String?) -> Account? {
        if let id = activeId, let found = accounts.first(where: { $0.id == id }) { return found }
        return accounts.first(where: { $0.isDefault }) ?? accounts.first
    }

    /// The first colour (0...2) no account uses yet; when all are used, round-robin.
    public static func nextColorIndex(accounts: [Account]) -> Int {
        for index in 0..<3 where !accounts.contains(where: { $0.colorIndex == index }) {
            return index
        }
        return accounts.count % 3
    }

    // MARK: - Migration (first run)

    /// ~/.claude pairs with ~/.codex; ~/.claude-x pairs with ~/.codex-x when that folder exists,
    /// otherwise with nothing (CODEX_HOME is then cleared for that account, so Codex uses ~/.codex). A folder that is not
    /// directly in the home folder pairs with nothing.
    public static func pairedCodexHome(forClaudeDir dir: String, home: String,
                                       folderExists: (String) -> Bool) -> String? {
        if dir == home + "/.claude" { return home + "/.codex" }
        let last = URL(fileURLWithPath: dir).lastPathComponent
        guard dir == home + "/" + last, last.hasPrefix(".claude-") else { return nil }
        let suffix = String(last.dropFirst(".claude-".count))
        guard !suffix.isEmpty else { return nil }
        let candidate = home + "/.codex-" + suffix
        return folderExists(candidate) ? candidate : nil
    }

    /// One account for one Claude profile: its label and colour, the Codex pairing above, an id from
    /// its folder name that is not in `usedIds`.
    public static func makeAccount(from profile: ClaudeProfile, home: String, usedIds: Set<String>,
                                   codexFolderExists: (String) -> Bool) -> Account {
        let dir = ProfileDiscovery.normalize(profile.dir)
        let isDefault = dir == home + "/.claude"
        let base = isDefault ? defaultAccountId : slugFromFolder(dir)
        let label = cleanLabel(profile.label)
        return Account(id: uniqueId(base, existing: usedIds),
                       label: label.isEmpty ? ProfileDiscovery.defaultLabel(forDir: dir, home: home) : label,
                       colorIndex: profile.colorIndex,
                       claudeDir: dir,
                       codexHome: pairedCodexHome(forClaudeDir: dir, home: home, folderExists: codexFolderExists),
                       isDefault: isDefault)
    }

    /// First run: the Default account only (~/.claude, with its name and colour if Keel already knew the folder). It
    /// is there even when ~/.claude does not exist yet. Other Claude folders Keel finds are NOT made accounts: they are
    /// listed under Settings > Found on this Mac (`unlisted`) for the person to add. Adding every folder made two
    /// accounts for one person when an old or extra folder was signed in to the same Claude login.
    public static func migrate(profiles: [ClaudeProfile], home: String,
                               codexFolderExists: (String) -> Bool) -> [Account] {
        let defaultDir = home + "/.claude"
        let known = profiles.first { ProfileDiscovery.normalize($0.dir) == defaultDir }
        let profile = known ?? ClaudeProfile(dir: defaultDir, label: "Default", colorIndex: 0,
                                             isConnected: false, isDefault: true)
        return [makeAccount(from: profile, home: home, usedIds: [], codexFolderExists: codexFolderExists)]
    }

    /// Claude profiles Keel can see that no account uses (a folder made later, or one whose account
    /// was removed). Settings offers an Add button for each.
    public static func unlisted(profiles: [ClaudeProfile], accounts: [Account]) -> [ClaudeProfile] {
        let known = Set(accounts.map { ProfileDiscovery.matchKey($0.claudeDir) })
        return profiles.filter { !known.contains(ProfileDiscovery.matchKey($0.dir)) }
    }

    // MARK: - Asking the user to name a setup Keel found

    /// The name the first-run migration gives a Claude folder: "Default" for ~/.claude, and the folder
    /// name without its prefix for the others (".claude-work" gives "Work"), cleaned and cut like any
    /// account name. It does not look at the disk, so it needs no home folder: a folder called
    /// ".claude" is the default one.
    public static func automaticLabel(claudeDir: String, isDefault: Bool) -> String {
        let dir = ProfileDiscovery.normalize(claudeDir)
        if isDefault || URL(fileURLWithPath: dir).lastPathComponent == ".claude" { return "Default" }
        let base = ProfileDiscovery.defaultLabel(forDir: dir, home: "")
        let clean = cleanLabel(base)
        return clean.isEmpty ? base : clean
    }

    /// True when Keel, not the user, chose this account's name: the account is not in `confirmed` and
    /// its label is still the automatic one for its folder. An account the user renamed to anything
    /// else counts as named already and is never asked about.
    public static func needsNaming(account: Account, confirmed: [String]) -> Bool {
        if confirmed.contains(account.id) { return false }
        return account.label == automaticLabel(claudeDir: account.claudeDir, isDefault: account.isDefault)
    }

    /// The accounts that still need a name, in the order the card asks about them: the default account
    /// first, then the others in the order of the account list.
    public static func accountsNeedingName(accounts: [Account], confirmed: [String]) -> [Account] {
        let pending = accounts.filter { needsNaming(account: $0, confirmed: confirmed) }
        let first = pending.filter { $0.isDefault }
        let rest = pending.filter { !$0.isDefault }
        return first + rest
    }

    /// The one-time upgrade to 0.5.3: `confirmed`, plus (in account order) the id of every account that is
    /// not the default one and whose Claude folder has an entry in `profileLabels`. Those names were
    /// chosen by the user (0.3 profile names, and the Add, found-Add and rename paths of 0.5.x all save a
    /// profile label), so the naming card must not ask about them again. The default account is never
    /// added: the user's "Default" still gets the card. A trailing slash in a key does not matter.
    public static func seededConfirmedNames(accounts: [Account], profileLabels: [String: String],
                                            confirmed: [String]) -> [String] {
        var result = confirmed
        let named = Set(profileLabels.keys.map { ProfileDiscovery.normalize($0) })
        for account in accounts where !account.isDefault {
            if named.contains(ProfileDiscovery.normalize(account.claudeDir)) && !result.contains(account.id) {
                result.append(account.id)
            }
        }
        return result
    }

    /// `base` when no other account has that name, else "base 2", "base 3" ... (the base is cut to 20
    /// characters first, so the number always fits in the 24).
    public static func uniqueLabel(_ base: String, accounts: [Account], exceptId: String? = nil) -> String {
        let clean = cleanLabel(base)
        if !labelIsTaken(clean, accounts: accounts, exceptId: exceptId) { return clean }
        let stem = String(clean.prefix(20)).trimmingCharacters(in: .whitespaces)
        var number = 2
        var candidate = stem + " " + String(number)
        while labelIsTaken(candidate, accounts: accounts, exceptId: exceptId) {
            number += 1
            candidate = stem + " " + String(number)
        }
        return candidate
    }

    /// The word before a two-letter country ending that makes a two-label public suffix: co.uk, com.au,
    /// co.nz, ac.uk, org.uk, or.jp ... (`<generic>.<cc>`). A small built-in rule on purpose: no network
    /// and no full public-suffix table. A single label such as "acme.co" is not a two-label suffix.
    private static let genericSecondLevels: Set<String> = [
        "ac", "co", "com", "edu", "gov", "go", "ne", "net", "or", "org"
    ]

    /// Mail providers whose domain says nothing about an organisation, matched on the name whatever the
    /// ending (hotmail.co.uk, outlook.de, yahoo.co.jp, protonmail.ch ...).
    private static let personalMailNames: Set<String> = [
        "gmail", "googlemail", "outlook", "hotmail", "live", "msn", "icloud", "yahoo", "ymail", "aol", "gmx",
        "proton", "protonmail", "zoho", "yandex", "fastmail", "rediffmail"
    ]

    /// Personal mail providers whose name is a common word, matched on the exact domain only (so a
    /// company called "Hey" or "Mail" on another ending is not hidden).
    private static let personalMailDomains: Set<String> = ["me.com", "mac.com", "pm.me", "hey.com", "mail.com"]

    /// An organisation name from the domain of an email: "me@acme.com" gives "Acme",
    /// "a@mail.acme.co.uk" gives "Acme" (subdomains and the public suffix are dropped; a suffix is two
    /// labels when it is `<co, com, ac, org ...>.<two letters>`: acme.co.nz, uni.ac.uk). nil for a personal
    /// mail provider, a missing email or a domain with no usable name. Display only: the email itself is
    /// never kept.
    public static func orgName(fromEmail email: String?) -> String? {
        guard let raw = email else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let at = trimmed.lastIndex(of: "@") else { return nil }
        let domain = String(trimmed[trimmed.index(after: at)...])
            .lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let parts = domain.split(separator: ".", omittingEmptySubsequences: true).map { String($0) }
        guard parts.count >= 2 else { return nil }
        let ending = parts[parts.count - 1]
        let endingIsCountry = ending.unicodeScalars.count == 2
            && ending.unicodeScalars.allSatisfy { $0.value >= 97 && $0.value <= 122 }
        let suffixCount = endingIsCountry && genericSecondLevels.contains(parts[parts.count - 2]) ? 2 : 1
        guard parts.count > suffixCount else { return nil }
        let name = parts[parts.count - suffixCount - 1]
        let suffix = parts.suffix(suffixCount).joined(separator: ".")
        if personalMailNames.contains(name) { return nil }
        if personalMailDomains.contains(name + "." + suffix) { return nil }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-"))
        guard !name.isEmpty, name.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        let capitalised: String = name.prefix(1).uppercased() + String(name.dropFirst())
        let clean = cleanLabel(capitalised)
        return clean.isEmpty ? nil : clean
    }

    /// The name chips on the "Name this account" card, in order: Work, Personal, the
    /// organisation from the email's domain, and the current name when it is not "Default". Repeats
    /// (any letter case) are dropped and there are at most four.
    public static func nameSuggestions(email: String?, currentLabel: String) -> [String] {
        var candidates: [String] = ["Work", "Personal"]
        if let org = orgName(fromEmail: email) { candidates.append(org) }
        let current = cleanLabel(currentLabel)
        if !current.isEmpty && current.lowercased() != "default" { candidates.append(current) }
        var seen = Set<String>()
        var result: [String] = []
        for name in candidates {
            let key = name.lowercased()
            if seen.contains(key) { continue }
            seen.insert(key)
            result.append(name)
        }
        return Array(result.prefix(4))
    }

    // MARK: - Add account

    /// What "Add account" would create for a typed name: `~/.claude-<slug>` and `~/.codex-<slug>`.
    /// A folder that already exists is used as it is and not listed for creation. A slug, Claude folder
    /// or Codex folder that an account already has gets "-2", "-3" ... (so a new account never shares
    /// a Codex login with an account that was paired with `~/.codex-<slug>` by hand). nil when the name
    /// is empty.
    /// - codexInUse: false when Codex is not on this Mac (`codexInUse(...)`): then no Codex folder is created
    ///   (`createCodexHome` false). A `~/.codex-<slug>` that already exists is still used as it is.
    public static func proposal(name: String, home: String, accounts: [Account], codexInUse: Bool = true,
                                exists: (String) -> Bool) -> AccountProposal? {
        let label = cleanLabel(name)
        guard !label.isEmpty else { return nil }
        let base = slug(from: label)
        let ids = Set(accounts.map { $0.id })
        let dirs = Set(accounts.map { ProfileDiscovery.matchKey($0.claudeDir) })
        let codexDirs = Set(accounts.compactMap { $0.codexHome }.map { ProfileDiscovery.matchKey($0) })
        var id = base
        var n = 2
        while ids.contains(id) || dirs.contains(ProfileDiscovery.matchKey(home + "/.claude-" + id))
                || codexDirs.contains(ProfileDiscovery.matchKey(home + "/.codex-" + id)) {
            id = base + "-" + String(n)
            n += 1
        }
        let claudeDir = home + "/.claude-" + id
        let codexHome = home + "/.codex-" + id
        return AccountProposal(id: id, label: label, claudeDir: claudeDir, codexHome: codexHome,
                               createClaudeDir: !exists(claudeDir), createCodexHome: codexInUse && !exists(codexHome))
    }

    /// True when Codex is on this Mac: the `codex` program was found, or a Codex folder already exists (~/.codex, or
    /// one an account uses). Add account then makes a Codex folder for the new account; otherwise it makes none and
    /// the new account shows no Codex buttons (it can be paired later under Advanced).
    public static func codexInUse(programFound: Bool, codexFolders: [String], exists: (String) -> Bool) -> Bool {
        programFound || codexFolders.contains { exists($0) }
    }

    /// The Codex folder a new account is paired with: its proposed folder when that exists after the folders were made
    /// (made now, or already there), else none (CODEX_HOME is then cleared, and Codex would use ~/.codex).
    public static func codexHomeAfterAdd(_ proposal: AccountProposal, exists: (String) -> Bool) -> String? {
        exists(proposal.codexHome) ? proposal.codexHome : nil
    }

    // MARK: - Codex pairing choices

    /// Every Codex folder the user can pick for an account: the discovered ones, any CODEX_HOME seen
    /// on a running process, the folders accounts already use, and ~/.codex. Sorted, ~/.codex first.
    public static func codexHomeChoices(discovered: [String], seen: [String], accounts: [Account],
                                        home: String) -> [String] {
        let defaultDir = home + "/.codex"
        var all = Set<String>()
        all.insert(defaultDir)
        let paired: [String] = accounts.compactMap { $0.codexHome }
        for path in discovered + seen + paired {
            let clean = ProfileDiscovery.normalize(path)
            if clean.hasPrefix("/") { all.insert(clean) }
        }
        return all.sorted { a, b in
            if a == b { return false }
            if a == defaultDir { return true }
            if b == defaultDir { return false }
            return a < b
        }
    }

    // MARK: - Which account does a session belong to?

    /// The account whose Claude folder a session runs in (nil or empty `dir` = the default folder). Two
    /// spellings of one folder ("/a//b/", "/a/b") match (`ProfileDiscovery.matchKey`).
    public static func account(forClaudeDir dir: String?, accounts: [Account], defaultClaudeDir: String) -> Account? {
        var wanted = defaultClaudeDir
        if let dir = dir, !dir.isEmpty { wanted = dir }
        wanted = ProfileDiscovery.matchKey(wanted)
        return accounts.first { ProfileDiscovery.matchKey($0.claudeDir) == wanted }
    }

    /// The account whose Codex folder a Codex session runs in (nil or empty = the default folder). The same owner as
    /// `codexOwner`: an account with no Codex folder of its own uses the default one, and of two accounts on one
    /// folder the default account wins.
    public static func account(forCodexHome home: String?, accounts: [Account], defaultCodexHome: String) -> Account? {
        codexOwner(ofFolder: home, accounts: accounts, defaultCodexHome: defaultCodexHome)
    }

    // MARK: - Two accounts on one Codex folder

    /// The account a Codex folder belongs to, whose Codex sign-in its numbers and sessions are. nil or empty `folder`
    /// is the default folder (`defaultCodexHome`, ~/.codex: what Codex uses with no CODEX_HOME). Of the accounts that
    /// use the folder (one with no Codex folder of its own uses the default one, because CODEX_HOME is cleared for it),
    /// the default account first, then the first in the list: the same owner `codexSharedWith` names, so every screen
    /// agrees whose sign-in a folder holds. nil when no account uses the folder (a CODEX_HOME set by hand).
    public static func codexOwner(ofFolder folder: String?, accounts: [Account], defaultCodexHome: String) -> Account? {
        var wanted = defaultCodexHome
        if let folder = folder, !ProfileDiscovery.normalize(folder).isEmpty { wanted = folder }
        let key = codexMatchKey(wanted)
        let users = accounts.filter { codexMatchKey(codexFolder(of: $0, defaultCodexHome: defaultCodexHome)) == key }
        return users.first(where: { $0.isDefault }) ?? users.first
    }

    /// The Codex folder an account really uses: its own, or `defaultCodexHome` when it has none (or an empty one).
    public static func codexFolder(of account: Account, defaultCodexHome: String) -> String {
        guard let own = account.codexHome, !ProfileDiscovery.normalize(own).isEmpty else { return defaultCodexHome }
        return own
    }

    /// The key two spellings of one Codex folder share, for MATCHING only: `ProfileDiscovery.matchKey` ("//" and a
    /// trailing "/" do not matter), with symbolic links followed. Codex canonicalizes CODEX_HOME before it uses it (and
    /// names its keyring sign-in after the canonical path), so `~/.codex-work -> ~/.codex` is one folder and one
    /// sign-in. Never store, write or export the key: Keel keeps the text the user gave (a link stays a link).
    /// A relative or empty path is only cleaned (resolving it would use Keel's own working folder).
    public static func codexMatchKey(_ folder: String) -> String {
        let clean = ProfileDiscovery.matchKey(folder)
        guard clean.hasPrefix("/") else { return clean }
        return ProfileDiscovery.matchKey(URL(fileURLWithPath: clean).resolvingSymlinksInPath().path)
    }

    /// The Codex folder an account really uses, as a matching key: its own folder, or ~/.codex when it has
    /// none (CODEX_HOME is then cleared, so Codex uses ~/.codex).
    static func codexFolderKey(of account: Account, home: String) -> String {
        codexMatchKey(codexFolder(of: account, defaultCodexHome: home + "/.codex"))
    }

    /// The account whose Codex sign-in `account` shares: another account that uses the same Codex folder and
    /// comes first (the default account first, then the order of the list). nil when the account is that first
    /// one, or no other account uses its folder. Codex keeps one sign-in per folder, so the row says
    /// "Shares Default's Codex sign-in" instead of pretending the two are separate.
    public static func codexSharedWith(_ account: Account, accounts: [Account], home: String) -> Account? {
        let key = codexFolderKey(of: account, home: home)
        let users = accounts.filter { codexFolderKey(of: $0, home: home) == key }
        guard users.count >= 2 else { return nil }
        let owner = users.first(where: { $0.isDefault }) ?? users[0]
        return owner.id == account.id ? nil : owner
    }

    // MARK: - Badge letters

    /// The menu bar badge letter of each Claude profile that has limits, keyed by its folder.
    /// `entries` MUST be in a stable order (the profile list order, not "active account first"),
    /// so switching the active account never swaps the letters of two accounts with the same initial.
    /// With one profile the letter is "C". With several it is the label's initial; a repeated initial
    /// (or "X", which is Codex's) falls back to the profile's number in the list.
    public static func badgeLetters(stable entries: [(dir: String, label: String, profileIndex: Int?)],
                                    profileCount: Int) -> [String: String] {
        var letters: [String: String] = [:]
        var used = Set<String>()
        for (position, entry) in entries.enumerated() {
            var letter = "C"
            if entries.count > 1 {
                letter = entry.label.first.map { String($0).uppercased() } ?? "C"
                if used.contains(letter) || letter == "X" {
                    letter = "\((entry.profileIndex ?? (profileCount + position)) + 1)"
                }
                used.insert(letter)
            }
            letters[entry.dir] = letter
        }
        return letters
    }

    // MARK: - Which Codex folder the limits row reads

    /// The Codex folders that running Codex sessions use, cleaned and sorted. A session started
    /// without CODEX_HOME (nil) uses `defaultHome`, so it counts as that folder.
    public static func runningCodexHomes(sessionHomes: [String?], defaultHome: String) -> [String] {
        var cleaned = Set<String>()
        for home in sessionHomes {
            let value = (home ?? "").isEmpty ? defaultHome : (home ?? defaultHome)
            cleaned.insert(ProfileDiscovery.normalize(value))
        }
        // Two spellings of one folder ("/a//b", or a link to it: `codexMatchKey`) are one folder; the first spelling
        // in sorted order stands for it, so the result does not depend on the order the sessions were seen in.
        var keys = Set<String>()
        return cleaned.sorted().filter { keys.insert(codexMatchKey($0)).inserted }
    }

    /// Which Codex folder the usage row reads: the active account's when a session runs there,
    /// otherwise the first running folder in sorted order (so two running folders never make the row
    /// flip), and with no Codex running at all, the active account's folder (the row follows the switch).
    /// Folders are compared by `codexMatchKey`; the active one is returned in its own spelling (cleaned).
    public static func codexFolderToRead(running: [String], activeHome: String) -> String {
        let active = ProfileDiscovery.normalize(activeHome)
        let activeKey = codexMatchKey(active)
        if running.contains(where: { codexMatchKey($0) == activeKey }) { return active }
        return running.first ?? active
    }

    /// The active account's own Codex folder (cleaned), when the tick must read it as well as `readFolder` (the folder
    /// `codexFolderToRead` chose): with two or more accounts the Now tab shows the active account's Codex card, and a
    /// session under another account (or under a CODEX_HOME no account owns) made the tick read that folder instead.
    /// nil with fewer than two accounts, when `readFolder` is the active account's folder, or when the active account
    /// has no Codex sign-in of its own (`codexOwner` of its folder is another account: they share one folder, whose
    /// numbers are that account's, not this one's).
    public static func activeCodexFolderToRead(readFolder: String, active: Account?, accounts: [Account],
                                               defaultCodexHome: String) -> String? {
        guard accounts.count > 1, let active = active else { return nil }
        let own = ProfileDiscovery.normalize(codexFolder(of: active, defaultCodexHome: defaultCodexHome))
        guard codexMatchKey(own) != codexMatchKey(readFolder),
              codexOwner(ofFolder: own, accounts: accounts, defaultCodexHome: defaultCodexHome)?.id == active.id
        else { return nil }
        return own
    }

    // MARK: - The environment an account stands for

    /// CLAUDE_CONFIG_DIR is unset for the default account; CODEX_HOME is unset when Codex is not
    /// paired or paired with ~/.codex (the default needs no variable). The label is the account's shown name.
    /// - keepDefaultConfigDir: the user's own CLAUDE_CONFIG_DIR for the default account, exactly as their shell
    ///   file or launchd sets it (`Config.defaultConfigDirToKeep`). When given, the default account EXPORTS that
    ///   text instead of unsetting the variable: Claude Code names the Keychain entry after the variable as written
    ///   and treats "unset" as another sign-in, so unsetting it would look logged out. nil or empty: unset, as before.
    public static func environment(for account: Account, home: String,
                                   keepDefaultConfigDir: String? = nil) -> AccountEnvironment {
        var claude: String? = account.claudeDir
        if account.isDefault || ProfileDiscovery.matchKey(account.claudeDir) == ProfileDiscovery.matchKey(home + "/.claude") {
            claude = nil
            if let kept = keepDefaultConfigDir, !kept.isEmpty { claude = kept }
        }
        var codex: String? = account.codexHome
        if let value = codex, ProfileDiscovery.matchKey(value) == ProfileDiscovery.matchKey(home + "/.codex") { codex = nil }
        // KEEL_ACCOUNT carries the name the UI shows (`AccountText.displayName`: cleaned, the id when empty, and
        // ~/.claude's old "Default" as "Personal"), so a prompt theme, Keel's status line and the terminal's
        // "this terminal uses ..." line never say a name Keel itself no longer shows.
        return AccountEnvironment(claudeConfigDir: claude, codexHome: codex, label: AccountText.displayName(account))
    }

    // MARK: - Shared login

    /// Groups of two or more accounts whose Claude email is the same (case does not matter) in two or
    /// more different Claude folders. Accounts without a known email are never grouped. Two accounts that
    /// point at the SAME folder (a hand-edited config.json) read the same `.claude.json`, so they are one
    /// login, not a shared one: only the first account of each folder is counted, and the warning ("sign
    /// in again in one of them") is never shown for them.
    public static func sharedLoginGroups(accounts: [Account], identities: [String: ClaudeIdentity]) -> [[Account]] {
        var order: [String] = []
        var byEmail: [String: [Account]] = [:]
        var seenFolders = Set<String>()
        for account in accounts {
            guard let raw = identities[account.id]?.emailAddress else { continue }
            let email = raw.trimmingCharacters(in: .whitespaces).lowercased()
            if email.isEmpty { continue }
            let folder = ProfileDiscovery.matchKey(account.claudeDir)
            if seenFolders.contains(folder) { continue }
            seenFolders.insert(folder)
            if byEmail[email] == nil { order.append(email) }
            byEmail[email, default: []].append(account)
        }
        var groups: [[Account]] = []
        for email in order {
            if let group = byEmail[email], group.count >= 2 { groups.append(group) }
        }
        return groups
    }

    /// The calm warning for one group, with the accounts' names: "Work and Personal are signed in ...". Claude
    /// Code keeps one sign-in per folder, so the same email in two folders means the same account was signed in
    /// twice. Most often the browser was still signed in to claude.ai as the first account, and the sign-in reuses
    /// that session (anthropics/claude-code#87922), so "Sign in again" alone would sign the same account in again: the
    /// sentence says to sign out in the browser first. A variable set for every terminal can also cause it (Settings
    /// lists one under the accounts when Keel finds it). The fix is a button per account (`sharedLoginFixTargets`).
    public static func sharedLoginWarning(labels: [String]) -> String {
        let names = labels.count <= 1 ? (labels.first ?? "Two accounts") : AccountCopyReport.join(labels)
        return names + " are signed in to the same Claude account. If you use these folders with one login on purpose,"
            + " count them as one account. If not, the browser was probably still signed in to that account: sign out"
            + " of claude.ai in your browser, or use a private window, then press Sign in again. A variable set for"
            + " every terminal can also cause it (listed below if Keel found one)."
    }

    /// The accounts of a shared-login group that get a "Sign in again in <account>" button: all but the one that
    /// keeps the login (the default account when it is in the group, else the first). None while `claude --version`
    /// says Claude Code is older than 2.1.88 (`ClaudeLoginRules.needsUpdate`): such a version keeps ONE sign-in for
    /// every folder, so its `claude auth logout` would sign the keeper out too (Settings shows the update line).
    public static func sharedLoginFixTargets(group: [Account], claudeVersionOutput: String? = nil) -> [Account] {
        guard group.count >= 2, !ClaudeLoginRules.needsUpdate(versionOutput: claudeVersionOutput) else { return [] }
        let keeper = group.first(where: { $0.isDefault }) ?? group[0]
        return group.filter { $0.id != keeper.id }
    }
}
