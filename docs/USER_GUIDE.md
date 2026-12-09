# Keel user guide

How to install, set up, use and remove Keel. What Keel reads and writes is listed in [PRIVACY.md](PRIVACY.md); what changed in each version is in [CHANGELOG.md](../CHANGELOG.md).

## Installing

1. Download `Keel-<version>.dmg` from the [latest release](https://github.com/jyash97/keel/releases/latest)
   (or build it yourself, see the [README](../README.md#build-from-source)).
2. Open the disk image and drag **Keel** onto **Applications**. Run Keel from Applications, not from the disk
   image or Downloads: macOS runs apps from those places from a temporary copy, and then Open at login cannot work.
3. Open Keel. If the release is not notarized (releases are notarized once the maintainer has set that up), macOS says it cannot check the app for malicious software and does
   not open it the first time:
   - **macOS 15 (Sequoia) and later:** open **System Settings > Privacy & Security**, scroll down to the
     message about Keel, press **Open Anyway** and confirm with your password or Touch ID.
   - **macOS 13 and 14:** in Finder, right-click (or Control-click) Keel and choose **Open**, then **Open** again.
   You do this once; after that Keel opens normally.
4. The Keel icon appears in the menu bar. Click it to open the panel. Opening Keel again while it runs (a double-click
   in Applications, Spotlight) also opens the panel.

**Opened it from the disk image or Downloads?** The panel opens on **Move Keel to Applications?** with **Move** and
**Not now**. Move puts Keel in Applications, opens it from there and quits the copy you opened, so it keeps working after
you eject the disk image and can open at login. From the disk image Keel copies itself (the disk image is not changed);
from Downloads it moves the app you opened (nothing is copied and left behind). If Applications already has an older
Keel, the card asks to **Replace** it, and the old one goes to the Trash; if it has a newer one, **Open it** opens that
one instead. If your account cannot add apps to Applications, the card says so and **Show in Finder** opens both
folders so you can drag Keel there (Finder asks for an administrator). Only Keel's own app moves; your settings and your
Claude and Codex folders are not touched. Not now is remembered for that copy; **Settings > Mac** keeps a **Move to
Applications** button.

**Why the warning?** Builds without an Apple Developer ID are signed ad hoc, so macOS cannot vouch for who made
them. You do not have to take anyone's word: the complete source is in this repository, the release disk image is
built by GitHub Actions from a tagged commit (its SHA-256 is published next to it), and `./scripts/build-app.sh`
builds the same app on your own Mac.

**Updates.** Keel checks a small `version.json` once a day and tells you when a new version is out
(**Settings > Advanced > Updates** turns this off; a build without an update address has no switch). The notice is a
Later notification (silent, in the next summary). **Update now** at the top of Settings downloads it, checks it comes
from the same developer, and restarts Keel (agents keep running); it needs a signed copy of Keel in Applications.
Otherwise use **Download**: open the disk image and drag Keel to Applications again, replacing the old copy.

**Free.** Keel costs nothing and has no license keys. If it helps you, **Settings > Support Keel** has
**Star Keel on GitHub**: a star helps other people find it. For help, open an issue on GitHub.

## First run

1. The first time Keel starts it opens its panel by itself (later, click the Keel icon in the menu bar). The first time the panel opens it shows a short setup in four screens (five when Keel finds more than one Claude folder), at your own pace (nothing advances by itself):
   - **1 of 4, "What do you want Keel to do?"** One line says what Keel found ("Found Claude Code (Work, Personal) and Codex · 2 agents running", or "Keel didn't find Claude Code or Codex yet" with only the last three goals offered). Then tick what helps: *Don't run out of usage* (limits in the menu bar, agents pause at 90%), *Know when an agent needs me* (a notification when an agent waits or asks, with a jump to it), *Keep my Mac fast* (pause agents when memory is very tight; ticked at first on a Mac with 16 GB or less), *Free up disk space* (find old copies of projects agents made; nothing is removed without you) and *Keep the Mac awake on long runs* (only while an agent works, stops at 25% battery). The button counts your ticks ("Set up 3 things"; with none it says "Continue"). When `~/.claude` is the only Claude folder, this screen also says "Keel found your Claude Code folder: ~/.claude", marked **Always kept**, with a name for it (your organisation from the login, else "Personal", or pick one of the suggestions) and one sentence: "Keel always keeps this folder: you can rename it, not remove it. Keel never moves or deletes anything in it."
   - **2 of 5, "Keel found more Claude folders"** (only when there is a Claude folder or an account besides `~/.claude`, such as `~/.claude-work`; the next screens then read "3 of 5" to "5 of 5"; when every other folder is already an account the title is "Your Claude folders"). The first row is `~/.claude` with its name. Each other folder shows its path, who it is signed in to and how many sessions run in it (when Keel knows a folder has no sign-in it says "Not signed in to Claude yet", and "Codex: not signed in yet" for an account's Codex folder, with "You can sign in after setup: Settings › Accounts, or the account's checklist."; when Keel cannot tell, it says nothing), and three choices: **Separate account** (its own account in Keel, with its own limits), **Part of** `~/.claude`'s account (the same login: one Claude login is one account, so Keel counts it as part of that account, one card and one set of limits) or **Ignore** (Keel leaves it alone and remembers that). Keel picks for you from what it reads: the same email as `~/.claude` is Part of, a different login is Separate account, the folder your shell sets `CLAUDE_CONFIG_DIR` to is Separate account (Keel finds that folder even before a session ran there), and a name like `~/.claude-backup` or anything Keel could not check is Ignore. A choice you made before (in Settings, or an earlier setup) stays as it is. An account you already have gets the same three choices for what it is now: **Separate account** (it stays as it is; ticked at first), **Part of** another account (ticked at first only when Keel thinks the two use the same login, with the reason under it: "Signed in as the same login as Work") or **Ignore** (it leaves Keel's list, as Remove in Settings). Those two show a confirm card when you press **Continue**, with the same words as in Settings; Cancel keeps everything as it was. Your pick always wins. No folder is moved or deleted; only Keel's own list changes. **Skip for now** writes nothing for the folders Keel found. You can change each choice later in **Settings > Accounts**.
   - **"Should new terminals use the account you pick?"** (only with two or more accounts, counting what the folders screen will add, when your shell is zsh, bash or fish and new terminals do not follow Keel yet; it adds one to the count). When this is on, every new terminal window starts as the account selected in Keel; terminals already open keep theirs. When it is off, terminals use whatever your shell files set, and **Open terminal as** in Keel still opens one for any account. The screen shows the exact lines Keel adds and the file (for example `~/.zshrc`; for fish, a file of Keel's own in `~/.config/fish/conf.d`), and says "Keel backs the file up first and takes these lines out again when you turn this off." **Turn on** makes the change (the same as in Settings > Accounts; if your own shell file sets `CLAUDE_CONFIG_DIR`, Settings' card explains first); if it cannot, the reason shows under the buttons and the screen stays. **Not now** (or Esc) goes on without it. Nothing touches a shell file before you press Turn on.
   - **2 of 4, "Back up your settings first"** (Recommended; "3 of 5" after the folders screen). Before Keel changes anything, it can save a copy of your Claude Code and Codex settings on this Mac. The screen lists what is in the backup (for each Claude folder Keel will use: `settings.json`, `CLAUDE.md`, `keybindings.json`, commands, agents, skills and output styles; `~/.claude.json` without your prompt history; for Codex: `config.toml`, `hooks.json`, `AGENTS.md` and prompts) and what never is (sign-ins and passwords, your conversations and prompt history, secret values, which are replaced with "removed by Keel: secret", and shell files, of which Keel only notes the size and fingerprint). It is saved in `~/Library/Application Support/Keel/Backups` and stays on your Mac. **Back up now** makes it ("Backed up: 42 files · 3:40 pm", with **Show in Finder**; when the newest backup already holds these files unchanged, that one is shown), then the button reads **Continue**. If it fails, the reason shows in red and **Back up now** tries again. **Skip** (or Esc) goes on without it; Keel still backs up by itself before its first change to any file.
   - **"Turn on Keel's status line"** (never in the first setup; after an update or in Run setup again, when an account's status line is off, replaced by another one, or Keel's script is missing). "Keel reads your usage limits from Claude Code's status line, and these accounts don't have it yet:", one row per account with its state, the drawn status line below, then **Turn on for Personal** (or "for 2 accounts"): the usual Show limits and status card, then the change with a backup first; your own status line keeps running through Keel's. A problem shows under the buttons, one line per account. **Not now** (or Esc) goes on.
   - **3 of 4, "Here's what changes"** One plain line per change, such as "Adds a status line and hooks to Claude Code for Work and Personal (a backup is kept)", "Pauses agents at 90% of a limit" or "Asks macOS to allow notifications", and the exact files under **Details**. When it turns on Show limits and status, a small drawn terminal shows how Claude Code will look: a prompt and, under it, Keel's status line with sample values (`Personal · Opus 4.5 · Worktree: fix-login · 5-hour: 38% · Week: 12% · Context used: 41%`; the account name only with two or more accounts), and "Claude Code shows this line under your prompt. If you already have your own status line, yours stays and Keel reads the limits behind it." **Turn on** makes the changes; **Back** changes nothing (it goes back to your choices, past the backup screen). This screen is left out when none of your goals edits an agent's files.
   - **4 of 4, "You're set."** One row per goal says what is on now ("Limits on for Work and Personal · numbers appear after Claude's next reply") or why it did not work, with **Try again**. If you use Codex and chose a pause goal it adds "One more step for Codex: in a Codex session, type /hooks and choose Trust for Keel." **Open at login** is on (turn it off here if you like; opened from the disk image or a temporary copy macOS made, it is off and dimmed, with a note saying to move Keel to Applications first), **Share anonymous usage stats** is off, and **Open Keel** closes the setup. Keel is free and needs no sign-up. At the bottom, **Star on GitHub** opens Keel's GitHub page in your browser, if you'd like to help; the setup stays open and it is not needed.
   **Skip for now** (top right) leaves without changing anything. Keel asks macOS to allow notifications only when you tick *Know when an agent needs me*, or the first time it has something to tell you.

   **Run setup again.** Right-click the Keel icon in the menu bar and choose **Run setup again…**, or press **Run setup again** in **Settings > Advanced**. Every step that applies on your Mac shows again: nothing is ticked, Open at login shows what it is now, and nothing changes until you tick goals and press the button, pick a folder's choice or confirm an account's card.

   **After an update.** Keel remembers which setup steps you have been through. When an update adds a step (or a step starts to apply, such as the folders step once you have a second Claude folder), Keel does not pop it up while you work: the next time you click the Keel icon, the panel shows only the steps you have not seen, in place of the Now tab, marked "New in Keel · 1 of 2". **Later** (top right, or Esc on the first step) puts them off until Keel starts next time; **Continue**, or a step's own **Skip**, means you have seen it and it does not come back. When the last new step is not "You're set.", the panel goes back to the tabs with a short "All set." Updating from Keel 1.0.0 shows the folders screen (when you have a Claude folder or account besides `~/.claude`), the terminals screen (with two or more accounts), "Back up your settings first" and, when an account's status line is off, "Turn on Keel's status line", and nothing else. With two accounts, an update from the build before shows only the terminals screen ("New in Keel · 1 of 1").
2. Everything the setup turned on can be changed in **Settings** (the sliders button at the top right). Under **Accounts**, check the list Keel found: one row per account, with "Current" on the one you selected (new terminals use it once **New terminals use the selected account** is on). Open the row you use and switch on **Show limits and status** to see your usage limits; read the card, which says in one sentence what changes and lists the exact files under **Details**. Switch on **New terminals use the selected account** if you want new terminals to follow the account you pick in the header. Limits appear after Claude's next reply. Working in the VS Code or Cursor extension? It never runs the status line, but Claude Code saves the usage it loads there (its **Account & usage** view, for example), and Keel shows those numbers whenever they are newer than the terminal's. While Keel's status line is off for an account, its card says in amber that its numbers can be behind, with **Turn on**.
3. Settings is sorted by subject: **Accounts**, **Agents** (how Keel tells you, finished turns, stuck subagents, permission prompts, quiet hours), **Usage limits** (choose **At 90%** next to **Pause agents at** if you want agents paused before they run out of usage; it asks first), **Memory** (**Pause agents when memory is** can pause them when your Mac runs low on memory), **Mac**, **Appearance** and **Backups**. Each number sits under its switch and shows only while that switch is on, rows that cannot apply on your Mac are left out, and if a change fails the reason shows in red right under it. Terminal and Dock details, Codex folders, update checks and usage stats are under **Advanced** at the bottom. The folders Keel scans for old worktrees (it uses the ones that exist among `~/code`, `~/Code`, `~/dev`, `~/Developer`, `~/projects`, `~/Projects`, `~/src`, `~/work`, `~/repos`, `~/github`, `~/git`, and never Documents, Desktop or Downloads unless you add them) are on the Cleanup tab, in the closed **Folders and age** section under the results. Use **Add a folder…** there for other folders.
4. Open the **Cleanup** tab and press **Find old copies**. Review the list, untick anything you want to keep, then press **Move N to Trash** in the bar pinned to the bottom of the tab, which stays in view while the list scrolls (read the card first). The list updates at once and a line says "Removing N worktrees…" while the folders move to the Trash; you can put them back until you empty it. Want the space back right away? Open the **…** menu beside the button and choose **Delete for good** (the line under the button turns red and says "Deletes for good"; it is remembered; the button then turns red and reads **Delete N**, and the card says it cannot be undone and that files git ignores, such as `.env`, go too). Move to Trash is the default until you choose. The same **…** menu holds **Delete merged PR branches (git branch -d)** and **Remove node_modules · size**; the line under the button always says what the button will do ("Moves to the Trash · branches stay"). `node_modules` always goes to the Trash. Worktrees with unsaved work stay behind a collapsed row ("Kept safe") unless you open it.
5. Optional: switch on **Agent Awake** in the footer when you start a long agent run.
6. Optional: **Share anonymous usage stats** (off by default). The last setup screen has the switch; if you skipped the setup, a card on the Now tab asks once; you can change it any time in **Settings > Advanced > Usage stats**. See [Usage stats](#usage-stats-optional) below.

## Skills

**What a skill is.** A skill is a folder with a `SKILL.md` file in it: a name, when the agent should use it, and the steps. It is a set of instructions, like "how we write tests here", that an agent can pick up when it fits the job. Claude Code and Codex each look in their own folders, so a skill made for one is invisible to the other, and each Claude account has its own folder too. The **Skills** tab shows every skill Keel found, in one list, with "Works in" saying which tools and accounts can use it now. The tab is one section per kind (Skills, Connected tools, Commands, Sub-agents, Hooks, Plugins, Instruction files). Click a header to open or close it; Skills starts open, the rest closed, and a section with a problem opens itself with a "Needs a look" label. The line under the title ("12 skills · 5 connected tools · 2 need a look") counts what Keel found, and a long list shows its first 8 with **Show all N**.

**Use everywhere.** Turn on **Use everywhere** on a skill and Keel adds a link to it, so every agent (Claude Code and Codex) and every Claude account Keel knows can use it. The original stays where it is: nothing is moved, copied or edited, and a skill in a project stays in that project and in its git history. Before anything changes, one card says what will happen and lists every link under **Details**. A skill with a critical finding from the security check gets a red confirm card that names the finding. **Use all mine everywhere…** opens a list with your own skills ticked and the others unticked (with the reason), so you can turn on several at once. **Keep every account up to date** adds the skills you use everywhere to any Claude account that lacks them, including an account you add later; it never turns Use everywhere on for a skill you did not choose.

**Good to know.** Once a skill is used everywhere, Claude Code prefers it over a project's own copy of the same name, and Codex lists both. To try an edit in a project, turn Use everywhere off first. Two different skills with the same name need a choice: **Fix** on the skill's row ("Needs a fix") opens its details, where **Use this one** picks the version.

**How to undo it.** Turn **Use everywhere** off. Keel removes only the links it made (it keeps a list of them in `~/Library/Application Support/Keel/skill-links.json`) and leaves your skill folders alone. A link you made yourself, or one you changed afterwards, is never touched. To undo it by hand, delete the link: `~/.agents/skills/<name>` and `<account folder>/skills/<name>` are links, so removing one does not remove the skill it points to.

**Other lists.** Under the skills, closed lists show the connected tools (MCP servers), plugins, commands and helpers, hooks and instruction files (`CLAUDE.md`, `AGENTS.md`). Keel only reads these. **Snapshot > Save a snapshot** (in the Skills tab) saves a copy of the lockfile to compare with later.

## Now, Memory and Cleanup

Each tab has one line under its name that says what it is for.

**Now.** "What your agents are doing and how much of your limits is left." If something keeps Keel from telling you that an agent needs you, one line at the very top says so: notifications are off or show no banner (with **Open System Settings** or **Allow notifications**, and a close button), "Keel can't see when Claude Code needs you" (Show limits and status is off where Claude Code runs, with **Turn on**), or "Keel sees questions late" (Keel could not add its question entry to that folder's `settings.json`, and why). Then what needs you: **Waiting for you** lists every session that needs you, from every account (a question, a permission prompt in the terminal, a subagent that may be stuck), each with **Jump**, and the permission requests waiting in Keel (with **Answer permission prompts in Keel** on). With two or more accounts each row names its account ("Claude Code · Work · api"). After it come agents paused for memory, then the lid check or "your Mac slept". Paused for memory reads "Agents paused" over "Memory is very tight. They carry on by themselves when memory frees up.", with **Resume now**. Then **Limits and sessions** (**Your accounts** once you have two): one card for each Claude Code account and for Codex. With one account the card is called "Claude", with no account name and no colour dot. With two or more accounts, only the cards of the account in use are drawn in full; each other account is one quiet line under **Other accounts** (switch with the pill to see it), except a folder that is not one of Keel's accounts, which stays in full. A card's sessions that need you are in **Waiting for you**; the card says how many ("1 needs you, above"), and so does a folded account's line. A card shows its two meters, **5-hour** and **week**, with the number first ("41%", amber from 70%, red from 90%) and when each resets. A thin tick on the bar marks the level where Keel pauses agents. Under the meters, one line sets that level and a budget: **Pause at 90%** (Don't pause, 80%, 85%, 90%, 95%, or "Different for 5-hour and week…", which opens Settings) and **Budget $5 a chat** (Codex: tokens) so a long conversation stops before it costs too much. This line shows once for each tool, on the first Claude Code card and on the first Codex card, not on every card. The two menus change the settings for **all accounts**; the first time you choose a level or a budget while pausing is off, Keel shows the same card as Settings and then turns it on. Below that is your daily usage (a small chart, **Last 14 days** opens the longer one), and under a hairline the account's own sessions. When an account is paused near a limit its card says **Paused**, with **Resume**, why and when it is back ("Paused at 91% of the 5-hour limit, back at 2:00 pm"); a conversation that reached its budget says the same on its own row. After Resume, send the agent a message to continue. The pause is for the account: a session you start while it is already over the line is stopped at its first prompt, with the same sentence in the terminal. If Keel has not seen the numbers yet (they come with Claude's first reply), that first prompt runs and the agent stops at a later step. Raise the level or press **Resume** to go on; Resume lasts until the window resets, unless you then choose a higher level, which pauses again when reached. A pause lifts by itself when the window resets, and within 10 minutes if Keel is not running. Sessions read plainly ("api · Needs you", "api · Working", "api · Idle for 12 min", and "Asking you a question" when it asks one); idle ones fold into "3 idle". A row shows what the conversation has used ("$3.10 of $5") and its context. When a session has subagents (helper agents), a line says "2 subagents working", or "1 subagent may be stuck · 14 min" in the warning colour. A permission request in **Waiting for you** has **Allow** as its main button only when Keel shows the whole request; for a file edit, a web fetch or an MCP tool (shown only in part) **Answer in terminal** is the main button, with **Deny**. Sessions Keel cannot tie to an account (Gemini, opencode, a Claude folder you chose to Ignore) are under **Other sessions**. At the bottom, **Worth a look** has at most two lines, amount first ("2.4 GB · 3 left running by agents", "4.2 GB · 6 old worktrees"), each with a **Review** button that opens the Memory or Cleanup tab. Blocks with nothing to say are left out.

**Memory.** "What is using your Mac's memory, and what agents left running." The header says "Memory is fine", "Memory is getting tight" or "Memory is very tight". **Left running by agents** lists processes an agent or terminal started that are idle and no longer needed, grouped by folder ("api", with "Claude Code · 2 processes" under it). Each process shows two lines: its name, size and stop button, then the one fact that matters ("Quiet for 1h 36m · port 3000"; for an agent's own process "CPU 4% · running 1h 40m"). **Details** at the end of that line shows the rest: who started it, the command and the plain reason ("Claude Code has closed · quiet for 1h 36m", "What started it has closed", "Nothing has used it for 3h 8m"). **Quiet for a while** lists things that are still open but have not done anything for a while ("quiet 3 h"). Under the state line, a row offers (only while it is off) to pause agents until memory frees up (**Turn on** opens the choice in Settings > Memory). **Kept safe** marks what Keel never stops. Everything else (who uses the memory, AI agents, AI apps, other apps and Docker) is under one closed row, **What’s using memory**; Keel remembers whether you left it open, and it opens by itself when the Now tab sends you to the containers. The one-line description under each tab shows for your first five visits to that tab, then it is only the tab’s tooltip. Before anything is stopped, a card asks one question ("Stop 3 processes using 1.2 GB?") and lists them under **Details**. The list is open when it is short.

**Cleanup.** "Old copies of your projects that agents made (git worktrees), and the space they use." It shows the space first ("4.2 GB in 6 old worktrees") and why each one is old ("Merged and untouched for 14 days"). Worktrees with work that is saved nowhere else are kept safe: "Kept safe: 3 — they have unsaved work". They are never ticked for you; removing one is a separate button ("Remove N anyway") and Keel saves the work first (it stashes unsaved changes, or for a detached HEAD makes a `keel-rescue/...` branch, then moves the folder to the Trash).

If macOS does not let Keel read one of your scan folders (most often because **Don't Allow** was pressed on "Keel would like to access files in your Desktop folder"), a card above the results says so: "macOS isn't letting Keel read Desktop" (or Documents, Downloads, a drive's name, or the folder). Anything in that folder is missing from the list, and the heading then reads "Nothing found in the folders Keel could read" instead of "Nothing to clean up". **Ask again** makes macOS forget that answer (Keel runs `tccutil reset` for its own app only) and scans at once, so the macOS question comes back; choose **Allow**. **Open System Settings** opens Privacy & Security > Files and Folders, where you can switch Keel on; Keel scans again when you come back. **Remove folder** takes the folder off the scan list. When nothing is old, the Now tab's **Worth a look** shows "Keel can't read Desktop" with **Fix**, which opens the Cleanup tab.

## Notifications

Keel has two kinds. **Right away** (with sound): an agent needs you now (a question or a permission prompt: "Claude Code in API refactor needs you"), Keel paused an agent at a limit, memory is very tight, or sleep was left off after lid-closed mode. **Later** (silent): everything else (an agent finished, a subagent may be stuck, a session uses tokens fast, usage credits, limit resets, things quiet for a while, something grows fast, Agent Awake letting go, a new version). Later notifications come together in one notification at most once an hour ("3 updates from Keel" lists them) and wait from 10 pm to 8 am. A session is named the way its Now row names it: its terminal tab's title when Keel has read one, else its folder. With two or more accounts, "needs you" and "finished" also name the account after it ("Claude Code in API refactor needs you (Work)"), so you know which one to go to.

A notification goes away by itself once it is no longer true: "needs you" when the session ends or its turn is over, "finished" when you send the next prompt, a memory notice when memory frees up, "paused by Keel" when the pause lifts, "Sleep is still turned off" when normal sleep is back, "Keel X is available" once you run X.

**Settings > Agents** holds the choices. **An agent needs you** has no switch (it always comes right away) and a **Send test** button; the line under it says plainly when Keel can't tell you (notifications off, or an account with Show limits and status off, with **Turn on**). **Other notifications** turns the Later ones off altogether. **Quiet hours** (on, 10 pm to 8 am) can be switched off or moved with **From** and **Until**; while some wait, a line says how many. Each Later kind also has its own switch where its subject is: An agent finishes and A subagent may be stuck in Agents; paid credits, tokens fast and resets in Usage limits; memory, things left running and fast growth in Memory.

If an agent needs you and Keel could not tell you (notifications are off for Keel, Keel's alert style is None, or macOS was never asked), the top of the Now tab and the menu bar's tooltip say so once, with **Open System Settings** or **Allow notifications**; the menu bar shows its amber mark. Keel sees "needs you" for Claude Code only in an account with **Show limits and status** on: while Claude Code runs in a folder where it is off, the Now tab says "Keel can't see when Claude Code needs you", with **Turn on**.

## Agent Awake

The switch in the footer keeps your Mac from going to sleep **on its own** while an agent is working. Keel asks macOS not to idle-sleep, nothing more: by itself it does not change any sleep setting and needs no admin rights (lid-closed mode, below, is the one exception). It lets go when no agent has worked for 10 minutes, below the battery floor you set in Settings (when not on power), when the Mac gets hot, and after 4 hours. The footer and a quiet notification say which: "Agent Awake is waiting · the Mac is hot" or "· the battery is at 20%" (it goes on by itself), "Agent Awake turned off after 4 hours" (turn it on again in the footer).

**What it cannot do by itself: the lid.** Closing the lid of a MacBook sleeps it, with Agent Awake on or off, unless you turn on lid-closed mode (below) or clamshell mode applies. An agent that is mid-reply stops, and Claude Code may print "Your computer went to sleep mid-response". The footer is one short line: "Keeping your Mac awake while agents work · stops at 25% battery" while it holds, and "Agent Awake is off" when the switch is off; hover over it for the lid explanation (it is the row’s tooltip, not a second line). Lid-closed mode (below) is the opt-in that changes this.

**Clamshell mode keeps agents running with the lid closed.** macOS does not sleep a MacBook on lid close when it has all of these: the power adapter, an external display, and an external keyboard or mouse. When Keel sees the power adapter and an external display, the footer says "Keeping your Mac awake while agents work · lid can close" in place of the battery part (and adds "· lid can close" to the "no agent is working" line). Keel cannot see the keyboard or mouse, so check that too. A display that is only mirrored onto the built-in screen may not be seen.

**Lid-closed mode (opt-in, asks for your password).** Settings > Mac > "Keep running with the lid closed" (the Agent Awake footer’s tooltip says where it is). Off by default. While it is on, Agent Awake switches itself on every time Keel starts and does not time out after 4 hours: the footer reads "Lid-closed mode is on · start it when an agent works" until an agent works. **A run never starts by itself:** once an agent works, the footer adds "Agents are working. Start lid-closed mode before you close the lid." with a **Start lid-closed mode** button, and one quiet notification ("Keep running with the lid closed?") says so per burst of work. Only that button opens the macOS password prompt, so it never takes the keyboard from the terminal you are typing in; if you cancel it, the button stays. Each run ends after the longest run you set. The first time you turn it on, a card says what it does: while agents work with the lid closed your Mac stays fully on and the Apple menu cannot put it to sleep either (use it on a desk with airflow, never in a bag), Keel asks for your password when a run starts, the same prompt adds one small startup file (below), and normal sleep comes back when agents have been idle for 10 minutes, the battery reaches your floor, the Mac gets hot, Keel quits, or after the longest run you set (1 to 8 hours, 4 by default). While it runs, the footer reads "Keeping your Mac awake with the lid closed until 2:30 am · stops at 25% battery". The macOS password prompt is the only time Keel asks for admin rights; Keel never sees or stores the password. The section is left out of Settings on a Mac without a battery.

How it stays safe: the script that runs as root is a constant compiled into the app, never a file on disk; only whole numbers that Keel checked and one quoted path are passed to it; the root shell starts with a clean environment (`env -i`, and the prompt itself runs in a separate `osascript` process with a clean environment, so nothing of Keel's own environment reaches root); it runs `pmset -a disablesleep 1` and reads it back, then a background watchdog that wakes every 20 seconds and puts `pmset -a disablesleep 0` back on every way out it can control (deadline, 8 hours, Keel's request file deleted, Keel gone, battery at or below the floor, heat, or a signal). It cannot control SIGKILL, a crash or a power loss, so there is one more safety net: the same password prompt makes root write one small, fixed file, `/Library/LaunchDaemons/app.keel.lid-restore.plist`, that runs `pmset -a disablesleep 0` at the next startup. Its text is a constant in the script (nothing from your Mac reaches it), it is written only into a folder that only root can write, atomically, owned by root:wheel with mode 0644, and a normal end of the run removes it once `pmset -g` shows sleep back on. Nothing else is installed: no helper and no always-running daemon. macOS 13 and later may show a "Background Items Added" notice for that file and list it in System Settings > General > Login Items > Allow in the Background; switching it off there turns the safety net off. If a run does not end normally (a `kill -9`, a crash, a power loss), a restart fixes it by itself. Without a restart, Keel notices at the next launch or while the panel is open, sends a notification ("Sleep is still turned off") and shows a card that cannot be dismissed, "Lid-closed mode didn't end normally. Sleep is still off: ...", with a button that asks for the password once and runs only `pmset -a disablesleep 0` and removes the file. (If sleep is off but Keel remembers no run, the card is softer and can be dismissed: you or another tool may have turned it off.) To undo it by hand, run in Terminal: `sudo pmset -a disablesleep 0` and `sudo rm -f /Library/LaunchDaemons/app.keel.lid-restore.plist`. Details and the limits are in `Sources/KeelCore/Awake/README.md`.

**After a wake.** If the Mac slept while Agent Awake was on and an agent was working, Keel says so when it wakes: a notification, "Your Mac slept while Claude Code in dunder was working", with a Review button that opens the panel, and a card at the top of the Now tab with the same words and a Dismiss button. It explains the lid and clamshell mode. What Keel noted at the moment of sleep (that Awake was on, and the name of the first working session) stays in memory and is dropped at wake. Nothing is written to disk. (When the lid was closed, the lid check below replaces this notice if it failed.)

**The lid check.** Keel checks every lid-closed period that mattered: a lid-closed run was on, or an agent was working with Agent Awake on. When you open the lid, a "Lid check" card appears at the top of the Now tab (until you press Dismiss). **Passed** (green dot): "Lid closed 1 h 12 min. Your Mac stayed awake and Claude Code in orbit kept working." (or "...; no agent was working."). **Didn't hold** (amber dot): "Your Mac slept 2 min after the lid closed (2:03 pm to 2:41 pm)." with the reason, for example "Lid-closed mode was off.", and a "Lid-closed mode…" button when the fix is in Settings; Keel also sends one notification, "Lid-closed run didn't hold", and the "Your Mac slept" card is left out for that wake. **Couldn't tell**: Keel was not running for part of it, or its own readings were interrupted. A lid closed for under 30 seconds, or on an idle Mac, is not checked. Settings > Mac shows the last result under "Keep running with the lid closed" ("Last lid-closed run: passed today 2:20 pm · 1 h 12 min"). To test it: start an agent, close the lid for a minute, then open it. Keel reads the lid state (`AppleClamshellState`, locally), the sleep and wake notifications and lid-closed mode's own state; it saves only the last result (verdict, times, a count and a cause code, no folder names) and a marker while the lid is closed, in `lid-check.json` in its Application Support folder.

## What Connect changes (and how to undo it)

Switching on **Show limits and status** (called Connect in older versions; one tap, every hint offers **Turn on**) edits `settings.json` inside the profile folder (for example `~/.claude/settings.json`), after you confirm:

- Sets the **status line** to `~/Library/Application Support/Keel/bin/keel-statusline.sh`. That script saves Claude Code's status JSON (which includes rate limits) to a small file and then runs your original status line, so your own status line keeps working. If you had none, Keel's own shows under the prompt, one plain line, leaving out any part with no value: `Work · Opus 4.5 · Worktree: fix-login · 5-hour: 38% · Week: 12% · Context used: 41%`. That is the account (the `KEEL_ACCOUNT` name Keel gives new terminals, when it is set), the model, the worktree when the session runs in one, how much of the 5-hour and weekly limits you have used (from 70% of the 5-hour limit with its reset time: `5-hour: 82%, resets 4:10 pm`) and how full the context is. With an API key there are no limits, so the session's cost comes last instead: `Opus 4.5 · Context used: 41% · $1.23`. It is shown only in your terminal and sent nowhere. To use a status line of your own instead, set it in Claude Code with Show limits and status off, then turn it on again: Keel's script runs yours.
- Adds **hooks** for `SessionStart`, `UserPromptSubmit`, `PreToolUse` (only for `AskUserQuestion`, so Keel knows the moment Claude asks you a question), `PostToolUse`, `Notification`, `Stop`, `SessionEnd` and `StopFailure` (a turn that ended on an API error such as a usage limit). They call `keel-hook.sh`, which writes the latest event per session to a small file (never your prompt, a question's text, a tool's input or an error message; for `StopFailure` only one word saying why it stopped). It also adds five hooks for stuck-subagent detection: `SubagentStart`, `SubagentStop`, and `PreToolUse`, `PostToolUse` and `PostToolUseFailure` for every tool. They call `keel-subagent.sh`, which keeps one tiny file per running subagent (ids, times, the tool's name and a short command; never a prompt or an answer) and deletes it when the subagent stops. Your existing hooks are kept. A profile connected with an older Keel gets the hooks a newer Keel adds when Keel starts (no new `settings.json.keel-backup`, though a snapshot goes to Keel's Backups folder first; only Keel's own entries).
- Saves a backup next to the file, `settings.json.keel-backup`, each time you press Connect on a profile that is not connected yet. It is the file as it was just before that Connect, and it is made before anything else: if it cannot be saved, Connect stops and changes nothing, and the earlier backup stays until the new one is in place. Pressing Connect again on a connected profile does not touch the backup.
- Changes **only Keel's entries**: the rest of the file keeps your key order, spacing and final newline byte for byte, and what Keel adds follows your file's indent and spacing. Keel's new keys go after yours. The file's permissions are kept. Turning **Show limits and status** off again gives the file back byte for byte (if you changed nothing else meanwhile).
- If `settings.json` is a symlink (dotfiles setups), the real file behind the link is edited and the link is kept. Its backup goes to `~/Library/Application Support/Keel/link-backups/` instead of next to the real file, with secret values (keys under `env`, header values) replaced by `<removed by Keel: secret>`; put those back by hand if you restore from it. Keel never deletes a file it reaches through a link.
- If `settings.json` is not valid JSON, or its `hooks` or `statusLine` are not in the shape Claude Code writes, Keel changes nothing and shows an error. None of your hooks is ever dropped.

Keel never keeps or sends your conversation transcripts, and Connect sends nothing anywhere. (For Codex it reads the end of the session log in memory, to see its limits and whether it is waiting, and keeps only those numbers and event types.)

With **Session limits** on (v0.7.0), Connect also adds two more hooks, `PreToolUse` and `UserPromptSubmit`, that run `keel-guard.sh`; Disconnect removes them with the rest, and they are described in [What's new in v0.7.0](../CHANGELOG.md#070). Codex's `hooks.json` gets the same two entries and is listed in [PRIVACY.md](PRIVACY.md).

To undo: open Settings, open the account and switch off **Show limits and status** (it removes Keel's hooks and restores your original status line; a `settings.json` that Keel created and that is empty afterwards is removed). The backup restores the file as it was before your last Connect, so copying it back (`cp ~/.claude/settings.json.keel-backup ~/.claude/settings.json`) also drops any change you made to the file since.

## Backups (and how to restore by hand)

Keel keeps copies of your settings in `~/Library/Application Support/Keel/Backups/`, one folder per backup, named by
the time it was made (`2026-12-07 14.40.12`). A backup is made once at the first launch, before Keel changes a
`settings.json` (turning **Show limits and status** on or off, its own hook updates, the pause guard, permission
prompts) or a Codex `hooks.json`, before **Add account** and **Use everywhere**, before **Keep every account up to
date** links skills, before **New terminals use the selected account** is turned on or off, and when you press
**Back up now** in Settings > Backups. The first-launch backup runs in the background; Keel changes no settings file
until it is done. If nothing changed since the newest backup, Keel uses that one again instead of making a copy.
If a backup cannot be made, Keel says "Couldn't back up first: ..." and asks before it changes anything.
The newest ten automatic backups are kept; the first-launch one and the ones you made stay until you delete them.

Inside a backup the files are laid out by where they came from: `claude/.claude/settings.json`,
`claude/.claude-work/commands/...`, `home/.claude.json`, `codex/.codex/config.toml`. A backup holds settings only:
never a sign-in (Claude Code keeps yours in the Keychain), a conversation, your prompt history or a secret value. Where
a file had a key or a token, the copy says `<removed by Keel: secret>`. Shell startup files such as `~/.zshrc` are not
copied at all (they often hold keys); `manifest.json` lists their size and fingerprint so you can tell whether they
changed. Each file Keel edits also keeps its one-time `<file>.keel-backup` next to it, as before.

There is no Restore button: you choose what goes back. To restore a file:

1. Press **Show in Finder** in Settings > Backups and open the backup you want. `README.txt` lists every file and the
   place it goes.
2. Quit Claude Code and Codex.
3. Copy the file back, for example
   `cp ~/Library/Application\ Support/Keel/Backups/2026-12-07\ 14.40.12/claude/.claude/settings.json ~/.claude/settings.json`.
   If the copy shows `<removed by Keel: secret>` anywhere, put your own value back there.
4. Start Claude Code or Codex again.

## Accounts (work and personal)

An account is one Claude Code folder plus the Codex folder that goes with it, with a name and a colour. Claude Code
picks its folder from `CLAUDE_CONFIG_DIR` (none set means `~/.claude`, with the login in `~/.claude.json`), and Codex
from `CODEX_HOME` (none set means `~/.codex`). Switching accounts only changes which folder **new** terminals use.
Keel never moves, copies or reads a sign-in.

**Keep work in `~/.claude` and add a personal account.**

1. On the first launch `~/.claude` becomes your one account, named from your login (your organisation, for example
   "Acme", else "Personal"; rename it to "Work" in its row in **Settings > Accounts**). It is marked **Always kept**:
   Remove is not offered for it. While you have one account, Keel shows no account pill, dropdown or switch: there is
   nothing to switch between. Other Claude folders Keel finds are listed under **Other Claude folders** with their
   path, each with three choices: **Separate account** (asks for a name, then adds it), **Part of** an account (the
   same login: its sessions and numbers show on that account's card) or **Ignore**. Nothing in `~/.claude` or
   `~/.claude.json` is changed.
2. In **Settings > Accounts**, type `Personal` under the list and press **Add**. While you have one account the form
   also asks what to call your current one ("Your current account"), so the two have names you chose. The card says which two folders it makes:
   `~/.claude-personal` and `~/.codex-personal` (only the Claude one when Codex is not on this Mac), new, empty and
   readable only by you. An existing folder of that name is used as it is. The optional "Copy my commands and
   instructions from Work" copies `commands/`, `agents/`, Codex `prompts/`, `CLAUDE.md` and `AGENTS.md` once, into the
   new folders only (a **Settings** row, off at first, also copies `settings.json` without keys and without Keel's own
   hooks); it never copies sign-ins, history or MCP servers and never overwrites anything. **Add** makes the folders; your work folders are only read.
3. The card under the list shows what is left for Personal. **Sign in to Claude** opens a NEW Terminal or iTerm2
   window for Personal. Only when `CLAUDE_CONFIG_DIR` there really is `~/.claude-personal` does it start
   `claude auth login`; otherwise it says why it did not, and nothing is signed in. Your browser decides which Claude
   account signs in: if it is signed in to another one, sign out of claude.ai there first, or use a private window. For
   another terminal app, or when macOS did not let Keel open Terminal, **Copy sign-in command** gives a line that sets
   the folder itself. **Sign in to Codex** runs `codex login` only when `CODEX_HOME` in that window is
   `~/.codex-personal`; otherwise it prints why it did not run. The row then reads "Claude signed in" (Keel reads the
   email in `~/.claude-personal/.claude.json`; for the work account it reads `~/.claude.json`).
4. With two accounts, the pill appears in the header. Switch with it, the menu bar icon's right-click menu, or **Use** in Settings. New terminals use
   the account once **New terminals use the selected account** is on (one marked line in your shell file, after a
   card). Terminals that are already open, and the Claude and Codex sessions in them, keep their account. To open a
   terminal as an account without switching, use the terminal icon in the dropdown.
5. Check which account a terminal uses: `echo $CLAUDE_CONFIG_DIR` and `claude auth status`. Empty means `~/.claude`,
   the work account. Claude Code keeps a separate sign-in for each `CLAUDE_CONFIG_DIR` (in the macOS Keychain, under a
   name made from the folder exactly as written), so each account signs in once on its own.

**What follows the account.** Each session goes on the card of its account, from the `CLAUDE_CONFIG_DIR` /
`CODEX_HOME` the process was started with (none means the default folders). The menu bar ("AI limits") shows only the
account in use: its Claude badge, filled with the account's colour and marked with its letter ("W", "P"), and the badge
of the Codex it uses. Another account never takes a badge; when one of its sessions needs you, the menu bar shows its
amber mark and the tooltip names it ("Claude Code in api needs you (Work)"). The Codex badge and the numbers do not
change colour for this (numbers still turn amber at 70% and red at 90%). To keep the badge in one colour, switch off
**Settings > Appearance > Colour account badges in the menu bar**. With one account the badge is "C", in one colour. Limits are per account:
switch on **Show limits and status** in each account's row (it edits only that folder's `settings.json`). Each account
shows only what its own folders report (its own folder and the folders you counted as part of it), never another
account's numbers, even when the two seem signed in to the same Claude login. An account whose status line is not on
shows no numbers: its card says "Keel can't see Personal's usage yet. Turn on to show its limits." with **Turn on**
for that account, and its line under **Other accounts** says "usage not on". An account that is not signed in says
that first, at the top of its card: "Personal isn't signed in to Claude yet." (one account: "Claude isn't signed in
yet.") with **Sign in**, which opens a terminal as that account and starts the sign-in; it replaces the "can't see
usage" line, because no usage can come before a sign-in. The same for Codex when Codex is on your Mac: "Codex isn't
signed in for Personal yet." with **Sign in**. Folded under **Other accounts** the account's line ends with "not signed
in"; in the account list under the pill its row has an amber "Claude not signed in · Sign in" line you can click; and
the menu bar tooltip says "Claude isn't signed in for Personal" instead of "No limits yet". Keel says this only when it
knows: Claude Code itself said so, or Claude Code has never been run in that folder (no `.claude.json`, with Claude Code
2.1.88 or later). It says nothing while a key or token variable, or an apiKeyHelper, may stand in for a sign-in, or
when it cannot tell. Pausing near a limit pauses that
account's folders (its own and the ones counted as part of it), and Resume on any of them resumes all of them; another
account pauses from its own numbers.

**Who is really signed in.** Each account's row says what Claude Code itself reports (`claude auth status`, asked
when you open the row and, with Claude Code 2.1.317 or later, at most every 30 minutes; never while a Claude session
runs in that account, and only for a folder that already has a `.claude.json`): **Signed in**, **Not signed in · Sign in**, or
**Uses an API key (ANTHROPIC_API_KEY)**. Keel keeps that answer, and the email it names, in memory only (the email
tells when two accounts share one sign-in); never a token, and none of it is written to disk. If your Claude Code is older than 2.1.88, Settings says "Separate sign-ins per account
need a recent Claude Code. Update with `claude update`."

**Two accounts on one sign-in.** If two accounts in different folders report the same Claude email, the same Claude
account was signed in twice: usually one of them was signed in from a terminal of the other account, or a variable set
for every terminal decides the sign-in (see below). Settings says so and offers **Sign in again in Personal**: a new
window opens as Personal and runs `claude auth logout; claude auth login`, but only when `CLAUDE_CONFIG_DIR` in that
window really is Personal's folder (empty for the default account); otherwise it prints why it did nothing. Until then
their limits and credits are counted once.

**Settings that make every account use one sign-in.** `ANTHROPIC_API_KEY`, `ANTHROPIC_AUTH_TOKEN`,
`CLAUDE_CODE_OAUTH_TOKEN`, `CLAUDE_SECURESTORAGE_CONFIG_DIR`, `ANTHROPIC_PROFILE`, `CLAUDE_CODE_USE_BEDROCK` and
`CLAUDE_CODE_USE_VERTEX` win over the folder. Keel looks for them in the shell files your shell reads and in `launchctl`,
and for an `apiKeyHelper` in each account's `settings.json`, and shows one calm note, for example "ANTHROPIC_API_KEY is
set in ~/.zshrc. While it is set, every account uses that one sign-in, so switching accounts does not change who Claude
Code bills." It never reads or shows the value and never unsets anything. Managed settings (from your organisation:
`forceLoginOrgUUID`, `apiKeyHelper`) apply to every folder too. The Claude desktop app keeps its own sign-in and does not
follow Keel's accounts.

**Codex.** An account without a Codex folder of its own uses `~/.codex`, and so the same Codex sign-in as the account
that has `~/.codex`: its row says "Shares Default's Codex sign-in". If an account's Codex folder was deleted, Keel makes
it again (empty, readable only by you) before it sets `CODEX_HOME` to it, and says "Codex folder was missing; Keel made
it again, sign in to Codex." Sign-ins to MCP servers that Codex keeps (its OAuth credentials for connected tools) are
shared by all Codex folders on this Mac, so they do not change with the account.

**Apps opened from the Dock** (Settings > Advanced, off by default) also sets the two variables with `launchctl`, so VS
Code or Cursor opened next use the selected account. It applies only to apps opened after a switch: an app that is
already open keeps its account until you restart it. For the default account it removes them. Turning the setting off
removes both; quitting Keel leaves them until the next switch, the setting is turned off, or the Mac restarts. The
Claude desktop app keeps its own sign-in and ignores it.

**Remove** (in the account's row in Settings, or the trash icon that shows when you hover over it in the dropdown
under the header pill) takes an account off Keel's list only: no folder or sign-in is deleted, and if it was the current account
Keel switches to `~/.claude`'s. If Show limits and status was on, the card says Keel's status line and hooks stay in
its settings.json until you turn that off first.

**Two accounts on one login.** Keel never decides by itself that two accounts are one: until you say so, each keeps
its own card, numbers, chart and pauses, and each row's "Signed in as" line is what its own folder says. When two
accounts seem signed in to the same login (Settings warns "Acme and Personal are signed in to the same Claude account"),
press **Count Personal as part of Acme** if you meant it: after a confirm card, Personal leaves Keel's list and its
folder counts as part of Acme (one card, one set of limits). No folder, sign-in or setting is touched; you can make it a separate
account again under Other Claude folders. After updating, the setup's folders screen offers it once (Part of ticked
for the account, with "Signed in as the same login as Acme"; Continue shows the same card), and **Separate account**
leaves it as it is. **Show limits and status** on an account
covers the folders that are part of it too. Renaming keeps the account's id and folders, and rewrites `KEEL_ACCOUNT` for new
terminals.

**If you already set `CLAUDE_CONFIG_DIR` yourself** in your shell file: with the hook on, Keel's line comes last and
wins, and for the default account it *removes* the variable, so Claude Code reads `~/.claude.json` instead of the
`.claude.json` inside the folder you named. If your line names the default folder itself (`export
CLAUDE_CONFIG_DIR=~/.claude`), the card of **New terminals use the selected account** warns: "Your ~/.zshrc sets
CLAUDE_CONFIG_DIR to ~/.claude. Claude Code treats that as a separate sign-in from leaving it unset, so with this on, new
terminals for Default may ask you to sign in again." Choose **Turn on and keep it**: the default account then sets
`CLAUDE_CONFIG_DIR` to exactly your text (the same characters, a trailing slash included, because Claude Code names the
sign-in after it) in new terminals, "Open terminal" and `launchctl`. You can change this later under Settings > Advanced
("Default keeps your CLAUDE_CONFIG_DIR"). For any other folder, either remove your own line or add the folder you set as
its own account (it shows under "Other Claude folders"; Keel reads the folder your shell sets) and make that account current.

**Limits.** A folder deleted outside Keel stays in the list (Claude Code makes it again on first use; Codex does not
start with a `CODEX_HOME` folder that is missing, so make the folder again or change the account's Codex folder under
Advanced). Setting `CLAUDE_CONFIG_DIR` to the default folder by hand (`~/.claude`) is a different sign-in from leaving
it unset, so such a terminal may look signed out: see above. Keel never switches accounts by itself, also not when a
limit is reached.

## Answer permission prompts in Keel (optional)

Turn on **Settings > Agents > Answer permission prompts in Keel**. Keel asks first and lists the files it will edit
(one hook in each connected Claude Code folder's `settings.json` and in Codex's `hooks.json`, with a backup). It needs
**Show limits and status** for Claude Code; for Codex, run `/hooks` in Codex once and trust Keel (Settings stops
reminding you once a request from Codex reaches Keel).

- When an agent asks permission, the **Now** tab shows **Waiting for you** with the command or file, and a notification
  says "Claude Code in api wants to run". Choose **Allow** or **Deny**, or **Answer in terminal** (Keel brings the
  terminal forward and the agent asks there as usual).
- A long command (over 120 characters, or several lines) can only be allowed in the panel, which shows all of it.
- Allow is offered only for what Keel can show in full: a shell command or a web search. A file edit ("Keel shows the
  file, not the change"), a web fetch ("the site, not the whole address") and a tool of an MCP server or another tool
  ("the tool, not what it is given") get **Deny** and **Answer in terminal** only; the terminal shows all of the
  request.
- A command over 300 characters or 8 lines is shown cut (it ends in
  an ellipsis) with "This command is longer than Keel shows. Answer it in the terminal to read all of it." Characters
  that do not show on screen (control characters such as an ANSI escape, zero-width or text-direction characters such as
  U+202E, unusual spaces) are shown as markers such as `<U+202E>`, with "This command has hidden characters, shown as
  <U+…>. Answer it in the terminal." In both cases there is no Allow, in the panel or the notification: only **Deny** and
  **Answer in terminal**.
- Keel never allows anything by itself. If you do not answer within 2 minutes, or Keel is not running, the agent asks in
  its terminal as usual. Start an agent with `KEEL_ASK_OFF=1` to skip Keel for one run.
- Questions an agent asks you (not permissions) are always answered in the terminal.
- Turning the switch off removes Keel's hook again and deletes any waiting request.

## Stuck subagents

A subagent is a helper agent that Claude Code starts for part of a job. When one has made no progress for a while, Keel says so in two places: a line on the session's row on the Now tab ("1 subagent may be stuck · 14 min"), and a notification, "A subagent may be stuck", that opens the session's terminal when you click it. Keel says "may be", never "is": a long command or a slow tool looks the same as a hang.

- **When it counts as stuck.** A subagent with no tool running and no progress for 10 minutes (the default), a Bash command that runs for over 12 minutes, or any other tool that runs for over 35 minutes. Time the Mac was asleep, or Keel held the session (a memory pause holds every session; a limit or budget pause only the sessions it pauses), does not count. A subagent that stays stuck is announced once, not again after every wake or pause; it is announced again only after it made progress and then stalled again.
- **Settings.** **Settings > Agents > A subagent may be stuck** turns the notification on or off (the Now-tab line stays either way). **Counts as stuck after**, right under it while it is on, picks 5, 10, 20 or 30 minutes for the no-progress case.
- **Needs Connect.** It works on a Claude Code account with **Show limits and status** on (that is what adds the hooks). For Codex it needs **Pause agents at** (Settings > Usage limits) or **Answer permission prompts in Keel** on, and a one-time `/hooks` and Trust in Codex.
- **No alert while you are needed.** If the session is waiting for you, or agents are paused for a limit or for memory, Keel stays quiet, because the agents were told to wait.

## Credits

When a 5-hour or weekly limit is used up, Claude Code and Codex can carry on with usage credits, which you pay for. Keel
tells you when that happens, so it never runs up a bill quietly.

- **Where it shows.** The account's card on the Now tab gets a line under its meters: "On usage credits · ≈ $4.20 since
  the 5-hour limit · resets 3:45 pm" for Claude, "On credits · 412 left · 38 used this hour" for Codex (amber, with a
  small card symbol). When work stopped instead, the line is red: "Stopped at the weekly limit · resets Sat" or
  "Credits used up". Near a limit (90%, or your pause level if lower) it says "Near the 5-hour limit · 92% used". The menu
  bar icon turns to its warning colour while an account is on credits, and its tooltip says "Claude · Work: on usage
  credits (≈ $4.20)".
- **Notification.** "Claude · Work is now using usage credits" over "5-hour limit reached at 2:10 pm. Agents keep going on
  credits until 3:45 pm. ≈ $0.80 so far." It comes once per account and limit window; a stop gets one too ("Codex stopped at
  the weekly limit"), and so does a Codex workspace limit or used-up credits that stops work before the windows are full.
  Nothing comes while Keel itself has paused that account: its pause has its own notification. **Settings > Alerts and
  prompts > Tell me when an account starts using credits** (on) turns these off; the card line and the menu bar stay.
- **Codex shows the balance.** Codex writes whether the account has credits and how many are left into its own session log,
  so Keel shows the number of credits left and how many were used in the last hour (credits, not dollars). Codex only
  writes it with a reply, so a balance older than 10 minutes says when it was true ("412 left as of 2:10 pm"). With
  unlimited credits the line counts the tokens used since the limit ("On credits · unlimited · 1.2M tokens since the
  limit").
- **Several sessions at once.** Each session reports the usage it saw on its own last reply, so one that has been quiet can
  show a lower number than another. Keel uses the highest number of the same window, and a small dip is not taken for a
  reset.
- **Claude shows an estimate.** Claude Code does not tell any app whether usage credits are on, or the balance, the spend
  or the monthly cap. Keel infers it: the limit is at 100% and your conversations' cost still grows, so the work is paid
  with credits. The dollars ("≈ $4.20") are the sum of Claude Code's own cost estimate (`cost.total_cost_usd`, at list
  price) for the conversations Keel saw on this Mac since the limit was reached. It is not your bill: work on another Mac
  or on claude.ai is not in it, and your plan's real rate can differ. Behind a Claude apps gateway, Claude Code sends the
  spend limit itself, and Keel shows those exact numbers ("$42.10 of $50") instead.
- **Pause instead.** **Settings > Usage limits > At 100%, pause instead of using paid credits** (off by default) pauses an
  account's agents when a limit is used up, the same way **Pause agents at** does: the agent finishes its step, then stops
  and says "the 5-hour limit is used up, so agents would start using credits". **Resume** on the Now tab lets it carry on
  with credits until the limit resets. The card says "Paused: the 5-hour limit is used up". For Claude Code it only
  matters if you turned usage credits on (without them Claude stops at the limit anyway). A Codex account that Codex says
  has no credits is not paused for this, since it stops at the limit by itself. Like the other pauses, it adds a small
  check to Claude Code and Codex and asks first.

## Sessions using tokens fast

Keel already flags sessions that hold a lot of memory. It also finds the session that is eating your 5-hour limit.

- **The row says so.** "Using your 5-hour limit fast · 18% in 15 min" (amber) when one session is behind 40% or more of
  the account's use in the last 15 minutes and, at that pace, the limit would run out before it resets. "At this pace the
  5-hour limit runs out around 3:40 pm" (red) when that is within the hour.
- **Notification.** Only the red case notifies, once per session and 5-hour window: "api is using your 5-hour limit fast"
  over "18% in the last 15 min, 70% of your use. At this pace it runs out around 3:40 pm; resets 5:10 pm." Restarting Keel
  does not send it again for the same window. A click jumps to the session's terminal. **Settings > Usage limits > A session uses tokens fast** (on) turns it off.
- **How Keel measures it.** The 5-hour percent Keel already reads is split across the account's running sessions by how much
  each one added (Claude: its cost; Codex: its tokens, output counted five times input, cached input a twentieth). Use
  outside these sessions (claude.ai, another Mac) lowers every share, so Keel errs on the side of saying nothing. A flag
  clears after 10 minutes at a calm pace.
- **Without plan limits** (an API key, Bedrock) there is no 5-hour limit to measure against: a Claude Code session above $15
  an hour, or a Codex session above 1M tokens an hour, says "Spending fast · about $18 an hour" / "Using tokens fast · about
  1.4M an hour". Change both under **Settings > Usage limits > A session uses tokens fast > Fast use without plan limits** (shown when an account uses an API key or a cloud provider). Keel only treats an
  account this way when it is sure: a Claude profile that is not signed in to a Claude plan, or an account that has never
  shown a 5-hour or weekly limit.

## Usage stats (optional)

Keel can share anonymous usage stats to help decide what to build next. It is **off by default** and a build of
Keel made without a PostHog key does not have it at all.

- **Turn it on or off**: the switch on the last setup screen, the **Help improve Keel?** card on the Now
  tab (**Share stats** or **No thanks**, asked once), or **Settings > Advanced > Usage stats > Share anonymous usage stats**.
- **What is sent**: open **Settings > Advanced > Usage stats > What's sent** for the exact list of events. They say which
  features were used (for example "a worktree clean-up ran: 2 to 5 worktrees"), never names, paths, prompts,
  code or error messages. Counts are ranges. Each event also carries Keel's version, the macOS version (like
  15.1), the chip, a random id for this run and a random id made when you turned stats on.
- **Before you decide**, events are kept in memory only and thrown away if you say no or quit. If you turn
  stats on, events from the current run so far are included.
- **Turning it off** deletes the random id and drops anything waiting. Turning it on later makes a new id.
- **Need a network?** Only while stats are on, Keel sends a small batch every 30 minutes (or when 30 events
  wait, and once when it quits). Nothing is sent otherwise.

## Permissions

| Permission | When | Why |
| --- | --- | --- |
| Notifications | In the setup when you tick *Know when an agent needs me*, or else the first time Keel has something to tell you | "Needs you" and questions, permission prompts (with Allow and Deny), stuck-subagent alerts, memory pressure, leak, idle-process and Agent Awake alerts, the "Your Mac slept" notice, "Sleep is still turned off" (lid-closed mode, after a run that did not end normally), and "finished" if you turn it on. |
| Automation (control Terminal, iTerm2) | The first time you press **Jump** on a session in Terminal or iTerm2, and when you press **Open terminal** or **Open terminal as** (Terminal or iTerm2, as chosen in Settings > Advanced > Terminals and apps > Open terminal in) | Jump selects the exact tab that runs the agent; Open terminal opens a Terminal window with the right `CLAUDE_CONFIG_DIR`. If you decline, Jump still brings the app to the front. Once you have allowed it (and only then), Keel also reads the tab titles to name your sessions; it never asks for the permission by itself. |
| Administrator password (the standard macOS prompt) | Only with lid-closed mode on (Settings, off by default, after its warning card): when an agent is working and a run starts, and when you press "Restore normal sleep" on the leftover card. | Switch off the lid-close sleep with `pmset -a disablesleep` for the run, switch it back on, and add or remove the boot-time restore file (`/Library/LaunchDaemons/app.keel.lid-restore.plist`). Keel never sees or stores the password. |
| Files and Folders | Only if you add a protected folder (Documents, Desktop, Downloads, a drive under /Volumes) as a scan folder, or a folder that holds one | macOS asks before an app reads those folders. It asks only once: after **Don't Allow**, use **Ask again** on the Cleanup tab's card (or switch Keel on in System Settings > Privacy & Security > Files and Folders). |

The Skills tab (called Library in the code) needs no new permission: it reads files under your home folder that your own account already owns, and Export… and Compare… use the normal Save and Open panels.

**Open in Terminal** (Cleanup) and **Quit <App>** (Memory) need no permission. **Jump** needs the Automation permission only to pick the right tab in Terminal or iTerm2; for other hosts (Cursor, VS Code ...) it just brings the app to the front. Keel is signed ad hoc when you build it yourself, so macOS may ask again after each rebuild.

## Check memory use

```sh
ps -o rss= -p $(pgrep -x Keel)      # resident memory in KB
```

Or open Activity Monitor and look at the Memory column for Keel. Open the panel and close it again; the number should drop back, because the SwiftUI views are released when the panel closes.

## Uninstall

0. If you turned on a pause (Settings > Usage limits: **Pause agents at**, **At 100%, pause instead of using paid credits**; Settings > Memory: **Pause agents when memory is**) or **Answer permission prompts in Keel** (Settings > Agents), switch them off first: that takes Keel's hooks out of Claude Code's `settings.json` and Codex's `hooks.json` and deletes the guard files. Without that, Codex would keep calling a script that no longer exists.
1. Open Settings, open each account's row and switch off **Show limits and status**, and switch off **New terminals use the selected account** (this removes the Keel block, or the old Tend block, from your shell file; the `.keel-backup` or `.tend-backup` file next to it is yours to delete). Switch off **Apps opened from the Dock use the selected account too** under Advanced (or restart the Mac) so `launchctl` forgets the two variables.
2. Quit Keel (Settings > **Quit Keel**).
3. Delete `Keel.app` (from `/Applications` or the `build` folder). If you updated from Tend (before v0.9.0), also delete a leftover `Tend.app`.
4. Delete `~/Library/Application Support/Keel`, and, if you updated from Tend, the link or folder `~/Library/Application Support/Tend` (the link stays until you delete it; an old `tend-*.sh` forwarder is deleted a week after it was last used).
5. If you enabled **Open at login**, switch it off first in Settings (that also removes `~/Library/LaunchAgents/app.keel.mac.login.plist` if Keel had to write it), or remove Keel in System Settings > General > Login Items.
6. If you ever used lid-closed mode and a run did not end normally, check for the boot-time restore file: `ls /Library/LaunchDaemons/app.keel.lid-restore.plist` (and `app.tend.lid-restore.plist`, if you used lid-closed mode in Tend). If one exists, run `sudo pmset -a disablesleep 0` and `sudo rm /Library/LaunchDaemons/app.keel.lid-restore.plist /Library/LaunchDaemons/app.tend.lid-restore.plist`. A normal end of a run removes it by itself.

## Troubleshooting

- **`No such module 'XCTest'`** when running `swift test`: install full Xcode (the Command Line Tools do not include XCTest), then `sudo xcode-select -s /Applications/Xcode.app`.
- **"Keel cannot be opened" / "cannot be verified"**: see [Installing](#installing), step 3. An app you built on your own Mac is not quarantined and opens without this.
- **No notifications** (or some go missing): open **Settings**. When something is wrong, the top says what macOS says:
  - "Notifications are off for Keel": press **Open System Settings** and switch **Allow notifications** on for Keel.
  - "Notifications are on without banners": Keel's alert style is None, so they only land in Notification Center. Choose **Banners** (they go away by themselves) or **Alerts** (they stay until you close them) for Keel.
  - "Notifications: not asked yet": press **Allow** and answer the macOS question.
  - "Notifications are unavailable": you are running the bare executable (`swift run`); notifications only work from `Keel.app` (`./scripts/run-dev.sh` builds and opens it).

  Then press **Send test** (Settings > Agents > An agent needs you). "Sent" means macOS took it; if no banner showed, something on the Mac held it back:
  - **Focus or Do Not Disturb.** A Focus holds back every app it does not allow. The **Right away** notifications ("needs you", questions, permission prompts, "paused by Keel", "Memory is very tight", "Sleep is still turned off") are marked time-sensitive, but macOS only lets an app's time-sensitive notifications through a Focus when the app is signed with Apple's time-sensitive entitlement, which Keel's builds do not have yet. Add Keel to the Focus's allowed apps (System Settings > Focus > your Focus > Allowed Apps) to get its alerts during that Focus.
  - **Screen sharing or mirroring.** macOS can be set to hide notifications while the display is mirrored or shared (System Settings > Notifications, at the top).
  - **Two copies of Keel.** `build/Keel.app` and `/Applications/Keel.app` share one bundle id and one notification setting; quit the one you are not using.
  - "Not sent. macOS said: ..." is macOS's own error (the log below has its code). With a build of your own, rebuild with `./scripts/run-dev.sh` and try again.

  To see why a notification did not go out, run `log stream --predicate 'subsystem == "app.keel.mac" && category == "notifications"'` in Terminal while it happens: it names the kind (such as `needs`) and the reason, never the text.
- **Limits show nothing**: check that the account's row in Settings says "Limits on" (**Show limits and status**), then send one message in Claude Code. Limits come from Claude Code's status line, which only runs while a session is active. When Keel can tell why they do not arrive (Keel's status line was taken out of `settings.json`, its script is missing, a project's `.claude/settings.json` or `.claude/settings.local.json` sets its own status line, or Claude Code runs the status line but sends no limits, as with an API key), the account's card on the Now tab says so, with **How to fix** and, where Keel can repair it, **Turn on again**; the row in Settings then says "Limits not arriving". Keel never edits a project's files.
- **Codex limits missing**: they are read best-effort from the most recent logs in `$CODEX_HOME/sessions` (`~/.codex/sessions` by default; the folder of a running Codex, or of the active account). Run Codex once, and make sure it is recent.
- **"Keel could not read config.json"**: Keel started with defaults and kept your file as `config.json.bad` in `~/Library/Application Support/Keel`. Fix or compare it, then copy the values back through Settings.
- **A session shows only its folder name, not its tab title**: titles are read from Terminal and iTerm2 only, while the panel is open, and only after a **Jump** (or Open terminal) has been allowed to control that app since Keel started. Press Jump once on a session in that app; if you declined the Automation prompt, allow Keel under System Settings > Privacy & Security > Automation. A title that only says the shell, the program or the folder is not shown.
- **Keel does not start after a restart, even with Open at login on**: open Settings and look under Open at login. "Keel is running from a temporary copy macOS made" (or "from the disk image") means macOS runs a protected copy of the app because it was downloaded: drag `Keel.app` to Applications in Finder, open it from there, then turn Open at login on. "Allow Keel in System Settings > Login Items" means macOS waits for you: press **Open Login Items** and switch Keel on. "Opens through a launch agent" means Keel uses a small file in `~/Library/LaunchAgents` instead of a macOS login item: always for a build without a Developer ID signature (current releases), and otherwise when macOS refused the login item. If Keel still does not open at login, check **Allow in the Background** in System Settings > General > Login Items.
- **"Open at login" shows an error**: it needs the app to run from a `.app` bundle (use `./scripts/run-dev.sh` when building from source). If it says it needs approval, open System Settings > General > Login Items and allow Keel.
- **No Docker section**: Docker must already be running on this Mac (Keel never starts it) with its `docker` program in one of the usual places (see above), and the Memory tab must be open. Keel skips Docker when `DOCKER_HOST` or the active docker context is a remote engine.
- **Cleanup finds nothing in Desktop/Documents**: macOS keeps Keel out of that folder, usually because **Don't Allow** was pressed on its question; macOS never asks again by itself. The Cleanup tab shows "macOS isn't letting Keel read Desktop": press **Ask again** and choose **Allow** when macOS asks. If no question appears, press **Open System Settings** and switch Keel on under Files and Folders (for Desktop, Documents or Downloads; drives are under Removable Volumes or Network Volumes), then come back to Keel. **Ask again** needs `Keel.app`; under `swift run` only Open System Settings is offered. A build you made yourself is signed ad hoc, so after a rebuild macOS may see it as a new app and ask again. To do the reset by hand: `tccutil reset SystemPolicyDesktopFolder app.keel.mac` (or `SystemPolicyDocumentsFolder`, `SystemPolicyDownloadsFolder`).
- **git asks to install developer tools**: run `xcode-select --install` once.
- **The Mac will not sleep after lid-closed mode** (or Keel says "Sleep is still turned off"): press **Restore normal sleep** on the card, or run `sudo pmset -a disablesleep 0` and `sudo rm -f /Library/LaunchDaemons/app.keel.lid-restore.plist`. `pmset -g | grep SleepDisabled` should read 0.
