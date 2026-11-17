// ConfigStore.swift
// Layer: KeelCore / Core / services.
// Loads and saves Config as pretty JSON at ~/Library/Application Support/Keel/config.json.
// A file that cannot be read is kept aside as config.json.bad before defaults are used.
import Foundation

public protocol ConfigStoring {
    func load() -> Config
    func save(_ config: Config)
}

public final class ConfigStore: ConfigStoring {
    private let paths: Paths

    /// Set by `load()` when config.json exists but could not be read. The file is kept aside
    /// first (see `keepAside`), so Keel never overwrites it silently. Nil when all was well.
    public private(set) var loadProblem: String?

    public init(paths: Paths = .standard) {
        self.paths = paths
    }

    /// A missing file gives the defaults. A file that cannot be read also gives the defaults, but
    /// Keel first keeps a copy of it as config.json.bad and sets `loadProblem`. It never throws.
    public func load() -> Config {
        loadProblem = nil
        guard let data = FileManager.default.contents(atPath: paths.configFile) else { return Config() }
        if let config = try? JSONDecoder().decode(Config.self, from: data) { return config }
        // An empty file is not a mistake worth reporting.
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return Config() }
        if let copy = keepAside(data) {
            loadProblem = "Keel could not read config.json, so it started with default settings. Your file was kept as \(URL(fileURLWithPath: copy).lastPathComponent)."
        } else {
            loadProblem = "Keel could not read config.json and could not keep a copy of it, so it started with default settings."
        }
        return Config()
    }

    /// Copies the unreadable file next to it: config.json.bad, or config.json.bad2 ... when an
    /// older, different copy is already there (an older copy is never overwritten, and the same
    /// bytes are never copied twice). Owner-only. Returns the path of the copy, or nil.
    private func keepAside(_ data: Data) -> String? {
        let fm = FileManager.default
        var lastPath = paths.configFile + ".bad"
        for number in 1...9 {
            let path = number == 1 ? paths.configFile + ".bad" : paths.configFile + ".bad\(number)"
            lastPath = path
            if let existing = fm.contents(atPath: path) {
                if existing == data { return path }
                continue
            }
            if fm.createFile(atPath: path, contents: data, attributes: [.posixPermissions: 0o600]) { return path }
            return nil
        }
        // Nine different copies already: replace the last one rather than lose the new file.
        do {
            try data.write(to: URL(fileURLWithPath: lastPath), options: .atomic)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: lastPath)
            return lastPath
        } catch {
            return nil
        }
    }

    public func save(_ config: Config) {
        do {
            try paths.ensureSupportDirs()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            let data = try encoder.encode(config)
            try data.write(to: URL(fileURLWithPath: paths.configFile), options: .atomic)
            // Owner-only, like the other files in this folder.
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: paths.configFile)
        } catch {
            // Settings are a convenience; failing to save must never crash the app.
        }
    }
}
