// TabTitleRules.swift
// Layer: KeelCore / Accounts (pure text, plus the small write of one file).
// "Show the account in terminal tab titles" (Settings > Advanced, off by default, `Config.accountInTabTitles`): a tab
// reads "Personal · fix-login", the account the agent runs as and what it works on, so Personal and Work tabs are told
// apart at a glance.
//
// Why it takes three pieces. Claude Code rewrites the tab title (OSC 0) about every second and has no setting for its
// wording, and a hook cannot write to the terminal itself. So, only while the setting is on:
//   1. the active-account files export CLAUDE_CODE_DISABLE_TERMINAL_TITLE=1 (Claude Code's own title is off; that also
//      ends its AI-made session titles, so the two never take turns) and, in an interactive shell, set
//      "<account> · <branch or folder>" at every prompt (`shellLines`). "Open terminal as" exports the variable too
//      (`TerminalCommandRules.setupCommand(tabTitles:)`). Never `launchctl`: an app from the Dock keeps its own title;
//   2. keel-hook.sh prints `{"terminalSequence":"\u001b]0;<title>\u0007"}` on SessionStart and UserPromptSubmit, and
//      Claude Code (2.1.141 and later, interactive sessions only) writes it for the hook. The headline there is the
//      session's /rename title (`session_title`) when it has one;
//   3. both look the account's name up by the shell's own CLAUDE_CONFIG_DIR (unset: `$HOME/.claude`) in one small list
//      Keel keeps, `Paths.tabTitlesFile` (`mapText`): one "<folder><TAB><account name>" line per Claude folder. Not
//      KEEL_ACCOUNT: a wrapper such as `CLAUDE_CONFIG_DIR=~/.claude-personal claude` changes the folder Claude Code
//      really uses, and only the folder says which account that is.
// The list exists only while the setting is on (AppModel+TabTitles writes and removes it); ActiveAccountWriter adds
// the title lines only while it exists, so with the setting off every file is byte for byte what it was before.
// The branch comes from `.git/HEAD` (walking up from the folder, a worktree's `.git` file followed), never a git
// process; main, master, trunk and develop say nothing, so the folder's name is shown instead.
import Foundation

extension Paths {
    /// "Show the account in terminal tab titles": one "<Claude folder><TAB><account name>" line per folder, read by
    /// the prompt function in the active-account files and by keel-hook.sh (TabTitleRules). Folder paths and account
    /// names only, 0600. Exists only while the setting is on.
    public var tabTitlesFile: String { supportDir + "/tab-titles" }
}

public enum TabTitleRules {

    /// The variable that turns Claude Code's own tab title off (it also ends its AI-made session titles).
    public static let disableVariable = "CLAUDE_CODE_DISABLE_TERMINAL_TITLE"
    /// Between the account and the headline: "Personal · fix-login".
    public static let separator = " \u{00B7} "
    /// The longest account name in a title (the same limit as an account's name).
    public static let maxLabelLength = 24
    /// Branches that say nothing about the work: the folder's name is shown instead.
    public static let plainBranches = ["main", "master", "trunk", "develop"]

    // MARK: - Names

    /// An account name fit for a title: control characters (line breaks, tabs, escapes) removed, cut to 24 characters.
    /// Emoji keep their joiners (only the `Cc` category goes).
    public static func label(_ text: String) -> String {
        var kept = String.UnicodeScalarView()
        for scalar in text.unicodeScalars where scalar.properties.generalCategory != .control {
            kept.append(scalar)
        }
        let trimmed = String(kept).trimmingCharacters(in: .whitespaces)
        return String(trimmed.prefix(maxLabelLength)).trimmingCharacters(in: .whitespaces)
    }

    /// The name a tab shows for an account: the name every screen shows (`AccountText.displayName`).
    public static func label(for account: Account) -> String {
        label(AccountText.displayName(account))
    }

    /// The names the titles can start with, for `TerminalTitleRules.clean` (empty names left out).
    public static func labels(of accounts: [Account]) -> [String] {
        accounts.map { label(for: $0) }.filter { !$0.isEmpty }
    }

    // MARK: - The folder list

    static let mapHeader = "# Written by Keel for terminal tab titles: Claude folder, a tab, the account's name. No login."

    /// The text of `Paths.tabTitlesFile`: a comment line, then "<folder><TAB><name>" for every account's Claude folder
    /// and every folder counted as part of an account (`linkedFolders`: folder -> account id, the owner's name). The
    /// default account's line is `<home>/.claude`, what an unset CLAUDE_CONFIG_DIR means, plus the text the user keeps
    /// (`keepDefaultConfigDir`) when it differs. Folders are written without a trailing "/" (both readers drop one), and
    /// also in their `ProfileDiscovery.matchKey` spelling when that differs. A folder holding a tab or a line break is
    /// left out (it would break the line). The first line for a folder wins.
    public static func mapText(accounts: [Account], linkedFolders: [String: String], home: String,
                               keepDefaultConfigDir: String? = nil) -> String {
        var lines = [mapHeader]
        var seen = Set<String>()
        func add(_ folder: String, _ name: String) {
            for spelling in [ProfileDiscovery.normalize(folder), ProfileDiscovery.matchKey(folder)] {
                if spelling.isEmpty || seen.contains(spelling) { continue }
                if spelling.contains(where: { $0 == "\t" || $0.isNewline }) { continue }
                seen.insert(spelling)
                lines.append(spelling + "\t" + name)
            }
        }
        for account in accounts {
            let name = label(for: account)
            if account.isDefault {
                add(home + "/.claude", name)
                if let kept = keepDefaultConfigDir, !kept.isEmpty { add(kept, name) }
            }
            add(account.claudeDir, name)
        }
        for (folder, id) in linkedFolders.sorted(by: { $0.key < $1.key }) {
            guard let owner = accounts.first(where: { $0.id == id }) else { continue }
            add(folder, label(for: owner))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Writes `text` to `Paths.tabTitlesFile` (atomically, 0600), or removes the file when `text` is nil (the setting
    /// is off). Returns whether the file exists afterwards. Throws when it cannot be written or removed.
    @discardableResult
    public static func sync(_ text: String?, paths: Paths) throws -> Bool {
        let fm = FileManager.default
        let file = paths.tabTitlesFile
        if let text = text {
            try paths.ensureSupportDirs()
            try text.write(toFile: file, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file)
        } else if fm.fileExists(atPath: file) {
            try fm.removeItem(atPath: file)
        }
        return fm.fileExists(atPath: file)
    }

    // MARK: - Shell lines

    /// The line that turns Claude Code's own title off (`export` for sh, zsh and bash; `set -gx` for fish).
    public static func disableLine(fish: Bool) -> String {
        fish ? "set -gx \(disableVariable) 1" : "export \(disableVariable)=1"
    }

    /// The lines added to the end of the active-account files while the setting is on: the variable, then (interactive
    /// shells only) the title at every prompt. `mapPath` is `Paths.tabTitlesFile`.
    ///
    /// sh / zsh / bash: `_keel_title` prints `ESC ] 0 ; <title> BEL`. zsh runs it before each prompt and each command
    /// (`add-zsh-hook precmd` and `preexec`, which never adds it twice); bash puts it first in PROMPT_COMMAND, once.
    /// Another sh only gets the variable. fish: `fish_title` (fish sets the title from its output) is replaced only
    /// while it is fish's own (`functions --details` names fish's data folder, `embedded:` or nothing), so a title of
    /// the user's own always wins.
    public static func shellLines(fish: Bool, mapPath: String) -> [String] {
        let header = [
            "",
            "# Tab titles (Settings > Advanced > Show the account in terminal tab titles): Claude Code's own title is off,",
            "# and each prompt sets \"<account> \u{00B7} <branch or folder>\". The account comes from this shell's CLAUDE_CONFIG_DIR.",
        ]
        return header + (fish ? fishLines(mapPath: mapPath) : shLines(mapPath: mapPath))
    }

    private static func shLines(mapPath: String) -> [String] {
        let map = ShellHookRules.quote(mapPath)
        let dot = "\u{00B7}"
        let plain = plainBranches.joined(separator: "|")
        return [
            disableLine(fish: false),
            "_keel_title() {",
            "  local d=\"\" l=\"\" f=\"\" n=\"\" g=\"\" h=\"\" b=\"\" t=\"\"",
            "  d=\"${CLAUDE_CONFIG_DIR:-$HOME/.claude}\"",
            "  d=\"${d%/}\"",
            "  if [ -r \(map) ]; then",
            "    while IFS='\t' read -r f n; do",
            "      if [ \"$f\" = \"$d\" ]; then l=\"$n\"; break; fi",
            "    done < \(map)",
            "  fi",
            "  d=\"$PWD\"",
            "  while [ -n \"$d\" ]; do",
            "    if [ -f \"$d/.git/HEAD\" ]; then g=\"$d/.git\"; break; fi",
            "    if [ -f \"$d/.git\" ]; then",
            "      IFS= read -r g < \"$d/.git\"",
            "      g=\"${g#gitdir: }\"",
            "      case \"$g\" in /*) ;; *) g=\"$d/$g\" ;; esac",
            "      break",
            "    fi",
            "    case \"$d\" in */*) d=\"${d%/*}\" ;; *) d=\"\" ;; esac",
            "  done",
            "  if [ -n \"$g\" ] && [ -r \"$g/HEAD\" ]; then IFS= read -r h < \"$g/HEAD\"; fi",
            "  case \"$h\" in \"ref: refs/heads/\"*) b=\"${h#ref: refs/heads/}\" ;; esac",
            "  case \"$b\" in \"\"|\(plain)) b=\"${PWD##*/}\" ;; esac",
            "  [ -n \"$b\" ] || b=\"/\"",
            "  if [ -n \"$l\" ]; then t=\"$l \(dot) $b\"; else t=\"$b\"; fi",
            "  t=\"${t//[[:cntrl:]]/}\"",
            "  printf '\\033]0;%s\\007' \"$t\"",
            "}",
            "case $- in",
            "  *i*)",
            "    if [ -n \"${ZSH_VERSION:-}\" ]; then",
            "      autoload -Uz add-zsh-hook 2>/dev/null && add-zsh-hook precmd _keel_title && add-zsh-hook preexec _keel_title",
            "    elif [ -n \"${BASH_VERSION:-}\" ]; then",
            "      case \";${PROMPT_COMMAND:-};\" in",
            "        *\";_keel_title;\"*) ;;",
            "        *) PROMPT_COMMAND=\"_keel_title${PROMPT_COMMAND:+;$PROMPT_COMMAND}\" ;;",
            "      esac",
            "    fi",
            "    ;;",
            "esac",
        ]
    }

    private static func fishLines(mapPath: String) -> [String] {
        let map = ShellHookRules.fishQuote(mapPath)
        let dot = "\u{00B7}"
        let plain = plainBranches.joined(separator: " ")
        return [
            disableLine(fish: true),
            "if status is-interactive",
            "    set -l _keel_where (functions --details fish_title 2>/dev/null)",
            "    set -l _keel_stock 0",
            "    switch \"$_keel_where\"",
            "        case '' n/a 'embedded:*'",
            "            set _keel_stock 1",
            "    end",
            "    if set -q __fish_data_dir[1]; and string match -q -- \"$__fish_data_dir/*\" \"$_keel_where\"",
            "        set _keel_stock 1",
            "    end",
            "    if test $_keel_stock = 1",
            "        function fish_title",
            "            set -l d \"$CLAUDE_CONFIG_DIR\"",
            "            test -n \"$d\"; or set d \"$HOME/.claude\"",
            "            set d (string replace -r '/$' '' -- \"$d\")",
            "            set -l l ''",
            "            if test -r \(map)",
            "                for line in (command cat \(map) 2>/dev/null)",
            "                    set -l p (string split -m 1 \\t -- \"$line\")",
            "                    if test \"$p[1]\" = \"$d\"; and set -q p[2]",
            "                        set l \"$p[2]\"",
            "                        break",
            "                    end",
            "                end",
            "            end",
            "            set -l g ''",
            "            set -l w \"$PWD\"",
            "            while test -n \"$w\"",
            "                if test -f \"$w/.git/HEAD\"",
            "                    set g \"$w/.git\"",
            "                    break",
            "                else if test -f \"$w/.git\"",
            "                    set -l x (command head -n 1 \"$w/.git\" 2>/dev/null)",
            "                    set g (string replace 'gitdir: ' '' -- \"$x\")",
            "                    string match -q -- '/*' \"$g\"; or set g \"$w/$g\"",
            "                    break",
            "                end",
            "                string match -q -- '*/*' \"$w\"; or break",
            "                set w (string replace -r '/[^/]*$' '' -- \"$w\")",
            "            end",
            "            set -l b ''",
            "            if test -n \"$g\"; and test -r \"$g/HEAD\"",
            "                set -l h (command head -n 1 \"$g/HEAD\" 2>/dev/null)",
            "                if string match -q -- 'ref: refs/heads/*' \"$h\"",
            "                    set b (string replace 'ref: refs/heads/' '' -- \"$h\")",
            "                end",
            "            end",
            "            if contains -- \"$b\" '' \(plain)",
            "                set b (string replace -r '.*/' '' -- \"$PWD\")",
            "            end",
            "            test -n \"$b\"; or set b /",
            "            set -l t \"$b\"",
            "            test -n \"$l\"; and set t \"$l \(dot) $b\"",
            "            string replace -ra '[[:cntrl:]]' '' -- \"$t\"",
            "        end",
            "    end",
            "end",
        ]
    }
}

/// The words of "Show the account in terminal tab titles" (Settings > Advanced) and its toasts.
public enum TabTitleText {
    public static let settingTitle = "Show the account in terminal tab titles"
    public static let settingCaption = "Tabs read \"Personal \u{00B7} fix-login\". In terminals Keel sets up, Claude Code's own tab "
        + "title is turned off so the two don't take turns. In Cursor and VS Code, set the terminal tab title to "
        + "${sequence} to see it."
    public static let turnedOn = "New terminals show the account in their tab title. Terminals that are open now keep "
        + "their title until you open a new one."
    public static let turnedOff = "New terminals show Claude Code's own tab title again."
}
