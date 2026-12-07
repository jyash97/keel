// MemoryViewModel+Offers.swift
// Layer: Features. Two small things the Memory tab shows around its lists:
//  - the quiet one-line offer at the top, "Protect your Mac: pause agents when memory is tight · Turn on", only while
//    that setting is Off (it opens Settings at its Memory section; it is not drawn once the setting is on), and
//  - the short notes under the Docker list: one sentence, with the rest behind a closed "Details".
import Foundation
import KeelCore

/// The line at the top of the Memory tab and its button.
struct PauseOfferModel {
    var text: String
    var buttonLabel: String
}

extension MemoryViewModel {

    /// nil once "Pause agents when memory is tight" is on (any level).
    var pauseOffer: PauseOfferModel? {
        guard app.config.pauseOnMemory == .off else { return nil }
        return PauseOfferModel(text: "Protect your Mac: pause agents when memory is tight",
                               buttonLabel: AccountText.turnOn)
    }

    /// "Turn on": Settings, scrolled to Memory, where "Pause agents when memory is" is (Settings by subject).
    func openPauseSettings() { app.openSettings(section: .memory) }

    /// The one sentence under the Docker list.
    var dockerNote: String { "Keel only reads your local Docker. Stopping a container never removes it." }

    /// Behind "Details": what Keel reads, and that it never starts Docker.
    var dockerNoteDetail: String {
        "Keel reads container names, images, memory and CPU from your local Docker while it is running, nothing else. It never starts Docker."
    }
}
