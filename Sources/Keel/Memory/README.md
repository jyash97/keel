# Memory (app side)

This folder is the **Memory tab** on screen, plus the store actions behind it: stopping processes
(SIGTERM, then Force quit), quitting apps, and reading and stopping Docker containers. It does not
decide what is left running, an agent, or quiet (the engine's words are "leftover" and "idle"): that is the engine in `Sources/KeelCore/Memory/`
(scan, report, leak detection, stopping), `Sources/KeelCore/Leftovers/` (leftovers and "idle for a
while") and `Sources/KeelCore/Docker/` (containers). Read those READMEs for the rules and the safety
model; this one explains how the results reach the glass.

**Flow:** how the data moves, step by step: [leftovers](../../../docs/flows/leftovers.md), [Quiet for a while](../../../docs/flows/idle.md), [Docker](../../../docs/flows/docker.md).

Written for a senior React/TypeScript developer who is new to Swift.

## What, why, how

**What the user sees** (second tab, "Memory"), top to bottom. Under the tab bar a line says what the tab is for:
"What is using your Mac's memory, and what agents left running." (`PanelTab.subtitle`, drawn by `TabSubtitle`
for the first 5 visits, then only as the tab's tooltip). A section with nothing to show is left out.

1. **State line**: "Memory", a plain word in its colour ("Fine", "Getting tight", "Very tight") and "62.1 of
   64 GB used". It is the `overview` scroll target (the Now tab's "grew ... in 10 min" line), with the leak
   cards right below.
2. **"Protect your Mac: pause agents when memory is tight · Turn on"**, only while that setting is Off
   (opens Settings > Memory, at "Pause agents when memory is").
3. **Leak cards**: "<agent> grew by 2.3 GB in about 11 minutes" (`LeakDetector.windowPhrase`) with the command to resume it.
4. **Left running by agents** ("Processes an agent or terminal started that are idle and no longer needed."):
   groups by origin, titled by the folder first ("dunder" over "Claude Code · 2 processes"; "Terminal" alone;
   `MemoryViewModel.originParts`), each expandable to process rows with a stop icon, a "Stop N processes · X"
   button, a calm note for ones left running recently. A process row is two lines: name, pill, size and stop icon,
   then one fact ("Quiet for 1h 36m · port 3000", or its kind without a port; `leftoverSummary`). The pill says
   "Left running" when it is idle (its own CPU, its port and everything it started quiet for the threshold; see
   the Leftovers README) and "Not quiet yet" otherwise. The quiet time is the tree's, so a wrapper whose dev
   server is busy shows no quiet time at all, never "Quiet for 2h" beside "Not quiet yet". Its own small
   **Details** (at the end of line 2) holds CPU and running time, "Dev server :3000 · Started by node", the plain
   reason ("Claude Code has closed · quiet for 1h 36m", "What started it has closed", "Nothing has used it for 3h 8m")
   and the command in monospace. VoiceOver reads every line on the row's first line (`ProcessRowModel.spokenLabel`),
   whether Details is open or not.
   **Left behind by Cursor** groups come first in this section (`MemoryViewModel+LeftBehind.swift`, KeelCore
   `LeftBehindRules`): one group per editor, id "editor:<host>", "49 Claude Code chats · quiet 12 h", one row per chat
   (folder, pill "Left behind" or "Quiet", size, "Cursor reloaded or closed its window · quiet 12 h", "Another copy of
   this chat took over · quiet 12 h", "A spare worker the extension never used · quiet 12 h" or "No activity
   for 12 h · may still be open in a tab"), a stop icon for the group and one per chat. Both open a confirm card
   ("Stop 12 Claude Code chats left behind by Cursor?") with one line per chat (size, folder, quiet time), calm when
   the editor let go of every chat and destructive-styled as soon as one may still be open; at the confirm only chats
   that are still left behind are stopped. These sessions are left out of "AI agents" and "Quiet for a while", and
   their memory moves from "AI agents" to "Left running" in the by-owner bar; the section's "can be freed" counts it.
   With Settings > Memory > "Stop chats editors left behind" on (off by default), the tick stops the certain ones by
   itself after 10 quiet minutes (`AppModel.autoStopLeftBehind`, no toast, no notification); one calm line under the
   groups says "Keel stopped 12 chats Cursor left behind · 2.4 GB freed" (`AppModel.leftBehindStopped`, memory only;
   the section stays up for it), and the line under the buttons says what is stopped without a confirm.
5. **Quiet for a while**: sessions and processes that did nothing for the threshold, one stop icon each.
6. **What's using memory**: ONE closed row (`DisclosureRow`; open or closed is `PanelUIState.memoryExplorerExpanded`,
   so it stays as left; `AppModel.showMemorySection("docker")` opens it first because Docker is inside).
   Open, it holds the explorer, built only while it is open:
   - the stacked by-owner bar (the 4 largest apps, AI agents, "Left running", everything else) with a legend
     in words; the kernel's technical caption sits behind a Details link;
   - **AI agents**: one expandable group per session with a Jump arrow (only when there is somewhere to jump to, KeelCore
     `JumpTargetRules`; its tooltip is `JumpText.help`; an editor chat reads "Claude Code in Cursor", and a session its
     app let go of says "detached" after the tool), a stop-everything icon, and the
     size with a word when large ("over 2 GB" amber, "over 4 GB" red). Its process rows read "CPU 4% · running
     1h 40m" on line 2, with "Started by …", a protection reason and the command under Details. A group title has
     the layout priority and is cut at its end, never in the middle; when it would be cut beside the small bar, the
     bar is left out (`ViewThatFits`) and the size keeps its column. The subtitle counts "connected tools"
     (what the engine calls MCP servers);
   - **AI apps** and **Other apps** (top 5): app groups with a Quit icon. The **Codex helper**
     group explains itself: a second line "Shared by 1 Codex session · 1 open thread", a third "Service
     321 MB · 3 dev servers 9.6 GB (idle 3 h) · 2 MCP servers 70 MB", the red tone and "over 4 GB" only
     for the service's own memory ("mostly dev servers" when the commands it started hold the memory), a
     text button "Stop 3 idle dev servers · 9.6 GB" (idle dev servers and stuck installs that a Codex tool
     call started; the two explanation lines sit under the header at full width, so nothing is cut at 380
     pt), and one row per command it started ("Dev server ·
     :3241", folder with `~`, "3.3 GB · 3 processes", "Started by Codex in dunder · Fix login") with its
     own stop icon. Quit is offered only for a real app with a main process (`QuitRules`);
   - **Docker**, only when a local engine runs: "Docker VM" row, then a row per container.

**Why.** Decisions that shape this side (from `docs/DECISIONS.md` and the code comments):

- *Stable order.* The overview legend and the app groups freeze their order when the panel first draws
  and keep it while this view model lives (one panel open); sizes change every refresh and groups
  swapping under the mouse would be unusable. A new open starts again from the biggest.
- *Every stop goes through a confirm card* that is one sentence with the count and the memory ("Stop 3
  processes using 1.2 GB?") and a Details list of exactly what will be stopped (open when it has 5 lines or
  fewer, behind a closed Details link above that; `ConfirmRequest.listDetails`). SIGTERM first; the
  survivors after 3 seconds get a separate "Force quit N" card. Nothing is stopped from a notification.
- *A colour is never the only signal.* Amber and red always come with a word. Rows that Keel will never
  stop show a lock, or a disabled stop icon with the tooltip "Protected: Keel will not stop this".
- *Docker is read-only and polite* (see `AppModel+Docker.swift` below): only while this tab is on
  screen, at most every 30 seconds, only if a container VM process already runs.
- *Quiet motion; every button has a full hit area and buttons are never nested.* Folds turn their chevron and fade
  in; stoppable rows fade and shrink out when they go (the view keys the animation on row ids, so an ordinary refresh
  never animates).

**How (tick to screen, click to action).**

```
AppModel (@Published) report, memory, leakAlerts, idleItems, docker, sessions, isStoppingProcesses
        |  ChangeForwarder (re-render on any change)
        v
MemoryViewModel  -- builds display values only --> OverviewModel, LeakCardModel, GroupModel,
        |        (+Rows, +Idle, +Docker)            ProcessRowModel, IdleRowModel, container rows
        v
MemoryView (SwiftUI, pure rendering) + MemoryGroups / IdleRowViews / DockerRowViews

click stop icon -> MemoryViewModel+Intents (requestStopProcess / requestGroupAction / requestCleanUpAll /
                   requestStopIdle / requestStopContainer / requestQuit)
                -> present(targets:notes:) builds a ConfirmRequest -> app.requestConfirm -> ConfirmCard
confirm         -> AppModel.stopTargets / stopContainer / quitApplication   (AppModel+Stop, +Docker)
```

Codex service group (`MemoryViewModel+Service`): `serviceHeader` (own memory, tone, breakdown line, bulk
label), `treeRows` (one `ServiceTreeRowModel` per command tree, from `usage.trees`), `requestStopTree` and
`requestStopIdleTrees`, which build a card with one line per tree (kind, port, folder, size, idle time,
started by). Answering the card calls `stopTreesNow`, which looks the trees up again in the CURRENT report
by id (a tree that ended, changed or became busy since the card opened is left alone and a toast says
so) and confirms through `AppModel.stopTargets`. A per-tree stop also names the protected processes that
keep running. "Started by" maps the tree's thread id through
`AppModel.codexThreadOwners` (thread id to session, filled from the rollout pairing on the work queue)
to the session's tab title, else folder · branch (`CodexStartedBy`). Trees that a running Codex call
waits for (its call id is pending, or its conversation has any pending call) are marked on the work queue
(`AppModel+Codex.attachServiceTreeFacts`), and only trees started by a Codex tool call are offered in bulk
(`CommandTreeRules.bulkTrees`).

`AppModel+Stop`: `stopTargets` keeps only what `StopPlan` allows, and sets `isStoppingProcesses`
(which disables the stop icons); on `actionQueue` it sends SIGTERM through `ProcessStopper`
(identity re-checked), waits 3 seconds without blocking the queue, then looks at who is still alive;
the toast says "Stopped 5 · freed 1.2 GB" (plus "N skipped (changed or protected)"), and survivors
become a `SurvivorCard` with "Force quit N", which re-verifies and sends SIGKILL, re-checking after
0.5 seconds. `requestQuit` picks the main process from `AppUsage.mainApps` (the one macOS lists for the
bundle identifier when it is one of the app's own executables, else the scan's choice). `quitApplication(_
request:)` asks that pid through the platform layer, which answers sent, not found or refused (each has its
own toast: "Couldn't find 1Password's main app to quit.", "1Password did not take the request to quit."),
and 5 seconds later looks again: a toast "1Password quit · freed 117 MB" (the listed processes that really
ended), or a `SurvivorCard` ("1Password is still running ...", "Force quit 1Password · 117 MB", "Leave it").
Each Quit has a token, so an older check never replaces the card of a newer one, nothing replaces another
app's card or a running stop, and every tick removes the card of an app that has quit. Force quit asks to
confirm, re-checks the main process (pid, start time, name; it refuses without one) and calls
`forceTerminate()` on that process only. Quitting Terminal or iTerm2 adds "Sessions running in it will
end." and lists the hosted sessions, in the Quit card and again in the Force quit card.

`AppModel+Docker`: `dockerInterestChanged` (called when the panel, the tab or Settings changes) says
whether Docker is wanted; `fetchDockerIfDue` runs at the end of each tick on `dockerQueue`, checks the
30 second gap and the VM process, calls `DockerService.fetch`, updates the idle clocks, and posts the
result; `applyDocker` keeps the old snapshot on a timeout and clears it when unavailable; `stopContainer`
runs `docker stop` after the confirm card and toasts "Stopped <name>. `docker start <name>` brings it
back."

In React terms: `MemoryViewModel` is a `useMemory()` hook (selectors and handlers, memoised by the
frozen orders), `MemoryRows` are the prop types, the views are dumb components, and the `AppModel+`
files are the thunks that talk to services and then toast.

## Files in reading order

| File | What it is |
| --- | --- |
| `MemoryWords.swift` | Plain-language words for display only: `plainKind` (maps the engine's labels, "MCP server" becomes "Connected tool"), `processes(_:)`, `connectedTools(_:)`, `quietFor(seconds:)` and the sentence about how a stop works (`stopMechanics`, last line of Details). The engine's own labels are unchanged because tests assert them. |
| `MemoryRows.swift` | The display structs, plain values with every string and tone already decided: `Swatch`, `OwnerSegmentModel`, `OverviewModel`, `GroupModel`, `ProcessRowModel`, the leftovers section, and so on. No SwiftUI. |
| `MemoryViewModel.swift` | The class: `overview` (frozen legend order), `leakCards`, `agentGroups` (subtitle parts: folder if named, kind, account (named as on the Now tab, `AppModel.claudeAccountName`: left out with one account), model, host, branch, age, MCP count), `aiAppGroups` / `otherAppGroups` (frozen order, the 5 biggest others), the Codex service line and help, `canQuit` (not a system path), `sizeTone` / `sizeFlag` (2 GB amber, 4 GB red, with words). The expanded set is stored in `PanelUIState`. |
| `MemoryViewModel+Rows.swift` | `memberRow`, `leftoverRow`, `leftovers` (the whole section) and `stopAllAction`. |
| `MemoryViewModel+Intents.swift` | The click handlers: `requestStopProcess`, `requestGroupAction`, `requestCleanUpAll`, `requestQuit`, `present(targets:notes:)` (builds the confirm card, with the notes about protected or changed processes), jump and show-terminal helpers. |
| `MemoryViewModel+Idle.swift` | `idleSection` and `requestStopIdle`. |
| `MemoryViewModel+LeftBehind.swift` | Editor chats left behind: `leftBehindGroups` (one `GroupModel` per editor), their rows, `requestStopLeftBehind` (the group's or one chat's confirm card), `leftBehindBytes` and `leftBehindStoppedNote` (the automatic stop's line). `listedAgents` (in `MemoryViewModel.swift`) leaves these sessions out of "AI agents". |
| `AppModel+LeftBehind.swift` | `LeftBehindWorkState` (busy marks, the `TranscriptClock`, the chats already stopped automatically; work queue only). `evaluateLeftBehind`, called by the tick (work queue): the busy marks, the transcripts' times (stat only, for idle chats with a known conversation), who Keel holds, who runs a subagent, the newest hook event of each session, then `LeftBehindRules.judge`; the result is `AppModel.leftBehind`. `autoStopLeftBehind` (opt-in): `LeftBehindAutoStop.select`, then the stopper on `actionQueue` (StopPlan, identity re-check, SIGTERM), 3 s later the ended chats go to `AppModel.leftBehindStopped`. `setStopLeftBehindAutomatically` for Settings. |
| `MemoryViewModel+Service.swift` | The Codex helper group: header breakdown, one row per command tree, the stop icon and the bulk stop, with their confirm cards. |
| `MemoryViewModel+Offers.swift` | The quiet "Protect your Mac" offer at the top (`pauseOffer`, `openPauseSettings`) and the Docker notes (`dockerNote`, `dockerNoteDetail`). |
| `MemoryViewModel+Docker.swift` | `dockerSection` (hidden, empty note, list, "as of" note when the reading is older than 90 seconds), the container rows and `requestStopContainer` (a destructive-styled card). |
| `MemoryView.swift` | The tab: the sections in the order above. Pure rendering. |
| `MemoryGroups.swift` | `GroupRowView`: owner dot, name, bar, size, Jump arrow, stop or quit icon; the Codex service group's two explanation lines (`serviceLines`, full width under the header) and the bulk text button (beside the toggle, never inside it) of the Codex service group. Constants for aligned columns (`nameIndent`, `actionSlot`, `jumpExtra`), shared with the other row files. |
| `ProcessRowViews.swift` | `ProcessRowView`: one process inside an expanded group (two lines: name, pill, size and the stop icon or a lock; then one fact), with its own small Details fold (CPU and running time, who started it, the reason, the command). Renders `ProcessRowModel`, which `MemoryViewModel+Rows.swift` builds. |
| `CommandTreeRowViews.swift` | `CommandTreeRowView`: one command the Codex service started (kind and port, "idle 3 h", folder, total, started by, "Possibly stuck ..."), opens into its process rows; its stop icon sits beside the toggle. |
| `IdleRowViews.swift` | `IdleRowView`: kind pill, name, memory, "idle 3 h" line, stop icon. |
| `DockerRowViews.swift` | `DockerVMRowView` and the container row: "Quiet" and "Folder gone" pills with the reason written underneath. |
| `AppModel+Stop.swift` | Stopping processes and Force quit, and Quit with its 5 second check, as described. |
| `AppModel+Docker.swift` | Reading Docker and stopping one container, as described. |

## Permissions, safety and privacy

- Stopping uses the user's own permissions only: `kill` on own processes, never root; identity (pid,
  start time, uid, name) is re-checked before every signal (KeelCore).
- Command lines shown on rows were redacted before they reached the app; nothing is saved.
- Docker: no network, three commands only (`ps`, `stats --no-stream`, and `stop` after a card). It
  never wakes a stopped engine.

## Performance and memory

- All the heavy work (scan, report) is done off the main thread in the tick. The view model derives
  values from the already built `ProcessReport`; groups beyond 50 members are only identity records.
- Docker readings: at most every 30 seconds, only while the Memory tab is on screen; the last result
  is kept and shown again on the next open.
- The frozen orders are small arrays of names, dropped when the panel closes.

## Limits and next steps

- Because the order freezes while the panel is open, a process that starts in the meantime is placed
  after the existing ones until the next open.
- The five "Other apps" and the four legend colours are fixed numbers.
- "idle 3 h" on a command tree is counted from when Keel first saw its processes (unless they are older
  than the threshold and have used almost no CPU), so it appears after Keel has watched for the threshold.
- Apple's Terminal lives under /System, so it gets no Quit button; iTerm2 does, with the sessions warning.
- Checks that need a Mac (Quit on an Electron app, a Codex dev server, Force quit, Docker in Resource Saver): [Manual tests](../../../docs/MANUAL_TESTS.md#memory-tab).

## Tests

The view model and the `AppModel` extensions are not unit tested (they need a live `AppModel` and
AppKit). The rules they use are, in KeelCore: `StopPlanTests`, `MemoryBreakdownTests`,
`ReportBuilderTests`, `ReportOrderTests`, `LeftoverEngineTests`, `IdleReportRulesTests`, `LeftBehindRulesTests`,
`LeftBehindEvidenceTests`, `LeftBehindAutoStopTests`, `DockerParserTests`, `DockerIdleTrackerTests`, `DockerServiceSafetyTests`.

```
swift test --filter StopPlanTests
swift test --filter MemoryBreakdownTests
swift test --filter IdleReportRulesTests
swift test --filter DockerServiceSafetyTests
```
