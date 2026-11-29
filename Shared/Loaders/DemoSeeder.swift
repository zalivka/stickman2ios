import Foundation

enum DemoSeeder {
    /// Written by the old first-launch copy of bundled demo scenes.
    static let markerName = ".demo1"

    /// Removes that seeded copy once so demos only live in the app bundle.
    static func removeSeeded() {
        let destDir = SceneSaver.savedDirectory()
        let fm = FileManager.default
        let marker = destDir.appendingPathComponent(markerName)
        guard fm.fileExists(atPath: marker.path) else { return }
        let urls = Bundle.main.urls(forResourcesWithExtension: SceneSaver.ext, subdirectory: "demo") ?? []
        for src in urls {
            let dest = destDir.appendingPathComponent(src.lastPathComponent)
            if fm.fileExists(atPath: dest.path) {
                try? fm.removeItem(at: dest)
            }
        }
        try? fm.removeItem(at: marker)
    }
}
