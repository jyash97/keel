// RetiredLicenseCleanup.swift
// Layer: KeelCore / Migration / services (file + UserDefaults).
// v0.10.0 made Keel free and removed the trial and the license key. A Mac that ran an older Keel still has
// what they stored: two UserDefaults values and license.json (the trial start, an install id and, for a
// buyer, the key) in the support folder. Nothing reads them any more, so the first launch of v0.10.0
// removes them, once. Everything else in the support folder stays; config.json never held licensing.
import Foundation

public enum RetiredLicenseCleanup {
    /// The trial start copy and the "trial notice already sent" list.
    public static let defaultsKeys = ["licenseTrialStart.v1", "licenseNoticesSent.v1"]
    /// Set once the cleanup ran, so it is a single pass.
    public static let doneKey = "retiredLicenseCleanup.v1"
    /// The old license file and the copy Keel kept when it could not read it.
    static let fileNames = ["license.json", "license.json.bad"]

    /// Removes the retired values (best effort, never throws) and remembers that it did.
    /// Call after the Tend -> Keel storage migration, so a license file that came over with the folder goes too.
    public static func run(paths: Paths = .standard, defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: doneKey) else { return }
        for key in defaultsKeys { defaults.removeObject(forKey: key) }
        for name in fileNames {
            try? FileManager.default.removeItem(atPath: paths.supportDir + "/" + name)
        }
        defaults.set(true, forKey: doneKey)
    }
}
