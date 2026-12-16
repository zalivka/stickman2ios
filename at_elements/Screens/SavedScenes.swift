import Foundation

enum SavedScenes {
    enum Kind {
        case saved
        case demo
        case autosaved

        var source: String {
            switch self {
            case .saved: return "saved"
            case .demo: return "demo"
            case .autosaved: return "autosaved"
            }
        }

        /// Recovery archives must not silently overwrite a manually named project.
        func savedName(_ name: String) -> String? {
            self == .saved ? name : nil
        }
    }

    struct Item: Identifiable {
        var id: String { cacheKey }
        var name: String
        var url: URL
        var mtime: TimeInterval
        var kind: Kind = .saved
        var cacheKey: String { "\(kind.source):\(url.path)|\(mtime)" }
        var isDemo: Bool { kind == .demo }
    }

    static func collect() -> [Item] {
        collectSaved()
    }

    static func collectSaved() -> [Item] {
        collect(directory: SceneSaver.savedDirectory(), kind: .saved)
    }

    static func collectDemos() -> [Item] {
        guard let urls = Bundle.main.urls(forResourcesWithExtension: SceneSaver.ext, subdirectory: "demo") else {
            return []
        }
        return items(from: urls, kind: .demo).sorted { $0.name < $1.name }
    }

    static func collectAutosaved() -> [Item] {
        Array(collect(directory: SceneAutosaver.directory(), kind: .autosaved).prefix(5))
    }

    static func collect(directory: URL, kind: Kind) -> [Item] {
        let fm = FileManager.default
        if !fm.fileExists(atPath: directory.path) {
            return []
        }
        do {
            let urls = try fm.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
            )
            return items(from: urls.filter { $0.pathExtension.lowercased() == SceneSaver.ext }, kind: kind)
        } catch {
            ToastCenter.show("Could not list \(kind.source) scenes: \(error.localizedDescription)")
            return []
        }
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

    /// True only when a new scene consumes the last free slot. Overwrites never consume a slot.
    static func usesLastFreeSlot(name rawName: String, maxSlots: Int = AppSettings.defaultMaxProjectSlots) -> Bool {
        let normalized = rawName.replacingOccurrences(of: " ", with: "_")
        let dest = SceneSaver.savedDirectory().appendingPathComponent("\(normalized).\(SceneSaver.ext)")
        return !FileManager.default.fileExists(atPath: dest.path)
            && collectSaved().count == maxSlots - 1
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

    private static func items(from urls: [URL], kind: Kind) -> [Item] {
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
            return Item(name: name, url: url, mtime: mtime, kind: kind)
        }
        return items.sorted {
            if $0.mtime != $1.mtime {
                return $0.mtime > $1.mtime
            }
            return $0.name < $1.name
        }
    }
}
