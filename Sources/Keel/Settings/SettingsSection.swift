// SettingsSection.swift
// Layer: Features (Settings). The places inside Settings that other screens can link to, and the
// intent that opens Settings at one of them ("Turn on" on the Memory tab, "Lid-closed mode…" in the
// footer, "Terminal follow" on a toast). The Settings screen puts `.id(section.scrollId)` on each
// section; the panel scrolls there once, through `AppModel.scrollTarget`, the same way the Memory
// tab scrolls to a section from a notification.
import Foundation

enum SettingsSection: Equatable {
    case accounts
    case notifications
    case limits
    case mac
    case appearance
    /// The folded "Advanced" fold itself (opens it).
    case advanced
    /// Inside Advanced: the terminal, Dock and Codex folder settings of the accounts.
    case advancedAccounts

    /// The heading the section has on screen. The case names and scroll ids keep the old words ("notifications",
    /// "limits") so every link keeps working: `.notifications` is "Alerts and prompts", `.limits` is "Pause agents".
    var title: String {
        switch self {
        case .accounts: return "Accounts"
        case .notifications: return "Alerts and prompts"
        case .limits: return "Pause agents"
        case .mac: return "Mac"
        case .appearance: return "Appearance"
        case .advanced: return "Advanced"
        case .advancedAccounts: return "Advanced"
        }
    }

    /// Every scroll id of a Settings section starts with this, so the panel can tell it from a Memory section.
    static let scrollPrefix = "settings:"

    var scrollId: String {
        switch self {
        case .accounts: return Self.scrollPrefix + "accounts"
        case .notifications: return Self.scrollPrefix + "notifications"
        case .limits: return Self.scrollPrefix + "limits"
        case .mac: return Self.scrollPrefix + "mac"
        case .appearance: return Self.scrollPrefix + "appearance"
        case .advanced: return Self.scrollPrefix + "advanced"
        case .advancedAccounts: return Self.scrollPrefix + "advanced-accounts"
        }
    }

    /// True when the section sits inside the Advanced fold, so the fold has to be opened first.
    var needsAdvancedOpen: Bool {
        switch self {
        case .advanced, .advancedAccounts: return true
        default: return false
        }
    }
}

extension AppModel {
    /// Opens Settings and scrolls to `section` (opening Advanced first when the section is inside it).
    /// Safe to call while Settings is already open.
    func openSettings(section: SettingsSection) {
        if section.needsAdvancedOpen { panelUI.advancedExpanded = true }
        scrollTarget = section.scrollId
        showingSettings = true
    }
}
