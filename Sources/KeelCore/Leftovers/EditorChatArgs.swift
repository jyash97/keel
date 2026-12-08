// EditorChatArgs.swift
// Layer: KeelCore / Leftovers / rules (pure: values in, values out; no clock, no IO).
// Two facts about a Claude Code process, read from its FULL arguments once (ProcessScanner keeps only a redacted,
// 160-character command line, and the extension's flags sit far beyond that):
//   - which conversation it continues: the Claude Code extension of Cursor and VS Code starts
//     `.../native-binary/claude --output-format stream-json ... --resume=<session id> ...` (or `--resume <id>`). Two
//     live processes with the same id are two copies of one chat (after an extension-host restart the older copy is
//     left behind), and the id names the chat's transcript file (`TranscriptClock`);
//   - the signature of a spare worker that older extension builds started ahead of time and leaked:
//     `--model default` together with `--max-thinking-tokens 0`, and no conversation id.
// The id is checked before anything uses it (hex digits and dashes, 8 to 64 characters), so a path is never built from
// anything else in the arguments.
import Foundation

public enum EditorChatArgs {
    /// The shortest and longest id taken (a UUID is 36 characters).
    public static let idMinLength = 8
    public static let idMaxLength = 64

    /// True for a value shaped like a Claude Code session id: 8 to 64 characters, only hex digits and dashes, at least
    /// one hex digit. Never a path ("/", "."), never a word.
    public static func isSessionId(_ text: String) -> Bool {
        guard text.count >= idMinLength, text.count <= idMaxLength else { return false }
        var hasDigit = false
        for char in text {
            if char == "-" { continue }
            guard char.isASCII, char.isHexDigit else { return false }
            hasDigit = true
        }
        return hasDigit
    }

    /// The conversation a Claude Code process continues: the value of `--resume=<id>` or `--resume <id>` (else of
    /// `--session-id`, either spelling). With `--fork-session` the resumed id is NOT this process's conversation (a
    /// fork writes a new one), so only `--session-id` counts then. nil when there is none, or when the value is not
    /// shaped like an id (`isSessionId`): a bare `--resume` opens the picker and is followed by another flag.
    public static func sessionId(args: [String]) -> String? {
        var resume: String?
        var explicit: String?
        var forks = false
        var index = 1
        while index < args.count {
            let arg = args[index]
            if arg == "--fork-session" {
                forks = true
            } else if let found = flagValue("--resume", in: args, at: index) {
                if resume == nil { resume = found }
            } else if let found = flagValue("--session-id", in: args, at: index) {
                if explicit == nil { explicit = found }
            }
            index += 1
        }
        let picked = forks ? explicit : (resume ?? explicit)
        guard let id = picked, isSessionId(id) else { return nil }
        return id
    }

    /// True for the signature of a spare worker the extension started ahead of time: `--model default` and
    /// `--max-thinking-tokens 0` (either spelling), and no conversation id (`sessionId`).
    public static func isSpareWorker(args: [String]) -> Bool {
        var defaultModel = false
        var noThinking = false
        var index = 1
        while index < args.count {
            if flagValue("--model", in: args, at: index) == "default" { defaultModel = true }
            if flagValue("--max-thinking-tokens", in: args, at: index) == "0" { noThinking = true }
            index += 1
        }
        return defaultModel && noThinking && sessionId(args: args) == nil
    }

    /// The value of `flag` when `args[index]` is `flag=value`, or `flag` followed by a value that is not a flag. nil
    /// otherwise.
    static func flagValue(_ flag: String, in args: [String], at index: Int) -> String? {
        guard index < args.count else { return nil }
        let arg = args[index]
        let prefix = flag + "="
        if arg.hasPrefix(prefix) { return String(arg.dropFirst(prefix.count)) }
        guard arg == flag, index + 1 < args.count else { return nil }
        let next = args[index + 1]
        return next.hasPrefix("-") ? nil : next
    }
}
