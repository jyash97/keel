// ProfileDiscovery.swift
// Layer: KeelCore / Usage / services.
// Finds Claude Code config directories: ~/.claude, every ~/.claude-* folder that looks like a
// Claude Code profile (it has settings.json, .claude.json, .credentials.json or projects/), plus any
// CLAUDE_CONFIG_DIR seen in running processes or status files.
import Foundation

public struct ProfileDiscovery {
    private let paths: Paths

    public init(paths: Paths = .standard) {
        self.paths = paths
    }

    /// - extraDirs: config dirs observed elsewhere (process environments, status files).
    /// - isConnected: asks whether a dir already has Keel connected (ClaudeIntegration.isConnected).
    public func discover(extraDirs: [String], config: Config, isConnected: (String) -> Bool) -> [ClaudeProfile] {
        let fm = FileManager.default
        var dirs: [String] = []

        func add(_ dir: String, requireMarker: Bool = false) {
            let clean = ProfileDiscovery.normalize(dir)
            guard !clean.isEmpty, !dirs.contains(clean) else { return }
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: clean, isDirectory: &isDir), isDir.boolValue else { return }
            if requireMarker && !ProfileDiscovery.looksLikeClaudeProfile(clean) { return }
            dirs.append(clean)
        }

        add(paths.defaultClaudeDir)
        // A folder like ~/.claude-code-router or ~/.claude-squad belongs to some other tool. A
        // ~/.claude-* folder only counts when it has files Claude Code itself creates.
        if let names = try? fm.contentsOfDirectory(atPath: paths.home) {
            for name in names.sorted() where name.hasPrefix(".claude-") {
                add(paths.home + "/" + name, requireMarker: true)
            }
        }
        // Folders seen in a running Claude process or a status file are certainly profiles.
        for extra in extraDirs { add(extra) }

        // Default first, then the rest alphabetically.
        let defaultDir = paths.defaultClaudeDir
        let ordered = dirs.sorted { a, b in
            if a == defaultDir { return true }
            if b == defaultDir { return false }
            return a < b
        }

        return ordered.enumerated().map { index, dir in
            ClaudeProfile(dir: dir,
                          label: config.profileLabels[dir] ?? ProfileDiscovery.defaultLabel(forDir: dir, home: paths.home),
                          colorIndex: config.profileColors[dir] ?? (index % 3),
                          isConnected: isConnected(dir),
                          isDefault: dir == defaultDir)
        }
    }

    /// True when the folder holds something Claude Code writes: settings.json, .claude.json,
    /// .credentials.json or a projects folder.
    static func looksLikeClaudeProfile(_ dir: String) -> Bool {
        let fm = FileManager.default
        return ["settings.json", ".claude.json", ".credentials.json", "projects"].contains { name in
            fm.fileExists(atPath: dir + "/" + name)
        }
    }

    /// Removes a trailing slash.
    public static func normalize(_ dir: String) -> String {
        var d = dir.trimmingCharacters(in: .whitespacesAndNewlines)
        while d.count > 1 && d.hasSuffix("/") { d.removeLast() }
        return d
    }

    /// The key two spellings of one folder share, for MATCHING only: `normalize`, then every run of "/" made one
    /// ("/Users/me//.claude-work/" and "/Users/me/.claude-work" give the same key). Never store or export it:
    /// Claude Code names its Keychain entry after a hash of CLAUDE_CONFIG_DIR exactly as written, so the text a
    /// folder was given in stays the text Keel writes back.
    public static func matchKey(_ dir: String) -> String {
        let trimmed = normalize(dir)
        var out = ""
        var lastWasSlash = false
        for character in trimmed {
            if character == "/" {
                if lastWasSlash { continue }
                lastWasSlash = true
            } else {
                lastWasSlash = false
            }
            out.append(character)
        }
        // A run of slashes at the end ("/a//") was collapsed to one: take that one off too ("/" alone stays).
        while out.count > 1 && out.hasSuffix("/") { out.removeLast() }
        return out
    }

    /// "Default" for ~/.claude; ".claude-work" -> "Work"; anything else -> its folder name capitalised.
    public static func defaultLabel(forDir dir: String, home: String) -> String {
        if dir == home + "/.claude" { return "Default" }
        let last = URL(fileURLWithPath: dir).lastPathComponent
        var name = last
        if name.hasPrefix(".claude-") {
            name = String(name.dropFirst(".claude-".count))
        } else if name.hasPrefix(".claude") {
            name = String(name.dropFirst(".claude".count))
        }
        if name.isEmpty { name = last }
        return name.prefix(1).uppercased() + name.dropFirst()
    }
}
