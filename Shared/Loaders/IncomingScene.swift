import Foundation

extension Notification.Name {
    static let savedScenesDidChange = Notification.Name("savedScenesDidChange")
    static let customItemsDidChange = Notification.Name("customItemsDidChange")
}

enum IncomingScene {
    enum Failure: Error, CustomStringConvertible {
        case notAScene
        case slotLimitReached(used: Int, max: Int)
        case readFailed(Error)
        case writeFailed(Error)

        var description: String {
            switch self {
            case .notAScene:
                return "This file is not a scene. It has no model.xml."
            case .slotLimitReached(_, let maxSlots):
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
            throw Failure.slotLimitReached(used: SavedScenes.collectSaved().count, max: FreeLimits.maxProjectSlots)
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

enum ImportOutcome {
    case imported(String)
    case limitReached(PaywallTrigger, fallbackMessage: String)
    case failed(String)
}

@MainActor
enum IncomingFile {
    // MainActor alone allows another quota check while the first install awaits disk I/O.
    @MainActor private final class ImportQueue {
        private var busy = false
        private var waiting: [CheckedContinuation<Void, Never>] = []

        func run<T>(_ operation: @MainActor () async throws -> T) async rethrows -> T {
            if busy {
                await withCheckedContinuation { waiting.append($0) }
            }
            busy = true
            defer {
                if waiting.isEmpty {
                    busy = false
                } else {
                    // Keep the slot occupied until the next caller resumes.
                    waiting.removeFirst().resume()
                }
            }
            return try await operation()
        }
    }

    private static let items = ImportQueue()
    private static let scenes = ImportQueue()
    private static let packs = ImportQueue()

    static func importURL(_ url: URL) async -> ImportOutcome {
        do {
            switch url.pathExtension.lowercased() {
            case CustomItems.ext:
                try await items.run { try await IncomingItem.importURL(url) }
                Analytics.event("entry_item")
                return .imported("Item copied")
            case SceneSaver.ext:
                try await scenes.run { try await IncomingScene.importURL(url) }
                Analytics.event("entry_saved")
                return .imported("Scene copied")
            case InstalledPacks.ext:
                let pack = try await packs.run { try await IncomingPack.importURL(url) }
                Analytics.event("entry_pack")
                return .imported("Installing \(pack.name), version \(pack.version)")
            default:
                return .failed("This file is not a scene (.ats), an item (.ati), or a pack (.atp).")
            }
        } catch let failure as IncomingScene.Failure {
            if case .slotLimitReached(let used, let max) = failure {
                Analytics.event("slots_limit_hit", [
                    "location": "import",
                    "saved_count": used
                ])
                return .limitReached(
                    .projectSlotsLimit(used: used, max: max, origin: "import"),
                    fallbackMessage: failure.description
                )
            }
            return .failed(failure.description)
        } catch let failure as IncomingItem.Failure {
            if case .slotLimitReached(let used, let max) = failure {
                Analytics.event("item_slots_limit_hit", [
                    "location": "import",
                    "items_count": used
                ])
                return .limitReached(
                    .customItemSlotsLimit(used: used, max: max, origin: "import"),
                    fallbackMessage: failure.description
                )
            }
            return .failed(failure.description)
        } catch let failure as IncomingPack.Failure {
            if case .packLimitReached(let used, let max) = failure {
                Analytics.event("pack_limit_hit", [
                    "location": "import",
                    "packs_count": used
                ])
                return .limitReached(
                    .packLimit(used: used, max: max, origin: "import"),
                    fallbackMessage: failure.description
                )
            }
            return .failed(failure.description)
        } catch {
            return .failed(ItemLoadError.text(error))
        }
    }
}
