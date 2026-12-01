// AccountModels.swift
// Layer: KeelCore / Accounts (models). Plain values, no logic beyond tolerant decoding.
//
// An ACCOUNT is "a Claude profile folder plus the Codex folder that goes with it", with a name and a
// colour. Switching accounts means: new terminals export CLAUDE_CONFIG_DIR and CODEX_HOME for that
// account. Keel never touches a login: no Keychain, no token files (see README.md next to this file).
//
// For a React/TypeScript reader: `Account` is the `interface Account` that lives in config.json
// (like a persisted Redux slice); `Codable` is the JSON (de)serializer, and the custom `init(from:)`
// is a lenient zod-style parse that drops a broken entry instead of failing the whole file.
import Foundation

// MARK: - Account

public struct Account: Equatable, Codable, Identifiable {
    /// Stable slug ("default", "work", "client-x"). Never changes when the label is renamed.
    public var id: String
    /// What the user sees: "Work".
    public var label: String
    /// 0...2, the same three colours as the old profile dots (Tk.profile).
    public var colorIndex: Int
    /// Absolute folder CLAUDE_CONFIG_DIR points at (~/.claude or ~/.claude-work).
    public var claudeDir: String
    /// Absolute folder CODEX_HOME points at, or nil = no pairing: CODEX_HOME is cleared for this account, so Codex uses ~/.codex.
    public var codexHome: String?
    /// True for the account that uses ~/.claude (no CLAUDE_CONFIG_DIR needed).
    public var isDefault: Bool

    public init(id: String, label: String, colorIndex: Int, claudeDir: String, codexHome: String?,
                isDefault: Bool) {
        self.id = id
        self.label = label
        self.colorIndex = min(max(colorIndex, 0), 2)
        self.claudeDir = claudeDir
        self.codexHome = codexHome
        self.isDefault = isDefault
    }

    private enum CodingKeys: String, CodingKey {
        case id, label, colorIndex, claudeDir, codexHome, isDefault
    }

    /// Tolerant decoder. An entry without an id or without an absolute Claude folder cannot be used
    /// and throws (Config drops that one entry and keeps the rest). Everything else falls back:
    /// no label gives the id, a bad colour is clamped, a relative Codex folder means no pairing (nil).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawId = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? ""
        let rawDir = ProfileDiscovery.normalize((try? c.decodeIfPresent(String.self, forKey: .claudeDir)) ?? "")
        guard !rawId.isEmpty, rawDir.hasPrefix("/") else {
            throw DecodingError.dataCorrupted(DecodingError.Context(
                codingPath: decoder.codingPath,
                debugDescription: "An account needs an id and an absolute Claude folder"))
        }
        let rawLabel = AccountRules.cleanLabel((try? c.decodeIfPresent(String.self, forKey: .label)) ?? "")
        let color = (try? c.decodeIfPresent(Int.self, forKey: .colorIndex)) ?? 0
        let codex: String? = try? c.decodeIfPresent(String.self, forKey: .codexHome)
        var codexClean: String? = nil
        if let value = codex {
            let normalized = ProfileDiscovery.normalize(value)
            if normalized.hasPrefix("/") { codexClean = normalized }
        }
        id = rawId
        label = rawLabel.isEmpty ? rawId : rawLabel
        colorIndex = min(max(color, 0), 2)
        claudeDir = rawDir
        codexHome = codexClean
        isDefault = (try? c.decodeIfPresent(Bool.self, forKey: .isDefault)) ?? false
    }
}

// MARK: - What Keel read about an account (in memory only)

/// The three fields Keel reads from `.claude.json` → `oauthAccount`. Nothing else is kept.
public struct ClaudeIdentity: Equatable {
    public var emailAddress: String?
    public var displayName: String?
    public var organizationName: String?

    public init(emailAddress: String? = nil, displayName: String? = nil, organizationName: String? = nil) {
        self.emailAddress = emailAddress
        self.displayName = displayName
        self.organizationName = organizationName
    }

    public var isEmpty: Bool {
        emailAddress == nil && displayName == nil && organizationName == nil
    }
}

/// What `codex login status` said (or the fallback said when the command could not be used).
public enum CodexLoginState: String, Equatable {
    case loggedIn
    case notLoggedIn
    case unknown
}

// MARK: - Terminals, shells, editors

/// Settings → Accounts → "Open terminal in". Automatic = Terminal, unless iTerm2 hosts more of your
/// sessions than Terminal does.
public enum TerminalChoice: String, Codable, Equatable, CaseIterable {
    case automatic
    case terminal
    case iterm2
}

/// The terminal app a new window opens in.
public enum TerminalApp: String, Equatable {
    case terminal
    case iterm2

    public var bundleId: String {
        switch self {
        case .terminal: return "com.apple.Terminal"
        case .iterm2: return "com.googlecode.iterm2"
        }
    }

    public var displayName: String {
        switch self {
        case .terminal: return "Terminal"
        case .iterm2: return "iTerm2"
        }
    }
}

/// Everything the App layer needs to open one terminal window: which app, the line to type into
/// the new shell, and the tab title.
public struct TerminalLaunch: Equatable {
    public var app: TerminalApp
    public var command: String
    public var title: String

    public init(app: TerminalApp, command: String, title: String) {
        self.app = app
        self.command = command
        self.title = title
    }
}

/// The user's shell, as far as the shell hook cares.
public enum ShellKind: String, Equatable {
    case zsh
    case bash
    case fish
    /// Anything else (nu, tcsh, and /bin/sh, which reads only ~/.profile): Keel cannot connect it,
    /// the user adds the line themselves.
    case other

    public var displayName: String {
        switch self {
        case .zsh: return "zsh"
        case .bash: return "bash"
        case .fish: return "fish"
        case .other: return "your shell"
        }
    }

    /// "/bin/zsh" gives .zsh. A missing or empty path gives .zsh (the macOS default); an
    /// unknown name, and "sh" (a login sh reads only ~/.profile, not the bash files), gives .other.
    public static func detect(shellPath: String?) -> ShellKind {
        guard let path = shellPath, !path.isEmpty else { return .zsh }
        let name = URL(fileURLWithPath: path).lastPathComponent
        switch name {
        case "zsh": return .zsh
        case "bash": return .bash
        case "fish": return .fish
        default: return .other
        }
    }

    /// $SHELL, or the login shell macOS has on record for this user.
    public static func loginShellPath(environment: [String: String]) -> String? {
        if let value = environment["SHELL"], !value.isEmpty { return value }
        if let entry = getpwuid(getuid()), let shell = entry.pointee.pw_shell {
            return String(cString: shell)
        }
        return nil
    }
}

/// A code editor that keeps the account it started with until it is restarted.
public struct EditorApp: Equatable, Identifiable {
    public var id: String { bundleId }
    public var bundleId: String
    public var name: String

    public init(bundleId: String, name: String) {
        self.bundleId = bundleId
        self.name = name
    }

    /// The editors Keel offers to restart after a switch.
    public static let known: [EditorApp] = [
        EditorApp(bundleId: "com.microsoft.VSCode", name: "VS Code"),
        EditorApp(bundleId: "com.microsoft.VSCodeInsiders", name: "VS Code Insiders"),
        EditorApp(bundleId: "com.todesktop.230313mzl4w4u92", name: "Cursor"),
        EditorApp(bundleId: "com.exafunction.windsurf", name: "Windsurf")
    ]
}

// MARK: - Proposals and errors

/// What "Add account" would create, shown on the confirm card before anything is made.
public struct AccountProposal: Equatable {
    public var id: String
    public var label: String
    public var claudeDir: String
    public var codexHome: String
    /// False when the folder already exists (then it is used as it is, never changed).
    public var createClaudeDir: Bool
    public var createCodexHome: Bool

    public init(id: String, label: String, claudeDir: String, codexHome: String,
                createClaudeDir: Bool, createCodexHome: Bool) {
        self.id = id
        self.label = label
        self.claudeDir = claudeDir
        self.codexHome = codexHome
        self.createClaudeDir = createClaudeDir
        self.createCodexHome = createCodexHome
    }
}

public enum AccountError: LocalizedError, Equatable {
    case writeFailed(String)
    case unreadable(String)
    case damagedBlock(String)
    case shellUnsupported
    case foldersFailed(String)
    /// zsh reads its startup files from a ZDOTDIR folder (set in the named place), not from ~/.
    case customZdotdir(String)

    public var errorDescription: String? {
        switch self {
        case .writeFailed(let message):
            return "Keel could not save the change: \(message)"
        case .unreadable(let path):
            return "Keel could not read \(path), so it changed nothing."
        case .damagedBlock(let path):
            return "\(path) has a Keel start marker without its end marker (or the other way round), so Keel changed nothing. Fix or remove the marker lines and try again."
        case .shellUnsupported:
            return "Keel can set this up for zsh, bash and fish. For another shell, add the line shown under Advanced in Settings yourself."
        case .foldersFailed(let message):
            return "Keel could not create the folders: \(message)"
        case .customZdotdir(let source):
            return "Your zsh reads its startup files from ZDOTDIR (set in \(source)), so Keel changed nothing. Add the line shown under Advanced in Settings to the .zshrc in that folder yourself."
        }
    }
}

// MARK: - Config helpers

extension Config {
    /// The account that is active now: the one `activeAccountId` names, else the default account,
    /// else the first. nil only when there are no accounts yet.
    public var activeAccount: Account? {
        AccountRules.active(accounts: accounts, activeId: activeAccountId)
    }

    /// The user's own CLAUDE_CONFIG_DIR text the default account exports instead of unsetting the variable, or nil
    /// (the switch is off, or no text was kept). Pass it as `keepDefaultConfigDir` to AccountRules.environment,
    /// ActiveAccountWriter, TerminalCommandRules and LaunchctlEnv.
    public var defaultConfigDirToKeep: String? {
        guard defaultAccountKeepsConfigDir, let text = defaultAccountConfigDir, !text.isEmpty else { return nil }
        return text
    }
}
