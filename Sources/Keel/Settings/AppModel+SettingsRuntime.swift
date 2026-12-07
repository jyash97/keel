// AppModel+SettingsRuntime.swift
// Layer: Features (Settings). The little state Settings and the app shell keep beside AppModel's own properties:
// the launch-time Open at login problem (shown under its switch, not in a note at the top), the Now tab's wish to
// open Usage limits with the 5-hour and weekly pickers, and the "Move Keel to Applications?" card.
// Kept per AppModel through a weak box in a static map, the same way NoticeRuntime is (an extension cannot add a stored
// property, and AppModel.swift belongs to the store). Main thread only. Changing it calls `objectWillChange` on the
// AppModel, so every screen view model redraws through its ChangeForwarder.
import Foundation
import KeelCore

/// The "Move Keel to Applications?" card as the panel draws it (PanelView, through ConfirmCard).
struct AppMoveCardModel: Equatable {
    enum Kind: Equatable {
        /// Move / Not now.
        case offer
        /// A Keel is in Applications already: Replace / Not now.
        case replace
        /// The Keel in Applications is newer: Open it / Not now.
        case openNewer
        /// Neither Applications folder can be written: Show in Finder / Close.
        case noPermission
        /// The move failed (nothing of the person's changed): Try again / Close.
        case failed
    }

    var kind: Kind
    var title: String
    var message: String
    var details: [String]
    var confirmLabel: String
    var cancelLabel: String
}

final class SettingsRuntime {
    /// Open at login could not be put right at launch (`healLoginItem`): drawn under the switch until the switch is
    /// used or macOS says it is on.
    var loginRepairProblem: String?
    /// The Now tab's "Different for 5-hour and week..." opened Settings: Usage limits shows "Different" with its two
    /// pickers even while the levels are still 90% and 90%. Read once by SettingsViewModel.
    var customLimitsRequested = false
    /// The card, nil when none is up.
    var appMoveCard: AppMoveCardModel?
    /// True while the copy or move runs (the card's button says "Moving..." and does nothing).
    var appMoveBusy = false
    /// What Move or Replace will do (set with the card).
    var appMovePlan: AppMovePlan?
    /// The Keel already in Applications (for Open it).
    var appMoveExisting: String?
}

/// Holds an AppModel's runtime without a stored property in AppModel.swift. The owner is weak, so a new AppModel at the
/// same address (tests) never gets an old runtime.
private final class SettingsRuntimeBox {
    weak var owner: AppModel?
    let runtime = SettingsRuntime()
}

extension AppModel {
    private static var settingsRuntimeBoxes: [ObjectIdentifier: SettingsRuntimeBox] = [:]

    /// Main thread.
    var settingsRuntime: SettingsRuntime {
        let key = ObjectIdentifier(self)
        if let box = AppModel.settingsRuntimeBoxes[key], box.owner === self { return box.runtime }
        AppModel.settingsRuntimeBoxes = AppModel.settingsRuntimeBoxes.filter { $0.value.owner != nil }
        let box = SettingsRuntimeBox()
        box.owner = self
        AppModel.settingsRuntimeBoxes[key] = box
        return box.runtime
    }

    /// Changes the runtime and redraws the screens.
    func changeSettingsRuntime(_ change: (SettingsRuntime) -> Void) {
        objectWillChange.send()
        change(settingsRuntime)
    }
}
