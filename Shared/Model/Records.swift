import Foundation

/// Updates retain the first launch version. A clean reinstall starts a new history.
nonisolated enum Records {
    private static let firstInstalledVersionKey = "records.firstInstalledVersion"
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

    static func isEarlyAdopter(before cutoffVersion: String) -> Bool {
        #if DEBUG
        if let override = debugEarlyAdopterOverride { return override }
        #endif
        return firstInstalledVersion.compare(cutoffVersion, options: .numeric) == .orderedAscending
    }

    #if DEBUG
    /// `nil` uses the recorded first launch version.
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
/// Pre-1.7 installs get 6 scenes, 6 custom-item slots for saves/copies, unlimited item and pack imports and unlimited export length.
/// New installs starting in `1.7` get 30 frames, 3 scenes, 3 custom items (including `.ati` imports),
/// and 3 imported `.atp` packs.
nonisolated enum FreeLimits {
    static let tightenedLimitsVersion = "1.7"

    static var isEarlyAdopter: Bool {
        Records.isEarlyAdopter(before: tightenedLimitsVersion)
    }

    static var maxProjectSlots: Int { isEarlyAdopter ? 6 : 3 }
    static var maxCustomItems: Int { isEarlyAdopter ? 6 : 3 }
    static var maxExportKeyframes: Int? { isEarlyAdopter ? nil : 30 }
    static var maxInstalledPacks: Int? { isEarlyAdopter ? nil : 3 }
}
