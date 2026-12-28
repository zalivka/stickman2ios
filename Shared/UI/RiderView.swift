import UIKit
import SwiftUI

/// The paywall cel uses the same embedded items and bone drawing as a movie export.
final class RiderView: UIView {
    private let frames: [StickmanFrame]
    private let assets: UnitAssets
    private let paper: UIImage
    private var link: CADisplayLink?
    private var lastTick: CFTimeInterval?
    private var elapsed: TimeInterval = 0
    private var displayedTick = 0
    private var fall: RiderFall?
    private var playing = false
    var onRiderTapped: (() -> Void)?
    private let impact = UIImpactFeedbackGenerator(style: .light)

    override init(frame: CGRect) {
        let url = Bundle.main.url(forResource: "cucumber_ride", withExtension: "ats", subdirectory: "chrome")
            ?? Bundle.main.url(forResource: "cucumber_ride", withExtension: "ats")
        let sheetURL = Bundle.main.url(forResource: "cucumber_sheet", withExtension: "png", subdirectory: "chrome")
            ?? Bundle.main.url(forResource: "cucumber_sheet", withExtension: "png")
        guard let url, let sheetURL, let sheet = UIImage(contentsOfFile: sheetURL.path)
        else { fatalError("Missing paywall artwork") }
        paper = sheet
        do {
            let (scene, items, _) = try SceneLoader.load(url: url)
            frames = scene.frames.dropLast().map { frame in
                var pose = frame
                pose.units.sort { $0.arrange < $1.arrange }
                precondition(pose.units.count == 2 && pose.units[0].points.contains { $0.semanticName == "hub" }
                    && pose.units[1].points.contains { $0.semanticName == "seat" }, "Invalid paywall rig")
                return pose
            }
            assets = items
        } catch { fatalError("Cannot load cucumber ride: \(error)") }
        super.init(frame: frame)
        isOpaque = false
        contentMode = .redraw
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
    }

    required init?(coder: NSCoder) { fatalError("Use init(frame:)") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateClock()
    }

    func setPlaying(_ active: Bool) {
        guard active != playing else { return }
        playing = active
        if !active {
            fall = nil
            elapsed = 0
            setNeedsDisplay()
        }
        updateClock()
    }

    private func updateClock() {
        guard playing, window != nil else {
            link?.invalidate()
            link = nil
            lastTick = nil
            return
        }
        guard link == nil else { return }
        let clock = CADisplayLink(target: self, selector: #selector(step(_:)))
        clock.preferredFramesPerSecond = 30
        clock.add(to: .main, forMode: .common)
        link = clock
    }

    @objc private func step(_ clock: CADisplayLink) {
        defer { lastTick = clock.timestamp }
        guard let lastTick else { return }
        let dt = clock.timestamp - lastTick
        if var action = fall {
            if action.time < RiderFall.impactTime && action.time + dt >= RiderFall.impactTime {
                impact.impactOccurred(intensity: 0.55)
            }
            action.time += dt
            fall = action.time < RiderFall.duration ? action : nil
        } else {
            elapsed += dt
        }
        setNeedsDisplay()
    }

    private var page: CGRect {
        let scale = min(bounds.width / 600, bounds.height / 680)
        return CGRect(x: bounds.midX - 300 * scale, y: bounds.midY - 340 * scale,
                      width: 600 * scale, height: 680 * scale)
    }

    @objc private func tapped(_ tap: UITapGestureRecognizer) {
        guard playing, fall == nil, page.width > 0 else { return }
        let touch = tap.location(in: self)
        let scale = page.width / 600
        let x = (touch.x - page.minX) / scale + 340
        let y = (touch.y - page.minY) / scale + 60
        let rider = frames[displayedTick % frames.count].units[1]
        let seat = rider.joint("seat"), chest = rider.joint("chest")
        let axis = atan2(chest.y - seat.y, chest.x - seat.x)
        let along = (x - seat.x) * cos(axis) + (y - seat.y) * sin(axis)
        let across = (y - seat.y) * cos(axis) - (x - seat.x) * sin(axis)
        // Tapered body, including the head beyond the chest joint. Ignore the paper and timeline.
        guard (-12...268).contains(along), abs(across - along * 0.08) < 70 else { return }
        onRiderTapped?()
        elapsed = Double(displayedTick) / 30
        fall = RiderFall(direction: across < along * 0.08 ? 1 : -1)
        impact.prepare()
    }

    override func draw(_ rect: CGRect) {
        guard let cg = UIGraphicsGetCurrentContext(), page.width > 0 else { return }
        if fall == nil { displayedTick = Int(elapsed * 30) % (3 * frames.count) }
        let index = displayedTick % frames.count
        let frame = frames[index]
        var wheel = frame.units[0], rider = frame.units[1]
        if let fall { fall.pose(wheel: &wheel, rider: &rider) }
        paper.draw(in: page)
        cg.saveGState()
        cg.translateBy(x: page.minX, y: page.minY)
        cg.scaleBy(x: page.width / 600, y: page.width / 600)
        if playing, fall == nil || fall?.hasLanded == true {
            let caption: NSString = fall == nil ? "Touch me" : "OK."
            let style: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 30, weight: .medium),
                .foregroundColor: UIColor(white: 0.66, alpha: 1)
            ]
            caption.draw(at: CGPoint(x: 300 - caption.size(withAttributes: style).width / 2, y: 13), withAttributes: style)
        }
        let cursor = (index * 7 / frames.count + Int((fall?.progress ?? 0) * 6)) % 7
        cg.setStrokeColor(UIColor(red: 0.99, green: 0.59, blue: 0.12, alpha: 1).cgColor)
        cg.stroke(CGRect(x: CGFloat(24 + 80 * cursor), y: 590, width: 71, height: 71), width: 5)
        cg.clip(to: CGRect(x: 0, y: 0, width: 600, height: 582))
        cg.translateBy(x: -340, y: -60)
        FrameRasterizer.drawUnit(wheel, assets: assets, context: cg)
        FrameRasterizer.drawUnit(rider, assets: assets, context: cg)
        if let fall { fall.drawMouth(on: rider, in: cg) }
        if displayedTick / frames.count == 1 {
            let phase = CGFloat(min(index, frames.count - index)) / CGFloat(frames.count)
            cg.setAlpha(min(1, max(0, (phase - 0.14) / 0.11)))
            drawBones(wheel, in: cg)
            drawBones(rider, in: cg)
        }
        cg.restoreGState()
    }

    private func drawBones(_ unit: StickmanUnit, in cg: CGContext) {
        let blue = UIColor(SkeletonCanvas.boneCommon).cgColor
        cg.setStrokeColor(blue)
        cg.setLineWidth(5)
        for p in unit.points {
            guard let id = p.parentId, let parent = unit.point(optionalId: id) else { continue }
            cg.move(to: CGPoint(x: parent.x, y: parent.y))
            cg.addLine(to: CGPoint(x: p.x, y: p.y))
        }
        cg.strokePath()
        for p in unit.points {
            let color = SkeletonCanvas.boneColor(p)
            cg.setFillColor(UIColor(color).cgColor)
            cg.fillEllipse(in: CGRect(x: p.x - 9, y: p.y - 9, width: 18, height: 18))
            if p.isBase {
                cg.setStrokeColor(UIColor(color).cgColor)
                cg.strokeEllipse(in: CGRect(x: p.x - 15, y: p.y - 15, width: 30, height: 30))
            }
        }
    }
}

extension StickmanUnit {
    func joint(_ name: String) -> StickmanPoint {
        guard let point = points.first(where: { $0.semanticName == name }) else {
            fatalError("Missing cucumber rig joint: \(name)")
        }
        return point
    }
}
