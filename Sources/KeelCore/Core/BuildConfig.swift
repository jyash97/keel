// BuildConfig.swift
// Layer: KeelCore / Core / models + rules (pure: the Info.plist dictionary is a parameter).
// The public values that scripts/build-app.sh copies from .env into Info.plist, read into one small
// value. Every key may be absent (a dev build with no .env): then there are no support buttons and no
// update check. Only addresses are ever here; nothing secret ships in the app.
//
// Info.plist keys read:
//   KEEL_UPDATE_URL   the version file (TEND_UPDATE_URL, its name before v0.9.0, is read when
//                     KEEL_UPDATE_URL is not set)
//   KEEL_SPONSOR_URL  the "GitHub Sponsors" button in Settings > Support Keel
//   KEEL_COFFEE_URL   the "Buy Me a Coffee" button in Settings > Support Keel
//   KEEL_REPO_URL     the "Star on GitHub" button on the last setup screen (default: Keel's own repository)
//   KEEL_POSTHOG_KEY  the PostHog project API key (`phc_...`). It is public by design (it can only add
//                     events to one project), not a secret. Empty or absent: this build has NO usage stats
//                     code path at all and shows no usage stats UI.
//   KEEL_POSTHOG_HOST the PostHog address, https only. Empty with a key set: https://us.i.posthog.com
//                     (EU projects use https://eu.i.posthog.com). A host that is not https turns usage
//                     stats off for that build rather than falling back to another server.
// The three addresses above must be https addresses with a host. Anything else counts as absent, and an
// absent address hides its button (or switches the update check off).
import Foundation

public struct BuildConfig: Equatable {
    /// The version file Keel may fetch once a day. Nil when absent or not https: then there is no check.
    public var updateURL: URL?
    /// The page "GitHub Sponsors" opens. Nil when absent or not https: the button is hidden.
    public var sponsorURL: URL?
    /// The page "Buy Me a Coffee" opens. Nil when absent or not https: the button is hidden.
    public var coffeeURL: URL?
    /// The repository "Star on GitHub" opens: KEEL_REPO_URL, else Keel's own repository.
    public var repoURL: URL?
    /// The PostHog project API key. Nil when absent: the build has no usage stats.
    public var analyticsKey: String?
    /// Where events go (https). Nil without a key, or when the host given is not https.
    public var analyticsHost: URL?

    /// The host used when a key is set and no host is given.
    public static let defaultAnalyticsHost = "https://us.i.posthog.com"

    /// Where "Star on GitHub" goes when the build names no repository (KEEL_REPO_URL).
    public static let defaultRepoURL = "https://github.com/jyash97/keel"

    /// The app version a dev build (no Info.plist version, for example `swift run`) reports. The one place
    /// the number is written in code: scripts/bump-version.sh rewrites this line together with the VERSION file.
    public static let fallbackVersion = "0.10.0"

    /// CFBundleShortVersionString from the Info.plist dictionary (a parameter, so tests pass their own),
    /// or nil when it is missing, not text, or empty: a dev build.
    public static func bundleVersion(info: [String: Any]?) -> String? {
        guard let text = info?["CFBundleShortVersionString"] as? String, !text.isEmpty else { return nil }
        return text
    }

    /// The version to show and send: the bundle's, else `fallbackVersion`.
    public static func appVersion(info: [String: Any]?) -> String {
        bundleVersion(info: info) ?? fallbackVersion
    }

    public init(updateURL: URL? = nil, sponsorURL: URL? = nil, coffeeURL: URL? = nil,
                analyticsKey: String? = nil, analyticsHost: URL? = nil,
                repoURL: URL? = URL(string: BuildConfig.defaultRepoURL)) {
        self.updateURL = updateURL
        self.sponsorURL = sponsorURL
        self.coffeeURL = coffeeURL
        self.repoURL = repoURL
        self.analyticsKey = analyticsKey
        self.analyticsHost = analyticsHost
    }

    /// True when this build can offer usage stats: a key and an https host. Without it nothing about usage
    /// stats runs or is shown (no ask card, no switch, no queue, no network object).
    public var hasAnalytics: Bool { analyticsKey != nil && analyticsHost != nil }

    /// True when at least one support button has somewhere to go (so Settings shows the section at all).
    public var hasSupportLinks: Bool { sponsorURL != nil || coffeeURL != nil }

    /// Reads the values from `Bundle.main.infoDictionary` (a parameter, so tests pass their own).
    /// Text is trimmed; empty means absent; each address must be https with a host.
    public static func from(info: [String: Any]?) -> BuildConfig {
        let info = info ?? [:]
        func text(_ key: String) -> String? {
            guard let raw = info[key] as? String else { return nil }
            let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return value.isEmpty ? nil : value
        }
        // A key may not hold spaces; the host defaults only when it is empty, never when it is wrong.
        var key = text("KEEL_POSTHOG_KEY")
        if let value = key, value.contains(where: { $0.isWhitespace }) { key = nil }
        var host: URL?
        if key != nil {
            host = httpsURL(text("KEEL_POSTHOG_HOST") ?? defaultAnalyticsHost)
            if host == nil { key = nil }   // an address that is not https: no usage stats in this build
        }
        return BuildConfig(updateURL: httpsURL(text("KEEL_UPDATE_URL") ?? text("TEND_UPDATE_URL")),
                           sponsorURL: httpsURL(text("KEEL_SPONSOR_URL")),
                           coffeeURL: httpsURL(text("KEEL_COFFEE_URL")),
                           analyticsKey: key, analyticsHost: host,
                           repoURL: httpsURL(text("KEEL_REPO_URL") ?? defaultRepoURL))
    }

    /// The address as a URL, only when it is https and has a host.
    public static func httpsURL(_ text: String?) -> URL? {
        guard let text = text, let url = URL(string: text), url.scheme?.lowercased() == "https",
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }
}

/// The words of Settings > Support Keel. Keel is free; supporting it is a choice, so the section is two
/// plain buttons under one plain line.
public enum SupportText {
    public static let line = "Keel is free. If it saves you time, you can support it."
    public static let sponsorTitle = "GitHub Sponsors"
    public static let coffeeTitle = "Buy Me a Coffee"

    /// The last setup screen: a quiet ask, after everything is set up.
    public static let starLine = "If Keel helps, a star on GitHub helps other people find it. And if you\u{2019}re feeling generous, you can sponsor its work."
    /// The same ask for a build with no sponsor page: it must not point at a button that is not there.
    public static let starOnlyLine = "If Keel helps, a star on GitHub helps other people find it."
    public static let starTitle = "Star on GitHub"
    public static let sponsorShortTitle = "Sponsor"
}
