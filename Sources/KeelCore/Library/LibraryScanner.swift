// LibraryScanner.swift
// Layer: KeelCore / Library (service). The one entry point of the inventory.
// `scan(context:)` reads the agent folders (see LibraryReaders.swift for exactly which), hashes every
// item, runs the security scan and the suggestion rules, and returns a `LibrarySnapshot`.
// It is read-only: it never installs, edits or deletes anything, never runs a script, never uses
// the network. Call it from a background queue; it can take a moment on a big setup.
//
// The scanner object keeps three things between scans, all in memory only: the file hash cache
// (LibraryHasher), the MCP servers of ~/.claude.json (ClaudeJSONCache) and the text findings of
// items that did not change (FindingsCache). So a rescan only re-reads what changed.
import Foundation
import Darwin

/// What to look at. The app fills it from state it already has; the scanner crawls nothing new.
public struct LibraryScanContext {
    /// Claude Code config folders (`~/.claude` and the others Keel knows).
    public var claudeProfiles: [ClaudeProfile]
    /// Extra Codex homes seen on running Codex processes (besides $CODEX_HOME or ~/.codex).
    public var codexHomes: [String]
    /// Repos Keel already knows (from the Workspace scan).
    public var repoPaths: [String]
    /// What the last scan (or the saved copy of it) showed. Used only when `~/.claude.json` cannot be
    /// read at all (Claude Code is saving it and the scanner has no copy in memory yet): the MCP
    /// servers of this snapshot are then kept, so they do not all turn into "Missing".
    public var previous: LibrarySnapshot?

    public init(claudeProfiles: [ClaudeProfile], codexHomes: [String] = [], repoPaths: [String] = [],
                previous: LibrarySnapshot? = nil) {
        self.claudeProfiles = claudeProfiles
        self.codexHomes = codexHomes
        self.repoPaths = repoPaths
        self.previous = previous
    }
}

public final class LibraryScanner {
    private let paths: Paths
    private let hasher = LibraryHasher()
    private let claudeCache = ClaudeJSONCache()
    private let findingsCache = FindingsCache()
    /// How long to wait before trying `~/.claude.json` again after a read that failed (seconds).
    private let retryDelay: TimeInterval

    public init(paths: Paths = .standard, retryDelay: TimeInterval = 0.3) {
        self.paths = paths
        self.retryDelay = max(0, min(retryDelay, 2))
    }

    /// The number of file hashes remembered between scans (for tests).
    public var cachedFileHashes: Int { hasher.cachedFileCount }

    /// The number of remembered ~/.claude.json files (for tests; 0 or 1 per Claude profile).
    public var cachedClaudeConfigs: Int { claudeCache.count }

    /// The number of remembered item findings (for tests).
    public var cachedFindingSets: Int { findingsCache.count }

    /// Forgets the three in-memory caches (file hashes, `~/.claude.json` servers, item findings). The app
    /// calls it when the panel closes, so a closed panel holds none of them; the next scan then reads
    /// everything once. Safe from any queue (each cache has its own lock); call it on the library queue
    /// so it never runs in the middle of a scan.
    public func dropCaches() {
        hasher.dropCache()
        claudeCache.removeAll()
        findingsCache.removeAll()
    }

    /// Asks macOS to take freed pages back (the scan's temporary buffers). Call once on the library queue
    /// after a scan; it does not touch live data.
    public static func returnFreedMemoryToSystem() {
        _ = malloc_zone_pressure_relief(nil, 0)
    }

    public func scan(context: LibraryScanContext, now: Date = Date()) -> LibrarySnapshot {
        let collector = LibraryCollector(home: paths.home, hasher: hasher, claudeCache: claudeCache,
                                         findingsCache: findingsCache, previous: context.previous,
                                         retryDelay: retryDelay)

        // The default profile (~/.claude) is always looked at, even before Keel has discovered it.
        var profiles = context.claudeProfiles
        let defaultDir = ProfileDiscovery.normalize(paths.defaultClaudeDir)
        if !profiles.contains(where: { ProfileDiscovery.normalize($0.dir) == defaultDir }) {
            profiles.insert(ClaudeProfile(dir: defaultDir, label: "Default", colorIndex: 0,
                                          isConnected: false, isDefault: true), at: 0)
        }

        hasher.beginScan()
        claudeCache.beginScan()
        findingsCache.beginScan()
        autoreleasepool { () -> Void in
            for profile in profiles {
                collector.readClaude(profile: profile, paths: paths)
            }

            var codexHomes: [String] = [ProfileDiscovery.normalize(paths.codexHome)]
            for extra in context.codexHomes {
                let clean = ProfileDiscovery.normalize(extra)
                if !clean.isEmpty && !codexHomes.contains(clean) { codexHomes.append(clean) }
            }
            for (index, dir) in codexHomes.enumerated() {
                let label = index == 0 ? "Default" : LibraryPathRules.lastComponent(dir)
                collector.readCodex(dir: dir, label: label, isPrimary: index == 0)
            }

            collector.readGemini(paths: paths)
            collector.readCursor(paths: paths)

            var seen = Set<String>()
            let repos = context.repoPaths.map { ProfileDiscovery.normalize($0) }.filter { !$0.isEmpty }.sorted()
            for repo in repos where !seen.contains(repo) {
                seen.insert(repo)
                collector.readRepo(repo)
            }
        }
        hasher.finishScan()
        claudeCache.finishScan()
        findingsCache.finishScan()

        let labels = profiles.filter { collector.isDirectory($0.dir) }.map { $0.label }
        return collector.snapshot(claudeLabels: labels, now: now)
    }
}
