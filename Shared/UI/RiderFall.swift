import UIKit

/// Sample the same short stunt in both directions. No simulator state to reset on rewind.
struct RiderFall {
    static let impactTime = 0.60
    static let duration = 2.60
    let direction: CGFloat
    var time = 0.0

    private var playhead: CGFloat {
        CGFloat(min(time, 0.95, (Self.duration - time) * 0.95))
    }
    var progress: CGFloat { playhead / 0.95 }

    func pose(wheel: inout StickmanUnit, rider: inout StickmanUnit) {
        let t = playhead
        let drop = min(1, t / CGFloat(Self.impactTime))
        let tilt = drop * drop * (3 - 2 * drop)
        let panic = min(1, t / 0.13) * (1 - tilt)
        let rebound = max(0, sin(.pi * (t - 0.6) / 0.24)) * (t >= 0.6 ? 1 : 0)
        let seat = rider.joint("seat"), chest = rider.joint("chest")
        let start = atan2(chest.y - seat.y, chest.x - seat.x)
        let end: CGFloat = direction > 0 ? -0.09 : -.pi - 0.08
        let turn = (end - start) * tilt - direction * (0.12 * panic + 0.15 * rebound)
        let landingY: CGFloat = direction > 0 ? 554 : 556
        let startPoints = rider.points
        rider.rotate(radians: turn, pivotX: seat.x, pivotY: seat.y)
        rider.translateAll(dx: (640 - direction * 22 - seat.x) * tilt,
                           dy: (landingY - seat.y) * drop * drop - 44 * sin(.pi * drop) - 29 * rebound)

        // The upper limbs windmill independently of the torso. Preserve each bone's length.
        let kick = sin(tilt * .pi) + 0.4 * rebound
        let raised: CGFloat = -90
        let original = rider.points
        for (i, point) in original.enumerated() {
            guard let parentID = point.parentId,
                  let j = original.firstIndex(where: { $0.id == parentID }) else { continue }
            precondition(j < i, "Cucumber rig must be in parent order")
            let dx = point.x - original[j].x, dy = point.y - original[j].y
            let initial = atan2(startPoints[i].y - startPoints[j].y, startPoints[i].x - startPoints[j].x)
            let target: CGFloat
            switch point.semanticName {
            case "left_elbow": target = direction > 0 ? -52 : -155
            case "left_hand": target = direction > 0 ? -8 : -105
            case "right_elbow": target = direction > 0 ? -25 : -125
            case "right_hand": target = direction > 0 ? -75 : -175
            case "near_knee", "far_knee":
                // Ground at y=619. The shin is 15 units thick below its axis.
                let hip = startPoints[j]
                let hipY = landingY + (hip.x - seat.x) * sin(end - start) + (hip.y - seat.y) * cos(end - start)
                let slope = asin((604 - hipY) / hypot(dx, dy)) * 180 / .pi
                target = direction > 0 ? 180 - slope : slope
            case "near_ankle", "far_ankle": target = direction > 0 ? 180 : 0
            case "near_toe", "far_toe": target = -90
            default: continue
            }
            let arm = point.semanticName?.hasSuffix("hand") == true || point.semanticName?.hasSuffix("elbow") == true
            // Keep the winding fixed throughout the stunt, even when the torso crosses ±π.
            let aim = (raised + (startPoints[i].x < startPoints[j].x ? -24 : 24)) * .pi / 180
            let pivot = arm ? initial + atan2(sin(aim - initial), cos(aim - initial)) : initial
            let goal = target * .pi / 180
            let bend = atan2(sin(goal - pivot), cos(goal - pivot))
            let angle = initial + (pivot - initial) * (panic + tilt) + bend * tilt
                + (arm ? 12 : 24) * direction * kick * .pi / 180
            rider.points[i].x = rider.points[j].x + hypot(dx, dy) * cos(angle)
            rider.points[i].y = rider.points[j].y + hypot(dx, dy) * sin(angle)
        }

        let hub = wheel.joint("hub")
        let travel = -direction * 520 * progress
        for i in wheel.points.indices where !wheel.points[i].isBase {
            let p = wheel.points[i]
            let spin = p.semanticName == "pedal" ? travel / 93 : -direction * tilt * 1.32
            let v = CGPoint(x: p.x - hub.x, y: p.y - hub.y).applying(CGAffineTransform(rotationAngle: spin))
            wheel.points[i].x = hub.x + v.x
            wheel.points[i].y = hub.y + v.y
        }
        wheel.translateAll(dx: travel, dy: 0)
    }

    var hasLanded: Bool { playhead >= CGFloat(Self.impactTime) }

    func drawMouth(on rider: StickmanUnit, in cg: CGContext) {
        guard hasLanded else { return }
        let seat = rider.joint("seat"), chest = rider.joint("chest")
        cg.saveGState()
        cg.translateBy(x: seat.x, y: seat.y)
        cg.rotate(by: atan2(chest.y - seat.y, chest.x - seat.x))
        // Trace only the smile in chest-bone coordinates, below the original eyes.
        cg.setLineCap(.round)
        cg.setStrokeColor(UIColor(red: 145/255, green: 223/255, blue: 85/255, alpha: 1).cgColor)
        cg.setLineWidth(13)
        cg.move(to: CGPoint(x: 171, y: 5))
        cg.addCurve(to: CGPoint(x: 165, y: 41), control1: CGPoint(x: 153, y: 9), control2: CGPoint(x: 152, y: 34))
        cg.strokePath()
        cg.setStrokeColor(UIColor(red: 19/255, green: 20/255, blue: 25/255, alpha: 1).cgColor)
        cg.setLineWidth(6.6)
        cg.move(to: CGPoint(x: 164, y: 12))
        cg.addLine(to: CGPoint(x: 160, y: 34))
        cg.strokePath()
        cg.restoreGState()
    }
}
