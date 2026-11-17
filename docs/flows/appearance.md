# Flow: Appearance (Dark / Light / Match system)

Settings > Appearance stores `Config.appearance` (`AppearanceMode`: `system` default, `light`, `dark`). Old config files have no value and load as Match system (`decodeIfPresent`; unknown strings fall back the same way).

```
 SettingsView ─► SettingsViewModel.chooseAppearance ─► AppModel.setAppearance ─► Config.appearance (@Published)
                                                                                      │
 StatusItemController  (Combine sink on $config, main queue) ◄───────────────────────┘
   └─► AppearanceResolver.resolve(mode) ─► popover.appearance + hosting view's appearance   (instant, no animation)
```

- Every `Tk` colour is a `pair(dark, light)` dynamic colour. It resolves from the appearance of the window it is drawn in, so putting `NSAppearance(named: .darkAqua / .aqua)` on the popover re-themes every view; views never read the setting.
- Match system passes `NSApplication.shared.effectiveAppearance` (resolved at each open, and again when macOS flips light / dark while the panel is open) rather than `nil`, because a popover without its own appearance can inherit the menu bar button's appearance, and the menu bar can be dark in light mode.
- The folder picker (`NSOpenPanel`) gets the same appearance through `PlatformServices.currentAppearance`.
- The menu bar icon is NOT affected: `StatusItemController.render` still reads the status button's own `effectiveAppearance`.
