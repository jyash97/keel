// CodexRolloutMetaReader.swift
// Layer: KeelCore / Codex / services.
// Reads the first line of a Codex rollout file and hands it to CodexRolloutMeta. At most 256 KB are
// read (the first line, the `session_meta`, holds the base instructions and can be long), and only the
// bytes up to the first line break are looked at. Nothing of the line is kept except the facts
// CodexRolloutMeta names; a failure (no file, nothing written yet, a line cut by the limit) is nil.
import Foundation

enum CodexRolloutMetaReader {
    /// The most bytes read from the start of a file.
    static let headBytes = 256 * 1024

    static func read(path: String) -> CodexRolloutMeta? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { _ = try? handle.close() }
        guard let head = try? handle.read(upToCount: headBytes), !head.isEmpty else { return nil }
        let line = head.prefix(while: { $0 != 10 })
        return CodexRolloutMeta.parse(firstLine: Data(line), fileName: path)
    }
}
