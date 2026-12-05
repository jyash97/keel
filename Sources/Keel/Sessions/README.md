# Sessions (app side)

This folder is the part of the app that makes agent session rows **recognisable**, keeps
**Codex** sessions honest and says when a **subagent** may be stuck. It has three files, all extensions of `AppModel`:

- `AppModel+Details.swift`: the tab title and the git branch of each session.
- `AppModel+Codex.swift`: what each Codex session is doing, worked out from its rollout log. It also records each certain conversation's thread id, token total and cumulative usage (`workCodexConversations`) for Session limits budgets and the token-burn weight, and when its rollout last changed (`workCodexRolloutTimes`) for usage credits and token burn (`Usage/AppModel+Spend.swift`).
- `AppModel+Subagents.swift`: the subagents of each session, which ones may be stuck (`SubagentRules`), and one notification per stuck episode.

The rules and readers they call are in `Sources/KeelCore/Sessions/` (statuses, scripts, Connect Claude
Code, git branch reading, title cleaning) and `Sources/KeelCore/Codex/` (the Codex rules). The tick
that calls them, and the notifications built from their results, are in `Sources/Keel/Store/`. The
rows are drawn by `Sources/Keel/Now/`.

**Flow:** how the data moves, step by step: [session details](../../../docs/flows/session-details.md), [Codex "Needs you"](../../../docs/flows/codex-needs-you.md).

Written for a senior React/TypeScript developer who is new to Swift.

## What, why, how

**What the user sees.**

- *Details* (panel open only): the first line of a session row shows the name of its terminal tab
  ("Fix login redirect") when Terminal or iTerm2 hosts it, and the line under it shows the git
  branch (`feat/login`). Without a tab title the first line is the folder name.
- *Codex status*: a Codex session shows Working, "Finished · your turn", or Needs you with the exact
  wording ("Waiting for approval to run a command") instead of looking idle because it uses no CPU.

**Why.** Two sessions in one folder look the same, and Codex has no hooks. Decisions:

- *Only while the panel is open.* When the panel closes, titles are dropped from memory and nothing
  is read until it opens again. The branch is a file read, the title is an AppleScript; neither is
  worth doing when nobody looks.
- *The title refresh can never raise a macOS prompt.* The platform layer refuses to ask Terminal or
  iTerm2 for tab titles unless a Jump or "Open terminal" already obtained the Automation permission.
  A host that did not answer is left alone for 60 seconds, and the titles it gave before stay.
- *A tab title may hold anything the user or the agent typed.* It is cleaned (`TerminalTitleRules`),
  kept in memory, shown in the panel, and never saved, logged or put in a notification.
- *A guess never becomes "Needs you".* The Codex code only reports Needs you from facts (see the
  KeelCore Codex README); a pairing that is a guess, or a command that cannot be identified, gives a
  calm Working line and no notification.
- *Prompts and outputs stay in the log.* The Codex reader keeps five short fields per line; the
  probe keeps two environment values per process.

**How.**

```
Details (work queue, every tick; only when detailsWatching)
  tick -> updateSessionDetails(sessions, now)
     prune tabTitles, sessionTtys, gitBranches to live sessions
     every 15 s and not already running: startTitleRead
        for each session hosted in Terminal or iTerm2: tty = TerminalLocator.tty(pid)   (cached)
        hosts not in back-off -> platform.terminalTabTitles(host)   one AppleScript per host, at most 2
            -> [tty: TerminalTab]  (nil = failed: back off 60 s)
        finishTitleRead: clean each title (TerminalTitleRules.clean); hosts that did not answer keep
                          their old titles
     publishDetails: branch = GitBranchReader.branch(forCwd:) (30 s cache); SessionDetails(title, branch)
        -> DispatchQueue.main.async: sessionDetails (@Published, only if changed, [] if panel closed)
  panel opens/closes (main) -> detailsPanelOpened/Closed hop to the work queue and reset the state

Codex (work queue, every tick)
  codexTurnVerdicts(agents, services, now) -> [sessionKey: CodexVerdict]
     1. own rollout file (the session's own process holds it)             CodexRolloutReader
     2. the background service's open files, every 30 s / on demand       CodexServiceIndex
     3. pair sessions and conversations, by service home                  CodexThreadMatcher
     4. per session: read the log -> CodexRolloutRead; skip a file that does not cover this process
     5. if a call that could be an approval waits: is its command running?  CodexCommandProbe + Rules
     6. CodexTurnRules.evaluate(...) -> verdict (or none: the CPU rule decides)
  verdicts go to SessionAssembler.assemble, which overrides status, note and tokens
  also recorded for the Memory tab's Codex service group: workThreadOwners (thread id -> session key,
     published as codexThreadOwners), workPendingCalls (tool calls with no output yet) and workBusyThreads
     (conversations that have such a call, for a `write_stdin`-polled command with another call id); then
     attachServiceTreeFacts reads CODEX_THREAD_ID / CODEX_TOOL_CALL_ID / folder of each command tree's root
     (CodexCommandProbe, the roots are kept in its cache through `keepProbed`) and marks the trees a
     running call waits for (CommandTreeRules.applyFacts; `factsRead` records that the environment was read)
  prune: rollout caches, assignments, probe cache for sessions and processes that are gone
```

In React terms: `AppModel+Details` is a polling hook (`useTabTitles()`) with its own back-off and
a cleanup on unmount (panel closed); `AppModel+Codex` is a derived-state function `deriveCodexStatus`
that `assemble` merges into the session list, with all the memoisation kept in `AppModel` fields.

## Files in reading order

| File | What it is |
| --- | --- |
| `AppModel+Details.swift` | Constants (`titleRefreshSeconds` 15, `titleBackoffSeconds` 60, hosts Terminal and iTerm2), `detailsPanelOpened` / `detailsPanelClosed`, `updateSessionDetails` (each tick), `startTitleRead` / `readTitles` / `finishTitleRead` (hosts one after the other, at most two), `publishDetails` (builds `SessionDetails` per session key and publishes on the main thread). |
| `AppModel+Codex.swift` | `codexTurnVerdicts` (the six steps above, comments explain the two ways a session reaches its log), the background service's command trees for the Memory tab (`serviceTreeRootKeys`, `attachServiceTreeFacts`, `serviceQuietProcesses`, `serviceTreeIds`) and the private `codexRequest`. State it keeps is declared in `AppModel`: `codexRollouts`, `codexServiceIndex`, `codexCommandProbe`, `codexAssignments`, `codexIndexAsked`, `codexServiceThreadCounts`. |
| `AppModel+Subagents.swift` | "Tell me when a subagent may be stuck": `evaluateSubagents` (work queue, from the tick: notices a sleep the wake notification has not reported yet, notes who Keel holds, reads `subagents/`, applies `SubagentRules`; the memory pause and frozen commands hold every session, a limit pause only the sessions it applies to), `applySubagents` (main, from `apply`: `subagents`, `SubagentEpisodes`, the `stuck:` notification), `noteWakeForSubagents` (from `macDidWake`: time asleep is not silence) and `subagentReports(forSessionKey:)`. State: `subagents`, `subagentEpisodes` (main), `workSubagentClock` (work queue, a `SubagentClock`: the last wake and when each session was last held, so time asleep or held is not silence), `subagentFiles`. |

Related, elsewhere: `App/TerminalTitleReader.swift` (the AppleScript), `App/TerminalLauncher.swift`
(Jump and `automationGranted`), `Store/AppModel+Actions.swift` (`jumpToSession(pid:)`),
`KeelCore/Sessions/TerminalLocator.swift`.

## Permissions, safety and privacy

- Terminal and iTerm2 tab titles need the Automation permission, obtained only by a Jump or Open
  terminal click, never by this folder.
- The branch comes from `.git/HEAD`, not from a git process, and is not saved.
- Rollout lines and environment variables are handled as the KeelCore Codex README describes; nothing
  is stored, logged or sent.

## Performance and memory

- Titles: at most one read per 15 seconds, and only if a session is hosted in Terminal or iTerm2.
  The maps (`tabTitles`, `sessionTtys`) are filtered to live sessions every tick and emptied when the
  panel closes.
- Codex: files are read only when they changed (64 KB tail); the service's open files every 30 s;
  environment reads at most 64 new processes per tick and only while a call that could be an approval
  waits.
- All of it runs on the work queue; only the final assignment of `sessionDetails` is on the main thread.

## Limits and next steps

- Only Terminal and iTerm2 give tab titles. Other hosts (Cursor, Warp, Ghostty ...) show the folder.
- Two Codex sessions in one folder with the background service cannot always be told apart after `/new`.
- Checks that need a Mac (tab names, the branch, a Codex approval): [Manual tests](../../../docs/MANUAL_TESTS.md#claude-code-sessions-and-connect) and [Manual tests](../../../docs/MANUAL_TESTS.md#codex-sessions).

## Tests

The extensions need a live `AppModel` and have no unit tests. The pieces they call do: see
`Sources/KeelCore/Sessions/README.md` (`TerminalTitleCleaningTests`, `GitBranchReaderTests`,
`SessionLabelTests`) and `Sources/KeelCore/Codex/README.md` (`CodexTurnRulesTests`,
`CodexThreadMatcherTests`, `CodexVerdictAssemblyTests`).

```
swift test --filter TerminalTitleCleaningTests
swift test --filter CodexTurnRulesTests
```
