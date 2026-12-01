// LaunchctlEnv.swift
// Layer: KeelCore / Accounts (the list of commands is pure; running them is the one IO call).
// "Apps opened from the Dock follow the switch" (Settings → Accounts, off by default). Apps started
// from the Dock or Spotlight (VS Code, Cursor ...) do not read ~/.zshrc; they inherit the variables
// of launchd, the macOS process that starts them. `launchctl setenv NAME VALUE` changes those, for
// apps started AFTER the call. launchd forgets them at reboot, so Keel repeats the call at launch.
//
// Rules:
//   - only runs when the user turned the setting on (the caller checks);
//   - `Shell.run` with an argument list and no shell, so a path with a quote or a space is just text;
//   - turning the setting off clears both variables again (`unsetenv`), so no app keeps an account
//     that Keel no longer manages.
// Already running apps keep the environment they started with (hence the "Restart Cursor" button).
import Foundation

public enum LaunchctlEnv {
    public static let executable = "/bin/launchctl"

    /// The calls that make launchd's CLAUDE_CONFIG_DIR and CODEX_HOME match `account`.
    /// Each entry is the argument list for /bin/launchctl.
    /// - keepDefaultConfigDir: `Config.defaultConfigDirToKeep` (the default account then sets the user's own text).
    public static func commands(for account: Account, home: String, keepDefaultConfigDir: String? = nil) -> [[String]] {
        let env = AccountRules.environment(for: account, home: home, keepDefaultConfigDir: keepDefaultConfigDir)
        var result: [[String]] = []
        if let dir = env.claudeConfigDir {
            result.append(["setenv", "CLAUDE_CONFIG_DIR", dir])
        } else {
            result.append(["unsetenv", "CLAUDE_CONFIG_DIR"])
        }
        if let codex = env.codexHome {
            result.append(["setenv", "CODEX_HOME", codex])
        } else {
            result.append(["unsetenv", "CODEX_HOME"])
        }
        return result
    }

    /// The calls that remove both variables (the setting was turned off).
    public static func clearCommands() -> [[String]] {
        [["unsetenv", "CLAUDE_CONFIG_DIR"], ["unsetenv", "CODEX_HOME"]]
    }

    /// Runs each call (5 s limit each). True when all of them succeeded.
    @discardableResult
    public static func run(_ commands: [[String]]) -> Bool {
        var allOk = true
        for args in commands {
            let result = Shell.run(executable: executable, args: args, timeout: 5)
            if !result.ok { allOk = false }
        }
        return allOk
    }
}
