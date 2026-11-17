// MemoryWords.swift
// Layer: Features. The plain words of the Memory tab that more than one file needs, so the same thing is
// never named two ways: what kind of process something is, how long it has been quiet, how many
// processes, and the technical sentence every stop confirm keeps under Details.
// Technical names (SIGTERM, the PID, "MCP server") stay available, but only under a "Details" fold or in a
// tooltip: the main screen says "connected tool", "left running", "quiet for 3 h".
import Foundation
import KeelCore

enum MemoryWords {

    /// The plain name of a process kind, for a pill or a detail line. The classifier's own labels stay as
    /// they are (they are compared in tests and by other rules); this maps the technical ones.
    static func plainKind(_ label: String) -> String {
        switch label {
        case LeftoverClassifier.mcpServer: return "Connected tool"
        case LeftoverClassifier.headlessChrome: return "Background Chrome"
        case LeftoverClassifier.languageServer: return "Code helper"
        case LeftoverClassifier.buildDaemon: return "Build helper"
        case LeftoverClassifier.jestWorker: return "Test runner"
        case LeftoverClassifier.agentCLI: return "Agent"
        case "Zombie": return "Finished process"
        default: return label
        }
    }

    /// "1 process", "3 processes".
    static func processes(_ count: Int) -> String {
        count == 1 ? "1 process" : "\(count) processes"
    }

    /// "1 connected tool", "3 connected tools" (what the agent's MCP servers are, in plain words).
    static func connectedTools(_ count: Int) -> String {
        count == 1 ? "1 connected tool" : "\(count) connected tools"
    }

    /// "quiet for 45 min", "quiet for 3 h", "quiet for 2 days".
    static func quietFor(seconds: Int) -> String {
        let total = max(0, seconds)
        if total < 3_600 { return "quiet for \(max(total / 60, 1)) min" }
        if total < 86_400 { return "quiet for \(total / 3_600) h" }
        let days = total / 86_400
        return "quiet for \(days) \(days == 1 ? "day" : "days")"
    }

    /// The technical sentence every stop confirm keeps, under Details: what Keel really sends.
    static let stopMechanics = "Keel asks each one to quit (SIGTERM) after checking it is still the same process. Anything still running after 3 seconds is offered for Force quit."
}
