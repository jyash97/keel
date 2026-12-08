// HostRules.swift
// Layer: KeelCore / Sessions / rules (pure: values in, values out).
// "Which app does this agent run in, and does it have a terminal?" One table of the apps Keel knows (terminals,
// code editors, agent apps, terminal multiplexers) with every clue that names each of them: the .app folder, the
// bundle id, the TERM_PROGRAM value, and a piece of the program's own path (the Claude Code extension of an editor
// keeps its program in ~/.cursor/extensions/..., the Claude app in ~/Library/Application Support/Claude/...).
// `resolve` reads one session's clues in a fixed order and returns a `SessionHost`. The Jump rules
// (JumpTargetRules.swift), the session rows, the leftover origins (OriginResolver.fromEnv) and the terminal lookup
// (TerminalLocator) all read this one table, so they no longer disagree about what "vscode" means.
import Foundation

/// What kind of app hosts a session.
public enum HostKind: String, Equatable {
    /// A terminal app (Terminal, iTerm2, Warp, Ghostty ...).
    case terminal
    /// A code editor (VS Code, Cursor, Windsurf, Zed, a JetBrains IDE): its own terminal, or its chat panel.
    case editor
    /// An app built around an agent (the Claude app, the Codex app, Conductor).
    case agentApp
    /// tmux, screen or zellij: the session lives inside it, whichever terminal shows it.
    case multiplexer
    /// A Mac app that is not in the table, found in the parent chain by its .app folder.
    case otherApp
}

/// Where the person talks to the session.
public enum HostSurface: String, Equatable {
    /// A terminal: the session has a terminal device (a terminal app's tab, or an editor's own terminal).
    case terminal
    /// No terminal, and an app drives it: an editor's chat panel, or an agent app's window.
    case chatPanel
    /// Neither could be told.
    case unknown
}

/// One app of the table, with every clue that names it.
public struct HostApp: Equatable {
    /// The name people know it by: "Cursor", "iTerm2", "VS Code".
    public var name: String
    public var kind: HostKind
    /// Its bundle ids, the main one first.
    public var bundleIds: [String]
    /// A bundle id prefix that names a whole family ("com.jetbrains."), nil for most.
    public var bundleIdPrefix: String?
    /// The .app folder names without ".app" ("Visual Studio Code", "iTerm").
    public var appNames: [String]
    /// .app folder names that start with one of these belong to it too ("PyCharm CE").
    public var appNamePrefixes: [String]
    /// TERM_PROGRAM values it sets in its terminals ("iTerm.app").
    public var termPrograms: [String]
    /// Pieces of a program's path that only this app uses ("/.cursor/extensions/").
    public var pathMarkers: [String]
    /// Process names, for the multiplexers ("tmux").
    public var processNames: [String]
    /// Keel can pick the exact tab (AppleScript, by the tab's terminal device): Terminal and iTerm2 only.
    public var canSelectTab: Bool
    /// A label for the rows when it differs from `name` ("Claude app" for "Claude").
    public var shortLabel: String?
    /// A family entry (JetBrains): a session found through the .app folder is named after that folder ("PyCharm").
    public var usesOwnAppName: Bool

    init(_ name: String, _ kind: HostKind, ids: [String] = [], idPrefix: String? = nil, apps: [String] = [],
         appPrefixes: [String] = [], termPrograms: [String] = [], markers: [String] = [], processes: [String] = [],
         selectsTab: Bool = false, label: String? = nil, ownName: Bool = false) {
        self.name = name
        self.kind = kind
        self.bundleIds = ids
        self.bundleIdPrefix = idPrefix
        self.appNames = apps
        self.appNamePrefixes = appPrefixes
        self.termPrograms = termPrograms
        self.pathMarkers = markers
        self.processNames = processes
        self.canSelectTab = selectsTab
        self.shortLabel = label
        self.usesOwnAppName = ownName
    }

    /// True for one of its bundle ids (any case) or the family prefix.
    public func matches(bundleId: String) -> Bool {
        let id = bundleId.lowercased()
        if bundleIds.contains(where: { $0.lowercased() == id }) { return true }
        if let prefix = bundleIdPrefix?.lowercased(), id.hasPrefix(prefix) { return true }
        return false
    }

    /// True for one of its .app folder names (without ".app").
    public func matches(appName: String) -> Bool {
        appNames.contains(appName) || appNamePrefixes.contains(where: { appName.hasPrefix($0) })
    }
}

/// How Keel can find one app on the Mac to bring it forward: by its .app folder, its bundle ids, or its folder name.
public struct HostAppRef: Equatable {
    /// "Cursor", "iTerm2", "VS Code or Cursor".
    public var name: String
    /// Bundle ids to look for, in order (several when the clue names one of a few apps).
    public var bundleIds: [String]
    /// The .app folder name without ".app" ("Cursor"), when known.
    public var bundleName: String?
    /// The .app folder itself ("/Applications/Cursor.app"), when it was seen in the parent chain.
    public var bundlePath: String?
    /// Keel can pick the exact tab (Terminal, iTerm2).
    public var canSelectTab: Bool

    public init(name: String, bundleIds: [String], bundleName: String? = nil, bundlePath: String? = nil,
                canSelectTab: Bool = false) {
        self.name = name
        self.bundleIds = bundleIds
        self.bundleName = bundleName
        self.bundlePath = bundlePath
        self.canSelectTab = canSelectTab
    }

    /// False when nothing could find it (no bundle id, no folder name, no path).
    public var isFindable: Bool { !bundleIds.isEmpty || bundleName != nil || bundlePath != nil }
}

/// The app one session runs in, as `HostRules.resolve` found it.
public struct SessionHost: Equatable {
    /// "Cursor", "iTerm2", "tmux", "VS Code or Cursor", or the .app folder name of an app not in the table.
    public var name: String
    /// Bundle ids to look for, the best first. Empty when the clue named no id.
    public var bundleIds: [String]
    /// The .app folder name without ".app", when the app was found in the parent chain (or the table knows one).
    public var bundleName: String?
    /// The .app folder, when the app was found in the parent chain.
    public var bundlePath: String?
    public var kind: HostKind
    public var surface: HostSurface
    /// True when the table names the app; false for an app found only by its .app folder, and for "VS Code or Cursor".
    public var isKnown: Bool
    /// Keel can pick the exact tab (Terminal, iTerm2).
    public var canSelectTab: Bool
    /// The table's short label ("Claude app"), nil when it is the name.
    public var shortLabel: String?
    /// For a multiplexer: the app it was started from, as the session's environment says ("Terminal"). nil otherwise,
    /// or when the environment names no app of the table.
    public var outer: HostAppRef?
    /// The agent's program sits in an editor's extension folder (the editor's Claude Code extension started it).
    public var fromExtension: Bool

    public init(name: String, bundleIds: [String] = [], bundleName: String? = nil, bundlePath: String? = nil,
                kind: HostKind, surface: HostSurface, isKnown: Bool, canSelectTab: Bool = false,
                shortLabel: String? = nil, outer: HostAppRef? = nil, fromExtension: Bool = false) {
        self.name = name
        self.bundleIds = bundleIds
        self.bundleName = bundleName
        self.bundlePath = bundlePath
        self.kind = kind
        self.surface = surface
        self.isKnown = isKnown
        self.canSelectTab = canSelectTab
        self.shortLabel = shortLabel
        self.outer = outer
        self.fromExtension = fromExtension
    }

    /// The main bundle id, nil when none is known.
    public var bundleId: String? { bundleIds.first }

    /// How to find the app itself.
    public var app: HostAppRef {
        HostAppRef(name: name, bundleIds: bundleIds, bundleName: bundleName, bundlePath: bundlePath,
                   canSelectTab: canSelectTab)
    }

    /// An editor's chat panel (not its terminal).
    public var isEditorChat: Bool { kind == .editor && surface == .chatPanel }
}

public enum HostRules {
    /// How far up the parent chain the walk looks.
    static let maxSteps = 12

    static let vsCodeId = "com.microsoft.VSCode"
    static let cursorId = "com.todesktop.230313mzl4w4u92"

    /// Every app Keel can name. Order matters only where two entries could match the same clue (none today).
    public static let table: [HostApp] = [
        // Terminals
        HostApp("Terminal", .terminal, ids: ["com.apple.Terminal"], apps: ["Terminal"],
                termPrograms: ["Apple_Terminal"], selectsTab: true),
        HostApp("iTerm2", .terminal, ids: ["com.googlecode.iterm2"], apps: ["iTerm", "iTerm2"],
                termPrograms: ["iTerm.app"], selectsTab: true),
        HostApp("Warp", .terminal, ids: ["dev.warp.Warp-Stable", "dev.warp.Warp-Preview"], apps: ["Warp", "WarpPreview"],
                termPrograms: ["WarpTerminal"]),
        HostApp("Ghostty", .terminal, ids: ["com.mitchellh.ghostty"], apps: ["Ghostty"], termPrograms: ["ghostty"]),
        HostApp("WezTerm", .terminal, ids: ["com.github.wez.wezterm"], apps: ["WezTerm"], termPrograms: ["WezTerm"]),
        HostApp("kitty", .terminal, ids: ["net.kovidgoyal.kitty"], apps: ["kitty"], termPrograms: ["kitty"]),
        HostApp("Alacritty", .terminal, ids: ["org.alacritty"], apps: ["Alacritty"]),
        // Code editors. All the VS Code family set TERM_PROGRAM=vscode, so that value names none of them alone
        // (see `resolve`); their bundle ids and extension folders tell them apart.
        HostApp("VS Code", .editor, ids: [vsCodeId], apps: ["Visual Studio Code", "Code"],
                markers: ["/.vscode/extensions/"]),
        HostApp("VS Code Insiders", .editor, ids: ["com.microsoft.VSCodeInsiders"],
                apps: ["Visual Studio Code - Insiders", "Code - Insiders"], markers: ["/.vscode-insiders/extensions/"]),
        HostApp("VSCodium", .editor, ids: ["com.vscodium"], apps: ["VSCodium"], markers: ["/.vscode-oss/extensions/"]),
        HostApp("Cursor", .editor, ids: [cursorId], apps: ["Cursor"], markers: ["/.cursor/extensions/"]),
        HostApp("Windsurf", .editor, ids: ["com.exafunction.windsurf"], apps: ["Windsurf"],
                markers: ["/.windsurf/extensions/"]),
        HostApp("Zed", .editor, ids: ["dev.zed.Zed", "dev.zed.Zed-Preview"], apps: ["Zed", "Zed Preview"],
                termPrograms: ["zed"]),
        HostApp("JetBrains IDE", .editor, idPrefix: "com.jetbrains.",
                appPrefixes: ["IntelliJ IDEA", "PyCharm", "WebStorm", "GoLand", "PhpStorm", "RubyMine", "CLion",
                              "Rider", "DataGrip", "RustRover", "DataSpell", "Aqua", "Fleet"],
                ownName: true),
        // Agent apps
        HostApp("Conductor", .agentApp, ids: ["com.conductor.app"], apps: ["Conductor"],
                markers: ["/Application Support/com.conductor.app/bin/"]),
        HostApp("Claude", .agentApp, ids: ["com.anthropic.claudefordesktop"], apps: ["Claude"],
                markers: ["/Application Support/Claude/claude-code/"], label: "Claude app"),
        HostApp("Codex", .agentApp, ids: ["com.openai.codex"], apps: ["Codex"], label: "Codex app"),
        // Terminal multiplexers
        HostApp("tmux", .multiplexer, processes: ["tmux"]),
        HostApp("screen", .multiplexer, processes: ["screen"]),
        HostApp("zellij", .multiplexer, processes: ["zellij"])
    ]

    // MARK: - Lookups

    /// The table entry for a bundle id (any case), nil when none.
    public static func app(forBundleId id: String) -> HostApp? {
        guard !id.isEmpty else { return nil }
        return table.first { $0.matches(bundleId: id) }
    }

    /// The table entry for an .app folder name ("iTerm"), nil when none.
    public static func app(forAppName name: String) -> HostApp? {
        guard !name.isEmpty else { return nil }
        return table.first { $0.kind != .multiplexer && $0.matches(appName: name) }
    }

    /// The table entry for a TERM_PROGRAM value. nil for "vscode", which the whole VS Code family sets.
    public static func app(forTermProgram value: String) -> HostApp? {
        guard !value.isEmpty else { return nil }
        return table.first { $0.termPrograms.contains(value) }
    }

    /// The table entry whose path marker is in the program's path or its command line, nil when none.
    public static func app(forProgramPath path: String, commandLine: String = "") -> HostApp? {
        table.first { entry in
            entry.pathMarkers.contains { path.contains($0) || commandLine.contains($0) }
        }
    }

    /// The multiplexer a process name belongs to ("tmux" also for "tmux: server"), nil for any other name.
    public static func multiplexer(processName: String) -> HostApp? {
        let name = processName.lowercased()
        return table.first { entry in
            guard entry.kind == .multiplexer else { return false }
            // tmux may show as "tmux", "tmux: server" or a versioned name ("tmux-3.4"): any name that starts with it.
            if entry.name == "tmux" { return name.hasPrefix("tmux") }
            return entry.processNames.contains { name == $0 || name.hasPrefix($0 + ":") }
        }
    }

    // MARK: - Resolve

    /// The app a session runs in. Clues, in this order (the first that names an app wins):
    ///   1. a multiplexer (tmux, screen, zellij) in the parent chain: the session lives inside it;
    ///   2. the first process of the parent chain inside an .app bundle: the table's entry for that folder, else the
    ///      folder's own name (an app Keel does not know, such as an agent app that is not in the table);
    ///   3. a path marker in the agent's own program path or command line (an editor's extension folder, the Claude
    ///      app's or Conductor's folder): this still names the app after the parent chain is gone;
    ///   4. `__CFBundleIdentifier` from the environment (Terminal and iTerm2 start shells through /usr/bin/login, which
    ///      runs as root and is not in the scan, so the chain stops there);
    ///   5. `TERM_PROGRAM`: "vscode" with no bundle id that tells the family apart is "VS Code or Cursor".
    /// nil when no clue names an app.
    /// - chain: the root's parents, nearest first (`ProcessChain.ancestors`); only the first 12 are looked at.
    public static func resolve(root: ProcInfo, chain: [ProcInfo]) -> SessionHost? {
        let marker = app(forProgramPath: root.path, commandLine: root.commandLine)
        let fromExtension = marker?.kind == .editor
        let place = surface(of: root, fromExtension: fromExtension)
        let steps = Array(chain.prefix(maxSteps))

        // 1. A multiplexer: the app around it comes from the environment, which the server passed on.
        for step in steps {
            if let mux = multiplexer(processName: step.name) {
                return SessionHost(name: mux.name, kind: .multiplexer, surface: place, isKnown: true,
                                   outer: envApp(root)?.ref, fromExtension: fromExtension)
            }
        }

        // 2. The first .app in the chain.
        if let step = steps.first(where: { $0.bundleName != nil }), let folderName = step.bundleName {
            let path = ReportBuilder.bundlePath(of: step.path)
            if let entry = app(forAppName: folderName) {
                return host(entry, surface: place, bundleName: folderName, bundlePath: path,
                            name: entry.usesOwnAppName ? folderName : nil, fromExtension: fromExtension)
            }
            return SessionHost(name: folderName, bundleName: folderName, bundlePath: path, kind: .otherApp,
                               surface: place, isKnown: false, fromExtension: fromExtension)
        }

        // 3. A path marker in the agent's own program.
        if let entry = marker {
            return host(entry, surface: place, fromExtension: fromExtension)
        }

        // 4 and 5. The environment.
        if let found = envApp(root) {
            return host(found.entry, surface: place, bundleId: found.bundleId, fromExtension: fromExtension)
        }
        if let program = nonEmpty(root.envTermProgram) {
            if program == "vscode" {
                return SessionHost(name: "VS Code or Cursor", bundleIds: [vsCodeId, cursorId], kind: .editor,
                                   surface: place, isKnown: false, fromExtension: fromExtension)
            }
            // A terminal the table does not know, named by its own TERM_PROGRAM, found by the environment's bundle id.
            if let id = nonEmpty(root.envBundleId) {
                return SessionHost(name: program, bundleIds: [id], kind: .otherApp, surface: place, isKnown: false,
                                   fromExtension: fromExtension)
            }
        }
        return nil
    }

    /// Where the person talks to the session: a terminal when it has a terminal device; a chat panel when it has none
    /// and an app drives it (SDK flags in its arguments, or its program sits in an editor's extension folder);
    /// otherwise unknown.
    public static func surface(of root: ProcInfo, fromExtension: Bool) -> HostSurface {
        if root.hasTTY { return .terminal }
        if root.sdkDriven || fromExtension || StatusLineCheck.isHeadless(commandLine: root.commandLine) {
            return .chatPanel
        }
        return .unknown
    }

    /// The short name for rows: "Cursor chat" for an editor's chat panel, "Claude app" for the Claude app, else the
    /// app's name ("iTerm2", "Cursor", "tmux").
    public static func label(_ host: SessionHost) -> String {
        if host.isEditorChat { return host.name + " chat" }
        return host.shortLabel ?? host.name
    }

    /// "Claude Code in Cursor" for a session in an editor's chat panel; nil for every other session.
    public static func toolInHost(tool: String, host: SessionHost?) -> String? {
        guard let host = host, host.isEditorChat else { return nil }
        return "\(tool) in \(host.name)"
    }

    // MARK: - Helpers

    /// The table's app named by the environment: the bundle id first (it tells Cursor and Windsurf from VS Code),
    /// then TERM_PROGRAM. nil when neither names an app of the table.
    static func envApp(_ root: ProcInfo) -> (entry: HostApp, bundleId: String?, ref: HostAppRef)? {
        if let id = nonEmpty(root.envBundleId), let entry = app(forBundleId: id) {
            return (entry, id, ref(entry, bundleId: id))
        }
        if let program = nonEmpty(root.envTermProgram), let entry = app(forTermProgram: program) {
            return (entry, nil, ref(entry, bundleId: nil))
        }
        return nil
    }

    private static func ref(_ entry: HostApp, bundleId: String?) -> HostAppRef {
        HostAppRef(name: entry.name, bundleIds: ids(entry, first: bundleId), bundleName: entry.appNames.first,
                   canSelectTab: entry.canSelectTab)
    }

    private static func host(_ entry: HostApp, surface: HostSurface, bundleId: String? = nil, bundleName: String? = nil,
                             bundlePath: String? = nil, name: String? = nil, fromExtension: Bool) -> SessionHost {
        SessionHost(name: name ?? entry.name, bundleIds: ids(entry, first: bundleId),
                    bundleName: bundleName ?? entry.appNames.first, bundlePath: bundlePath, kind: entry.kind,
                    surface: surface, isKnown: true, canSelectTab: entry.canSelectTab, shortLabel: entry.shortLabel,
                    fromExtension: fromExtension)
    }

    /// The entry's ids with the one actually seen first.
    private static func ids(_ entry: HostApp, first: String?) -> [String] {
        guard let first = first else { return entry.bundleIds }
        return [first] + entry.bundleIds.filter { $0.lowercased() != first.lowercased() }
    }

    private static func nonEmpty(_ text: String?) -> String? {
        guard let text = text, !text.isEmpty else { return nil }
        return text
    }
}
