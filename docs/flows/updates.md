# Flow: the update notice

```
launch             AppModel.init -> RetiredLicenseCleanup.run (once: old license.json and two old preferences)
                                 -> buildConfig (BuildConfig.from(Info.plist)) ; loadUpdates -> availableUpdate
every tick (main)  AppModel.apply -> updateTick(now)         schedule looked at most once a minute
                     UpdateRules.shouldCheck -> updateQueue: UpdateClient.fetch
                       -> main: UpdateStore, availableUpdate, notification "update:<version>"
Settings           Updates: Download (openURL) and the Check for updates switch
                   Support Keel: GitHub Sponsors / Buy Me a Coffee -> openSupportPage -> openURL (https only)
keel:// or tend:// AppDelegate.application(_:open:) -> the panel opens, nothing is read from the link
```

The rules take `now` and read no clock; every network and notification step is behind `HTTPTransport` or
`PlatformActions`, so the tests use a fake transport and no UI. See `Sources/KeelCore/Updates/README.md` and
`Sources/Keel/Updates/README.md`; the decisions are in `docs/DECISIONS.md`, "Licensing and updates (v0.8.0)"
(the update half) and "Free (v0.10.0)".
