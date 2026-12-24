import Combine
import Foundation

final class SceneUndo: ObservableObject {
    static let cap = 12

    private struct Tracks {
        let units: UnitTweenStorage
        let camera: CameraTweenStorage
        let background: BackgroundTweenStorage
        let backgroundColor: CameraTweenStorage
        let audio: [SceneAudioClip]

        init(_ scene: StickmanScene) {
            units = scene.unitTweens
            camera = scene.cameraTweens
            background = scene.backgroundTweens
            backgroundColor = scene.backgroundColorTweens
            audio = scene.audio.clips
        }

        func restore(into scene: inout StickmanScene) {
            scene.unitTweens = units
            scene.cameraTweens = camera
            scene.backgroundTweens = background
            scene.backgroundColorTweens = backgroundColor
            scene.audio.clips = audio
        }
    }

    private enum Entry {
        case selection([StickmanFrame], Tracks)
        case timeline([StickmanFrame], Int, [String: FBFAnimation], SpeedModifier, Tracks)
        case sceneProps(CGFloat, CGFloat, Int, Bool, Int)

        static func timelineSnapshot(_ scene: StickmanScene) -> Entry {
            .timeline(scene.frames, scene.currentIndex, scene.unitAnimations, scene.speedModifier, Tracks(scene))
        }

        static func properties(_ scene: StickmanScene) -> Entry {
            .sceneProps(scene.width, scene.height, scene.interframes, scene.noInterpolation, scene.noInterpolationFrames)
        }

        func apply(to scene: inout StickmanScene) throws {
            switch self {
            case .selection(let frames, let tracks):
                let indices = try frames.map { frame in
                    guard let index = scene.frames.firstIndex(where: { $0.id == frame.id }) else {
                        throw SceneLoadError(message: "SceneUndo missing frame id \(frame.id)")
                    }
                    return index
                }
                let restored = try frames.map { try $0.clone() }
                for (index, frame) in zip(indices, restored) {
                    scene.frames[index] = frame
                }
                tracks.restore(into: &scene)
            case .timeline(let frames, let currentIndex, let animations, let speed, let tracks):
                guard frames.indices.contains(currentIndex) else {
                    throw SceneLoadError(message: "SceneUndo timeline restore currentIndex \(currentIndex) out of \(frames.count)")
                }
                scene.frames = try frames.map { try $0.clone() }
                scene.unitAnimations = animations
                scene.speedModifier = speed
                tracks.restore(into: &scene)
                scene.currentIndex = currentIndex
            case .sceneProps(let width, let height, let interframes, let noInterpolation, let noInterpolationFrames):
                scene.width = width
                scene.height = height
                scene.interframes = interframes
                scene.noInterpolation = noInterpolation
                scene.noInterpolationFrames = noInterpolationFrames
            }
        }
    }

    @Published private var stack: [Entry] = []

    var canUndo: Bool { !stack.isEmpty }

    func commitSelection(from scene: StickmanScene, indices: [Int]) throws {
        guard !indices.isEmpty else {
            throw SceneLoadError(message: "SceneUndo selection empty")
        }
        // Endpoint edits can regenerate frames outside the selection, across multiple channels.
        let targets = Set(indices)
        var affected = targets
        func include(_ frames: ClosedRange<Int>) {
            if !targets.isDisjoint(with: frames) {
                affected.formUnion(frames)
            }
        }
        for span in scene.unitTweens.ranges { include(span.fromFrame...span.toFrame) }
        for span in scene.backgroundColorTweens.ranges { include(span.fromFrame...span.toFrame) }
        let frames = try affected.sorted().map { index in
            guard scene.frames.indices.contains(index) else {
                throw SceneLoadError(message: "SceneUndo selection \(index) out of \(scene.frames.count)")
            }
            return scene.frames[index]
        }
        push(.selection(frames, Tracks(scene)))
    }

    func clear() {
        stack.removeAll()
    }

    /// Insert, delete and paste can rebake surviving frames. Keep the copy-on-write timeline,
    /// not just inserted IDs or deleted frames, and publish history only after a successful edit.
    func editTimeline(in scene: inout StickmanScene, _ edit: (inout StickmanScene) throws -> Void) rethrows {
        var edited = scene
        try edit(&edited)
        push(.timelineSnapshot(scene))
        scene = edited
    }

    func commitSceneProps(from scene: StickmanScene) {
        push(.properties(scene))
    }

    func commitTimeline(from scene: StickmanScene) throws {
        push(.timelineSnapshot(scene))
    }

    func restore(into scene: inout StickmanScene) throws {
        guard let entry = stack.last else {
            throw SceneLoadError(message: "SceneUndo restore empty")
        }
        try entry.apply(to: &scene)
        stack.removeLast()
    }

    private func push(_ entry: Entry) {
        stack.append(entry)
        if stack.count > Self.cap {
            stack.removeFirst()
        }
    }
}
