# Changelog

All notable changes to Keel. Versions follow [Semantic Versioning](https://semver.org).
Keel was called Tend before v0.9.0.

## [Unreleased]

## [1.0.4] - 2026-12-17

- **Fixed: Keel could keep the CPU busy and open slowly.** With a second display, redrawing the menu bar icon set off another redraw, again and again: Keel used about 90% CPU all the time, so the icon, the panel and clicks were slow. The icon is now redrawn only when its picture, tooltip or spoken value really changes, and only when the menu bar really switches between light and dark.
- **Fresher numbers when you look.** The refresh when Keel starts and when the panel opens now runs ahead of background work, so a busy Mac (agents compiling, memory pressure) doesn't keep you waiting for them.
- **Cleanup: "Remove N anyway" stays in view.** For ticked kept-safe worktrees the red button is now in the pinned bar at the bottom, not at the end of the list.

- **Folder questions from macOS, explained.** The first setup screen now says macOS may ask to let Keel into Desktop, Documents, Downloads or iCloud Drive: Keel only reads branch names, repos and skills there, and Don't Allow is fine. The site's FAQ and privacy page say the same.

## [1.0.3] - 2026-12-09

- **Keel's own memory on the Memory tab.** The last line says what Keel itself uses ("Keel itself uses 59 MB memory · 37 MB on disk").
- Version numbers and Keel's own memory line no longer show gaps around the digit 1.
- **Chats Cursor or VS Code left behind, gathered in one place.** A new chat, a closed tab or Reload Window can leave the Claude Code extension's old chat running, doing nothing. Keel no longer lists each one as an idle session: the Now tab shows one line, "49 chats left behind by Cursor · 9.8 GB", and the Memory tab one group, "Left behind by Cursor", with a single **Stop** behind a confirm card. Chats the editor let go of are named as such; one that may still be open in a tab is listed only after hours of quiet, and the newest chat of each folder is always kept. Their conversations stay saved.
- **Update now.** When a new version is out, Settings offers **Update now**: Keel downloads it, checks it comes from the same developer and is the release GitHub published, and restarts by itself, with no disk image to open. It needs a Keel that is signed by its developer and in Applications; otherwise **Download** works as before.
- **Chats left behind show up right after Keel starts, and can be stopped for you.** Keel now reads when each chat's conversation file last changed (only the time, never the file), so a chat left behind hours ago is listed at once instead of hours after Keel starts. Two copies of one chat after Cursor restarts its extensions, and spare workers older extension versions never used, are now recognised too ("Another copy of this chat took over · quiet 12 h"). Opt-in, Settings › Memory › **Stop chats editors left behind**: Keel stops only chats whose editor window is gone, after 10 quiet minutes, and says so on the Memory tab ("Keel stopped 12 chats Cursor left behind · 2.4 GB freed"); a chat that may still be open in a tab always waits for you.
- **Terminal Codex rows stay right when Codex also runs in Cursor.** The Codex extension (and the Codex and ChatGPT apps) run a Codex server of their own; when it had started before the terminal one, terminal Codex sessions were matched with the extension's chats and read Idle. Keel now pairs terminal sessions only with the terminal daemon of their Codex folder, sees the Codex and ChatGPT apps' own server, and reads Codex limits from the folder the extension writes to when you only use Codex there.
- **Asks that no longer hold anything up.** Codex shows its own approval prompt only after Keel's hook lets go, in a terminal, Cursor or the Codex app, and so does a background Claude subagent: Keel now waits 30 seconds for those instead of 2 minutes. A Claude Code request answered in the terminal or in Cursor's panel leaves Keel as soon as that turn ends, instead of showing Allow for something already decided.
- **The account in your terminal tab titles.** Opt-in, Settings › Advanced › **Show the account in terminal tab titles**: tabs read "Personal · fix-login" (the account, then the session's /rename title, the branch or the folder), so Personal and Work tabs are told apart at a glance. In terminals Keel sets up, Claude Code's own tab title is turned off so the two don't take turns; in Cursor and VS Code, set the terminal tab title to `${sequence}` to see it. Off, every file is exactly as before. The setup now has a step for it too, tagged Optional, for people with two or more accounts: **Name terminal tabs by account?** with Not now / Turn on.
- **Open terminal as puts you in the new window.** Keel brings the terminal app forward first and only then opens the window, so the new window takes the keyboard, not an older window of another account (Terminal and iTerm2, also when the app was not running). The panel closes before the window opens.
- **The new window says who it is.** "Keel: this terminal uses Personal. Claude Code here reads ~/.claude-personal, signed in as me@x.com.", and that another account shares the login when it does. It also names, never shows, a credential variable set in that shell, says when `claude` is an alias, function or script that picks its own folder, and checks CODEX_HOME as well as CLAUDE_CONFIG_DIR.
- **Two accounts on one login, said where you look.** When two folders are signed in to the same Claude login, the Now tab says so at the top ("Work and Personal use the same Claude login", with the email) with **Sign in again**, and so does the menu bar tooltip. Sign in again shows a confirm card first (nothing in the folder is deleted; sign out of claude.ai in the browser first). Close the line, or **Keep both** in Settings, when you use them on one login on purpose; **Warn me again** brings it back. One email with a personal plan and a Team seat counts as two logins.
- **Copy command for another terminal.** Right-click an account in the switcher: the setup line goes to the clipboard for Warp, Ghostty or any terminal Keel cannot open.
- **Fewer false alarms about your shell file.** `CLAUDE_CONFIG_DIR=… claude` (a wrapper such as `claude-personal`) sets the folder for that command only, so Keel no longer reads it as "your terminals use this folder". The Dock setting's caption now says VS Code and Cursor read your shell setup when they start.
- **Check now.** Settings › Advanced › Updates shows your version with a **Check now** button: one check right away, whatever the once-a-day schedule says, and a line under it with the answer ("You have the newest version, Keel 1.0.1.", "Keel 1.1.0 is out. Download it at the top of Settings.", or why it couldn't check). It works with "Check for updates" off too, since the click is the ask.
- **Jump goes where the session is, or says it can't.** Terminal and iTerm2 rows still jump to the exact tab. A chat in Cursor or VS Code opens that editor's window for its folder (**Open Cursor**), other terminals and apps come forward (**Switch to Warp**), and a permission request names the app ("Answer in Cursor"). A chat the editor has let go of (after a reloaded window or a closed chat) has no Jump and says "Detached from Cursor · nothing to jump to" instead of bringing the wrong window forward.

## [1.0.2] - 2026-12-08

- **Usage from the VS Code extension shows up.** The extension (and the Claude desktop app) never runs Claude Code's status line, so someone who works there saw the numbers of their last terminal session, hours or days old. Keel now also reads the usage Claude Code saves in each account's `.claude.json` (the extension saves it too) and shows whichever reading is newer, with its own "as of" time. Only numbers saved for the login now in that folder count. Read-only: no token, no network, and nothing runs Claude Code.
- **A warning when Keel's status line is off.** When an account's numbers come only from that saved usage, its card says so in amber, "These numbers can be behind: Keel's status line is off for Personal.", with **Turn on** and a "How to fix" line. The same when the status line is on but cannot run (its script is missing or it was removed from settings.json).
- **Faster releases, nothing stored.** A release no longer runs the tests again when CI already passed on the same code, and builds Apple silicon and Intel side by side. CI keeps no disk image, and only the newest canary is kept.

## [1.0.1] - 2026-12-08

- **"Not signed in" where you see the account.** An account that is not signed in to Claude says so at the top of its
  card on the Now tab ("Personal isn't signed in to Claude yet.", with one account "Claude isn't signed in yet.") with
  **Sign in**, in place of "Keel can't see Personal's usage yet". The same for Codex ("Codex isn't signed in for
  Personal yet."). A folded account's line ends "not signed in", its row under the account pill gets an amber "Claude
  not signed in · Sign in" line you can click, and the menu bar tooltip says "Claude isn't signed in for Personal".
  Keel says it only when it knows (Claude Code said so, or Claude Code never ran in that folder), never as a guess, and
  not while a key variable or an apiKeyHelper may stand in for a sign-in. Keel does not ask Claude Code any more often.
  Where Keel cannot tell (an API key or Bedrock account, or the moment after launch), an account's grey status line in
  Settings and under the account pill now leaves the Claude part out instead of saying "Claude not signed in".
- **The account's shown name in terminals.** `KEEL_ACCOUNT` (in the active-account files, the terminal lines and Keel's
  status line) is now the name Keel shows: `~/.claude`'s account saved as "Default" by an older Keel is "Personal" there
  too. A plain **Open terminal as** ends with one line saying which account the window uses, or that your shell setup
  changed `CLAUDE_CONFIG_DIR`.
- **A status line you can see.** When you had no status line of your own, turning on Show limits and status used to
  show only the model name. Keel's status line now shows `Work · Opus 4.5 · Worktree: fix-login · 5-hour: 38% ·
  Week: 12% · Context used: 41%`: the account, the model, the worktree, your limits and how full the context is,
  leaving out what is not known, with the reset time from 70% of the 5-hour limit ("5-hour: 82%, resets 4:10 pm").
  With an API key, the session's cost instead of limits. Your own status line, if you have one, still runs as before.
- **The setup remembers each step.** Keel notes which setup steps you have been through, so an update that adds one
  shows only that step: the next time you click the Keel icon (never popped up while you work), in place of the Now
  tab, marked "New in Keel · 1 of 2", with **Later** at the top right (back on the next launch). Updating from 1.0.0
  shows the folders screen (with a second Claude folder or account) and "Back up your settings first", nothing else;
  a run without "You're set." ends with a short "All set.".
- **New terminals in the setup.** With two or more accounts, the setup asks "Should new terminals use the account you
  pick?" after the folders screen. It shows the exact lines Keel adds and the file (for example `~/.zshrc`); **Turn on**
  backs the file up first and adds them, the same as Settings > Accounts, and **Not now** goes on. People who update
  with two accounts see it once as "New in Keel".
- **Turn on Keel's status line, when it is off.** After an update (and in Run setup again), an account whose status
  line is off, replaced by another one, or missing Keel's script gets a setup step: one row per account with its state,
  then **Turn on for N accounts** (the usual card and backup; your own status line keeps running through Keel's).
- **See how Claude Code will look.** The setup shows a small drawn terminal with Keel's status line under a prompt
  (with sample values), and says your own status line stays if you have one.
- **"Not signed in to Claude yet"** on the setup's folder rows when Keel knows a folder has no sign-in (and "Codex: not
  signed in yet" for an account's Codex folder), with where to sign in after setup. When Keel cannot tell, it says
  nothing.
- **Run setup again** (was "Play introduction" in Settings > Advanced) is also in the menu bar icon's right-click menu.
  Every step that applies shows again, nothing ticked, and nothing changes until you confirm it.
- **The folders screen covers your accounts too.** Each account besides `~/.claude`'s gets Separate account (what it
  is now) / Part of <account> / Ignore. Part of is ticked when Keel thinks two accounts use one login, with the reason
  ("Signed in as the same login as Work"); Continue shows the same confirm card as Settings (Count as part of, or
  Remove for Ignore), and only Keel's list changes. This replaces the separate one-time "One login, one account" review.
- **Back up your settings first**: a new, recommended step in the setup, before Keel changes anything. It lists what
  goes into the backup (each Claude folder Keel will use, `~/.claude.json` without your prompt history, Codex) and what
  never does (sign-ins, conversations, secret values, shell files), and saves it in Keel's Backups folder on this Mac.
  **Back up now** shows "Backed up: N files" with Show in Finder (the newest backup when it already holds the same
  files); **Skip** goes on without it. The setup now counts "1 of 4" ("1 of 5" with the folders step), and with
  nothing ticked the first button says Continue.
- **Settings is sorted by subject**: Accounts, Agents, Usage limits, Memory, Mac, Appearance, Backups and a smaller
  Advanced. Each number sits under its switch and shows only while the switch is on; rows that cannot apply on your
  Mac are left out (Codex rows without Codex, battery rows on a desktop Mac, API-key steppers on a plan); an error shows
  in red right under the control that caused it, not at the top. "Pause agents at" uses the Now tab's words (Don't
  pause | At 90% | Different) and shows the 5-hour and weekly levels right away; At 90% no longer clears your budgets.
- **With two or more accounts, "needs you" and "finished" notifications name the account** ("Claude Code in api needs
  you (Work)"), so you know which one to go to.
- **"Something grows fast" can be turned off** (Settings > Memory). Its GB level shows under the switch while it is
  on; off stops only the notification, the Memory tab still shows the card.
- **Notification settings in Agents**: "An agent needs you" with Send test and an honest line (no more "Keel always
  tells you" when it can't), "Other notifications" and **Quiet hours** with From and Until.
- **Move Keel to Applications?** Opened from the disk image or Downloads, Keel offers once to put itself in Applications
  (a copy from the disk image, a plain move from Downloads; an older Keel there is replaced only if you say so and goes
  to the Trash), then opens from there. Settings > Mac keeps the button.
- **Opening Keel again shows the panel** (a double-click in Applications or Spotlight used to do nothing).
- **Keyboard on cards**: a card takes the keyboard focus and keeps Tab inside; Return presses the main button of Add
  account, Compare and Use everywhere; a destructive confirm card confirms with Command-Delete. Esc finishes the setup
  on its last screen. Switching tabs or opening Settings starts at the top.
- Open at login waiting for your approval reads on, with Open Login Items under it; from the disk image it is off and
  dimmed, in Settings and on the setup's last screen. Esc on the Move to Applications card is Not now. "Show in Finder" for a temporary copy shows the copy you opened.
- **Each account shows only its own usage.** Numbers, reset times, the 14-day chart, the credits line and pauses come
  from the account's own Claude folder and the folders you counted as part of it, never from another account that
  only seems signed in to the same login (that now only warns, in Settings). Two such accounts get two cards, and a
  pause from one account's numbers no longer pauses the other. An account whose status line is not on shows no
  numbers: its card says "Keel can't see Personal's usage yet. Turn on to show its limits." with one **Turn on** for
  that account (and "usage not on" when it is folded under Other accounts). Usage recorded earlier under one merged
  account stays with the first account.
- **One Claude login is one account.** A second Claude folder signed in to the same login is now *part of* that
  account everywhere (switcher, menu bar, Now, Memory, Skills, pauses) once you say so, and **Part of** can name any
  account, not only the first one. If an older Keel made two accounts from one login, Settings and the setup's folders screen after updating offer
  **Count Personal as part of Default** (a confirm card; only Keel's list changes, no folder or sign-in is touched).
  **Show limits and status** on an account now covers its part-of folders too. **Ignore** is remembered, so the list
  of other Claude folders counts only the ones still to choose, and shows each folder's path.
- **No account controls until you have a second account.** With one account there is no account pill, dropdown,
  "Current" label, colour dot or terminals switch. Adding the second account asks you to name both.
- **`~/.claude` is named from your login** (your organisation, else "Personal"); the word "Default" no longer appears.
  It is marked **Always kept**: "Keel always keeps this folder: you can rename it, not remove it. Keel never moves or
  deletes anything in it." If an older Keel let you remove it, it comes back.
- **A Claude folder your shell points at is found right away**, even when it is not called `~/.claude-*` and no session
  has run in it yet.
- **Esc while renaming an account puts the old name back** instead of saving half a name. The Remove card says when
  Keel's status line and hooks stay in that folder's settings.json.

- **The menu bar shows the account you use.** One Claude badge and one Codex badge, both of the account in use, never
  "+1". Another account shows up only when it needs you: the amber mark, and the tooltip's first line names it
  ("Claude Code in api needs you (Work)"). The tooltip also lists accounts paused by Keel, and says "5-hour" instead of
  "5 h".
- **Waiting for you, at the top of Now.** Every session that needs you, from every account (a question, a permission
  prompt, a subagent that may be stuck), is one row there with **Jump**, next to the permission requests; account
  cards keep a count ("1 needs you, above"). With two or more accounts each row names its account. Lines above it say
  when Keel can't tell you: notifications off, a folder where Show limits and status is off while Claude Code runs
  there (**Turn on**), or a missing question entry.
- **One account, no account names.** With one account the card is "Claude", the section is "Limits and sessions",
  the badge is "C", and the menu bar's right-click menu has no Use account or Open terminal as. Memory, Skills,
  resets, credits and pause notifications name an account only when there are two. A folder you chose to Ignore gets
  no card, badge, Turn on or Skills listing; its sessions are under Other sessions. Skills no longer counts Keel's own
  hooks as yours.
- **Esc in the setup goes back** (Skip on the first screen) instead of closing the panel, and Esc in a text field
  undoes the typing before it closes anything.

- **Calmer notifications.** Two levels: **Right away** (with sound) when an agent needs you now, Keel paused an agent
  at a limit, memory is very tight or sleep was left off; **Later** (silent) for everything else, collected into one
  notification at most once an hour and held from 10 pm to 8 am. A notification is taken back as soon as it stops
  being true (the session ended, the prompt's turn is over, memory freed up, the pause lifted). Every notification
  names a session the way its Now row does: "Claude Code in API refactor needs you".
- **Keel tells you when it couldn't tell you.** If an agent needs you while notifications are off for Keel, have no
  banner, or were never allowed, the Now tab and the menu bar say so once, with the button that fixes it.
- **Questions and permission prompts are announced within a second**, and no longer missed when a subagent keeps
  working in the same session. With **Answer permission prompts in Keel** on, a question or an MCP form is never held
  back waiting for a permission request.
- **Lid-closed mode asks for your password only when you press Start lid-closed mode.** The prompt no longer opens by
  itself when agents start working. A card offers to remove the startup file an interrupted run left behind.
- **Agent Awake says what happened:** "turned off after 4 hours", or "is waiting" while the Mac is hot or the battery
  is low. "Your Mac slept" blames the lid only on a MacBook.

- **Your settings files stay as you wrote them.** When Keel adds or removes its entries in a Claude `settings.json` or
  a Codex `hooks.json`, only those entries change: your key order, spacing and final newline stay, so a dotfiles
  repository shows Keel's lines and nothing else. Turning everything off gives the file back byte for byte. A file
  Keel created behind a link is never deleted, and a file Keel may not write is left alone before any backup is made.
- **No raw secrets in Keel's folder.** The copy Keel keeps of a linked settings file in
  `~/Library/Application Support/Keel/link-backups/` no longer holds secret values (`env` keys, headers); copies from
  earlier versions are cleaned at launch. The `.keel-backup` next to a file is still an exact copy.
- **A prompt is no longer missed while a subagent works.** A subagent's next step used to replace the record of a
  permission prompt or question before Keel read it, so no notification came. Now it waits until the session itself
  moves on.
- **Allow only for what Keel shows in full.** Permission prompts for a file edit, a web fetch or an MCP or other tool
  no longer offer Allow in Keel, because Keel shows only part of them (the file, the site, the tool's name). Answer them
  in the terminal; Deny still works from Keel. Shell commands and web searches are unchanged. The Codex `/hooks` hint
  goes away once a request from Codex reaches Keel.
- **Backups.** Keel copies your Claude and Codex settings (without secret values, sign-ins or conversations) to
  `~/Library/Application Support/Keel/Backups/` at the first launch, before it changes a settings file or a Codex
  `hooks.json`, before Add account, Use everywhere, a skills sync and a shell hook change, and when you press
  **Back up now** in Settings > Backups. Restore by copying a file back.
- **Edits of your files never lose anything.** Turning off **Show limits and status** puts your own status line back
  exactly, even when the folder is a link. If a settings file changes while Keel edits it, Keel starts again from the
  new file instead of writing over it; two copies of Keel never edit at once. A file that is read-only, locked or
  hard-linked is left alone, with a note saying why. A status line script you changed yourself is kept as a copy
  before Keel updates it. Codex's `hooks.json` keeps your hooks where they were, so Codex keeps trusting them.
- **Claude folders found at setup.** When Keel finds more than `~/.claude`, the setup asks what each one is: a
  separate account, the same login as Default, or ignore. `~/.claude` is always the Default account and can't be
  removed, and Settings says so next to it.
- **The Now tab shows the account in use.** With two or more accounts, only the active account's Claude and Codex
  cards are shown (the Codex it uses, also when that sign-in is another account's); the others are one line each.
- **A warning when the status line is off.** Keel reads limits from Claude Code's status line. When it is gone from
  settings, its script is missing, a project's settings replace it, or no numbers arrive, the card says so, with
  **How to fix** and **Turn on again**.
- **Safer sign-in.** **Sign in to Claude** runs `claude auth login` only when the new terminal really uses the
  account's folder, and says first that the browser decides which account signs in. If macOS doesn't let Keel open
  Terminal, Keel says so and **Copy sign-in command** gives a line that works in any terminal. Keel's own sign-in
  check never stops Claude Code mid-refresh, and never runs while that account has a session open. A new account
  shows a checklist of what's left; no Codex folder is made when Codex isn't installed.
- **Open at login works on more Macs.** When macOS doesn't start Keel at login (a copy run from the disk image, or a
  build macOS won't register), Keel says why under the switch and, where it can, uses a small launch agent instead.
- **One account to start with.** The first launch makes only the Default account; other Claude folders Keel finds
  are listed under Settings › Accounts › Found on this Mac until you add them. Before, every folder became an
  account, which showed one person as two.
- **One card per Claude login.** Two accounts signed in to the same Claude login are shown as one card on the Now tab,
  with the sessions of both.
- **Remove an account from the account list.** Hover over an account in the list under the header pill and click the
  trash icon, or right-click it. Keel asks first, and only removes it from its list; the folders stay.
- **Website.** The download note and the first-open steps start with "drag Keel to Applications". The accounts copy
  says one Claude login is one account, the menu bar shows the account in use, and new terminals follow a pick only
  once **New terminals use the selected account** is on. The setup is "a few screens" (four with more Claude folders).

## [1.0.0] - 2026-12-07

- **Removing an old worktree keeps its branch.** Cleanup now only removes the folder (and git's record of it). To
  also delete fully merged branches, tick **Delete merged PR branches** (`git branch -d`) above the button; it is off
  by default and Keel remembers it.
- **Keel is now licensed under the GNU GPL v3 or later** (it was MIT). It stays free and open source; copies and
  changed versions that are shared must stay open under the same license.
- Keel no longer asks for sponsorship or coffee; the setup's last screen and Settings only offer to star Keel on GitHub.
- **Each account's menu bar badge takes its colour.** With two or more Claude accounts, the badge of each one is filled
  with its colour from Settings > Accounts (blue, purple or pink); the letter stays, and the numbers still turn amber and
  red near a limit. Turn it off in Settings > Appearance > **Colour account badges in the menu bar**.
- **Safer account fixes.** On a Claude Code older than 2.1.88 (one sign-in for every folder), **Sign in again** is no
  longer offered, since signing out one account there would sign out all of them. fish universal variables
  (`set -Ux`, in `fish_variables`) are now checked for credential variables too, by name only. The Add-account card says
  Keel asks Claude Code and Codex whether you are signed in.
- **Leftovers are more careful.** A server started in the background from a terminal tab that is still open, and your
  own LaunchAgents, are never offered as left running. A process counts as quiet only when its own CPU, its clients and
  everything it started are quiet, so `npm run dev` is not offered while the server below it is busy. After **Stop**,
  the count only includes processes macOS really signalled.
- **Answering prompts in Keel:** if Keel can't save your Allow or Deny, the agent asks in its terminal at once instead of
  after two minutes.
- **Cleanup:** a worktree locked after the scan is skipped ("locked since the scan"); a protected copy whose record git
  kept is listed under **Tidy up**; removing a code folder takes its rows off the list.
- **Your own hooks are never mistaken for Keel's.** Keel now recognises its scripts in `settings.json` and Codex's
  hooks by their exact file name, so Disconnect can't remove a hook of yours whose path only contains `keel-hook`.
- **Smaller fixes:** reset times read "Thu 9:00 am" like the rest of the app; the menu bar tooltip says "Memory is fine";
  Global skills never read a `SKILL.md` that links outside its skill, and the Skills scan reads files without following
  links swapped in mid-scan.
- **Accounts tell you who is really signed in, and what decides it.** Each account's row in Settings says what Claude
  Code itself reports ("Signed in", "Not signed in · Sign in", "Uses an API key (ANTHROPIC_API_KEY)"), not only the last
  email in `.claude.json`. When two accounts show the same email, the warning now says the same account was signed in
  twice (each folder has its own sign-in) and offers **Sign in again in <account>**, which runs `claude auth logout;
  claude auth login` only in that account's folder. One calm note says when `ANTHROPIC_API_KEY` (or another credential
  variable, in a shell file or `launchctl`) or an `apiKeyHelper` makes switching pointless; Keel never shows or unsets
  the value. A Claude Code older than 2.1.88 gets one quiet "update with `claude update`" line. If your own shell file
  sets `CLAUDE_CONFIG_DIR=~/.claude`, the card for **New terminals use the selected account** warns that the default
  account would look signed out and offers **Turn on and keep it**, which keeps your exact text. An account that uses
  another one's Codex folder says "Shares Default's Codex sign-in"; a deleted Codex folder is made again before
  `CODEX_HOME` points at it. Folders signed in to one account share one limit pause. Two spellings of one folder
  (`/a/b/`, `/a//b`) now match everywhere. zsh's `ZDOTDIR` is found in more forms (`: ${ZDOTDIR:=...}`, `export
  ZDOTDIR`). "Open terminal" in Terminal always uses a new window, never a restored one.
- **Cleanup says when macOS keeps it out of a folder.** After **Don't Allow** on "Keel would like to access files in your
  Desktop folder" (or Documents, Downloads, a drive), the scan used to find nothing there without saying why. Now a card
  reads "macOS isn't letting Keel read Desktop", with **Ask again** (Keel resets its own answer with `tccutil` and scans,
  so macOS asks again), **Open System Settings** and **Remove folder**; the heading says "Nothing found in the folders
  Keel could read", and the Now tab's Worth a look shows "Keel can't read Desktop" with **Fix**.
- **Keel tells you when a subagent may be stuck, when an account starts using credits, and which session eats your
  limit.** Notifications are easier to check and more reliable, and the first run is shorter.

- **Stuck subagents.** A subagent is a helper agent that Claude Code (or Codex) starts. When one stops making progress,
  its session row on the Now tab says "1 subagent may be stuck · 14 min", the menu bar icon turns to its warning colour,
  and one notification, "A subagent may be stuck", names it and takes you to the session's terminal. Keel says "may be",
  because a long command and a hang look the same. It counts as stuck after 10 minutes with no tool running and no
  progress (you can choose 5, 10, 20 or 30 under Settings > Advanced > Thresholds > **Counts as stuck after**), after a
  Bash command has run for over 12 minutes, or after any other tool has run for over 35 minutes. It is never reported
  while the session waits for you or Keel pauses it (the memory pause holds every session, a limit or budget pause only
  the sessions it pauses), or for time the Mac was asleep or paused; a subagent that stays stuck is announced once, not
  again after every wake or pause. **Tell me when a subagent may
  be stuck** (Settings > Alerts and prompts, on) turns off the notification and keeps the line. Keel keeps one tiny file
  for each running subagent (ids, times, the tool's name and the first 80 characters of a Bash command) and deletes it
  when the subagent stops; it never stores a prompt or an answer. Connect adds the hooks it needs to Claude Code's
  `settings.json` and Disconnect removes them; Codex needs a one-time trust in `/hooks`.
- **Notifications you can check, and that arrive.** Settings > Alerts and prompts starts with what macOS says about Keel's
  notifications ("Notifications are on", "off for Keel" with **Open System Settings**, "on without banners", or "not
  asked yet" with **Allow**). While they are on, a **Send test** button on that row sends a real banner and says whether
  macOS took it. A second "needs you" from the same session now shows a new banner. "Needs you", questions, permission
  prompts, stuck subagents, "using your 5-hour limit fast" and "Memory is very tight" are time-sensitive and have a sound. macOS lets those through a Focus
  only for apps with Apple's time-sensitive entitlement, which Keel's builds do not have yet, so allow Keel in your Focus.
  Banners show while the panel is open, the first notification on a Mac that was never asked goes out after you allow
  it, and a notification macOS refuses is written to the system log (`app.keel.mac`, category `notifications`).
- **Quiet animations.** Keel now shows what changed instead of snapping: folds open with a turning chevron and a
  short fade, tabs crossfade, rows (sessions, permission questions, worktrees you remove, processes you stop) fade in
  and out, toasts and the confirm card rise a few points, buttons shrink slightly while pressed and bars glide to a
  new value. Everything takes a quarter of a second or less, never bounces and never moves on its own; with Reduce
  motion on (System Settings > Accessibility > Display) it is a short crossfade only.
- **A shorter first run.** The panel opens with a setup in three screens at your own pace: pick what helps (Don't run
  out of usage, Know when an agent needs me, Keep my Mac fast, Free up disk space, Keep the Mac awake on long runs), read
  one "Here's what changes" list with the exact files under Details, press Turn on, and see the real result of each thing
  (or why it did not work, with Try again). Open at login is offered on the last screen. Each screen scrolls, with a soft
  fade while more is below, so nothing is cut at the panel's size. "Skip for now" changes nothing,
  and Settings > Advanced > Play introduction shows the screens again. The last screen ends with a quiet **Star on GitHub**
  that just opens the page in your browser. macOS is asked about notifications from the setup or the first time Keel has
  something to tell you, not at launch; Macs that already answered are not asked again.
- **Limits are handled where your sessions are.** The Now tab is one card for each account: its 5-hour and weekly meters
  (number first, a small tick where Keel pauses agents), your daily usage for the last 14 days with whether you are on
  pace, and the account's own sessions. One line, "Pause at 90% · Budget $5 a chat", sets the level and a per-conversation
  budget for every account; it shows once for each tool, on the first Claude Code card and the first Codex card. A paused
  account says **Paused** with **Resume**, why and when it is back ("Paused at 91% of the 5-hour limit, back at 4:10 pm"),
  and a session you start while the account is already over the line is stopped at its first prompt with the same words.
  After **Resume**, choosing a higher level pauses again when that level is reached (before, nothing paused until the
  window reset). Sessions Keel cannot tie to an account are under **Other
  sessions**, and **Worth a look** has at most two lines, amount first. An account whose numbers come without a reset time
  says only "37% of week used". Usage history is a small file on this Mac (`usage-history.json`: numbers only), and two
  profiles signed in to one account count once.
- **Usage credits.** When a 5-hour or weekly limit is used up and work carries on, it is paid with usage credits. The
  account's card now says so under its meters: "On credits · 412 left · 38 used this hour" for Codex (the balance Codex
  writes into its own log), "On usage credits · ≈ $4.20 since the 5-hour limit · resets 3:45 pm" for Claude. Claude Code
  does not report usage credits, their balance or the spend, so Keel infers it (the limit is at 100% and the
  conversations' cost still grows) and the dollars are Claude Code's own estimate at list price for the sessions on this
  Mac, not your bill; behind a Claude apps gateway the exact spend limit is shown. A stop is red ("Stopped at the weekly
  limit · resets Sat", "Credits used up"), and "Near the 5-hour limit · 92% used" comes first. The menu bar turns amber while
  an account is on credits and its tooltip names it. One notification per account and limit window ("Claude · Work is now
  using usage credits"), or when work stops (a Codex workspace limit too), never while Keel itself has paused that
  account; **Tell me when an account starts using credits** (Settings > Alerts and prompts, on) turns them off. With
  several sessions at work, Keel uses the highest usage of the same window they report, so a quiet session's older
  number is never taken for a reset. **Pause agents instead of using credits** (Settings > Pause agents, off) pauses an
  account's agents when a limit is used up, with the same Paused card and **Resume** (carry on with credits) as a
  near-limit pause; for Claude Code it matters only with usage credits turned on, and a Codex account without credits
  is not paused for it.
- **Sessions using tokens fast.** The session behind most of an account's 5-hour use in the last 15 minutes says so on its
  row when, at that pace, the limit would run out before it resets: "Using your 5-hour limit fast · 18% in 15 min" (amber),
  or "At this pace the 5-hour limit runs out around 3:40 pm" (red, with one notification that jumps to the session; **Tell
  me when a session uses tokens fast**, on; not sent again after a relaunch). Without plan limits (an API key, Bedrock:
  a profile not signed in to a Claude plan, or an account that never showed a limit) it is a pace instead, $15 or 1M
  tokens an hour by default (Settings > Advanced > Thresholds > **Fast use without plan limits**). Keel reads only the
  numbers it already had (Claude Code's cost estimate, Codex's token counts); nothing is fetched.
- **Questions notify again.** When Claude Code asks a multiple-choice question, Keel notifies at once ("Claude Code in
  <folder> is asking you a question"), and a Codex question reads the same. Only the tool's name is saved, never the
  question. Claude's informational notifications no longer overwrite a session that waits for you. On the Now tab, **Allow**
  is the main button when a permission request waits in Keel and **Jump** is the quieter one.
- **Answer permission prompts in Keel.** Opt-in (Settings > Alerts and prompts): when Claude Code or Codex asks to run a
  command or edit a file, Keel shows it under "Waiting for you" and in a notification, and you choose Allow, Deny or Answer
  in terminal. Keel never allows anything by itself; with no answer in 2 minutes, or while Keel is not running, the agent
  asks in its terminal. A command over 120 characters or with several lines can only be allowed in the panel, which shows
  all of it. Allow is offered only for what Keel can show in full: a command longer than Keel shows (over 300 characters or
  8 lines) says "This command is longer than Keel shows. Answer it in the terminal to read all of it.", and characters
  that do not show on screen (control characters, ANSI escapes, zero-width or text-direction characters such as U+202E)
  are shown as markers such as `<U+202E>`, never dropped; both get only Deny and Answer in terminal, in the panel and the
  notification. If you turn the switch off while a prompt waits, its "needs you" banner is kept.
- **Pause agents when memory is tight.** Settings > Pause agents > **When memory is tight** (Off, When very tight, As soon as it gets tight):
  while memory is that tight, working agents wait before their next step and carry on by themselves when memory frees up,
  or at once with **Resume now**. The Now tab says "Agents paused", with how tight memory is on the line under it. It stops agents starting new work; it does not free memory they already use. An opt-in
  **Also freeze running commands** freezes the builds, tests and servers they started (90 seconds at a time) while
  memory is Very tight. The agent, its connected tools and Keel's own scripts are never frozen.
- **Memory notifications and Keel under pressure.** "Memory is getting tight" and "Memory is very tight" come from the
  same pressure the header shows, also when memory is already tight at launch. A very-tight alert is not hidden by an
  earlier getting-tight one, even after a short dip. Under heavy pressure Keel no longer queues a backlog of checks.
- **Cleanup.** Old worktrees go to the Trash by default after the safety re-checks, and the list updates the moment you
  confirm ("Removing N worktrees…"). **Delete for good** is one click away and remembered once you choose it (the choice itself is red with a warning
  sign, the button turns red and the card's title and button are red and say it cannot be undone); a settings file where it was never chosen starts on the Trash. The "Move to
  Trash | Delete for good" choice, the main button and **Remove node_modules** are a bar pinned to the bottom; the scan folders and "Counts as old after" are in a closed **Folders and age** section
  under the results. `node_modules` and kept-safe worktrees still go to the Trash. A worktree that contains another worktree
  or repo is never removed, and a stale one is re-checked for unpushed commits right before removal.
- **Skills tab.** One collapsible section for each kind (Skills, Connected tools, Commands, Sub-agents, Hooks, Plugins,
  Instruction files), with a count and a plain line. A section with a problem opens itself with "Needs a look". Each skill
  has a **Use everywhere** switch and a **Works in** line; **Use all mine everywhere…** and **Keep every account up to date**
  share skills with every agent and account as links. Keel's own hooks (status line, event, guard, permission and subagent
  hooks) show as Keel's own and are not flagged.
- **A lid check after every lid-closed period.** When you open the lid after a run that mattered, a "Lid check" card on Now
  says Passed, Didn't hold (with the reason and a link to the setting) or Couldn't tell. Settings > Mac shows the last
  result, and Keel notifies only when the Mac slept. Lid-closed mode keeps Agent Awake on across launches, and its "Longest
  run" is the cap.
- **Simpler Settings and plainer words.** Settings is Accounts, **Alerts and prompts**, **Pause agents**, Mac and Appearance,
  then a closed **Advanced** (usage-limit resets, terminals and apps, Codex folders, **Thresholds**, updates, usage stats,
  Play introduction). Tabs are Now, Memory, Cleanup and Skills, each with a one-line description for its first five
  visits. Memory says "getting tight" or "very tight", "Left running by agents" and "Quiet for a while", and the bar, agents,
  apps and Docker are one closed row, "What's using memory". A process is two lines (name and size, then one fact such as
  "Quiet for 1h 36m · port 3000" or "CPU 4% · running 1h 40m") with the rest under its own **Details**, and a group of
  leftovers is titled by its folder ("api", with "Claude Code · 2 processes" under it); long names are cut at the end. Confirm cards are one sentence with the files under Details,
  the Agent Awake footer is one line, and clock times read "2:30 am". Accounts are one row each that opens in place; Add
  account is a name and one checkbox; **New terminals use the selected account** is one switch.
- **Keyboard and VoiceOver.** Esc steps back one layer at a time, Command-, opens Settings, Command-1 to 4 pick a tab,
  Return confirms and Esc cancels a card, controls and steppers are named for VoiceOver, and toasts are read aloud. An
  error toast has a red mark, stays 12 seconds and a click dismisses it. Several greys and reds are darker for contrast.
- **Optional anonymous usage stats** (off by default, and absent from a build without a PostHog key). A switch on the last
  setup screen, a one-time **Help improve Keel?** card, and Settings > Advanced > Usage stats with **What's sent**. Counts are
  ranges; never a name, path, prompt, code or error text. See `docs/PRIVACY.md`.
- **Less memory.** Screens are built only when you open them, an unchanged refresh no longer redraws the panel, the Skills
  data is dropped when the panel closes, freed memory goes back to macOS, and `~/.claude.json` is no longer read whole on every
  panel open.
- **Robustness.** A broken number in a Claude or Codex status ("nan", "inf", a far-off reset time) is ignored instead of
  crashing, and edits of `settings.json` and `hooks.json` never run two at once.

### Security and performance

- **Cleanup only removes real worktrees.** Before a worktree (or its `node_modules`) is removed, the folder itself must
  confirm to git that it is a worktree of that repo, so a stale or tampered record can never point a removal at
  another project. `node_modules` links are never followed.
- **Update links stay on known sites.** The Download button only opens Keel's own site or GitHub, whatever the
  update file says.
- **Lock-screen placeholder.** When macOS hides notification previews on a locked Mac, a permission question now
  says "An agent is waiting for your answer", never the command.
- **Safer hook commands.** A home folder whose path holds `$`, quotes or a backtick can no longer run part of that
  path as a command; ordinary paths keep exactly the same command as before, also when moving from Tend.
- **Pauses always end.** A pause file that claims to last more than 20 minutes is ignored, so a broken or forged file
  cannot hold an agent for good.
- **Secrets masked in subagent files.** Tokens, passwords and keys in a subagent's Bash command are masked before Keel
  saves its first 80 characters.
- **Cheaper refreshes.** Keel reads only the status files that changed, reads at most 256 KB of each (and never a
  link or a pipe), asks the system for just the room a process's arguments need, reads the lid only while a lid
  check can matter, and keeps its date formats instead of rebuilding them.
- **`scripts/measure-keel.sh`** records Keel's memory, CPU, energy, threads and open files over a few minutes and
  sums them up; `docs/PERFORMANCE.md` says what to expect and how to send results.

### Under the hood

- **Release.** `release.yml` skips when the release already exists ("Already released?"), so a tag that starts the workflow
  twice no longer fails the second run. One click in GitHub Actions (Prepare release) versions, tags, builds and publishes;
  betas are pre-releases that never show as an update. See `docs/RELEASING.md`.
- **Website.** The site is in the repository (`website/`), deployed to Cloudflare Pages by `.github/workflows/website.yml`.
  Releases also upload `Keel.dmg`, so `releases/latest/download/Keel.dmg` is always the newest version.
- **Notification code.** Every notification gets a fresh identifier (`<id>#e<serial>`); clicks, cooldowns and usage stats use
  the id without it. A banner click is routed by `NotificationTarget`.
- **Cleanup of unused code.** Dead settings code, unused text and old naming leftovers were removed.
- Open-source release: MIT license, `scripts/make-dmg.sh` for a disk image, a single `VERSION` file, GitHub Actions for CI and
  releases, and `version.json` for update notices. The Swift modules are `Keel` and `KeelCore` (were `Tend` and `TendCore`).

## [0.10.0]

**Keel is free.** No price, no trial, no license keys, no account. Every feature works, always. If Keel saves
you time, you can support it, and that is entirely up to you.

- **Nothing waits for anything.** Stop and Force quit, Move to Trash, global skills sync, Library export, Agent
  Awake, lid-closed mode and Session limits all work from the first launch. The trial, the license key, the
  license card on the Now tab, the trial line in the panel footer and the two trial notifications are gone.
- **Support Keel.** Settings has a small **Support Keel** section: "Keel is free. If it saves you time, you can
  support it." with two buttons, **GitHub Sponsors** and **Buy Me a Coffee**, which open your browser. Their
  addresses come from `KEEL_SPONSOR_URL` and `KEEL_COFFEE_URL` in `.env` (see `.env.example`; replace them with
  your own handles). A button is hidden when its address is empty or not https, and the section is hidden when
  both are.
- **No more payment calls.** Keel no longer talks to Dodo Payments, and the Mac's license file is gone. The only
  network call left is the once-a-day version-file GET, which you can switch off in Settings > Updates.
- **Cleanup of the old state.** The first launch removes what the trial and the license key left behind: the
  `licenseTrialStart.v1` and `licenseNoticesSent.v1` preferences and `license.json` in
  `~/Library/Application Support/Keel`. Config files from older versions load unchanged.
- **`keel://` links** (and the old `tend://` ones) just open the panel. `keel://activate?key=...` was only for
  licenses.
- The intro's last step now says "Keel is free. Every feature is on, with no account." The decision and its
  reasons are in [docs/DECISIONS.md](docs/DECISIONS.md), "Free (v0.10.0)". The seat-counter Worker is gone,
  and the payments document is gone.

## [0.9.1]

**Open at login now survives a restart.** Reports said Keel did not start after a restart even with Open at login on.
The code showed three ways that could happen, each is fixed below, and there is a fallback for when macOS refuses:

- **A translocated copy.** A downloaded app that is opened straight from Downloads runs from a temporary, read-only
  copy (macOS calls it App Translocation, the path contains `/AppTranslocation/`). A login item made from that copy
  points at a path that is gone after a restart. Keel now notices, refuses to make the login item from it, and Settings
  says so under Open at login: "Keel is running from a temporary location, so it can't open at login. Move Keel to
  your Applications folder, then open it from there." with **Show in Finder** and **Open Applications** buttons. Keel
  never moves itself. A copy that is in a normal folder but not in Applications gets a softer note.
- **A switch that said more than macOS did.** After turning it on, Keel reads the status back from macOS and the
  switch shows that. If macOS waits for your approval, Settings says "Allow Keel in System Settings > Login Items"
  with an **Open Login Items** button. Keel never goes around a "no" in System Settings.
- **A record that went stale.** Keel now remembers that you want Open at login (`openAtLogin` and `loginItemPath` in
  `config.json`). At every launch, if you wanted it and macOS has lost it, Keel registers again; if it is on but was
  made for another copy of the app (you moved it, or installed a new build, whose ad-hoc signature is different),
  Keel registers it again for the copy that is running. A copy that had it on in v0.9.0 is repaired once. Nothing is
  done for a translocated copy, and nothing at all when you switched it off in System Settings.
- **A fallback, only when macOS refuses.** If macOS does not take the login item, Keel writes
  `~/Library/LaunchAgents/app.keel.mac.login.plist` (runs `/usr/bin/open -a <Keel.app>` at login, `RunAtLoad`,
  Aqua sessions only) and Settings says so in one line. Turning Open at login off removes the file, and so does a
  login item that macOS accepts later.

Also: the Tend app's login item belongs to the old app id, so it never carried over (see v0.9.0).

## [0.9.0]

Keel was called Tend before v0.9.0. The app, its icon and everything it writes now carry the new name.

- **The new name, and your settings came with it.** The first launch moves `~/Library/Application Support/Tend`
  to `Keel`, copies your preferences (limit history, update notices, Session limits state), points
  the Claude Code and Codex hooks at the new `keel-*.sh` scripts, and shows one quiet line, "Tend is now Keel.
  Your settings came with it.". Nothing is lost: no new backup is made (your original
  `.tend-backup` is still the original), and your shell startup file is **not** touched at launch. The old
  shell block keeps working; to switch to the Keel block, press **Disconnect** and then **Connect** under
  Terminals and editors. A link `Tend` -> `Keel` stays in `Application Support` for good, so every old path
  keeps resolving. The old scripts stay as three-line forwarders until a week after they were last used, so
  a Claude Code session that was already open keeps working. If the folder could not be renamed, Keel copies
  it and says so in Settings; if both folders exist, Keel changes nothing and says why. **If the old Tend app is
  still installed or running**, Keel offers once to quit it and move it to the Trash: while both are open
  they undo each other's settings, so Keel leaves your settings files alone until Tend has quit. Things
  macOS or Codex decide for themselves: **Codex asks to trust the changed hook again** (the toast says
  "run /hooks once", and so does this line), and **Open at login and notifications are asked again**, because
  they belong to the new app id `app.keel.mac`. `tend://` links open Keel once the old app is gone.
  **Going back to Tend 0.8:** press Disconnect for Claude Code, Session limits and Terminals and editors in
  Keel first, quit Keel, then open Tend; otherwise Tend would find settings that point at Keel's scripts.
- **Links:** the `keel://` scheme opens the panel; the old `tend://` links still work. (Until v0.9.1,
  `keel://activate?key=...` opened Settings > License; see v0.10.0.) The environment variables `KEEL_GUARD_OFF` and `KEEL_UPDATE_URL` replace `TEND_GUARD_OFF` and
  `TEND_UPDATE_URL`; the old names still work. Terminals started by Keel export `KEEL_ACCOUNT` and
  `TEND_ACCOUNT` (both) for the account in use.
- **An app icon.** `build-app.sh` makes `AppIcon.icns` from `Resources/AppIcon.iconset` (it needs `iconutil`,
  which ships with macOS; without it the build warns and the app has the generic icon).
- **The Keel mark in the menu bar** when no limit is known yet (the badges and percentages are unchanged),
  and in the panel header.
- **Crisp badges.** The "C" and "X" of the Claude Code and Codex badges are drawn as strokes, centred, in the
  menu bar and in the panel.
- **A first-launch introduction.** The first time you open the panel (it opens by itself once), four short
  steps explain what Keel does, using your real numbers: it advances by itself every few seconds, the bar at
  the top jumps between steps, **Skip** closes it, and **Start** on the last step does too. With
  **Reduce motion** on, nothing moves by itself and a **Next** button goes on. **Settings > Show the
  introduction again** brings it back. It is the only animation in Keel (docs/DECISIONS.md).

## [0.8.0]

- **A "new version" notice.** If the build has an update address, Keel fetches one small JSON file at most once a
  day and, when it names a newer version your Mac can run, shows "Keel 0.8.1 is out" in Settings (with a
  **Download** button that opens the browser), "Update available" in the panel footer, and one notification per
  version. **Settings > Updates > Check for updates** (on by default) turns it off completely, and then Keel makes
  no request. Keel never downloads or installs anything itself.
- **Privacy.** The privacy table below lists exactly what is sent.
- Config files from older versions load unchanged.
- (v0.8.0 also added a 14-day trial and a $15 license. Both were removed in v0.10.0, when Keel became free.)

## [0.7.0]

- **Session limits: pause an agent before it runs into a limit (opt-in).** Settings > Session limits > "Pause agents near a limit", off by default. When it is on, Keel stops Claude Code and Codex **before their next step** (the agent finishes the step it is on, then stops and says why) when:
  - the **5-hour** limit reaches 80, 85, 90 or 95 % (or off), and the same for the **weekly** limit;
  - one **conversation** reaches a budget: Claude Code 2, 5, 10, 20 or 50 dollars, Codex 1, 2, 5 or 10 million tokens (each can be off).
  A "Paused by Keel" block at the top of the Now tab lists every pause ("Claude Code · Work: 5-hour limit 91% · lifts 14:00") with a **Resume** button, a notification says the same words once per pause, and the paused agent's row says "Paused by Keel". Resume removes the pause, but the agent had already ended its turn, so send it a message (for example "continue") to go on. A window you resumed stays resumed until it resets, and a conversation you resumed is never budget-paused again. A pause is only made for a folder whose settings file really has the guard (Settings lists each one); a Codex notification says "Keel asked Codex to stop", because Keel cannot see whether you trusted the Codex hook.
- **Which numbers decide, and why.** The two limit percentages are the ones Keel already shows (Claude Code's status line, Codex's session log). For a conversation, Claude Code's budget is `cost.total_cost_usd` from its status line: Claude Code's own running estimate for the conversation at list price (it weighs cached input and output the way pricing does, and `/clear` starts a new session and a new total). The status line's context-window token counts are the *current* context, not a running total, so they are not used. Codex's budget is the conversation's cumulative tokens from the `token_count` line of its session log: new input (input minus cached input) plus output, which is what Codex itself shows as tokens used. Keel still never reads Claude Code transcripts.
- **How it stops an agent.** A small script, `keel-guard.sh`, runs as a `PreToolUse` and `UserPromptSubmit` hook in both tools. It looks for a tiny file Keel writes in `~/Library/Application Support/Keel/guard/` and, if one names the agent and has not expired, tells the agent to stop and why. Claude Code is stopped with `continue: false`; Codex does not support that on tool calls, so it gets a "deny" with "Do not retry. Stop now and tell the user.", and a prompt is blocked with a reason. The script is plain `sh`, has no network code, never writes anything, and does nothing when there is no file.
- **Turning it on asks first.** A card lists every file that will be edited: `settings.json` of each **connected** Claude Code profile (two hooks added, the rest kept; a profile that is not connected supplies no limits or cost, so it is not watched until you Connect it) and `hooks.json` of each Codex folder (created if missing, or merged), with `.keel-backup` copies kept. Turning the switch off takes the hooks out again and deletes the guard files.
- **Codex needs one more step.** Codex runs a hook only after you trust it. After Keel adds the guard, run `/hooks` in Codex once and trust Keel's guard. Keel cannot see whether you did, and Settings says so next to each Codex folder.
- **A pause never outlives Keel.** Each guard file carries an expiry: the window's reset time or 10 minutes from now, whichever is sooner. Keel renews it while the pause holds. Keel deletes every guard file when it starts and when it quits, so if Keel is not running a pause lifts within 10 minutes. Starting an agent with `KEEL_GUARD_OFF=1` in its environment skips the guard for that run.
- **Known limits.** While an agent is paused it sends nothing, so its numbers do not change: if your limit was reset early or you changed plan, press Resume. Numbers with no reset time that are older than their window (5 hours, 7 days) are ignored, and the card says "as of 11:20" when they are over an hour old. Keel does not check which login the numbers belong to, so a `/login` to another account in the same folder shows the old account's numbers until the next reply. Guard files are named from the folder path in a way that cannot clash, but a very long folder path (about 120 characters or more) can exceed the 255-byte file-name limit: the pause is then shown but cannot be enforced. The older status-line files that Keel has always used still name folders with `/` and space both written as `_`, so two profile folders such as `/a_b` and `/a/b` share one status file (this was already so before v0.7.0).
- Also fixed in v0.7.0: Disconnect (and the guard removal) no longer drops a `hooks` event list of yours that it never touched, and removing the guard from a settings file that never had it changes nothing.
- Config files from older versions load unchanged; the new settings default to off.

## [0.6.0]

- **Global skills.** A skill can now be global: it gets one link in `~/.agents/skills` (which Codex reads by itself) and Keel links it into every Claude account (`<account>/skills/<name>`). In the Library tab, a "Global skills" section lists what is shared, what could be, and what needs a decision (two different skills with one name, a skill that is also in a Codex home and would load twice, a broken link). Buttons: Make global, Use this one, Remove from global. Project skills stay where they are and are linked, never moved. Nothing is written to AGENTS.md or CLAUDE.md.
- **Make all skills global.** One button opens a card that lists every link it would make; skills with a conflict or a block are unchecked with the reason. One toast says what happened ("Made 9 skills global and linked them into 2 Claude accounts. Skipped 1 (two different 'deploy' skills)."). You see every link before it is made.
- **Keep agents in sync.** A switch: with it on, a new global skill is linked into every Claude account on the next scan, and Add account links them into the new account right away. Keel never overwrites a real file or folder, and removes only links it made and that still point where it recorded (`~/Library/Application Support/Keel/skill-links.json`).
- **Add account no longer copies skills.** The Skills row is gone from "Copy from"; the card says "Global skills (12) are linked into the new account automatically." (or how to turn them on).

## [0.5.3]

- **Keel asks you to name a setup it found.** An account called "Default" (or named after its folder) now shows a "Name your current setup" card at the top of the Now tab, and a "Name it" link in Settings > Accounts. It lists what Keel found (Claude Code and Codex, one line each), offers name chips (Work, Personal, your organisation from the sign-in email's domain, the current name) and a text field. Save name, Keep "Default" or Later (hides it until the next launch). Only the label changes: the id, your folders and your logins stay as they are, and the email is never saved. "Found on this Mac" > Add opens the same card first.
- **Add account explains itself and can copy your setup.** The card now lists what will happen (two empty folders, one sign-in inside the new account, each account keeps its own history, how switching works, sign-ins stay where they are). Add account can copy skills, commands, instructions and (opt-in) settings from the current account; one-time copy; sign-ins, history and MCP never copied; linked folders are copied as real files; a copied settings.json leaves out keys and Keel's own hooks.
- The account list's dropdown has a short line on how switching works, worded from your real settings.

## [0.5.2]

- **Keel notices usage-limit resets that nobody announced.** OpenAI has been resetting Codex limits early without warning. Keel now compares the numbers it already reads (Codex's session logs, Claude Code's status line) with the last ones it saw for each account and window, and when usage falls by 10 points or more before the window was due, and the window really restarted, it sends a notification: "Codex limits were reset early" ("Codex (Work) ..." with a second account, "Claude ..." for a Claude profile), with a line per window such as "Weekly: 72% → 0%. It was due Thu 09:00. Still 72% at 13:05, 0% by 16:40." If both windows reset in the same look, one notification lists both. Clicking it opens the panel on the Now tab.
- **Honest about timing.** Keel notices a reset the next time Codex or Claude reports usage (a Codex session gets a reply; a Claude Code status line refreshes). That is why it says what it read and when ("Still 72% at 13:05, 0% by 16:40") and never an exact time. A reset while Keel was closed is still caught, because the last numbers per account and window are saved (a few numbers and strings in Keel's preferences; no prompts, no log text).
- **No new network, no new process, no sign-in.** You chose this on 2026-10-23: detection uses only numbers Keel already reads. To tell a login switch from a reset it also uses a login tag: a short hash of the Claude account email (Keel already reads that file), or the time `auth.json` was last changed for Codex (a `stat`, never its contents).
- **Where you see it.** For 24 hours after an early reset, the account's row on the Now tab says "Reset early · today 16:40" in green (the words follow the numbers in the menu bar tooltip too). Settings > Usage has "Tell me when usage limits reset early" (on), "Also tell me about scheduled resets" (off), and the last five resets ("Codex · Weekly · reset early · Oct 23 16:40 · 72% → 0%") with a Clear button.
- **Built to avoid false alarms.** Another account (a different folder), a different `plan_type` or `limit_id`, a different window length, another login in the same folder (Claude: a short hash of the account email; Codex: auth.json's modification time, never its contents), leftover numbers from an idle session or a forked log, older data, or a drop that is just a smaller number never counts, and one account and window can only report once every 30 minutes. Two profiles on one login give one notification. See `Sources/KeelCore/Usage/README.md`.
- Codex's usage time is now the time of the log line that held the numbers (when it has one), not the file's last write.

## [0.5.1]

- **The Codex background service explains what it is running.** In the Memory tab, the "Codex background service" row used to be a pile of "Process" rows and a red "over 4 GB". Now:
  - The second line says who shares it ("Shared by 1 Codex session · 1 open thread") and a third line says where the memory is: "Service 321 MB · 3 dev servers 9.6 GB (idle 3 h) · 2 MCP servers 70 MB". The red tone and "over 4 GB" are only for the service's own memory. When the commands it started hold the memory, the bar stays neutral and the line says "mostly dev servers".
  - Every command the service started is one row, with everything it started inside it: "Dev server · :3241", its folder (with `~`), "3.3 GB · 3 processes", and "Started by Codex in dunder · Fix login" (or "Started by Codex · thread 019abcde…" when Keel cannot tell which session). The port comes from the listening sockets of the processes below the service. Keel reads only `CODEX_THREAD_ID` and `CODEX_TOOL_CALL_ID` of the root command to say who started it.
  - Rows say what they are: Dev server, Package install (`npm install`, `pnpm install`, `yarn`, `bun install`, `pip install`, `uv add`/`sync`), Test runner, MCP server, Language server, Build daemon, Script.
  - A command whose processes all used no CPU for your idle threshold, and that no browser tab is connected to, says "idle 3 h", and now counts under "Idle for a while" and in the Now tab Memory line. The idle time survives a relaunch of Keel when the process used under a second of CPU in between. A package install that did nothing for over 30 minutes, with no change in its network connections, says "Possibly stuck: no CPU or network for 4 h". (Keel cannot read network traffic; it compares the number of open connections.)
  - A stop icon on each command, and a text button "Stop 3 idle dev servers · 9.6 GB" (or "Stop 1 stuck install · 96 MB") under the header. Both open a card that lists every command (kind, port, folder, size, idle time, who started it). Keel asks each one to quit (SIGTERM) after checking it is still the same process, and offers Force quit for survivors. The button covers only idle dev servers and installs that look stuck, and only commands that a Codex task started (Keel sees `CODEX_TOOL_CALL_ID` on them). The service itself, its MCP servers and other helpers it started on its own, a command that a running Codex task is using, and a command with a protected process inside are never in the bulk list, and the list is checked again when you confirm.
- **Quit that checks.** The power icon on an app picks the app's main process (using its bundle identifier), asks exactly that process to quit, and looks again after 5 seconds: "1Password quit · freed 117 MB" (the memory of what really ended), or a card "1Password is still running. It may keep running in the menu bar, or be waiting for you to save something." with "Force quit 1Password · 117 MB" (asks to confirm, re-checks it is the same app) and "Leave it". If no running app matches, the toast says "Couldn't find 1Password's main app to quit."; if macOS did not take the request, it says so and the card follows. The card goes away by itself when the app quits. Force quit of Terminal or iTerm2 repeats the warning about the sessions. Quit is no longer offered for the Dock, Finder, WindowServer, loginwindow, SystemUIServer, Control Center, anything under /System, XPC services, or a group that has no main app (like MTLCompilerService). Quitting Terminal or iTerm2 says "Sessions running in it will end." and lists the sessions hosted there.

## [0.5.0]

- **Lid-closed mode for Agent Awake (opt-in).** A Settings switch, off by default, with a warning card the first time. It asks for your password when a run starts, keeps the Mac on with the lid closed while agents work, and a root watchdog restores normal sleep (deadline, 8 hours, battery floor, heat, Keel quitting, request withdrawn). Longest run 1 to 8 hours (4 by default; Agent Awake's own limit follows when it is larger, and a run never outlasts it). A "Restore normal sleep now" button in Settings, and a card for sleep left switched off. See [Agent Awake](docs/USER_GUIDE.md#agent-awake).
- **A boot-time restore file, your choice on 2026-10-22.** `pmset -a disablesleep 1` survives a restart, so a crash, a power loss or a `kill -9` could leave a Mac unable to sleep, even on low battery or when hot. During a run, the same password prompt writes `/Library/LaunchDaemons/app.keel.lid-restore.plist` (fixed text, root:wheel, 0644, written atomically into a root-only folder). It runs `pmset -a disablesleep 0` at the next startup. A normal end of the run removes it once sleep reads back on. To remove it by hand: `sudo rm /Library/LaunchDaemons/app.keel.lid-restore.plist`. This replaces the earlier "nothing is installed" promise for this one file.
- **A louder warning for an unfinished run.** Keel remembers (`lidRunOpen` in its config) that a run was started until it sees sleep back on. If sleep is still off at the next launch, it sends a notification and shows a card without a "Not now" button. Sleep turned off by someone else gets a quieter card.
- **Fixes from the review of the first version** (all in lid-closed mode):
  - The root shell and the process that shows the prompt now start with a clean environment; the prompt runs in a child `osascript` so the panel never freezes, with no timeout, and closes when the setting or Agent Awake is turned off or Keel quits.
  - Intel: a "Thermal Warning Level = 0" no longer ends the run. Apple silicon: the watchdog also reads the system thermal pressure (`notifyutil`), so heat is seen on every Mac.
  - Sleep is read back after it is switched off (a failed write is exit 6, not a silent success). A second start while a watchdog runs waits instead of showing a wrong end time; an ending watchdog no longer deletes a newer one's pid file.
  - TERM is handled at once (it used to wait up to 20 seconds). The watchdog writes a heartbeat; Keel judges it by that and acts only on two misses in a row, instead of a single `ps`. A time-zone change no longer ends the run.
  - A run ends on the time limit even when Agent Awake's own limit comes first, and stops at (not below) the battery floor, like Agent Awake. Prompts come back only after agents have been idle for 10 minutes; two cancels in a row, or a failed start, hold them until the setting is toggled.
  - After a normal end with the lid closed, and no external display with power, the Mac is put to sleep, as macOS would have done at lid close.
  - Sleep turned off by someone else is no longer called a Keel leftover for people who never used this mode. The warning card, the notice after a wake and the docs now say what the mode does, including that the Apple menu cannot sleep the Mac while it runs.
- New admin-rights path, narrow on purpose: the only things ever run as root are the constant watchdog script (with validated values) and the constant restore command (`/usr/bin/pmset -a disablesleep 0; /bin/rm -f /Library/LaunchDaemons/app.keel.lid-restore.plist`).

## [0.4.1]

- **Agent Awake is honest about the lid.** The footer says that closing the lid still sleeps the Mac, adds a hint when clamshell mode would keep it running, and a "Your Mac slept" notice (notification and a card on the Now tab) explains what happened after a wake. No new permission, and no change to any sleep setting. See [Agent Awake](docs/USER_GUIDE.md#agent-awake).

A round of fixes, mostly about trust: what Keel removes, what it keeps, and what it shows.

- **"Prune records" removes only what you confirmed.** Before, it asked git to prune every deleted worktree in the repo, so records you never saw could go with it. Now each record is removed on its own, and only when its folder is really gone. A worktree on a drive that is not plugged in says "drive not connected" and is left alone. If a detached worktree holds commits that are in no branch, Keel saves them to a `keel-rescue/...` branch first. The result says how many were removed and what was left.
- **Workspace actions wait for a scan.** Moving worktrees to the Trash, moving `node_modules`, and removing protected worktrees are off while a scan runs, so the list you confirm is the list that was read.
- **A settings backup is never lost.** Connect makes the new backup first and keeps the old one if that fails; if the backup cannot be made, nothing is changed. If your `settings.json` has hooks in a shape Keel does not expect, Connect stops and says so instead of dropping them.
- **A broken `config.json` is kept, not overwritten.** If Keel cannot read it, it keeps the file as `config.json.bad` next to it, starts with the defaults, and tells you once. One wrong value no longer throws away the rest of your settings.
- **Secrets in MCP addresses are hidden.** A key inside the path of an MCP server's URL (`https://.../s/<key>/mcp`, `.../sse/<token>`) and anything after a `#` is masked in the Library, the saved scan and the exported lockfile. A server's address can look "changed" once against a lockfile you saved before: save it again.
- **"Needs you" is more truthful for Claude Code.** After you approve a permission prompt, the session reads Working again once the command starts (Claude Code sends nothing when you approve), and Agent Awake stays on for it. A turn with no sign of work for 5 minutes falls back to what the CPU says, so pressing Esc no longer leaves "Working" for a quarter of an hour.
- **Codex.** The Codex limits row follows the Codex you are actually running and says "Codex · <account>" when it is not the active account's. A Codex installed with Homebrew's cask is recognised. A long turn no longer flickers between Working and Idle, and a Codex call that has waited over 10 minutes no longer holds the Mac awake by itself. The Library lists every account's Codex folder even when Codex is not running.
- **Badge letters stay put.** Switching accounts no longer swaps the letters of two accounts with the same initial.
- **Clicking a notification does something.** A "needs you" or "finished" banner takes you to that session's terminal; a memory alert opens the Memory tab; anything else opens the panel. Closing the panel by clicking another app's menu bar item gives focus back to the app you were using.
- **Open terminal as** no longer opens two Terminal windows when Terminal was not running, and says so when your shell is one Keel does not support.
- **Disconnect shows the files.** The card under Terminals and editors names each file that loses Keel's block and each file that will be deleted. Wording now says what is true: when an account has no Codex folder, Codex uses `~/.codex`.
- **Smaller things.** Stopping a Codex background-service helper no longer suggests a Quit that does not exist, and stopping a Codex session says a running turn may finish in the background service. "Connect Claude Code..." no longer reads as a requirement for Codex-only users. Groups you opened on the Memory tab forget themselves when they leave the list. Git commands that run too long are now stopped for good, so one stuck command cannot freeze a background queue. Reading each account's Claude login is spread out (once a minute at most while nothing changed on your side).

## [0.4.0]

- **Accounts.** Keel now knows your Claude Code accounts (each with its own folder such as `~/.claude-work`) and the Codex folder that goes with each (`~/.codex-work`). The header shows a pill with the account new terminals use. Press it to switch, to open a terminal for another account, or to open Settings > Accounts. The menu bar icon's right-click menu has an **Account** submenu and **Open terminal as**. Colour is always paired with the account's name.
- **How switching works.** Switching changes which account *new* terminals use. Keel writes the active account to two small files (`active-account.sh` and `active-account.fish` in `~/Library/Application Support/Keel`, private to you, 0600). A terminal picks them up through one line in your shell file, which you add yourself with **Connect** (Settings > Accounts > Terminals and editors) or by copying the line shown there. The line is in a block between two marker comments, a backup of the file is made first (next to the file the shell reads, for example `~/.zshrc.keel-backup`), and **Disconnect** removes exactly that block. For bash the block goes into the login file bash really reads (the first that exists of `~/.bash_profile`, `~/.bash_login` and `~/.profile`, plus `~/.bashrc` where it exists); Keel never creates a `~/.bash_profile` that would hide your `~/.profile`. zsh with `ZDOTDIR` set is not edited (zsh would not read `~/.zshrc`): Keel tells you to add the line to the `.zshrc` in that folder. `/bin/sh` and other shells get the line to add yourself. Terminals that are already open keep the account they started with; that cannot be changed from outside. If Keel cannot write the files for a switch, it puts the previous account back and says which account new terminals use.
- **Open terminal as.** Opens a new Terminal or iTerm2 window for the account you choose, with `CLAUDE_CONFIG_DIR` and `CODEX_HOME` set in that window only, without touching your shell files or the active account. Pick Terminal or iTerm2 in Settings. Anything that starts a new shell inside that window (tmux, a nested `zsh`) reads your shell file again and goes back to the active account once the hook is connected.
- **VS Code, Cursor and other editors.** Switch on **Apps opened from the Dock follow the switch** and Keel sets the two variables for apps launched after the switch (`launchctl setenv`; macOS forgets them at reboot and Keel sets them again at launch). After a switch made in the panel, a card offers **Restart VS Code** (or Cursor, Windsurf ...) for the editors that are running, when the Dock setting is on or new terminals follow the switch (an editor started by macOS runs your login shell, which reads the hook); nothing is restarted until you press it, and macOS asks about unsaved files as usual. A switch from the menu bar's right-click menu has no panel to show a card, so Keel sends a notification instead (with the account's name only) that names the editors keeping their account. With the Dock setting on and the hook not connected, Terminal and iTerm2 are apps too: a terminal app that was already running keeps its account.
- **Codex goes with Claude.** Each account has a Codex folder (or none). The first launch pairs `~/.claude` with `~/.codex` and `~/.claude-x` with `~/.codex-x` when that folder exists. You can change the choice per account, and **Log in to Codex** opens a terminal for that account with `codex login`.
- **Add and remove.** **Add account** creates `~/.claude-<name>` and `~/.codex-<name>` after a confirm card that lists both. Then log in once: Open terminal, run `claude`, then `/login`. **Remove** only removes the account from Keel's list; it says so on the card and never deletes a folder, a login or a file. Folders that look like Claude profiles but are not in the list appear under **Found on this Mac**.
- **Which login is it?** The dropdown and Settings show the email of the login in each account's folder ("No Claude login found" when there is none) and whether Codex is logged in. If two accounts show the same email, Keel says so: on some Claude Code versions macOS keeps a single login for all profile folders, so log in again in each account's own terminal.
- **Now tab.** With two or more accounts, a small dot (with the account's name in the row's text, also on a "Needs you" row) shows which account each session belongs to.
- No automatic switching by folder, by design.

## [0.3.0]

- **A Library tab.** A fourth tab lists every skill, MCP server, plugin, command, sub-agent and hook for Claude Code (every profile), Codex, Gemini CLI and Cursor, grouped by tool and profile. It also shows whether `CLAUDE.md`, `AGENTS.md` and `GEMINI.md` agree with each other (globally and in each repo Keel already knows), and up to 8 plain suggestions ("nodesc has no description"). Keel only reads: it never installs, edits or deletes anything in an agent folder.
- **Needs a look.** A static security scan reads the text of skills, commands, sub-agents, plugins, hooks and MCP launch commands and flags things such as `curl ... | bash`, reads of `~/.ssh` keys, `sudo`, `rm -rf ~`, unrestricted `Bash` in `allowed-tools`, hidden Unicode characters and "ignore previous instructions". It weighs a line by where it sits: a script that runs it is Critical, a command in a code block that the agent is told to run is a Warning, the same words in the prose of a skill or in a README are not flagged. Hooks that run on every tool call, `npx -y` without a pinned version and included scripts are Notes, shown only in the item's tooltip. Each finding shows its level as a word (Note, Warning, Critical), the file and the line. Nothing is run.
- **A lockfile.** **Save lockfile** keeps a baseline (`keel-lock.json`, names, `~` paths and SHA-256 hashes) and the tab then shows what is the same, changed, new or missing. **Export…** writes the same file where you choose (a dotfiles repo, another Mac) and **Compare…** checks the Mac against a lockfile you pick.
- **Quieter on ordinary setups.** Normal things are left alone: `rm -rf node_modules` and `/tmp/build`, `| python3 -m json.tool`, `.ssh/config`, a skill that says "never run sudo", Persian text with ZWNJ, emoji with ZWJ, and the scripts of a skill such as `pdf` (which now only says "Includes 1 script"). Python virtual environments and tool caches inside a skill (`.venv`, `.tox`, `.mypy_cache` ...) are skipped, so they no longer hide the real files.
- **Your profile name does not matter to the lockfile.** Items are matched by the profile's folder (`.claude-work`), not by the label you gave it, so renaming "Work" to "Job" no longer turns everything into one missing and one new item, and two Macs that name a profile differently still match. Lockfiles saved by an earlier build still match by label.
- **Every repo Keel knows is read**, including repos that have no extra worktrees. Instruction files appear only where they can be compared: repos with a single instruction file are folded into one quiet line ("12 repos with one instruction file"), the "Instructions drift" hints are limited to three, and the global `AGENTS.md` is shown as read by Codex only. Two `CLAUDE.md` files for the same tool are no longer reported as drift against each other.
- **Plugins come from Claude Code's own list** (`plugins/installed_plugins.json`), so removed or outdated versions and marketplace listings are not shown as installed, a plugin installed for one project says so, a plugin installed outside the plugins folder is listed by name and version without opening it, and the skills, commands, agents, hooks and MCP servers a plugin names in its `plugin.json` are found too.
- **Steadier names.** Two hooks on the same event and matcher are named after their command (`PreToolUse · Bash · a1b2c3`), so a name no longer depends on the order in `settings.json`. Two items with the same name get the name of their folder, not "(2)".
- **A lighter, steadier look at `~/.claude.json`.** The file is not read again while it has not changed, it is read without mapping it into memory, only the MCP part is picked out of it, and while it cannot be read (for example while Claude Code is saving it) Keel keeps showing the servers from the last read ("~/.claude.json could not be read just now, so its MCP servers are from the last read.") instead of marking them all missing.
- **More secrets stay hidden.** Header values given on a command line (`-H "X-Api-Key: ..."`, `--header`), `name:value` arguments such as `session:...`, more kinds of API keys and long pasted tokens are masked in the command lines Keel shows and saves.
- **More config files understood.** Gemini and Cursor files with comments, Gemini's `httpUrl` servers, and Codex servers that name their token variable (`bearer_token_env_var`, `env_vars`, `env_http_headers`) or are written with dotted keys (`mcp_servers.github.command = "npx"`). A config file that is there but cannot be read now says so, in a calm note.
- **Small fixes.** A SKILL.md that is a link pointing outside its skill is not read; a named pipe called SKILL.md can no longer stall a scan; "Project ~/code/app" shows the whole path so two repos with the same name stay apart; the Export button waits until there is something to export; the tab says "Reading your agent folders" while it loads; the status words in rows never wrap. The first time you update, a few items can show "Changed" against a lockfile saved by an older build (the masking and skipped folders are wider now): Save lockfile again to clear them.
- **The tab bar is a little tighter** so four tabs fit.
- **Idle for a while.** A new section on the Memory tab, after Leftovers, lists things that are *not* leftovers (their parent is still running) but have done nothing for your idle time (30 min, 1 hour or 2 hours; the same setting as Leftovers) and hold 200 MB or more: an agent session that is idle (its whole tree's CPU is quiet and, with Connect, its status is Idle since then), a dev server nobody has talked to (a dev server left running in a terminal tab you still have open belongs here, not under Leftovers), a language server, a build daemon, an MCP server, a node or Python script, headless Chrome or a test runner. Sessions inside tmux, screen or zellij are left alone. Each row has a stop icon with the usual confirm card; a session's card says how to pick it up again (`claude --continue`, `codex resume`). Rows keep a fixed order (kind, then name), never size. The Now tab gets a **Memory** block with one line ("3 idle for over 1 h · 2.4 GB", Docker containers included) that opens the section.
- **A quiet note about it.** When something new has been idle that long, Keel sends one notification for all of it ("2 processes idle for over an hour are using 1.8 GB") with a **Review** button. Each process is announced once, and at most one such notice comes every 6 hours. Turn it off with **Tell me about idle processes** in Settings (on by default). Nothing is ever stopped for you.
- **Codex asks, Keel tells you.** For Codex, Keel now reads the *types* of the newest events in the session's rollout log (`$CODEX_HOME/sessions/.../rollout-*.jsonl`) to see when Codex is waiting for you to approve a command or a change: the row says **Needs you · Waiting for approval to run a command** (or "to apply changes") and one notification is sent per question. Only calls that can ask for approval count (shell and exec commands, `write_stdin`, `apply_patch`). A question the model asks you (`request_user_input`, `request_permissions`) says **Needs you · Waiting for your answer**. Codex's own waiting tools (`wait_agent`, `spawn_agent`, `update_plan`, `view_image`, `sleep` ...) never ask, so they stay **Working**, however long they take. A call to an MCP tool is Working for 30 seconds and then says **Waiting on <tool> · may need approval**, still Working, with no notification, because Codex does not write whether an MCP tool asked; a web search never counts. A turn that ends (`task_complete`) or is interrupted clears any waiting call, and **Finished · your turn** appears only after `task_complete`. How it works: Codex writes each tool call to the log before it is approved and never writes the approval request itself (Codex source: `codex-rs/core/src/stream_events_utils.rs` and `codex-rs/rollout/src/policy.rs`), so Keel infers a wait from a call that has no result yet, with no command process started for it. Keel keeps five short fields per line (event type, payload type, call id, tool name, time); prompts, command arguments and outputs are dropped the moment a line is parsed and never stored or shown. Only the last 64 KB of the file is read, and only when it changed.
- **A terminal Codex shares a background service, and Keel knows.** A plain `codex` in a terminal starts a shared background service (`codex app-server --listen unix://`) that runs every conversation, holds the rollout files open and starts the commands. It is the first session's child at first and goes on running when that session closes. Keel now treats it as one **Codex background service**, never as part of a session:
  - **Stopping a session never stops it.** "Stop this session" lists the session's own processes only. The service, its helpers and the commands it started for any session are not in the list.
  - **It is never offered as a leftover while anything uses it.** It counts as in use while a Codex session runs, the Codex app (or ChatGPT, VS Code, Cursor and other editors that host Codex) runs, its parent is a live process, it holds a conversation open (Codex keeps one loaded for up to 30 minutes after its terminal closed), or it was started with `--remote-control`. Only after none of that has been true for the idle threshold, and it is idle, does it appear as a leftover: "No Codex session, app or editor is using it". Its row says "Codex background service in use" while it is in use. Its updater (`codex app-server daemon pid-update-loop`) goes with it, and the short `daemon start|stop|version` commands are not listed.
  - **It has its own row under AI apps** (or joins the Codex app when that app started it), so it cannot be hidden by the "five biggest other apps" rule.
  - **Sessions that use it still get "Needs you".** Keel asks the service which conversations it holds open, pairs each with its terminal session (the same folder and start time, `codex resume <id>`, or the conversation the session already had) and asks whether the command of a waiting call is running by the two ids Codex puts in the environment of every command it starts (`CODEX_THREAD_ID`, `CODEX_TOOL_CALL_ID`). When the pairing is only a guess, or the command cannot be told, the row stays **Working** (after 30 seconds: "Running a command or waiting for approval") with no notification. Keel never guesses "Needs you". `codex resume`, `codex fork`, `/new` and several sessions in one folder are handled; two sessions in one folder where one starts `/new` stay in that calm state until the old conversation is released.
- **Tell me when an agent finishes** (Settings, off by default). One notification when a Claude Code or Codex session's turn ends (a Claude `Stop` hook, or Codex's `task_complete`) and the session is idle, once per turn and at most one per session every 2 minutes. A turn that began and ended between two refreshes counts too.
- **The Codex background service is not a session.** The Codex desktop app, the Codex IDE extension and a terminal `codex` start `codex app-server` (usually with launchd as its parent after the first terminal closes, running for days). Keel used to list it as a Codex session. It is now its own kind, **Codex background service** (the name changed from "Codex app server"): it never has a status, never "needs you" and never appears under AI agents. It is listed with the **Codex** app (as a helper) when the Codex app runs above it, otherwise on its own row under AI apps, "Codex background service". `codex mcp-server` is an MCP server ("Codex MCP server"); `codex mcp list` and the other `codex mcp` commands are not.
- **A name for each session.** The first line of a session is now its name when it has one: the title of its terminal tab (the topic Claude Code or Codex gives it), otherwise the folder. The second line gains the git branch and, for Claude Code, the model: "dunder · Claude Code · Default · Opus 4.1 · iTerm2 · feat/login · 2 h". The Memory tab shows it in the AI agents rows, the Now tab in its session rows. Long lines are cut with an ellipsis; the tooltip shows the whole text. Tab titles are read from Terminal and iTerm2 only (one AppleScript for all tabs, at most every 15 seconds, only while the panel is open, never from the background refresh and never before a Jump or Open terminal has already been allowed to control that app in this run, so this can never bring up the macOS Automation prompt). A title is cleaned first: spinner symbols in front are dropped, a title that only says `zsh`, `claude`, the folder or iTerm2's profile name ("Default (codex)") is not a name, a version number in brackets at the end ("Fix login (2.0.14)") is dropped, and it is cut at 60 characters. In Terminal the title of the selected tab is its window's title; other tabs show the folder. A closed Terminal or iTerm2 is never started by this read, and when a read fails the names already shown stay for 60 seconds. Titles stay in memory, are gone when the panel closes and are never saved or put in a notification. The branch comes from `.git/HEAD` (also for worktrees), with no git process.
- **Jump from the Memory tab.** Each AI agent row has a Jump icon before its stop icon ("Jump to this session in iTerm2"). It does the same as the Jump on the Now tab. A session whose app is unknown has no icon.
- Not in this version: installing or copying skills between profiles, a full export and import bundle, an MCP context-size estimate, a config history timeline.

## [0.2.9]

- **Codex limits came back.** While a new Codex session was running, its log had no limits line yet, and Keel only looked at the newest log, so the Codex row disappeared. Keel now tries the most recent Codex logs newest first (last 7 days, at most 12 files) until one has limits, and keeps the last known numbers ("as of …") instead of blanking the row.

## [0.2.8]

- **Keel remembers your workspace scan.** The last list of worktrees and their sizes is saved to `~/Library/Application Support/Keel/workspace-cache.json` (owner-only). After a relaunch or an update it shows at once ("Scanned 2 h ago") and refreshes itself in the background a few seconds later; only git runs again, sizes are re-measured only for worktrees that moved to another commit. Your scan folders were already kept in `config.json`.
- **The panel no longer closes on its own.** It closes on: the menu bar icon, Esc, a clear click in another app (not in the first 0.4 s, not within 12 pt of the panel's edge), switching Spaces, and actions that bring another app forward (Jump, Show in Finder, Open in Terminal). Moving the pointer over another app never closes it. Losing focus no longer closes it either (macOS sometimes moves focus away from menu bar apps by itself).
- **Focus hand-back is gentler.** Closing the panel re-activates the app you were using instead of hiding Keel.

## [0.2.7]

A review-and-fix release. Plain-language summary of everything that changed.

**Sessions and notifications**
- A session that only asks "anything else?" now shows as **Idle**, not **Needs you**. Keel reads the type of Claude's notification (`notification_type`) to tell a real question from a prompt that is just waiting. A "needs you" notification is sent once per event, with no cooldown that could hide a second one.
- A session no longer stays "Working" for hours after a prompt: a working event older than 15 minutes falls back to what the CPU says (since v0.4.1: 5 minutes). Idle sessions are judged by the agent's own work, not by a stray helper process.
- Every session row is one big Jump button (the whole row, not only the pill), and a long "needs you" message is cut at a word, not in the middle. "Needs you" notifications are sent per session, once per event.
- Memory-leak notifications now say how fast the agent grew and what to do about it ("It grew by 1.2 GB in about 10 minutes. ..."), with advice that fits what grew (an MCP server, or the agent itself).

**The panel**
- Clicking another app, pressing Esc or clicking the menu bar icon closes the panel reliably, and focus goes back to the app you came from. Esc first cancels a pending confirm card.
- Jump no longer freezes the panel while macOS decides about the Automation prompt (it runs in the background now), and times out after 5 seconds instead of hanging.
- The panel remembers what you ticked and expanded while it is open and closed again.
- Edit shortcuts work in text fields (copy, paste, select all, undo) even though Keel has no menu bar of its own.

**Memory tab**
- Groups no longer re-order themselves while you read them; the five "other apps" are chosen on the first draw and kept.
- "Stop this session" / "Stop all" stop everything in the group, not only the 50 biggest processes the list shows (the confirm card lists all of them).
- Memory counted under "AI agents" no longer includes leftovers twice; processes that exited with their agent are still counted in their app.
- Zombies show up only after they have been there for a few seconds. A dev server that deliberately runs in a terminal tab you still have open was marked "open in a terminal" and left out of "Clean up all". (Since v0.3.0 such a server is no longer a leftover at all: it is listed under Idle for a while, and the mark is gone.)
- Real app names are shown (a native Claude Code install shows as "claude", not "2.0.14"). Command lines are masked more strictly: a long prompt given to an agent on the command line is never shown or stored.
- System apps and Keel itself can no longer be quit from the list.
- Rows and text no longer overlap when names are long.

**Workspace and git**
- "Clean up" buttons name the action and the amount: "Move 3 node_modules to Trash · 1.2 GB", "Prune 2 records". While sizes are still being measured, the confirm cards say "measuring" instead of a partial number, and the big number reads "Measuring sizes...".
- Sizes are no longer measured again after every action. Rescan measures again.
- A worktree that git could not inspect (timeout, error) is treated as protected, not as clean.
- Branches: `git branch -d` still refuses anything unmerged, and now also never deletes the repo's default branch. The confirm card lists each branch that will be deleted.
- Removing a protected worktree whose HEAD is detached first saves the commit on a rescue branch named `keel-rescue/...`, so it can always be found again.
- A worktree whose repo defines git filters of its own (in the repo's `.git/config` or a per-worktree config) is shown as protected ("could not inspect") and is never inspected or removed by Keel. Filters from **your own** git config count as yours: git-lfs set up in `~/.gitconfig`, in a file it includes, or in `~/.config/git/config` no longer blocks anything. Git is also told not to run signature checks while scanning (`log.showSignature=false`).

**Claude profiles, Connect and files**
- Connect now keeps the file's permissions, refreshes the backup (`settings.json.keel-backup`) at every Connect so it always means "before the last Connect", and Disconnect removes a `settings.json` that Keel itself created and that is now empty.
- The scripts quote the profile path properly, so a folder with a quote or backslash in its name no longer breaks the status line, and half-written `\u` escapes at the end of a cut message are removed.
- Limits show in a steady order (by the profile's place in the list, not by whichever updated last). A broken byte in Claude's output no longer hides the limits. The newest limits are remembered for each account even after a day, shown as the last known values.
- Folders such as `~/.claude-squad` (other tools) are not listed as Claude profiles unless they look like one or are in use.
- Event files from an older Keel are deleted at launch only when they hold the old, larger payload; current ones are kept, so a relaunch no longer forgets a session that needs you. Leftover temporary files are tidied.
- Files Keel creates are private (0600), including the config file and the original-status-line file, except the two scripts (0755, so Claude Code can run them). `~/.claude/settings.json` keeps the permissions it already had.
- Codex limits follow the folder of the Codex you are actually running (the active account's Codex folder when a session runs there, else the first running folder in sorted order, else the active account's) and read the most recent logs (the 7 latest day folders, at most 12 files, newest first until one has limits), so a resumed session is not missed.

**Menu bar and Settings**
- With three or more accounts the menu bar shows the first two plus "+N". The tooltip lists all of them. The order is stable (by profile order), and so are the letters.
- Memory mode shows a small amber dot at Elevated and a red "!" at Critical, and the tooltip starts with the memory pressure line. In the normal state the icon is plain white or black.
- **Open at login** says "Needs your approval in System Settings > Login Items" when macOS is waiting for you. If notifications are switched off for Keel, Settings says so in a line under General.
- A profile label is saved when you click away from the field or close the panel.
- The Connect card says the backup is the file as it is right now, and that keys will be re-ordered alphabetically.
- "Tightest limit" hints name the account when you have several.

**Docker (new)**
- A **Docker** section on the Memory tab, only when Docker is running on this Mac. See the details below.
- Keel never starts or wakes Docker, OrbStack or Colima. It talks to Docker only when a container VM is already running and the engine's socket is open.
- The **Docker VM** row now includes the memory of Apple Virtualization VMs (Docker Desktop on Apple silicon, Colima with `vz`, OrbStack), where it used to show only a few tens of MB.
- A slow `docker` no longer holds up the memory numbers (it has its own queue), and one failed `docker stats` no longer resets the "Idle" clocks.
- "Orphaned" no longer appears because a drive is unplugged or a folder is protected by macOS; Keel does not look inside those folders at all.
- Rows from an old reading ("as of 4 min ago") have their stop icons switched off until a fresh reading arrives.

**Second review round**
- **Git filters and submodules.** Filters in your own git config (including files it includes, such as `~/.gitconfig.local`, and `~/.config/git/config`) are trusted; only filters in the repo's own `.git/config` or a worktree's config block Keel. This fixes git-lfs users seeing every worktree as "could not inspect". The check now runs inside each worktree, so a per-worktree config is covered too.
- `git status` never looks inside submodules, and git is told not to recurse into them, so no git process starts in a submodule. A worktree with checked-out submodules is shown as protected ("could not inspect (has submodules)") and Keel does not remove it; this also fixes protected removal always being skipped for dirty submodules.
- If a protected worktree is skipped after Keel saved a detached HEAD to a rescue branch, the message names the branch, so the commits are easy to find.
- **Sessions.** While Claude is in the middle of a turn, a single long tool (a long build or test run) no longer makes the session look **Idle** after 30 minutes, and Agent Awake no longer lets go early.
- **VoiceOver** reads a whole session row (name, state, what it asked, context), not just "Jump to ...".
- **Memory tab.** "Stop all" on a leftover group no longer includes servers that are open in a terminal tab. (Since v0.3.0 those servers are listed under Idle for a while, not as leftovers.) Leftover group bars are scaled to the biggest group. The colours and order of the apps in the by-owner bar and legend stay steady while the panel is open.
- The first **Jump** or **Open terminal** waits up to two minutes for you to answer macOS's Automation prompt, instead of giving up after 5 seconds.
- Go, Rust and Java processes are no longer called "MCP server" just because a folder or user name in their arguments contains "mcp". A real `java -jar something-mcp.jar` still is one.
- The README no longer says every file Keel writes is 0600: the two scripts are 0755.

**More languages for leftovers**
- Go, Rust and Java/Kotlin dev tools are now recognised as candidates (list below).

## [0.2.6]

- **The panel no longer closes the moment it opens** when another app (Chrome, a full-screen app) is in front. Keel now closes the panel itself: on a click in another app, on Esc, or on the menu bar icon. Keel activates before showing the panel, so the first click and the keyboard go to the panel.

## [0.2.5]

- **Every agent in the menu bar.** Instead of one number, the menu bar shows a badge and a percentage per tool and account, e.g. `[C] 86%  [X] 12%`. A **filled** square is Claude Code, an **outlined** square is Codex. With two or more Claude accounts the letter is the profile's initial (`[W]` Work, `[P]` Personal). The number is the tighter of that account's 5-hour and weekly windows; hover the menu bar item for both. Numbers turn amber at 70 % and red at 90 %. The Now tab's usage rows use the same badges in the same order. Badges are plain monograms, not company logos.

## [0.2.4]

- **Jump finds the right window.** It walks past the root-owned `/usr/bin/login` that Terminal and iTerm put between the app and your shell (that is what broke it), falls back to the app id macOS puts in the environment (`__CFBundleIdentifier`), and in Terminal and iTerm2 selects the exact tab by its terminal device (`/dev/ttys003`). The first time, macOS asks whether Keel may control Terminal / iTerm2; if you decline, Jump still brings the app to the front.
- **Theme button in the header** (half circle / sun / moon): one click steps Match system → Light → Dark. **Match system is now the default**; a saved choice is kept.
- **Memory tab:** a stop icon on every process row and group header (power icon quits an app); no checkboxes; more spacing.

## [0.2.2] (privacy and safety)

- The Claude hook script now saves only five fields per session: session id, folder, event name, Claude's short "needs you" message and its type (`notification_type`, letters only). Before, it saved the whole hook payload, which can include your prompt and tool output. Event files that still hold an old payload are deleted at launch (current ones are kept).
- Keel's folder is private to your account (folders 0700, files 0600, including the config file; the two scripts are 0755).
- Quit is easy to find: right-click (or Control-click) the menu bar icon for Open Keel, Settings… and Quit Keel, and Cmd-Q works while the panel is open. Quit Keel is still at the bottom of Settings too.
- Git runs with the repo-configured programs git would run while scanning switched off (`core.fsmonitor=false`, `core.hooksPath=/dev/null`, `log.showSignature=false`), and repos that define their own git filters are skipped (shown as protected, "could not inspect"). Since v0.2.7: filters are trusted only when they come from your own global or system git config (including files those include); filters in a repo's own `.git/config` or per-worktree config make Keel skip `status` and `stash` there. `git status` never looks inside submodules (`--ignore-submodules=all`); a worktree with checked-out submodules is shown as protected and is not removed by Keel.

## [0.2.1]

**Dark mode, and the look of the design spec.** Settings has a new **Appearance** section with three choices: **Match system** (the default since v0.2.4), **Light** and **Dark** (the approved graphite look). It applies right away, with no animation. The setting is saved in `config.json` (`"appearance": "dark" | "light" | "system"`); a config file without a value follows macOS. The menu bar icon is not affected: it keeps following the menu bar itself.

The panel was restyled to match the design canvas (the vertical panel variant): a header with the memory state and a Settings button, a full-width tab switcher, headings over flat raised row groups with no borders, 12 pt second lines, rings and bars that stay neutral until 70 % (amber) and 90 % (red), session rows with a state word next to the dot ("api · Needs you"), Cleanup rows with icon tiles and the amount that can be freed, a flat Memory overview whose by-owner bar keeps its owner colours (indigo / blue / violet / teal apps, orange AI agents, grey for the rest, striped red leftovers, matching the dot on each group row) while group bars stay neutral until a size passes 2 GB / 4 GB, one big number on the Workspace tab, buttons that name the action and the amount, a red button label that reads on both themes, and a flat Agent Awake footer. All v0.2 features are still there. The code for these parts moved from one `Components.swift` into `Layout`, `Indicators`, `Controls` and `Feedback` files (see [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)).

## [0.2.0]

**Leftovers (modelled on Strays).** The Memory tab starts with a **Leftovers** section: processes that are **idle AND abandoned** (never just one of them), grouped by what started them ("Claude Code · dunder", "Cursor", "Terminal" ...).

- *Idle*: the process's total CPU time has not changed for the idle threshold. Setting: 30 min, **1 hour** (default) or 2 hours. A process Keel sees for the first time starts its idle clock at first sight, unless it is older than the threshold and has used under 1 second of CPU (then it counts as idle since start).
- *Abandoned* (any one): **Agent exited** (Keel saw it under Claude Code / Codex / Gemini / opencode and that agent is gone), **Terminal closed** (adopted by launchd and it had a controlling terminal), **Parent exited** (adopted by launchd), or **No connections on :3000** (a dev server that listens but has had no client for the idle threshold; read through libproc only, every 4th scan). Since v0.3.0 a dev server whose parent is a live process on a terminal (a tab you still have open) is not abandoned: it is listed under Idle for a while instead. The Codex background service has one other reason, **No Codex session, app or editor is using it**, offered only after it has been unused for the idle threshold and is idle.
- *Candidates* are only dev tools: node / npm / npx / pnpm / yarn / bun / deno / tsx / ts-node, python / uv, jest / vitest / mocha workers, tsc, esbuild, vite, next, webpack, turbo, headless Chrome / Chromium / chromedriver, MCP servers and headless agent runs (`claude -p`, `codex exec`). Since v0.2.7 also **Go** (`go run` binaries from Go's build cache, `air`, `dlv` as "Debugger", `gopls` as "Language server"), **Rust** (`cargo run` / `cargo watch`, binaries under `target/debug` or `target/release`, `rust-analyzer` as "Language server") and **Java / Kotlin** (Gradle and Kotlin compile daemons as "Build daemon", Spring Boot, Maven (plexus classworlds) and Quarkus dev as "Dev server", `jdtls` as "Language server"). A language server is a leftover only when its editor is gone and it is idle. A build daemon's reason line says that stopping it only makes the next build start a little slower. Java and Kotlin processes are looked at only after Keel has read their arguments, and a Java app inside a `.app` bundle (for example IntelliJ's own JVM) is never a candidate. Each shows a kind ("Dev server", "Jest worker" ...).
- *Guards* (shown as protected, never stale, never offered for stopping): running under tmux / screen / zellij; managed by pm2, nodemon, supervisord, foreman, overmind or launchd; Docker; well-known services (postgres, redis, mysqld, mongod, nginx, httpd, ollama, memcached, elasticsearch); macOS system processes; Keel itself; pid 0 and 1. A process whose live parent is still busy (over 1% CPU in the last 2 minutes) is never counted as abandoned. Keel only lists your own processes.
- *Zombies* are listed with "Zombie · waiting for zsh to clean it up", 0 MB, and can never be stopped.
- A reason line says why, e.g. "Agent exited · idle 1h 36m", "Terminal closed · idle 1d", "No connections on :3000 · idle 3h 8m". Abandoned processes that are not idle yet are counted in a note ("2 recently orphaned · not idle yet"); they are not part of "Clean up all" but can be stopped one by one.

**Process details everywhere.** Every group (AI agent sessions, AI apps, other apps, leftover origins) expands with a chevron. A row shows a stop icon (at the end of the first line), name, tag (MCP server / Helper / Leftover / Zombie / Protected / Main app), memory, CPU, uptime, "PID 48213 · parent node (48100)" and the short command line (full text in the tooltip). Protected and zombie rows show a lock and the reason. At most 50 processes per group are kept; the rest is "and N more".

**Stopping, step by step.** Press the stop icon on a process row (one process), or the icon at the end of a group header (the whole session, all leftovers from that origin, or the power icon to quit an app). Read the confirm card (name, PID, memory, reason), confirm. Keel re-checks pid + start time + owner + name immediately before signalling and sends **SIGTERM only**. After 3 seconds it checks who is still alive: a toast says "Stopped 5 · freed 1.2 GB", and a card stays visible with **Force quit N** for the survivors (SIGKILL, re-verified again). Zombies, protected processes, Keel and pid 1 or lower are never offered. Stopping the root of an agent session says "This ends the Claude Code session in dunder. You can resume it later with `claude --continue`." **Clean up all** stops every idle, abandoned, non-zombie leftover the same way. An app group's power icon quits the app (graceful `NSRunningApplication.terminate()`; the app may ask to save); a helper process of an app can be stopped on its own too, with a warning that quitting the app is safer.

**By-owner memory bar.** The Memory tab bar shows who uses memory: the 4 largest apps, AI agents, Leftovers (striped red) and everything else, with a legend. App / Wired / Compressed / Cached / Swap are one small caption line. Pressure is green (Normal), amber (Elevated) or red (Critical) and tints the header dot and the pressure word. A group's size turns amber from 2 GB and red from 4 GB.

**Notification action.** When memory pressure reaches your "Warn me at" level and leftovers exist, the notification says "2.4 GB of leftovers can be freed" and has a **Review leftovers** button that opens the panel on the Memory tab at Leftovers. Nothing is stopped from a notification.

**Workspace fixes.**
- Protected worktree reasons are specific and never cut off: "3 uncommitted files", "1 commit not pushed", "locked". Each row shows size and last activity: "dunder · 3 uncommitted files · 2.1 GB · edited 3 d ago". Reasons wrap to two lines everywhere.
- Protected worktrees sit behind a collapsed row ("5 protected worktrees · never offered for deletion"), with **Show in Finder** and **Open in Terminal** (a plain "open with Terminal", no Automation permission).
- **Removing protected worktrees (opt-in).** Tick protected rows (never pre-selected, never part of "Select all") and press the separate red **Remove N protected · X GB** button. The confirm card lists what is at stake per worktree. Before anything is removed: uncommitted and untracked files are saved with `git stash push --include-untracked -m "Keel rescue: <branch> <date>"` (the stash lives in the repo: `git stash list`); locked worktrees are unlocked first; if either step fails that worktree is skipped (and re-locked), and unsaved work is never deleted. Files that git ignores (`.env`, local databases) are **not** in the stash: they go to the Trash together with the folder, where you can still get them back until the Trash is emptied. The **branch is never deleted**, so unpushed commits stay in the repo; a worktree on a detached HEAD gets a rescue branch named `keel-rescue/...` first, so its commit cannot be lost. Worktrees with a process inside stay unticked ("In use by node"). The folder then goes to the Trash. Result: "Removed 3 protected worktrees. 2 had changes saved to git stash. Empty the Trash to free X GB."
- "Prune records" now says "Folders already deleted. Only cleans git's bookkeeping; no files are touched."

**Docker (v0.2.7).** When Docker (Docker Desktop, OrbStack, Colima or a plain engine) is running on this Mac, the Memory tab gets a **Docker** section after "Other apps". The first row is the virtual machine: "Docker VM · 4.1 GB", the memory of the VM processes Keel already sees. Then one row per running container: name, image, memory, CPU, how long it has been up, and its compose project (or "Standalone"). Two words can appear next to a name: **Idle** (CPU under 1 % in every reading for your idle threshold; Keel takes a reading only while you look at the tab, so this means "quiet whenever Keel looked") and **Orphaned** (its compose folder no longer exists on disk). A stop icon on a row opens a card that names the container, its image and its memory: "Keel runs docker stop <name>. The container is stopped, not removed; docker start <name> brings it back." Containers are never part of "Clean up all" and there is no stop-all. Keel finds the `docker` program in `/usr/local/bin`, `/opt/homebrew/bin`, `~/.docker/bin`, Docker Desktop's app folder or `~/.orbstack/bin`. It reads Docker only while the panel is open on the Memory tab (at most every 30 s, 4 s timeout, at most 50 containers), keeps the last result, and shows no Docker section at all when Docker is not running, is not installed or points at a remote engine. Keel only reads a Docker engine that is already running; it never starts Docker, OrbStack or Colima. The Docker VM row also counts the Apple Virtualization VM service (`com.apple.Virtualization.VirtualMachine`) while Docker Desktop, Colima, OrbStack or vfkit is running. "Orphaned" is shown only when a compose folder is certainly gone (the folder is missing but its parent exists); Keel never looks inside Documents, Desktop, Downloads, iCloud Drive or `/Volumes`, so an unplugged drive or a privacy prompt cannot make a container look abandoned.

**Settings.** *Idle threshold* (30 min / 1 hour / 2 hours), *Menu bar shows* (AI limits rings, or Memory: three blocks that fill as memory is used, amber at Elevated, red at Critical, plain otherwise), *Warn me at* (Elevated by default, or Critical). *Tell me about idle processes* (on by default: one batched notification for things idle past the idle threshold) and *Tell me when an agent finishes* (off by default).

**Sampling.** 2 s while the panel is open; when it is closed, 5 s under Elevated or Critical pressure and 15 s when memory is Normal.

**Steadier sessions.** Session rows keep a fixed order (oldest first) and show the host app and running time ("Claude Code · Default · iTerm2 · 2 h 5 m"). Without hooks, a session stays "working" until its CPU has been quiet for 60 seconds, so it no longer flickers between working and idle. Hook and status-line events carry the pid of the Claude process, so two sessions in the same folder are kept apart (Keel refreshes its installed scripts at launch). A "Keel" line under Agent Awake, at the bottom of the panel on every tab, shows Keel's own memory and disk use.

**UI fixes.** Every button's whole visible shape is clickable (tabs, gear, rows, checkboxes, switch, segmented choices). There are **no animations** (v0.9.0 adds one exception, the first-launch introduction): state changes are instant and a pressed button only changes its background colour. The panel is driven by a `PanelViewModel`, so no view touches `AppModel`. Deprecated AppKit/SwiftUI calls from the first build were replaced (`activate()` on macOS 14+, `foregroundStyle`).

## [0.1.0]

- **Now tab**: usage limits for Claude Code (per profile) and Codex, agent sessions (needs you / working / idle) with a Jump button, and cleanup suggestions.
- **Memory tab**: system memory and pressure, AI agents with their MCP servers, leak alerts when an agent grows fast, AI apps and other big apps, and (when Docker is running on this Mac) a Docker section with the VM and your containers (v0.2 adds leftovers and the by-owner bar, see below).
- **Workspace tab**: scans your code folders for git worktrees, marks stale ones, shows how much space they use, and moves them (or only their `node_modules`) to the Trash after you confirm.
- **Agent Awake** (footer): keeps the Mac from sleeping while agents are working. Pauses itself on low battery, heat, or after 4 hours. It does not stop the lid from sleeping a MacBook: see [Agent Awake](docs/USER_GUIDE.md#agent-awake).
- **Settings**: appearance (Match system / Light / Dark; also the theme button in the header), Accounts (name, colour, Claude and Codex folders, Connect / Disconnect of the Claude hooks, Open terminal, new terminals follow the switch), scan folders, thresholds, open at login.
