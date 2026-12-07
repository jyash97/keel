// LaunchctlEnv.swift
// Layer: KeelCore / Accounts (the list of commands is pure; running them and the small snapshot file are the IO).
// "Apps opened from the Dock follow the switch" (Settings → Accounts, off by default). Apps started
// from the Dock or Spotlight (VS Code, Cursor ...) do not read ~/.zshrc; they inherit the variables
// of launchd, the macOS process that starts them. `launchctl setenv NAME VALUE` changes those, for
// apps started AFTER the call. launchd forgets them at reboot, so Keel repeats the call at launch.
//
// Rules:
//   - only runs when the user turned the setting on (the caller checks);
//   - `Shell.run` with an argument list and no shell, so a path with a quote or a space is just text;
//   - turning the setting on first saves what launchd had for the two variables when something other than Keel
//     set them (the user's own `launchctl setenv`, or a login agent), in a small file of Keel's own
//     (`snapshotPath`). It holds folder paths only. Turning the setting off puts those values back and clears the
//     rest (`restoreCommands`), so no app keeps an account that Keel no longer manages, and a value the user had
//     before is not lost.
// Already running apps keep the environment they started with (hence the "Restart Cursor" button).
import Foundation

public enum LaunchctlEnv {
    public static let executable = "/bin/launchctl"

    /// The two variables Keel manages in launchd, in the order every call names them.
    public static let folderVariableNames = ["CLAUDE_CONFIG_DIR", "CODEX_HOME"]

    /// The calls that make launchd's CLAUDE_CONFIG_DIR and CODEX_HOME match `account`.
    /// Each entry is the argument list for /bin/launchctl.
    /// - keepDefaultConfigDir: `Config.defaultConfigDirToKeep` (the default account then sets the user's own text).
    public static func commands(for account: Account, home: String, keepDefaultConfigDir: String? = nil) -> [[String]] {
        let env = AccountRules.environment(for: account, home: home, keepDefaultConfigDir: keepDefaultConfigDir)
        return env.folderVariables.map { variable -> [String] in
            if let value = variable.value { return ["setenv", variable.name, value] }
            return ["unsetenv", variable.name]
        }
    }

    /// The calls that remove both variables (the setting was turned off and launchd had nothing before).
    public static func clearCommands() -> [[String]] {
        restoreCommands(saved: [:])
    }

    /// The calls that put launchd back the way it was before the setting was turned on: a variable with a saved,
    /// non-empty value gets it again, every other one is removed.
    public static func restoreCommands(saved: [String: String]) -> [[String]] {
        folderVariableNames.map { name -> [String] in
            if let value = saved[name], !value.isEmpty { return ["setenv", name, value] }
            return ["unsetenv", name]
        }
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

    // MARK: - What launchd had before the setting was turned on

    /// Keel's own file that holds the snapshot: `{"CLAUDE_CONFIG_DIR": "/Users/me/.claude-x"}`, mode 0600.
    public static func snapshotPath(supportDir: String) -> String {
        supportDir + "/launchd-before-dock-setting.json"
    }

    /// `launchctl getenv NAME`: the value, or nil when it is not set. Only the final line break is taken off.
    public static func currentValue(_ name: String) -> String? {
        let result = Shell.run(executable: executable, args: ["getenv", name], timeout: 3)
        guard result.ok else { return nil }
        var value = result.stdout
        while value.hasSuffix("\n") { value.removeLast() }
        return value.isEmpty ? nil : value
    }

    /// The folder variables launchd has a value for right now (`getenv` is `currentValue`, or a test's stand-in).
    public static func currentValues(getenv: (String) -> String? = LaunchctlEnv.currentValue) -> [String: String] {
        var values: [String: String] = [:]
        for name in folderVariableNames {
            if let value = getenv(name), !value.isEmpty { values[name] = value }
        }
        return values
    }

    /// The names in `values`, in the fixed order (for a sentence; never the values).
    public static func names(in values: [String: String]) -> [String] {
        folderVariableNames.filter { !(values[$0] ?? "").isEmpty }
    }

    /// Writes the snapshot atomically with mode 0600 (the folder is made when needed).
    public static func saveSnapshot(_ values: [String: String], to path: String) throws {
        let data = try JSONSerialization.data(withJSONObject: values, options: [.sortedKeys])
        let url = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
    }

    /// The saved snapshot, or nil when there is none (or it cannot be read). Only the two folder variables are kept.
    public static func loadSnapshot(at path: String) -> [String: String]? {
        guard let data = FileManager.default.contents(atPath: path),
              let object = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any] else { return nil }
        var values: [String: String] = [:]
        for name in folderVariableNames {
            if let value = object[name] as? String, !value.isEmpty { values[name] = value }
        }
        return values
    }

    /// Removes the snapshot once its values are back in launchd.
    public static func removeSnapshot(at path: String) {
        try? FileManager.default.removeItem(atPath: path)
    }
}
