// GuardFileRules.swift
// Layer: KeelCore / SessionLimits / rules (pure: names, text and times, no file access).
// The guard files are how Keel tells `keel-guard.sh` that something is paused. One tiny text file per
// paused target, in ~/Library/Application Support/Keel/guard/:
//
//   claude-<key>    every Claude Code session of one profile folder
//   codex-<key>     every Codex session of one CODEX_HOME
//   session-<id>    one conversation (the per-conversation budget)
//   memory          every agent of every folder, while "Pause agents when memory is tight" holds
//
//   line 1: expiry, unix seconds        line 2: the sentence the agent prints
//
// <key> is the folder path WITHOUT a trailing slash with "_" written as "_u", "/" as "_s" and " " as "_w"
// (in that order). Unlike Paths.origKey (which turns "/" and " " into "_" and so gives
// "/a_b" and "/a/b" the same name) this is one-to-one, so two folders can never share a guard file.
// The guard script computes the same from CLAUDE_CONFIG_DIR / CODEX_HOME with
// `sed -e 's/_/_u/g' -e 's|/|_s|g' -e 's/ /_w/g'`. Keep the two in step. (Guard files are deleted at
// every launch and quit, so changing the scheme needs no migration.)
//
// Expiry: min(the window's reset time, now + 10 minutes). Keel rewrites the file while the pause still
// holds and less than 5 minutes remain, so if Keel quits or crashes every pause lapses within 10
// minutes on its own. The script ignores a file whose expiry has passed, and also one whose expiry is more than
// 20 minutes ahead (`maxAheadInScript`): Keel never writes that, so such a file is forged or broken, and no file can
// hold an agent for good (a same-user process that writes "paused until 2050" is ignored).
//
// The `memory` file has the same two lines but a different effect: on PreToolUse the script WAITS until the
// file is gone or expired and then lets the step run, so the agent carries on by itself. Keel rewrites it on
// every tick with an expiry about 2 minutes ahead, so a quit or a crash lifts the hold within 2 minutes.
// A limit pause (the three kinds above) always wins over it.
//
// The reason is pasted into JSON by a shell script that has no JSON library, so it must hold nothing
// that needs escaping: no quote, no backslash, no control character, one line, at most 280 UTF-8 bytes
// (the script cuts at 300).
import Foundation

public enum GuardFileRules {
    /// A pause file is good for this long unless the window resets sooner.
    public static let lifetime: TimeInterval = 10 * 60
    /// Rewrite the file while the pause holds and less than this remains.
    public static let refreshWhenLessThan: TimeInterval = 5 * 60
    /// The script ignores a file whose expiry is further ahead than this (`now + 1200` in `keel-guard.sh`). Longer
    /// than `lifetime` and `memoryLifetime`, so every file Keel writes counts.
    public static let maxAheadInScript: TimeInterval = 20 * 60
    /// The longest reason, in UTF-8 bytes.
    public static let maxReasonBytes = 280

    /// The name of the one global memory file.
    public static let memoryFileName = "memory"
    /// A memory hold is good for this long; Keel renews it on every tick while the hold lasts.
    public static let memoryLifetime: TimeInterval = 2 * 60
    /// Rewrite the memory file when less than this remains (ticks are at most 15 s apart).
    public static let memoryRefreshWhenLessThan: TimeInterval = 90

    // MARK: - Names

    /// "/Users/me/.claude-work" -> "_sUsers_sme_s.claude-work"; "/Users/me/a_b" -> "_sUsers_sme_sa_ub".
    /// A trailing "/" is ignored, as in the script. One-to-one: the "_" is escaped first.
    public static func key(forFolder folder: String) -> String {
        withoutTrailingSlashes(folder)
            .replacingOccurrences(of: "_", with: "_u")
            .replacingOccurrences(of: "/", with: "_s")
            .replacingOccurrences(of: " ", with: "_w")
    }

    /// The folder without trailing slashes ("/" alone stays).
    public static func withoutTrailingSlashes(_ folder: String) -> String {
        var clean = folder
        while clean.count > 1 && clean.hasSuffix("/") { clean.removeLast() }
        return clean
    }

    /// Keeps only letters, digits, "_" and "-" (what the script keeps of a session id).
    public static func sanitizedId(_ id: String) -> String {
        var kept = ""
        for scalar in id.unicodeScalars where isSafeIdScalar(scalar) { kept.unicodeScalars.append(scalar) }
        return kept
    }

    private static func isSafeIdScalar(_ scalar: Unicode.Scalar) -> Bool {
        let v = scalar.value
        if v >= 48 && v <= 57 { return true }      // 0-9
        if v >= 65 && v <= 90 { return true }      // A-Z
        if v >= 97 && v <= 122 { return true }     // a-z
        return v == 95 || v == 45                  // _ and -
    }

    /// The file name for a target, or nil when a conversation id has nothing left after cleaning.
    public static func fileName(for target: PauseTarget) -> String? {
        switch target {
        case .claudeProfile(let dir): return "claude-" + key(forFolder: dir)
        case .codexHome(let dir): return "codex-" + key(forFolder: dir)
        case .conversation(_, let id):
            let clean = sanitizedId(id)
            return clean.isEmpty ? nil : "session-" + clean
        }
    }

    // MARK: - Text

    /// One safe line: control characters (new lines, tabs ...) become spaces, quotes and backslashes
    /// are removed, runs of spaces shrink to one, and the result is cut to `maxReasonBytes` bytes at a
    /// character boundary. Never returns an empty string.
    public static func sanitizedReason(_ text: String) -> String {
        var cleaned = String.UnicodeScalarView()
        var lastWasSpace = true      // also trims leading spaces
        for scalar in text.unicodeScalars {
            if scalar == "\"" || scalar == "\\" { continue }
            let isControl = scalar.value < 32 || scalar.value == 127 || (scalar.value >= 0x80 && scalar.value < 0xA0)
            if isControl || scalar == " " {
                if !lastWasSpace { cleaned.append(" ") }
                lastWasSpace = true
            } else {
                cleaned.append(scalar)
                lastWasSpace = false
            }
        }
        var result = String(cleaned)
        while result.hasSuffix(" ") { result.removeLast() }
        // Cut by whole characters until it fits.
        while result.utf8.count > maxReasonBytes { result.removeLast() }
        while result.hasSuffix(" ") { result.removeLast() }
        return result.isEmpty ? "Keel paused this agent. Resume it in Keel." : result
    }

    /// The file's content: the expiry on line 1, the reason on line 2.
    public static func fileText(expiry: Date, reason: String) -> String {
        "\(expiry.timeIntervalSince1970.isFinite ? Int(expiry.timeIntervalSince1970.rounded(.down)) : 0)\n\(sanitizedReason(reason))\n"
    }

    // MARK: - Time

    /// min(reset time, now + 10 minutes). A reset time that is not in the future gives now + 1 minute
    /// (the pause is about to be recomputed anyway).
    public static func expiry(resetsAt: Date?, now: Date) -> Date {
        let cap = now.addingTimeInterval(lifetime)
        guard let reset = resetsAt else { return cap }
        if reset <= now { return now.addingTimeInterval(60) }
        return min(reset, cap)
    }

    /// True when the file on disk should be written again: it does not exist, says something else, or is
    /// about to lapse, or the pause now ends sooner than the file says (the reset time moved earlier).
    public static func needsWrite(existing: (expiry: Date, reason: String)?, desiredExpiry: Date,
                                  desiredReason: String, now: Date) -> Bool {
        guard let current = existing else { return true }
        if current.reason != sanitizedReason(desiredReason) { return true }
        // The pause now ends sooner than the file says (the reset time moved earlier).
        if desiredExpiry < current.expiry { return true }
        // About to lapse AND there is a later expiry to move to. Near a window's reset the expiry IS the
        // reset time and cannot move, so the file is left alone (no rewrite on every tick).
        return current.expiry.timeIntervalSince(now) < refreshWhenLessThan && desiredExpiry > current.expiry
    }

    // MARK: - The memory file

    /// now + 2 minutes.
    public static func memoryExpiry(now: Date) -> Date {
        now.addingTimeInterval(memoryLifetime)
    }

    /// True when the memory file should be written: none written yet, a different sentence, or less than
    /// `memoryRefreshWhenLessThan` left.
    public static func memoryNeedsWrite(existing: (expiry: Date, reason: String)?, desiredReason: String,
                                        now: Date) -> Bool {
        guard let current = existing else { return true }
        if current.reason != sanitizedReason(desiredReason) { return true }
        return current.expiry.timeIntervalSince(now) < memoryRefreshWhenLessThan
    }
}
