// AccountText.swift
// Layer: KeelCore / Accounts / rules (pure text: values in, words out; no IO, no clock, no UI types).
// The user-facing sentences of the Accounts feature that the app used to build inline: the toasts, the
// confirm cards (title, message, the lines under Details, the button), the cards of Settings and the
// words of the account status lines. The app passes plain strings and numbers (labels, shown paths, counts)
// and gets the sentence back, so the wording lives in one place and the plurals and names are tested.
// Same idea as SessionLimitText and WorkspaceText. Nothing here decides anything.
import Foundation

public enum AccountText {

    // MARK: - Shared words

    /// What stands in for an account's name when there is none to show.
    public static let theActiveAccount = "the active account"

    /// The name of the Settings switch for the shell hook, as it is quoted in several sentences.
    public static let newTerminalsSwitch = "New terminals use the selected account"

    public static let turnOn = "Turn on"
    public static let turnOff = "Turn off"
    public static let copied = "Copied."

    /// The name an account is shown with, everywhere a name is shown (rows, cards, toasts, notifications, the menu
    /// bar): its name, cleaned. ~/.claude's account is named from its login (`AccountRules.loginRename`); until that has
    /// happened, or if an older Keel saved "Default", it shows as "Personal": the word "Default" never shows.
    public static func displayName(_ account: Account) -> String {
        let clean = AccountRules.cleanLabel(account.label)
        if account.isDefault && (clean.isEmpty || clean == "Default") { return AccountRules.fallbackDefaultName }
        return clean.isEmpty ? account.id : clean
    }

    /// The small tag after ~/.claude's name (Settings row, dropdown row, the setup): it can't be removed.
    public static let alwaysKeptTag = "Always kept"

    /// The one sentence about ~/.claude, wherever it is explained (Settings, the setup, the toast after a refused Remove).
    public static let alwaysKeptLine = "Keel always keeps this folder: you can rename it, not remove it. Keel never moves or deletes anything in it."

    /// "There is already an account called Work." (rename, Add account, the naming card)
    public static func nameTaken(name: String) -> String {
        "There is already an account called \(name)."
    }

    // MARK: - Switching

    /// "Work is already the current account."
    public static func alreadyCurrent(label: String) -> String {
        "\(label) is already the current account."
    }

    /// `launchctl` refused the change while an account was written to disk (a switch, a rename, start-up).
    public static let dockUpdateRefusedOnSwitch = "Keel could not update the apps opened from the Dock (launchctl did not accept the change)."

    /// The note added to the switch toast when only the Dock part failed.
    public static let dockNotUpdated = "Apps opened from the Dock could not be updated."

    /// "Could not switch to Work. New terminals still use Personal." (the old account's files were put back)
    /// - terminalsFollow: the shell hook is on. Without it new terminals never read Keel's file, so the sentence
    ///   names the selected account instead.
    public static func switchFailedRestored(target: String, previous: String, terminalsFollow: Bool = true) -> String {
        if !terminalsFollow { return "Could not switch to \(target). \(previous) is still the selected account." }
        return "Could not switch to \(target). New terminals still use \(previous)."
    }

    /// The files could not be written and the old ones could not be put back either.
    public static func switchFailedUnwritten(target: String, terminalsFollow: Bool = true) -> String {
        if !terminalsFollow { return "Could not switch to \(target). Keel could not write the account file." }
        return "Could not switch to \(target). Keel could not write the account file, so new terminals may use \(target)."
    }

    /// The switch toast when the user's own shell file sets a folder variable AFTER Keel's line
    /// (ShellHookInstaller.userLinesThatWin): that line wins in new terminals, and Keel does not touch it.
    /// "Switched to Work. Your ~/.zshrc sets CLAUDE_CONFIG_DIR after Keel's line, so new terminals use your value,
    /// not Work's. Keel leaves your file as it is."
    public static func switchedButUserLineWins(label: String, path: String, names: [String]) -> String {
        "Switched to \(label). Your \(path) sets \(names.joined(separator: " and ")) after Keel's line, so new terminals use your value, not \(label)'s. Keel leaves your file as it is."
    }

    /// Added to the switch toast when the account's own Claude folder is gone. Claude Code makes CLAUDE_CONFIG_DIR
    /// again when it starts, empty, so the account is signed out there.
    public static func claudeFolderGone(label: String) -> String {
        "\(label)'s Claude folder is gone: Claude Code will start with an empty one and ask you to sign in."
    }

    /// The title of the notification for a failed switch from the menu bar.
    public static func switchFailedTitle(label: String) -> String {
        "Could not switch to \(label)"
    }

    /// "Switched to Work. New terminals use Work; open ones keep their account." (the first part of the toast;
    /// the editor sentences and a note follow, each after a space)
    public static func switched(label: String, terminalsFollow: Bool) -> String {
        var text = "Switched to \(label). "
        if terminalsFollow {
            text += "New terminals use \(label); open ones keep their account."
        } else {
            text += "Open terminals keep their account. New terminals follow it once you turn on \"\(newTerminalsSwitch)\"."
        }
        return text
    }

    /// The title of the notification for a switch from the menu bar.
    public static func switchedTitle(label: String) -> String {
        "Switched to \(label)"
    }

    /// Added to the switch toast when editors are running and a restart would not help.
    public static let runningEditorsKeep = "Running editors keep their account. Turn on \"\(newTerminalsSwitch)\" so a restarted editor picks up the account you choose."

    /// "VS Code keeps its account until restarted." / "VS Code and Cursor keep their account until restarted."
    /// - terminalsFollow: new terminals follow the switch (the shell hook). A terminal opened inside the editor is
    ///   one of them, so only the editor itself (and its Claude extension) waits for the restart; the sentence says so:
    ///   "VS Code keeps its account until restarted. New terminals inside it already use the new account."
    public static func editorsKeepAccount(names: [String], terminalsFollow: Bool = false) -> String {
        let one = names.count == 1
        var text = one ? names[0] + " keeps its account until restarted."
                       : AccountCopyReport.join(names) + " keep their account until restarted."
        if terminalsFollow { text += " New terminals inside \(one ? "it" : "them") already use the new account." }
        return text
    }

    // MARK: - Apps opened from the Dock

    /// Settings shows this under the Dock switch when `launchctl` did not accept the change.
    public static let dockSettingRefused = "Keel could not update apps opened from the Dock (launchctl did not accept the change)."

    public static let dockNotReset = "Apps opened from the Dock could not be reset."

    /// "Apps you open from the Dock now use Work. Apps that are already open keep their account until restarted."
    public static func dockNowFollows(who: String) -> String {
        "Apps you open from the Dock now use \(who). Apps that are already open keep their account until restarted."
    }

    public static let dockNoLongerFollows = "Apps opened from the Dock no longer use the selected account."

    /// Added to the "now follows" toast when launchd already had a value Keel did not set (LaunchctlEnv's snapshot).
    /// Names only, never the value.
    public static func dockSavedEarlierValues(names: [String]) -> String {
        "Keel saved the \(names.joined(separator: " and ")) launchd already had (set outside Keel) and puts it back when you turn this off."
    }

    /// The toast after turning the setting off when Keel put launchd's earlier value back.
    public static func dockRestoredEarlierValues(names: [String]) -> String {
        "Apps opened from the Dock no longer use the selected account. Keel put back the \(names.joined(separator: " and ")) launchd had before."
    }

    /// Terminal and iTerm2 are apps too: with the Dock setting on and new terminals not connected, a terminal
    /// app that was already running keeps the account it started with. Said in the toast and under the Dock
    /// setting in Settings.
    public static let terminalAppsNote = "Terminal and iTerm2 are apps too: until you turn on \"\(newTerminalsSwitch)\", a terminal app keeps the account it started with."

    /// The caption under the Dock switch in Settings > Advanced.
    /// - terminalsFollow: new terminals already follow the switch (the shell hook is on).
    public static func dockSwitchCaption(terminalsFollow: Bool) -> String {
        var text = "For apps that do not read your shell setup. VS Code and Cursor read it when they start, so \"\(newTerminalsSwitch)\" already reaches them after a restart. This applies only to apps you open after a switch: apps that are already open keep their account until restarted. The Claude desktop app and apps that start Claude Code their own way may keep their own account. Off by default."
        if !terminalsFollow { text += " " + terminalAppsNote }
        return text
    }

    // MARK: - Open terminal as an account

    public static func chooseCodexFolderFirst(label: String) -> String {
        "Choose a Codex folder for \(label) first (Settings, Advanced)."
    }

    /// "Open terminal as" in a shell Keel cannot type the line for (not zsh, bash or fish). A sign-in gets the way out
    /// that works in any shell. (Not the Connect sentence: nothing is being set up here.)
    public static func cannotOpenTerminalForShell(signIn: Bool) -> String {
        let text = "Keel can open a terminal as an account only for zsh, bash and fish."
        guard signIn else { return text }
        return text + " Copy sign-in command in Settings > Accounts works in any terminal."
    }

    /// The title of the terminal window: "Work", or "Work · Codex login".
    public static func terminalTitle(label: String, codexLogin: Bool) -> String {
        codexLogin ? label + " \u{00B7} Codex login" : label
    }

    /// The toast when an account's Codex folder was gone and Keel made it again (empty, 0700) before setting
    /// CODEX_HOME to it.
    public static let codexFolderRecreated = "Codex folder was missing; Keel made it again, sign in to Codex."

    // MARK: - Add an account

    public static func stillAdding(name: String) -> String {
        "Keel is still adding \"\(name)\"."
    }

    public static let typeNameFirst = "Type a name for the account first."

    /// The Add form's caption while the folders are made and the copy runs: `Adding "Work"…`
    public static func adding(name: String) -> String {
        "Adding \"\(name)\"\u{2026}"
    }

    /// The card that asks before a big copy.
    public static let copyLargeTitle = "Copy a lot of data?"
    public static let copyLargeDetails = [
        "It is a one-time copy. Sign-ins, history and connected tools are never copied.",
        "Cancel goes back to the card, where you can untick the big row."
    ]
    public static let copyLargeConfirm = "Copy anyway"

    /// "Added Work. Next: sign in."
    public static func addedNextSignIn(label: String) -> String {
        "Added \(label). Next: sign in."
    }

    /// "Added Work to Keel." (a Claude folder Keel found, added from the naming card)
    public static func addedToKeel(label: String) -> String {
        "Added \(label) to Keel."
    }

    // MARK: - Remove an account

    /// ~/.claude is Claude Code's own folder: Keel always keeps its account in its list (the toast when Remove is
    /// asked for anyway).
    public static func defaultStays(label: String) -> String {
        "\(label) is Claude Code\u{2019}s own folder (~/.claude). " + alwaysKeptLine
    }

    /// ~/.claude's open row in Settings, where other accounts have Remove: why there is no Remove.
    public static let defaultFolderNote = "Claude Code\u{2019}s own folder (~/.claude). " + alwaysKeptLine

    public static func keepAtLeastOne(label: String) -> String {
        "Keel needs at least one account, so \(label) stays."
    }

    public static func removeTitle(label: String) -> String {
        "Remove \(label) from Keel?"
    }

    public static let removeMessage = "This only removes it from Keel's list. No folder or sign-in is deleted."
    public static let removeConfirm = "Remove"

    /// The lines under Details of the remove card.
    /// - switchesTo: the account Keel switches to; only when the removed account is the active one.
    /// - limitsOn: "Show limits and status" is on for its folder: Keel's status line and hooks stay in its settings.json
    ///   (Remove only edits Keel's list), so the card says so and how to take them out.
    /// - partsCount: folders that were part of it; they go back to "not chosen" (their link points at nothing).
    public static func removeDetails(label: String, claudePath: String, codexPath: String?,
                                     switchesTo: String?, limitsOn: Bool = false, partsCount: Int = 0) -> [String] {
        var details = ["Claude Code folder stays: \(claudePath)"]
        if let codex = codexPath {
            details.append("Codex folder stays: \(codex)")
        }
        details.append("Logins are not touched. You can add the folder back later.")
        if limitsOn {
            details.append("Keel\u{2019}s status line and hooks stay in its settings.json. To take them out, turn off Show limits and status first.")
        }
        details.append("Skills Keel linked into it, if any, keep working. Turn off Use everywhere in Skills to remove them.")
        if partsCount > 0 {
            details.append(partsCount == 1
                ? "The folder that was part of \(label) is listed under Other Claude folders again."
                : "The \(partsCount) folders that were part of \(label) are listed under Other Claude folders again.")
        }
        if let next = switchesTo {
            details.append("\(label) is the active account, so Keel switches to \(next).")
        }
        return details
    }

    // MARK: - One login, one account ("Count Personal as part of Default")

    /// The button under the shared-login warning in Settings: "Count Personal as part of Default".
    public static func countAsPartOfButton(label: String, into: String) -> String {
        "Count \(label) as part of \(into)"
    }

    public static func countAsPartOfTitle(label: String, into: String) -> String {
        "Count \(label) as part of \(into)?"
    }

    public static func countAsPartOfMessage(label: String, into: String) -> String {
        "\(label) and \(into) use one Claude login, so Keel shows them as one account: one card, one set of limits. This only changes Keel\u{2019}s list."
    }

    /// The lines of that card. Folders and sign-ins are never touched; the link can be undone in Settings.
    /// - switches: the account is the selected one, so Keel selects `into`.
    public static func countAsPartOfDetails(label: String, into: String, claudePath: String, switches: Bool) -> [String] {
        var details = [
            "\(label)\u{2019}s folder stays as it is: \(claudePath)",
            "Its sign-in, history and settings are not touched.",
            "Its sessions and limits show under \(into).",
            "To make it a separate account again: Settings > Accounts > Other Claude folders."
        ]
        if switches { details.append("\(label) is the selected account, so Keel selects \(into).") }
        return details
    }

    public static let countAsPartOfConfirm = "Count as one"

    /// The toast after it.
    public static func countedAsPartOf(label: String, into: String) -> String {
        "Keel now counts \(label) as part of \(into). Its folder was not touched."
    }

    /// The toast after a removal; `nowUsing` is the account that became active, when the removed one was.
    public static func removed(label: String, nowUsing: String?) -> String {
        if let next = nowUsing {
            return "Removed \(label) from Keel. Now using \(next). Its folders were not touched."
        }
        return "Removed \(label) from Keel. Its folders were not touched."
    }

    // MARK: - The shell hook ("New terminals use the selected account")

    public static let connectHookTitle = "Use the selected account in new terminals?"
    public static let connectHookMessage = "Every new terminal will start with the account you have selected. Terminals that are already open do not change."

    /// The first line under Details of the Connect card.
    public static func connectHookLead(shellName: String) -> String {
        "Every new \(shellName) terminal then starts with the active account's folders."
    }

    /// fish: Keel makes its own file and edits none of yours. `file` is the shown path ("a file" when unknown).
    public static func hookCreatesFishFile(file: String) -> String {
        "Creates \(file) (Keel's own file). None of your files is edited."
    }

    public static let aFile = "a file"

    public static func hookAddsBlock(to files: [String]) -> String {
        "Adds one marked block to: " + files.joined(separator: ", ")
    }

    public static func hookSavesBackups(_ backups: [String]) -> String {
        "Saves a backup first, only when none exists yet: " + backups.joined(separator: ", ")
    }

    public static func hookCreatesFiles(_ files: [String]) -> String {
        "Creates " + files.joined(separator: ", ") + " with only Keel's block in it."
    }

    public static let hookBashFirstFile = "A new bash terminal reads only the first of ~/.bash_profile, ~/.bash_login and ~/.profile, so Keel uses the first one that exists."

    public static func hookLineItRuns(_ line: String) -> String {
        "The line it runs: " + line
    }

    /// One of the user's own files also sets CLAUDE_CONFIG_DIR / CODEX_HOME. For fish, the user's line wins.
    public static func hookUserExport(path: String, names: [String], shellIsFish: Bool) -> String {
        let joined = names.joined(separator: " and ")
        if shellIsFish {
            return "Your \(path) also sets \(joined). fish reads it after Keel's file, so your line wins and switching will not change it."
        }
        return "Your \(path) also sets \(joined). Keel's block comes last, so the active account wins."
    }

    /// The last line under Details of the Connect card: what Disconnect will do.
    public static func hookDisconnectNote(shellIsFish: Bool) -> String {
        if shellIsFish { return "Disconnect deletes that file, but only if it still has Keel's marker." }
        return "Disconnect removes exactly that block and keeps the backup."
    }

    public static let disconnectHookTitle = "Stop using the selected account in new terminals?"
    public static let disconnectHookMessage = "New terminals will use whatever account your own settings say. Terminals that are already open do not change."

    /// "the lines between BEGIN and END", plus the older block when the file still has one from before v0.9.0.
    public static func hookMarkers(begin: String, end: String, legacyBegin: String, hasOldBlock: Bool) -> String {
        hasOldBlock
            ? "the lines between \(begin) and \(end), or the older \(legacyBegin) block"
            : "the lines between \(begin) and \(end)"
    }

    public static func disconnectHookLead(markers: String) -> String {
        "Keel removes its marked block (\(markers)) from your shell startup files. Your backups stay."
    }

    /// What Disconnect does to one file.
    /// - deletes: the file is deleted; `isKeelFile` says it is Keel's own file, otherwise Keel created it.
    public static func disconnectStep(path: String, deletes: Bool, isKeelFile: Bool) -> String {
        if deletes && isKeelFile { return "Deletes \(path) (Keel's own file)" }
        if deletes { return "Deletes \(path) (Keel created it and it holds only Keel's block)" }
        return "Removes Keel's block from \(path)"
    }

    /// The toast after Connect. `changedAnything` is false when the hook was already there.
    public static func hookConnected(name: String, changedAnything: Bool) -> String {
        if changedAnything { return "New terminals now use \(name). Open ones are not changed." }
        return "Already on. New terminals use \(name); open ones are not changed."
    }

    public static let hookNothingToRemove = "Keel found no block of its own to remove. A line you added yourself stays until you remove it."

    /// The toast after Disconnect; says only what is true about the backups.
    public static func hookDisconnected(backups: Int) -> String {
        var text = "Turned off. New terminals no longer follow the selected account."
        if backups > 0 {
            text += backups == 1 ? " Your backup is still there." : " Your backups are still there."
        }
        return text
    }

    // MARK: - Shell hook status in Settings

    public static let hookWordNotConnected = "Not connected"
    public static let hookWordConnected = "Connected"
    public static let hookWordOtherShell = "Connected for another shell"
    public static let hookWordByHand = "Connected (line added by hand)"
    public static let hookWordNeedsLook = "Needs a look"

    /// Keel's block is in a file the current shell does not read. `shellName` is nil for a shell Keel cannot set up.
    public static func hookNoteOtherShell(shellName: String?) -> String {
        guard let shell = shellName else {
            return "Keel's lines are in a file that your shell does not read. Turn this off, then add the line shown under Advanced yourself."
        }
        return "Keel's lines are in a file that \(shell) does not read. Turn this off, then on again for \(shell)."
    }

    public static let hookNoteByHand = "You added the line yourself, so Keel did not edit your file. To turn this off, remove that line from your shell file yourself."

    // MARK: - Claude hooks per account (Show limits and status)

    /// The switch's name and the one caption that goes under it wherever it appears (account row, Next steps).
    public static let limitsSwitchTitle = "Show limits and status"
    public static let limitsSwitchCaption = "Needed for Claude limits, 'needs you' alerts and pausing. Keel adds a status line and hooks to this account's Claude settings, with a backup."

    public static func disconnectClaudeTitle(label: String) -> String {
        "Stop showing limits for \(label)?"
    }

    public static func disconnectClaudeMessage(label: String) -> String {
        "Keel will put Claude Code's settings for \(label) back the way they were, so limits and status stop updating."
    }

    public static func disconnectClaudeDetails(file: String) -> [String] {
        [
            "Removes only hooks that mention keel-hook (and keel-guard, if Pause agents near a limit added it).",
            "Restores your original status line command, or removes Keel's if you had none.",
            "File: \(file)"
        ]
    }

    public static func connectClaudeTitle(label: String) -> String {
        "Show limits and status for \(label)?"
    }

    public static func connectClaudeMessage(label: String) -> String {
        "Keel will change Claude Code's settings for \(label) so it can show usage limits and what each session is doing."
    }

    public static func connectClaudeDetails(file: String) -> [String] {
        [
            "Nothing is sent anywhere.",
            "Sets the status line to a Keel script. Your current status line, if any, keeps running through it. Without one, Keel's shows the model, your limits and context.",
            "Adds Keel hooks for session events. Your existing hooks are kept.",
            "Saves a backup first: settings.json.keel-backup next to the file, or in Keel's folder (without secret values) when the file is reached through a link. Only Keel's entries change; the rest of the file stays as you wrote it.",
            "File: \(file)"
        ]
    }

    // MARK: - Editors that keep their account until restarted

    public static func restartEditorTitle(name: String) -> String {
        "Restart \(name)?"
    }

    /// - sessions: the agent sessions running inside the editor (`editorSessionName`). Quitting the editor ends them
    ///   (its terminals and its Claude Code or Codex extension go with it), so the card names them.
    public static func restartEditorMessage(name: String, account: String, sessions: [String] = []) -> String {
        let first = "\(name) will quit and reopen, so it starts with \(account)."
        guard !sessions.isEmpty else { return first }
        let shown = sessions.prefix(3).joined(separator: ", ")
        let more = sessions.count > 3 ? " and \(sessions.count - 3) more" : ""
        let what = sessions.count == 1 ? "the agent session" : "the \(sessions.count) agent sessions"
        return first + " This ends \(what) running in it: \(shown)\(more)."
    }

    /// One session in that list: "Claude Code in keel" (the agent and its folder's name), or the agent alone.
    public static func editorSessionName(agent: String, folder: String?) -> String {
        guard let folder = folder, !folder.isEmpty else { return agent }
        let name = (folder as NSString).lastPathComponent
        return name.isEmpty || name == "/" ? agent : agent + " in " + name
    }

    /// True when a session whose `host` (the app it runs in, from the process tree) is `host` runs inside `editor`.
    /// VS Code and VS Code Insiders both show up as "VS Code", so either matches it.
    public static func runsInside(editor: EditorApp, host: String?) -> Bool {
        guard let host = host, !host.isEmpty else { return false }
        if host == editor.name { return true }
        return host == "VS Code" && editor.name.hasPrefix("VS Code")
    }

    public static let restartEditorDetails = [
        "It quits the way Cmd-Q does: if you have unsaved work, it asks as usual.",
        "Keel waits up to a minute for it to quit, then opens it again.",
        "If it does not quit, Keel leaves it open."
    ]

    public static func restartEditorConfirm(name: String) -> String {
        "Restart \(name)"
    }

    public static func editorReopened(name: String) -> String {
        "\(name) reopened."
    }

    public static func editorDidNotQuit(name: String) -> String {
        "\(name) did not quit, so Keel left it open."
    }

    // MARK: - Settings > Accounts

    /// The button under the shared-login warning: "Sign in again in Personal". It opens a terminal as that account
    /// that runs `claude auth logout; claude auth login` (TerminalCommandRules.claudeReloginCommand).
    public static func signInAgain(label: String) -> String {
        "Sign in again in \(label)"
    }

    /// The title of that terminal window: "Personal · Sign in again".
    public static func reloginTerminalTitle(label: String) -> String {
        label + " \u{00B7} Sign in again"
    }

    /// The one calm note when something makes every account use one sign-in. `first` is the first finding;
    /// `more` the names of the others ("ANTHROPIC_PROFILE (launchctl)"), listed after it. The value is never shown.
    /// - accountLabel: for apiKeyHelper, the account whose settings.json has it (it only affects that account).
    public static func credentialOverrideNote(name: String, source: String, accountLabel: String?,
                                              more: [String]) -> String {
        var text: String
        if let label = accountLabel {
            text = "\(name) is set in \(source). While it is set, \(label) uses the key it gives instead of its own sign-in, so switching to \(label) does not change who Claude Code bills."
        } else if name == "ANTHROPIC_API_KEY" {
            // Docs (Authentication precedence): an interactive session asks once per folder whether to use the key and
            // remembers the answer; `claude -p` always uses it.
            text = "\(name) is set in \(source). Claude Code asks once in each account whether to use it. Where you said yes, and in every claude -p run, that key is billed instead of the account's sign-in."
        } else {
            text = "\(name) is set in \(source). While it is set, every account uses that one sign-in, so switching accounts does not change who Claude Code bills."
        }
        if !more.isEmpty { text += " Also set: " + more.joined(separator: ", ") + "." }
        return text
    }

    /// The quiet line when `claude --version` is older than 2.1.88.
    public static let claudeVersionNote = "Separate sign-ins per account need a recent Claude Code. Update with `claude update`."

    /// The line in an account's open row from `claude auth status`.
    public static let claudeLoginSignedIn = "Signed in"
    public static let claudeLoginNotSignedIn = "Not signed in"
    /// "Uses an API key (ANTHROPIC_API_KEY)"; `source` is the variable or apiKeyHelper when Keel found it.
    public static func claudeLoginApiKey(source: String?) -> String {
        guard let name = source else { return "Uses an API key" }
        return "Uses an API key (\(name))"
    }
    /// "Uses a token (CLAUDE_CODE_OAUTH_TOKEN)".
    public static let claudeLoginToken = "Uses a token (CLAUDE_CODE_OAUTH_TOKEN)"
    /// The button next to "Not signed in".
    public static let signInButton = "Sign in"

    /// The Codex part of the row of an account that uses the same Codex folder as another one: "Shares Default's
    /// Codex sign-in".
    public static func codexShared(with label: String) -> String {
        "Shares \(label)'s Codex sign-in"
    }

    /// The warning on the confirm card of "New terminals use the selected account" when the user's own file (or
    /// launchd) sets CLAUDE_CONFIG_DIR to the default folder. `source` is "~/.zshrc" or "launchctl"; `value` the
    /// folder as the screen shows it ("~/.claude"); `defaultName` the default account's name.
    public static func defaultConfigDirWarning(source: String, value: String, defaultName: String) -> String {
        let who = source == "launchctl" ? "Your launchctl environment" : "Your \(source)"
        return "\(who) sets CLAUDE_CONFIG_DIR to \(value). Claude Code treats that as a separate sign-in from leaving it unset, so with this on, new terminals for \(defaultName) may ask you to sign in again."
    }

    /// The message of the "New terminals use the selected account" card when the user's own file sets
    /// CLAUDE_CONFIG_DIR to a folder that is not ~/.claude: new terminals would leave that folder.
    public static func ownConfigDirWarning(path: String, activeName: String) -> String {
        "Your \(path) sets CLAUDE_CONFIG_DIR. With this on, new terminals use \(activeName) instead. If that folder"
            + " is another account, make it one first (Settings > Accounts > Other Claude folders, Separate account) and"
            + " select it."
    }

    /// The second button on that card: turn the hook on, and the default account keeps the user's value.
    public static let keepConfigDirButton = "Turn on and keep it"

    /// The line under Details that says what "Turn on and keep it" does.
    public static func keepConfigDirDetail(value: String, defaultName: String) -> String {
        "Turn on and keep it: \(defaultName) sets CLAUDE_CONFIG_DIR to \(value) exactly as your file does, instead of clearing it, so its sign-in stays the one you use now."
    }

    /// The line that opens the list of Claude folders that are not accounts. Folders, not accounts: the list holds
    /// folders that are part of an account (the same login) or ignored too, so "accounts" would count one login twice.
    /// Only the folders nobody chose for yet are counted as asking: "Other Claude folders on this Mac · 2 to choose";
    /// with every folder decided, a quiet "2 other Claude folders".
    public static func foundTitle(undecided: Int, total: Int) -> String {
        if undecided > 0 { return "Other Claude folders on this Mac \u{00B7} \(undecided) to choose" }
        return total == 1 ? "1 other Claude folder" : "\(total) other Claude folders"
    }

    // MARK: - Naming both accounts when the second one is added

    /// The caption under Add account while there is one account: what a second account is for, and that the person's
    /// login is already here. `email` is ~/.claude's login when Keel knows it.
    public static func addCaption(currentName: String, email: String?) -> String {
        let here = email.map { "You\u{2019}re already signed in here as \($0)." } ?? "Your current login is \(currentName)."
        return "For a second Claude login, like work and personal. " + here
    }

    /// The field for the current account's name, shown with the new one while there is one account, so the two never
    /// sit side by side as "Default" and "Work".
    public static let currentNameLabel = "Your current account"
    public static let newNameLabel = "New account"
    public static let newNamePlaceholder = "New account name, for example Client X"

    /// The naming card of a found folder that would become the second account.
    public static let currentNameOnCard = "And your current account is called"

    public static let codexChoiceNone = "None (Codex uses ~/.codex)"
    public static let codexNotPaired = "Not paired"

    /// "~/.codex-work (also Personal, Client X)": a folder another account already uses.
    public static func codexChoiceTitle(path: String, alsoUsedBy labels: [String]) -> String {
        labels.isEmpty ? path : path + " (also " + labels.joined(separator: ", ") + ")"
    }

    // MARK: - How switching works (the Add account card and the dropdown)

    /// One sentence and the detail lines, worded from the user's real settings.
    /// - terminalsFollow: the shell hook is on.
    /// - dockFollows: "Apps opened from the Dock use the selected account too" is on.
    public static func switchingHelp(terminalsFollow: Bool, dockFollows: Bool) -> (summary: String, detail: [String]) {
        var summary = "Pick an account here. Open terminals keep theirs; new ones follow once you turn on \"\(newTerminalsSwitch)\"."
        var detail: [String] = []
        if terminalsFollow {
            summary = "Pick an account here. New terminals use it; open ones keep theirs."
            detail.append("New terminal windows and tabs start as the account you pick.")
        } else {
            detail.append("New terminal windows and tabs start as the account you pick only after you turn on \"\(newTerminalsSwitch)\". Until then they use whatever your shell files set.")
        }
        detail.append("Terminals that are already open keep the account they started with.")
        if terminalsFollow || dockFollows {
            detail.append("VS Code and Cursor follow it after a restart; when you switch with the panel open, Keel offers one.")
        } else {
            detail.append("VS Code and Cursor keep their account: turn on \"\(newTerminalsSwitch)\", or \"Apps opened from the Dock use the selected account too\" under Advanced, so a restart can pick it up.")
        }
        if dockFollows {
            detail.append("Apps you open from the Dock use it when they next open (that setting is on).")
        } else {
            detail.append("Other apps opened from the Dock do not follow it (that setting is off).")
        }
        detail.append("Switching only changes which folder new sessions use. Sign-ins are never moved or copied.")
        return (summary: summary, detail: detail)
    }

    // MARK: - The Add account card

    public static func addTitle(label: String) -> String {
        "Add \"" + label + "\"?"
    }

    /// The card's one sentence for a new folder, with Codex (`addCardSentence` words the other cases).
    public static let addSentence = "Keel will make a new account for Claude Code and Codex, with its own sign-in. Your current account does not change."
    public static let addConfirm = "Add"

    /// The card's one sentence.
    /// - existingClaudePath: the Claude folder as shown ("~/.claude-work") when it is already on this Mac: Keel adds
    ///   it as it is, with whatever sign-in and history it holds, instead of saying "new".
    /// - codex: Codex is on this Mac, so the account gets a Codex folder too.
    public static func addCardSentence(existingClaudePath: String?, codex: Bool) -> String {
        if let path = existingClaudePath {
            return "\(path) is already on this Mac, so Keel adds it as it is, with its own sign-in and history. Nothing in it changes."
        }
        let tools = codex ? "Claude Code and Codex" : "Claude Code"
        return "Keel will make a new account for \(tools), with its own sign-in. Your current account does not change."
    }

    /// "new, empty" or "already there, used as it is": what happens to one of the two folders.
    public static func folderNote(created: Bool) -> String {
        created ? "new, empty" : "already there, used as it is"
    }

    /// "~/.claude-work (new, empty) and ~/.codex-work (already there, used as it is)"; only the Claude folder when
    /// `codexPath` is nil (Codex is not on this Mac).
    public static func addFolders(claudePath: String, claudeCreated: Bool, codexPath: String?,
                                  codexCreated: Bool) -> String {
        let claude = "\(claudePath) (\(folderNote(created: claudeCreated)))"
        guard let codex = codexPath else { return claude }
        return claude + " and \(codex) (\(folderNote(created: codexCreated)))"
    }

    /// About past sessions. `sourceLabel` is the account the copy comes from (empty when there is none).
    public static func addHistoryNote(sourceLabel: String) -> String {
        if sourceLabel.isEmpty {
            return "Each account keeps its own sign-in and its own history. Past sessions stay in the account they ran in; switch back to see them again."
        }
        return "Each account keeps its own sign-in and its own history. Past sessions in \(sourceLabel) stay there; switch back to see them again."
    }

    /// The numbered list under "What happens".
    /// - folderCount: 1 when only the Claude folder is set up (Codex is not on this Mac).
    public static func addSteps(folders: String, history: String, switchingSummary: String,
                                folderCount: Int = 2) -> [String] {
        [
            (folderCount == 1 ? "Keel sets up one folder: " : "Keel sets up two folders: ") + folders
                + ". Only you can open the new ones. Your current account is not changed.",
            "You sign in once inside the new account. Each Sign in button opens a terminal set to it and starts the sign-in; it finishes in your browser, which decides the account.",
            history,
            switchingSummary,
            "Sign-ins stay where they are: Keel never moves or copies them. To show who is signed in, it reads the email in .claude.json and asks Claude Code and Codex whether you are signed in. Switching only changes which folder new sessions use."
        ]
    }

    /// "Skills · 12": the row's title with how many things the current account holds for it.
    public static func copyRowTitle(_ title: String, count: Int) -> String {
        title + " \u{00B7} \(count)"
    }

    /// The note under the settings.json row, naming (never showing the values of) the keys left out.
    public static func copySettingsNote(keysLeftOut: [String]) -> String {
        var text = "Permissions, hooks and model choice. Keys and Keel's own hooks are left out."
        if !keysLeftOut.isEmpty {
            let shown = keysLeftOut.prefix(3).joined(separator: ", ")
            let more = keysLeftOut.count - 3
            var tail = ""
            if more > 0 { tail = " and \(more) more" }
            text += " Left out here: " + shown + tail + "."
        }
        return text
    }

    /// "Copy my commands and instructions from Work".
    public static func copyAllLabel(source: String) -> String {
        "Copy my commands and instructions from " + source
    }

    /// "Copy from Work".
    public static func copyHeading(source: String) -> String {
        "Copy from " + source
    }

    public static let copyOnceNote = "A one-time copy; later changes stay in each account."
    public static let neverCopied = "Never copied: sign-ins, history, connected tools."
    public static let neverCopiedDetail = "Sign-ins: .credentials.json, .claude.json, auth.json. History: projects/, sessions/, history.jsonl, Codex .sqlite files. Connected tools (MCP servers): inside .claude.json, config.toml and settings.json."

    // MARK: - Status lines

    /// What `codex login status` said about an account's own Codex folder.
    public enum CodexStatus: Equatable {
        /// The account has no Codex folder of its own.
        case noFolder
        case checking
        case signedIn
        case notSignedIn
        case unknown
    }

    /// "Claude signed in · Codex signed in", "Claude not signed in". The Codex part is left out for an account
    /// with no Codex folder of its own (it uses the shared ~/.codex; Advanced shows that).
    /// With `limitsOn` the line ends with "Limits on" or "Limits off" (Show limits and status for the account's
    /// Claude folder), so nobody has to open each row to see it; nil leaves that part out.
    /// - claudeSignedIn: nil when Keel cannot tell (Claude Code was not asked and nothing else decides it: an API key
    ///   or Bedrock account, or the moment after launch): the Claude part is left out, never guessed.
    /// - codexSharedWith: the name of the account whose Codex folder (and so sign-in) this one uses too; its
    ///   Codex part then says "Shares Default's Codex sign-in" instead.
    public static func statusLine(claudeSignedIn: Bool?, codex: CodexStatus, limitsOn: Bool? = nil,
                                  codexSharedWith: String? = nil) -> String {
        var parts: [String] = []
        if let signedIn = claudeSignedIn { parts.append(signedIn ? "Claude signed in" : "Claude not signed in") }
        if let owner = codexSharedWith {
            parts.append(codexShared(with: owner))
        } else {
            switch codex {
            case .noFolder: break
            case .checking: parts.append("Checking Codex")
            case .signedIn: parts.append("Codex signed in")
            case .notSignedIn: parts.append("Codex not signed in")
            case .unknown: parts.append("Codex not detected")
            }
        }
        if let on = limitsOn { parts.append(on ? "Limits on" : "Limits off") }
        return parts.joined(separator: " \u{00B7} ")
    }

    /// "Signed in as me@work.com · Acme" for the open row. `parts` are the email (or name) and the organisation.
    public static func signedInAs(_ parts: [String]) -> String {
        "Signed in as " + parts.joined(separator: " \u{00B7} ")
    }
}
