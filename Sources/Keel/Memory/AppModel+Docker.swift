// AppModel+Docker.swift
// Layer: Features. Reading Docker for the Memory tab, and stopping one container.
//
// WHEN Docker is read (the rules, because `docker` is a heavier call than reading memory):
//   - only while the panel is open AND the Memory tab is showing (not Settings, not another tab);
//   - at most once every 30 seconds, on `dockerQueue` (not the work queue, so a slow `docker`
//     never delays the memory tick);
//   - only when the tick's process scan already found a container VM process (`vmRunning`) and the
//     engine's socket accepts a connection (checked inside DockerService.fetch). Keel never
//     starts or wakes Docker, OrbStack or Colima;
//   - never while the panel is closed. The last result is kept and shown again on the next open
//     (with an "as of" note when it is old).
// WHAT is kept: at most 50 containers (name, image, memory, CPU, compose project), nothing else.
//
// Threading, as everywhere in AppModel: `docker` is @Published and only changes on the main thread.
// `dockerWatching`, `lastDockerFetch` and `dockerIdle` belong to `dockerQueue`.
//
// Stopping is an intent: MemoryViewModel shows the confirm card first, and only the card's button
// calls `stopContainer`. There is no "stop all" for containers.
import Foundation
import KeelCore

extension AppModel {

    /// Seconds between two readings of Docker.
    static let dockerEvery: TimeInterval = 30

    // MARK: - Is Docker wanted right now? (main thread)

    /// Called whenever the panel opens or closes, the tab changes or Settings opens or closes.
    func dockerInterestChanged() {
        dispatchPrecondition(condition: .onQueue(.main))
        let wanted = panelOpen && selectedTab == .memory && !showingSettings
        dockerQueue.async { [weak self] in
            self?.dockerWatching = wanted
        }
        // A tick follows right away; it reads Docker if the last reading is older than 30 seconds.
        if wanted { refreshSoon() }
    }

    // MARK: - Reading (work queue)

    /// Reads Docker when it is wanted and the last reading is old enough. Runs on `dockerQueue`,
    /// started from the end of `tick`.
    /// - vmRunning: the process scan found a container VM process. Without one nothing is run.
    /// - every: the seconds between two readings; the tick passes a longer one while memory is very tight
    ///   (TickPacing.dockerInterval).
    func fetchDockerIfDue(now: Date, idleThreshold: TimeInterval, vmRunning: Bool,
                          every: TimeInterval = AppModel.dockerEvery) {
        dispatchPrecondition(condition: .onQueue(dockerQueue))
        guard dockerWatching else { return }
        guard now.timeIntervalSince(lastDockerFetch) >= every else { return }
        lastDockerFetch = now   // set first: a slow reading must not be repeated at once

        var result = dockerService.fetch(now: now, vmRunning: vmRunning)
        switch result {
        case .ok(var snapshot):
            // Idle clocks: one reading per container, dropped for containers that are gone. When
            // `docker stats` failed, the clocks keep what they had.
            snapshot.containers = dockerIdle.update(containers: snapshot.containers,
                                                    idleThreshold: idleThreshold, now: now,
                                                    statsValid: snapshot.statsComplete)
            result = .ok(snapshot)
        case .unavailable:
            dockerIdle = DockerIdleTracker()
        case .timedOut:
            break
        }
        let outcome = result
        DispatchQueue.main.async { [weak self] in self?.applyDocker(outcome) }
    }

    // MARK: - Applying (main thread)

    private func applyDocker(_ result: DockerFetchResult) {
        dispatchPrecondition(condition: .onQueue(.main))
        switch result {
        case .unavailable:
            if docker != nil { docker = nil }
        case .timedOut:
            break   // Docker is slow right now: keep what is on screen
        case .ok(let snapshot):
            if docker != snapshot { docker = snapshot }
        }
    }

    // MARK: - Stopping one container (call only after the confirm card)

    /// `docker stop --time 10 <id>`. The container is stopped, not removed. Re-checks the id and
    /// name first (inside DockerService.stop).
    func stopContainer(id: String, name: String) {
        guard !isStoppingProcesses else { return }
        isStoppingProcesses = true   // disables the stop icons while Docker works
        let service = dockerService
        actionQueue.async { [weak self] in
            let result = service.stop(id: id, expectedName: name)
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isStoppingProcesses = false
                switch result {
                case .stopped:
                    self.track(.dockerContainerStopped)
                    self.showToast("Stopped \(name). docker start \(name) brings it back.")
                case .changed:
                    self.showToast("\(name) changed or is not running any more, so nothing was stopped.")
                case .failed:
                    self.showToast("Docker did not stop \(name). Check it with docker ps.", isError: true)
                }
                // Read Docker again at the next tick instead of waiting for the 30 seconds.
                self.dockerQueue.async { [weak self] in self?.lastDockerFetch = .distantPast }
                self.refreshSoon()
            }
        }
    }
}
