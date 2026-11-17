// SessionLimitStore.swift
// Layer: KeelCore / SessionLimits / services (UserDefaults).
// Saves two small things between launches, as plain values:
//   sessionLimitResumes.v1   what the user has resumed (ResumeState): target ids, window names and times.
//                            A target id holds a folder path or a conversation id; no text from any chat.
//   sessionLimitNotified.v1  the pause keys already announced, with the time (so a relaunch does not
//                            announce the same pause again).
//   sessionLimitGuarded.v1   the folders Keel put the guard into ("claude:/Users/me/.claude",
//                            "codex:/Users/me/.codex"), so a folder that is no longer one of Keel's
//                            (an account removed, a Codex folder unpaired) can still be cleaned.
// Reading is tolerant: unreadable data gives an empty result.
import Foundation

public final class SessionLimitStore {
    public static let resumesKey = "sessionLimitResumes.v1"
    public static let notifiedKey = "sessionLimitNotified.v1"
    public static let guardedKey = "sessionLimitGuarded.v1"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func loadResumes() -> ResumeState {
        SessionLimitStore.decodeResumes(defaults.data(forKey: SessionLimitStore.resumesKey))
    }

    public func saveResumes(_ resumes: ResumeState) {
        if resumes == .empty {
            defaults.removeObject(forKey: SessionLimitStore.resumesKey)
        } else if let data = SessionLimitStore.encodeResumes(resumes) {
            defaults.set(data, forKey: SessionLimitStore.resumesKey)
        }
    }

    public func loadNotified() -> [String: Date] {
        guard let raw = defaults.dictionary(forKey: SessionLimitStore.notifiedKey) as? [String: Double] else { return [:] }
        var result: [String: Date] = [:]
        for (key, seconds) in raw where seconds.isFinite && seconds > 0 {
            result[key] = Date(timeIntervalSince1970: seconds)
        }
        return result
    }

    public func saveNotified(_ notified: [String: Date]) {
        defaults.set(notified.mapValues { $0.timeIntervalSince1970 }, forKey: SessionLimitStore.notifiedKey)
    }

    /// Target ids ("claude:<dir>", "codex:<dir>") whose settings file Keel added the guard to.
    public func loadGuarded() -> Set<String> {
        SessionLimitStore.decodeGuarded(defaults.array(forKey: SessionLimitStore.guardedKey))
    }

    public func saveGuarded(_ guarded: Set<String>) {
        if guarded.isEmpty {
            defaults.removeObject(forKey: SessionLimitStore.guardedKey)
        } else {
            defaults.set(guarded.sorted(), forKey: SessionLimitStore.guardedKey)
        }
    }

    // MARK: - Coding (pure, used by the tests)

    /// Keeps only the text entries that look like a target id; anything else is dropped.
    public static func decodeGuarded(_ raw: [Any]?) -> Set<String> {
        var result = Set<String>()
        for item in raw ?? [] {
            guard let id = item as? String, id.hasPrefix("claude:/") || id.hasPrefix("codex:/") else { continue }
            result.insert(id)
        }
        return result
    }


    public static func decodeResumes(_ data: Data?) -> ResumeState {
        guard let data = data, let state = try? JSONDecoder().decode(ResumeState.self, from: data) else { return .empty }
        return state
    }

    public static func encodeResumes(_ resumes: ResumeState) -> Data? {
        try? JSONEncoder().encode(resumes)
    }
}
