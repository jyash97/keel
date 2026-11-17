# Flow: "Needs you" and questions

How a Claude Code or Codex session that waits for you (a permission, a question) becomes a row that says **Needs you**
and one notification. Rules: [KeelCore/Sessions](../../Sources/KeelCore/Sessions/README.md),
[KeelCore/Codex](../../Sources/KeelCore/Codex/README.md). Codex's side in detail: [codex-needs-you.md](codex-needs-you.md).
The permission requests Keel can answer itself: [ask.md](ask.md).

## Claude Code: what the hooks write

Connect adds `keel-hook.sh <Event>` to `SessionStart`, `UserPromptSubmit`, `PreToolUse` (matcher `AskUserQuestion`),
`PostToolUse` (matcher `*`), `Notification`, `Stop` and `SessionEnd`. A profile connected by an older Keel gets the missing
entries at launch (`AppModel.migrateIntegrationsThenRefreshScripts` -> `ClaudeIntegration.refreshHooks` ->
`ClaudeSettingsEditor.addingMissingHooks`: Connected profiles only, Keel's own groups only, no new backup).

```
Claude event -> keel-hook.sh <Event>   (hook JSON on stdin; prints nothing; exit 0)
  writes Keel/events/<session id>.json:
    {"t":N,"event":"X","tool":"<tool name or empty>","q":<question time or 0>,"cfg":..,"pid":..,"gpid":..,
     "payload":{"session_id","cwd","message","notification_type"}}
  PreToolUse / PostToolUse   tool = tool_name (letters, digits, _ . - only)
  Notification               message (300 characters at most) and notification_type (a-z and _ only)
    auth_success, agent_completed, plugin_notification, quota_auto_resume_disabled -> not written (news)
    the previous file says PreToolUse AskUserQuestion, or a Notification with q -> q = that question's time
      (not for idle_prompt, elicitation_response, elicitation_complete, quota_auto_resume_fired: they end it)
  Never written: your prompt, the question's text and options, a tool's input or output.
```

## A question, step by step

```
Claude calls AskUserQuestion
  PreToolUse hooks          keel-hook.sh: {"event":"PreToolUse","tool":"AskUserQuestion","q":0}
                            (keel-guard.sh too, when Session limits is on)
  PermissionRequest hook    keel-ask.sh, when "Answer permission prompts" is on: exits at once for AskUserQuestion
  the question shows        Claude Code 2.1: after ~6 s without typing a Notification, permission_prompt,
                            "Claude needs your permission" -> keel-hook.sh: {"event":"Notification","q":<question t>}
  you answer                PostToolUse AskUserQuestion -> Working
  you press Esc             no hook; about a minute later idle_prompt -> Idle (q is not carried)

Keel tick (2 s with the panel open, 15 s closed)
  ClaudeIntegration.readState -> HookEventParser (toolName, questionSince)
  SessionAssembler -> SessionStateResolver.resolveDetailed
    isQuestion(event)       -> .needsYou(text), since = the question's time (the same for the Notification after it)
                               text = the notification's message on one line, unless it says nothing
                               ("needs your permission", "waiting for your input") -> "Asking you a question"
                               never turned into Working by CPU or a new process (the answer fires PostToolUse)
    session.asksQuestion = true
  AppModel.sendNotifications
    AgentNoticeRules.shouldAnnounceNeedsYou: needsYouKey "at:<question time>" not announced yet -> announce
    AskRules.suppressesNeedsYou(..., isQuestion: true) is false: a question is never held back
    banner id "needs:<pid>:<start>"   title "Claude Code in orbit is asking you a question"
                                      body  the one-line message, or "It is waiting for your answer."
```

## A permission prompt

```
Notification permission_prompt (or elicitation_dialog, elicitation_url_dialog, agent_needs_input,
quota_auto_resume_stale, an unknown kind) -> .needsYou(message), since = event time
  approved? (SessionAssembler.toolStartedAfterPrompt) a process of the session, other than an MCP server or
  Keel's own scripts, started 2 s or more after the prompt, or a turn CPU sample whose whole window (17 s) lies
  after it -> Working until PostToolUse
banner "orbit needs you" over the message
"Answer permission prompts in Keel" on and a request of this session waits -> the banner is held
  (AskRuntime.heldNeeds); it goes out if that request runs out its 2 minutes unanswered while the same prompt
  still waits (AskRules.sendsHeldNeedsYou); an answer in Keel or in the terminal drops it
```

## Codex

Codex has no hooks for this; its rollout log has the tool call. `request_user_input` without an output for 3 s ->
Needs you "Waiting for your answer", `asksQuestion` -> "Codex in orbit is asking you a question" (one per call id).
`request_permissions` and `request_plugin_install` -> the same Needs you, titled "orbit needs you".

## What can go wrong

| What | What happens |
| --- | --- |
| A profile connected before the question entry existed | The entry is added at the next launch of Keel. Until then, a question is seen only through Claude's Notification (about 6 s later, only while you are not typing), as a plain "needs you". |
| Claude asks in plain text and ends its turn | That is a finished turn, not a question Keel can see: turn on "Tell me when an agent finishes". |
| You press Esc on a question | The row says Needs you until Claude's idle prompt (about a minute) or your next message. No second banner. |
| A limit pause stops Claude exactly at a question | The question entry has already written "question"; the pause notification says what happened. |
| Two prompts in one session | Each is its own event and its own banner; a later one replaces the earlier banner (same id). |
