// ProcArgsParser.swift
// Layer: KeelCore / Memory / rules (pure).
// Parses the raw bytes returned by sysctl(KERN_PROCARGS2). Layout of that buffer:
//   Int32 argc | exec path\0 | padding \0\0... | arg0\0 arg1\0 ... argN\0 | env0\0 env1\0 ...
// Only the environment variables named in `keepEnv` are kept, so memory use stays tiny.
import Foundation

public struct ParsedProcArgs: Equatable {
    public var execPath: String
    public var args: [String]
    public var env: [String: String]

    public init(execPath: String, args: [String], env: [String: String]) {
        self.execPath = execPath
        self.args = args
        self.env = env
    }
}

public enum ProcArgsParser {
    /// The first two name the agent profile; the rest are "who started me" hints for leftovers
    /// (see OriginResolver.fromEnv) and for the app a session runs in (`__CFBundleIdentifier` and
    /// `TERM_PROGRAM`, see HostRules). Only names of folders and apps: never add a key that can hold a secret.
    public static let defaultEnvKeys: Set<String> = ["CLAUDE_CONFIG_DIR", "CODEX_HOME", "TERM_PROGRAM",
                                                     "__CFBundleIdentifier", "CLAUDECODE", "VSCODE_PID"]

    public static func parse(bytes: [UInt8], keepEnv: Set<String> = defaultEnvKeys) -> ParsedProcArgs? {
        guard bytes.count >= 4 else { return nil }

        // First 4 bytes: argc in native byte order (little endian on every Mac Keel supports).
        let argc = Int(bytes[0]) | (Int(bytes[1]) << 8) | (Int(bytes[2]) << 16) | (Int(bytes[3]) << 24)
        guard argc >= 0, argc < 10_000 else { return nil }

        var index = 4

        // Executable path, terminated by NUL.
        let execPath = readCString(bytes, &index)

        // Skip the NUL padding between the exec path and argv[0].
        while index < bytes.count && bytes[index] == 0 { index += 1 }

        // argc arguments.
        var args: [String] = []
        var read = 0
        while read < argc && index < bytes.count {
            args.append(readCString(bytes, &index))
            read += 1
        }

        // Everything after is "KEY=value" environment strings.
        var env: [String: String] = [:]
        while index < bytes.count {
            let entry = readCString(bytes, &index)
            if entry.isEmpty { continue }
            guard let eq = entry.firstIndex(of: "=") else { continue }
            let key = String(entry[entry.startIndex..<eq])
            if keepEnv.contains(key) {
                env[key] = String(entry[entry.index(after: eq)...])
            }
        }
        return ParsedProcArgs(execPath: execPath, args: args, env: env)
    }

    /// Reads bytes up to the next NUL (or the end), moves `index` past the NUL.
    private static func readCString(_ bytes: [UInt8], _ index: inout Int) -> String {
        let start = index
        while index < bytes.count && bytes[index] != 0 { index += 1 }
        let text = String(decoding: bytes[start..<index], as: UTF8.self)
        if index < bytes.count { index += 1 } // skip the NUL itself
        return text
    }
}
