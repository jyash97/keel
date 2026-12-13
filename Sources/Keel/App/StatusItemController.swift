// StatusItemController.swift
// Layer: App (AppKit glue).
// Owns the menu bar item (NSStatusItem) and the popover that shows the panel.
// Memory trick: the SwiftUI view tree is created only when the popover opens and thrown away
// when it closes (`contentViewController = nil`), so a closed panel costs almost nothing.
//
// The menu bar button is written only when something on it really changes (picture, tooltip, spoken value), and a
// light/dark notice redraws only when the light/dark answer changed. With a second display macOS keeps a copy
// ("replicant") of the item on each menu bar: every write to the button makes AppKit redraw those copies, and while
// it redraws them it sets each copy's appearance on the button, which fires the appearance notice. Before 1.0.4 the
// notice re-rendered and re-wrote the title, tooltip and spoken value every time, which made AppKit redraw the copies
// again: a loop that kept the main thread busy all the time (about 90% CPU, seen on a Mac with two displays), so the
// icon, the panel and every click were slow.
import AppKit
import SwiftUI
import Combine
import KeelCore

final class StatusItemController: NSObject, NSPopoverDelegate {
    private let model: AppModel
    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private var menuBarSubscription: AnyCancellable?
    private var appearanceObservation: NSKeyValueObservation?
    /// Watches the Appearance setting (Config.appearance) and re-themes the popover at once.
    private var themeSubscription: AnyCancellable?
    /// Only used by "Match system": re-themes the popover if macOS flips light / dark while it is open.
    private var systemThemeObservation: NSKeyValueObservation?
    private var themeMode: AppearanceMode = .dark
    private var lastState = MenuBarState()
    /// The tooltip and spoken value last written to the button: written again only when they change (see `render`).
    private var lastToolTip: String?
    private var lastSpokenValue: String?
    /// True while a light/dark re-check is queued, so a burst of appearance notices makes one check, not many.
    private var appearanceCheckQueued = false
    private var closedAt = Date.distantPast
    /// Watches clicks in other apps while the panel is open (closes it, like a menu would).
    private var outsideClickMonitor: Any?
    /// Watches the Esc key inside Keel while the panel is open.
    private var escapeMonitor: Any?
    /// Watches Space switches while the panel is open (a Space change closes it, like a menu).
    private var spaceObserver: NSObjectProtocol?
    /// The app that was in front before the panel opened. Focus goes back to it on close.
    private var previousApp: NSRunningApplication?
    /// When the panel was last shown. A click in another app right after showing is the click that opened
    /// the panel arriving late, not a real click elsewhere, so it is ignored for a short grace period
    /// (`isRealOutsideClick`).
    private var shownAt = Date.distantPast
    /// Set by close paths that must NOT hand focus back to the previous app (a click in another
    /// app, or the right-click menu), because that app is already where the user is going.
    private var skipFocusHandBack = false
    /// Set when the panel is closed by a click in another app. Clicking a menu bar item (Wi-Fi,
    /// 1Password) or a banner does not make its owner the active app, so Keel would stay active
    /// with no window; `popoverDidClose` then hands focus back after a short wait (see there).
    private var closedByOutsideClick = false

    init(model: AppModel) {
        self.model = model
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        // .applicationDefined: Keel decides when the panel closes (see `startWatchingOutsideClicks`).
        // With .transient, macOS closed the panel the instant it opened whenever another app
        // (Chrome, often full screen) was in front: activating Keel counted as "focus moved away".
        popover.behavior = .applicationDefined
        popover.animates = false           // the panel itself opens and closes at once; only content inside it moves (Motion.swift)
        popover.delegate = self

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            // Left click opens the panel; right click (or Control-click) shows a small menu with Quit.
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageLeading
            // The icon is only a picture of numbers: VoiceOver needs a name and a spoken summary (see `render`).
            button.setAccessibilityLabel("Keel")
            // Redraw when the menu bar switches between light and dark.
            // The check is hopped to the main queue (KVO may call back on any thread) and redraws only when the
            // light/dark answer really changed: AppKit fires this notice on every redraw of the item's copies on
            // other displays, and redrawing for those would start that redraw again (see the top of this file).
            appearanceObservation = button.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
                DispatchQueue.main.async { self?.appearanceMayHaveChanged() }
            }
        }
        render(model.menuBar)
        installQuitShortcut()

        // Redraw the icon whenever the menu bar state changes.
        menuBarSubscription = model.$menuBar
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in self?.render(state) }

        // Theme of the popover (and the folder picker): Dark, Light or Match system.
        // This never touches the menu bar icon, which keeps following the menu bar itself.
        themeMode = model.config.appearance
        themeSubscription = model.$config
            .map { $0.appearance }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] mode in
                self?.themeMode = mode
                self?.applyTheme()
            }
        systemThemeObservation = NSApplication.shared.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async {
                guard let self = self, self.themeMode == .system else { return }
                self.applyTheme()
            }
        }
    }

    // MARK: - Theme

    /// The appearance for Keel's own windows right now (see AppearanceResolver).
    var currentAppearance: NSAppearance? { AppearanceResolver.resolve(themeMode) }

    /// Puts the chosen appearance on the popover and on its content. Instant: no animation.
    private func applyTheme() {
        let appearance = currentAppearance
        popover.appearance = appearance
        popover.contentViewController?.view.appearance = appearance
    }

    // MARK: - Drawing the menu bar item

    /// What the drawn icon depends on. `menuBar` changes on most ticks (the tooltip carries the memory numbers), but
    /// the picture only when one of these does: the image is made again only then (see `render`).
    private struct IconKey: Equatable {
        var glyph: MenuBarGlyph
        var usages: [MenuBarUsage]
        var moreCount: Int
        var attention: Attention
        var pressure: Pressure
        /// The memory blocks' fill in whole percent (the three blocks are 36 points wide in all).
        var fillPercent: Int
        var isDark: Bool
    }
    private var lastIconKey: IconKey?

    /// An appearance notice arrived: redraw only if the menu bar really went from light to dark or back.
    /// Notices that come in a burst (one per display copy) are folded into one check on the next turn of the main
    /// loop, after AppKit has put the button's own appearance back.
    private func appearanceMayHaveChanged() {
        guard !appearanceCheckQueued else { return }
        appearanceCheckQueued = true
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.appearanceCheckQueued = false
            guard let button = self.statusItem.button else { return }
            let isDark = button.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            if isDark != self.lastIconKey?.isDark { self.render(self.lastState) }
        }
    }

    private func render(_ state: MenuBarState) {
        lastState = state
        guard let button = statusItem.button else { return }
        let isDark = button.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let glyph = MenuBarGlyphRules.glyph(mode: state.mode, usageCount: state.usages.count)
        let fraction = state.memoryFraction.isFinite ? min(max(state.memoryFraction, 0), 1) : 0
        let key = IconKey(glyph: glyph,
                          usages: glyph == .usage ? state.usages : [],
                          moreCount: glyph == .usage ? state.moreCount : 0,
                          attention: state.attention,
                          pressure: glyph == .memory ? state.pressure : .normal,
                          fillPercent: glyph == .memory ? Int((fraction * 100).rounded()) : 0,
                          isDark: isDark)
        if key != lastIconKey || button.image == nil {
            lastIconKey = key
            drawIcon(glyph, state: state, isDark: isDark, on: button)
        }
        // Each write below makes AppKit redraw the item (and its copies on other displays), so a value is written
        // only when it differs from what the button already has.
        // The numbers are drawn inside the image (each next to its badge), so no title text.
        if !button.title.isEmpty { button.title = "" }
        let tip: String? = state.tooltip.isEmpty ? nil : state.tooltip
        if tip != lastToolTip {
            lastToolTip = tip
            button.toolTip = tip
        }
        // Spoken state, refreshed with every change of the menu bar state: "Claude Code: 5 h 41%, week 20% · Memory is fine".
        let spoken = MenuBarIcon.accessibilitySummary(for: state)
        if spoken != lastSpokenValue {
            lastSpokenValue = spoken
            button.setAccessibilityValue(spoken)
        }
    }

    private func drawIcon(_ glyph: MenuBarGlyph, state: MenuBarState, isDark: Bool, on button: NSStatusBarButton) {
        // Which picture: the badges with their numbers, the Keel mark while no limit is known, or the memory blocks.
        switch glyph {
        case .usage:
            button.image = MenuBarIcon.usageImage(usages: state.usages, moreCount: state.moreCount,
                                                  attention: state.attention, isDark: isDark)
        case .keelMark:
            // Nothing known yet: the Keel mark keeps Keel visible in the menu bar.
            button.image = MenuBarIcon.keelMark(attention: state.attention, isDark: isDark)
        case .memory:
            button.image = MenuBarIcon.memoryImage(fraction: state.memoryFraction, pressure: state.pressure,
                                                   attention: state.attention, isDark: isDark)
        }
    }

    // MARK: - Right-click menu and Cmd-Q

    @objc private func statusItemClicked(_ sender: Any?) {
        let event = NSApp.currentEvent
        let isRightClick = event?.type == .rightMouseUp
            || (event?.modifierFlags.contains(.control) ?? false)
        if isRightClick {
            showContextMenu()
        } else {
            togglePopover(sender)
        }
    }

    /// The standard menu bar app menu: Open, Use account (switch) and Open terminal as (two or more accounts only),
    /// Settings, Run setup again, Quit.
    /// Attached only while it is shown, so a normal left click still opens the panel.
    private func showContextMenu() {
        // The menu is about to take focus itself, so the panel must not hand it back to another app.
        if popover.isShown { closePopover(handBackFocus: false) }
        let menu = NSMenu()
        let open = NSMenuItem(title: "Open Keel", action: #selector(openFromMenu), keyEquivalent: "")
        open.target = self
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettingsFromMenu), keyEquivalent: ",")
        settings.target = self
        // Every step of the setup again, as Settings > Advanced's button does (one name for both).
        let setup = NSMenuItem(title: SetupSteps.runAgainWord + "\u{2026}", action: #selector(runSetupAgainFromMenu),
                               keyEquivalent: "")
        setup.target = self
        let quit = NSMenuItem(title: "Quit Keel", action: #selector(quitFromMenu), keyEquivalent: "q")
        quit.target = self
        menu.addItem(open)
        addAccountItems(to: menu)
        menu.addItem(settings)
        menu.addItem(setup)
        menu.addItem(.separator())
        menu.addItem(quit)
        statusItem.menu = menu
        statusItem.button?.performClick(nil)   // pops the menu open under the icon
        statusItem.menu = nil                  // detach so the next left click opens the panel again
    }

    /// "Use account" (a checkmark on the active one; choosing another switches) and "Open terminal as"
    /// (a new terminal for that account, without switching). Left out until there are two accounts
    /// (`showsAccountUI`): with one there is nothing to switch to, and "Open terminal as" would be a plain terminal.
    private func addAccountItems(to menu: NSMenu) {
        if !model.showsAccountUI { return }
        let accounts = model.config.accounts
        let activeId = model.config.activeAccount?.id
        let switchItem = NSMenuItem(title: "Use account", action: nil, keyEquivalent: "")
        let switchMenu = NSMenu(title: "Use account")
        let terminalItem = NSMenuItem(title: "Open terminal as", action: nil, keyEquivalent: "")
        let terminalMenu = NSMenu(title: "Open terminal as")
        for account in accounts {
            let name = AccountText.displayName(account)
            let choose = NSMenuItem(title: name, action: #selector(switchAccountFromMenu(_:)), keyEquivalent: "")
            choose.target = self
            choose.representedObject = account.id
            choose.state = account.id == activeId ? .on : .off
            switchMenu.addItem(choose)
            let terminal = NSMenuItem(title: name, action: #selector(openTerminalFromMenu(_:)), keyEquivalent: "")
            terminal.target = self
            terminal.representedObject = account.id
            terminalMenu.addItem(terminal)
        }
        switchItem.submenu = switchMenu
        terminalItem.submenu = terminalMenu
        menu.addItem(switchItem)
        menu.addItem(terminalItem)
    }

    @objc private func switchAccountFromMenu(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        model.switchAccount(to: id, source: .menuBar)
    }

    @objc private func openTerminalFromMenu(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        model.openTerminal(forAccount: id)
    }

    @objc private func openFromMenu() {
        model.showingSettings = false
        showPopover()
    }

    @objc private func openSettingsFromMenu() {
        model.showingSettings = true
        showPopover()
    }

    /// "Run setup again…": the panel opens on the setup's first step, as a replay (nothing ticked; only what the person
    /// confirms is applied).
    @objc private func runSetupAgainFromMenu() {
        model.restartOnboarding()
        showPopover()
    }

    @objc private func quitFromMenu() {
        model.quitApp()
    }

    /// Keel has no Dock icon and so no menu bar of its own. Two problems follow, and a hidden main
    /// menu fixes both (it is never drawn, but macOS still routes key equivalents through it):
    ///  - Cmd-Q did nothing, so there is a Quit item.
    ///  - Cmd-C / V / X / A / Z reach a text field only through an Edit menu, so the profile label
    ///    field could not paste. The Edit items have no target: they go to whatever has focus.
    private func installQuitShortcut() {
        let appMenu = NSMenu()
        let quit = NSMenuItem(title: "Quit Keel", action: #selector(quitFromMenu), keyEquivalent: "q")
        quit.target = self
        appMenu.addItem(quit)
        // Command-, toggles Settings in the panel (the usual shortcut for Settings on a Mac).
        let settings = NSMenuItem(title: "Settings…", action: #selector(toggleSettingsFromShortcut), keyEquivalent: ",")
        settings.target = self
        appMenu.insertItem(settings, at: 0)
        let appItem = NSMenuItem()
        appItem.submenu = appMenu

        // Command-1 ... Command-4 pick Now, Memory, Cleanup and Skills (the order of PanelTab.allCases; the
        // tab bar tooltips show the same numbers). The menu is never drawn, but it routes the key equivalents.
        let viewMenu = NSMenu(title: "View")
        for (index, tab) in PanelTab.allCases.enumerated() {
            let item = NSMenuItem(title: tab.title, action: #selector(selectTabFromShortcut(_:)), keyEquivalent: String(index + 1))
            item.target = self
            item.tag = index
            viewMenu.addItem(item)
        }
        let viewItem = NSMenuItem()
        viewItem.submenu = viewMenu

        let editMenu = NSMenu(title: "Edit")
        func addEdit(_ title: String, _ action: String, _ key: String, shift: Bool = false) {
            let item = NSMenuItem(title: title, action: Selector((action)), keyEquivalent: key)
            item.keyEquivalentModifierMask = shift ? [.command, .shift] : [.command]
            editMenu.addItem(item)   // target stays nil: the first responder handles it
        }
        addEdit("Undo", "undo:", "z")
        addEdit("Redo", "redo:", "z", shift: true)
        editMenu.addItem(.separator())
        addEdit("Cut", "cut:", "x")
        addEdit("Copy", "copy:", "c")
        addEdit("Paste", "paste:", "v")
        addEdit("Select All", "selectAll:", "a")
        let editItem = NSMenuItem()
        editItem.submenu = editMenu

        let mainMenu = NSMenu()
        mainMenu.addItem(appItem)
        mainMenu.addItem(editItem)
        mainMenu.addItem(viewItem)
        NSApp.mainMenu = mainMenu
    }

    /// A question card is up (confirm, Move to Applications, Add account, Library comparison, Make skills global) or a
    /// dialog (the folder picker). The screen under it must not change while it waits for an answer, so Command-, and
    /// Command-1 ... 4 do nothing then.
    private var cardIsOpen: Bool {
        model.confirm != nil || model.addAccountDraft != nil || model.libraryCompare != nil
            || model.globalSkillsDraft != nil || model.appMoveCard != nil || NSApp.modalWindow != nil
    }

    /// Command-, : Settings on or off while the panel is open; with the panel closed it opens on Settings.
    @objc private func toggleSettingsFromShortcut() {
        if popover.isShown {
            // The introduction replaces the tabs and Settings; a question card waits for its answer.
            if model.showsOnboarding || cardIsOpen { return }
            model.showingSettings.toggle()
        } else {
            model.showingSettings = true
            showPopover()
        }
    }

    /// Command-1 ... Command-4 (the item's tag is the tab's index). Only while the panel is open.
    @objc private func selectTabFromShortcut(_ sender: NSMenuItem) {
        guard popover.isShown, !model.showsOnboarding, !cardIsOpen else { return }
        let tabs = PanelTab.allCases
        guard sender.tag >= 0, sender.tag < tabs.count else { return }
        model.selectedTab = tabs[sender.tag]
        model.showingSettings = false
    }

    // MARK: - Popover

    @objc private func togglePopover(_ sender: Any?) {
        if popover.isShown {
            popover.performClose(sender)
        } else if Date().timeIntervalSince(closedAt) > 0.25 {
            // The 0.25 s check avoids a double click on the icon closing and re-opening at once.
            showPopover()
        }
    }

    func showPopover(source: AnalyticsPanelSource = .menuBar) {
        guard !popover.isShown, let button = statusItem.button else { return }
        // Setup steps that are new after an update show in place of the Now tab when the person opens the panel from
        // the menu bar icon (never popped up by Keel itself). Decided before the panel is built, so there is no flash.
        if source == .menuBar { model.startNewSetupStepsIfDue() }
        let size = NSSize(width: 380, height: 600)
        let host = NSHostingController(rootView: PanelView(vm: PanelViewModel(app: model)))
        host.view.frame = NSRect(origin: .zero, size: size)
        popover.contentSize = size
        popover.contentViewController = host
        applyTheme()   // before show(): the first frame already has the right look
        // Activate first, then show, then make the panel's window key, so keyboard input and the
        // first click land in the panel even when another app was in front.
        // Remember who had focus, so closing the panel can hand it back (see popoverDidClose).
        if let front = NSWorkspace.shared.frontmostApplication,
           front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previousApp = front
        }
        if NSApp.isHidden { NSApp.unhide(nil) }   // older versions hid Keel on close
        Activation.activateSelf()
        shownAt = Date()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        startWatchingOutsideClicks()
        model.panelDidOpen(source: source)
    }

    func popoverDidClose(_ notification: Notification) {
        closedAt = Date()
        stopWatchingOutsideClicks()
        popover.contentViewController = nil   // frees the whole SwiftUI view tree
        // A question never outlives the panel: neither a confirm card ("Clean up 6" must not be
        // answerable hours later) nor the Add account card. (A result card, like "2 didn't stop",
        // stays: it is not a question.)
        model.cancelConfirm()
        model.cancelAddAccount()
        // Give focus back to the app you were using. Keel was activated to show the panel, and an
        // accessory app does not return focus by itself (Cmd-Q would otherwise go to Keel).
        // This re-activates that one app; it never hides Keel (v0.2.7 called NSApp.hide, which is
        // heavier than needed). Skipped while a dialog is up, and when another app is already
        // taking over (a click elsewhere, Jump, Show in Finder).
        let handBack = !skipFocusHandBack
        skipFocusHandBack = false
        let wasOutsideClick = closedByOutsideClick
        closedByOutsideClick = false
        let previous = previousApp
        if handBack && NSApp.isActive && NSApp.modalWindow == nil,
           let back = previous, !back.isTerminated {
            Activation.activate(back)
        }
        previousApp = nil
        // After a click in another app, wait a moment: if that app took over, Keel is no longer
        // active and nothing happens. If Keel is still the active app (the click was on another
        // app's menu bar item or on a banner), focus goes back to the app the user was using.
        if wasOutsideClick, let back = previous {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                guard let self = self else { return }
                if NSApp.isActive && NSApp.modalWindow == nil && !self.popover.isShown && !back.isTerminated {
                    Activation.activate(back)
                }
            }
        }
        model.panelDidClose()
    }

    // MARK: - Closing like a menu

    /// The panel closes like a menu would: a clear click in another app, Esc, the menu bar icon, a
    /// Space switch, and every action that brings another app forward (Jump, Show in Finder, Open
    /// in Terminal call `closeForHandOff`). Moving the pointer never closes it. Clicks on Keel's own
    /// windows (the panel, the menu bar icon, the folder picker) do not close it, because a
    /// *global* monitor only sees events that go to other apps. Mouse-click monitors need no
    /// extra permission.
    private func startWatchingOutsideClicks() {
        stopWatchingOutsideClicks()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            guard let self = self, self.isRealOutsideClick() else { return }
            // The user is already in the other app: do not pull focus to a third one.
            if self.popover.isShown { self.closedByOutsideClick = true }
            self.closePopover(handBackFocus: false)
        }
        // Esc peels one layer at a time: it never reaches a dialog (the folder picker), it cancels a
        // pending confirm card first, then answers Not now on the Move to Applications card, then undoes the typing
        // in a text field (the field's own Esc, `.onExitCommand`, puts the old text back; focus then leaves the
        // field), then steps back in the setup (Skip on its backup step; it finishes the setup on its last screen),
        // then cancels the Add account card, Library comparison card or Make all skills global card, then closes the
        // account dropdown, then (when Settings is open) goes back to the tabs, and only then closes the panel.
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self, event.keyCode == 53, self.popover.isShown else { return event }   // 53 = Esc
            if NSApp.modalWindow != nil { return event }
            guard let window = self.popover.contentViewController?.view.window, event.window === window else {
                return event
            }
            if self.model.confirm != nil {
                self.model.cancelConfirm()
                return nil
            }
            // "Move Keel to Applications?" is drawn over everything, the setup included: Esc is its Not now / Close,
            // never the setup's Skip under it.
            if self.model.appMoveCard != nil {
                self.model.declineAppMove()
                return nil
            }
            // A field is being typed in: Esc is the field's (macOS: Esc in a field undoes the typing), never "close".
            // Focus leaves the field right after, so the next Esc peels the next layer instead of landing there again.
            if window.firstResponder is NSText {
                DispatchQueue.main.async { [weak window] in window?.makeFirstResponder(nil) }
                return event
            }
            // The setup has its own Esc (ux-6; each step's is `OnboardingModel.escape`): Skip on the first screen (Later
            // in a run after an update), Back on the folders step and the consent screen (Later where the step is the
            // first of its run), and the step's own Skip on the backup step (on without a backup, like its Skip
            // button). On the last screen Esc goes on to the screen itself, whose hidden Esc twin of "Open Keel"
            // finishes the setup.
            if self.model.showsOnboarding {
                return self.model.escapeOnboarding() ? nil : event
            }
            if self.model.addAccountDraft != nil {
                self.model.cancelAddAccount()
                return nil
            }
            if self.model.libraryCompare != nil {
                self.model.dismissLibraryCompare()
                return nil
            }
            if self.model.globalSkillsDraft != nil {
                self.model.cancelGlobalSkillsDraft()
                return nil
            }
            if self.model.accountsDropdownOpen {
                self.model.accountsDropdownOpen = false
                return nil
            }
            // Settings is a screen on top of the tabs: Esc goes back to them before it closes the panel.
            if self.model.showingSettings {
                self.model.showingSettings = false
                return nil
            }
            self.closePopover()
            return nil
        }
        // Switching to another Space (or a full-screen app) closes the panel, like a menu.
        // Keel does NOT close on "lost focus" any more: macOS sometimes takes focus away from a
        // menu bar app on its own (activation hand-offs), which closed the panel while you were
        // still using it. Cmd-Tab leaves the panel open until your next click elsewhere.
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.closePopover(handBackFocus: false)
        }
    }

    /// A click in another app counts only when it is clearly outside: not in the first 0.4 s
    /// after opening (the click that opened the panel can arrive late), and not within 12 pt of
    /// the panel's edge (a near miss while moving onto the panel).
    private func isRealOutsideClick() -> Bool {
        if Date().timeIntervalSince(shownAt) < 0.4 { return false }
        if let frame = popover.contentViewController?.view.window?.frame,
           frame.insetBy(dx: -12, dy: -12).contains(NSEvent.mouseLocation) {
            return false
        }
        return true
    }

    private func stopWatchingOutsideClicks() {
        if let monitor = outsideClickMonitor { NSEvent.removeMonitor(monitor) }
        if let monitor = escapeMonitor { NSEvent.removeMonitor(monitor) }
        if let observer = spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        outsideClickMonitor = nil
        escapeMonitor = nil
        spaceObserver = nil
    }

    /// Called when an action brings another app forward (Jump, Show in Finder, Open in Terminal):
    /// the panel steps out of the way and does not pull focus back.
    func closeForHandOff() {
        closePopover(handBackFocus: false)
    }

    /// - handBackFocus: false when another app is already taking over, so `popoverDidClose` does
    ///   not hide Keel and re-activate some third app.
    private func closePopover(handBackFocus: Bool = true) {
        guard popover.isShown else { return }
        skipFocusHandBack = !handBackFocus
        popover.performClose(nil)
    }
}
