import Foundation
import StoreKit

/// Facts written once and kept. `boot` records the version of the first launch that sees an empty registry,
/// and checks StoreKit's `AppTransaction` so early downloaders keep their cohort across reinstalls.
nonisolated enum Records {
    private static let firstInstalledVersionKey = "records.firstInstalledVersion"
    private static let verifiedEarlyAdopterKey = "records.verifiedEarlyAdopter"
    #if DEBUG
    static let debugEarlyAdopterOverrideKey = "records.debugEarlyAdopterOverride"
    #endif

    /// Marketing version (`CFBundleShortVersionString`) from the first launch that ran `boot`.
    static var firstInstalledVersion: String {
        guard let stored = UserDefaults.standard.string(forKey: firstInstalledVersionKey),
              !stored.isEmpty
        else {
            fatalError("Records missing \(firstInstalledVersionKey); boot() did not run")
        }
        return stored
    }

    /// True if this user originally installed a version strictly before `cutoffVersion`,
    /// or was verified by StoreKit `AppTransaction` as an early downloader.
    static func isEarlyAdopter(before cutoffVersion: String) -> Bool {
        #if DEBUG
        if let override = UserDefaults.standard.object(forKey: debugEarlyAdopterOverrideKey) as? Bool {
            return override
        }
        #endif
        if UserDefaults.standard.bool(forKey: verifiedEarlyAdopterKey) {
            return true
        }
        return firstInstalledVersion.compare(cutoffVersion, options: .numeric) == .orderedAscending
    }

    #if DEBUG
    /// DEBUG override for simulating either cohort without wiping UserDefaults.
    /// `nil` falls back to real `firstInstalledVersion` / `AppTransaction` state.
    static var debugEarlyAdopterOverride: Bool? {
        get { UserDefaults.standard.object(forKey: debugEarlyAdopterOverrideKey) as? Bool }
        set {
            if let newValue {
                UserDefaults.standard.set(newValue, forKey: debugEarlyAdopterOverrideKey)
            } else {
                UserDefaults.standard.removeObject(forKey: debugEarlyAdopterOverrideKey)
            }
        }
    }
    #endif

    static func boot() {
        if UserDefaults.standard.string(forKey: firstInstalledVersionKey)?.isEmpty ?? true {
            UserDefaults.standard.set(currentVersion(), forKey: firstInstalledVersionKey)
        }
        if !UserDefaults.standard.bool(forKey: verifiedEarlyAdopterKey) {
            Task.detached(priority: .utility) {
                await refreshEarlyAdopterFromAppTransaction()
            }
        }
    }

    private static func refreshEarlyAdopterFromAppTransaction() async {
        do {
            let result = try await AppTransaction.shared
            guard case .verified(let tx) = result else { return }
            if let originalBuild = Int(tx.originalAppVersion),
               originalBuild <= FreeLimits.lastEarlyAdopterBuildNumber
            {
                UserDefaults.standard.set(true, forKey: verifiedEarlyAdopterKey)
                await MainActor.run {
                    Analytics.refreshSuperProperties()
                }
            }
        } catch {
            print("[Records] AppTransaction check skipped: \(error)")
        }
    }

    private static func currentVersion() -> String {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              !value.isEmpty
        else {
            // Info.plist: a failure here ships broken, fires on first debug run
            fatalError("Records missing CFBundleShortVersionString")
        }
        return value
    }
}

/// Cohort-aware free-tier limits.
/// Policy: users with `firstInstalledVersion < 1.7` keep everything they had (50 frames,
/// 6 scenes, 6 created items, unlimited `.ati` imports, unlimited `.atp` packs).
/// New installs starting in `1.7` get 30 frames, 3 scenes, 3 custom items (including `.ati` imports),
/// and 3 imported `.atp` packs.
nonisolated enum FreeLimits {
    static let tightenedLimitsVersion = "1.7"
    /// Last `CFBundleVersion` shipped in 1.6 (`CURRENT_PROJECT_VERSION = 11`).
    static let lastEarlyAdopterBuildNumber = 11

    static var isEarlyAdopter: Bool {
        Records.isEarlyAdopter(before: tightenedLimitsVersion)
    }

    static var maxProjectSlots: Int { isEarlyAdopter ? 6 : 3 }
    static var maxCustomItems: Int { isEarlyAdopter ? 6 : 3 }
    static var maxExportKeyframes: Int { isEarlyAdopter ? 50 : 30 }
    static var limitImportedItems: Bool { !isEarlyAdopter }
    static var maxInstalledPacks: Int? { isEarlyAdopter ? nil : 3 }
}
