# Ask (Keel side): answer permission prompts in Keel

The app glue for the rules in [`Sources/KeelCore/Ask/`](../../KeelCore/Ask/README.md) (read that and
[the flow](../../../docs/flows/ask.md) first). The "Waiting for you" block is in `Sources/Keel/Now/` and the switch in
`Sources/Keel/Settings/`; both only render values.

Written for a senior React/TypeScript developer who is new to Swift.

## Files

| File | What it holds |
| --- | --- |
| `AskRuntime.swift` | The folder service, its serial queue (`app.keel.ask`), the `DispatchSource` that watches the folder (and is re-made when the folder is replaced), and the main-thread state: the requests on screen (`known`), the ids Keel answered (`answered`), the folders the hook was added to (`installed`, saved as `askInstalled.v1`). |
| `AppModel+Ask.swift` | `startAsk` / `askTick` / `shutdownAsk`, `applyAsk`, `answerAsk`, `answerAskInTerminal`, the switch (`requestAnswerPrompts`, its card, `turnOnAsk`, `turnOffAsk`) and keeping the hook entries in step with the accounts (`reconcileAsk`, like the guard's). |

With the setting off but an entry still remembered in `askInstalled.v1` (a removal that failed, or Keel quit in the middle),
`startAsk` tries `removeAskHooks` again once per launch.

Stored properties (`askRequests`, `askBusy`, `askRuntime`) are in `Store/AppModel.swift`; `apply` calls `askTick`, `start()` calls
`startAsk()`, `shutdown()` calls `shutdownAsk()`.

## Threading

`askRequests`, `askBusy` and the runtime's main-thread fields: main. The folder is read and written on `askRuntime.queue`;
settings files on `actionQueue`. `answerAsk` is the only writer of an answer and only a button or a notification action
calls it. It hides the row and the banner at once, then writes `<id>.answer` and deletes the request file; a failed write shows a
toast, and the script, whose request is gone with no answer, stops waiting: the agent asks in its terminal at once. Allow is refused (`AskRules.mayAllow`) for a request Keel is not showing, for one
Keel cannot show whole (cut at 300 characters, more than 8 lines, hidden characters shown as `<U+202E>` markers, or a
request Keel shows only part of: a file edit, a web fetch, an MCP or other tool), and from a notification when the command
did not fit in it; a refused Allow from the panel shows the reason as a toast. `showsCodexTrustHint` is true while Keel's
entry is in a Codex folder and no request from Codex has arrived since (a request proves the person trusted it). The Now row (`AskRowView`) offers no Allow in those cases either (it must judge by `AskRules.visibility(of:)` on the summary: the text alone cannot tell a file edit from a command): it
shows why (`AskRules.caption`) and only Deny and Answer in terminal.

## Notifications

Categories `KEEL_ASK` (Allow, Deny) and `KEEL_ASK_REVIEW` (Deny only) are in `App/Notifier.swift`; the actions come back through
`PlatformServices.onAnswerAsk` and `AppDelegate` to `answerAsk(place: .notification)`. Allow has `authenticationRequired`. No action
brings Keel to the foreground. A click on the banner opens the Now tab (`ask:<id>`).

## Tests

The rules are tested in KeelCore (see its README). By hand: [Manual tests](../../../docs/MANUAL_TESTS.md#answer-permission-prompts-in-keel).
