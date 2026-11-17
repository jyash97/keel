// Activation.swift
// Layer: App (AppKit glue).
// Bringing an app to the front. macOS 14 deprecated `activate(ignoringOtherApps:)` and the
// `.activateIgnoringOtherApps` option in favour of `activate()`, so both are wrapped here once
// and the rest of the code does not need `#available` checks.
import AppKit

enum Activation {
    /// Brings Keel itself to the front (needed before showing a dialog from a menu bar app).
    static func activateSelf() {
        if #available(macOS 14.0, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    /// Brings another running app to the front. Returns true when the request was made.
    @discardableResult
    static func activate(_ app: NSRunningApplication) -> Bool {
        if #available(macOS 14.0, *) {
            // NSRunningApplication has no parameterless activate(); `activate(options:)` exists in
            // every SDK. On 14+ the ignoring-other-apps flag is ignored anyway (cooperative
            // activation), and Keel is the active app when the user clicks Jump, so it can yield.
            return app.activate(options: [])
        } else {
            return app.activate(options: [.activateIgnoringOtherApps])
        }
    }
}
