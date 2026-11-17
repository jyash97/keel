// DockerModels.swift
// Layer: KeelCore / Docker / models (plain data, no behaviour).
// What Keel knows about Docker containers: one running container, the list shown on the Memory
// tab, and the answers the Docker service gives back. Only container METADATA lives here (name,
// image, memory, CPU, compose project). Never logs, environment variables or file contents.
//
// For a React developer: these are like TypeScript `interface`s. A Swift struct is a value type,
// so passing one around copies it, the way spreading an object does.
import Foundation

/// One running container, as shown in a row on the Memory tab.
public struct DockerContainer: Equatable, Identifiable {
    /// The short container id from `docker ps` (12 hex characters). Used to stop it.
    public var id: String
    public var name: String
    /// "postgres:16"
    public var image: String
    /// "up 3 hours"
    public var uptimeText: String
    /// The compose project name (label `com.docker.compose.project`), nil for `docker run` containers.
    public var composeProject: String?
    /// Where the compose file lives on disk (label `com.docker.compose.project.working_dir`).
    public var composeWorkingDir: String?
    /// Memory in use now (from `docker stats`); nil when stats were not available.
    public var memoryBytes: UInt64?
    /// CPU in percent of one core (from `docker stats`); nil when stats were not available.
    public var cpuPercent: Double?
    /// The compose folder no longer exists on disk (the project was deleted but the container lives on).
    public var isOrphaned: Bool
    /// How long CPU has stayed under 1 % in every sample Keel took (0 when it has not).
    public var idleSeconds: Int
    /// `idleSeconds` has reached the user's idle threshold.
    public var isIdle: Bool

    public init(id: String, name: String, image: String, uptimeText: String = "",
                composeProject: String? = nil, composeWorkingDir: String? = nil,
                memoryBytes: UInt64? = nil, cpuPercent: Double? = nil,
                isOrphaned: Bool = false, idleSeconds: Int = 0, isIdle: Bool = false) {
        self.id = id
        self.name = name
        self.image = image
        self.uptimeText = uptimeText
        self.composeProject = composeProject
        self.composeWorkingDir = composeWorkingDir
        self.memoryBytes = memoryBytes
        self.cpuPercent = cpuPercent
        self.isOrphaned = isOrphaned
        self.idleSeconds = idleSeconds
        self.isIdle = isIdle
    }
}

/// The last successful reading of the local Docker engine. Small on purpose: at most 50
/// containers are kept (the ones shown), plus how many more there were.
public struct DockerSnapshot: Equatable {
    public var containers: [DockerContainer]
    /// Containers beyond the 50 that are kept ("and 3 more").
    public var hiddenCount: Int
    public var fetchedAt: Date
    /// False when `docker stats` failed or timed out in this reading, so the CPU numbers are
    /// missing. The idle clocks then keep their old values instead of starting over.
    public var statsComplete: Bool

    public init(containers: [DockerContainer], hiddenCount: Int, fetchedAt: Date, statsComplete: Bool = true) {
        self.containers = containers
        self.hiddenCount = hiddenCount
        self.fetchedAt = fetchedAt
        self.statsComplete = statsComplete
    }
}

/// What one try at reading Docker gave.
public enum DockerFetchResult: Equatable {
    /// No Docker command line tool, a remote engine, or the engine is not running: show no Docker section.
    case unavailable
    /// The engine did not answer in time: keep showing the last result.
    case timedOut
    case ok(DockerSnapshot)
}

/// What happened when Keel tried to stop one container.
public enum DockerStopResult: Equatable {
    /// `docker stop` finished successfully.
    case stopped
    /// The container is gone, not running any more, or has another name now: nothing was stopped.
    case changed
    /// Docker did not stop it (error or no answer in time).
    case failed
}
