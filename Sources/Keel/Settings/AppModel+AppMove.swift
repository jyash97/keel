// AppModel+AppMove.swift
// Layer: Features (Settings and the app shell). "Move Keel to Applications?" (owner's decision 7).
// At launch from a disk image or Downloads the panel opens on one card: Move / Not now. It is asked once per copy (the
// answer is remembered by the copy's path); Settings > Mac keeps a "Move to Applications" button for later. The rules
// and words are KeelCore's AppMoveRules, the file work is App/AppMover.swift, the state is SettingsRuntime.
// Move puts Keel in Applications (a plain move from Downloads, a copy from a disk image), opens that copy and quits
// this one. A Keel already in Applications is replaced only after Replace (it goes to the Trash); a newer one there
// is offered to open instead. Without write access to Applications the card says how to do it in Finder.
import Foundation
import KeelCore

extension AppModel {

    // MARK: - What the panel and Settings read

    var appMoveCard: AppMoveCardModel? { settingsRuntime.appMoveCard }
    var appMoveBusy: Bool { settingsRuntime.appMoveBusy }

    /// Settings > Mac shows "Move to Applications" in its place note (Keel is not in Applications).
    var canMoveToApplications: Bool { AppMoveRules.canOffer(location: appLocation) }

    /// The copy the person opened: for a copy macOS translocated, the original (when macOS says where it is).
    var appOriginalPath: String? {
        let running = Bundle.main.bundleURL
        return appLocation == .translocated ? AppMover.originalPath(ofTranslocated: running) : running.path
    }

    // MARK: - Asking

    /// At launch (AppDelegate): puts the card up when Keel runs from a disk image or Downloads and this copy was not
    /// asked before. True when the card is up, so the panel should open.
    @discardableResult
    func offerAppMoveIfDue() -> Bool {
        let location = appLocation
        let running = Bundle.main.bundleURL.path
        let original = appOriginalPath
        guard AppMoveRules.shouldOffer(location: location, bundlePath: running, originalPath: original,
                                       home: paths.home) else { return false }
        guard !appMoveAnswered.contains(original ?? running) else { return false }
        showAppMoveCard()
        return settingsRuntime.appMoveCard != nil
    }

    /// Settings > Mac > "Move to Applications": the same card, asked again whatever was answered before.
    func requestAppMove() {
        showAppMoveCard()
    }

    /// Reads where Keel and Applications stand, and puts up the card that fits.
    private func showAppMoveCard() {
        let running = Bundle.main.bundleURL.path
        let original = appOriginalPath
        let source = original ?? running
        let plan = AppMoveRules.plan(runningPath: running, originalPath: original, home: paths.home,
                                     sourceIsReadOnly: AppMover.volumeIsReadOnly(source),
                                     applicationsWritable: AppMover.applicationsWritable(),
                                     userApplicationsWritable: AppMover.userApplicationsWritable(home: paths.home))
        let existingThere = plan.map { FileManager.default.fileExists(atPath: $0.destination) } ?? false
        let existingVersion = plan.flatMap { AppMover.version(at: $0.destination) }
        let target = AppMoveRules.target(plan: plan, existingIsThere: existingThere, existingVersion: existingVersion,
                                         runningVersion: AppModel.appVersion)
        let card: AppMoveCardModel
        switch target {
        case .noPermission:
            card = AppMoveCardModel(kind: .noPermission, title: AppMoveText.noPermissionTitle,
                                    message: AppMoveText.noPermissionMessage, details: [],
                                    confirmLabel: AppMoveText.showInFinder, cancelLabel: AppMoveText.close)
        case .existing(let version, let newer):
            if newer, let version = version {
                card = AppMoveCardModel(kind: .openNewer, title: AppMoveText.newerTitle,
                                        message: AppMoveText.newerMessage(existing: version, running: AppModel.appVersion),
                                        details: [], confirmLabel: AppMoveText.openNewerButton,
                                        cancelLabel: AppMoveText.notNow)
            } else {
                card = AppMoveCardModel(kind: .replace, title: AppMoveText.replaceTitle,
                                        message: AppMoveText.replaceMessage(existing: version, running: AppModel.appVersion),
                                        details: plan.map { AppMoveText.details($0, home: paths.home) } ?? [],
                                        confirmLabel: AppMoveText.replaceButton, cancelLabel: AppMoveText.notNow)
            }
        case .free:
            let place = plan?.place ?? .elsewhere
            card = AppMoveCardModel(kind: .offer, title: AppMoveText.title, message: AppMoveText.message(place: place),
                                    details: plan.map { AppMoveText.details($0, home: paths.home) } ?? [],
                                    confirmLabel: AppMoveText.moveButton, cancelLabel: AppMoveText.notNow)
        }
        changeSettingsRuntime {
            $0.appMovePlan = plan
            $0.appMoveExisting = existingThere ? plan?.destination : nil
            $0.appMoveCard = card
            $0.appMoveBusy = false
        }
    }

    // MARK: - Answers

    /// The card's main button.
    func acceptAppMove() {
        let rt = settingsRuntime
        guard let card = rt.appMoveCard, !rt.appMoveBusy else { return }
        switch card.kind {
        case .offer:
            moveToApplications(replacing: false)
        case .replace:
            moveToApplications(replacing: true)
        case .openNewer:
            guard let existing = rt.appMoveExisting else { return closeAppMoveCard() }
            rememberAppMoveAnswer()
            changeSettingsRuntime { $0.appMoveBusy = true }
            AppMover.open(existing) { [weak self] started in
                guard let self = self else { return }
                if started {
                    self.quitApp()
                } else {
                    self.showAppMoveFailure(AppMoveText.openFailed(existing, home: self.paths.home))
                }
            }
        case .noPermission:
            // Finder with the copy selected and Applications open: the drag Finder asks an administrator for.
            let source = rt.appMovePlan?.source ?? appOriginalPath ?? Bundle.main.bundleURL.path
            platform.openFolder(path: "/Applications")
            revealInFinder(source)
            closeAppMoveCard()
        case .failed:
            showAppMoveCard()
        }
    }

    /// Not now / Close. The offer is not made again at launch for this copy (Settings keeps the button).
    func declineAppMove() {
        guard !settingsRuntime.appMoveBusy else { return }
        if let kind = settingsRuntime.appMoveCard?.kind, kind == .offer || kind == .replace || kind == .openNewer {
            rememberAppMoveAnswer()
        }
        closeAppMoveCard()
    }

    private func closeAppMoveCard() {
        changeSettingsRuntime {
            $0.appMoveCard = nil
            $0.appMoveBusy = false
        }
    }

    /// The copy or move runs on the action queue; then the copy in Applications opens and this one quits.
    private func moveToApplications(replacing: Bool) {
        guard let plan = settingsRuntime.appMovePlan else { return showAppMoveCard() }
        rememberAppMoveAnswer()
        changeSettingsRuntime { $0.appMoveBusy = true }
        actionQueue.async { [weak self] in
            let result: Result<String, AppMoveFailure>
            do {
                result = .success(try AppMover.install(plan, replacing: replacing))
            } catch let failure as AppMoveFailure {
                result = .failure(failure)
            } catch {
                result = .failure(AppMoveFailure(reason: error.localizedDescription))
            }
            DispatchQueue.main.async {
                guard let self = self else { return }
                switch result {
                case .failure(let failure):
                    self.showAppMoveFailure(AppMoveText.failedMessage(failure.reason))
                case .success(let installed):
                    AppMover.open(installed) { [weak self] started in
                        guard let self = self else { return }
                        if started {
                            // The new copy also asks this one to quit when it starts (AppDelegate); quitting here
                            // makes sure only one Keel runs even if that ask is slow.
                            self.quitApp()
                        } else {
                            self.showAppMoveFailure(AppMoveText.openFailed(installed, home: self.paths.home))
                        }
                    }
                }
            }
        }
    }

    private func showAppMoveFailure(_ message: String) {
        changeSettingsRuntime {
            $0.appMoveBusy = false
            $0.appMoveCard = AppMoveCardModel(kind: .failed, title: AppMoveText.failedTitle, message: message,
                                              details: [], confirmLabel: AppMoveText.tryAgain,
                                              cancelLabel: AppMoveText.close)
        }
    }

    // MARK: - Asked once per copy

    private var appMoveAnswered: [String] {
        UserDefaults.standard.stringArray(forKey: AppMoveRules.answeredKey) ?? []
    }

    private func rememberAppMoveAnswer() {
        let key = appOriginalPath ?? Bundle.main.bundleURL.path
        var answered = appMoveAnswered
        guard !answered.contains(key) else { return }
        answered.append(key)
        // A short list: the last 20 places are plenty to never ask twice for the same download.
        UserDefaults.standard.set(Array(answered.suffix(20)), forKey: AppMoveRules.answeredKey)
    }
}
