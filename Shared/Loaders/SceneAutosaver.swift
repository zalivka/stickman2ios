import Bugsnag
import Foundation

/// Android `SceneAutosaver`: six recovery snapshots, at most one per six minutes.
@MainActor
final class SceneAutosaver {
    static let capacity = 6
    static let interval: TimeInterval = 360

    private var nextAutosaveDate = Date.distantPast
    private var isSaving = false

    static func directory() -> URL {
        SceneSaver.savedDirectory()
            .deletingLastPathComponent()
            .appendingPathComponent("autosaved", isDirectory: true)
    }

    func resetInterval() {
        nextAutosaveDate = Date().addingTimeInterval(Self.interval)
    }

    func save(
        scene: StickmanScene,
        assets: UnitAssets,
        backgrounds: BackgroundAssets,
        tutorial: Bool,
        force: Bool = false
    ) {
        guard !tutorial, !Self.isPristine(scene), !isSaving else { return }
        guard force || Date() >= nextAutosaveDate else { return }
        nextAutosaveDate = Date().addingTimeInterval(Self.interval)
        isSaving = true
        defer { isSaving = false }
        let name = "autosaved_at_\(Int(Date().timeIntervalSince1970))"
        do {
            _ = try SceneSaver.save(
                scene: scene,
                assets: assets,
                backgrounds: backgrounds,
                name: name,
                directory: Self.directory()
            )
            try Self.trimOldFiles(keeping: name)
            NotificationCenter.default.post(name: .savedScenesDidChange, object: nil)
            ToastCenter.show("Recovery snapshot saved")
        } catch {
            nextAutosaveDate = .distantPast
            let text = "Autosave failed: \(ItemLoadError.text(error))"
            print("SceneAutosaver: \(text)")
            Bugsnag.notifyError(error) { event in
                event.context = "SceneAutosaver"
                return true
            }
            ToastCenter.show(text)
        }
    }

    private static func isPristine(_ scene: StickmanScene) -> Bool {
        guard scene.frames.count == 1, scene.currentIndex == 0 else { return false }
        let frame = scene.frames[0]
        return frame.units.isEmpty
            && frame.bgName == "#ffffff"
            && frame.bgMove.isZero
            && frame.cameraMove.isZero
            && frame.cameraEffect.kind == .none
            && scene.unitAnimations.isEmpty
            && scene.unitTweens.isEmpty
            && scene.cameraTweens.isEmpty
            && scene.backgroundTweens.isEmpty
            && scene.audio.isEmpty
            && scene.speedModifier.isEmpty
    }

    private static func trimOldFiles(keeping name: String) throws {
        let dir = directory()
        let fm = FileManager.default
        let files = try fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ).filter {
            $0.pathExtension.lowercased() == SceneSaver.ext
                && $0.deletingPathExtension().lastPathComponent != name
        }
        let ordered = try files.sorted {
            let lhs = try $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? .distantPast
            let rhs = try $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? .distantPast
            if lhs != rhs { return lhs > rhs }
            return $0.lastPathComponent > $1.lastPathComponent
        }
        for file in ordered.dropFirst(capacity - 1) {
            try fm.removeItem(at: file)
        }
    }
}
