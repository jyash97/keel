# Analytics (KeelCore side)

This folder decides **what Keel may report about how it is used, and how that report is built and sent**,
for people who opt in to anonymous usage stats. It has no UI. The wiring (where each event is raised, the
Settings section, the Now card, the introduction's switch) is in `Sources/Keel/Analytics/` (read that README
next). No file here imports SwiftUI or AppKit; only Foundation.

**Flow:** how the data moves, step by step: [usage stats](../../../docs/flows/analytics.md).

Written for a senior React/TypeScript developer who is new to Swift.

## What, why, how

**What the user sees.** Settings > Advanced > Usage stats: a switch "Share anonymous usage stats", the line "Off by
default. Helps decide what to build next. No names, paths, prompts or code, ever.", and a **What's sent**
list with every event. The same switch is on the last screen of the first-launch setup (above Open Keel), and a Now-tab
card asks once ("Help improve Keel?", **Share stats** or **No thanks**) when nobody has decided.

**Why.** To decide what to build next: which features are used, where people stop in the first run, which
errors happen. Counting people or reading their work is not the goal and is not possible with these events.

**How.**

```
a feature finishes something
        |  AppModel.track(.cleanupCompleted(kind:count:skipped:))      (Keel/Analytics/AppModel+Analytics)
        v
AnalyticsEvent         (only built by the typed factories in AnalyticsEvent.swift)
        |  AnalyticsRules.queued(event, context:, at:)   adds app_version, macos, arch, session_id, install_age, accounts
        v
AnalyticsClient        one serial queue, in memory only, at most 500 events
        |  state: off | holding | sending(id)
        |  flush at 30 events, every 30 minutes, on quit (waits at most 2 seconds), right after opting in
        v
AnalyticsRules.payload   -> {"api_key", "batch":[{"event","distinct_id","properties","timestamp"}]}
        |  POST {host}/batch/   (HTTPTransport: URLSessionTransport, or a fake in tests)
        v
PostHog
```

**Consent** is `Config.analyticsConsent`, a `Bool?`:

| Value | Mode | What happens |
| --- | --- | --- |
| no key in the build | `off` | no queue, no network object, no UI. Nothing in this folder runs. |
| `nil` (not asked, or skipped) | `holding` | events wait in memory only (cap 500, oldest dropped). Never written, never sent. Discarded on "No thanks" or on quit. |
| `true` | `sending` | events are queued and sent. A random UUID is made (`analyticsId.v1`). Events held before the yes go out with the first flush: "If you turn stats on, events from the current run so far are included." |
| `false` | `off` | nothing is queued; the id is deleted; the queue is emptied. |

Turning stats off deletes the id. Turning them on later makes a fresh id, so the two periods cannot be
linked.

**What an event carries.** The event name, its own properties (small fixed choices, flags, bucketed counts, an
update's version number), the super properties, and the markers PostHog needs to stay anonymous:
`distinct_id` (the random id), `$process_person_profile: false`, `$geoip_disable: true`, `$lib: "keel-mac"`.

**Super properties on every event.** `app_version`, `macos` (major.minor), `arch` (`arm64`/`x86_64`),
`session_id` (random per launch, memory only), `install_age` (`0`, `1`, `2-7`, `8-30`, `31+` days since the first
launch) and `accounts` (a count bucket).

**Counts are ranges.** `0`, `1`, `2-5`, `6-20`, `21+`. Uptime is `<1h`, `1-8h`, `8-24h`, `1d+`; a scan's time is
`<5s`, `5-30s`, `30s+`. An exact number never leaves the Mac.

**What can never be sent.** There is no factory that takes a free string, a path, a name, an error message, a
prompt or code. `AnalyticsRules.payload` also drops any property or event name that `AnalyticsEventName`
does not declare, so a new call site cannot add a field by accident. A test fails if a property uses a value
type other than a flag, a small number, a short token or a list of tokens.

**Failure.** A failed or non-2xx answer keeps the events and waits 5 minutes before the next try, so there is
never a retry loop. A redirect answer counts as a failure (the transport follows redirects only for a GET).

## Files in reading order

| File | What it is |
| --- | --- |
| `AnalyticsEvent.swift` | THE list. `AnalyticsValue`, the fixed choices (enums), `AnalyticsEventName` (every event, its property names, its one-line summary), `AnalyticsEvent` and the only functions that make one. |
| `AnalyticsRules.swift` | Pure rules: `AnalyticsMode`, consent after the introduction, the ask-card rule, buckets, once-a-day and once-an-hour gating, usage level crossings, mapping Keel's enums, `AnalyticsContext`, the queue cap, the batch address and the exact JSON body, and `AnalyticsText` (every sentence, and the generated "What's sent" list). |
| `AnalyticsStore.swift` | The few UserDefaults values: `analyticsId.v1`, `analyticsFirstSeen.v1`, `analyticsLastActive.v1`, `analyticsLimitsSeen.v1`, `analyticsLevels.v1`. The defaults object is a parameter, so tests use their own. |
| `AnalyticsClient.swift` | The in-memory queue and the POST, on one serial queue given by the caller. `setState`, `record`, `tick`, `flush`, `flushAndWait`. Creates no transport until the first real send. |

Elsewhere: `Config.analyticsConsent` (`Core/Config.swift`), `BuildConfig.analyticsKey` / `analyticsHost` /
`hasAnalytics` (`Core/BuildConfig.swift`: Info.plist `KEEL_POSTHOG_KEY` and `KEEL_POSTHOG_HOST`, https only;
an empty host with a key means `https://us.i.posthog.com`; no key means no analytics), `HTTPTransport`
(`Updates/HTTPTransport.swift`, shared with the update check).

## Adding an event

1. Add a case to `AnalyticsEventName` with its `propertyNames` and `summary` (both are exhaustive switches, so
   the compiler lists what is missing).
2. Add a factory to the `AnalyticsEvent` extension. Take enums, flags, counts (call `bucket`) or a version, never
   a `String` that came from the user's machine.
3. Add it to the list in `AnalyticsTests.everyEvent()`.
4. Call `track` where the outcome is known (after the work ended, not when the button was pressed), and
   rate-limit anything chatty (`AppModel.analyticsDue`).
5. Update `docs/PRIVACY.md` (the "What's sent" list in Settings updates itself).

## PostHog setup

In the PostHog project turn **Discard client IP data** on (Project settings). Keel also sends
`$geoip_disable`, but the project setting is what stops the address from being stored at all.

## Permissions and privacy

No admin rights, no Keychain, no hardware identifier, no name, no email. The only network call is the batch
POST described above, only with consent, only to the host in the build. See `docs/PRIVACY.md`.

## Performance

Recording an event is a dictionary build and one async hop. The queue is capped at 500 small events. The
request runs on the analytics queue (never main) with a 15 second limit; only quit waits, at most 2 seconds.

## Limits

- At most 500 events wait; the oldest are dropped.
- Events wait only in memory: a quit before consent, or before a successful send, loses them.
- A batch is at most 100 events.

## Tests

`AnalyticsTests` (consent, buckets, gating, usage levels, the event list and its value types, the exact JSON
body, the queue with a fake transport: no network without consent, the cap, flush at 30 / every 30 minutes /
on quit, failure and back-off, the stored values) and `BuildConfigTests` (the key and host rules).

## React terms

`AnalyticsEvent` is a discriminated union whose only constructors are the typed factories (no
`track(name: string, props: any)`). `AnalyticsClient` is a tiny analytics SDK with a reducer-like state
(`off`, `holding`, `sending`) and an injected `fetch`. `AnalyticsRules` are pure selectors: the clock is a
parameter. `AnalyticsStore` is a `persist` adapter over UserDefaults.

## Stuck subagents

`AnalyticsNotification.subagentStuck` (`subagent_stuck`, from ids starting `stuck:`) and `AnalyticsFeature.notifyStuck`
(`notify_stuck`). No other new event, and no subagent name, folder, command or time is ever sent.

## Usage credits and token burn

`AnalyticsNotification.credits` (`credits`, from ids starting `credits:`: work moved to usage credits or stopped past a
limit) and `.tokenBurn` (`token_burn`, ids starting `burn:`: a session runs out the 5-hour limit within the hour), and
`AnalyticsFeature.notifyCredits` (`notify_credits`), `.notifyTokenBurn` (`notify_token_burn`) and `.pauseBeforeCredits`
(`pause_before_credits`). No other new event: no amount, balance, account, session or folder is ever sent.
