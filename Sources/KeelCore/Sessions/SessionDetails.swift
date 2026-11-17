// SessionDetails.swift
// Layer: KeelCore / Sessions / models (plain values, no I/O).
// The few extra facts that make one session recognisable among several in the same folder:
//   title:  the name in the terminal tab ("Fix login redirect"), already cleaned by
//           TerminalTitleRules. Kept in memory only; never saved and never put in a notification.
//   branch: the git branch (or short commit id) of the session's folder, from `.git/HEAD`.
// The model name ("Opus 4.1") is not here: it already sits on AgentSession.model.
// SessionLabelRules decides how these parts become the two lines a session row shows.
import Foundation

public struct SessionDetails: Equatable {
    public var title: String?
    public var branch: String?

    public init(title: String? = nil, branch: String? = nil) {
        self.title = title
        self.branch = branch
    }

    public var isEmpty: Bool { title == nil && branch == nil }
}

public enum SessionLabelRules {

    /// The first line of a session row: its name when it has one, otherwise the folder.
    public static func titleLine(name: String?, folder: String) -> String {
        if let name = name, !name.isEmpty { return name }
        return folder
    }

    /// The second line: the parts that exist, in the order given, joined with " · ". Missing and
    /// empty parts are left out, so there is never a stray separator.
    public static func subtitle(_ parts: [String?]) -> String {
        var kept: [String] = []
        for part in parts {
            guard let text = part?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { continue }
            kept.append(text)
        }
        return kept.joined(separator: " · ")
    }
}
