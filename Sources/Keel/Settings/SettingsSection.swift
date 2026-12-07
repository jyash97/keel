// SettingsSection.swift
// Layer: Features (Settings). The places inside Settings that other screens can link to, and the
// intent that opens Settings at one of them ("Turn on" on the Memory tab, "Lid-closed mode…" in the
// footer, "Different for 5-hour and week…" on the Now tab). The Settings screen puts `.id(section.scrollId)` on each
// section; the panel scrolls there once, through `AppModel.scrollTarget`, the same way the Memory
// tab scrolls to a section from a notification.
// Settings is sorted by subject (owner's decision 6). The old cases stay as aliases so every link keeps working:
// `.notifications` is Agents, `.limits` is Usage limits.
import Foundation

enum SettingsSection: Equatable {
    case accounts
    /// Agents: how Keel tells you, finished turns, stuck subagents, permission prompts.
    case agents
    /// The old "Alerts and prompts": now Agents.
    case notifications
    /// Usage limits: Pause agents at, budgets, credits and the usage notifications.
    case usage
    /// The old "Pause agents": now Usage limits.
    case limits
    /// Usage limits with "Different" chosen, so the 5-hour and weekly pickers show (the Now tab's
    /// "Different for 5-hour and week…").
    case limitsCustom
    /// Memory: the alert, the pause, things left running, fast growth.
    case memory
    case mac
    case appearance
    /// The folded "Advanced" fold itself (opens it).
    case advanced
    /// Inside Advanced: the terminal, Dock and Codex folder settings of the accounts.
    case advancedAccounts

    /// The heading the section has on screen.
    var title: String {
        switch self {
        case .accounts: return "Accounts"
        case .agents, .notifications: return "Agents"
        case .usage, .limits, .limitsCustom: return "Usage limits"
        case .memory: return "Memory"
        case .mac: return "Mac"
        case .appearance: return "Appearance"
        case .advanced, .advancedAccounts: return "Advanced"
        }
    }

    /// Every scroll id of a Settings section starts with this, so the panel can tell it from a Memory section.
    static let scrollPrefix = "settings:"

    var scrollId: String {
        switch self {
        case .accounts: return Self.scrollPrefix + "accounts"
        case .agents, .notifications: return Self.scrollPrefix + "agents"
        case .usage, .limits, .limitsCustom: return Self.scrollPrefix + "usage"
        case .memory: return Self.scrollPrefix + "memory"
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
        if section == .limitsCustom { changeSettingsRuntime { $0.customLimitsRequested = true } }
        scrollTarget = section.scrollId
        showingSettings = true
    }
}
