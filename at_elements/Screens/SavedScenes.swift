import Foundation

enum SavedScenes {
    struct Item: Identifiable {
        var id: String { cacheKey }
        var name: String
        var url: URL
        var mtime: TimeInterval
        var isDemo: Bool = false
        var cacheKey: String { "\(isDemo ? "demo" : "saved"):\(url.path)|\(mtime)" }
    }

    static func collect() -> [Item] {
        collectSaved()
    }

    static func collectSaved() -> [Item] {
        let dir = SceneSaver.savedDirectory()
        let fm = FileManager.default
        if !fm.fileExists(atPath: dir.path) {
            return []
        }
        let urls: [URL]
        do {
            urls = try fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
            )
        } catch {
            return []
        }
        return items(from: urls.filter { $0.pathExtension.lowercased() == SceneSaver.ext }, isDemo: false)
    }

    static func collectDemos() -> [Item] {
        guard let urls = Bundle.main.urls(forResourcesWithExtension: SceneSaver.ext, subdirectory: "demo") else {
            return []
        }
        return items(from: urls, isDemo: true).sorted { $0.name < $1.name }
    }

    /// True when saving `rawName` will overwrite an existing file in `savedDirectory()` or when
    /// the current count of saved scenes is strictly below `maxSlots`.
    static func canSave(name rawName: String, maxSlots: Int = AppSettings.defaultMaxProjectSlots) -> Bool {
        let normalized = rawName.replacingOccurrences(of: " ", with: "_")
        let dest = SceneSaver.savedDirectory().appendingPathComponent("\(normalized).\(SceneSaver.ext)")
        if FileManager.default.fileExists(atPath: dest.path) {
            return true
        }
        return collectSaved().count < maxSlots
    }

    /// A scene stays in the grid only when its archive has model.xml and a readable thumbnail.
    private static func isListable(_ url: URL) -> Bool {
        guard let zip = try? Data(contentsOf: url),
              let names = try? ZipStore.namesThrowing(in: zip),
              names.contains("model.xml")
        else {
            return false
        }
        let thumbName: String
        if names.contains("thumb_big.png") {
            thumbName = "thumb_big.png"
        } else if names.contains("thumb.png") {
            thumbName = "thumb.png"
        } else {
            return false
        }
        return (try? ZipStore.dataThrowing(named: thumbName, in: zip)) != nil
    }

    private static func items(from urls: [URL], isDemo: Bool) -> [Item] {
        let items = urls.compactMap { url -> Item? in
            let name = url.deletingPathExtension().lastPathComponent
            if name.hasPrefix("~") || name.hasPrefix("best_") {
                return nil
            }
            if !isListable(url) {
                return nil
            }
            let mtime = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate?
                .timeIntervalSince1970 ?? 0
            return Item(name: name, url: url, mtime: mtime, isDemo: isDemo)
        }
        return items.sorted {
            if $0.mtime != $1.mtime {
                return $0.mtime > $1.mtime
            }
            return $0.name < $1.name
        }
    }
}
