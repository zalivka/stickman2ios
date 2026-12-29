import SwiftUI
import UIKit

private struct TutorialCat {
    let unit: StickmanUnit
    let assets: UnitAssets
    let middle: Int
    let tip: Int

    init() throws {
        let (cat, pictures, _) = try ItemLoader.load(resource: "tutorial_cat", subdirectory: "tutorials/kinematics")
        guard let middle = cat.points.firstIndex(where: { $0.semanticName == "middle" }),
              let tip = cat.points.firstIndex(where: { $0.semanticName == "tip" && $0.kinematicStartUp }),
              cat.edges.allSatisfy({ edge in
                  let key = UnitAssets.EdgeKey(unitName: cat.name, start: edge.from, end: edge.to, flipped: false)
                  return pictures.getDrawable(key, state: cat.assetsState) != nil
              }) else {
            throw ItemLoadError("Incomplete tutorial_cat.ati: expected tail joints and artwork for every bone")
        }
        self.middle = middle
        self.tip = tip
        unit = cat
        assets = pictures
    }
}

@MainActor private let phoneLayout = UIDevice.current.userInterfaceIdiom == .phone

struct KinematicsTutorial: View {
    let russian: Bool
    @Binding var errorMessage: String?
    @State private var cat: TutorialCat?

    var body: some View {
        ScrollView {
            if let cat {
                VStack(alignment: .leading, spacing: phoneLayout ? 8 : 14) {
                    Text(russian ? "Кинематика" : "Kinematics").font(.largeTitle.bold())
                    Text(russian ? "Потяните за кончик хвоста в жёлтом кольце прямо здесь. Кот останется на месте." : "Drag the tip inside the yellow ring right here. The cat stays still.")
                    TailExample(cat: cat, example: .whole, russian: russian, errorMessage: $errorMessage)
                    Divider()
                    Text(russian ? "1. Включите кинематику" : "1. Set the tip to Kinematic").font(.title2.bold())
                    Text(russian ? "В редакторе скелета нажмите на кончик хвоста, выберите Kinematic и нажмите Apply. Здесь попробуйте потянуть за кончик в обоих режимах." : "In the Skeleton Editor, tap the tip, choose Kinematic and tap Apply. Here, try dragging the tip in both modes.")
                    TailExample(cat: cat, example: .compare, russian: russian, errorMessage: $errorMessage)
                    Divider()
                    Text(russian ? "2. Потяните за середину" : "2. Drag a middle joint").font(.title2.bold())
                    Text(russian ? "Потяните за точку в кольце. Хвост согнётся от основания до пальца. Кончик двинется следом, сохраняя форму." : "Drag the joint in the ring. The bones between your finger and the base bend. The tip follows without changing shape.")
                    TailExample(cat: cat, example: .middle, russian: russian, errorMessage: $errorMessage)
                    Divider()
                    Text(russian ? "3. Согните только кончик" : "3. Bend only the end").font(.title2.bold())
                    Text(russian ? "Оставьте Kinematic на кончике. Выберите Stop для средней точки и нажмите Apply. Потяните за кончик, затем отключите Stop и сравните." : "Keep the tip Kinematic. Choose Stop on the middle joint and tap Apply. Drag the tip here, then turn Stop off and compare.")
                    TailExample(cat: cat, example: .stop, russian: russian, errorMessage: $errorMessage)
                    Divider()
                    Text(russian ? "Start (legacy) — прежний способ. Он включает кинематику на всех ветвях от выбранной точки в сторону от базы. Для хвоста он не нужен." : "Start (legacy) enables all branches from a point away from the base. You don’t need it for this tail.")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: 520, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
                .frame(maxWidth: .infinity)
            }
        }
        .task {
            do { cat = try TutorialCat() }
            catch { errorMessage = error.localizedDescription }
        }
    }
}

private struct TailExample: View {
    enum Example { case whole, compare, middle, stop }
    let cat: TutorialCat
    let example: Example
    let russian: Bool
    @Binding var errorMessage: String?
    @State private var kinematic = false
    @State private var stop = true
    @State private var reset = 0

    // Keep the scale of the tail and trim vertical margins, not the hit targets.
    private var viewport: CGRect {
        if example == .whole {
            return CGRect(x: -430, y: -220, width: 820, height: 554)
        }
        return phoneLayout ? CGRect(x: -65, y: -200, width: 480, height: 270)
                           : CGRect(x: -65, y: -230, width: 480, height: 356)
    }

    private var resetButton: some View {
        Button { reset += 1 } label: {
            Label(russian ? "Сбросить позу" : "Reset pose", systemImage: "arrow.counterclockwise")
                .font(.subheadline).frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
    }

    var body: some View {
        VStack(spacing: phoneLayout ? 0 : 6) {
            if example == .compare {
                Picker(russian ? "Режим" : "Mode", selection: $kinematic) {
                    Text(russian ? "Обычный" : "Normal").tag(false)
                    Text("Kinematic").tag(true)
                }
                .pickerStyle(.segmented)
            } else if example == .stop {
                Toggle("Stop", isOn: $stop).tint(.pink)
            }
            Color.clear
                .aspectRatio(viewport.width / viewport.height, contentMode: .fit)
                .overlay {
                    TailCanvas(cat: cat, viewport: viewport, whole: example == .whole, middle: example == .middle,
                               kinematic: example != .compare || kinematic, stop: example == .stop && stop,
                               reset: reset, errorMessage: $errorMessage)
                }
                .overlay(alignment: .topLeading) {
                    if phoneLayout { resetButton.labelStyle(.iconOnly) }
                }
            if !phoneLayout { resetButton }
        }
    }
}

private struct TailCanvas: UIViewRepresentable {
    let cat: TutorialCat
    let viewport: CGRect
    let whole: Bool
    let middle: Bool
    let kinematic: Bool
    let stop: Bool
    let reset: Int
    @Binding var errorMessage: String?

    func makeUIView(context: Context) -> TailView { TailView(scene: self) }

    func updateUIView(_ view: TailView, context: Context) {
        if view.scene.reset != reset || view.scene.kinematic != kinematic || view.scene.stop != stop {
            view.scene = self
            view.resetPose()
        }
    }
}

/// A small pose-only canvas: no editor camera gestures, selection or base movement.
private final class TailView: UIView, UIGestureRecognizerDelegate {
    var scene: TailCanvas
    private var unit: StickmanUnit
    private let ring = CAShapeLayer()
    private var grabbed: StickmanPoint?
    private var origin = CGPoint.zero

    init(scene: TailCanvas) {
        self.scene = scene
        unit = scene.cat.unit
        super.init(frame: .zero)
        isOpaque = false
        clipsToBounds = true
        contentMode = .redraw
        ring.path = UIBezierPath(ovalIn: CGRect(x: -18, y: -18, width: 36, height: 36)).cgPath
        ring.lineWidth = 2.5
        ring.strokeColor = UIColor.systemYellow.cgColor
        ring.fillColor = UIColor.systemYellow.withAlphaComponent(0.2).cgColor
        layer.addSublayer(ring)
        if !UIAccessibility.isReduceMotionEnabled {
            let pulse = CABasicAnimation(keyPath: "opacity")
            pulse.fromValue = 1
            pulse.toValue = 0.45
            pulse.duration = 0.8
            pulse.autoreverses = true
            pulse.repeatCount = .infinity
            ring.add(pulse, forKey: "pulse")
        }
        let drag = UILongPressGestureRecognizer(target: self, action: #selector(moveJoint(_:)))
        drag.minimumPressDuration = 0
        drag.delegate = self
        addGestureRecognizer(drag)
        resetPose()
    }

    required init?(coder: NSCoder) { fatalError("TailView requires a tutorial cat") }

    func resetPose() {
        grabbed = nil
        unit = scene.cat.unit
        unit.points[scene.cat.tip].kinematicStartUp = scene.kinematic
        unit.points[scene.cat.middle].kinematicStop = scene.stop
        setNeedsLayout()
        setNeedsDisplay()
    }

    private var layout: SkeletonLayout {
        // Stable framing in the item's base-relative coordinates, independent of pose.
        let box = scene.viewport
        let scale = min(bounds.width / box.width, bounds.height / box.height)
        return SkeletonLayout(minX: box.midX, minY: box.midY, scale: scale, originX: bounds.midX, originY: bounds.midY)
    }

    private func center(_ point: StickmanPoint) -> CGPoint {
        layout.screenPoint(x: point.x, y: point.y)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.position = center(grabbed.flatMap { unit.point(optionalId: $0.id) } ?? unit.points[scene.middle ? scene.cat.middle : scene.cat.tip])
        CATransaction.commit()
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let transform = layout
        let base = transform.screenPoint(x: 0, y: 0)
        context.saveGState()
        context.translateBy(x: base.x, y: base.y)
        context.scaleBy(x: transform.scale, y: transform.scale)
        var drawing = unit
        if !scene.whole {
            drawing.edges.removeAll { unit.point(optionalId: $0.to)?.fixed == true }
        }
        FrameRasterizer.drawUnit(drawing, assets: scene.cat.assets, context: context)
        context.restoreGState()

        let ik = PoseKinematics(unit)
        let pink = UIColor(red: 1, green: 105/255, blue: 180/255, alpha: 1)
        for edge in unit.edges {
            guard let a = unit.point(optionalId: edge.from), let b = unit.point(optionalId: edge.to), !b.fixed else { continue }
            let line = UIBezierPath()
            line.move(to: center(a))
            line.addLine(to: center(b))
            UIColor.black.setStroke()
            line.lineWidth = 4
            line.stroke()
            (ik.activatesBone(endingAt: b.id) ? pink : UIColor.cyan).setStroke()
            line.lineWidth = 2
            line.stroke()
        }
        for point in unit.points where !point.fixed {
            let p = center(point)
            let r: CGFloat = point.kinematicStartUp || point.kinematicStop ? 7.5 : 5
            let dot = UIBezierPath(ovalIn: CGRect(x: p.x-r, y: p.y-r, width: 2*r, height: 2*r))
            (ik.covered.contains(point.id) ? pink : UIColor.cyan).setFill()
            dot.fill()
            (point.isBase ? UIColor.white : UIColor.black).setStroke()
            dot.lineWidth = 1.5
            dot.stroke()
        }
    }

    // Reject off-joint touches before recognition so the surrounding page can scroll.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        origin = touch.location(in: self)
        func distance(_ point: StickmanPoint) -> CGFloat {
            let p = center(point)
            return hypot(p.x - origin.x, p.y - origin.y)
        }
        grabbed = unit.points.filter { !$0.isBase && !$0.fixed && distance($0) <= SkeletonCanvas.hitRadius }
            .min { distance($0) < distance($1) }
        return grabbed != nil
    }

    @objc private func moveJoint(_ gesture: UILongPressGestureRecognizer) {
        defer { setNeedsLayout() }
        guard gesture.state == .began || gesture.state == .changed else {
            grabbed = nil
            return
        }
        guard let grabbed, layout.scale > 0 else { return }
        let p = gesture.location(in: self)
        do {
            try unit.drag(id: grabbed.id, destX: grabbed.x + (p.x - origin.x) / layout.scale,
                          destY: grabbed.y + (p.y - origin.y) / layout.scale, stretch: false)
            setNeedsDisplay()
        } catch {
            scene.errorMessage = error.localizedDescription
        }
    }
}
