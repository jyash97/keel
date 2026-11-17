# Flow: session details (name, branch, model)

```
 panelDidOpen / panelDidClose (main)  →  workQueue: detailsWatching = true / false; closing drops the titles
 AppModel.tick → updateSessionDetails(sessions, now)           (workQueue, only while detailsWatching)
   branch: GitBranchReader.branch(forCwd:)   walk up from the folder (<= 20 levels) → `.git/HEAD`
           (a `.git` FILE says `gitdir: …` → that folder's HEAD) → GitBranchRules.parseHead; cached 30 s
   title:  every >= 15 s, for sessions whose host is Terminal or iTerm2 (not inside tmux):
           TerminalLocator.tty(pid:) → platform.terminalTabTitles(host:) → TerminalTitleReader (App):
             refused unless TerminalLauncher.automationGranted(app) (a Jump / Open terminal succeeded
             in this run) and the app is running → ONE osascript per app on its own queue,
             timeout 4 s (a Jump never waits for it); the script first checks
             `if application id "…" is running` (never launches a closed app) and builds the TAB and line
             break with `character id 9` / `10` outside the `tell` (inside it `tab` is the app's class)
             → "tty<TAB>title" lines (iTerm2: a third column, the profile name) → TerminalTitleRules.parseTabs
             A host that did not answer is left alone for 60 s and its sessions keep their last names.
           → TerminalTitleRules.clean(raw, cwd, home, profile)   spinner glyphs dropped; shell / program /
             folder / profile-name titles dropped ("Default (codex)"); a bracketed version number at the end
             dropped; 60 characters
   model:  SessionAssembler copies StatusSnapshot.model to AgentSession.model (Claude Code only)
        │  SessionDetails(title, branch) per session key       DispatchQueue.main.async
        ▼
 AppModel.sessionDetails (published; emptied when the panel closes)
   MemoryViewModel.agentGroups  → GroupModel(title = name else folder, subtitle = "folder · tool · profile ·
                                  model · host · branch · age · MCP count", help = full text, jump)
   NowViewModel.row(for:)       → same title rule; subtitle gains the branch
   Jump icon (Memory tab agent rows) → MemoryViewModel.jump(toGroup:) → AppModel.jumpToSession(pid:)
```

Privacy and permission: titles are never written, logged or put in a notification. The reader never asks macOS for Automation: only a successful Jump or Open terminal (`TerminalLauncher.runAppleScript` → `markGranted`) unlocks it, and the unlock is not saved between runs.
