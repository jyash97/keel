# Flows: how each feature works

Each file follows one piece of data from where it starts to the screen: which queue it runs on, which function
calls which, what is throttled, what is saved. They were written for people who want to change a feature by
themselves. Read [ARCHITECTURE.md](../ARCHITECTURE.md) first, then the flow, then the feature README.

| Flow | What it follows | Feature READMEs |
| --- | --- | --- |
| [tick.md](tick.md) | The timer, everything one tick reads, `apply`, and every queue | [Store](../../Sources/Keel/Store/README.md), [Memory](../../Sources/KeelCore/Memory/README.md) |
| [usage-limits.md](usage-limits.md) | Claude's status line and Codex's log to the account cards, the menu bar, early-reset notices and the daily chart | [Usage (engine)](../../Sources/KeelCore/Usage/README.md), [Usage (screen)](../../Sources/Keel/Usage/README.md) |
| [leftovers.md](leftovers.md) | Process scan to "Left running by agents", and stopping | [Leftovers](../../Sources/KeelCore/Leftovers/README.md), [Memory screen](../../Sources/Keel/Memory/README.md) |
| [idle.md](idle.md) | "Quiet for a while" and its batched notification | [Leftovers](../../Sources/KeelCore/Leftovers/README.md), [Memory screen](../../Sources/Keel/Memory/README.md) |
| [docker.md](docker.md) | The Docker section, read only | [Docker](../../Sources/KeelCore/Docker/README.md) |
| [needs-you.md](needs-you.md) | Claude Code hooks and Codex to "Needs you", questions ("is asking you a question") and one banner per event | [Sessions](../../Sources/KeelCore/Sessions/README.md), [Ask (rules)](../../Sources/KeelCore/Ask/README.md) |
| [subagent-stuck.md](subagent-stuck.md) | "A subagent may be stuck": the subagent hook script, its state files, the three stuck rules, the Now-tab line and one notification per episode | [Sessions](../../Sources/KeelCore/Sessions/README.md), [Sessions (app)](../../Sources/Keel/Sessions/README.md) |
| [codex-needs-you.md](codex-needs-you.md) | Codex rollout log to "Needs you" and "Finished" | [Codex](../../Sources/KeelCore/Codex/README.md), [Sessions](../../Sources/KeelCore/Sessions/README.md) |
| [session-details.md](session-details.md) | Session name, branch and model | [Sessions](../../Sources/Keel/Sessions/README.md) |
| [cleanup.md](cleanup.md) | Cleanup: scan, then delete (or Trash) old worktrees with an instant list update; folders macOS blocks (Ask again) | [Workspace](../../Sources/KeelCore/Workspace/README.md), [Workspace screen](../../Sources/Keel/Workspace/README.md) |
| [library.md](library.md) | The Skills tab: scan, lockfile, "Use everywhere" | [Library](../../Sources/KeelCore/Library/README.md), [Library screen](../../Sources/Keel/Library/README.md) |
| [accounts.md](accounts.md) | Launch, switching, terminals, sign-in checks, two accounts on one login (Sign in again), settings that override every account | [Accounts](../../Sources/KeelCore/Accounts/README.md), [Accounts screen](../../Sources/Keel/Accounts/README.md) |
| [session-limits.md](session-limits.md) | "Pause agents near a limit": turn on, tick, guard, resume | [SessionLimits](../../Sources/KeelCore/SessionLimits/README.md), [screen](../../Sources/Keel/SessionLimits/README.md) |
| [credits-and-burn.md](credits-and-burn.md) | Usage credits past a limit (plan line, menu bar, one notice per window), sessions using the 5-hour limit fast (row line, red notice), and pausing before credits | [Usage (engine)](../../Sources/KeelCore/Usage/README.md), [Usage (screen)](../../Sources/Keel/Usage/README.md), [SessionLimits](../../Sources/KeelCore/SessionLimits/README.md) |
| [memory-pause.md](memory-pause.md) | The memory notification, and "Pause agents when memory is tight": polled pressure, the `memory` guard file, the waiting hook, Resume now | [SessionLimits](../../Sources/KeelCore/SessionLimits/README.md), [screen](../../Sources/Keel/SessionLimits/README.md), [Memory](../../Sources/KeelCore/Memory/README.md) |
| [agent-awake.md](agent-awake.md) | Agent Awake (the idle-sleep assertion, its limits, "Your Mac slept") and lid-closed mode (the password prompt, the root watchdog, restoring sleep) | [Awake (engine)](../../Sources/KeelCore/Awake/README.md), [Awake (screen)](../../Sources/Keel/Awake/README.md) |
| [lid-check.md](lid-check.md) | The lid check: lid, sleep and wake readings to "Passed / Didn't hold" after a lid-closed period | [Awake (engine)](../../Sources/KeelCore/Awake/README.md), [Awake (screen)](../../Sources/Keel/Awake/README.md) |
| [ask.md](ask.md) | "Answer permission prompts in Keel": the `PermissionRequest` hook, the `ask` folder, Allow / Deny from the panel or a notification | [Ask (rules)](../../Sources/KeelCore/Ask/README.md), [Ask (app)](../../Sources/Keel/Ask/README.md) |
| [updates.md](updates.md) | The update notice | [Updates](../../Sources/KeelCore/Updates/README.md) |
| [analytics.md](analytics.md) | Opt-in usage stats | [Analytics](../../Sources/KeelCore/Analytics/README.md), [screen](../../Sources/Keel/Analytics/README.md) |
| [migration.md](migration.md) | Migration from Tend, the first-launch setup, the menu bar glyph | [Migration](../../Sources/KeelCore/Migration/README.md), [Onboarding](../../Sources/KeelCore/Onboarding/README.md) |
| [appearance.md](appearance.md) | Dark, Light and Match system | [DesignSystem](../../Sources/Keel/DesignSystem/README.md), [App](../../Sources/Keel/App/README.md) |

Checks that need a real Mac: [MANUAL_TESTS.md](../MANUAL_TESTS.md).
