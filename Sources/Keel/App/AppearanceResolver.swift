// AppearanceResolver.swift
// Layer: App (AppKit glue).
// Turns the Appearance setting (Dark / Light / Match system, stored in Config as `AppearanceMode`)
// into an `NSAppearance` that can be put on a window. In web terms: this picks which theme class
// goes on the root element. The colour tokens in DesignSystem/Tokens.swift are "dynamic" colours
// that resolve to their dark or light value from the appearance of the window they are drawn in,
// so setting it on the popover (and on the folder picker) re-themes everything inside instantly.
//
// This is deliberately NOT applied to the menu bar icon: that keeps following the menu bar's own
// appearance (see StatusItemController.render), because macOS tints the menu bar by wallpaper.
import AppKit
import KeelCore

enum AppearanceResolver {
    /// The appearance to put on Keel's own windows.
    /// - Dark / Light force the look.
    /// - Match system returns the app-wide appearance (what macOS currently uses for apps). It is
    ///   resolved explicitly instead of left as nil, because a popover with no appearance of its
    ///   own may inherit it from the menu bar button, and the menu bar can be dark in light mode.
    static func resolve(_ mode: AppearanceMode) -> NSAppearance? {
        switch mode {
        case .dark:
            return NSAppearance(named: .darkAqua)
        case .light:
            return NSAppearance(named: .aqua)
        case .system:
            return NSApplication.shared.effectiveAppearance
        }
    }
}
