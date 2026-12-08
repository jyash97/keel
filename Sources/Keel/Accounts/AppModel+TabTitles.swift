// AppModel+TabTitles.swift
// Layer: Features. "Show the account in terminal tab titles" (Settings > Advanced, off by default): tabs read
// "Personal · fix-login". The rules and the shell text are KeelCore's TabTitleRules; this file keeps Keel's folder list
// (`Paths.tabTitlesFile`, "<Claude folder><TAB><account name>" per line) in step with the setting and the accounts.
//
// One subscription to `config` (made once, from `startAccounts`) works out the list's text: nil while the setting is
// off. Whenever that text changes (the setting, a rename, an account added or removed, a folder counted as part of an
// account, "keep my CLAUDE_CONFIG_DIR"), the file is written or removed on `accountQueue`. When the file appears or goes,
// the active-account files are written again (`reapplyActiveAccount`): ActiveAccountWriter adds the title lines only
// while the list exists, so with the setting off they are exactly what they were before. `accountQueue` is serial, so
// that rewrite always comes after the list. Nothing here touches `launchctl`.
import Foundation
import Combine
import KeelCore

/// The subscription to `config` (an extension cannot add stored properties). Set once, on the main thread.
private var tabTitleSubscription: AnyCancellable?

extension AppModel {

    /// Starts keeping the folder list in step with the setting and the accounts. Called once from `startAccounts`,
    /// before the active-account files are written at launch; a second call does nothing.
    func startTabTitles() {
        guard tabTitleSubscription == nil else { return }
        let home = paths.home
        // `$config` gives the current value at once, then every new one (before it is stored; only the value is read).
        tabTitleSubscription = $config
            .map { (next: Config) -> String? in
                guard next.accountInTabTitles else { return nil }
                return TabTitleRules.mapText(accounts: next.accounts, linkedFolders: next.linkedFolders, home: home,
                                             keepDefaultConfigDir: next.defaultConfigDirToKeep)
            }
            .removeDuplicates()
            .sink { [weak self] (text: String?) in
                self?.syncTabTitleList(text)
            }
    }

    /// Settings > Advanced: "Show the account in terminal tab titles". The subscription writes the files.
    func setAccountInTabTitles(_ on: Bool) {
        if on == config.accountInTabTitles { return }
        updateConfig { $0.accountInTabTitles = on }
        showToast(on ? TabTitleText.turnedOn : TabTitleText.turnedOff)
    }

    /// Writes the list (or removes it when `text` is nil) on `accountQueue`; when the file appeared or went, writes the
    /// active-account files again so their title lines follow. A failure is shown in Settings.
    private func syncTabTitleList(_ text: String?) {
        let paths = self.paths
        accountQueue.async { [weak self] in
            let before = FileManager.default.fileExists(atPath: paths.tabTitlesFile)
            var problem: String? = nil
            var after = before
            do {
                after = try TabTitleRules.sync(text, paths: paths)
            } catch {
                problem = error.localizedDescription
                after = FileManager.default.fileExists(atPath: paths.tabTitlesFile)
            }
            let changed = before != after
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let problem = problem {
                    self.settingsError = problem
                    self.trackError(.config, .writeFailed)
                }
                if changed { self.reapplyActiveAccount() }
            }
        }
    }
}
