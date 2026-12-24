enum FeatureFlags {
    /// Minimap hold preview and, in Debug, range coaching and its advancement controls.
    static let frameNavigationHints = false

    /// BonePaper opens with the bone at its Skeleton angle and position and zooms in and out.
    /// Off: the bone is level and the editor slides up and down (Android Kurwa).
    static let bonePaperKeepsBoneAngle = true
}
