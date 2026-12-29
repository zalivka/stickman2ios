import CoreGraphics

/// Joint turn in radians. Keep missing attributes absent when saving; Android
/// treats a missing side as zero only when the other side is specified.
struct RotationLimits {
    let minimum: CGFloat?
    let maximum: CGFloat?

    init?(minimum: String?, maximum: String?, pointID: Int) throws {
        guard minimum != nil || maximum != nil else { return nil }
        func angle(_ text: String) throws -> CGFloat {
            guard let value = Double(text), value.isFinite else {
                throw SceneLoadError(message: "Point \(pointID) invalid rotation '\(text)'")
            }
            return CGFloat(value)
        }
        self.minimum = try minimum.map(angle)
        self.maximum = try maximum.map(angle)
        let quarterTurn = CGFloat.pi / 2
        guard (-quarterTurn...0).contains(self.minimum ?? 0), (0...quarterTurn).contains(self.maximum ?? 0) else {
            throw SceneLoadError(message: "Point \(pointID) rotations must satisfy -π/2 ≤ min ≤ 0 ≤ max ≤ π/2")
        }
    }
}

extension StickmanUnit {
    var hasKinematicsOnAllBones: Bool {
        points.contains { $0.isBase && $0.kinematicStart }
    }

    mutating func setKinematicsOnAllBones(_ enabled: Bool) throws {
        guard let base = points.firstIndex(where: \.isBase) else {
            throw SceneLoadError(message: "Missing base for \(name)")
        }
        points[base].kinematicStart = enabled
    }
}

struct PoseKinematics {
    enum Context { case pose, skeleton }
    private(set) var starts: Set<Int> = []
    private(set) var covered: Set<Int> = []
    // A child uniquely identifies its incoming bone. A Stop may itself pull
    // toward one anchor while anchoring a different chain below it.
    private var anchorByTip: [Int: Int] = [:]

    init(_ unit: StickmanUnit, context: Context = .pose, editing draft: StickmanPoint? = nil) {
        let allBones = context == .pose && unit.hasKinematicsOnAllBones
        var upward: Set<Int> = []
        var boundaries: Set<Int> = []
        var fixed: Set<Int> = []
        for stored in unit.points {
            let point = draft.flatMap { $0.id == stored.id ? $0 : nil } ?? stored
            if point.fixed { fixed.insert(point.id) }
            if point.isBase || point.fixed || point.kinematicStop { boundaries.insert(point.id) }
            if allBones {
                if point.isBase || (point.fixed && !point.kinematicStop) { starts.insert(point.id) }
            } else if !point.isBase {
                if point.kinematicStart { starts.insert(point.id) }
                if point.kinematicStartUp && !point.fixed { upward.insert(point.id) }
            }
        }
        guard !starts.isEmpty || !upward.isEmpty else { return }
        boundaries.formUnion(starts)

        // link() orders parents first. Walk backwards so shared paths are
        // visited once, without enabling siblings of any marked bone.
        if !upward.isEmpty {
            for edge in unit.edges.reversed() where upward.contains(edge.to) && !boundaries.contains(edge.from) {
                upward.insert(edge.from)
            }
        }

        // Only legacy Starts propagate to every child. In the constructor
        // an invisible joint may end a legacy segment, but it cannot be dragged.
        var downward = starts
        for edge in unit.edges {
            guard !starts.contains(edge.to), context == .skeleton || !fixed.contains(edge.to) else { continue }
            let inherited = downward.contains(edge.from)
            guard inherited || upward.contains(edge.to) else { continue }
            if inherited && !boundaries.contains(edge.to) { downward.insert(edge.to) }
            if boundaries.contains(edge.from) {
                anchorByTip[edge.to] = edge.from
            } else {
                precondition(anchorByTip[edge.from] != nil, "Missing parent IK chain")
                anchorByTip[edge.to] = anchorByTip[edge.from]
            }
            covered.insert(edge.from)
            covered.insert(edge.to)
        }
    }

    func activatesBone(endingAt id: Int) -> Bool { anchorByTip[id] != nil }

    // The constructor historically reserves a legacy Start itself. A Stop
    // anchoring an upward path does not reserve its inactive incoming bone.
    func blocksAuthoredStretch(at id: Int) -> Bool {
        activatesBone(endingAt: id) || (starts.contains(id) && covered.contains(id))
    }

    func canStretch(_ point: StickmanPoint) -> Bool {
        point.stretchable && !point.fixed && !point.isBase && !activatesBone(endingAt: point.id)
    }

    func chain(to tip: StickmanPoint, in unit: StickmanUnit) throws -> [StickmanPoint]? {
        guard let anchor = anchorByTip[tip.id] else { return nil }
        var path = [tip]
        var current = tip
        while current.id != anchor {
            guard let parent = current.parentId, path.count < unit.points.count else {
                throw SceneLoadError(message: "Missing IK anchor for \(unit.name) point \(tip.id)")
            }
            current = try unit.point(id: parent)
            path.append(current)
        }
        return path.reversed()
    }
}

/// Anchor first, dragged point last. Only intermediate joints constrain the
/// relative turn between two segments. All distances are in scene coordinates.
private enum Fabrik {
    static func solve(_ chain: [StickmanPoint], target: CGPoint) throws -> [CGPoint]? {
        guard chain.count >= 2 else { throw SceneLoadError(message: "FABRIK requires at least one bone") }
        let anchor = CGPoint(x: chain[0].x, y: chain[0].y)
        var pose = chain.map { CGPoint(x: $0.x, y: $0.y) }
        let tip = pose.count - 1
        let segments = 0..<tip
        var angles = segments.map { i in
            atan2(pose[i+1].y - pose[i].y, pose[i+1].x - pose[i].x)
        }
        let lengths = segments.map { i in
            hypot(pose[i+1].x - pose[i].x, pose[i+1].y - pose[i].y)
        }
        var previous = hypot(pose[tip].x - target.x, pose[tip].y - target.y)
        guard previous.isFinite, lengths.allSatisfy(\.isFinite) else {
            throw SceneLoadError(message: "Nonfinite FABRIK input")
        }
        if abs(pose[tip].x - target.x) < 1 && abs(pose[tip].y - target.y) < 1 { return nil }

        // Use the last segment heading when projection puts both ends together.
        // The forward pass adjusts the incoming angle, the backward pass the outgoing one.
        func project(_ i: Int, towardAnchor: Bool) {
            let dx = pose[i+1].x - pose[i].x
            let dy = pose[i+1].y - pose[i].y
            var angle = dx == 0 && dy == 0 ? angles[i] : atan2(dy, dx)
            let joint = towardAnchor ? i+1 : i
            if joint > 0, joint < tip, let limits = chain[joint].rotationLimits {
                let other = towardAnchor ? angles[i+1] : angles[i-1]
                let delta = towardAnchor ? other - angle : angle - other
                let turn = atan2(sin(delta), cos(delta))
                let lower = limits.minimum ?? 0
                let upper = limits.maximum ?? 0
                if turn < lower - 0.0001 || turn > upper + 0.0001 {
                    let bounded = min(upper, max(lower, turn))
                    angle = towardAnchor ? other - bounded : other + bounded
                }
            }
            angles[i] = angle
            let origin = towardAnchor ? pose[i+1] : pose[i]
            let distance = towardAnchor ? -lengths[i] : lengths[i]
            let moving = towardAnchor ? i : i + 1
            pose[moving] = CGPoint(x: origin.x + distance * cos(angle), y: origin.y + distance * sin(angle))
        }

        for _ in 0..<64 {
            pose[tip] = target
            for i in segments.reversed() { project(i, towardAnchor: true) }
            pose[0] = anchor
            for i in segments { project(i, towardAnchor: false) }
            let distance = hypot(pose[tip].x - target.x, pose[tip].y - target.y)
            guard distance.isFinite else { throw SceneLoadError(message: "Nonfinite FABRIK projection") }
            // An unreachable target still produces a usable pose.
            if previous - distance < 0.05 { break }
            previous = distance
        }
        return pose
    }
}

extension StickmanUnit {
    mutating func solveKinematics(chain: [StickmanPoint], target: CGPoint) throws {
        guard let pose = try Fabrik.solve(chain, target: target) else { return }
        let index = Dictionary(uniqueKeysWithValues: points.indices.map { (points[$0].id, $0) })
        var result = points
        var transforms: [Int: CGAffineTransform] = [:]
        for i in 1..<chain.count {
            let point = chain[i]
            let parent = chain[i-1]
            let oldAngle = atan2(point.y - parent.y, point.x - parent.x)
            let newAngle = atan2(pose[i].y - pose[i-1].y, pose[i].x - pose[i-1].x)
            transforms[point.id] = CGAffineTransform(translationX: pose[i].x, y: pose[i].y)
                .rotated(by: newAngle - oldAngle)
                .translatedBy(x: -point.x, y: -point.y)
            guard let j = index[point.id] else { throw SceneLoadError(message: "Missing IK point \(point.id)") }
            result[j].x = pose[i].x
            result[j].y = pose[i].y
        }
        // Parent-first edges propagate the nearest solved endpoint's transform
        // to each side branch exactly once. The anchor has no transform.
        for edge in edges where transforms[edge.to] == nil {
            guard let transform = transforms[edge.from] else { continue }
            guard let j = index[edge.to] else { throw SceneLoadError(message: "Missing IK child \(edge.to)") }
            let moved = CGPoint(x: points[j].x, y: points[j].y).applying(transform)
            result[j].x = moved.x
            result[j].y = moved.y
            transforms[edge.to] = transform
        }
        guard result.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else {
            throw SceneLoadError(message: "Nonfinite FABRIK pose for \(name)")
        }
        points = result
    }
}
