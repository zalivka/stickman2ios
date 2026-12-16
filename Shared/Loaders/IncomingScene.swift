import Foundation

extension Notification.Name {
    static let savedScenesDidChange = Notification.Name("savedScenesDidChange")
    static let customItemsDidChange = Notification.Name("customItemsDidChange")
}

enum IncomingScene {
    enum Failure: Error, CustomStringConvertible {
        case notAScene
        case slotLimitReached(Int)
        case readFailed(Error)
        case writeFailed(Error)

        var description: String {
            switch self {
            case .notAScene:
                return "This file is not a scene. It has no model.xml."
            case .slotLimitReached(let maxSlots):
                return "Free version is limited to \(maxSlots) saved projects. Delete a scene or upgrade to Pro."
            case .readFailed(let error):
                return "Could not read the scene: \(error.localizedDescription)"
            case .writeFailed(let error):
                return "Could not save the scene: \(error.localizedDescription)"
            }
        }
    }

    static func importURL(_ url: URL) async throws {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                url.stopAccessingSecurityScopedResource()
            }
        }
        let zip: Data
        do {
            zip = try Data(contentsOf: url)
        } catch {
            throw Failure.readFailed(error)
        }
        let names: [String]
        do {
            names = try ZipStore.namesThrowing(in: zip)
        } catch {
            throw Failure.notAScene
        }
        if !names.contains("model.xml") {
            throw Failure.notAScene
        }
        let name = SceneSaver.incomingName(from: zip)
        guard SceneSaver.isGoodFileName(name) else {
            throw SceneLoadError(message: "Illegal scene name '\(name)'")
        }
        if AppSettings.limitProjectSlots && !SavedScenes.canSave(name: name) {
            throw Failure.slotLimitReached(AppSettings.defaultMaxProjectSlots)
        }
        let dest = SceneSaver.savedDirectory().appendingPathComponent("\(name).\(SceneSaver.ext)")
        do {
            try await Task.detached(priority: .userInitiated) {
                try VerifiedArchive.scene.install(zip, to: dest)
            }.value
        } catch {
            throw Failure.writeFailed(error)
        }
        NotificationCenter.default.post(name: .savedScenesDidChange, object: nil)
    }
}

enum IncomingFile {
    static func importURL(_ url: URL) async -> String {
        do {
            switch url.pathExtension.lowercased() {
            case CustomItems.ext:
                try await IncomingItem.importURL(url)
                Analytics.event("entry_item")
                return "Item copied"
            case SceneSaver.ext:
                try await IncomingScene.importURL(url)
                Analytics.event("entry_saved")
                return "Scene copied"
            case InstalledPacks.ext:
                let pack = try await IncomingPack.importURL(url)
                Analytics.event("entry_pack")
                return "Installing \(pack.name), version \(pack.version)"
            default:
                return "This file is not a scene (.ats), an item (.ati), or a pack (.atp)."
            }
        } catch {
            return ItemLoadError.text(error)
        }
    }
}
