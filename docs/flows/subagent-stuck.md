# Flow: "A subagent may be stuck"

From a hook that a subagent runs to a line on a Now-tab row, a menu bar colour and one notification. Read
[needs-you.md](needs-you.md) first: this flow reuses its pieces (hooks that call a small script, a folder of tiny
files, the work-queue tick, one banner per event, the jump to a terminal).

```
Claude Code / Codex           keel-subagent.sh                  Keel (work queue)                 Keel (main)
SubagentStart / SubagentStop  one file per subagent in          tick -> evaluateSubagents         apply -> applySubagents
PreToolUse / PostToolUse      subagents/<session>.<agent>.json    SubagentFiles.read                subagents (Now rows, menu bar)
PostToolUseFailure
(only events with an agent_id                                     SubagentRules.reports             SubagentEpisodes.step
 do anything)                                                                                       platform.notify("stuck:...")
```

## 1. Capture (the hook script)

`keel-subagent.sh <claude|codex> <event>` (`KeelScripts.subagentScript`, written to `Keel/bin` by Connect, the launch
refresh and the Codex guard or ask switches). Timeout 5 s.

- It reads stdin once and leaves at once (a single `case` on the raw text, about 3 ms) unless the text has `"agent_id"`.
  Only a subagent's events have one; every tool call of the main session leaves here.
- `SubagentStart` creates `<session id>.<agent id>.json`; `SubagentStop` deletes it. `PreToolUse` writes the tool's
  name, its `tool_use_id`, the start time and (Bash only) the first 80 characters of the command; `PostToolUse` and
  `PostToolUseFailure` (a tool that failed) clear them when the id matches. A tool event never creates a file, so a late event after the stop leaves nothing.
- One line of JSON, written to a temp file and moved into place. Fields: parent session id, agent id, type, folder, the
  path of the subagent's own log, the script's parent and grandparent pids, start, last event, tool, id, start of
  tool, command. Never a prompt, a tool output, the model's reply or any transcript text.
- The hook entries are `SubagentHookEditor` (pure): Claude Code gets `SubagentStart`, `SubagentStop`, `PreToolUse`,
  `PostToolUse` and `PostToolUseFailure` (matcher `*`), each in its own group; Codex gets `SubagentStart` and `SubagentStop` only, and only
  in a `hooks.json` Keel already manages (it has Keel's guard or ask entry). Connect adds them, Disconnect removes
  them, the launch refresh (`ClaudeIntegration.refreshHooks`, `CodexHooksFile.syncSubagent`) adds them to profiles
  and folders connected by an older Keel (no new backup, so a `hooks.json` Keel made is still deleted when emptied).

## 2. Read and judge (work queue, every tick)

`AppModel.tick` calls `evaluateSubagents` (`Sessions/AppModel+Subagents.swift`):

1. `SubagentFiles.read` lists the folder, parses each file (`SubagentParser`), deletes the ones that are done (parent
   process gone, last event older than 24 h, not a state file) and stats each subagent's own log once, for its
   modification time. The log is never opened.
2. `SubagentRules.reports` ties each subagent to its parent session (the pid in the session's process tree, else the
   conversation id of a session process that was already running when the subagent started, so a resumed
   conversation never inherits a left-over file) and gives it a verdict.

Progress is `max(last hook event, log modification time, last wake, last hold of the parent session)`; time asleep or
held never counts (nor towards a tool's age). `SubagentClock` (kept on the work queue) holds those times:

- **Wake.** `macDidWake` -> `noteWakeForSubagents`, and the tick itself: before judging, it reads the wall clock and
  the system uptime together; when the wall clock moved more than 30 s further than the uptime since the last tick
  (the uptime stands still while the Mac sleeps), it counts as a wake at that moment. The tick that was due before
  the sleep can run before the wake notification arrives; without this it would count the whole sleep as silence.
- **Holds.** The memory pause and frozen commands hold every session. A limit pause holds only the sessions it
  applies to (`SubagentRules.limitHeldSessionKeys`: its Claude profile or Codex folder, or its own conversation, by
  `SessionLimitRules.pause(for:in:)`), so a weekly pause on one account, which can last days, never stops the
  judgement of the subagents of another. Each held session's last held tick is kept per session key.

| Rule | Condition | Verdict |
| --- | --- | --- |
| (a) | no tool running and no progress for longer than the setting (5, 10, 20 or 30 min, default 10) | may be stuck |
| (b) | a Bash command running for more than 12 minutes | may be stuck |
| (c) | any other tool running for more than 35 minutes | may be stuck |
| held | the parent waits for the person (permission prompt or question), Keel holds the parent session (the memory pause or frozen commands hold all; a limit pause only the sessions it applies to), or, for rule (a) only, the parent's turn has ended (Idle from a Stop or idle hook event, or a finished Codex turn; an Idle that only comes from a quiet CPU does not count, since a parent waiting for a hung subagent looks just like that) | not judged |

## 3. Show and announce (main thread, in `apply`)

`applySubagents` assigns `subagents` (key `SessionActivity.key`), then `SubagentEpisodes.step` picks what to announce:
an episode is announced once, and again only after the subagent made REAL progress (a hook event, its log changing, a
new tool call: `SubagentActivity.lastRealProgress`) and then stalled again. A held tick keeps an announced episode
announced, and so does a wake or the end of a hold: they make the subagent look working for a while (the time does not
count), but they are not progress, so a subagent that stays hung is announced once, not after every wake or memory
hold. With **Tell me when a subagent may be stuck**
off nothing is announced and nothing is recorded, so turning it on announces what is stuck at that moment.

- Notification: id `stuck:<pid>:<startSec>:<agentId>` (time-sensitive, `NotificationUrgency`), title "A subagent may
  be stuck", body "general-purpose in api · no progress for 14 min · running `pnpm test --watch`" (the command is
  masked by `LibraryRedaction.maskTokens`). The global notifications state is the Notifier's (off: logged and dropped).
- A click goes through `openFromNotification` like `needs:`: the session's terminal, else the Now tab.
- Now tab: the session row gets "2 subagents working" or, in the warning tone, "1 subagent may be stuck · 14 min". The
  row's tooltip (and the session's tooltip on the Memory tab) lists each subagent: type, running for, last step N min
  ago, current tool.
- Menu bar: `updateMenuBar` goes to `.warning` while any subagent may be stuck, whatever the switch says.

## Known limits

See [KNOWN_LIMITS.md](../KNOWN_LIMITS.md). The main ones: a tool the person cancels sends no end event and reads as
still running until the subagent's next tool call; a subagent cut off with Esc whose stop never came can be reported
once; Codex detection is start, stop and the log's last change only; an older
Claude Code may not know the subagent event names; a limit pause on an account holds the stuck alerts of that
account's sessions for as long as it lasts.
