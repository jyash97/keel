# Flow: "Needs you" and questions

How a Claude Code or Codex session that waits for you (a permission, a question) becomes a row that says **Needs you**
and one notification. Rules: [KeelCore/Sessions](../../Sources/KeelCore/Sessions/README.md),
[KeelCore/Codex](../../Sources/KeelCore/Codex/README.md). Codex's side in detail: [codex-needs-you.md](codex-needs-you.md).
The permission requests Keel can answer itself: [ask.md](ask.md).

## Claude Code: what the hooks write

Connect adds `keel-hook.sh <Event>` to `SessionStart`, `UserPromptSubmit`, `PreToolUse` (matcher `AskUserQuestion`),
`PostToolUse` (matcher `*`), `Notification`, `Stop`, `SessionEnd` and `StopFailure`. A profile connected by an older Keel gets the missing
entries at launch (`AppModel.migrateIntegrationsThenRefreshScripts` -> `ClaudeIntegration.refreshHooks` ->
`ClaudeSettingsEditor.addingMissingHooks`: Connected profiles only, Keel's own groups only, no new backup).

```
Claude event -> keel-hook.sh <Event>   (hook JSON on stdin; prints nothing; exit 0)
  writes Keel/events/<session id>.json:
    {"t":N,"event":"X","tool":"<tool name or empty>","q":<question time or 0>,"cfg":..,"pid":..,"gpid":..,
     "payload":{"session_id","cwd","message","notification_type"}}
  PreToolUse / PostToolUse   tool = tool_name (letters, digits, _ . - only)
  Notification               message (300 characters at most) and notification_type (a-z and _ only)
    auth_success, agent_completed, plugin_notification -> not written (news)
    the previous file says PreToolUse AskUserQuestion, or a Notification with q -> q = that question's time
      (not for idle_prompt, elicitation_response, elicitation_complete, quota_auto_resume_*: they end it)
  StopFailure                the turn ended on an API error: the script reads the error word and text in memory and writes ONE
                             word in "fail" (limit-session, limit-weekly, limit-spend, limit, billing or other), never the text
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

## Delivery: from `notify` to a banner on screen

Every notification Keel sends (not only "needs you") takes this one path, in `App/Notifier.swift`:

```
AppModel                 platform.notify(id: "needs:<pid>:<start>", title, body, cooldown 0)
Notifier.notify          no app bundle (swift run) -> nothing (logged once at launch)
                         cooldown per id (`lastSent`; 0 for needs you: the per-event key is the limiter)
Notifier.post            identifier = "<id>#e<serial>"  (NotificationIds.fresh: a new one for EVERY event)
                         NotificationUrgency.forId(id):
                           needs:, ask:, stuck:, test:, pressure-critical -> .timeSensitive, sound, relevance 1
                           everything else                                -> .active, no sound, relevance 0.5
                         latest[id] = identifier
Notifier.deliver         getNotificationSettings
                           not asked yet -> requestAuthorization (one question; other banners wait for the same
                                            answer) -> yes: add / no: logged, dropped
                           off           -> logged ("notifications are off for Keel"), dropped
                           style None    -> logged, added (it reaches Notification Center without a banner)
Notifier.add (main)      still latest[id]? (not removed by remove(id:), no newer event meanwhile) -> center.add
                           error -> os_log error (domain, code, text); a time-sensitive request is tried once
                                    more as .active; the Settings test shows macOS's words
                           ok    -> onShown(id) (usage stats), then the older banners of the same id are taken
                                    out of Notification Center (NotificationIds.stale)
willPresent              [.banner, .sound, .list]: shown even while Keel's panel is open
click                    the identifier without "#e<serial>" (NotificationIds.base) -> onOpen / onAnswerAsk / ...
```

Why a fresh identifier per event: macOS swaps a delivered notification whose identifier is reused in place, often
without a new banner. "needs:<pid>:<start>" is the same for every prompt of one session, so the second prompt could
arrive silently. Everything Keel does with ids (cooldowns, clicks, `remove(id:)`, usage stats) uses the base id.

**Focus.** Time-sensitive notifications can break through a Focus that allows them, but only for an app signed with
the `com.apple.developer.usernotifications.time-sensitive` entitlement, which needs a provisioning profile. Keel's
builds (ad hoc from `run-dev.sh`, Developer ID from `build-app.sh` with `SIGN_IDENTITY`) carry no profile, so macOS
delivers them as active: a Focus that does not allow Keel holds "needs you" back until it ends. Allowing Keel in that
Focus (System Settings > Focus > the Focus > Allowed Apps) lets it through. See `Resources/Keel.entitlements`.

**The log.** `log stream --predicate 'subsystem == "app.keel.mac" && category == "notifications"'` shows every
notification that was not added and why (the kind, such as `needs`, never its text, folder or pid).

**Status and test.** Settings > Alerts and prompts shows what macOS says (on, off, banners off, not asked yet) with
Open System Settings or Allow, read when Keel starts, when the panel or Settings opens, when Keel becomes the active
app and after a permission answer. When notifications are on, the status row itself has a **Send test** button; while
the status needs a fix (or is unknown) the test is its own row, **Send a test notification**, and the fix is the status
row's button. The test posts "Keel test: notifications work" through the same path (time-sensitive like "needs you")
and says "Sent. If you didn't see it, check Focus or Notification settings." or macOS's error.

## What can go wrong

| What | What happens |
| --- | --- |
| A profile connected before the question entry existed | The entry is added at the next launch of Keel. Until then, a question is seen only through Claude's Notification (about 6 s later, only while you are not typing), as a plain "needs you". |
| Claude asks in plain text and ends its turn | That is a finished turn, not a question Keel can see: turn on "Tell me when an agent finishes". |
| You press Esc on a question | The row says Needs you until Claude's idle prompt (about a minute) or your next message. No second banner. |
| A limit pause stops Claude exactly at a question | The question entry has already written "question"; the pause notification says what happened. |
| Two prompts in one session | Each is its own event and its own banner (a fresh identifier each time, so macOS shows it); the earlier one leaves Notification Center. |
| Notifications are off for Keel, or its style is None | Nothing on screen (or only in Notification Center). Settings > Alerts and prompts says so, with Open System Settings; the log says "Not sent (needs)". |
| A Focus is on | Held back unless the Focus allows Keel (time-sensitive needs an entitlement Keel's builds do not have, see above). |
| Never asked yet (skipped the setup's goal) | The first notification asks macOS; that banner is added after Allow, not before. |
| "Answer permission prompts in Keel" is switched off while a request waits | The request's banner is taken away. The "needs you" held for that prompt is kept and goes out on the next tick (`sendNotifications` treats it as released while the setting is off). |

A subagent that makes no progress is a different case: see [subagent-stuck.md](subagent-stuck.md). A session that waits for you is never reported as having a stuck subagent.
