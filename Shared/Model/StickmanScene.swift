import CoreGraphics

enum Attachable: Hashable {
    case none
    case master
    case slave
}

struct SlaveAttachment: Equatable, Hashable {
    var masterName: String
    var masterPointId: Int
}

struct MasterTarget: Equatable {
    var unitName: String
    var pointId: Int
}

struct StickmanPoint: Identifiable {
    let id: Int
    var x: CGFloat
    var y: CGFloat
    var isBase: Bool
    var parentId: Int?
    var attachable: Attachable = .none
    var attachedMasterName: String? = nil
    var attachedMasterPointId: Int? = nil
    var semanticName: String? = nil
    var fixed: Bool = false
    var stretchable: Bool = false
    var kinematicStart: Bool = false
    var kinematicStop: Bool = false
}

struct StickmanEdge {
    let from: Int
    let to: Int
}

enum StickmanUnitType {
    case unit
    case bubble
}

struct StickmanUnit {
    /// Android `Unit.ATTACH_RADIUS`. Scene-unit nudge on detach.
    static let attachRadius: CGFloat = 25
    /// Red/green hold circles, in screen points. Snap distance matches the circle.
    static let exposeMarkerRadius: CGFloat = attachRadius / 1.5

    var name: String
    var points: [StickmanPoint]
    var edges: [StickmanEdge]
    var scale: CGFloat = 1
    var alpha: CGFloat = 1
    var arrange: Int = 0
    var flipped: Bool = false
    var assetsState: Int = 0
    var unitType: StickmanUnitType = .unit
    var bubble: BubbleMeta? = nil
    var effect: CameraEffect = .none

    func point(id: Int) throws -> StickmanPoint {
        guard let point = points.first(where: { $0.id == id }) else {
            throw SceneLoadError(message: "StickmanUnit '\(name)' missing point \(id)")
        }
        return point
    }

    /// Non-fatal lookup for render loops and view bodies: a missing point means skip, not crash.
    func point(optionalId id: Int) -> StickmanPoint? {
        points.first(where: { $0.id == id })
    }

    /// Adds a child tip at `dest` under `parentId` and rebuilds edges. Returns the new point id.
    @discardableResult
    mutating func addPointWithEdge(parentId: Int, destX: CGFloat, destY: CGFloat) throws -> Int {
        _ = try point(id: parentId)
        let newId = (points.map(\.id).max() ?? 0) + 1
        if points.contains(where: { $0.id == newId }) {
            throw SceneLoadError(message: "StickmanUnit '\(name)' already has point \(newId)")
        }
        points.append(
            StickmanPoint(id: newId, x: destX, y: destY, isBase: false, parentId: parentId)
        )
        try link()
        return newId
    }

    /// Gallery attach: new child at `length` from parent, angled like Android `EditUnit.addPointWithEdge`.
    @discardableResult
    mutating func addGalleryBonePoint(parentId: Int, length: CGFloat = 200) throws -> Int {
        let parent = try point(id: parentId)
        var dx: CGFloat = 150
        var dy: CGFloat = 0
        if let upper = upperEdge(of: parentId) {
            let start = try point(id: upper.from)
            let end = try point(id: upper.to)
            let baseDeg = atan2(end.y - start.y, end.x - start.x) * 180 / .pi
            let angleDeg = baseDeg + CGFloat(Int.random(in: 0..<12)) * 30
            let rads = angleDeg * .pi / 180
            // Match Android: dx = sin(θ) * 50, dy = cos(θ) * 50
            dx = sin(rads) * 50
            dy = cos(rads) * 50
        }
        let dist = hypot(dx, dy)
        if dist < 0.001 {
            throw SceneLoadError(message: "StickmanUnit '\(name)' gallery bone direction is zero")
        }
        let scale = length / dist
        return try addPointWithEdge(
            parentId: parentId,
            destX: parent.x + dx * scale,
            destY: parent.y + dy * scale
        )
    }

    /// Splits edge `from → to` at fraction `t` in `(0, 1)`, inserting a new intermediate point `A`
    /// with `parentId = from` and reparenting `to` under `A`. Returns the new point id `A`.
    @discardableResult
    mutating func splitEdge(from: Int, to: Int, t: CGFloat) throws -> Int {
        if t <= 0 || t >= 1 {
            throw SceneLoadError(message: "StickmanUnit '\(name)' splitEdge t \(t) out of (0, 1)")
        }
        let start = try point(id: from)
        guard let endIndex = points.firstIndex(where: { $0.id == to }) else {
            throw SceneLoadError(message: "StickmanUnit '\(name)' missing point \(to)")
        }
        if points[endIndex].parentId != from {
            throw SceneLoadError(message: "StickmanUnit '\(name)' edge \(from)->\(to) is not parent->child")
        }
        let end = points[endIndex]
        let newId = (points.map(\.id).max() ?? 0) + 1
        if points.contains(where: { $0.id == newId }) {
            throw SceneLoadError(message: "StickmanUnit '\(name)' already has point \(newId)")
        }
        let midX = start.x + t * (end.x - start.x)
        let midY = start.y + t * (end.y - start.y)
        let midPoint = StickmanPoint(
            id: newId,
            x: midX,
            y: midY,
            isBase: false,
            parentId: from
        )
        points[endIndex].parentId = newId
        points.append(midPoint)
        try link()
        return newId
    }

    /// Deletes `id` and every descendant. Base point is not deletable.
    mutating func deletePointSubtree(id: Int) throws {
        let target = try point(id: id)
        if target.isBase {
            throw SceneLoadError(message: "StickmanUnit '\(name)' cannot delete base \(id)")
        }
        let remove = Set([id] + (try descendants(of: id)))
        points.removeAll { remove.contains($0.id) }
        try link()
    }

    /// Android `EditPointDialog` Apply: attachable + invisible (`fixed`) + stretchable.
    /// Slave is base-only. `stretchable == nil` keeps the stored flag (Android keeps it
    /// while the checkbox is disabled by kinematics).
    mutating func applyPointProps(
        id: Int,
        attachable: Attachable,
        fixed: Bool,
        stretchable: Bool?
    ) throws {
        guard let index = points.firstIndex(where: { $0.id == id }) else {
            throw SceneLoadError(message: "StickmanUnit '\(name)' missing point \(id)")
        }
        let isBase = points[index].isBase
        if attachable == .slave && !isBase {
            throw SceneLoadError(message: "StickmanUnit '\(name)' slave only on base, got point \(id)")
        }
        points[index].fixed = isBase ? false : fixed
        points[index].attachable = attachable
        if let stretchable {
            points[index].stretchable = !isBase && stretchable
        }
    }

    /// Android `Frame.canBeDragged` — Invisible points and enslaved bases are not grab handles.
    func canBeDragged(_ point: StickmanPoint) -> Bool {
        if point.fixed {
            return false
        }
        if point.isBase && SlavesRegistry.isEnslaved(self) {
            return false
        }
        return true
    }

    /// Parent→child edge that ends at `id`, if any.
    func upperEdge(of id: Int) -> StickmanEdge? {
        edges.first { $0.to == id }
    }

    mutating func link() throws {
        let bases = points.filter(\.isBase)
        if bases.count != 1 {
            throw SceneLoadError(message: "StickmanUnit '\(name)' must have exactly one base, got \(bases.map(\.id))")
        }
        if bases[0].parentId != nil {
            throw SceneLoadError(message: "StickmanUnit '\(name)' base \(bases[0].id) has parentId")
        }
        var byId: [Int: StickmanPoint] = [:]
        for point in points {
            if byId[point.id] != nil {
                throw SceneLoadError(message: "StickmanUnit '\(name)' duplicate point \(point.id)")
            }
            byId[point.id] = point
        }
        for point in points {
            if point.isBase { continue }
            guard let parentId = point.parentId else {
                throw SceneLoadError(message: "StickmanUnit '\(name)' point \(point.id) has no parent")
            }
            if byId[parentId] == nil {
                throw SceneLoadError(message: "StickmanUnit '\(name)' point \(point.id) parent \(parentId) missing")
            }
        }
        var edges: [StickmanEdge] = []
        var seen: Set<Int> = []
        func walk(_ id: Int) throws {
            if seen.contains(id) {
                throw SceneLoadError(message: "StickmanUnit '\(name)' cycle at \(id)")
            }
            seen.insert(id)
            for child in points where child.parentId == id {
                edges.append(StickmanEdge(from: id, to: child.id))
                try walk(child.id)
            }
        }
        try walk(bases[0].id)
        if seen.count != points.count {
            let missing = points.map(\.id).filter { !seen.contains($0) }
            throw SceneLoadError(message: "StickmanUnit '\(name)' disconnected points \(missing)")
        }
        self.edges = edges
    }

    func descendants(of id: Int) throws -> [Int] {
        _ = try point(id: id)
        var result: [Int] = []
        var seen: Set<Int> = [id]
        var queue = [id]
        while let current = queue.first {
            queue.removeFirst()
            for edge in edges where edge.from == current {
                if seen.contains(edge.to) {
                    throw SceneLoadError(message: "StickmanUnit '\(name)' cycle at \(edge.to)")
                }
                seen.insert(edge.to)
                result.append(edge.to)
                queue.append(edge.to)
            }
        }
        return result
    }

    /// Android `EditUnit.collectKinematicChainPoints`: every point covered by a
    /// Start → Stop/Base/fixed segment, inclusive of both ends.
    func kinematicChainPointIds() -> Set<Int> {
        var chain: Set<Int> = []
        let byId = Dictionary(uniqueKeysWithValues: points.map { ($0.id, $0) })
        for start in points where start.kinematicStart && !start.isBase {
            var current: StickmanPoint? = start
            while let point = current, !point.isBase {
                chain.insert(point.id)
                guard let parentId = point.parentId, let parent = byId[parentId] else {
                    break
                }
                chain.insert(parent.id)
                if parent.isBase || parent.kinematicStop || parent.fixed {
                    break
                }
                current = parent
            }
        }
        return chain
    }

    /// Android `EditUnit.clearStretchableCoveredByKinematics`. IK wins over stretch, so a
    /// point on a kinematic chain must not carry the flag into a saved item.
    /// - Returns: true when any flag was cleared.
    mutating func clearStretchableOnKinematicChain() -> Bool {
        let chain = kinematicChainPointIds()
        var cleared = false
        for index in points.indices where chain.contains(points[index].id) && points[index].stretchable {
            points[index].stretchable = false
            cleared = true
        }
        return cleared
    }

    mutating func translateAll(dx: CGFloat, dy: CGFloat) {
        for i in points.indices {
            points[i].x += dx
            points[i].y += dy
        }
    }

    /// Android `Unit.flipBones` — mirror X across `axisX`. Free unit keeps its base.
    mutating func flipBones(around axisX: CGFloat) {
        let keepBase = !SlavesRegistry.isEnslaved(self)
        for i in points.indices {
            if points[i].isBase && keepBase {
                continue
            }
            points[i].x = axisX + (axisX - points[i].x)
        }
    }

    mutating func flipBitmaps() {
        flipped.toggle()
    }

    mutating func placeInScene(width: CGFloat, height: CGFloat, scale factor: CGFloat) throws {
        if width <= 0 || height <= 0 {
            throw SceneLoadError(message: "StickmanUnit '\(name)' scene size \(width)x\(height)")
        }
        if factor <= 0 {
            throw SceneLoadError(message: "StickmanUnit '\(name)' place scale is \(factor)")
        }
        translateAll(dx: width / 2, dy: height / 2)
        let base = try basePoint()
        scaleBy(pivotX: base.x, pivotY: base.y, factor: factor)
    }

    mutating func rotateAroundParent(id: Int, destX: CGFloat, destY: CGFloat) throws {
        let grabbed = try point(id: id)
        guard let parentId = grabbed.parentId else {
            throw SceneLoadError(message: "StickmanUnit '\(name)' point \(id) has no parent")
        }
        let parent = try point(id: parentId)
        let dx = destX - parent.x
        let dy = destY - parent.y
        if hypot(dx, dy) < 1e-6 { return }
        let dAngle = atan2(dy, dx) - atan2(grabbed.y - parent.y, grabbed.x - parent.x)
        let transform = CGAffineTransform.identity
            .translatedBy(x: parent.x, y: parent.y)
            .rotated(by: dAngle)
            .translatedBy(x: -parent.x, y: -parent.y)
        for rotateId in [id] + (try descendants(of: id)) {
            guard let index = points.firstIndex(where: { $0.id == rotateId }) else {
                throw SceneLoadError(message: "StickmanUnit '\(name)' missing point \(rotateId)")
            }
            let p = CGPoint(x: points[index].x, y: points[index].y).applying(transform)
            points[index].x = p.x
            points[index].y = p.y
        }
    }

    mutating func drag(id: Int, destX: CGFloat, destY: CGFloat) throws {
        let grabbed = try point(id: id)
        if grabbed.isBase {
            translateAll(dx: destX - grabbed.x, dy: destY - grabbed.y)
        } else {
            try rotateAroundParent(id: id, destX: destX, destY: destY)
        }
    }

    mutating func movePointAndDescendants(id: Int, destX: CGFloat, destY: CGFloat) throws {
        let grabbed = try point(id: id)
        if grabbed.isBase {
            return
        }
        let dx = destX - grabbed.x
        let dy = destY - grabbed.y
        for moveId in [id] + (try descendants(of: id)) {
            guard let index = points.firstIndex(where: { $0.id == moveId }) else {
                throw SceneLoadError(message: "StickmanUnit '\(name)' missing point \(moveId)")
            }
            points[index].x += dx
            points[index].y += dy
        }
    }

    /// Android `PointManipulator.stretchMove`: place `id` exactly at the destination and
    /// translate its descendants by the same delta. No rotation, no length clamp —
    /// the picture stretches to cover whatever length the user drags.
    mutating func stretchMove(id: Int, destX: CGFloat, destY: CGFloat) throws {
        let grabbed = try point(id: id)
        if grabbed.isBase {
            throw SceneLoadError(message: "StickmanUnit '\(name)' cannot stretch base \(id)")
        }
        let dx = destX - grabbed.x
        let dy = destY - grabbed.y
        for moveId in [id] + (try descendants(of: id)) {
            guard let index = points.firstIndex(where: { $0.id == moveId }) else {
                throw SceneLoadError(message: "StickmanUnit '\(name)' missing point \(moveId)")
            }
            points[index].x += dx
            points[index].y += dy
        }
    }

    /// Android `PointManipulator.restoreRestLength`: puts `id` back on the same ray from its
    /// parent at `rest * scale`. `rest` is the unscaled model length from `model.xml`.
    mutating func restoreRestLength(id: Int, rest: CGFloat) throws {
        let target = try point(id: id)
        if target.isBase {
            throw SceneLoadError(message: "StickmanUnit '\(name)' cannot restore base \(id)")
        }
        guard let parentId = target.parentId else {
            throw SceneLoadError(message: "StickmanUnit '\(name)' point \(id) has no parent")
        }
        if rest <= 0 || scale <= 0 {
            throw SceneLoadError(
                message: "StickmanUnit '\(name)' point \(id) rest \(rest) scale \(scale)"
            )
        }
        let parent = try point(id: parentId)
        let dx = target.x - parent.x
        let dy = target.y - parent.y
        let current = hypot(dx, dy)
        if current <= 0 {
            throw SceneLoadError(message: "StickmanUnit '\(name)' point \(id) sits on its parent")
        }
        let factor = (rest * scale) / current
        try stretchMove(id: id, destX: parent.x + dx * factor, destY: parent.y + dy * factor)
    }

    func basePoint() throws -> StickmanPoint {
        let bases = points.filter(\.isBase)
        if bases.count != 1 {
            throw SceneLoadError(message: "StickmanUnit '\(name)' must have exactly one base, got \(bases.map(\.id))")
        }
        return bases[0]
    }

    /// Non-fatal lookup for render loops and view bodies: a bad base count means skip, not crash.
    func basePointOrNil() -> StickmanPoint? {
        let bases = points.filter(\.isBase)
        return bases.count == 1 ? bases[0] : nil
    }

    /// Android `AssetsOpsImpl.doUpdateBoundingBoxFor` — skeleton points PLUS every
    /// edge bitmap's four mapped corners, expanded to the 60-unit minimum.
    /// `FrameRasterizer.unitBoundingBox` and `UnitAssets.assetCornerPoints` are the
    /// same walk; the handler box must match the one the touch code already uses.
    func axisBounds(assets: UnitAssets) throws -> (minX: CGFloat, minY: CGFloat, maxX: CGFloat, maxY: CGFloat) {
        if points.isEmpty {
            throw SceneLoadError(message: "StickmanUnit '\(name)' has no points")
        }
        var minX = points.map(\.x).min()!
        var maxX = points.map(\.x).max()!
        var minY = points.map(\.y).min()!
        var maxY = points.map(\.y).max()!
        for corner in assets.assetCornerPoints(for: self, state: assetsState) {
            minX = min(minX, corner.x)
            maxX = max(maxX, corner.x)
            minY = min(minY, corner.y)
            maxY = max(maxY, corner.y)
        }
        if maxX - minX < 60 {
            minX -= 30
            maxX += 30
        }
        if maxY - minY < 60 {
            minY -= 30
            maxY += 30
        }
        return (minX, minY, maxX, maxY)
    }

    func handlerCenters(sceneScale: CGFloat, assets: UnitAssets) throws -> (move: CGPoint, rotate: CGPoint, scale: CGPoint) {
        if sceneScale <= 0 {
            throw SceneLoadError(message: "StickmanUnit '\(name)' handler sceneScale is \(sceneScale)")
        }
        let bb = try axisBounds(assets: assets)
        let offset = 30 / sceneScale
        let corner = offset / 1.5
        return (
            move: CGPoint(x: (bb.minX + bb.maxX) / 2, y: bb.maxY + offset),
            rotate: CGPoint(x: bb.minX - corner, y: bb.minY - corner),
            scale: CGPoint(x: bb.maxX + corner, y: bb.minY - corner)
        )
    }

    mutating func scaleBy(pivotX: CGFloat, pivotY: CGFloat, factor: CGFloat) {
        for i in points.indices {
            let xDiff = (pivotX - points[i].x) * factor
            let yDiff = (pivotY - points[i].y) * factor
            points[i].x = pivotX - xDiff
            points[i].y = pivotY - yDiff
        }
        scale *= factor
    }

    mutating func scaleAt(pivotX: CGFloat, pivotY: CGFloat, target: CGFloat) throws {
        if scale <= 0 {
            throw SceneLoadError(message: "StickmanUnit '\(name)' scale is \(scale)")
        }
        if target <= 0 {
            throw SceneLoadError(message: "StickmanUnit '\(name)' target scale is \(target)")
        }
        scaleBy(pivotX: pivotX, pivotY: pivotY, factor: 1 / scale)
        scale = target
        for i in points.indices {
            let xDiff = (pivotX - points[i].x) * scale
            let yDiff = (pivotY - points[i].y) * scale
            points[i].x = pivotX - xDiff
            points[i].y = pivotY - yDiff
        }
    }

    mutating func rotate(radians: CGFloat, pivotX: CGFloat, pivotY: CGFloat) {
        let transform = CGAffineTransform.identity
            .translatedBy(x: pivotX, y: pivotY)
            .rotated(by: radians)
            .translatedBy(x: -pivotX, y: -pivotY)
        for i in points.indices {
            let p = CGPoint(x: points[i].x, y: points[i].y).applying(transform)
            points[i].x = p.x
            points[i].y = p.y
        }
    }

    /// Copy interpolated pose onto this instance; keep attachment / identity fields.
    mutating func applyPose(from other: StickmanUnit, channel: TweenChannel = .both) throws {
        if name != other.name {
            throw SceneLoadError(message: "StickmanUnit '\(name)' applyPose from '\(other.name)'")
        }
        if channel.includesMotion {
            for i in points.indices {
                guard let src = other.points.first(where: { $0.id == points[i].id }) else {
                    throw SceneLoadError(message: "StickmanUnit '\(name)' applyPose missing point \(points[i].id)")
                }
                points[i].x = src.x
                points[i].y = src.y
            }
            scale = other.scale
            flipped = other.flipped
        }
        if channel.includesColor {
            alpha = other.alpha
            effect = other.effect
        }
    }

    func handlerRotateDiff(handler: CGPoint) throws -> CGFloat {
        if edges.isEmpty {
            throw SceneLoadError(message: "StickmanUnit '\(name)' has no edges for rotate handler")
        }
        let base = try basePoint()
        let handlerAngle = atan2(handler.y - base.y, handler.x - base.x)
        let from = try point(id: edges[0].from)
        let to = try point(id: edges[0].to)
        let edgeAngle = atan2(to.y - from.y, to.x - from.x)
        return edgeAngle - handlerAngle
    }

    mutating func stripAttachment() throws {
        guard let index = points.firstIndex(where: \.isBase) else {
            throw SceneLoadError(message: "StickmanUnit '\(name)' has no base")
        }
        points[index].attachedMasterName = nil
        points[index].attachedMasterPointId = nil
    }

    mutating func rotateToHandler(handler: CGPoint, constDiff: CGFloat) throws {
        if edges.isEmpty {
            throw SceneLoadError(message: "StickmanUnit '\(name)' has no edges for rotate handler")
        }
        let base = try basePoint()
        let pivotAngle = atan2(handler.y - base.y, handler.x - base.x)
        let from = try point(id: edges[0].from)
        let to = try point(id: edges[0].to)
        let edgeAngle = atan2(to.y - from.y, to.x - from.x)
        rotate(radians: constDiff - (edgeAngle - pivotAngle), pivotX: base.x, pivotY: base.y)
    }

    mutating func nextState(states: [Int], current: Int, backward: Bool, loop: Bool) throws -> (state: Int, backward: Bool) {
        var states = states
        if states.isEmpty {
            throw SceneLoadError(message: "StickmanUnit '\(name)' has no asset states")
        }
        let currentState = states.contains(current) ? current : states[0]
        guard let currentIndex = states.firstIndex(of: currentState) else {
            throw SceneLoadError(message: "StickmanUnit '\(name)' missing state \(currentState)")
        }
        rotateStates(&states, by: backward ? 1 : -1)
        let newState = states[currentIndex]
        assetsState = newState
        var nextBackward = backward
        if loop {
            if backward && newState == states.min() {
                nextBackward = false
            } else if !backward && newState == states.max() {
                nextBackward = true
            }
        }
        return (newState, nextBackward)
    }

    private func rotateStates(_ states: inout [Int], by distance: Int) {
        let count = states.count
        if count == 0 {
            return
        }
        let shift = ((distance % count) + count) % count
        states = Array(states.suffix(shift) + states.prefix(count - shift))
    }
}

struct StickmanFrame {
    var id: Int
    var units: [StickmanUnit]
    var bgName: String? = nil
    var bgMove: PictureMove = .identity
    var cameraMove: PictureMove = .identity
    var cameraEffect: CameraEffect = .none
    var backgroundEffect: CameraEffect = .none
    var originFrameIndex: Int = 0
    var slaves = SlavesRegistry()

    func unit(named name: String) throws -> StickmanUnit {
        guard let unit = units.first(where: { $0.name == name }) else {
            throw SceneLoadError(message: "StickmanFrame \(id) missing unit '\(name)'")
        }
        return unit
    }

    /// Non-fatal lookup for view bodies: a missing unit means not-ready, not crash.
    func unit(namedOrNil name: String) -> StickmanUnit? {
        units.first(where: { $0.name == name })
    }

    mutating func refreshAttachments() throws {
        try slaves.populate(units: units)
    }

    /// Android `Unit.setAlpha(alpha, true)` — this unit and its slaves.
    mutating func setUnitAlpha(_ alpha: CGFloat, unitNamed name: String) throws {
        if alpha < 0 || alpha > 1 {
            throw SceneLoadError(message: "StickmanFrame \(id) opacity \(alpha) for '\(name)'")
        }
        guard units.contains(where: { $0.name == name }) else {
            throw SceneLoadError(message: "StickmanFrame \(id) opacity missing '\(name)'")
        }
        try refreshAttachments()
        let names = [name] + slaves.allSlaves(of: name)
        for slaveName in names {
            guard let index = units.firstIndex(where: { $0.name == slaveName }) else {
                throw SceneLoadError(message: "StickmanFrame \(id) opacity missing slave '\(slaveName)'")
            }
            units[index].alpha = alpha
        }
    }

    mutating func setUnitEffect(_ effect: CameraEffect, unitNamed name: String) throws {
        guard units.contains(where: { $0.name == name }) else {
            throw SceneLoadError(message: "StickmanFrame \(id) effect missing '\(name)'")
        }
        try refreshAttachments()
        let names = [name] + slaves.allSlaves(of: name)
        for slaveName in names {
            guard let index = units.firstIndex(where: { $0.name == slaveName }) else {
                throw SceneLoadError(message: "StickmanFrame \(id) effect missing slave '\(slaveName)'")
            }
            units[index].effect = effect
        }
    }

    /// Android `Unit.flip` — mirror this unit and its slaves across this unit's base X.
    mutating func flipUnit(named name: String) throws {
        guard let source = units.first(where: { $0.name == name }) else {
            throw SceneLoadError(message: "StickmanFrame \(id) flip missing '\(name)'")
        }
        try refreshAttachments()
        let axisX = try source.basePoint().x
        let names = [name] + slaves.allSlaves(of: name)
        for slaveName in names {
            guard let index = units.firstIndex(where: { $0.name == slaveName }) else {
                throw SceneLoadError(message: "StickmanFrame \(id) flip missing slave '\(slaveName)'")
            }
            units[index].flipBones(around: axisX)
            units[index].flipBitmaps()
        }
        try refreshAttachments()
    }

    mutating func deleteConnectedUnit(named name: String) throws {
        guard let victim = units.first(where: { $0.name == name }) else {
            throw SceneLoadError(message: "StickmanFrame \(id) missing unit '\(name)'")
        }
        try refreshAttachments()
        let names = Set([victim.name] + slaves.allSlaves(of: victim.name))
        units.removeAll { names.contains($0.name) }
        try refreshAttachments()
    }

    func canRearrange(unitNamed name: String, forward: Bool) throws -> Bool {
        guard let unit = units.first(where: { $0.name == name }) else {
            throw SceneLoadError(message: "StickmanFrame \(id) missing unit '\(name)'")
        }
        let boundary = forward ? units.map(\.arrange).max() : units.map(\.arrange).min()
        guard let boundary else {
            throw SceneLoadError(message: "StickmanFrame \(id) has no units")
        }
        return forward ? unit.arrange < boundary : unit.arrange > boundary
    }

    mutating func rearrange(unitNamed name: String, forward: Bool) throws {
        guard let index = units.firstIndex(where: { $0.name == name }) else {
            throw SceneLoadError(message: "StickmanFrame \(id) missing unit '\(name)'")
        }
        guard try canRearrange(unitNamed: name, forward: forward) else { return }
        let oldArrange = units[index].arrange
        let newArrange = oldArrange + (forward ? 1 : -1)
        if let swapIndex = units.firstIndex(where: { $0.arrange == newArrange }) {
            units[swapIndex].arrange = oldArrange
        }
        units[index].arrange = newArrange
    }

    mutating func moveToDrawOrderIndex(unitNamed name: String, newIndex: Int) throws {
        var order = units.sorted {
            if $0.arrange != $1.arrange { return $0.arrange < $1.arrange }
            return $0.name < $1.name
        }
        guard newIndex >= 0 && newIndex < order.count else {
            throw SceneLoadError(message: "StickmanFrame \(id) draw order index \(newIndex) out of \(order.count)")
        }
        guard let index = order.firstIndex(where: { $0.name == name }) else {
            throw SceneLoadError(message: "StickmanFrame \(id) missing unit '\(name)'")
        }
        let unit = order.remove(at: index)
        order.insert(unit, at: newIndex)
        for (arrange, ordered) in order.enumerated() {
            guard let unitIndex = units.firstIndex(where: { $0.name == ordered.name }) else {
                throw SceneLoadError(message: "StickmanFrame \(id) missing ordered unit '\(ordered.name)'")
            }
            units[unitIndex].arrange = arrange
        }
    }

    mutating func moveUnitToMaster(named name: String) throws {
        guard let index = units.firstIndex(where: { $0.name == name }) else {
            throw SceneLoadError(message: "StickmanFrame \(id) missing unit '\(name)'")
        }
        guard let attachment = SlavesRegistry.attachment(of: units[index]) else {
            return
        }
        let master = try unit(named: attachment.masterName)
        let target = try master.point(id: attachment.masterPointId)
        let base = try units[index].basePoint()
        units[index].translateAll(dx: target.x - base.x, dy: target.y - base.y)
    }

    /// Android `Frame.findCloseMasterPoint` plus `Unit.canAttachTo`. Nearest vacant master inside `radius`.
    func nearestAttachTarget(for name: String, radius: CGFloat) throws -> MasterTarget? {
        if radius <= 0 {
            throw SceneLoadError(message: "StickmanFrame \(id) attach radius \(radius)")
        }
        guard let slave = units.first(where: { $0.name == name }) else {
            throw SceneLoadError(message: "StickmanFrame \(id) missing unit '\(name)'")
        }
        guard SlavesRegistry.isStraying(slave) else {
            return nil
        }
        let base = try slave.basePoint()
        var best: (target: MasterTarget, dist: CGFloat)?
        for other in units where other.name != slave.name {
            for point in other.points where point.attachable == .master {
                let target = MasterTarget(unitName: other.name, pointId: point.id)
                guard try canAttach(slave, to: target) else { continue }
                let dist = hypot(point.x - base.x, point.y - base.y)
                if dist < radius {
                    if let current = best {
                        if dist < current.dist {
                            best = (target, dist)
                        }
                    } else {
                        best = (target, dist)
                    }
                }
            }
        }
        return best?.target
    }

    func canAttach(_ slave: StickmanUnit, to target: MasterTarget) throws -> Bool {
        guard let master = units.first(where: { $0.name == target.unitName }) else {
            return false
        }
        guard master.points.contains(where: { $0.id == target.pointId && $0.attachable == .master }) else {
            return false
        }
        guard isMasterVacant(target) else {
            return false
        }
        let connected = try SlavesRegistry.allConnected(of: slave, in: units)
        return !connected.contains(where: { $0.name == target.unitName })
    }

    /// Android `Unit.doAttachTo` — snap this straying unit and its slaves onto the master point.
    mutating func attach(named name: String, to target: MasterTarget) throws -> Bool {
        guard let index = units.firstIndex(where: { $0.name == name }) else {
            return false
        }
        guard SlavesRegistry.isStraying(units[index]) else {
            return false
        }
        guard try canAttach(units[index], to: target) else {
            return false
        }
        guard let master = units.first(where: { $0.name == target.unitName }),
              let point = master.points.first(where: { $0.id == target.pointId })
        else {
            return false
        }
        guard let baseIndex = units[index].points.firstIndex(where: \.isBase) else {
            throw SceneLoadError(message: "StickmanFrame \(id) '\(name)' has no base")
        }
        units[index].points[baseIndex].attachedMasterName = target.unitName
        units[index].points[baseIndex].attachedMasterPointId = target.pointId
        let base = try units[index].basePoint()
        try shiftUnitAndSlaves(named: name, dx: point.x - base.x, dy: point.y - base.y)
        return true
    }

    /// Android `Unit.detachAndShift`.
    mutating func detachAndShift(named name: String) throws -> Bool {
        guard let index = units.firstIndex(where: { $0.name == name }) else {
            return false
        }
        guard SlavesRegistry.isEnslaved(units[index]) else {
            return false
        }
        try units[index].stripAttachment()
        try shiftUnitAndSlaves(
            named: name,
            dx: StickmanUnit.attachRadius,
            dy: StickmanUnit.attachRadius
        )
        return true
    }

    private func isMasterVacant(_ target: MasterTarget) -> Bool {
        !units.contains { unit in
            guard let attachment = SlavesRegistry.attachment(of: unit) else { return false }
            return attachment.masterName == target.unitName && attachment.masterPointId == target.pointId
        }
    }

    /// Slaves only. The named unit is already at its new pose.
    mutating func shiftSlaves(of name: String, dx: CGFloat, dy: CGFloat) throws {
        if dx == 0 && dy == 0 { return }
        try refreshAttachments()
        for slaveName in slaves.allSlaves(of: name) {
            guard let index = units.firstIndex(where: { $0.name == slaveName }) else {
                throw SceneLoadError(message: "StickmanFrame \(id) shift missing '\(slaveName)'")
            }
            units[index].translateAll(dx: dx, dy: dy)
        }
    }

    private mutating func shiftUnitAndSlaves(named name: String, dx: CGFloat, dy: CGFloat) throws {
        guard let index = units.firstIndex(where: { $0.name == name }) else {
            throw SceneLoadError(message: "StickmanFrame \(id) shift missing '\(name)'")
        }
        units[index].translateAll(dx: dx, dy: dy)
        try shiftSlaves(of: name, dx: dx, dy: dy)
    }

    /// Android `applyMatrix(..., includingSlaves)` and `PointManipulator` — slaves ride the master point.
    mutating func followAttachedSlaves(old: StickmanUnit, new: StickmanUnit) throws {
        if old.name != new.name {
            throw SceneLoadError(message: "StickmanFrame \(id) follow renamed '\(old.name)' to '\(new.name)'")
        }
        for point in old.points where !new.points.contains(where: { $0.id == point.id }) {
            throw SceneLoadError(message: "StickmanFrame \(id) '\(new.name)' lost point \(point.id)")
        }
        try refreshAttachments()
        let slaveNames = slaves.allSlaves(of: new.name)
        if slaveNames.isEmpty { return }

        if let shift = try Self.translation(from: old, to: new) {
            if shift.dx == 0 && shift.dy == 0 { return }
            try translateUnits(slaveNames, dx: shift.dx, dy: shift.dy)
            return
        }
        if new.scale != old.scale {
            if old.scale <= 0 {
                throw SceneLoadError(message: "StickmanFrame \(id) '\(new.name)' scale is \(old.scale)")
            }
            try followScale(slaveNames, factor: new.scale / old.scale)
            return
        }
        let pivot = try new.basePoint()
        let oldBase = try old.basePoint()
        if hypot(pivot.x - oldBase.x, pivot.y - oldBase.y) < 0.05,
           let angle = Self.uniformRotation(from: old, to: new, pivotX: pivot.x, pivotY: pivot.y),
           abs(angle) > 0.0001 {
            try rotateUnits(slaveNames, radians: angle, pivotX: pivot.x, pivotY: pivot.y)
            return
        }
        if let limb = Self.limbRotation(from: old, to: new), abs(limb.angle) > 0.0001 {
            try followLimb(masterName: new.name, limb)
            return
        }
        try glueSlaves(masterName: new.name, old: old, new: new)
    }

    private mutating func followScale(_ slaveNames: [String], factor: CGFloat) throws {
        if factor <= 0 {
            throw SceneLoadError(message: "StickmanFrame \(id) slave scale factor \(factor)")
        }
        // slaveDepth does not throw; only the unit lookup can.
        let depths = try slaveNames.map { (name: String) in
            (name, SlavesRegistry.slaveDepth(try unit(named: name), in: units))
        }
        let ordered = depths.sorted { $0.1 < $1.1 }.map(\.0)
        for name in ordered {
            guard let index = units.firstIndex(where: { $0.name == name }) else {
                throw SceneLoadError(message: "StickmanFrame \(id) scale missing '\(name)'")
            }
            let base = try units[index].basePoint()
            units[index].scaleBy(pivotX: base.x, pivotY: base.y, factor: factor)
        }
        for name in ordered {
            try moveUnitToMaster(named: name)
        }
    }

    private mutating func followLimb(masterName: String, _ limb: LimbTurn) throws {
        var names: [String] = []
        for unit in units {
            guard let attachment = SlavesRegistry.attachment(of: unit),
                  attachment.masterName == masterName,
                  limb.movedIds.contains(attachment.masterPointId)
            else { continue }
            names.append(unit.name)
            names.append(contentsOf: slaves.allSlaves(of: unit.name))
        }
        var seen: Set<String> = []
        let unique = names.filter { seen.insert($0).inserted }
        try rotateUnits(unique, radians: limb.angle, pivotX: limb.pivotX, pivotY: limb.pivotY)
    }

    /// Keep each slave's base on its master point when the pose edit was not a rigid move.
    private mutating func glueSlaves(masterName: String, old: StickmanUnit, new: StickmanUnit) throws {
        for unit in units {
            guard let attachment = SlavesRegistry.attachment(of: unit), attachment.masterName == masterName else {
                continue
            }
            guard let from = old.point(optionalId: attachment.masterPointId),
                  let to = new.point(optionalId: attachment.masterPointId)
            else {
                continue
            }
            let dx = to.x - from.x
            let dy = to.y - from.y
            if dx == 0 && dy == 0 { continue }
            let names = [unit.name] + slaves.allSlaves(of: unit.name)
            try translateUnits(names, dx: dx, dy: dy)
        }
    }

    private mutating func translateUnits(_ names: [String], dx: CGFloat, dy: CGFloat) throws {
        for name in names {
            guard let index = units.firstIndex(where: { $0.name == name }) else {
                throw SceneLoadError(message: "StickmanFrame \(id) shift missing '\(name)'")
            }
            units[index].translateAll(dx: dx, dy: dy)
        }
    }

    private mutating func rotateUnits(_ names: [String], radians: CGFloat, pivotX: CGFloat, pivotY: CGFloat) throws {
        for name in names {
            guard let index = units.firstIndex(where: { $0.name == name }) else {
                throw SceneLoadError(message: "StickmanFrame \(id) rotate missing '\(name)'")
            }
            units[index].rotate(radians: radians, pivotX: pivotX, pivotY: pivotY)
        }
    }

    private struct LimbTurn {
        var pivotX: CGFloat
        var pivotY: CGFloat
        var angle: CGFloat
        var movedIds: Set<Int>
    }

    private static func translation(from old: StickmanUnit, to new: StickmanUnit) throws -> (dx: CGFloat, dy: CGFloat)? {
        let dx = try new.basePoint().x - old.basePoint().x
        let dy = try new.basePoint().y - old.basePoint().y
        for point in old.points {
            guard let moved = new.points.first(where: { $0.id == point.id }) else { return nil }
            if moved.x - point.x != dx || moved.y - point.y != dy { return nil }
        }
        return (dx, dy)
    }

    /// One angle around `pivot` for every point that is not the pivot. Nil when the pose is not that rotation.
    private static func uniformRotation(
        from old: StickmanUnit,
        to new: StickmanUnit,
        pivotX: CGFloat,
        pivotY: CGFloat
    ) -> CGFloat? {
        var angle: CGFloat?
        for point in old.points {
            // A point new does not have is not a rotation of old.
            guard let moved = new.point(optionalId: point.id) else { return nil }
            guard let delta = rotationDelta(
                ox: point.x, oy: point.y, nx: moved.x, ny: moved.y, pivotX: pivotX, pivotY: pivotY
            ) else { continue }
            if let angle {
                if abs(wrapAngle(delta - angle)) > 0.02 { return nil }
            } else {
                angle = delta
            }
        }
        return angle
    }

    private static func limbRotation(from old: StickmanUnit, to new: StickmanUnit) -> LimbTurn? {
        var movedIds: [Int] = []
        var stationary: [StickmanPoint] = []
        for point in old.points {
            guard let moved = new.point(optionalId: point.id) else { return nil }
            if hypot(moved.x - point.x, moved.y - point.y) <= 0.05 {
                stationary.append(point)
            } else {
                movedIds.append(point.id)
            }
        }
        if movedIds.isEmpty || stationary.isEmpty { return nil }
        let parentIds = Set(movedIds.compactMap { old.point(optionalId: $0)?.parentId })
        let pivots = stationary.sorted { parentIds.contains($0.id) && !parentIds.contains($1.id) }
        for pivot in pivots {
            var angle: CGFloat?
            var matched = true
            for id in movedIds {
                guard let from = old.point(optionalId: id), let to = new.point(optionalId: id) else {
                    matched = false
                    break
                }
                guard let delta = rotationDelta(
                    ox: from.x, oy: from.y, nx: to.x, ny: to.y, pivotX: pivot.x, pivotY: pivot.y
                ) else {
                    matched = false
                    break
                }
                if let angle {
                    if abs(wrapAngle(delta - angle)) > 0.02 {
                        matched = false
                        break
                    }
                } else {
                    angle = delta
                }
            }
            if matched, let angle {
                return LimbTurn(pivotX: pivot.x, pivotY: pivot.y, angle: angle, movedIds: Set(movedIds))
            }
        }
        return nil
    }

    /// Nil when the point is the pivot, or its distance from the pivot changed.
    private static func rotationDelta(
        ox: CGFloat, oy: CGFloat, nx: CGFloat, ny: CGFloat,
        pivotX: CGFloat, pivotY: CGFloat
    ) -> CGFloat? {
        let oldX = ox - pivotX
        let oldY = oy - pivotY
        let newX = nx - pivotX
        let newY = ny - pivotY
        let oldLen = hypot(oldX, oldY)
        let newLen = hypot(newX, newY)
        if oldLen < 0.05 && newLen < 0.05 { return nil }
        if abs(oldLen - newLen) > 0.75 { return nil }
        return wrapAngle(atan2(newY, newX) - atan2(oldY, oldX))
    }

    private static func wrapAngle(_ angle: CGFloat) -> CGFloat {
        var value = angle
        let turn = CGFloat.pi * 2
        while value > .pi { value -= turn }
        while value < -.pi { value += turn }
        return value
    }

    func uniqueName(for name: String) throws -> String {
        try UnitName.unique(base: name, existing: units.map(\.name))
    }

    func clone() throws -> StickmanFrame {
        var copy = self
        try copy.refreshAttachments()
        return copy
    }

    /// Android `UnitPaster.pasteOnFrame` — unique names, masters first, arrange on top.
    func hasNameIntersection(_ structure: [StickmanUnit]) -> Bool {
        let names = Set(structure.map(\.name))
        return units.contains { names.contains($0.name) }
    }

    /// Android `Inbetweener.structureIntact` — same names and attachments, no extra slaves.
    func structureIntact(_ structure: [StickmanUnit]) throws -> Bool {
        guard let strRoot = structure.first(where: { SlavesRegistry.attachment(of: $0) == nil }) else {
            throw SceneLoadError(message: "StickmanFrame \(id) structure has no root")
        }
        guard units.contains(where: { $0.name == strRoot.name }) else {
            return false
        }
        var onFrameNames = Set(try SlavesRegistry.allConnected(of: unit(named: strRoot.name), in: units).map(\.name))
        let ordered = structure.sorted {
            SlavesRegistry.slaveDepth($0, in: structure) < SlavesRegistry.slaveDepth($1, in: structure)
        }
        for unit in ordered {
            guard let onFrame = units.first(where: { $0.name == unit.name }) else {
                return false
            }
            if SlavesRegistry.attachment(of: unit) != SlavesRegistry.attachment(of: onFrame) {
                return false
            }
            onFrameNames.remove(unit.name)
        }
        return onFrameNames.isEmpty
    }

    mutating func pasteStructure(_ structure: [StickmanUnit]) throws {
        if structure.isEmpty {
            throw SceneLoadError(message: "StickmanFrame \(id) pasteStructure empty")
        }
        let offset = units.map(\.arrange).max() ?? 0
        let ordered = structure.sorted {
            SlavesRegistry.slaveDepth($0, in: structure) < SlavesRegistry.slaveDepth($1, in: structure)
        }
        var existing = units.map(\.name)
        var rename: [String: String] = [:]
        for unit in ordered {
            let next = try UnitName.unique(base: unit.name, existing: existing)
            rename[unit.name] = next
            existing.append(next)
        }
        for var unit in ordered {
            let oldName = unit.name
            guard let newName = rename[oldName] else {
                throw SceneLoadError(message: "StickmanFrame \(id) paste missing rename for '\(oldName)'")
            }
            unit.name = newName
            unit.arrange += offset
            if let baseIndex = unit.points.firstIndex(where: \.isBase),
               let master = unit.points[baseIndex].attachedMasterName,
               let mapped = rename[master] {
                unit.points[baseIndex].attachedMasterName = mapped
            }
            units.append(unit)
        }
        try refreshAttachments()
    }

    /// Android `Unit.setNumber` plus `SlavesRegistry.onUnitNameUpdated` on this frame.
    mutating func renameUnit(from oldName: String, to newName: String) throws {
        guard let index = units.firstIndex(where: { $0.name == oldName }) else {
            throw SceneLoadError(message: "StickmanFrame \(id) rename missing '\(oldName)'")
        }
        if units.contains(where: { $0.name == newName }) {
            throw SceneLoadError(message: "StickmanFrame \(id) already has unit '\(newName)'")
        }
        units[index].name = newName
        for unitIndex in units.indices {
            for pointIndex in units[unitIndex].points.indices
            where units[unitIndex].points[pointIndex].attachedMasterName == oldName {
                units[unitIndex].points[pointIndex].attachedMasterName = newName
            }
        }
        try refreshAttachments()
    }

    mutating func addCopy(_ src: StickmanUnit, name: String, at point: CGPoint, scale: CGFloat) throws {
        if scale <= 0 {
            throw SceneLoadError(message: "StickmanFrame \(id) addCopy scale is \(scale)")
        }
        if units.contains(where: { $0.name == name }) {
            throw SceneLoadError(message: "StickmanFrame \(id) already has unit '\(name)'")
        }
        var copy = src
        copy.name = name
        copy.arrange = (units.map(\.arrange).max() ?? -1) + 1
        copy.translateAll(dx: point.x, dy: point.y)
        let base = try copy.basePoint()
        copy.scaleBy(pivotX: base.x, pivotY: base.y, factor: scale)
        units.append(copy)
    }
}

enum UnitName {
    static func number(_ name: String) throws -> Int {
        guard let hash = name.firstIndex(of: "#") else { return 0 }
        let rest = name[name.index(after: hash)...]
        guard let value = Int(rest) else {
            throw SceneLoadError(message: "UnitName '\(name)' has non-integer number")
        }
        return value
    }

    /// Non-fatal read for view bodies: a non-integer suffix just means no number badge.
    static func numberOrNil(_ name: String) -> Int? {
        guard let hash = name.firstIndex(of: "#") else { return 0 }
        return Int(name[name.index(after: hash)...])
    }

    /// Android `Unit.setNumber`: 0 keeps the bare name, 1...9 appends `#n`.
    static func withNumber(_ name: String, _ number: Int) throws -> String {
        if number < 0 || number > 9 {
            throw SceneLoadError(message: "UnitName '\(name)' number \(number) out of 0...9")
        }
        let pure = UnitAssets.removeNumber(name)
        return number == 0 ? pure : "\(pure)#\(number)"
    }

    static func unique(base: String, existing: [String]) throws -> String {
        if !existing.contains(base) {
            let n = try number(base)
            let pure = UnitAssets.removeNumber(base)
            return n == 0 ? pure : "\(pure)#\(n)"
        }
        let pure = UnitAssets.removeNumber(base)
        let maxN = try existing
            .filter { UnitAssets.removeNumber($0) == pure }
            .map(number)
            .max() ?? 0
        let next = maxN + 1
        return next == 0 ? pure : "\(pure)#\(next)"
    }
}

struct StickmanScene {
    var width: CGFloat
    var height: CGFloat
    var frames: [StickmanFrame]
    var currentIndex: Int
    var interframes: Int = 36
    var noInterpolation: Bool = false
    var noInterpolationFrames: Int = 0
    var unitAnimations: [String: FBFAnimation] = [:]
    var speedModifier = SpeedModifier()
    var unitTweens = UnitTweenStorage()
    var cameraTweens = CameraTweenStorage()
    var backgroundTweens = BackgroundTweenStorage()
    var backgroundColorTweens = CameraTweenStorage(owner: .backgroundColor)
    var audio = SceneAudio()

    /// Android `CartoonStage.makeOneFrameStage` — one empty frame at `LARGE_L` 640×480.
    static func empty() -> StickmanScene {
        StickmanScene(
            width: 640,
            height: 480,
            frames: [StickmanFrame(id: 0, units: [], bgName: "#ffffff")],
            currentIndex: 0
        )
    }

    func currentFrame() throws -> StickmanFrame {
        if frames.isEmpty {
            throw SceneLoadError(message: "StickmanScene has no frames")
        }
        if currentIndex < 0 || currentIndex >= frames.count {
            throw SceneLoadError(message: "StickmanScene currentIndex \(currentIndex) out of \(frames.count)")
        }
        return frames[currentIndex]
    }

    /// Non-fatal read for view bodies and render loops: an out-of-range cursor means not-ready.
    var currentFrameOrNil: StickmanFrame? {
        guard !frames.isEmpty, currentIndex >= 0, currentIndex < frames.count else { return nil }
        return frames[currentIndex]
    }

    func nextFrameId() -> Int {
        (frames.map(\.id).max() ?? -1) + 1
    }

    func canDeleteFrames(at indices: [Int]) -> Bool {
        guard !indices.isEmpty,
              indices.allSatisfy({ $0 >= 0 && $0 < frames.count }) else { return false }
        return frames.count - Set(indices).count > 0
    }

    /// Android `Scene.addFrame` — clone last, otherwise nlerp midpoint. Moves current to the new frame.
    mutating func addFrame() throws {
        if frames.isEmpty {
            throw SceneLoadError(message: "StickmanScene addFrame has no frames")
        }
        if currentIndex < 0 || currentIndex >= frames.count {
            throw SceneLoadError(message: "StickmanScene addFrame currentIndex \(currentIndex) out of \(frames.count)")
        }
        let appendAtEnd = currentIndex == frames.count - 1
        let oldCount = frames.count
        let insertIndex = currentIndex + 1
        var created: StickmanFrame
        if appendAtEnd {
            created = try frames[currentIndex].clone()
        } else {
            let generated = try NlerpInterpolator.interpolate(
                from: frames[currentIndex],
                to: frames[currentIndex + 1],
                duration: 2
            )
            if generated.count < 2 {
                throw SceneLoadError(message: "StickmanScene addFrame interpolator returned \(generated.count)")
            }
            created = generated[1]
        }
        created.id = nextFrameId()
        try created.refreshAttachments()
        frames.insert(created, at: insertIndex)
        currentIndex += 1
        audio.reconcileInsert(at: insertIndex, oldFrameCount: oldCount)
        speedModifier.adjustTo(frameCount: frames.count)
        if !appendAtEnd {
            try retweenReconciled(unitTweens.reconcileInsert(at: insertIndex, oldFrameCount: oldCount))
            retweenCameraReconciled(cameraTweens.reconcileInsert(at: insertIndex, oldFrameCount: oldCount))
            retweenBackgroundReconciled(backgroundTweens.reconcileInsert(at: insertIndex, oldFrameCount: oldCount))
            reconcileBackgroundColorInsert(at: insertIndex, count: 1)
        }
    }

    /// Android `Scene.removeFrames` — cannot delete every frame. Lands on the neighbor Android picks.
    mutating func removeFrames(at indices: [Int]) throws {
        let unique = Array(Set(indices)).sorted()
        if unique.isEmpty {
            throw SceneLoadError(message: "StickmanScene removeFrames empty")
        }
        if !canDeleteFrames(at: unique) {
            throw SceneLoadError(message: "StickmanScene cannot delete all \(frames.count) frames")
        }
        for index in unique where index < 0 || index >= frames.count {
            throw SceneLoadError(message: "StickmanScene removeFrames \(index) out of \(frames.count)")
        }
        let minDeleted = unique[0]
        let maxDeleted = unique[unique.count - 1]
        let landingOld = minDeleted == 0 ? maxDeleted + 1 : minDeleted - 1
        if landingOld < 0 || landingOld >= frames.count {
            throw SceneLoadError(message: "StickmanScene removeFrames landing \(landingOld) out of \(frames.count)")
        }
        if unique.contains(landingOld) {
            throw SceneLoadError(message: "StickmanScene removeFrames landing \(landingOld) is deleted")
        }
        let landingId = frames[landingOld].id
        let oldCount = frames.count
        audio.reconcileDelete(deleted: unique)
        let drop = Set(unique)
        frames = frames.enumerated().compactMap { drop.contains($0.offset) ? nil : $0.element }
        guard let next = frames.firstIndex(where: { $0.id == landingId }) else {
            throw SceneLoadError(message: "StickmanScene removeFrames lost landing id \(landingId)")
        }
        currentIndex = next
        speedModifier.adjustTo(frameCount: frames.count)
        try retweenReconciled(unitTweens.reconcileDelete(deleted: unique, oldFrameCount: oldCount))
        retweenCameraReconciled(cameraTweens.reconcileDelete(deleted: unique, oldFrameCount: oldCount))
        retweenBackgroundReconciled(backgroundTweens.reconcileDelete(deleted: unique, oldFrameCount: oldCount))
        let colors = backgroundColorTweens.reconcileDelete(deleted: unique, oldFrameCount: oldCount)
        for span in colors { retweenBackgroundColorSpan(span) }
    }

    /// Android `Scene.pasteFrames` — insert after current, or at start when current is 0.
    @discardableResult
    mutating func pasteFrames(
        _ source: [StickmanFrame],
        animations incoming: [String: FBFAnimation]
    ) throws -> [Int] {
        if source.isEmpty {
            throw SceneLoadError(message: "StickmanScene pasteFrames empty")
        }
        let insertAt = currentIndex == 0 ? 0 : currentIndex + 1
        var oldToNew: [Int: Int] = [:]
        var inserted: [Int] = []
        var cursor = insertAt
        for original in source {
            var frame = try original.clone()
            let newId = nextFrameId()
            oldToNew[original.id] = newId
            frame.id = newId
            try frame.refreshAttachments()
            frames.insert(frame, at: cursor)
            inserted.append(cursor)
            cursor += 1
        }
        for (name, animation) in incoming {
            if unitAnimations[name] != nil {
                continue
            }
            var copy = animation
            if !copy.hasNoRange {
                guard let start = oldToNew[animation.startFrameId], let end = oldToNew[animation.endFrameId] else {
                    continue
                }
                copy.startFrameId = start
                copy.endFrameId = end
            }
            unitAnimations[name] = copy
        }
        speedModifier.adjustTo(frameCount: frames.count)
        // Pasted frames push later keyframes down; keep clips attached to theirs.
        audio.shiftClips(insertedAtOrAfter: insertAt, by: source.count)
        if currentIndex == 0 {
            currentIndex = source.count
        }
        unitTweens.clear()
        cameraTweens.clear()
        backgroundTweens.clear()
        reconcileBackgroundColorInsert(at: insertAt, count: source.count)
        return inserted
    }

    private mutating func reconcileBackgroundColorInsert(at index: Int, count: Int) {
        let spans = backgroundColorTweens.reconcileInsert(at: index, oldFrameCount: frames.count - count, count: count)
        for span in spans { retweenBackgroundColorSpan(span) }
    }

    /// Android `Inbetweener.ensureStructureOnRange` — copy root+slaves onto frames if no name conflicts.
    @discardableResult
    mutating func ensureStructureOnRange(
        root: StickmanUnit,
        in sourceUnits: [StickmanUnit],
        range: ClosedRange<Int>
    ) throws -> [Int] {
        if SlavesRegistry.isEnslaved(root) {
            throw SceneLoadError(message: "StickmanScene ensureStructureOnRange enslaved '\(root.name)'")
        }
        if range.lowerBound < 0 || range.upperBound >= frames.count {
            throw SceneLoadError(message: "StickmanScene ensureStructureOnRange \(range) out of \(frames.count)")
        }
        let structure = try SlavesRegistry.allConnected(of: root, in: sourceUnits)
        var conflicts: [Int] = []
        for index in range {
            let frame = frames[index]
            if try !frame.structureIntact(structure) && frame.hasNameIntersection(structure) {
                conflicts.append(index)
            }
        }
        if !conflicts.isEmpty {
            return conflicts
        }
        for index in range where try !frames[index].structureIntact(structure) {
            try frames[index].pasteStructure(structure)
        }
        return []
    }

    func isPoseLocked(unitName: String, frameIndex: Int) -> Bool {
        if unitTweens.isPoseLocked(unitName: unitName, frameIndex: frameIndex) {
            return true
        }
        guard let unit = frames[safe: frameIndex]?.units.first(where: { $0.name == unitName }) else {
            return false
        }
        let root = SlavesRegistry.rootMaster(of: unit, in: frames[frameIndex].units)
        return root.name != unitName && unitTweens.isPoseLocked(unitName: root.name, frameIndex: frameIndex)
    }

    func isColorLocked(unitName: String, frameIndex: Int) -> Bool {
        if unitTweens.isColorLocked(unitName: unitName, frameIndex: frameIndex) {
            return true
        }
        guard let unit = frames[safe: frameIndex]?.units.first(where: { $0.name == unitName }) else {
            return false
        }
        let root = SlavesRegistry.rootMaster(of: unit, in: frames[frameIndex].units)
        return root.name != unitName && unitTweens.isColorLocked(unitName: root.name, frameIndex: frameIndex)
    }

    func isStructureLocked(unitName: String, frameIndex: Int) -> Bool {
        if unitTweens.isOwned(unitName: unitName, frameIndex: frameIndex) {
            return true
        }
        guard let unit = frames[safe: frameIndex]?.units.first(where: { $0.name == unitName }) else {
            return false
        }
        let root = SlavesRegistry.rootMaster(of: unit, in: frames[frameIndex].units)
        return root.name != unitName && unitTweens.isOwned(unitName: root.name, frameIndex: frameIndex)
    }

    func wouldPasteSplitTweens() -> Bool {
        let after = currentIndex == 0 ? -1 : currentIndex
        return unitTweens.wouldInsertSplit(after: after)
            || cameraTweens.wouldInsertSplit(after: after)
            || backgroundTweens.wouldInsertSplit(after: after)
            || backgroundColorTweens.wouldInsertSplit(after: after)
    }

    func isCameraPoseLocked(frameIndex: Int) -> Bool {
        cameraTweens.isPoseLocked(frameIndex: frameIndex)
    }

    func isCameraColorLocked(frameIndex: Int) -> Bool {
        cameraTweens.isColorLocked(frameIndex: frameIndex)
    }

    mutating func removeCameraTweenContaining(frameIndex: Int) -> CameraAutoTweenRange? {
        cameraTweens.removeContaining(frameIndex: frameIndex)
    }

    /// True when `span` was removed because its endpoint effects conflict.
    @discardableResult
    mutating func retweenCameraSpan(_ span: CameraAutoTweenRange) -> Bool {
        if span.fromFrame < 0 || span.toFrame >= frames.count || span.fromFrame >= span.toFrame {
            _ = cameraTweens.removeExact(from: span.fromFrame, to: span.toFrame, channel: span.channel)
            return false
        }
        if span.channel.includesColor && !CameraInbetweener.endpointEffectsCompatible(
            scene: self,
            from: span.fromFrame,
            to: span.toFrame
        ) {
            _ = cameraTweens.removeExact(from: span.fromFrame, to: span.toFrame, channel: span.channel)
            return true
        }
        CameraInbetweener.bakeInteriors(
            scene: &self,
            from: span.fromFrame,
            to: span.toFrame,
            easing: span.easingType,
            strength: span.easingStrength,
            shakeFrequency: span.shakeFrequency,
            channel: span.channel
        )
        return false
    }

    /// True when a camera span was removed because its endpoint effects conflict.
    @discardableResult
    mutating func retweenCameraEndpoints(frames edited: [Int]) -> Bool {
        if edited.isEmpty {
            return false
        }
        let editedSet = Set(edited)
        var droppedForEffect = false
        for span in cameraTweens.ranges
        where editedSet.contains(span.fromFrame) || editedSet.contains(span.toFrame) {
            if retweenCameraSpan(span) {
                droppedForEffect = true
            }
        }
        return droppedForEffect
    }

    func isBackgroundColorLocked(frameIndex: Int) -> Bool {
        backgroundColorTweens.isColorLocked(frameIndex: frameIndex)
    }

    /// Returns false if the span could not be retained. Never updates the asset or pose.
    @discardableResult
    mutating func retweenBackgroundColorSpan(_ span: CameraAutoTweenRange) -> Bool {
        let start = span.fromFrame, end = span.toFrame
        guard frames.indices.contains(start), frames.indices.contains(end), start < end,
              frames[start].backgroundEffect.canTween(with: frames[end].backgroundEffect) else {
            _ = backgroundColorTweens.removeExact(from: start, to: end, channel: .color)
            return false
        }
        let source = frames[start].backgroundEffect, target = frames[end].backgroundEffect
        for index in (start + 1)..<end {
            frames[index].backgroundEffect = CameraMoveInterpolator.tweenEffect(
                source, target, easing: span.easingType, strength: span.easingStrength,
                frequency: span.shakeFrequency, t: Float(index - start) / Float(end - start)
            )
        }
        return true
    }

    @discardableResult
    mutating func retweenBackgroundColorEndpoints(frames edited: [Int]) -> Bool {
        let indices = Set(edited)
        var retained = true
        for span in backgroundColorTweens.ranges
        where indices.contains(span.fromFrame) || indices.contains(span.toFrame) {
            if !retweenBackgroundColorSpan(span) { retained = false }
        }
        return retained
    }

    func isBackgroundPoseLocked(frameIndex: Int) -> Bool {
        backgroundTweens.isPoseLocked(frameIndex: frameIndex)
    }

    mutating func removeBackgroundTweenContaining(frameIndex: Int) -> BackgroundAutoTweenRange? {
        backgroundTweens.removeContaining(frameIndex: frameIndex)
    }

    mutating func retweenBackgroundSpan(_ span: BackgroundAutoTweenRange) {
        if span.fromFrame < 0 || span.toFrame >= frames.count || span.fromFrame >= span.toFrame {
            _ = backgroundTweens.removeExact(from: span.fromFrame, to: span.toFrame)
            return
        }
        BackgroundInbetweener.bakeInteriors(
            scene: &self,
            from: span.fromFrame,
            to: span.toFrame,
            bgName: span.bgName,
            easing: span.easingType,
            strength: span.easingStrength,
            shakeFrequency: span.shakeFrequency
        )
    }

    mutating func retweenBackgroundEndpoints(frames edited: [Int]) {
        if edited.isEmpty {
            return
        }
        let editedSet = Set(edited)
        for span in backgroundTweens.ranges
        where editedSet.contains(span.fromFrame) || editedSet.contains(span.toFrame) {
            retweenBackgroundSpan(span)
        }
    }

    mutating func removeUnitTweenContaining(unitName: String, frameIndex: Int) throws -> AutoTweenRange? {
        guard let range = unitTweens.removeContaining(unitName: unitName, frameIndex: frameIndex) else {
            return nil
        }
        if let unit = frames[safe: range.fromFrame]?.units.first(where: { $0.name == unitName }) {
            let root = SlavesRegistry.rootMaster(of: unit, in: frames[range.fromFrame].units)
            for connected in try SlavesRegistry.allConnected(of: root, in: frames[range.fromFrame].units)
            where connected.name != unitName {
                unitTweens.removeExact(unitName: connected.name, from: range.fromFrame, to: range.toFrame, channel: range.channel)
            }
        }
        return range
    }

    mutating func breakTweensTouching(unitName: String, frameIndex: Int) throws {
        while unitTweens.isOwned(unitName: unitName, frameIndex: frameIndex) {
            _ = try removeUnitTweenContaining(unitName: unitName, frameIndex: frameIndex)
        }
        guard let unit = frames[safe: frameIndex]?.units.first(where: { $0.name == unitName }) else {
            return
        }
        let root = SlavesRegistry.rootMaster(of: unit, in: frames[frameIndex].units)
        if root.name != unitName {
            while unitTweens.isOwned(unitName: root.name, frameIndex: frameIndex) {
                _ = try removeUnitTweenContaining(unitName: root.name, frameIndex: frameIndex)
            }
        }
    }

    /// True when a span was removed because its endpoint flip flags or color effects conflict.
    @discardableResult
    mutating func retweenEndpoints(unitName: String, frames edited: [Int]) throws -> Bool {
        if edited.isEmpty {
            return false
        }
        let editedSet = Set(edited)
        let spans = unitTweens.ranges.filter { span in
            span.unitName == unitName && (editedSet.contains(span.fromFrame) || editedSet.contains(span.toFrame))
        }
        var seen = Set<String>()
        var dropped = false
        for span in spans {
            guard let unit = self.frames[safe: span.fromFrame]?.units.first(where: { $0.name == span.unitName }) else {
                continue
            }
            let root = SlavesRegistry.rootMaster(of: unit, in: self.frames[span.fromFrame].units)
            let key = "\(root.name):\(span.fromFrame):\(span.toFrame):\(span.channel.rawValue)"
            if !seen.insert(key).inserted {
                continue
            }
            if try retweenSpan(
                AutoTweenRange(
                    unitName: root.name,
                    fromFrame: span.fromFrame,
                    toFrame: span.toFrame,
                    easingType: span.easingType,
                    easingStrength: span.easingStrength,
                    shakeFrequency: span.shakeFrequency,
                    channel: span.channel
                )
            ) {
                dropped = true
            }
        }
        return dropped
    }

    /// True when `span` was removed because its endpoint flip flags or color effects conflict.
    @discardableResult
    mutating func retweenSpan(_ span: AutoTweenRange) throws -> Bool {
        if span.fromFrame < 0 || span.toFrame >= frames.count {
            unitTweens.removeExact(unitName: span.unitName, from: span.fromFrame, to: span.toFrame, channel: span.channel)
            return false
        }
        guard let startUnit = frames[span.fromFrame].units.first(where: { $0.name == span.unitName }),
              frames[span.toFrame].units.contains(where: { $0.name == span.unitName })
        else {
            unitTweens.removeExact(unitName: span.unitName, from: span.fromFrame, to: span.toFrame, channel: span.channel)
            return false
        }
        let root = SlavesRegistry.rootMaster(of: startUnit, in: frames[span.fromFrame].units)
        if SlavesRegistry.isEnslaved(root) {
            unitTweens.removeExact(unitName: span.unitName, from: span.fromFrame, to: span.toFrame, channel: span.channel)
            return false
        }
        if root.name != span.unitName {
            return false
        }
        if span.channel.includesMotion && !UnitInbetweener.endpointFlipsMatch(
            scene: self,
            rootName: root.name,
            from: span.fromFrame,
            to: span.toFrame
        ) {
            try dropSpanAndSlaves(span)
            return true
        }
        if span.channel.includesColor && !UnitInbetweener.endpointEffectsCompatible(
            scene: self,
            rootName: root.name,
            from: span.fromFrame,
            to: span.toFrame
        ) {
            try dropSpanAndSlaves(span)
            return true
        }
        if try !UnitInbetweener.propagate(
            scene: &self,
            rootName: root.name,
            from: span.fromFrame,
            to: span.toFrame,
            easing: span.easingType,
            strength: span.easingStrength,
            shakeFrequency: span.shakeFrequency,
            channel: span.channel
        ) {
            try dropSpanAndSlaves(span)
        }
        return false
    }

    private mutating func dropSpanAndSlaves(_ span: AutoTweenRange) throws {
        unitTweens.removeExact(unitName: span.unitName, from: span.fromFrame, to: span.toFrame, channel: span.channel)
        guard let endpoint = frames[safe: span.fromFrame],
              let unit = endpoint.units.first(where: { $0.name == span.unitName })
        else {
            return
        }
        let root = SlavesRegistry.rootMaster(of: unit, in: endpoint.units)
        for connected in try SlavesRegistry.allConnected(of: root, in: endpoint.units) where connected.name != span.unitName {
            unitTweens.removeExact(unitName: connected.name, from: span.fromFrame, to: span.toFrame, channel: span.channel)
        }
    }

    private mutating func retweenCameraReconciled(_ spans: [CameraAutoTweenRange]) {
        var seen = Set<String>()
        for span in spans {
            let key = "\(span.fromFrame):\(span.toFrame):\(span.channel.rawValue)"
            if !seen.insert(key).inserted {
                continue
            }
            retweenCameraSpan(span)
        }
    }

    private mutating func retweenBackgroundReconciled(_ spans: [BackgroundAutoTweenRange]) {
        var seen = Set<String>()
        for span in spans {
            let key = "\(span.fromFrame):\(span.toFrame)"
            if !seen.insert(key).inserted {
                continue
            }
            retweenBackgroundSpan(span)
        }
    }

    private mutating func retweenReconciled(_ spans: [AutoTweenRange]) throws {
        var seen = Set<String>()
        for span in spans {
            guard let unit = frames[safe: span.fromFrame]?.units.first(where: { $0.name == span.unitName }) else {
                continue
            }
            let root = SlavesRegistry.rootMaster(of: unit, in: frames[span.fromFrame].units)
            let key = "\(root.name):\(span.fromFrame):\(span.toFrame):\(span.channel.rawValue)"
            if !seen.insert(key).inserted {
                continue
            }
            try retweenSpan(
                AutoTweenRange(
                    unitName: root.name,
                    fromFrame: span.fromFrame,
                    toFrame: span.toFrame,
                    easingType: span.easingType,
                    easingStrength: span.easingStrength,
                    shakeFrequency: span.shakeFrequency,
                    channel: span.channel
                )
            )
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        guard index >= 0 && index < count else { return nil }
        return self[index]
    }
}
