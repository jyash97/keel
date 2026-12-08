// AccountRows.swift
// Layer: Features (display models). Plain values the Accounts views draw: no KeelCore, no AppKit, no
// logic. AccountsViewModel turns the real state (accounts, logins, the shell hook) into these, and
// the SwiftUI views only render them. In React terms they are the props of the components.
import Foundation

/// The header pill next to "Keel": the active account's colour dot and name. Only while there are two or more accounts.
struct AccountPillModel: Equatable {
    var label: String
    var colorIndex: Int
}

/// One row of the dropdown under the pill.
struct AccountRowModel: Identifiable, Equatable {
    var id: String
    var label: String
    var colorIndex: Int
    /// The account new terminals use now. It gets the word "Current" next to its name.
    var isCurrent: Bool
    /// "Claude signed in · Codex signed in", "Claude not signed in".
    var statusLine: String
    /// ~/.claude's account: it can never be removed from Keel's list, and its row carries the "Always kept" tag.
    var isDefault: Bool = false
    /// The sign-ins Keel knows are missing (Claude first, then Codex): each is a warn line under the row that starts
    /// that sign-in when clicked. What they say is left out of `statusLine`. Empty when nothing is known to be missing.
    var signIns: [AccountRowSignInModel] = []
}

/// One warn line under a dropdown row: "Claude not signed in" and Sign in.
struct AccountRowSignInModel: Identifiable, Equatable {
    /// "claude" or "codex".
    var id: String
    /// "Claude not signed in" / "Codex not signed in" (the words of the row's status line).
    var text: String
    /// "Sign in to Claude as Personal", for the tooltip and VoiceOver.
    var help: String
    var codex: Bool
}

/// One choice in the list of Codex folders an account can use (Settings > Advanced).
struct CodexChoiceModel: Identifiable, Equatable {
    /// The folder path; empty for "None".
    var id: String
    var title: String
    var isSelected: Bool
}

/// One account in Settings > Accounts: a single row that opens in place.
struct AccountSettingsRowModel: Identifiable, Equatable {
    var id: String
    var label: String
    var colorIndex: Int
    var isCurrent: Bool
    /// "Claude signed in · Codex signed in" / "Claude not signed in".
    var statusLine: String
    /// This is the one row that is open (only one is at a time).
    var isExpanded: Bool
    /// "Signed in as me@work.com · Acme", or nil when Keel found no Claude login.
    var signedInLine: String?
    /// True when Claude has no login here: the open row says how to sign in.
    var claudeNeedsSignIn: Bool
    /// "Show limits and status" is on: Keel's Claude hooks are connected for this account's folder.
    var hooksConnected: Bool
    /// "Sign in to Codex" is offered: the account has a Codex folder and Codex is not signed in.
    var showsCodexSignIn: Bool
    var canRemove: Bool
    /// What `claude auth status` said, for the open row: "Signed in", "Not signed in", "Uses an API key
    /// (ANTHROPIC_API_KEY)". nil when Claude Code was not asked or did not say.
    var claudeLoginLine: String? = nil
    /// "Not signed in": a "Sign in" button follows the line.
    var offersClaudeSignIn = false
    /// Two or more accounts: "Current" / "Use" and the colour dots show. With one account there is nothing to pick.
    var showsAccountChoice = true
    /// ~/.claude's account: the "Always kept" tag after its name.
    var isAlwaysKept = false
}

/// "Work and Personal share one login on purpose" with Warn me again (Settings > Accounts).
struct KeptSameLoginModel: Identifiable, Equatable {
    /// The key in Config.keptSameLogins.
    var id: String
    var text: String
}

/// The shared-login warning for one group of accounts: a "Count <account> as part of <account>" button per account
/// that can be counted as one with the account keeping the login (one login, one account), and a "Sign in again in
/// <account>" button per account that should get its own login.
struct SharedLoginWarningModel: Identifiable, Equatable {
    /// The ids of the group, joined (stable while the group is the same).
    var id: String
    var text: String
    var fixes: [SharedLoginFixModel]
    /// "Count Personal as part of Default" (the id is the account counted as part).
    var merges: [SharedLoginFixModel] = []
    /// "Keep both": the key saved in Config.keptSameLogins (`SameLoginRules.key`).
    var keepKey: String = ""
}

struct SharedLoginFixModel: Identifiable, Equatable {
    /// The account id.
    var id: String
    /// "Sign in again in Personal".
    var title: String
}

/// Settings > Advanced: "<Default> keeps your CLAUDE_CONFIG_DIR". Shown while it is on, or while the user's own
/// file or launchd sets CLAUDE_CONFIG_DIR to the default folder.
struct KeepConfigDirModel: Equatable {
    var title: String
    var caption: String
    var isOn: Bool
}

/// One account's Codex folder, in Settings > Advanced.
struct AccountCodexFolderModel: Identifiable, Equatable {
    var id: String
    var label: String
    /// "~/.codex-work", or "Not paired".
    var path: String
    var choices: [CodexChoiceModel]
}

/// A Claude folder Keel found on this Mac that is not an account's own folder: part of an account, ignored, or not
/// chosen yet.
struct FoundProfileModel: Identifiable, Equatable {
    /// The folder path.
    var id: String
    var label: String
    /// "~/.claude-backup", shown under the name.
    var path: String = ""
    /// Keel's Claude hooks are connected in this folder, so Settings offers "Stop showing limits" without
    /// adding the folder as an account first.
    var hooksConnected: Bool
    /// The naming card, while "Add" has it open for this folder (nil otherwise).
    var nameCard: NameSetupCardModel?
    /// "Last signed in as me@work.com" while the naming card is open: the email in the folder's `.claude.json`, read
    /// for the card's name chips anyway (memory only, never logged). nil without an email or without the card.
    var lastSignedInAs: String? = nil
    /// That email is the one an account Keel lists is signed in to: the warning above the naming card. nil otherwise.
    var sameLoginWarning: String? = nil
    /// "Part of Work" goes with the warning: the account with the same login (any account) is the one the folder counts
    /// as. nil when no account has that login.
    var partOfTitle: String? = nil
    /// That account's id.
    var partOfAccountId: String? = nil
}

/// The "Name this account" card: one sentence, the name chips and the text the field starts with.
/// The wording is decided in SetupNaming; the view only draws it.
struct NameSetupCardModel: Equatable {
    /// "found:" and the folder of the found profile.
    var key: String
    var title: String
    /// One sentence.
    var explanation: String
    /// "Work", "Personal", the organisation from the email, the current name. At most four.
    var chips: [String]
    /// What the field starts with: the folder's automatic label ("Work"), made unique.
    var prefill: String
    /// "Save".
    var saveLabel: String
    /// "Cancel".
    var dismissLabel: String
    /// While there is one account, the folder becomes the second: the card asks for the current account's name too,
    /// starting from this. nil with two or more accounts.
    var currentName: String? = nil
    /// "And your current account is called".
    var currentNameLabel: String = ""
}

/// One checkbox of the "Copy from <account>" list (inside the card's Details).
struct AddAccountCopyRowModel: Identifiable, Equatable {
    /// The row's raw value (AccountCopyRow).
    var id: String
    /// "Commands and agents · 4".
    var title: String
    /// A quiet line under the title (the Settings row carries a warning), or nil.
    var note: String?
    var isOn: Bool
}

/// How switching works, in words that match the user's real settings: one short sentence and the
/// detail lines. The Add account card and the account dropdown both use it.
struct SwitchingHelpModel: Equatable {
    var summary: String
    var detail: [String]
    /// True while new terminals do not follow the switch: the account dropdown then offers a "Turn on" button
    /// (it opens the same confirm card as the switch in Settings > Accounts).
    var offersTurnOn = false
}

/// The card that explains Add account before anything is created: one sentence and one checkbox, with the
/// exact lists folded under "Details".
struct AddAccountCardModel: Equatable {
    /// The id the card's one checkbox sends through `onToggle` (a copy row sends its own id).
    static let allRowsId = "all"
    /// `Add "Personal"?`
    var title: String
    /// One sentence: what is made.
    var sentence: String
    /// "Copy my commands and instructions from Work"; nil when the current account holds nothing to copy.
    var copyLabel: String?
    /// Every row below is ticked.
    var copyAllOn: Bool
    /// Some, not all, of them are ticked (the checkbox shows a dash).
    var copyMixed: Bool
    // Inside "Details":
    /// The numbered list: what happens (the switching step is the short one).
    var steps: [String]
    var switching: SwitchingHelpModel
    /// "Copy from Work", or nil when there is nothing to copy.
    var copyHeading: String?
    var copyRows: [AddAccountCopyRowModel]
    /// "A one-time copy; later changes stay in each account." (nil without copy rows)
    var copyOnceNote: String?
    /// "Never copied: sign-ins, history, MCP servers."
    var neverCopied: String
    /// The file names behind it.
    var neverCopiedDetail: String
    /// What happens to skills: "Global skills (12) are linked into the new account automatically." or
    /// "Turn on Keep every account up to date in Skills to add shared skills to new accounts." (nil until read).
    var globalSkillsLine: String?
    var confirmLabel: String
    var isBusy: Bool
}

/// "New terminals use the selected account": its state, the note, and the exact line for Advanced.
struct ShellHookModel: Equatable {
    /// The switch shows on: Keel's block is in the shell file, or the user added the line by hand.
    var isOn: Bool
    /// "Connected" / "Connected for another shell" / "Connected (line added by hand)" / "Not connected" /
    /// "Needs a look" (Advanced shows it).
    var statusWord: String
    /// The exact line the switch adds (and the line to add by hand).
    var line: String
    /// "~/.zshrc"
    var files: [String]
    /// A calm sentence when the switch cannot be used (an unknown shell, a damaged block) or needs a look.
    var note: String?
    var canToggle: Bool
}

/// Everything the Accounts part of Settings draws.
struct AccountsSettingsModel {
    var rows: [AccountSettingsRowModel]
    /// "Found 2 more Claude folders on this Mac"; nil when there are none.
    var foundTitle: String?
    var foundExpanded: Bool
    var found: [FoundProfileModel]
    /// The card after Add account (what is left to sign in, and its buttons); NewAccountCard.swift draws it.
    var newAccount: NewAccountStepsModel?
    /// One warning per group of accounts that share a Claude login, each with its fix buttons.
    var sharedLoginWarnings: [SharedLoginWarningModel]
    /// Groups kept on one login on purpose ("Keep both"): one quiet line each, with Warn me again.
    var keptSameLogins: [KeptSameLoginModel] = []
    /// One calm note when a variable or apiKeyHelper makes accounts use one sign-in; nil when none was found.
    var overrideNote: String? = nil
    /// "Separate sign-ins per account need a recent Claude Code. ..." when `claude --version` is older than 2.1.88.
    var versionNote: String? = nil
    /// Advanced: keep the user's own CLAUDE_CONFIG_DIR for the default account; nil when it does not apply.
    var keepConfigDir: KeepConfigDirModel? = nil
    var hook: ShellHookModel
    var appsFollowSwitch: Bool
    /// The words under "Apps opened from the Dock follow the switch" (Advanced).
    var appsFollowCaption: String
    var terminalChoices: [ChoiceModel]
    /// Each account's Codex folder (Advanced).
    var codexFolders: [AccountCodexFolderModel]
    /// `Adding "Personal"…` while an account is being made; nil otherwise. The Add form shows it in
    /// place of its caption and waits.
    var addingCaption: String?
    /// "New terminals use the selected account" shows: two or more accounts, or it is on (so it can be turned off), or
    /// it has something to say (a damaged block).
    var showsTerminalsSwitch: Bool = true
    /// While there is one account: the current account's name, for the Add form's second field (adding the second
    /// account names both). nil with two or more accounts.
    var currentName: String? = nil
    /// The quiet line under the Add form while there is one account: what a second account is for.
    var addCaption: String? = nil
}

/// One "Restart Cursor" button.
struct EditorButtonModel: Identifiable, Equatable {
    /// The app's bundle id.
    var id: String
    var name: String
}

/// The card after a switch: "VS Code and Cursor keep their account until restarted".
struct EditorRestartModel: Equatable {
    var text: String
    var editors: [EditorButtonModel]
}
