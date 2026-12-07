# Ask (KeelCore): answer permission prompts in Keel

The pure rules and the file service behind **Settings > Alerts and prompts > Answer permission prompts in Keel**. Read
[the flow](../../../docs/flows/ask.md) first; the app side is [Sources/Keel/Ask](../../Keel/Ask/README.md).

Written for a senior React/TypeScript developer who is new to Swift.

## What, why, how

**What.** An agent (Claude Code or Codex) runs a `PermissionRequest` hook just before it would ask you in the terminal.
Keel's hook script, `keel-ask.sh`, leaves the request in `~/Library/Application Support/Keel/ask/<id>.json` and waits for
`<id>.answer`. This folder reads those files, says in plain words what is asked, decides which are still live and which
session they belong to, and edits the hook entries. Nothing here touches the screen or a queue.

**Why.** The decisions are in `docs/DECISIONS.md`, "Answer permission prompts in Keel". Keel only relays: it never allows by
itself, and every failure ends with the agent asking in its terminal.

## Files in reading order

| File | What it holds |
| --- | --- |
| `AskModels.swift` | `AskAgent`, `AskAnswer` (allow, deny, terminal: the words the script reads), `AskKind`, `AskSummary`, `AskRequest`, `AskPending`. |
| `AskSummariser.swift` | Tool name + input to a summary: a command (cut at 300 characters, monospaced), "wants to edit <file>" with the path under the folder, a web host, `server: tool` for MCP, else the tool name. Characters that do not show on screen (control characters and ANSI escapes, zero-width, text-direction and other format characters, unusual spaces) are shown as markers such as `<U+202E>` and set `hiddenCharacters`; a command cut at 300 characters sets `cut`. `fitsNotification` is true only for one line of at most 120 characters. |
| `AskRules.swift` | `parse` (tolerant: wrong shape, a question, another event or a bad id gives nil), `isLive` / `live` (younger than the cap + 5 s, a pid still exists), `match` (session by pid tree, then conversation id, then the only session in the folder), `pending`, `visibility` / `canAllowInKeel` / `mayAllow` (Allow only for what Keel shows whole: a shell command or a web search, not cut, at most 8 lines, no hidden characters; never a file edit, a web fetch or a tool whose input Keel does not show (`AskSummary.partial`, `AskVisibility.partial`); from a notification also only when it fits there) and `caption` (the line that says why there is no Allow; `caption(for: summary)` words it per kind), `notice` (the notification text and whether it may carry Allow), `suppressesNeedsYou` (never for a question), `sendsHeldNeedsYou` (a held "needs you" banner goes out when Keel's request for the session ran out unanswered and the same prompt still waits), `vanishedOutcome`, the `ask:<id>` ids. |
| `AskText.swift` | The fixed words: setting, card, block, hints. |
| `AskHookEditor.swift` | Pure JSON edit of the `PermissionRequest` entry (`add`, `remove`, `hasCurrent`, `hasAny`, `unexpectedShape`). Timeout 150 = the script's 120 s wait + 30. |
| `AskFolder.swift` | The folder (0700): `touchHeartbeat`, `readRequests` (also sweeps old files), `writeAnswer` (0600, temp + rename, valid id only), `removeRequest`, `removeAll`, `removeEverything`, `installScript`. |

The script is `KeelScripts.askScript` (in `Sessions/`); `ClaudeIntegration.addAsk` / `removeAsk` / `hasAsk` and
`CodexHooksFile.addAsk` / `removeAsk` / `hasAsk` do the file edits with the same backup rules as the guard.

## Safety and privacy

Requests hold commands and file names: 0700 folder, 0600 files, deleted when answered, expired, at launch and at quit, never
logged or sent. See `docs/PRIVACY.md` and `docs/SAFETY_AND_MEMORY.md`.

## Tests

```
swift test --filter AskSummariserTests
swift test --filter AskRulesTests
swift test --filter AskHookEditorTests
swift test --filter AskFolderTests
swift test --filter AskScriptTests
```

By hand: [Manual tests](../../../docs/MANUAL_TESTS.md#answer-permission-prompts-in-keel).
