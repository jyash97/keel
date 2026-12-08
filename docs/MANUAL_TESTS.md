# Manual tests

Things the unit tests cannot reach: they need a real Mac, a real agent, a real terminal or a real
click. Run them before a release, or after you change the feature named in the heading. Each feature
README links to its own section here.

**Setup.** `./scripts/run-dev.sh` builds `build/Keel.app` and opens it. Use the `.app`, not `swift run`:
the bare executable has no notifications and Open at login may fail. Tick a box when the result is
what is written. If it is not, that is a bug, not a note to add here.

Related: [flows](flows/README.md) (how each feature works) and [ARCHITECTURE.md](ARCHITECTURE.md).

## Panel and menu bar

README: [Panel](../Sources/Keel/Panel/README.md), [App](../Sources/Keel/App/README.md),
[Store](../Sources/Keel/Store/README.md).

- [ ] Open the panel on each tab, press Esc or click outside, reopen. The tab stays; groups you opened stay open.
- [ ] Click the menu bar icon twice quickly. It must not flicker open and shut.
- [ ] Press Esc, then click in another app. Focus goes back to the app you were in.
- [ ] Switch Spaces with the panel open. The panel closes cleanly.
- [ ] Right-click the icon with several accounts. The menu lists them and switching works.
- [ ] On a Mac with a notch, the two-badge icon is not cut off.
- [ ] Panel open: Keel ticks about every 2 s. Close it: it drops to about every 15 s (watch Keel in Activity Monitor).
- [ ] Click a "needs you" banner. The terminal that hosts the session comes forward.
- [ ] Click a notification action (Review). The Memory tab opens scrolled to its section, once.
- [ ] Settings toggles take effect without a restart.
- [ ] Open Settings (or the Memory tab), close the panel, wait more than 5 minutes, reopen: it opens on Now with Settings closed. Close and reopen within a minute: it stays where it was. Click a "Review leftovers" notification after a long wait: the Memory tab opens at its section, not Now.
- [ ] Tab descriptions: the one line under Now, Memory and Cleanup shows for the first 5 visits to each, then is gone (hover the tab to read it). `defaults delete` the app's `app.keel.tabSubtitleVisits.*` keys to see it again.
- [ ] On Cleanup with the sticky bar showing, trigger a toast (for example cancel a scan): it sits above the bar, not behind it.

## Keyboard and VoiceOver

README: [DesignSystem](../Sources/Keel/DesignSystem/README.md), [App](../Sources/Keel/App/README.md).

- [ ] Panel open on Settings: Esc goes back to the tabs, a second Esc closes the panel. With a confirm card open, Esc cancels the card first.
- [ ] Command-, opens Settings and a second press goes back to the tabs. Command-1 to 4 pick Now, Memory, Cleanup, Skills; hovering a tab shows its shortcut.
- [ ] A confirm card that is not destructive: Return confirms, Esc cancels. A destructive one (Delete, Force quit): Return does nothing, Command-Delete confirms (its tooltip shows "⌘⌫"), Esc cancels. With Full Keyboard Access on, a card that opens has the keyboard focus on its safest button (Cancel on a destructive card) and Tab moves between the card's buttons before anything behind it.
- [ ] Add account, Compare and "Use everywhere" cards: Return presses the card's main button (not while it is busy or cannot confirm); Esc closes the card. With a card over the setup, Return never presses the setup's own button.
- [ ] Esc order: a confirm card first; in a name field Esc undoes the typing and a second Esc closes the card or goes on; on setup screen 1 Esc skips, on the folders and consent screens it goes back (in a "New in Keel" run where the folders step comes first, it is Later), on the backup step it is that step's Skip (on to the next screen, no backup), and on the last screen it finishes the setup like Open Keel.
- [ ] Tab through the panel: every control shows a focus ring and Space or Return presses it.
- [ ] VoiceOver on: the menu bar item reads "Keel" and its limits and memory state. A switch reads its row title and "On" or "Off". A segmented control reads its name; the chosen segment is "selected". Disclosures read "Expanded" or "Collapsed". Checkboxes read "Selected", "Not selected" or "Some selected". Section titles are headings.
- [ ] VoiceOver on: opening a confirm card moves the cursor to its title and the content behind it is not reachable. Every toast is read aloud; an error toast ("Could not ...") has a red mark, stays about 12 seconds and a click dismisses it. The steppers (Counts as fast growth at, Counts as old after) read "Decrease <name>" and "Increase <name>" on their buttons, and the name with its value in the middle.
- [ ] Limit-pause notification: its Resume button lifts the pause without opening the panel (the Now tab block is gone at the next open).
- [ ] The setup (first launch, Settings > Advanced > Run setup again, or the menu bar icon's right-click menu > Run setup again…): four screens that never advance by themselves ("1 of 4" ... "4 of 4"; five, "1 of 5" ... "5 of 5", when there is a Claude folder or an account besides `~/.claude`); "Skip for now" in the header writes nothing (check `settings.json` and `hooks.json` are untouched) and the tabs show; VoiceOver says each screen's title and each goal row reads its title, its line and "Selected" or "Not selected"; Return is the primary button on the first, backup and last screens, not on the consent screen, and Esc is Skip on 1 and Back on the consent screen; the water strip (about 92 pt) is on screens 1 and 3, the boat settles once on screen 1 and is still on screen 3, and with Reduce motion both are still pictures.
- [ ] Setup, screen 1: with Claude Code in two folders and Codex installed the line reads "Found Claude Code (<names>) and Codex" (plus "· N agents running" when some run); with neither installed it reads "Keel didn't find Claude Code or Codex yet. They'll show up when you start one." and only Keep my Mac fast, Free up disk space and Keep the Mac awake are offered. On a Mac with 16 GB or less Keep my Mac fast is ticked at first (on 18 GB or more it is not); Free up disk space and Keep the Mac awake never are. The button counts the ticks ("Set up 3 things", "Set up 1 thing") and says "Continue" with none (it goes to the backup step). At 380 × 600 with all five goals offered, the last goal can be scrolled into view; while more is below, a short fade at the bottom edge of the list says so, and it is gone once the end is in view (the last row is never covered).
- [ ] Setup, folders step: with only `~/.claude` there is no folders step ("1 of 4" ... "4 of 4") and screen 1 shows "Keel found your Claude Code folder: ~/.claude", the name chips and field, and "This is Claude Code's own folder, so it always stays in Keel. You can rename it any time."; the name typed there is the Default account's name after Open Keel. Make `~/.claude-work` (signed in to another login), `~/.claude-same` (signed in to the same login as `~/.claude`) and `~/.claude-backup` (a copy): the setup reads "1 of 5" ... "5 of 5", step 2 is "Keel found more Claude folders" with `~/.claude` and its name first, then one row per folder with its path, login ("Checking..." first, then "Signed in as ...") and sessions. Ticks: work = Separate account, same = Part of <the ~/.claude account's name>, backup = Ignore with "Looks like a copy or a backup..."; a folder your `~/.zshrc` sets `CLAUDE_CONFIG_DIR` to is Separate account with "Your terminals use this folder today (CLAUDE_CONFIG_DIR in ~/.zshrc)." A pick you make is kept when a late check answers. Skip for now on this step writes nothing (`config.json` has no `linkedFolders`, no new account). Finish: Settings > Accounts lists Work as an account, Other Claude folders shows same as "Part of <name>" and backup as "Ignore"; no folder was changed (compare `ls -la` before and after). With a session running in `~/.claude-same`, the Now tab lists it on Default's card (no card of its own) and the menu bar shows one badge for that account (the word "Default" shows nowhere). Esc is Back and Return is Continue on this step.
- [ ] Settings > Accounts: ~/.claude's row (named from its login: the organisation, else "Personal") has no Remove; it shows the "Always kept" tag and "Claude Code's own folder (~/.claude). Keel always keeps this folder: you can rename it, not remove it. Keel never moves or deletes anything in it." Other Claude folders rows offer Separate account (opens the naming card), Part of <account> and Ignore (apply at once with a toast); a folder nobody chose has no segment selected and says "Not chosen yet".
- [ ] Setup, backup step ("2 of 4", or "3 of 5" after the folders step; shown also with nothing ticked and on Run setup again): the title "Back up your settings first" with "Recommended" beside it (or under it when they do not fit), the picture above it (line art: `~/.claude` and Backups folders in a frame named "On this Mac", joined by a dotted path; the path draws in once, then nothing moves until Back up now; while it runs, file outlines cross with their names and Backups fills; on done the ring around the lock closes green with a check; on a failure it stops amber; VoiceOver skips it; with Reduce motion each state is a still picture). "What's in the backup" has one line per Claude folder the setup will use ("Claude Code · <name> (<path>): settings.json, CLAUDE.md, keybindings.json, commands, agents, skills, output styles"; a folder set to Ignore on the folders step is not listed), "~/.claude.json, without your prompt history" and, only with Codex on the Mac, "Codex (~/.codex): config.toml, hooks.json, AGENTS.md, prompts". "Never in it" has the four lines; the "Saved in ~/Library/Application Support/Keel/Backups ..." line is under it. Back up now: the button reads "Backing up…" and is dimmed (Keel stays responsive), then "Backed up: <N> files · <time>" with Show in Finder (selects that backup folder; the setup stays) and the button reads Continue; VoiceOver reads the result. Right after a first launch the line shows the first-launch backup's time and no new folder appears in Backups; change `~/.claude/settings.json` and Back up now makes a new one. Move the Backups folder away and put a link to another folder in its place: "Couldn't back up: the Backups folder in Keel's folder is not a plain folder." in red, Back up now tries again, Skip still goes on. Skip (and Esc) goes on without a backup and writes nothing. The backup holds no `.credentials.json`, `auth.json`, `projects/`, `history.jsonl` and no secret value (grep it for a key you put in `env`). Back on the consent screen goes back to the folders step or screen 1, never to this step.
- [ ] Setup, screen 2 (limits + needs you ticked, Claude not yet connected): one bullet each for the status line and hooks (naming the folders, "a backup is kept"), "Pauses agents at 90% of a limit" and "Asks macOS to allow notifications"; Details lists each `settings.json` (and `hooks.json` for Codex) with the backup line. Back changes nothing. Turn on writes the files (check `.keel-backup` next to each), and macOS asks about notifications at that moment (not at launch). With only Free up disk space or Keep the Mac awake ticked, screen 2 is skipped and "Set up N things" goes straight to screen 3.
- [ ] Setup, screen 3: each goal shows its real result; with Claude's `settings.json` made read-only the limits row names the cause and **Try again** works after it is writable again; say No to the macOS notification question and the row points to System Settings > Notifications (no Try again). With Codex found and a pause goal chosen the "/hooks ... Trust for Keel" line shows. Open at login is on (off when replaying and it was off) and its caption "Keel starts when you log in, so limits are always in view." shows in full inside its box, also with the Codex line shown and with a failed row and Try again (the screen scrolls; nothing is cut); a Keel outside Applications shows its note; from the disk image the switch is off, dimmed and cannot be turned on, the note says to drag Keel to Applications, and Open Keel shows no login item toast; Open Keel applies the switches, opens the tabs and does not show the setup again after a relaunch.
- [ ] Notifications are not asked at launch: a fresh install shows no macOS notification question until the setup's "Know when an agent needs me" or the first time Keel sends a banner; a Mac that already said yes (or no) before this version is never asked again and its notifications still work (click a banner: it opens the panel).
- [ ] Settings > Advanced > Run setup again (after finishing the setup once), and the same from the menu bar icon's right-click menu ("Run setup again…", under Settings…): the screens show (the backup step too, the folders step when there is a second folder or account) with nothing ticked; nothing in `settings.json`, the login item, Agent Awake or the account list changes until goals are ticked and the button is pressed, a folder's choice is picked, or an account's card is confirmed. The Settings row is "Setup" with the button "Run setup again".
- [ ] Setup, terminals step: with one account it never shows. With `~/.claude` and `~/.claude-work` both accounts, zsh, and no Keel block in `~/.zshrc`, Run setup again: after the folders step, "Should new terminals use the account you pick?" ("3 of 6"), the file line "Keel adds these lines to ~/.zshrc:", the three lines in mono (the two marker comments and the `if [ -f ... ]` line), and "Keel backs the file up first and takes these lines out again when you turn this off." With only `~/.claude` and a found `~/.claude-work` ticked Separate account, the step is in the count on screen 1; switch the folder to Ignore on the folders step and Continue: the step is gone. Before Turn on, `~/.zshrc` is unchanged (`shasum` before and after). Turn on: "Turning on…", a new snapshot in Keel's Backups, `~/.zshrc.keel-backup`, the block at the end of `~/.zshrc`, the toast "New terminals now use <name>…", and the setup moves on; a new Terminal window starts as the account selected in Keel. `chmod 444 ~/.zshrc` first: the reason shows in red under the buttons, the step stays, Not now goes on. Put `export CLAUDE_CONFIG_DIR=~/.claude` in `~/.zshrc` first: Turn on shows Settings' card with "Turn on and keep it"; Cancel leaves the file as it was and the button is ready again. Esc is Not now. With bash: the file line names `~/.bash_profile` (and `~/.bashrc` when it exists); with fish: "Keel adds a file of its own: ~/.config/fish/conf.d/keel-accounts.fish". With the block already in `~/.zshrc` the step never shows. Update with two accounts from the build before (`setupStepsSeen` = goals, changes, done, folders, backup): clicking the icon shows only this step, "New in Keel · 1 of 1"; after Turn on or Not now, "All set." and it never comes back.
- [ ] Setup, status line step: in the first setup it never shows. Turn off Show limits and status for Personal (Settings > Accounts), then Run setup again: after the backup step, "Turn on Keel's status line" with a row "Personal · off", the drawn status line and "Turn on for Personal". Point Work's `statusLine` in `settings.json` at another command (keep Keel's hooks): its row reads "replaced by another status line" and the button "Turn on for 2 accounts". Turn on: the "Show limits and status for Work and Personal?" card listing both `settings.json`; Cancel changes nothing; Turn on: `.keel-backup` next to each, Keel's `statusLine` back (the other command kept in `orig-statusline/`), and the setup moves on. Make one `settings.json` read-only first: "Personal: Keel could not save the change: ..." in red under the buttons and the step stays. A project `.claude/settings.json` with its own status line does not bring the step (the Now tab warns). An ignored folder with the status line off does not either. Update with Personal's status line off (`setupStepsSeen` = goals, changes, done, folders, backup): clicking the icon shows "New in Keel · 1 of 1" on this step. Delete `~/Library/Application Support/Keel/bin/keel-statusline.sh` while a session runs: after a reply and two minutes, Run setup again lists that account as "Keel's script is missing"; relaunching Keel writes the script back by itself.
- [ ] Setup, the drawn status line: on the consent screen with "Don't run out of usage" ticked and a folder not connected, a small dark box under the bullets shows "> Fix the login redirect" and `Opus 4.5 · Worktree: fix-login · 5-hour: 38% · Week: 12% · Context used: 41%` (with ~/.claude's name first when there are two or more accounts; type another name on the folders step and it follows), and the caption under it, before Turn on. It fits at 380 pt without a horizontal scroll, in light and dark (dark box in both). VoiceOver reads "Example status line: ..." and then the caption. Not shown when nothing is connected by the setup.
- [ ] Setup, sign-in on the folders step: a folder whose `.claude.json` has no account and that `claude auth status` (where Keel may ask) says is signed out reads "Not signed in to Claude yet · No sessions running" with "You can sign in after setup: Settings › Accounts, or the account's checklist." under it; with Codex on the Mac and the account's Codex folder signed out (`codex logout`), "Codex: not signed in yet" is added. An account folder with no `.claude.json` at all (Claude Code 2.1.88 or later, no API key or apiKeyHelper) reads "Not signed in to Claude yet" with that line too, as the Now tab and the account dropdown say, while the choice it starts on is unchanged. Any other folder Keel could not check reads "Couldn't check" and has no such line. Keel never opens `auth.json` (`sudo fs_usage -w -f filesys Keel | grep auth.json` shows nothing during the setup).
- [ ] Remembered steps: `config.json` gets `setupStepsSeen` with the ids of the steps passed ("goals", "folders", "backup", "changes", "done"); an id you add by hand ("codex-hooks") is still there after Keel saves. Quit in the middle of the first setup: it starts again at screen 1 next launch.
- [ ] Update from 1.0.0 (put back a 1.0.0 `config.json`: `onboardingDone` true, no `setupStepsSeen`): launch; the panel does NOT open by itself and nothing pops up while you work. Click the Keel icon: in place of the Now tab, "New in Keel · 1 of 2" on the folders step (with a second Claude folder or account; "1 of 1" on the backup step with only `~/.claude`), Later at the top right, no Back. **Later**: the tabs show; open the panel again in the same launch: the tabs (no setup); quit and relaunch, click the icon: the steps are back. Continue on the folders step, then Skip on the backup step: the tabs show with the toast "All set." (or "All set. Keel's account list is updated." after an account change); `setupStepsSeen` has "folders" and "backup"; relaunch: nothing shows again. Opening Settings with Command-, or from the right-click menu while steps are waiting shows Settings, not the steps. With a `config.json` whose `foldersReviewed` is true and no `setupStepsSeen`, only the backup step shows.
- [ ] Folders step with accounts (Keel 1.0.0 made Default and Personal on one login): Personal's row reads Separate account / Part of <~/.claude's name> / Ignore with **Part of** ticked and "Signed in as the same login as <name>" under it; the title is "Your Claude folders" when no folder is new. Continue shows "Count Personal as part of <name>?" (the Settings card's words); Cancel stays on the step with nothing changed; confirm: Personal leaves the list, its folder counts as part of <name> (one card on Now), no folder changed. Pick Separate account instead: Continue goes on without a card and nothing changes. Pick Ignore on an account: Continue shows "Remove <name> from Keel?" with the Remove card's lines (and "switches to" when it is the account in use); confirm: it leaves the list and its folder shows as Ignore in Settings > Accounts. Two changes at once: one card, "Change 2 accounts in Keel's list?", a line for each. `~/.claude`'s row never has choices.
- [ ] Both themes: an off switch is a white knob on a grey track (never a dark knob), the chosen segment has a thin line, red buttons and text and the dim grey text are readable.
- [ ] Now tab order: Waiting for you, "Paused for memory" and one notice (the lid check wins over "Your Mac slept") come before "Your accounts"; then "Other sessions", the usage stats question (when it is due) and "Worth a look". "Name this account" is not on Now.

## Settings and appearance

README: [Settings](../Sources/Keel/Settings/README.md), [DesignSystem](../Sources/Keel/DesignSystem/README.md).

- [ ] Switch Appearance between Light, Dark and Match system with the panel open. The popover changes at once (only the Appearance choice's selected pill slides).
- [ ] In both themes, read every screen. The tab bar and the switches are readable in both.
- [ ] Keyboard focus is visible, and every button works when clicked anywhere on its visible shape.
- [ ] Settings reads, by subject: Accounts, Agents, Usage limits, Memory, Mac, Appearance, Backups, then a closed Advanced (Terminals and apps, Codex folder per account, Updates only in a build with an update address, Usage stats, Setup: Run setup again), Support Keel and the footer. No "Alerts and prompts", "Pause agents", "Thresholds" or "Usage limit resets" heading is left.
- [ ] Agents: "An agent needs you" with **Send test** (no switch) and a line under it: "Right away, with a sound: ..." only while notifications are on and every account has Show limits and status on; turn it off for an account and the line says "Keel can't see when Claude Code in <account> needs you ..." (with one account no name) with **Turn on**. Then "An agent finishes", "A subagent may be stuck" ("Counts as stuck after" shows under it only while it is on), "Answer permission prompts in Keel" (its "About permission prompts" right under it while on). "Notifications that can wait": "Other notifications" (Later) and, only while that is on, "Quiet hours" with From and Until steppers only while quiet hours are on; the steppers go round the clock and never land on the other end.
- [ ] Usage limits: "Pause agents at" Don't pause | At 90% | Different. Different shows the 5-hour and weekly pickers right under it (no fold). "Budget per session" shows only while pausing (the Codex budget only with Codex on this Mac). At 90% with a budget set keeps the budget. "At 100%, pause instead of using paid credits", then "Watching ..." in plain words with **Turn on** for an unwatched account, and "How pausing works" with the folders. "Tell me when": paid credits, tokens fast ("Fast use without plan limits" under it only for an API-key or cloud account), "A usage limit resets early" ("Scheduled resets too" and Recent resets only while on). The Now tab's "Different for 5-hour and week…" opens here with Different chosen.
- [ ] Memory: "Tell me when memory is" and "Pause agents when memory is", both Off | Very tight | Getting tight; "Also freeze running commands" and "How a memory pause works" only while pausing. Then "Something left running holds memory", "Counts as left running after" and "Something grows fast" as a switch with "Counts as fast growth at" (GB stepper) under it only while on; off, a process that grows fast still gets its Memory tab card but no notification. The Memory tab's "Turn on" lands on Memory, the footer lid link on Mac.
- [ ] Mac on a Mac mini or iMac: only Open at login (no battery floor, no lid rows). On a MacBook: "Agent Awake stops below" and the lid rows; the lid footnote and "Undo lid-closed mode by hand" only while lid-closed mode is on.
- [ ] Errors land under their control: make `settings.json` read-only and turn on "Answer permission prompts in Keel": the red line is right under that switch, nothing red at the top. Close Settings and reopen: it is gone. A config.json Keel cannot read shows at the top with Dismiss.
- [ ] Switches that cannot be used look dimmed (Open at login from the disk image, Answer permission prompts while busy).
- [ ] The Codex step ("If Codex still asks in its terminal or does not pause: ... /hooks ...") shows once, at the top of Settings, and goes once a Codex permission request has reached Keel.
- [ ] Press Connect on a profile that already has a status line and a Stop hook, then Disconnect. Compare `settings.json` with its `.keel-backup` copy: they match.

## Motion

README: [DesignSystem, Motion](../Sources/Keel/DesignSystem/README.md#motion). Every movement is short (250 ms in, 150 ms out) and never bounces.

- [ ] **Folds.** Open and close "What's using memory", a Memory group, a "Details" fold, "Folders and age" on Cleanup and a Skills section. The chevron turns from right to down (and back), the content fades in with a small drop and fades out faster. Nothing jumps or overshoots.
- [ ] **Tab switch.** Click through Now, Memory, Cleanup, Skills and the Settings button. The content crossfades quickly; the header, the tab bar and the footer stay still, and the tab bar's selected pill slides to the new tab.
- [ ] **Ask card.** With "Answer permission prompts in Keel" on and the panel open, trigger a permission prompt: the "Waiting for you" block fades in with a small drop. Press Allow (then Deny on another): the row fades and shrinks out, and the rows below move up smoothly.
- [ ] **Sessions.** With the Now tab open, start and quit an agent: its row arrives and leaves the same way. When a session starts needing you, its dot, word and amber background crossfade. Leave the panel open for a minute with agents working: nothing moves on its own except a bar gliding when its number changes. With "What's using memory" open, processes that come and go there change at once (no fading row over its neighbours).
- [ ] **Cleanup removal.** Remove some old worktrees: after the confirm card the rows fade and shrink out and the list closes up. Tick and untick rows: the main button's words ("Remove 5 · 12.1 GB") crossfade.
- [ ] **Stop.** Stop a leftover or a quiet process from the Memory tab: when it is gone its row fades and shrinks out.
- [ ] **Toast and confirm card.** A toast rises a few points as it fades in and fades out. The confirm card fades in with its dimmed background while the card rises a few points; Cancel fades it out.
- [ ] **Press.** Press and hold a primary, secondary and ghost button: it shrinks slightly (96 %) and returns on release. Hovering only changes the colour.
- [ ] **Reduce Motion on** (System Settings > Accessibility > Display > Reduce motion), panel reopened: repeat the steps above. Nothing moves, slides or scales; changes are short crossfades only. A fold opens and closes at once (the rows below jump, they do not slide) and only its content fades in. The chevron and bars change at once, a pressed button only changes colour, the tab pill crossfades instead of sliding, and the first-launch boat is still.

## Notifications

README: [App](../Sources/Keel/App/README.md) (Notifier), flow: [needs-you.md, Delivery](flows/needs-you.md#delivery-from-notify-to-a-banner-on-screen).
Watch the log while testing: `log stream --predicate 'subsystem == "app.keel.mac" && category == "notifications"'`.

- [ ] **Test notification.** Settings > Agents > "An agent needs you" has a **Send test** button; no notification banner is at the top of Settings while notifications are on. Press it: a banner "Keel test: notifications work" with the default sound appears, even with the panel open, and the line under the row says "Sent. If you didn't see it, check Focus or Notification settings." Press it again: a second banner shows (not only swapped in Notification Center), and Notification Center keeps both tests (each has its own id). Clicking the banner opens the panel.
- [ ] **Not asked yet.** Start from a Mac that was never asked (macOS keeps the answer per bundle id; a fresh macOS user account is the reliable way), open Keel and skip the setup. the top of Settings reads "Notifications: not asked yet" with **Allow**. Allow: the macOS question shows; say Allow and the banner goes (at once if the panel stayed open, else at the next open).
- [ ] **First need, never asked.** In the same never-asked state, trigger a "needs you" (ask Claude Code for a command it has no permission for). The macOS question shows; after Allow the "needs you" banner appears (it is not lost), within a second.
- [ ] **Denied.** System Settings > Notifications > Keel > Allow notifications off. Reopen the panel and Settings: the top reads "Notifications are off for Keel" with **Open System Settings**, which opens Notifications (at Keel on macOS 13 and later) and closes the panel; the line under "An agent needs you" says Keel can't tell you. **Send test** says "Not sent: notifications are off for Keel ...". The log says "Not sent (test): notifications are off". Switch them back on, click Keel's menu bar icon: the banner at the top is gone.
- [ ] **Style None.** Set Keel's alert style to None: the top of Settings reads "Notifications are on without banners"; a test lands in Notification Center only. Set it back to Banners.
- [ ] **Focus on.** Turn on Do Not Disturb (Control Center > Focus). Send a test and trigger a "needs you": with Keel not in the Focus's allowed apps no banner shows (they are in Notification Center afterwards, and "time-sensitive" does not break through because Keel's builds have no time-sensitive entitlement). Add Keel to the Focus's Allowed Apps: both show at once. Turn Focus off: banners show normally.
- [ ] **The account is named with two accounts.** With one account a "needs you" banner reads "Claude Code in <tab or folder> needs you" with no account name. Add a second account and trigger a "needs you" in each: each banner ends with its account, "(Work)" / "(Personal)"; "finished" (if on) does the same.
- [ ] **Two prompts, two banners.** Two permission prompts in a row in one Claude Code session (panel closed): each shows a banner; Notification Center holds only the latest "needs you" of that session.
- [ ] **Bare executable.** `swift run Keel`: the line under "An agent needs you" says this copy can't send notifications and Send test says "Not sent: notifications only work when Keel runs as Keel.app."; nothing crashes; the log says "No app bundle".

## Now tab

README: [Now](../Sources/Keel/Now/README.md).

- [ ] Open the panel with a Claude Code session that asks for permission. The row moves to the top with "Needs you" and the message.
- [ ] With two Claude accounts there are two cards, each with its own meters and sessions (a session started with `CLAUDE_CONFIG_DIR=~/.claude-work claude` is under Work). A Codex session shows under the Codex card; a Gemini or opencode session is under "Other sessions".
- [ ] A card reads "41%  5-hour  [bar]  resets 2:00 pm" and the same for week. The percentage is grey below 70%, amber from 70%, red from 90%. With pausing on, a thin tick sits on each bar at the pause level; with it off there is no tick.
- [ ] Limit controls: "Pause at 90% · Budget $5 a chat" (Codex card: "Budget 2M tokens a chat"). The line shows once for each tool: on the first Claude Code card and the first Codex card, not on a second Claude account's card. With pausing off the line reads "Don't pause · No chat budget"; choosing a level opens the Session limits confirm card, and after Turn on only that level is on (no budget). Hover each menu: the tooltip says "Applies to all accounts". The menu on one card changes the other cards too. "Don't pause" with no budget turns the whole feature off; "Different for 5-hour and week…" opens Settings at Usage limits with Different chosen and both pickers showing.
- [ ] A permission request waiting in Keel (Answer permission prompts on): the row's **Allow** is the main button and **Jump** is the quieter one. Without a request, Jump is the main button.
- [ ] A Claude account with Show limits and status off shows "Keel can't see Personal's usage yet. Turn on to show its limits." (one account: "Keel can't see your Claude usage yet. Turn on to show your limits.") and **Turn on** (the confirm card for that account's folder, never the current account's), and no meters, chart or menus. Folded under Other accounts its line ends "usage not on".
- [ ] Not signed in: add an account (Personal) and do not sign in. Its card shows, under the header, an amber "Personal isn't signed in to Claude yet." with a warning symbol and **Sign in** (one account: "Claude isn't signed in yet."), and NOT the "Keel can't see Personal's usage yet" line; no menus, no chart. **Sign in** opens a terminal as Personal that starts the sign-in (with Claude Code older than 2.1.88: the "update Claude Code first" message instead). After signing in, the line goes within a few seconds of reopening the panel. Switch to Default: Personal's line under Other accounts ends "not signed in". With `export ANTHROPIC_API_KEY=...` in `~/.zshrc` (and Keel restarted), no such line shows anywhere. VoiceOver reads the button as "Sign in to Claude as Personal".
- [ ] Codex on the Mac, Personal paired with its own `~/.codex-personal` and not logged in, Personal current: a Codex card says "Codex isn't signed in for Personal yet." with **Sign in** (runs `codex login` in a terminal as Personal). An account that shares Default's Codex folder shows no Codex line.
- [ ] Two accounts whose `.claude.json` name the same email (Personal without Keel's status line, Default with it): two cards, Personal shows no numbers, reset times or chart of Default's; a pause from Default's numbers does not pause Personal; Settings shows the shared-login warning with **Count Personal as part of Default** and **Sign in again**.
- [ ] Pause an account (start an agent at a low level such as 80% when usage is already over it): its card header gets the amber "Paused" pill and **Resume**, a line under it reads "Paused at 91% of the 5-hour limit, back at 2:00 pm. New sessions wait too; after Resume, send the agent a message to continue.", the over-limit meter reads "back at 2:00 pm", and there is no separate "Paused near a limit" block. Resume clears it; the agent needs a message to continue.
- [ ] Set a small budget ($2) and run a conversation past it: its row shows "$2.10 of $2" in amber with a full bar, "Paused" and **Resume** (the account card does not say Paused). A row under 70% of its budget is neutral.
- [ ] Daily usage: under the meters, a headline and a small chart; **Last 14 days** opens the longer chart and the choice is kept after closing and reopening the panel. An account with no history shows a quiet note.
- [ ] Session rows: tab through them with the keyboard: the row (jump) and **Jump** / **Resume** are separate stops, there are no nested buttons, and VoiceOver reads "Pause agents at, Pause at 90%" and "Budget per conversation, Budget $5 a chat" for the menus. Hovering a row names the host app ("Running in iTerm2").
- [ ] Worth a look: at most two lines (the biggest memory issue and the cleanup line), each starting with the amount; clicking opens the Memory or Cleanup tab.
- [ ] A session in a Terminal or iTerm2 tab with a title shows that title on its first line.

## Memory tab

README: [Memory (engine)](../Sources/KeelCore/Memory/README.md), [Memory (screen)](../Sources/Keel/Memory/README.md),
[Leftovers](../Sources/KeelCore/Leftovers/README.md), [Core](../Sources/KeelCore/Core/README.md).

- [ ] The Memory tab shows the state line, the "Protect your Mac" row (only while the memory pause is Off; its **Turn on** opens Settings at Memory, at "Pause agents when memory is"), leak cards, "Left running by agents" and "Quiet for a while", then one closed row "What's using memory". Open it: bar, AI agents, AI apps, Other apps, Docker. Close the panel and reopen: it stays as left. Click the Now tab's "Containers, doing nothing" line: the row opens and scrolls to Docker.
- [ ] `MemorySnapshot.used` is close to Activity Monitor's "Memory Used" (not exact to the megabyte).
- [ ] `Libproc.ttyPath` gives `/dev/ttysNNN` for a Terminal window (Jump uses it).
- [ ] A dev server with an open browser tab counts the browser as an ESTABLISHED client, so it is not called unused.
- [ ] A Gradle daemon is labelled "Build daemon".
- [ ] Quit 1Password (an Electron menu bar app). The "still running" card appears if it only hides.
- [ ] Start `npm run dev` from Codex. The group header, the tree row and the bulk stop card all work.
- [ ] Stop a dev server from a "Left running by agents" row. The toast shows, and if the process ignores SIGTERM the Force quit card appears.
- [ ] "Left running by agents": a group from a Claude Code session in `api` reads "api" with "Claude Code · 2 processes" under it (never "Claude …e · api"). Open it: each process is two lines, name, pill, size and stop icon, then one fact ("Quiet for 1h 36m · port 3000", or the kind without a port). **Details** at the end of line 2 opens CPU and running time, "Dev server :3000 · Started by node", the reason ("Claude Code has closed · quiet for 1h 36m") and the command in monospace (full text in its tooltip); the chevron turns and the lines drop in (a fade with Reduce Motion). In What's using memory > AI agents, a session's processes read "CPU 4% · running 1h 40m" on line 2, and Details holds "Started by …" and the command. VoiceOver reads each row's first line with every line, open or not, then "Details for <name>" (Expanded / Collapsed) and the stop button.
- [ ] Group headers on the Memory tab: a long title is cut at its end, never in the middle; when the title would be cut beside the small bar, the bar is left out and the size stays in its column (sizes still line up).

### Leftovers from closed terminals

- [ ] In a terminal tab that stays open, run `(npx http-server -p 8080 >/dev/null 2>&1 &)`. It never shows under "Left running by agents"; after the idle threshold it shows under "Quiet for a while".
- [ ] In another tab, run `nohup node -e 'require("http").createServer(()=>{}).listen(8082)' >/dev/null 2>&1 &`, then close that tab. Its row reads "Not quiet yet" with the reason "What started it has closed"; after the idle threshold it reads "Left running" and is offered in Stop.
- [ ] A LaunchAgent that runs node (loaded with `launchctl bootstrap gui/$(id -u) <plist>`) is never a leftover. Remove it afterwards with `launchctl bootout gui/$(id -u) <plist>`.

## Docker

README: [Docker](../Sources/KeelCore/Docker/README.md).

- [ ] With Docker Desktop in Resource Saver, the Docker section stays absent and the engine stays stopped while the Memory tab is open.
- [ ] The same with OrbStack.

## Cleanup tab

README: [Workspace (engine)](../Sources/KeelCore/Workspace/README.md), [Workspace (screen)](../Sources/Keel/Workspace/README.md).

- [ ] A cold scan of a large `~/code` folder finishes and the list reads right.
- [ ] A worktree on an external drive that is unplugged shows "drive not connected" and is not offered for prune.
- [ ] On a repo whose old git cannot remove a missing folder's record, the record stays in place.
- [ ] "Remove anyway" on a worktree that is locked and has a detached HEAD: it is unlocked, stashed, moved to the Trash, and a `keel-rescue/...` branch exists.
- [ ] Scan, un-tick a row, close and reopen the panel. The row stays un-ticked. Press "Move N to Trash" (the default) and read the card before confirming.
- [ ] Choose "Delete for good" in the bar, then confirm a delete of 2 big worktrees (a few GB each): the rows disappear and the ticks clear at once, "Removing 2 worktrees…" shows, there is no "Looking…" or scan, the panel stays usable, and the toast reads "Deleted 2 worktrees · N GB freed." Check in Finder that the folders are gone and no `.<name>.keel-deleting-…` folder remains after a minute.
- [ ] Quit Keel while a big worktree is being deleted. A hidden `.<name>.keel-deleting-<8 hex>` folder may remain; open Keel and press "Check again": it is deleted, and it is never listed.
- [ ] Open the Cleanup tab and, while it still says "Looking…", confirm Delete on old worktrees: the rows go at once with "Removing N worktrees…", they do not come back when the scan ends, and the delete runs right after it (same toast). Make one of them dirty first (`touch x` inside): it comes back with "changed since the scan".
- [ ] Open a terminal in one of the ticked worktrees after the card opened, then confirm: that worktree comes back into the list (with its tick) and the toast says it was skipped; its folder is untouched.
- [ ] The bar is one row (the main button and a **…** Options menu) plus one line saying what the button does ("Moves to the Trash · branches stay"); the menu holds Move to Trash / Delete for good (tick on the current one), Delete merged PR branches (git branch -d) and Remove node_modules · size; choosing Delete for good turns the button and the line red. The list shows clearly more rows than before. It is a sticky bar pinned above the Agent Awake footer: scroll a long list (20+ worktrees), the bar never moves and never covers the last row. While a removal runs, "Removing N worktrees…" is in the bar. After removing everything old (or when a scan finds nothing old) the bar is gone and "Nothing to clean up" shows. Tab to the bar with the keyboard and press Space on each control; VoiceOver reads "Cleanup actions", the main button and "Cleanup options". The bar is not on the other tabs or in Settings.
- [ ] A fresh install, and a settings file from an earlier version where the choice was never made, show "Move to Trash | Delete for good" with Move to Trash chosen and a main button that is not red ("Move N to Trash · size"); the folders land in the Trash. "Delete for good" has red words even before it is chosen. Choose it: its pill turns red with a small warning sign before the words, the button turns red ("Delete N · size"), and the card's title ("Delete N old worktrees permanently?") is red after a warning sign, its button red, and it says it cannot be undone; the Trash's card keeps a neutral title and button. Check both themes (Settings > Appearance): the red words stay easy to read on the track and on the red pill. VoiceOver on the choice reads "Delete for good, permanent" (and "selected" once chosen); "Move to Trash" reads as before. Quit and reopen Keel: the choice is kept (`worktreeRemovalChosen` is true in `config.json`). Changing the choice while a removal waits for a scan does not change what that removal does.
- [ ] With Delete for good chosen, a worktree with a `.env` file (ignored by git) is deleted too, and the card says files git ignores go. "Remove N anyway" (kept-safe) and "Remove node_modules" still go to the Trash.
- [ ] "Remove node_modules": the size and the node_modules amount drop at once, no scan follows.
- [ ] Under the results, a closed **Folders and age** section holds the scanned folders (**Remove**, **Add a folder…**) and "Counts as old after". It is below the list, not above it, and the folders and the age are not in Settings.

### Folders macOS does not let Keel read

Start clean with `tccutil reset SystemPolicyDesktopFolder app.keel.mac`, and keep a repo with an old worktree on the Desktop.

- [ ] Add `~/Desktop` under Folders and age and press **Check again**. macOS asks "Keel would like to access files in your Desktop folder": press **Don't Allow**. A warning card above the results reads "macOS isn't letting Keel read Desktop" and "Keel can't look for worktrees there, so anything in it is missing from this list. If you pressed Don't Allow, ask again, or turn Keel on in System Settings.", with **Ask again**, **Open System Settings** and `~/Desktop` with **Remove folder**. With nothing else old, the heading reads "Nothing found in the folders Keel could read", not "Nothing to clean up".
- [ ] On the Now tab, **Worth a look** shows "Keel can't read Desktop" · "Old copies there are missing from Cleanup" with **Fix**; Fix opens the Cleanup tab.
- [ ] Press **Ask again**: the button greys for a moment, "Looking…" runs, and macOS asks again. Press **Allow**: the scan finds the Desktop repo's old worktree and the card is gone. (If macOS does not ask, quit and reopen Keel, then press Check again, and note it here as a bug.)
- [ ] Deny again, then press **Open System Settings**: Privacy & Security > Files and Folders opens and the panel closes. Switch Keel's Desktop Folder on, come back and open the panel: Keel has scanned again and the card is gone.
- [ ] Make Ask again fail (for example run the bare executable with `swift run`): there is no Ask again button under `swift run`, and the card says "Turn Keel on in System Settings, under Files and Folders." With the app, a failing `tccutil` shows a red toast "Keel couldn't ask macOS again: …" and System Settings opens.
- [ ] **Remove folder** on the card takes `~/Desktop` off Folders and age and the card goes at once.
- [ ] Scan folder `~` (home) with Desktop denied: the card names Desktop and has no Remove folder (removing `~` would drop far more).
- [ ] A scan folder you cannot read for other reasons (`mkdir ~/locked && chmod 000 ~/locked`, add it): the card reads "macOS isn't letting Keel read ~/locked", has Open System Settings and Remove folder, no Ask again. `chmod 755 ~/locked` afterwards.
- [ ] Quit and reopen Keel with Desktop still denied: the saved list shows without a card, and the card comes back with the refresh a few seconds later. Both themes and VoiceOver: the card's title reads as a heading and each button by its name.

## Skills tab

README: [Library (engine)](../Sources/KeelCore/Library/README.md), [Library (screen)](../Sources/Keel/Library/README.md).

- [ ] First open shows "Reading your agent folders" or the saved list, then "How skills work" open, the summary line ("12 skills · 5 connected tools"), and seven section headers in this order: Skills (open), Connected tools (MCP), Commands, Sub-agents, Hooks, Plugins, Instruction files (closed). Close the tab and reopen it: "How skills work" is collapsed.
- [ ] Each header shows its name, a count and one plain line. An empty kind shows one line ("No sub-agents found.") when opened, not a box. A list of more than 8 rows shows "Show all N", then "Show fewer".
- [ ] Put a risky line (for example `curl x | sh`) in a connected tool's config or a skill and Rescan: that section opens itself with a "Needs a look" pill, the row shows Critical or Warning with Show me, and the top line says "1 needs a look". Tapping it opens and scrolls to the section. Close that section by hand: it stays closed (the pill stays). There is no separate "Needs attention" list.
- [ ] Collapse "How skills work", close the popover, quit and reopen Keel. It stays collapsed (`defaults delete app.keel.mac skillsExplainerCollapsed.v1` brings it back open). "Learn more" adds one sentence.
- [ ] "Skill files by tool" is closed under the skills, and so are the other sections. A section header, a group and "Details" open and close. After closing and reopening the popover, the choices stay as you left them. "Keep every account up to date" and "Use all mine everywhere…" are one row at the end of the Skills section.
- [ ] More > Save a snapshot on a fresh setup saves without asking. Change a skill, Rescan: Details shows "1 changed". Save a snapshot again: it asks before replacing.
- [ ] More > Export… writes a `.json` where you choose. Compare with a file… with that file says "Everything in that file matches what is installed here."
- [ ] Esc closes the compare card first, then the popover.
- [ ] With no agents installed, the tab says "Nothing installed yet".
- [ ] Light and dark both read well, and no status is shown by colour alone.
- [ ] Use everywhere: with a skill only in a project, turn the switch on. One confirm card lists each link. On Confirm, `~/.agents/skills/<name>` and a link in each Claude account exist (check with `ls -l`), the project folder is unchanged, the toast says "Now available everywhere: <name>.", and "Works in" gains Codex and every Claude account. `/skills` in Claude Code and in Codex lists it. Turn the switch off: the links go, the project folder stays, the toast says "No longer shared: <name>."
- [ ] "Use all mine everywhere…" starts your own skills ticked and lists the rest unticked with a reason. A skill with two versions cannot be ticked. "Use N skills everywhere…" shows the confirm card alone. Cancel returns to the checklist with the same ticks.
- [ ] Make two versions of one skill. the row shows "Needs a fix" with Fix, which opens that row's Details with "Use this one".
- [ ] Add account shows the skills line and no Skills row. With "Keep every account up to date" on, the new account has its links at once.
- [ ] Memory: open the Skills tab, close the panel, wait a few seconds. Activity Monitor shows the footprint back near the closed-panel level. Reopen on the Skills tab: the list is back at once, with no rescan within 6 hours.

## Accounts

README: [Accounts (engine)](../Sources/KeelCore/Accounts/README.md), [Accounts (screen)](../Sources/Keel/Accounts/README.md).

- [ ] Add an account, open a terminal as it, and run `echo $CLAUDE_CONFIG_DIR $CODEX_HOME $KEEL_ACCOUNT`. The three values are the account's.
- [ ] Turn on "New terminals use the selected account", switch, open a new terminal and run the same line. The values are the new account's.
- [ ] Turn the Dock setting on, switch, restart Cursor. Cursor uses the new account.
- [ ] Switch the active account. The menu bar's badges change to the new account's Claude and Codex.
- [ ] With one account: no "Use account" or "Open terminal as" in the right-click menu; the Now card is "Claude" under "Limits and sessions".
- [ ] A question in another account's session shows in Waiting for you with the account named, and the menu bar's amber mark and tooltip name it.

### Keep work, add personal, switch

Start from a Mac where Claude Code (and Codex) are signed in to the WORK account in `~/.claude`, `~/.claude.json` and
`~/.codex`, with no `CLAUDE_CONFIG_DIR` or `CODEX_HOME` in your shell files, and no Keel accounts yet (a fresh
`config.json`). Before you start, note what must not change:
`ls -la ~/.claude ~/.codex > /tmp/work-before.txt; shasum ~/.claude.json ~/.claude/settings.json ~/.codex/auth.json >> /tmp/work-before.txt`
(leave out a file you do not have), and in a terminal run `claude`, then `/status`: note the work email. Below, "a
terminal prints `[...]`" means `echo "[$CLAUDE_CONFIG_DIR]"` typed in it prints that (`[]` is the work account).

First run:

- [ ] Settings > Accounts lists one account, named from its login (no "Default"), with no "Current"/"Use", and "Claude signed in" and the work email in its open row. No naming card shows on the Now tab.
- [ ] `cat ~/Library/Application\ Support/Keel/active-account.sh` has `unset CLAUDE_CONFIG_DIR`, `unset CODEX_HOME` and `KEEL_ACCOUNT=` with the name the row shows (an old "Default" shows as `'Personal'`). The file is `-rw-------`.
- [ ] Rename "Default" to "Work" in its row (click elsewhere to save). `active-account.sh` now says `KEEL_ACCOUNT='Work'`; the id in `config.json` is still `default`.

Add Personal:

- [ ] Type `Personal`, press Add. The card is titled `Add "Personal"?` and, under Details, names `~/.claude-personal (new, empty) and ~/.codex-personal (new, empty)` and "Never copied: sign-ins, history, connected tools.".
- [ ] Cancel. Neither folder exists (`ls -d ~/.claude-personal ~/.codex-personal` fails).
- [ ] Add again, tick the copy box, press Add. `ls -ld ~/.claude-personal ~/.codex-personal` shows `drwx------`. Inside are only the copied `commands`, `agents`, `CLAUDE.md` (Codex: `prompts`, `AGENTS.md`) and skill links if "Keep every account up to date" is on; no `.claude.json`, `.credentials.json`, `projects`, `history.jsonl`, `auth.json` or `config.toml`.
- [ ] Type a name an account already has (`work`): a toast says there is already an account called work; nothing is made.
- [ ] Type `../x` or `a/b`: the card proposes `~/.claude-x` / `~/.claude-a-b` (one hidden folder in your home, never a path outside it).

Sign in to Personal:

- [ ] The card for Personal shows ("Claude: not signed in yet"). Sign in to Claude opens a NEW window (not a tab, not an existing window, also when Terminal was not running), titled Personal. It prints the browser line ("Your browser decides which Claude account signs in…") and `claude auth login` starts by itself.
- [ ] Repeat with "Open terminal in" set to iTerm2: a new iTerm2 window, same lines.
- [ ] In a terminal where a startup file sets `CLAUDE_CONFIG_DIR` to something else, the window prints "CLAUDE_CONFIG_DIR in this terminal is not …" and no sign-in starts.
- [ ] Refuse Automation for Terminal (System Settings > Privacy & Security > Automation): a notification says Keel could not open Terminal; Copy sign-in command still works.
- [ ] With Claude Code older than 2.1.88 the card shows Update Claude Code and no Sign in button.
- [ ] With `~/.claude-work` under Other Claude folders, Add account "Work" opens that folder's naming card instead of making a new folder.
- [ ] A found folder last signed in with Default's email shows the warning and Part of <account> above its naming card.
- [ ] Finish the sign-in in the browser with the PERSONAL account. `/status` shows the personal email. Within a few seconds (panel open) Settings shows Personal as "Claude signed in" and its open row "Signed in as <personal email>". `~/.claude-personal/.claude.json` exists; `~/.claude.json` is unchanged (`shasum`).
- [ ] Sign in to Codex: the window runs `codex login` (browser opens). After it, `~/.codex-personal/auth.json` exists and the row reads "Codex signed in". `~/.codex/auth.json` is unchanged.
- [ ] fish only: the same two buttons work in fish (the lines use `set -gx`, `[ ... ] && ...`).
- [ ] No shared-login warning under the list (the two emails differ).

The work login still works:

- [ ] With Work current, open a new terminal: `echo "[$CLAUDE_CONFIG_DIR]"` prints `[]`; `claude`, then `/status` shows the WORK email and works without signing in again. `codex login status` says logged in.
- [ ] `ls -la ~/.claude ~/.codex` and the `shasum` lines match `/tmp/work-before.txt`, except files Claude Code itself rewrites while you use it (`~/.claude.json`'s size, `history.jsonl`, `projects/`) and, if you turned it on for Work, `settings.json` with its `settings.json.keel-backup`.
- [ ] Optional: Keychain Access, search "Claude Code": the work entry is still there and a separate entry exists for the personal folder. If there is only one, this Claude Code shares one sign-in across folders: stop and note `claude --version`.

Switch:

- [ ] Click the pill, choose Personal. The pill, the dropdown's "Current" and the menu bar menu's tick move to Personal at once. Toast: "Switched to Personal. New terminals use Personal; open ones keep their account." (or the "turn on" wording while the hook is off).
- [ ] Without the hook: a new terminal still prints `[]`. Turn on "New terminals use the selected account" (read the card: one block in `~/.zshrc`, a backup `~/.zshrc.keel-backup`). Then a new terminal (Cmd-N and a new tab) prints `[/Users/<you>/.claude-personal]`, `echo $CODEX_HOME` prints `~/.codex-personal` expanded, and `/status` shows the personal email.
- [ ] A terminal opened BEFORE the switch still prints `[]`, and a `claude` session that was running there keeps working as Work; on the Now tab its row has Work's dot and the new one Personal's.
- [ ] Switch back with **Use** on Work in Settings. A new terminal prints `[]` and `/status` shows the work email.
- [ ] Press the dropdown's terminal icon on Personal while Work is current: in that window `echo "[$CLAUDE_CONFIG_DIR]"` prints `[/Users/<you>/.claude-personal]`; in a new ordinary terminal it still prints `[]`.
- [ ] Dock setting on (Advanced), Personal current: `launchctl getenv CLAUDE_CONFIG_DIR` prints the personal folder. Switch to Work: it prints nothing (unset). Turn the setting off: both `launchctl getenv CLAUDE_CONFIG_DIR` and `launchctl getenv CODEX_HOME` print nothing.

Limits per account:

- [ ] Turn on Show limits and status in Personal's row. Only `~/.claude-personal/settings.json` (and its `.keel-backup` if it existed) changes; `~/.claude/settings.json` is unchanged.
- [ ] Run one reply in each account. The Now tab has one card per account with its own numbers, each session row under its own card.
- [ ] Sign Personal in with the WORK email (or copy one login into both): Settings shows "Work and Personal are signed in to the same Claude account. Usually one of them was signed in from a terminal of the other account…", with a **Sign in again in Personal** button, and the usage chart shows one history, not two.
- [ ] Press **Sign in again in Personal**: a NEW Terminal window opens titled "Personal · Sign in again" and runs `claude auth logout`, then `claude auth login` (browser). Sign in with the personal email: within 10 minutes (or after opening Personal's row) the warning is gone. In a window whose `CLAUDE_CONFIG_DIR` is not Personal's (break the line by hand), it prints "Keel: CLAUDE_CONFIG_DIR in this terminal is not …, so Keel did not sign out or in." and runs nothing.
- [ ] Both accounts on one login, Pause agents near a limit on and Show limits and status on in both: when Work reaches the pause line, a Personal session is paused too (its card says Paused), one notification is sent, and Resume on either card resumes both.

Remove, rename, colour:

- [ ] Rename Personal to "Home". The id in `config.json` stays `personal`; with Home current, `active-account.sh` says `KEEL_ACCOUNT='Home'` and the folders are unchanged.
- [ ] Change Home's colour: the dot changes in the pill, dropdown, rows and Now tab; no file in the account folders changes.
- [ ] With Home current, Remove it. The card says "This only removes it from Keel's list. No folder or sign-in is deleted." and that Keel switches to Work. After it, Work is current, `active-account.sh` unsets `CLAUDE_CONFIG_DIR`, and `~/.claude-personal`, `~/.codex-personal` still exist. "Found 1 more Claude account on this Mac" lists it; Add asks for a name and brings it back signed in.
- [ ] Remove is off when only one account is left.

Edges:

- [ ] Put `export CLAUDE_CONFIG_DIR="$HOME/.claude-other"` in `~/.zshrc` by hand, then turn the hook on: the card says your `~/.zshrc` also sets CLAUDE_CONFIG_DIR and that the active account wins. A new terminal with Work current prints `[]`.
- [ ] Delete `~/.codex-personal` in Finder while Personal is an account (and not current): the row reads "Codex not detected" or "Codex not signed in" and nothing crashes; Personal stays in the list. The folder comes back only when Keel next sets `CODEX_HOME` to it (see Codex folders below).
- [ ] Set Personal's Codex folder to "None" (Advanced): its status line drops the Codex part and "Sign in to Codex" is gone; a new Personal terminal prints an empty `$CODEX_HOME`.
- [ ] Quit Keel and open it again: the accounts, the current one and `active-account.sh` are as they were.

Real sign-in, overriding settings, Claude Code version:

- [ ] Open Work's row in Settings: within a few seconds it reads "Signed in". Run `claude auth logout` in a Work terminal and open the row again: "Not signed in · Sign in"; **Sign in** opens a terminal as Work.
- [ ] An account whose folder is empty (just added, never signed in): Keel does not run `claude auth status` there, and no `.claude.json` appears in that folder until you sign in.
- [ ] The account list under the pill, with Personal not signed in: Personal's row has a second, amber line "Claude not signed in · Sign in" with a warning symbol, and its grey status line no longer says "Claude not signed in". Clicking that line closes the list and opens a terminal as Personal that starts the sign-in; clicking the row itself still switches. Hover the menu bar icon while Personal is current: the tooltip says "Claude isn't signed in for Personal" (not "No limits yet"). An account Keel has not checked yet (no answer, but a `.claude.json` there) shows none of these lines.
- [ ] `export ANTHROPIC_API_KEY=sk-test` in `~/.zshrc`, reopen Settings: one note "ANTHROPIC_API_KEY is set in ~/.zshrc. While it is set, every account uses that one sign-in, so switching accounts does not change who Claude Code bills." The key is shown nowhere (Settings, logs). Remove the line: the note goes (within a minute of reopening Settings).
- [ ] `launchctl setenv CLAUDE_CODE_USE_BEDROCK 1`: the note names it with "launchctl". `launchctl unsetenv CLAUDE_CODE_USE_BEDROCK` afterwards (Keel never unsets it).
- [ ] `"apiKeyHelper": "~/bin/key.sh"` in `~/.claude-personal/settings.json`: the note says Personal uses the key it gives, and Personal's row (after `claude auth status` reports api_key) reads "Uses an API key (apiKeyHelper)".
- [ ] With Claude Code older than 2.1.88 on the PATH places Keel looks in: Settings > Accounts shows "Separate sign-ins per account need a recent Claude Code. Update with `claude update`." After `claude update` and a relaunch it is gone. With no `claude` installed nothing is shown.

Your own CLAUDE_CONFIG_DIR set to the default folder:

- [ ] Put `export CLAUDE_CONFIG_DIR=~/.claude` in `~/.zshrc` (hook off). Turn on New terminals use the selected account: the card says "Your ~/.zshrc sets CLAUDE_CONFIG_DIR to ~/.claude. Claude Code treats that as a separate sign-in from leaving it unset, so with this on, new terminals for Default may ask you to sign in again." and has **Turn on and keep it**.
- [ ] **Turn on**: `active-account.sh` with Default current says `unset CLAUDE_CONFIG_DIR` (as before). **Turn on and keep it** instead: it says `export CLAUDE_CONFIG_DIR='/Users/you/.claude'` (exactly what `~/.claude` gives in your shell), "Open terminal" for Default types the same, `launchctl getenv CLAUDE_CONFIG_DIR` (Dock setting on) prints it, and `claude auth status` in a new Default terminal says logged in without a new sign-in.
- [ ] Change the line to `"$HOME/.claude/"` and reopen Settings: `active-account.sh` follows, with the trailing slash. Advanced shows "Default keeps your CLAUDE_CONFIG_DIR"; turning it off goes back to `unset`.

Codex folders:

- [ ] Personal with Codex folder "None" while Default uses `~/.codex`: Personal's row reads "Claude signed in · Shares Default's Codex sign-in" and has no Sign in to Codex.
- [ ] Delete `~/.codex-personal`, then switch to Personal (or Open terminal as Personal): Keel makes `~/.codex-personal` again (mode 700, empty) and says "Codex folder was missing; Keel made it again, sign in to Codex." once (a notification when the panel is closed). `~/.codex` is never made this way.

Terminal window:

- [ ] Quit Terminal with a window open and "Reopen windows" on, then Open terminal as Personal from Keel: the line goes into a NEW window, never into the restored one (an extra empty window from Terminal's own start is fine).

### Quick check: new terminals and sign-ins

A short pass over the steps above, for zsh and for fish.

- [ ] zsh, then fish: with New terminals use the selected account on, press **Use** on Work, open a NEW window and run `echo "${CLAUDE_CONFIG_DIR-UNSET} | ${CODEX_HOME-UNSET} | $KEEL_ACCOUNT"` (in fish, which has no `${X-…}`, wrap it: `sh -c 'echo "${CLAUDE_CONFIG_DIR-UNSET} | ${CODEX_HOME-UNSET} | $KEEL_ACCOUNT"'`): it prints `UNSET | UNSET | Work`. Press **Use** on Personal, open a new window, run it again: it prints the personal folders and `Personal`.
- [ ] After `/login` in the personal account, `security dump-keychain | grep -o '"Claude Code-credentials[^"]*"'` shows two entries (Work's and Personal's), and the work entry's `mdat` is unchanged.
- [ ] Remove Personal: its folders and its sign-in are still there.

## Usage limits and resets

README: [Usage (engine)](../Sources/KeelCore/Usage/README.md), [Usage (screen)](../Sources/Keel/Usage/README.md).

- [ ] The Codex row appears after a real Codex reply. A second `~/.claude-work` profile shows up after its first session.
- [ ] After a real reset (or after editing a fixture session log: a high `used_percent` with a later `resets_at`, let Keel read it, then a low one with a newer line timestamp), the notification appears once, the Now row shows "Reset early · today ...", and Settings > Usage limits > Recent resets (under "A usage limit resets early") lists it.
- [ ] Claude login switch in one profile: at 60% or more, run `/login` to another account and send a prompt. There is no notification, and Recent resets stays empty.
- [ ] Two Claude sessions in one profile: send one prompt in session A at the start of a 5-hour window, work in session B to 20% or more, then submit in A. There is no notification.
- [ ] `codex logout && codex login` to another Plus account in `~/.codex`: no notification.

### Daily usage chart

Needs several days; the rules themselves are covered by `UsageHistoryTests`.

- [ ] Day 1: use Claude Code for a while with Keel running. The Now tab shows today's bar outlined and the headline "Tracking since today". `cat ~/Library/Application Support/Keel/usage-history.json` shows only numbers, dates and a key like `claude:/Users/you/.claude`. `ls -l` shows `-rw-------`.
- [ ] Day 2: today's bar is outlined, yesterday's is solid and about as tall as the points the weekly bar moved (check the weekly percent at the start and end of yesterday). The headline now says "on pace" or "plenty left", or a run-out time.
- [ ] Quit Keel from its menu, relaunch: the bars are still there (the file is written on quit). A day Keel was closed is a tick on the baseline, not a bar.
- [ ] A day with Keel closed in the middle of the chart does not move the other bars.
- [ ] Two profiles on one login (`~/.claude` and `~/.claude-work`, same email): one chart, not two, and their usage is not doubled.
- [ ] Two different logins: two charts, the active account first, each named and with its profile colour dot.
- [ ] A day you hit a 5-hour limit has a small dot above its bar. The dashed line is the even pace for the rest of the week; with a heavy day the headline shifts to "at this pace you run out ...".
- [ ] After a weekly reset (or a simulated early one, see above) the new week's usage starts from 0, and no bar shows the difference between the old and new number as usage.
- [ ] VoiceOver reads the chart as one item: "Last 14 days: Monday 18 percent, ...".
- [ ] Delete `usage-history.json` while Keel runs: the next minute it is written again from the current numbers, and the chart restarts as "Tracking since today".
- [ ] `~/.claude` and `~/.claude-work` on one login: a simulated reset gives one banner.
- [ ] Check how often Codex rewrites `auth.json`: `stat -f %m ~/.codex/auth.json` over a day of normal use. If it changes more than once a day, the Codex login tag hides too many resets and the rule must be revisited.
- [ ] Activity Monitor with the panel closed while Claude Code works: `.claude.json` is not read every tick. Expect a read only when a window rolls over.

## Claude Code sessions and Connect

README: [Sessions (engine)](../Sources/KeelCore/Sessions/README.md), [Sessions (screen)](../Sources/Keel/Sessions/README.md).

- [ ] Connect on a profile that already has a status line and a Stop hook, then Disconnect. Compare `settings.json` with the backup: they match.
- [ ] Jump to a tab in iTerm2 with two windows. The right tab is selected.
- [ ] Jump to a session in Terminal and in iTerm2 (accept the Automation prompt once).
- [ ] After a Jump has been allowed once, the first line of a session row changes to the tab name.
- [ ] The branch on a row changes after `git switch` within about 30 seconds.
- [ ] **A question notifies (the bug).** Panel closed. In Claude Code type: "use AskUserQuestion to ask me which option I prefer, A or B". Within one tick (15 s with the panel closed) a banner "Claude Code in <folder> is asking you a question" appears, body "It is waiting for your answer." (or Claude's own line if it says more); the row reads "Needs you · Asking you a question". About 6 s later, without typing, no second banner comes. Answer: the row reads Working at once. Ask again: a new banner. Then press Esc on a third question: the row goes Idle about a minute later and no banner follows.
- [ ] With **Answer permission prompts in Keel** on, the same question still gets its banner, and the session is listed once, as the permission request in Waiting for you.
- [ ] A profile connected with an older Keel: after updating and relaunching, its `settings.json` has one more group under `PreToolUse`, `"matcher": "AskUserQuestion"`, running `keel-hook.sh PreToolUse`, and nothing else changed (compare with the file before; no new `.keel-backup`). With Session limits on, the guard's own `PreToolUse` group is still there.
- [ ] While a question is open, `cat ~/Library/Application\ Support/Keel/events/<session>.json`: `"event":"PreToolUse","tool":"AskUserQuestion"`, then after the Notification `"q":<number>`. Neither holds the question's text or options. Record the `notification_type` Claude sent for the question (today `permission_prompt`) in DECISIONS.
- [ ] Two permission prompts in a row in one session (panel closed): each gets a banner, and the second is shown as a new banner (not only swapped in Notification Center); the first one is gone from Notification Center.
- [ ] Approve a permission prompt in Claude Code (no hook fires). The row reads "Needs you" until the approved command starts, then Working. Deny one, or press Esc: the row stays as it was until the next prompt or `idle_prompt`.
- [ ] Terminal.app (`custom title`) and iTerm2 (`name`, `profile name`): the raw tab list reads like `/dev/ttys003<TAB>✳ Fix login<LF>`.

## Codex sessions

README: [Codex](../Sources/KeelCore/Codex/README.md). Flow: [Codex "Needs you"](flows/codex-needs-you.md).

- [ ] A terminal session with the Codex helper waiting for approval shows "Needs you" after about 3 seconds.
- [ ] **A Codex question notifies.** In Codex switch to Plan mode (Shift+Tab, or `/collab` / `/plan` in versions that have it) and ask "before you plan, ask me with request_user_input which option I prefer, A or B". After about 3 seconds: a banner "Codex in <folder> is asking you a question" and the row "Needs you · Waiting for your answer". `tail` the rollout: the `function_call` named `request_user_input` is there and has no `function_call_output` until you answer. A question Codex asks in plain text ends its turn: no "needs you" banner (only "finished", if that setting is on).
- [ ] The same with `codex --no-daemon`.
- [ ] A session resumed with `codex resume` is matched to its conversation.
- [ ] While an approval is shown, `tail -f` the rollout file. The tool call is already in it (Keel relies on this), and the approval request itself is not.
- [ ] `proc_pidinfo` lists the open rollout files of the service, and a command started by the service shows `CODEX_THREAD_ID` and `CODEX_TOOL_CALL_ID` in its arguments and environment (also a sandboxed one).
- [ ] The first line of a rollout carries a `session_meta` timestamp in the format the reader expects.

## Session limits

README: [Session limits (engine)](../Sources/KeelCore/SessionLimits/README.md), [Session limits (screen)](../Sources/Keel/SessionLimits/README.md).

- [ ] A pause stops a real Claude Code and a real Codex at their next step.
- [ ] Resume, then a message, lets them go on.
- [ ] Already over the line: with an account at, say, 91% (a lower level such as 80% works too), start a NEW
  Claude Code session in it and type a prompt. The prompt is refused at once with "Keel paused Claude Code: the
  5-hour limit is at 91%. Resume in Keel or wait until …"; nothing is sent to Claude. The card reads **Paused**,
  **Resume**, "Paused at 91% of the 5-hour limit, back at 4:10 pm. New sessions wait too; …". The same with
  Codex. A session in another account (another `CLAUDE_CONFIG_DIR`) is not stopped.
- [ ] Resume at 91% with the line at 90%, then choose **Pause at 95%**: the agent runs on, and stops again once
  the same window reaches 95%.
- [ ] Quit Keel while a pause holds: the agent is stopped for at most 10 more minutes (or until the window
  resets, if sooner), then runs again.
- [ ] Quit and relaunch Keel: no file is left in `guard/`.
- [ ] Codex shows its `/hooks` trust prompt for the guard, and Codex needs no feature flag for hooks.
- [ ] A hook started by the Codex helper sees the same `CODEX_HOME` as the terminal.
- [ ] The notifications read right ("Claude Code paused by Keel", "Keel asked Codex to pause").

## Usage credits and sessions using tokens fast

README: [Usage (engine)](../Sources/KeelCore/Usage/README.md), [Usage (screen)](../Sources/Keel/Usage/README.md). Flow:
[Usage credits and token burn](flows/credits-and-burn.md). The rules are covered by `SpendRulesTests`, `BurnRulesTests`
and `SpendAppTests`; these checks need real accounts.

- [ ] **Codex credits (a Plus account at its limit, with credits bought).** Use Codex until its 5-hour limit is at 100%
  and keep going. Within a minute of the next reply the Codex card reads "On credits · 412 left · …" in amber with a card
  symbol (the number matches `rate_limits.credits.balance` in the newest rollout line: `tail -n 50` the session's
  `.jsonl` and look for `"credits"`), the menu bar icon turns amber and its tooltip has "Codex: on credits (412 left)",
  and one notification "Codex is now using credits" arrives. More replies change the balance and "used this hour"; no
  second notification. Relaunch Keel: no new notification (the state is in `defaults read app.keel.mac spendState.v1`:
  numbers, dates, thread ids only).
- [ ] **Codex without credits.** The same account with no credits: Codex stops, the card reads "Stopped at the 5-hour limit ·
  resets …" in red and one notification "Codex stopped at the 5-hour limit" arrives.
- [ ] **Claude with usage credits on.** On an account with usage credits turned on in claude.ai settings, use Claude Code
  until the 5-hour or weekly limit is at 100% and keep going. After the next status line refresh (a reply or two) the card
  reads "On usage credits · ≈ $0.40 since the 5-hour limit · resets …", the tooltip "Claude · Work: on usage credits (≈
  $0.40)", and one notification "Claude · Work is now using usage credits". The dollars grow with each reply (compare with
  `/cost`); they are an estimate, not the bill. A reply that was already running when the limit was reached does not count.
- [ ] **Claude without usage credits.** The turn ends on "You've hit your session limit": the card turns red "Stopped at the
  5-hour limit · resets …" (from the StopFailure hook; `cat` the session's file in `events/`: `"fail":"limit-session"`, no
  error text), with one notification.
- [ ] **Pause instead of using credits.** Settings > Usage limits > **At 100%, pause instead of using paid credits**: with
  Pause agents at on Don't pause, a confirm card lists the files; Cancel changes nothing. Turn it on. At 100% the next step is refused
  with "Keel paused Claude Code: the 5-hour limit is used up, so agents would start using credits. Resume in Keel to keep
  going on credits, or wait until …"; the card shows **Paused**, **Resume** and the pause note (no plan line under the
  meters), and the "paused by Keel" notification arrives (no "stopped" one). Resume, send a message: it carries on (on
  credits) until the window resets. With Pause agents at on At 90% and resumed there, reaching 100% pauses again. Turn the switch
  off with nothing else on: the guard leaves `settings.json` and `hooks.json`.
- [ ] **A fast session.** On a Pro or Max account, run a heavy session (a large refactor with many tool calls) while
  another session idles. After 5 to 15 minutes the heavy session's row reads "Using your 5-hour limit fast · 18% in 15
  min" in amber; the idle one says nothing. If the pace would use up the limit within the hour, the line turns red ("At
  this pace the 5-hour limit runs out around 3:40 pm") with a crossfade, and one notification "<name> is using your 5-hour
  limit fast" arrives; clicking it jumps to that terminal. Quit and reopen Keel while it is still red: no second
  notification (`defaults read app.keel.mac burnAnnounced.v1`: thread or session ids and a time). Stop the session for 10
  minutes: the line goes away. A subagent that may be stuck in the same session wins the line.
- [ ] **Two sessions, one account.** With two Claude Code sessions of one account working, let one go quiet for a few
  minutes while the other keeps using the limit, then send the quiet one a short message (its status line redraws with
  the numbers of its own last reply). The card's percent never steps down, the usage chart gets no extra points or reset
  mark, an account on credits stays on credits with no second "now using credits" notification, and a session's burn
  line does not flicker off.
- [ ] **Paused before credits, no "now using credits".** "At 100%, pause instead of using paid credits" on, Codex at 100% with
  credits: the paused agent makes one more call after Keel's deny; no "Codex is now using credits" notification arrives
  and the card stays at the limit. Resume and send a message: the notification arrives then. The card's pause note says
  "Paused: the 5-hour limit is used up", even when the weekly window is also over its near-limit line.
- [ ] **No plan limits.** In a profile that is not signed in to a Claude plan (its `.claude.json` has no `oauthAccount`),
  with `ANTHROPIC_API_KEY` set (no rate limits in the status line), a session spending more than $15 an hour reads
  "Spending fast · about $18 an hour". The same in a profile signed in to Pro or Max whose status line sends no rate
  limits: no line. Settings > Usage limits > A session uses tokens fast > Fast use without plan limits (shown with an API-key or cloud account):
  the steppers go $5 … $100 and 250K … 10M tokens; a higher value clears the line within 10 minutes.
- [ ] Both switches under Usage limits > Tell me when (paid credits, tokens fast) off: no notifications, the lines and the menu bar colour stay.

## Answer permission prompts in Keel

Needs a real Claude Code and a real Codex. Settings > Agents > **Answer permission prompts in Keel**.

- [ ] Turning it on with no Connected Claude Code profile and no Codex folder shows a toast and stays off. With a profile, the card lists every file, the backups and (with a Codex folder) the `/hooks` step; Cancel changes nothing.
- [ ] After **Turn on**: the profile's `settings.json` has one `PermissionRequest` entry (`keel-ask.sh claude PermissionRequest`, timeout 150) and Codex's `hooks.json` has one with `statusMessage` "Keel". Your other hooks are unchanged and `.keel-backup` exists. Turning it off removes only that entry and deletes `Application Support/Keel/ask`.
- [ ] Claude Code: ask it to run a command it has no permission for. A "Waiting for you" row appears on Now (agent, folder, the command in monospace) and a notification "Claude Code in <folder> wants to run". **Allow** runs it; the terminal does not ask. Repeat with **Deny**: the agent is told "Denied in Keel."
- [ ] **Answer in terminal** brings the terminal forward and the agent's own dialog answers it. Note whether the terminal's dialog was already showing while Keel waited (not known yet; record it in DECISIONS).
- [ ] An edit request reads "wants to edit <file>" with the path under the folder. A command over 120 characters or with several lines (up to 8): the notification has Deny only and "Review it in Keel to allow it."; Allow works in the panel and shows the whole command, every line, nothing clipped.
- [ ] A command over 300 characters (for example `echo` with a long string), and one with 9 or more lines: the row shows the start (a cut one ends in "…"), the line "This command is longer than Keel shows. Answer it in the terminal to read all of it." and only **Deny** and **Answer in terminal**; the notification has Deny only and the same line.
- [ ] Hidden characters: ask for a command with a right-to-left override, a zero-width space or an ANSI escape (for example `printf 'a\u202Eb'` typed so the character itself is in the command, or `echo $'\e[31m'red`): the row shows `<U+202E>`, `<U+200B>` or `<U+001B>` where the character is, the line "This command has hidden characters, shown as <U+…>. Answer it in the terminal." and no Allow; the notification has no Allow either. Nothing is answered by itself.
- [ ] Allow and Deny on a notification work without opening the panel; Allow asks to unlock when the Mac is locked.
- [ ] Do nothing for 2 minutes: the row and the banner go, and the agent asks in its terminal. Quit Keel while a request waits: the agent asks in its terminal within 45 seconds, and `ask/` is empty after relaunch.
- [ ] With the setting on, a session that waits on a permission has no second "needs you" banner, and the session is listed once, as the permission request in Waiting for you. If you leave the request for its 2 minutes and the terminal's own prompt is still waiting, the "needs you" banner comes then. Note whether Claude Code showed its terminal dialog while `keel-ask.sh` waited (record it in DECISIONS).
- [ ] `KEEL_ASK_OFF=1 claude` never shows a request. A question the agent asks (AskUserQuestion) is never shown as a request in Keel, but it does get its "is asking you a question" banner.
- [ ] Codex: after `/hooks` and **Trust**, a command Codex wants approval for shows up the same way, and Allow / Deny are honoured. Before trusting, Codex asks in its terminal. Check that Codex accepts the output and that changing the timeout or `statusMessage` does not ask for trust again.
- [ ] No request text appears in Console logs, and with stats on the only events are `ask_shown` and `ask_answered` (no text).

## A subagent may be stuck

Needs a real Claude Code (Connected profile). Settings > Agents > **A subagent may be stuck** (on) and, under it while it is on, **Counts as stuck after** (5, 10, 20 or 30 min).

- [ ] Connect a profile: its `settings.json` gains `SubagentStart`, `SubagentStop`, `PreToolUse`, `PostToolUse` and `PostToolUseFailure` (the last three with matcher `*`) entries that run `"<Keel>/bin/keel-subagent.sh" claude <Event>` with `"timeout": 5`; `keel-subagent.sh` is in Keel's `bin` folder. `/hooks` in Claude Code lists them without a settings error. Disconnect removes all five and leaves your own hooks. Library's hooks list shows them as Keel's own.
- [ ] Ordinary work is unchanged: a long session with no subagent leaves `subagents/` empty and feels as fast as before (a tool call adds a few milliseconds).
- [ ] Make a subagent hang: ask Claude Code to "start a general-purpose subagent that runs `sleep 900` in Bash and waits for it". While it runs, the session row on Now says "1 subagent working". After 12 minutes the row says "1 subagent may be stuck · 12 min" in the warning colour, the menu bar icon turns to its warning colour, and one notification "A subagent may be stuck" arrives with the type, the folder and the command (`sleep 900`). Clicking it brings that session's terminal forward.
- [ ] Hang it with a tool that never answers (an MCP tool that sleeps forever, or a server you paused with Ctrl-Z): it is reported after 35 minutes, with the tool's name in the notification.
- [ ] The silent case: interrupt nothing, but make the subagent wait on a model reply that never comes (for example block the network briefly) with no tool running; after the chosen threshold (try 5 min) it is reported once. Choosing 30 min stops the report at 10 min.
- [ ] No repeat: the same stuck subagent does not notify again every minute. After it makes progress (the sleep ends, a new tool starts) and then stalls again, it is announced again.
- [ ] Not while you are needed: while the session shows "Needs you" (a permission prompt on the subagent's tool) the row never says "may be stuck". The same during **Pause agents when memory is tight** and under a usage-limit pause of that session's account.
- [ ] A pause elsewhere: with a limit or budget pause on one account (or one Codex conversation), a hung subagent in a session of ANOTHER account is still reported after the threshold.
- [ ] Sleep: start a `sleep 600` subagent, close the lid for 15 minutes, open it: no "may be stuck" right after the wake, also on the very first refresh after opening the lid.
- [ ] No repeat after a wake: let a subagent be reported as "may be stuck", put the Mac to sleep for a few minutes and wake it; wait past the threshold again: no second notification while it stays hung. The same after **Pause agents when memory is tight** holds and lets go.
- [ ] Turn the switch off: no notification, but the row line and the menu bar colour still show. Turn it on while one is stuck: it is announced at once.
- [ ] A failing tool: a subagent whose Bash command exits 1 (`false`) shows no tool in flight afterwards (the file's `tool` is empty).
- [ ] Esc while a subagent runs: check whether `SubagentStop` comes (the file goes). If it does not, the row may say "may be stuck" once after the threshold (KNOWN_LIMITS); note what happened.
- [ ] Check the subagent log path: the file's `tfile` names a file that exists (`<session>/subagents/agent-<id>.jsonl`); if not, rule (a) only sees hook events.
- [ ] Stop the subagent (Esc, or let it end): its line goes, and `~/Library/Application Support/Keel/subagents` is empty. Quit the session's terminal with a subagent running: the file is gone within a tick or two.
- [ ] `grep -r` the `subagents` folder while a Bash subagent runs: only the fields listed in PRIVACY.md, the command cut to 80 characters, no prompt text.
- [ ] Codex: with Session limits or permission prompts on, `hooks.json` has `SubagentStart` and `SubagentStop` entries with `statusMessage` "Keel"; after `/hooks` and Trust, a Codex subagent that stops responding is reported after the threshold. Turning both Codex features off removes the two entries.
- [ ] Console (subsystem `app.keel.mac`, category `notifications`) shows the notification as delivered, with the time-sensitive level.

## Pause agents when memory is tight

README: [Session limits (engine)](../Sources/KeelCore/SessionLimits/README.md), [Session limits (screen)](../Sources/Keel/SessionLimits/README.md),
[Memory (engine)](../Sources/KeelCore/Memory/README.md). Flow: [memory-pause.md](flows/memory-pause.md).

To make memory pressure on purpose, run in Terminal (macOS ships it; it needs no extra install; stop it with Ctrl-C or let it end):
`memory_pressure -S -l warn` (simulates "getting tight") and `memory_pressure -S -l critical` (simulates "very tight"). The header and the menu bar
should say "getting tight" / "very tight" within a few seconds; `sysctl kern.memorystatus_vm_pressure_level` shows 2 or 4.

- [ ] **The memory notification (the bug).** With Settings > Memory > "Tell me when memory is" on "Getting tight": run `memory_pressure -S -l warn`. "Memory is getting tight" appears once,
  also when Keel was launched while memory was already getting tight. Run `-l critical` while it is still getting tight: "Memory is very tight" appears too
  (it is not hidden by the first one). After Normal for a minute, a new simulation alerts again (after 10 minutes since the last one of that level).
- [ ] With "Tell me when memory is" on "Very tight", `-l warn` shows no notification and `-l critical` does.
- [ ] Choosing Very tight or Getting tight the first time shows the confirm card (the same one as "Pause agents at", with the files under Details);
  Cancel leaves the choice on Off and no file changed. Turn on, with "Pause agents at" Off: the profile's `settings.json` has the two guard hooks and
  the PreToolUse one has `"timeout": 600`; a Codex `hooks.json` entry too (run `/hooks` once in Codex and trust it).
- [ ] An existing install (Session limits already on, hooks from an older Keel with `"timeout": 5`): choosing a level raises the PreToolUse timeout to 600 and
  changes nothing else in the file; `settings.json.keel-backup` still holds the original file.
- [ ] Start a long Claude Code task (many tool calls) and a Codex one, then `memory_pressure -S -l critical` (Getting tight, or Very tight): after about 10 seconds
  the Now tab shows "Paused for memory": "Agents paused" on one line (never cut beside **Resume now** at 380 pt), "Memory is very tight. They carry on by themselves when memory frees up.", **Resume now**, and a line
  with how many working sessions are on hold. "Memory is very tight" shows at once and is replaced by "Agents paused" when the hold begins (one notification in Notification Center; clicking it opens the Now tab). `~/Library/Application Support/Keel/guard/memory` exists (line 1 a time about 2 minutes ahead).
- [ ] The working agents stop between steps (the terminal sits at the next tool call, no error, no "stopped" message) and the file's expiry keeps moving ahead while it holds.
- [ ] End the simulation: about 30 seconds after the pressure is Normal the block disappears, the file is gone, and both agents carry on by themselves with no message
  from you. No notification when it lifts.
- [ ] **Resume now** while it is still tight: the block goes at once, the agents go on, and Keel does not hold again until the pressure was Normal for 30 seconds once.
- [ ] A prompt you type into a held agent is accepted at once (a hold never waits for a prompt). A limit pause, if you also trigger one, still stops the agent and wins.
- [ ] Quit Keel while it holds: the file is removed, the agents carry on. Force quit Keel (`kill -9`) while it holds: the agents carry on within about 2 minutes. Relaunch: no file is left in `guard/`.
- [ ] After 30 minutes of continuous holding (leave `-l critical` running, or loop it) Keel lets go once and does not hold again until the pressure dropped for 30 seconds.
- [ ] Turn the choice back to Off: the file goes, and the hooks stay only if "Pause agents at" is on (with both off, the guard entries are gone from `settings.json` and `hooks.json`).
- [ ] `KEEL_GUARD_OFF=1 claude` is never held.

### Also freeze running commands

With a memory level chosen, Settings > Memory shows the switch "Also freeze running commands" (hidden at Off, off by default). Turn it on.
With stats on, `commands_frozen` and `commands_thawed` are sent (no names or paths). Use a second Terminal for `ps`.

- [ ] Start a working agent that runs a long command (ask Claude Code or Codex to run `yes > /dev/null`, or a long `npm test`). Find the command's pid
  (`pgrep -x yes`, or `pgrep -f "npm test"`). Run `memory_pressure -S -l critical`. After the hold begins (about 10 s) and the next tick, `ps -o stat= -p <pid>` shows `T` (stopped),
  the Now tab's "Agents paused" block says "1 command frozen." (or more) and the terminal shows no error. "Getting tight" alone (`-l warn`) never freezes, whatever the level.
- [ ] After 90 s at most the command is running again (`ps -o stat=` no longer shows `T`), for at least 30 s, then (still Very tight) it freezes again.
- [ ] End the simulation: about 10 s after the pressure left Critical the command continues where it was (`yes` keeps writing, a test run keeps counting) and the line goes.
- [ ] **Resume now** while frozen: `ps -o stat=` stops showing `T` at once, the line goes, and nothing freezes again until memory was Normal for 30 s.
- [ ] Turn the switch off, or the memory choice to Off, while frozen: the command continues within a second or two.
- [ ] Never frozen: the agent itself (`ps -o stat= -p <agent pid>` is never `T`; the terminal session never says "Suspended"), a running MCP server (`pgrep -f mcp`), Keel's `keel-guard.sh`
  and its `sleep 2` while a hold waits, and anything you started in your own terminal outside the agent.
- [ ] Crash: while a command is frozen, `kill -9` Keel. Within about 100 s the command continues by itself (the watchdog: `pgrep -fl "sleep 100"` shows it while it waits). Or relaunch Keel
  sooner: the command continues at launch and `~/Library/Application Support/Keel/frozen-commands.json` is gone.
- [ ] Quit Keel while frozen: the command continues at once and the file is gone. While frozen, that file lists only pids and start times.
- [ ] A frozen command that outlives its agent's time limit (a very short command timeout in the agent): the agent may stop and retry it. That is expected and the caption says so.

### Very tight memory for real (Keel stays responsive)

Flow: [tick.md](flows/tick.md#when-memory-is-very-tight). Simulated pressure alone does not make the Mac slow; this one does.
Turn on "Pause agents when memory is tight" (Very tight) and "Also freeze running commands", start a working Claude Code
session that runs a long command (`yes > /dev/null`), and open Activity Monitor's Memory tab. Then, in two Terminal windows:
`memory_pressure -S -l critical`, and a memory hog sized to the Mac: `python3 -c "a=bytearray(20*1024**3)"` (20 GB) is the
quick one, but macOS compresses zeroed pages very well, so for real swapping keep random bytes alive, about 0.75 times the RAM
(`python3 -c "import os,time; a=[os.urandom(1<<30) for _ in range(12)]; time.sleep(600)"` on a 16 GB Mac, 12 GB).
Stop both with Ctrl-C when done (a hog like this can make the whole Mac sluggish for a minute: save your work first).

- [ ] Keel's menu bar item answers a click within a couple of seconds the whole time; the panel opens and its numbers
  move (the header says "very tight").
- [ ] "Memory is very tight" (or, about 10 s later, "Agents paused" in its place) arrives while the hog runs, not after it ends.
- [ ] `~/Library/Application Support/Keel/guard/memory` exists and its line 1 keeps moving ahead (`cat` it twice, a minute apart).
- [ ] The agent's command is frozen (`ps -o stat= -p $(pgrep -x yes)` shows `T`) and runs again within 90 s.
- [ ] Keel's own Memory in Activity Monitor stays near its usual size (it does not climb while the hog runs).
- [ ] Console.app, process Keel: no crash report; at most one "could not write the memory guard file" line if the disk is
  also full, followed by "works again" once there is room.
- [ ] Stop the hog and the simulation: within about 30 s the block goes, the file is gone and the agent carries on by itself.

## Agent Awake and lid-closed mode

README: [Awake (engine)](../Sources/KeelCore/Awake/README.md), [Awake (screen)](../Sources/Keel/Awake/README.md).

- [ ] `pmset -g assertions` shows the Keel assertion only while an agent works.
- [ ] The footer is one line and the switch; hover shows the lid explanation (on a laptop with lid-closed mode off it also names Settings > Mac).
- [ ] Turn lid-closed mode on, quit and relaunch Keel: Agent Awake is on at launch and the footer reads "Lid-closed mode is on · start it when an agent works". Start an agent: no password prompt opens by itself; the footer offers **Start lid-closed mode** and one quiet notification says so; only the button opens the prompt; Cancel leaves the button there. Leave it past 4 hours (or set Longest run to 1 hour and wait): Agent Awake stays on. Times in the footer and Settings read like "2:30 am", percentages like "25%".
- [ ] Unplug the adapter at 25% battery: the footer reads the pause.
- [ ] Plug in an external display: the clamshell hint shows.
- [ ] Sleep the Mac with the switch on and an agent working, then wake it. The card and the notification appear. Flip the switch off: the assertion is gone.
- [ ] Lid-closed mode: the password prompt shows Keel's own text.
- [ ] `pmset -g | grep SleepDisabled` reads 1 while a run is active, and 0 within 20 seconds of deleting the request file.
- [ ] `cat /var/run/keel-lid-awake.pid` names a process whose `ps -o command=` contains `keel-lid-watch`, and `stat` on it shows its time moving every 20 seconds.
- [ ] Quit Keel: sleep comes back and the startup file goes.
- [ ] `ls -l /Library/LaunchDaemons/app.keel.lid-restore.plist` shows `-rw-r--r-- root wheel` during a run, and `plutil -lint` passes.
- [ ] `sudo kill -9` the watchdog, restart the Mac: `SleepDisabled` reads 0 after boot.
- [ ] `kill -9` the watchdog without restarting: the firm card and the notification appear.
- [ ] Lid check, passed: turn lid-closed mode on, start an agent that works for a few minutes, wait for the footer to say "Keeping your Mac awake with the lid closed", close the lid for 2 minutes, open it. The Now tab shows "Lid check · Passed" ("Lid closed 2 min. Your Mac stayed awake and Claude Code in <folder> kept working."), Settings > Mac shows "Last lid-closed run: passed today ...", and there is no notification. Dismiss removes the card.
- [ ] Lid check, failed: turn lid-closed mode off, keep Agent Awake on with an agent working, close the lid for 2 minutes (on battery, no external display), open it. The Now tab shows "Lid check · Didn't hold" with "Your Mac slept as soon as the lid closed (2:03 pm to 2:05 pm)" and "Lid-closed mode was off. ..." with a "Lid-closed mode…" button that opens Settings > Mac, a notification "Your Mac slept with the lid closed" arrived, and the "Your Mac slept" card is not shown next to it.
- [ ] Lid check, idle: close the lid for a minute with no agent working and no lid-closed run: no card, no line change.
- [ ] Lid check, short: close and open the lid within 20 seconds during a run: no card.
- [ ] Lid check, Keel not running: start a run, quit Keel, close the lid for a minute, open it, launch Keel: "Couldn't tell" with "Keel wasn't running for part of this lid-closed period".
- [ ] `cat ~/Library/Application\ Support/Keel/lid-check.json` holds a verdict, times and a cause code, no folder names; with the lid open and no period running it has no `pending`.

## Notifications (decision 5)

- [ ] A question (AskUserQuestion) in a Claude Code session with subagents running: "Claude Code in <tab title> is asking you a question" arrives within about a second, with sound.
- [ ] Turn notifications off for Keel in System Settings, make an agent ask for permission: the Now tab and the menu bar say "Keel couldn't notify you" with Open System Settings; Dismiss hides it until the state changes. Set the alert style to None: the line says so instead.
- [ ] Answer a permission prompt in the terminal and let the turn end: its "needs you" notification leaves Notification Center. Quit a session that needs you: same.
- [ ] Two Later notices within an hour (for example finished twice): the first comes at once, silently; the second comes in the next "N updates from Keel" summary. Set quiet hours to cover now: nothing Later arrives until they end.

## Move Keel to Applications, opening Keel again (decision 7)

- [ ] Open Keel from the disk image (first time): the panel opens on "Move Keel to Applications?" with Move and Not now (over the setup). Return is Move. Esc is Not now: the card closes and the setup under it stays on its first screen (Esc never skips the setup from under the card); Command-, does nothing while the card is up. Move: Keel appears in /Applications, the copy there opens with the toast "Keel is in Applications now.", the disk image's copy quits (one menu bar icon). The disk image is unchanged. `xattr -l /Applications/Keel.app` shows no `com.apple.quarantine`; Settings > Mac > Open at login can be turned on.
- [ ] Download Keel to ~/Downloads and open it from there (translocated): the same card says "running from Downloads". Move: ~/Downloads/Keel.app is gone and /Applications/Keel.app is there (a plain move: nothing copied and left behind, nothing in the Trash).
- [ ] With an older Keel already in /Applications: the card is "Replace the Keel in Applications?" naming both versions. Replace: the old one is in the Trash (Put Back works), the new one opens. With a newer one there: "Applications has a newer Keel" with Open it.
- [ ] Not now: the card goes and is not asked again for that copy at the next launch; Settings > Mac > "Move Keel to Applications" has **Move to Applications** (same card) and, unless the original is unknown, Show in Finder selecting the copy you opened (never the hidden temporary copy).
- [ ] A user who cannot write to /Applications (a standard account on a managed Mac, no ~/Applications): "Keel can't add itself to Applications" with Show in Finder, which opens Applications and selects Keel.
- [ ] From the disk image, Open at login in Settings is off, dimmed and cannot be turned on; no red line repeats the note under it.
- [ ] Keel running, panel closed: double-click Keel in Applications (or open it from Spotlight): the panel opens (the setup while it is not done).
- [ ] Open at login, macOS asks for approval: the switch stays on, the caption says "Waiting for you to allow Keel in System Settings > Login Items." with Open Login Items under it; turning the switch off unregisters it.
- [ ] Switch from the Memory tab scrolled down to Settings: Settings starts at its top. A link into Settings (the footer's lid link) still lands on its section.
