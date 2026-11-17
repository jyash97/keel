# Flow: usage stats (opt-in)

```
build              BuildConfig.from(Info.plist): KEEL_POSTHOG_KEY (+ KEEL_POSTHOG_HOST, https) -> hasAnalytics
                   no key => analyticsClient is nil: no queue, no network object, no UI, every track() returns at once
launch             AppModel.init -> prepareAnalytics: first-seen date, once-only marks, client state from Config.analyticsConsent
                   AppDelegate (1.5 s later, so a keel:// link is seen first) -> trackLaunch(source)
any thread         feature code -> AppModel.track(.event(...))     (hops to main with the time of the call)
                     consent false  -> dropped
                     consent nil    -> AnalyticsClient.record: held in memory (cap 500), never written, never sent
                     consent true   -> AnalyticsClient.record: queued (analyticsQueue)
                       30 waiting | every 30 min (from the tick) | right after opt-in | quit (flushAndWait, <= 2 s)
                         -> AnalyticsRules.payload -> POST {host}/batch/ via HTTPTransport
                         failure: events kept, next try after 5 minutes
opt in / out       setAnalyticsConsent(on, source): on = new UUID + analytics_opted_in + flush (held events go too);
                   off = delete the id, drop the queue. Sources: onboarding, now_card, settings
quit               shutdown -> lidShutdown -> analyticsShutdown (awake_ended / lid_run_ended / app_quit, then flush if sending)
```

`KeelCore` decides everything that can be decided without a clock or a network (which events exist, their
properties, the buckets, the body); the app only calls `track`. See `Sources/KeelCore/Analytics/README.md` and
`Sources/Keel/Analytics/README.md`; the decision is in `docs/DECISIONS.md`, "Usage stats (opt-in)".
