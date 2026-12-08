# Flow: answering permission prompts in Keel

"Answer permission prompts in Keel" (Settings > Alerts and prompts, off by default) lets you Allow or Deny what Claude Code
or Codex asks to run, from the Now tab or from a notification. This file follows one request from the agent to the
answer. Rules: [KeelCore/Ask](../../Sources/KeelCore/Ask/README.md). App side: [Keel/Ask](../../Sources/Keel/Ask/README.md).

## Turning it on

```
Settings switch -> AppModel.requestAnswerPrompts(on: true)
   no Connected Claude Code profile and no Codex folder -> toast "Turn on Show limits and status ... first"
   else confirm card (every file, backups, the Codex /hooks step) -> turnOnAsk
turnOnAsk (main)   config.answerPromptsInKeel = true; feature_toggled(answer_prompts)
                   askQueue: active = true, first heartbeat, watcher on Keel/ask
                   reconcileAsk -> actionQueue: install keel-ask.sh, then per Connected profile
                   ClaudeIntegration.addAsk (settings.json) and per Codex folder CodexHooksFile.addAsk (hooks.json)
```

The entry is the same for both agents (only the tool word and Codex's `statusMessage` differ):

```json
{"hooks":{"PermissionRequest":[{"hooks":[{"type":"command",
  "command":"\"<Application Support>/Keel/bin/keel-ask.sh\" claude PermissionRequest","timeout":150}]}]}}
```

Codex adds `"statusMessage":"Keel"` and runs it only after you trust it with `/hooks`. The timeout is the script's wait
(120 s) plus 30. No `matcher`, so it runs for every permission prompt. The edit keeps every other hook, saves
`.keel-backup` once and writes nothing when the entry is already current. Turning it off removes only entries that run
`keel-ask.sh`, deletes the `ask` folder and the heartbeat.

## One request

```
agent wants permission -> PermissionRequest hook -> keel-ask.sh <claude|codex> PermissionRequest
  1. reads stdin once. Does nothing (prints nothing, exit 0) when KEEL_ASK_OFF=1, when Keel has no fresh heartbeat
     (Keel/ask/.alive: unix seconds + Keel's pid, younger than 45 s, and the pid exists), or for AskUserQuestion.
  2. writes Keel/ask/<id>.json (temp file, then rename): time, tool, the script's parent pids, cap, the hook's JSON.
  3. polls every 0.5 s for <id>.answer, for 120 s at most (30 s for Codex and for a Claude subagent, whose own prompt
     waits for this hook), and while the heartbeat stays fresh.
Keel (askQueue)     DispatchSource on the folder (and the heartbeat on every tick) -> AskFolder.readRequests
                    -> main: applyAsk
applyAsk (main)     AskRules.live (younger than cap + 5 s, a pid still exists) -> AskRules.pending (session by pid,
                    then conversation id, then the only session in that folder) -> askRequests (Now tab)
                    new ones: notification "<agent> in <folder> wants to run" + ask_shown;
                    gone ones: banner removed + ask_answered(timeout or terminal)
                    the session's plain "needs you" banner is held while a request is waiting
                    (AskRuntime.heldNeeds); a request that ran out unanswered (timeout) releases it, so it
                    goes out if the same prompt still waits (AskRules.sendsHeldNeedsYou). A question
                    (AskUserQuestion, request_user_input) is never held: Keel never shows it as a request
```

## The answer

```
Allow / Deny / Answer in terminal (Now tab)  or  Allow / Deny on the notification (AppDelegate -> answerAsk)
answerAsk (main)    row and banner go at once; ask_answered(answer, where, seconds range)
                    Allow is refused unless Keel is showing that request and can show ALL of it
                    (AskRules.mayAllow / canAllowInKeel: not cut at 300 characters, at most 8 lines, no hidden
                    characters), and from a banner unless the whole command is in the banner (at most 120
                    characters, one line). The row and the notification offer no Allow in those cases either.
askQueue            write <id>.answer (0600, temp + rename, only inside Keel/ask), then delete <id>.json
keel-ask.sh         allow -> prints {"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}
                    deny  -> same with {"behavior":"deny","message":"Denied in Keel."}
                    terminal, anything else, or no answer by the cap -> prints nothing; exit 0
                    a trap deletes its own files on every exit
```

"Answer in terminal" writes `terminal` and then uses the same Jump as a session row. An empty output with exit 0 is how
the agent shows its own permission dialog.

## What can go wrong

| What | What happens |
| --- | --- |
| Keel is not running, or quits | No fresh heartbeat: the script prints nothing at once (or within 45 s if Keel stops while it waits). The agent asks in its terminal. |
| Nobody answers | After the cap (2 minutes; 30 s for Codex and a Claude subagent) the script prints nothing: the terminal asks. Keel drops the request after cap + 5 s. |
| Answered in the terminal or the editor | Claude Code only: once that session's turn ends after the request (Idle from a Stop), Keel hides the request (`AskRules.answeredElsewhere`). |
| The answer file cannot be written | A toast says so; the script stops at once (its request is gone) and the agent asks in the terminal. |
| The agent was stopped, or you answered in the terminal | The request file goes with the script; Keel removes the row and the banner. |
| Nobody answers, and the terminal's own prompt was already showing | Keel's banner goes with the request; the session's "needs you" banner, held until then, is sent now. |
| The agent asks a question (AskUserQuestion) | `keel-ask.sh` exits at once; the question gets its own banner, "... is asking you a question" ([needs-you.md](needs-you.md)). |
| A command is over 120 characters or has several lines | The notification has Deny only and a line "Review it in Keel to allow it." Allow is in the panel, which shows the whole command, every line of it. |
| A command is longer than Keel shows (over 300 characters, or more than 8 lines) | Keel shows the start of it (a cut command ends in an ellipsis) and never offers Allow: the row has "This command is longer than Keel shows. Answer it in the terminal to read all of it." with Deny and Answer in terminal only; the notification has Deny only and the same line. |
| A command (or a path, host or query) has characters that do not show on screen: control characters such as the escape of an ANSI colour code or a carriage return, zero-width characters, text-direction characters such as U+202E, a byte order mark, spaces other than the plain one | Nothing is dropped silently: each is shown as a marker such as `<U+202E>`, Allow is never offered, and the row and the notification say "This command has hidden characters, shown as <U+…>. Answer it in the terminal." (An emoji with a variation selector counts too: the safe side.) |
