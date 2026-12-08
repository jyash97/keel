// CodexServiceRouting.swift
// Layer: KeelCore / Codex / rules (pure).
// Which Codex service's conversations a terminal Codex session may be paired with.
//
// Several `codex app-server` processes can share one CODEX_HOME:
//   - the shared background daemon a terminal `codex` starts (`codex app-server --listen unix://...`). It runs the
//     conversations of every terminal session of that home;
//   - a server an editor extension (Codex in Cursor or VS Code) or an app (Codex.app, ChatGPT.app) starts over stdio
//     for its own chats. Nobody types into it from a terminal.
// Only the daemon serves terminal sessions. Before this rule the OLDEST service of a home took every terminal session
// of that home, so when Cursor's extension had started its server first, terminal sessions were paired with the
// extension's chats and read Idle (or an extension chat's state). Now:
//   - a home with a daemon: its terminal sessions are offered the conversations of that home's daemons only;
//   - a home without one: every service of the home is offered, as before (there is nothing to tell apart);
//   - a session left unpaired in a home with a daemon gets no folder guess (`daemonHomes`), and no folder guess
//     anywhere may pick a conversation a server other than a daemon holds (`heldOutsideDaemons`).
// Homes are compared with nil and "" read as ~/.codex and trailing slashes dropped.
import Foundation

/// A terminal Codex session that waits for a conversation, with the CODEX_HOME it runs with.
public struct CodexRoutedClient: Equatable {
    public var client: CodexClient
    /// CODEX_HOME of the session, nil when it had none (it then uses ~/.codex).
    public var codexHome: String?

    public init(client: CodexClient, codexHome: String?) {
        self.client = client
        self.codexHome = codexHome
    }
}

/// What `CodexServiceRouting.route` decided for one tick.
public struct CodexRouting: Equatable {
    /// The conversation each paired session got.
    public var assignments: [ProcKey: CodexAssignment]
    /// The service that holds each paired session's conversation (its commands are that service's).
    public var serviceOf: [ProcKey: CodexServiceUsage]
    /// The homes (see `CodexServiceRouting.homeKey`) that have a daemon: an unpaired session there gets no guess.
    public var daemonHomes: Set<String>
    /// Conversations held by servers that are not daemons (an editor's or an app's chats): never a folder guess.
    public var heldOutsideDaemons: Set<String>

    public init(assignments: [ProcKey: CodexAssignment] = [:], serviceOf: [ProcKey: CodexServiceUsage] = [:],
                daemonHomes: Set<String> = [], heldOutsideDaemons: Set<String> = []) {
        self.assignments = assignments
        self.serviceOf = serviceOf
        self.daemonHomes = daemonHomes
        self.heldOutsideDaemons = heldOutsideDaemons
    }
}

public enum CodexServiceRouting {

    /// The home a session or service uses: nil and "" are `defaultHome` (~/.codex); trailing slashes do not count.
    public static func homeKey(_ home: String?, defaultHome: String) -> String {
        var text = (home ?? "").isEmpty ? defaultHome : (home ?? defaultHome)
        while text.count > 1 && text.hasSuffix("/") { text.removeLast() }
        return text
    }

    /// The services whose conversations the terminal sessions of `home` are offered, oldest first: the daemons of
    /// that home, or every service of that home when it has no daemon.
    public static func servicesServing(home: String?, services: [CodexServiceUsage],
                                       defaultHome: String) -> [CodexServiceUsage] {
        let key = homeKey(home, defaultHome: defaultHome)
        let same = services.filter { homeKey($0.codexHome, defaultHome: defaultHome) == key }
            .sorted { ($0.startSec, $0.pid) < ($1.startSec, $1.pid) }
        let daemons = same.filter { $0.isDaemon }
        return daemons.isEmpty ? same : daemons
    }

    /// The homes that have a daemon.
    public static func daemonHomes(services: [CodexServiceUsage], defaultHome: String) -> Set<String> {
        Set(services.filter { $0.isDaemon }.map { homeKey($0.codexHome, defaultHome: defaultHome) })
    }

    /// The conversations that servers other than daemons hold open.
    /// - threads: what each server holds open, by server pid (`CodexServiceIndex.threads(forServer:)`).
    public static func pathsHeldOutsideDaemons(services: [CodexServiceUsage],
                                               threads: [Int32: [CodexThreadFile]]) -> Set<String> {
        var paths = Set<String>()
        for service in services where !service.isDaemon {
            for file in threads[service.pid] ?? [] { paths.insert(file.path) }
        }
        return paths
    }

    /// Pairs the waiting terminal sessions with conversations, one home at a time (`servicesServing`), with
    /// `CodexThreadMatcher`.
    /// - clients: the sessions that hold no rollout themselves.
    /// - services: the Codex servers of this tick. threads: what each holds open, by server pid.
    /// - previous / claimed: as for `CodexThreadMatcher.match`.
    public static func route(clients: [CodexRoutedClient], services: [CodexServiceUsage],
                             threads: [Int32: [CodexThreadFile]], previous: [ProcKey: CodexAssignment],
                             claimed: Set<String>, defaultHome: String) -> CodexRouting {
        var byHome: [String: [CodexClient]] = [:]
        for routed in clients {
            byHome[homeKey(routed.codexHome, defaultHome: defaultHome), default: []].append(routed.client)
        }
        var result = CodexRouting(daemonHomes: daemonHomes(services: services, defaultHome: defaultHome),
                                  heldOutsideDaemons: pathsHeldOutsideDaemons(services: services, threads: threads))
        for home in byHome.keys.sorted() {
            guard let waiting = byHome[home] else { continue }
            let serving = servicesServing(home: home, services: services, defaultHome: defaultHome)
            guard !serving.isEmpty else { continue }
            let merged = mergedThreads(of: serving, threads: threads)
            let matched = CodexThreadMatcher.match(clients: waiting, threads: merged.files,
                                                   previous: previous, claimed: claimed)
            for (key, assignment) in matched {
                result.assignments[key] = assignment
                result.serviceOf[key] = merged.owner[assignment.path] ?? serving.first
            }
        }
        return result
    }

    /// The conversations of several services as one list (a path listed twice counts once, for the older
    /// service), and which service holds each.
    static func mergedThreads(of serving: [CodexServiceUsage], threads: [Int32: [CodexThreadFile]])
        -> (files: [CodexThreadFile], owner: [String: CodexServiceUsage]) {
        var files: [CodexThreadFile] = []
        var owner: [String: CodexServiceUsage] = [:]
        for service in serving {
            for file in threads[service.pid] ?? [] where owner[file.path] == nil {
                owner[file.path] = service
                files.append(file)
            }
        }
        return (files: files, owner: owner)
    }
}
