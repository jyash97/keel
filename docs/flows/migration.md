# Flow: migration from Tend and the introduction

The pure rules are in `KeelCore/Migration`, the file work in `LegacyMigration`, and the app side in `AppModel+Migration`. The introduction is the first-launch setup (four screens, goal-based, with a backup step before the consent screen).

```
AppModel.init   LegacyMigration.migrateStorage        (main, before any store loads; quick)
                  plan from the disk each launch: Application Support/Tend -> Keel (+ link Tend -> Keel, kept forever;
                  copy via Keel.partial-<pid> if the rename fails; unsettled => nothing below runs),
                  library/tend-lock.json -> keel-lock.json,
                  known UserDefaults keys of app.tend.mac copied once   -> notice pending
AppModel.start  startLegacyAppWatchAndMigrate: is app.tend.mac running? (NSWorkspace launch/quit watch)
                workQueue: migrateIntegrationsThenRefreshScripts   (skipped while Tend.app runs or the folder is unsettled)
                  settings.json / hooks.json: tend-*.sh -> keel-*.sh (no new backup)
                  old scripts -> forwarders (touched on use) -> deleted a week after last use; the link stays
                  then refreshScriptsIfInstalled;  notice (+ Codex /hooks line) pending if files were rewritten
tick            migrateNewlySeenProfiles: a Claude folder seen late gets its settings.json rewritten too
panelDidOpen    offerToRemoveLegacyApp: confirm card to quit Tend.app and move it to the Trash
panelDidOpen    onboarding not done?  the panel shows OnboardingView (it opens by itself once)
                  done + notice due?  one toast "Tend is now Keel. Your settings came with it."
showPopover     (the menu bar icon) done, and steps not in Config.setupStepsSeen apply? -> startNewSetupStepsIfDue:
                  OnboardingView with only those steps ("New in Keel · 1 of 2", Later); an update from 1.0.0
                  (no setupStepsSeen) counts goals, changes and done as seen (SetupSteps.migratedSeen)
OnboardingView  AppModel.onboardingFlow (screen, ticks, results) -> GoalsScreen | ChangesScreen | DoneScreen
                  "Set up N things" -> screen 2 (a goal edits a file) | applyOnboardingGoals (none does) -> screen 3
                  "Turn on" -> applyOnboardingGoals: config, ONE reconcileGuards, connectProfile per folder, the notification
                              question, Agent Awake, the scan -> results per goal (DispatchGroup, back on main)
                  each step passed -> its id added to Config.setupStepsSeen (Later adds nothing)
                  Skip for now / Open Keel -> Config.onboardingDone = true (updateConfig)
menu bar        MenuBarGlyphRules.glyph(mode, usageCount): usage badges | the Keel mark | memory blocks
```

Rules in `MigrationRules`, `OnboardingModel` and `MenuBarGlyphRules` are pure and tested; files, UserDefaults
and the clock are touched only in `LegacyMigration`, `AppModel+Migration` and `AppModel+Onboarding`. See
`Sources/KeelCore/Migration/README.md`, `Sources/KeelCore/Onboarding/README.md` and
`Sources/Keel/Onboarding/README.md`; the decisions are in `docs/DECISIONS.md`, "The rename to Keel and the
first-launch introduction (v0.9.0)".
