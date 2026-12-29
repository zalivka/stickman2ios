import SwiftUI
import UIKit

struct SkeletonLayout {
    var minX: CGFloat
    var minY: CGFloat
    var scale: CGFloat
    var originX: CGFloat
    var originY: CGFloat

    static func fit(sceneWidth: CGFloat, sceneHeight: CGFloat, in size: CGSize) -> SkeletonLayout {
        if sceneWidth <= 0 || sceneHeight <= 0 {
            assertionFailure("SkeletonLayout scene size \(sceneWidth)x\(sceneHeight)")
        }
        // SceneXML.parse rejects non-positive sizes at load; this clamp only keeps release draws
        // alive if that ever stops being true.
        let sceneWidth = max(sceneWidth, 1)
        let sceneHeight = max(sceneHeight, 1)
        let pad: CGFloat = 24
        let availW = max(size.width - pad * 2, 1)
        let availH = max(size.height - pad * 2, 1)
        let containScale = min(availW / sceneWidth, availH / sceneHeight)
        let scale: CGFloat
        if UIDevice.current.userInterfaceIdiom == .pad {
            let baselineScale = availH / 640
            let floorScale = 460 / min(sceneWidth, sceneHeight)
            scale = min(containScale, max(baselineScale, floorScale))
        } else {
            scale = containScale
        }
        if scale <= 0 {
            assertionFailure("SkeletonLayout scale is \(scale)")
            return SkeletonLayout(minX: 0, minY: 0, scale: 1, originX: 0, originY: 0)
        }
        return SkeletonLayout(
            minX: 0,
            minY: 0,
            scale: scale,
            originX: (size.width - sceneWidth * scale) / 2,
            originY: (size.height - sceneHeight * scale) / 2
        )
    }

    func screenPoint(x: CGFloat, y: CGFloat) -> CGPoint {
        CGPoint(
            x: originX + (x - minX) * scale,
            y: originY + (y - minY) * scale
        )
    }

    func graphPoint(screen: CGPoint) -> CGPoint {
        CGPoint(
            x: minX + (screen.x - originX) / scale,
            y: minY + (screen.y - originY) / scale
        )
    }

    func pinched(around focus: CGPoint, factor: CGFloat, minScale: CGFloat, maxScale: CGFloat) -> SkeletonLayout {
        if factor <= 0 {
            assertionFailure("SkeletonLayout pinch factor is \(factor)")
            return self
        }
        let graph = graphPoint(screen: focus)
        let next = min(max(scale * factor, minScale), maxScale)
        var copy = self
        copy.scale = next
        copy.originX = focus.x - (graph.x - minX) * next
        copy.originY = focus.y - (graph.y - minY) * next
        return copy
    }

    func panned(dx: CGFloat, dy: CGFloat) -> SkeletonLayout {
        var copy = self
        copy.originX += dx
        copy.originY += dy
        return copy
    }

    static let sceneSpace = SkeletonLayout(minX: 0, minY: 0, scale: 1, originX: 0, originY: 0)
}

private enum ItemHandlerKind {
    case move, rotate, scale
}

private enum HandlerArtwork {
    static let move = image("mover")
    static let rotate = image("rotator")
    static let scale = image("scaler")

    static func image(_ name: String) -> CGImage {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "handlers")
            ?? Bundle.main.url(forResource: name, withExtension: "png")
        else {
            // bundled resource: a failure here ships broken, fires on first debug run
            fatalError("SkeletonCanvas missing handlers/\(name).png")
        }
        do {
            let data = try Data(contentsOf: url)
            guard let provider = CGDataProvider(data: data as CFData),
                  let image = CGImage(
                    pngDataProviderSource: provider,
                    decode: nil,
                    shouldInterpolate: true,
                    intent: .defaultIntent
                  )
            else {
                // bundled resource: a failure here ships broken, fires on first debug run
                fatalError("SkeletonCanvas '\(name).png' is not a PNG")
            }
            return image
        } catch {
            // bundled resource: a failure here ships broken, fires on first debug run
            fatalError("SkeletonCanvas could not read \(url.path): \(error)")
        }
    }
}

enum CanvasPoseEdit {
    case translate(dx: CGFloat, dy: CGFloat)
    case rotateHandler(handler: CGPoint, constDiff: CGFloat)
    case scaleHandler(ratio: CGFloat)
    case dragNode(id: Int, destX: CGFloat, destY: CGFloat, stretch: Bool)
    case restoreRestLength(id: Int, rest: CGFloat)
}

enum SkeletonCanvasMode {
    case editor
    case preview
    case camera
    case background
    case skeleton
    /// Bitmaps only, fitted by `posterLayout`, on white. Used for item thumbs.
    case itemPoster
}

struct SkeletonCanvas: View {
    static let color = Color(red: 1, green: 0x71 / 255, blue: 0)
    /// Android `DefaultSkeletonDrawer.DIM_COLOR` (`Color.LTGRAY`).
    static let onionSkeletonColor = Color(red: 0xCC / 255, green: 0xCC / 255, blue: 0xCC / 255)
    static let edgeWidth: CGFloat = 1
    static let nodeRadius: CGFloat = 3
    static let baseNodeRadius: CGFloat = 4.4
    static let hitRadius: CGFloat = 28
    static let handlerHitRadius: CGFloat = 32
    static let pane = Color(red: 0x3d / 255, green: 0x3e / 255, blue: 0x4c / 255)
    static let checkerLight = Color(red: 0xf2 / 255, green: 0xf2 / 255, blue: 0xf2 / 255)
    static let checkerSquare: CGFloat = 12
    static let boneCommon = Color(red: 0, green: 0xb2 / 255, blue: 1)
    static let boneSlave = Color(red: 1, green: 0x26 / 255, blue: 0)
    static let boneMaster = Color(red: 0x88 / 255, green: 0xe2 / 255, blue: 0x0d / 255)
    static let boneInvisible = Color(red: 0x99 / 255, green: 0x99 / 255, blue: 0x99 / 255)
    /// Android `EditView.COLOR_UNEDITABLE_SKEL` (`#909090`).
    static let boneUneditable = Color(red: 0x90 / 255, green: 0x90 / 255, blue: 0x90 / 255)
    /// Android `EditView.COLOR_STRETCHABLE`.
    static let boneStretchable = Color.black
    static let boneNodeRadius: CGFloat = 4
    static let boneEdgeWidth: CGFloat = 3
    static let boneBaseRingRadius: CGFloat = 8.5
    static let boneBaseRingWidth: CGFloat = 2
    /// Android EditView.COLOR_NODE_ACTIVE — bone-create preview.
    static let boneCreatePreview = Color(red: 1, green: 0xaf / 255, blue: 0x3b / 255)
    /// Android CAPTURE_RAD in scene units, used as a screen-space multiplier with layout.scale.
    static let boneCreateCapture: CGFloat = 60
    /// Android BONE_CREATE_MIN_DRAG (= NODE_RADIUS * 2) in unscaled item units.
    static let boneCreateMinDrag: CGFloat = 16
    /// Android COLOR_SELECTION_HIGHLIGHT
    static let boneSelected = Color(red: 0, green: 1, blue: 0)
    /// Android vacant-point flash (`#51be00` @ 196/255).
    static let vacantExpose = Color(red: 0x51 / 255, green: 0xbe / 255, blue: 0).opacity(196 / 255)
    /// Android expose circles: master `#56e8a4`, slave `#ff5000`, alpha 170.
    static let exposeMaster = Color(red: 0x56 / 255, green: 0xe8 / 255, blue: 0xa4 / 255).opacity(170 / 255)
    static let exposeSlave = Color(red: 1, green: 0x50 / 255, blue: 0).opacity(170 / 255)
    /// Android `UnitDrawer.STRETCHABLE_POINT_COLOR`.
    static let exposeStretchable = Color(red: 0x4D / 255, green: 0xA3 / 255, blue: 0xFF / 255).opacity(170 / 255)
    /// Android `EditView.EXPOSE_RADIUS` in scene units.
    static let vacantExposeRadius: CGFloat = 30
    static let sceneBound = Color(red: 0, green: 0xd7 / 255, blue: 1)
    static let sceneFill = pane
    static let previewBackdrop = Color(red: 0x22 / 255, green: 0x22 / 255, blue: 0x22 / 255)
    static let cameraFrame = Color(red: 1, green: 0x2d / 255, blue: 0x6f / 255)

    /// Nil when the frame has no units (Android `Scene.isEmpty` / empty cartoon).
    var unit: Binding<StickmanUnit>? = nil
    var frameUnits: [StickmanUnit] = []
    var previousFrameUnits: [StickmanUnit] = []
    var assets: UnitAssets?
    var backgrounds: BackgroundAssets?
    var bgName: String?
    /// Bumped when a picture's pixels are replaced in place, so the canvas redraws them.
    var backgroundRevision: Int = 0
    var bgMove: PictureMove = .identity
    var backgroundEffect: CameraEffect = .none
    var cameraMove: PictureMove = .identity
    var cameraEffect: CameraEffect = .none
    var sceneWidth: CGFloat
    var sceneHeight: CGFloat
    var currentIndex: Int = 0
    var sceneFill: Color = Self.sceneFill
    var canvasPane: Color = Self.pane
    var mode: SkeletonCanvasMode = .editor
    /// When set, drawing uses this layout instead of fitting the whole scene. Item posters set it.
    var posterLayout: SkeletonLayout? = nil
    var showSkeleton: Bool = true
    /// Live hold/selection flags — reference type so touch closures never see a stale copy.
    var editSession: SkeletonEditSession?
    var selectedPointId: Binding<Int?> = .constant(nil)
    var boneSplit: Binding<BoneSplitDraft?> = .constant(nil)
    /// Android `TempState.sShift` for this canvas — the hold button is down.
    var stretchHold: Binding<Bool> = .constant(false)
    /// Short user-facing message the owning screen toasts (Android `UIUtils.niceToast`).
    var onMessage: ((String) -> Void)? = nil
    /// Scene-editor selection. `nil` means no unit is active.
    var selectedUnitName: Binding<String?> = .constant(nil)
    /// Android captured point — unit name while a finger is down on a unit or handler.
    var capturedUnitName: Binding<String?> = .constant(nil)
    /// Bumped when asset draw-order changes so the canvas redraws.
    var layerEpoch: Int = 0
    @AppStorage(AppSettings.showOnionSkeletonKey) private var showOnionSkeleton = true
    @AppStorage(AppSettings.skeletonColorRGBKey) private var skeletonColorRGB = AppSettings.defaultSkeletonColorRGB
    #if DEBUG
    @AppStorage(AppSettings.ignoreBmSampleKey) private var ignoreBmSample = false
    #else
    private let ignoreBmSample = false
    #endif
    /// Android `toggleVacantPoints` — green circles over all nodes.
    var exposeVacantPoints: Bool = false
    var structureLocked: Bool = false
    var onPrepareUndo: (() -> Void)? = nil
    var canMutatePose: Bool = true
    var canMutatePoseFor: ((String) -> Bool)? = nil
    var onLockedEdit: (() -> Void)? = nil
    var onPoseEdit: ((CanvasPoseEdit) -> Void)? = nil
    var onPoseEditEnded: (() -> Void)? = nil
    /// Finger up on a straying unit. `scale` is points per scene unit. Returns whether an attach snapped.
    var onTryAttach: ((CGFloat) -> Bool)? = nil
    /// Android `TouchUpResult.unitMoved` — finger up after a point or handler drag changed the pose.
    var onUnitMoved: (() -> Void)? = nil
    /// Android `DrawingConfig.mUseHandlers`.
    var showsHandlers: Bool = true
    /// Android `NavigablePresenter.mAllowSceneMovements` — empty drag pans, pinch zooms.
    var allowsSceneMovements: Bool = true
    var onApplyBoneShift: ((_ from: Int, _ to: Int, _ dx: CGFloat, _ dy: CGFloat) -> Void)? = nil
    /// A pose edit hit a malformed unit. The owning screen toasts and closes; the canvas stops mutating.
    var onEditError: ((Error) -> Void)? = nil
    var onCameraChange: ((PictureMove) -> Void)? = nil
    var canMutateCamera: Bool = true
    /// Finger count on the camera overlay. The screen copies the held move when this is non-zero.
    var onCameraTouchCount: ((Int) -> Void)? = nil
    var onBackgroundChange: ((PictureMove) -> Void)? = nil
    var canMutateBackground: Bool = true
    /// Finger count on the background. The screen copies the held move when this is non-zero.
    var onBackgroundTouchCount: ((Int) -> Void)? = nil
    /// Reports whether the drawn scene/background extends into the trailing `SeekFramesBar.barWidth` region.
    var onTrailingChromeOverlapChange: ((Bool) -> Void)? = nil
    @State private var layout: SkeletonLayout?
    @State private var layoutSize: CGSize = .zero
    @State private var fitScale: CGFloat = 1
    @State private var lastReportedOverlap: Bool?
    @State private var touchScreen: CGPoint?
    @State private var dragRef = DragRef()
    @State private var boneCreateStartId: Int?
    @State private var boneCreateEnd: CGPoint?
    @State private var boneShift = BoneShiftPreview()
    /// Android `ExposedPointsUseCase` — finger is on a straying unit's move handle or base.
    @State private var attachHold = false

    private enum SplitDragKind {
        case center
        case rim
    }

    private final class DragRef {
        var nodeId: Int?
        var handler: ItemHandlerKind?
        var splitKind: SplitDragKind?
        var lastScreen: CGPoint?
        var handlerX: CGFloat = 0
        var handlerY: CGFloat = 0
        var rotateDiff: CGFloat = 0
        var scalePivotDist: CGFloat = 0
        var scaleStart: CGFloat = 1
        var touchOffsetX: CGFloat = 0
        var touchOffsetY: CGFloat = 0
        var panning = false
        /// Android `TempState.sShift && point.mStretchable` at touch-down.
        var stretching = false
        var undoPushed = false
        var moved = false
    }

    var body: some View {
        let ignoreSample = ignoreBmSample
        return GeometryReader { proxy in
            let _ = layerEpoch
            // One size for draw, hit-test, and pinch. The Canvas reports its own
            // size, which on iPad differs from the reader by safe-area insets,
            // so the canvas is pinned to the reader box instead.
            Canvas { context, size in
                let layout = resolvedLayout(size: size)
                switch mode {
                case .editor, .camera, .background:
                    context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(canvasPane))
                case .skeleton:
                    drawCheckerboard(context: &context, size: size, layout: layout)
                case .preview:
                    context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Self.previewBackdrop))
                case .itemPoster:
                    context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
                }
                switch mode {
                case .editor:
                    drawScene(context: &context, layout: layout)
                    drawSceneBound(context: &context, layout: layout)
                    for drawn in unitsToDraw {
                        drawUnitContent(drawn, context: &context, layout: layout, ignoreSample: ignoreSample)
                    }
                    drawAttachExpose(context: &context, layout: layout)
                    drawStretchExpose(context: &context, layout: layout)
                    if showSkeleton, showOnionSkeleton {
                        for previous in previousUnitsToDraw {
                            drawSkeleton(previous, context: &context, layout: layout, dim: true)
                        }
                    }
                    for drawn in unitsToDraw {
                        drawUnitSkeleton(drawn, context: &context, layout: layout)
                    }
                    drawCameraRectangle(context: &context, layout: layout)
                    drawHandlers(context: &context, layout: layout)
                    drawTouchPoint(context: &context)
                case .skeleton:
                    for drawn in unitsToDraw {
                        drawUnitContent(drawn, context: &context, layout: layout, ignoreSample: ignoreSample)
                    }
                    for drawn in unitsToDraw {
                        drawUnitSkeleton(drawn, context: &context, layout: layout)
                    }
                    drawBoneCreatePreview(context: &context, layout: layout)
                    drawBoneSplitGizmo(context: &context, layout: layout)
                    if exposeVacantPoints {
                        drawVacantPoints(liveUnit, context: &context, layout: layout)
                    }
                    drawTouchPoint(context: &context)
                case .preview:
                    drawAppliedCamera(context: &context, layout: layout, clip: true, ignoreSample: ignoreSample)
                case .camera:
                    drawAppliedCamera(context: &context, layout: layout, clip: false, ignoreSample: ignoreSample)
                    drawCameraWindow(context: &context, layout: layout)
                case .background:
                    drawScene(context: &context, layout: layout)
                    drawSceneBound(context: &context, layout: layout)
                    for drawn in unitsToDraw {
                        drawUnitContent(drawn, context: &context, layout: layout, ignoreSample: ignoreSample)
                    }
                    for drawn in unitsToDraw {
                        drawUnitSkeleton(drawn, context: &context, layout: layout)
                    }
                case .itemPoster:
                    for drawn in unitsToDraw {
                        drawUnitContent(drawn, context: &context, layout: layout, ignoreSample: ignoreSample)
                    }
                    for drawn in unitsToDraw {
                        drawUnitSkeleton(drawn, context: &context, layout: layout)
                    }
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .overlay {
                if mode == .editor || mode == .skeleton {
                    SkeletonTouchOverlay(
                        useRawTouches: true,
                        onBegan: { handleDrag(at: $0, size: proxy.size, began: true) },
                        onChanged: { handleDrag(at: $0, size: proxy.size, began: false) },
                        onEnded: { _ in endTouch() },
                        onDoubleTap: { handleEmptyDoubleTap(at: $0, size: proxy.size) },
                        swallowPinch: { shiftHoldFlag },
                        onPinchBegan: { endTouch() },
                        onPinch: { focus, factor in
                            if shiftHoldFlag {
                                return
                            }
                            if mode == .skeleton, var draft = boneSplit.wrappedValue ?? editSession?.boneSplit,
                               draft.shape != .line,
                               let current = layout,
                               let geom = splitScreenGeometry(draft: draft, layout: current) {
                                draft.radius = BoneSplitDraft.clampRadius(
                                    draft.radius * factor,
                                    boneLength: geom.boneLengthItem
                                )
                                boneSplit.wrappedValue = draft
                                editSession?.setBoneSplit(draft)
                                return
                            }
                            handlePinch(focus: focus, factor: factor)
                        },
                        onPinchPan: { dx, dy in
                            if shiftHoldFlag {
                                return
                            }
                            handlePinchPan(dx: dx, dy: dy)
                        }
                    )
                } else if mode == .camera {
                    CameraTouchOverlay(
                        currentIndex: currentIndex,
                        cameraMove: cameraMove,
                        layoutScale: resolvedLayout(size: proxy.size).scale,
                        windowCenter: CGPoint(x: sceneWidth / 2, y: sceneHeight / 2),
                        allowsRotation: true,
                        canMutate: canMutateCamera,
                        onTouchCount: { onCameraTouchCount?($0) },
                        onLocked: { onLockedEdit?() },
                        onPrepareUndo: onPrepareUndo,
                        onChange: cameraChangeHandler
                    )
                } else if mode == .background, let name = bgName, name.hasPrefix("usermade:") {
                    CameraTouchOverlay(
                        currentIndex: currentIndex,
                        cameraMove: bgMove,
                        layoutScale: resolvedLayout(size: proxy.size).scale,
                        windowCenter: CGPoint(x: sceneWidth / 2, y: sceneHeight / 2),
                        allowsRotation: false,
                        canMutate: canMutateBackground,
                        onTouchCount: { onBackgroundTouchCount?($0) },
                        onLocked: { onLockedEdit?() },
                        onPrepareUndo: onPrepareUndo,
                        onChange: backgroundChangeHandler
                    )
                }
            }
            .onAppear {
                editSession?.canvasOrigin = proxy.frame(in: .global).origin
                freezeLayout(in: proxy.size)
                reportTrailingChromeOverlap(in: proxy.size)
            }
            .onChange(of: proxy.size) { _, newSize in
                editSession?.canvasOrigin = proxy.frame(in: .global).origin
                freezeLayout(in: newSize)
                reportTrailingChromeOverlap(in: newSize)
            }
            .onChange(of: bgMove) { _, _ in
                reportTrailingChromeOverlap(in: proxy.size)
            }
            .onChange(of: cameraMove) { _, _ in
                reportTrailingChromeOverlap(in: proxy.size)
            }
            .onChange(of: bgName) { _, _ in
                reportTrailingChromeOverlap(in: proxy.size)
            }
            .onChange(of: backgroundRevision) { _, _ in
                reportTrailingChromeOverlap(in: proxy.size)
            }
            .onChange(of: currentIndex) { _, _ in
                if dragRef.nodeId == nil && dragRef.handler == nil {
                    endTouch()
                }
                reportTrailingChromeOverlap(in: proxy.size)
            }
            .onChange(of: capturedUnitName.wrappedValue) { _, name in
                if name == nil, dragRef.nodeId != nil || dragRef.handler != nil {
                    endTouch()
                }
            }
            .onChange(of: boneCreateHoldFlag) { _, on in
                if !on {
                    resetBoneCreateGesture()
                }
            }
            .onChange(of: shiftHoldFlag) { _, on in
                if on {
                    boneShift.reset()
                } else {
                    commitBoneShift()
                    cancelShiftDrag()
                }
            }
        }
    }

    private var boneCreateHoldFlag: Bool {
        editSession?.boneCreateHoldMode ?? false
    }

    private var shiftHoldFlag: Bool {
        editSession?.shiftHoldMode ?? false
    }

    private var stretchHoldFlag: Bool {
        stretchHold.wrappedValue
    }

    private var cameraChangeHandler: (PictureMove) -> Void {
        guard let onCameraChange else {
            assertionFailure("SkeletonCanvas camera mode missing onCameraChange")
            return { _ in }
        }
        return onCameraChange
    }

    private var backgroundChangeHandler: (PictureMove) -> Void {
        guard let onBackgroundChange else {
            assertionFailure("SkeletonCanvas background mode missing onBackgroundChange")
            return { _ in }
        }
        return onBackgroundChange
    }

    private var unitsToDraw: [StickmanUnit] {
        drawnUnits.sorted {
            if $0.arrange != $1.arrange {
                return $0.arrange < $1.arrange
            }
            return $0.name < $1.name
        }
    }

    private var previousUnitsToDraw: [StickmanUnit] {
        previousFrameUnits.sorted {
            if $0.arrange != $1.arrange {
                return $0.arrange < $1.arrange
            }
            return $0.name < $1.name
        }
    }

    /// Skeleton editor and item Preview omit `frameUnits` and draw `unit`.
    /// Empty scene frames pass `unit == nil` and draw nothing.
    private var drawnUnits: [StickmanUnit] {
        if !frameUnits.isEmpty {
            return frameUnits
        }
        if (mode == .skeleton || mode == .editor), unit != nil {
            return [liveUnit]
        }
        return []
    }

    private var liveUnit: StickmanUnit {
        get {
            guard let unit else {
                assertionFailure("SkeletonCanvas missing unit")
                return StickmanUnit(name: "", points: [], edges: [])
            }
            return unit.wrappedValue
        }
        nonmutating set {
            guard let unit else {
                assertionFailure("SkeletonCanvas missing unit")
                return
            }
            unit.wrappedValue = newValue
        }
    }

    /// Bitmaps / bubble text of one unit. Android draws every unit's content before
    /// any skeleton, so this never paints a skeleton itself — see `drawUnitSkeleton`.
    private func drawUnitContent(
        _ drawn: StickmanUnit,
        context: inout GraphicsContext,
        layout: SkeletonLayout,
        ignoreSample: Bool
    ) {
        let colorMatrix = drawn.effect.unitSwiftUIColorMatrix
        if drawn.unitType == .bubble {
            if drawn.alpha < 1 || colorMatrix != nil {
                context.drawLayer { layer in
                    if drawn.alpha < 1 {
                        layer.opacity = Double(drawn.alpha)
                    }
                    if let colorMatrix {
                        layer.addFilter(.colorMatrix(colorMatrix))
                    }
                    layer.drawLayer { opaque in
                        drawBubbleText(drawn, context: &opaque, layout: layout)
                    }
                }
            } else {
                drawBubbleText(drawn, context: &context, layout: layout)
            }
        } else if let assets {
            if drawn.alpha < 1 || colorMatrix != nil {
                context.drawLayer { layer in
                    if drawn.alpha < 1 {
                        layer.opacity = Double(drawn.alpha)
                    }
                    if let colorMatrix {
                        layer.addFilter(.colorMatrix(colorMatrix))
                    }
                    layer.drawLayer { opaque in
                        drawBitmaps(drawn, context: &opaque, layout: layout, assets: assets, ignoreSample: ignoreSample)
                    }
                }
            } else {
                drawBitmaps(drawn, context: &context, layout: layout, assets: assets, ignoreSample: ignoreSample)
            }
        }
    }

    private func drawUnitSkeleton(_ drawn: StickmanUnit, context: inout GraphicsContext, layout: SkeletonLayout) {
        guard showSkeleton else { return }
        drawSkeleton(drawn, context: &context, layout: layout)
        if DevFlags.debugDrawTouchCapture {
            drawTouchCapture(drawn, context: &context, layout: layout)
        }
    }

    private func drawBubbleText(_ drawn: StickmanUnit, context: inout GraphicsContext, layout: SkeletonLayout) {
        guard let bubble = drawn.bubble else {
            assertionFailure("SkeletonCanvas unit '\(drawn.name)' type=bubble missing meta")
            return
        }
        guard let start = drawn.point(optionalId: 1), let end = drawn.point(optionalId: 2) else { return }
        let angle = atan2(end.y - start.y, end.x - start.x)
        let rgba = bubble.rgba
        let text = Text(bubble.text)
            .font(StickmanFonts.font(key: bubble.font, size: bubble.fontSize))
            .foregroundColor(Color(red: rgba.r, green: rgba.g, blue: rgba.b, opacity: rgba.a))
        context.drawLayer { ctx in
            ctx.translateBy(
                x: layout.originX - layout.minX * layout.scale,
                y: layout.originY - layout.minY * layout.scale
            )
            ctx.scaleBy(x: layout.scale, y: layout.scale)
            ctx.translateBy(x: start.x, y: start.y)
            ctx.rotate(by: Angle(radians: angle))
            ctx.scaleBy(x: drawn.scale, y: drawn.scale)
            let resolved = ctx.resolve(text)
            if bubble.oneLiner {
                ctx.draw(resolved, at: .zero, anchor: .topLeading)
            } else {
                ctx.draw(resolved, in: CGRect(x: 0, y: 0, width: 150, height: 2000))
            }
        }
    }

    private func drawCheckerboard(context: inout GraphicsContext, size: CGSize, layout: SkeletonLayout) {
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Self.checkerLight))
        let square = Self.checkerSquare * layout.scale
        if square < 6 {
            return
        }
        let origin = layout.screenPoint(x: 0, y: 0)
        let firstCol = Int(floor(-origin.x / square))
        let lastCol = Int(ceil((size.width - origin.x) / square))
        let firstRow = Int(floor(-origin.y / square))
        let lastRow = Int(ceil((size.height - origin.y) / square))
        var path = Path()
        for row in firstRow..<lastRow {
            for col in firstCol..<lastCol where (row + col) % 2 != 0 {
                path.addRect(CGRect(
                    x: origin.x + CGFloat(col) * square,
                    y: origin.y + CGFloat(row) * square,
                    width: square,
                    height: square
                ))
            }
        }
        context.fill(path, with: .color(.white))
    }

    private func drawSkeleton(
        _ drawn: StickmanUnit,
        context: inout GraphicsContext,
        layout: SkeletonLayout,
        dim: Bool = false
    ) {
        let bones = mode == .skeleton
        let selectedId = selectedPointId.wrappedValue
        let selectedEdge = selectedId.flatMap { drawn.upperEdge(of: $0) }
        let normalColor = dim ? Self.onionSkeletonColor : AppSettings.color(fromRGB: skeletonColorRGB)
        let ik = bones || mode == .editor ? PoseKinematics(drawn, context: bones ? .skeleton : .pose) : nil
        let chainColor = AppSettings.color(fromRGB: 0xFF69B4)
        for edge in drawn.edges {
            guard let from = drawn.point(optionalId: edge.from), let to = drawn.point(optionalId: edge.to) else { continue }
            var path = Path()
            path.move(to: layout.screenPoint(x: from.x, y: from.y))
            path.addLine(to: layout.screenPoint(x: to.x, y: to.y))
            let isSelected = !dim && bones && selectedEdge?.from == edge.from && selectedEdge?.to == edge.to
            let edgeColor: Color
            if dim {
                edgeColor = Self.onionSkeletonColor
            } else if ik?.activatesBone(endingAt: edge.to) == true {
                edgeColor = chainColor
            } else if isSelected {
                edgeColor = Self.boneSelected
            } else if to.stretchable {
                edgeColor = Self.boneStretchable
            } else if bones {
                edgeColor = structureLocked ? Self.boneUneditable : Self.boneCommon
            } else {
                edgeColor = normalColor
            }
            context.stroke(
                path,
                with: .color(edgeColor),
                style: StrokeStyle(lineWidth: bones ? Self.boneEdgeWidth : Self.edgeWidth, lineCap: .butt)
            )
        }
        for point in drawn.points {
            if !bones, !drawn.canBeDragged(point) {
                continue
            }
            let center = layout.screenPoint(x: point.x, y: point.y)
            let isSelected = !dim && bones && point.id == selectedId
            let color: Color
            if dim {
                color = Self.onionSkeletonColor
            } else if ik?.covered.contains(point.id) == true {
                color = chainColor
            } else if isSelected {
                color = Self.boneSelected
            } else if point.stretchable {
                color = Self.boneStretchable
            } else if bones {
                color = structureLocked ? Self.boneUneditable : Self.boneColor(point)
            } else {
                color = normalColor
            }
            let radius: CGFloat
            if bones {
                let marker = !point.isBase && (point.kinematicStart || point.kinematicStop || point.kinematicStartUp)
                radius = Self.boneNodeRadius * (marker ? 1.5 : 1)
                if isSelected && !point.isBase {
                    context.stroke(
                        Path(ellipseIn: Self.square(around: center, radius: radius + 3)),
                        with: .color(Self.boneSelected), lineWidth: 2
                    )
                }
            } else {
                let marker = mode == .editor && (ik?.starts.contains(point.id) == true || point.kinematicStop || point.kinematicStartUp)
                radius = (point.isBase ? Self.baseNodeRadius : Self.nodeRadius) * (marker ? 1.5 : 1)
            }
            context.fill(Path(ellipseIn: Self.square(around: center, radius: radius)), with: .color(color))
            if bones, point.isBase {
                context.stroke(
                    Path(ellipseIn: Self.square(around: center, radius: Self.boneBaseRingRadius)),
                    with: .color(color),
                    style: StrokeStyle(lineWidth: Self.boneBaseRingWidth)
                )
            }
        }
    }

    static func boneColor(_ point: StickmanPoint) -> Color {
        if point.fixed {
            return boneInvisible
        }
        switch point.attachable {
        case .none: return boneCommon
        case .slave: return boneSlave
        case .master: return boneMaster
        }
    }

    private static func square(around center: CGPoint, radius: CGFloat) -> CGRect {
        CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
    }

    private func drawBoneCreatePreview(context: inout GraphicsContext, layout: SkeletonLayout) {
        guard boneCreateHoldFlag, let startId = boneCreateStartId, let end = boneCreateEnd else {
            return
        }
        guard let start = liveUnit.point(optionalId: startId) else { return }
        let from = layout.screenPoint(x: start.x, y: start.y)
        let to = layout.screenPoint(x: end.x, y: end.y)
        var path = Path()
        path.move(to: from)
        path.addLine(to: to)
        let color = Self.boneCreatePreview.opacity(220 / 255)
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 4, lineCap: .round))
        let tipRadius = Self.boneNodeRadius * 1.5
        context.fill(Path(ellipseIn: Self.square(around: to, radius: tipRadius)), with: .color(color))
    }

    private func drawBoneSplitGizmo(context: inout GraphicsContext, layout: SkeletonLayout) {
        guard let draft = boneSplit.wrappedValue ?? editSession?.boneSplit else { return }
        guard let geom = splitScreenGeometry(draft: draft, layout: layout) else { return }

        let accent = SkeletonChrome.bonesAccent
        let r = geom.radiusScreen
        let c = geom.centerScreen
        let nx = geom.normal.x
        let ny = geom.normal.y
        let ux = ny
        let uy = -nx

        var cutLine = Path()
        cutLine.move(to: CGPoint(x: c.x - nx * r, y: c.y - ny * r))
        cutLine.addLine(to: CGPoint(x: c.x + nx * r, y: c.y + ny * r))

        switch draft.shape {
        case .circle:
            let circleRect = Self.square(around: c, radius: r)
            context.fill(Path(ellipseIn: circleRect), with: .color(accent.opacity(0.22)))
            context.stroke(
                cutLine,
                with: .color(accent.opacity(0.9)),
                style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])
            )
            context.stroke(
                Path(ellipseIn: circleRect),
                with: .color(accent),
                style: StrokeStyle(lineWidth: 2)
            )
        case .square:
            var squarePath = Path()
            let corners = [
                CGPoint(x: c.x - ux * r - nx * r, y: c.y - uy * r - ny * r),
                CGPoint(x: c.x + ux * r - nx * r, y: c.y + uy * r - ny * r),
                CGPoint(x: c.x + ux * r + nx * r, y: c.y + uy * r + ny * r),
                CGPoint(x: c.x - ux * r + nx * r, y: c.y - uy * r + ny * r),
            ]
            squarePath.addLines(corners)
            squarePath.closeSubpath()
            context.fill(squarePath, with: .color(accent.opacity(0.22)))
            context.stroke(
                cutLine,
                with: .color(accent.opacity(0.9)),
                style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])
            )
            context.stroke(
                squarePath,
                with: .color(accent),
                style: StrokeStyle(lineWidth: 2)
            )
        case .line:
            let lineHalf = max(r, 28)
            var fullCut = Path()
            let p1 = CGPoint(x: c.x - nx * lineHalf, y: c.y - ny * lineHalf)
            let p2 = CGPoint(x: c.x + nx * lineHalf, y: c.y + ny * lineHalf)
            fullCut.move(to: p1)
            fullCut.addLine(to: p2)
            let tickHalf: CGFloat = 6
            fullCut.move(to: CGPoint(x: p1.x - ux * tickHalf, y: p1.y - uy * tickHalf))
            fullCut.addLine(to: CGPoint(x: p1.x + ux * tickHalf, y: p1.y + uy * tickHalf))
            fullCut.move(to: CGPoint(x: p2.x - ux * tickHalf, y: p2.y - uy * tickHalf))
            fullCut.addLine(to: CGPoint(x: p2.x + ux * tickHalf, y: p2.y + uy * tickHalf))
            context.stroke(
                fullCut,
                with: .color(accent),
                style: StrokeStyle(lineWidth: 2, dash: [6, 4])
            )
        }

        let handleRadius: CGFloat = 7
        let handles = draft.shape == .line ? [c] : [c, geom.rimScreen]
        for pt in handles {
            let rect = Self.square(around: pt, radius: handleRadius)
            context.fill(Path(ellipseIn: rect), with: .color(.white))
            context.stroke(
                Path(ellipseIn: rect),
                with: .color(accent),
                style: StrokeStyle(lineWidth: 2.5)
            )
        }
    }

    private struct SplitScreenGeometry {
        var startScene: CGPoint
        var endScene: CGPoint
        var boneLengthItem: CGFloat
        var centerScene: CGPoint
        var centerScreen: CGPoint
        var rimScreen: CGPoint
        var radiusScreen: CGFloat
        var normal: CGPoint
    }

    private func splitScreenGeometry(draft: BoneSplitDraft, layout: SkeletonLayout) -> SplitScreenGeometry? {
        guard let from = liveUnit.point(optionalId: draft.edgeFrom),
              let to = liveUnit.point(optionalId: draft.edgeTo)
        else { return nil }
        let unitScale = max(liveUnit.scale, 0.01)
        let dx = to.x - from.x
        let dy = to.y - from.y
        let sceneLen = hypot(dx, dy)
        guard sceneLen > 1e-4 else { return nil }
        let boneLengthItem = sceneLen / unitScale
        let ux = dx / sceneLen
        let uy = dy / sceneLen
        let nx = -uy
        let ny = ux

        let cx = from.x + draft.t * dx
        let cy = from.y + draft.t * dy
        let centerScene = CGPoint(x: cx, y: cy)
        let centerScreen = layout.screenPoint(x: cx, y: cy)
        let radiusScreen = draft.radius * unitScale * layout.scale
        let rimScreen = CGPoint(
            x: centerScreen.x + nx * radiusScreen,
            y: centerScreen.y + ny * radiusScreen
        )
        return SplitScreenGeometry(
            startScene: CGPoint(x: from.x, y: from.y),
            endScene: CGPoint(x: to.x, y: to.y),
            boneLengthItem: boneLengthItem,
            centerScene: centerScene,
            centerScreen: centerScreen,
            rimScreen: rimScreen,
            radiusScreen: radiusScreen,
            normal: CGPoint(x: nx, y: ny)
        )
    }

    private func drawAttachExpose(context: inout GraphicsContext, layout: SkeletonLayout) {
        guard attachHold, let name = selectedUnitName.wrappedValue else { return }
        guard let held = unitsToDraw.first(where: { $0.name == name }), SlavesRegistry.isStraying(held) else {
            return
        }
        let radius = StickmanUnit.exposeMarkerRadius
        for unit in unitsToDraw {
            if unit.name == held.name {
                guard let base = unit.basePointOrNil() else { continue }
                let center = layout.screenPoint(x: base.x, y: base.y)
                context.fill(
                    Path(ellipseIn: Self.square(around: center, radius: radius)),
                    with: .color(Self.exposeSlave)
                )
                continue
            }
            for point in unit.points where point.attachable == .master {
                let center = layout.screenPoint(x: point.x, y: point.y)
                context.fill(
                    Path(ellipseIn: Self.square(around: center, radius: radius)),
                    with: .color(Self.exposeMaster)
                )
            }
        }
    }

    private func drawStretchExpose(context: inout GraphicsContext, layout: SkeletonLayout) {
        guard mode == .editor, stretchHoldFlag, let name = selectedUnitName.wrappedValue else { return }
        guard let held = unitsToDraw.first(where: { $0.name == name }) else { return }
        let radius = StickmanUnit.exposeMarkerRadius
        let ik = PoseKinematics(held)
        for point in held.points where ik.canStretch(point) {
            let center = layout.screenPoint(x: point.x, y: point.y)
            context.fill(
                Path(ellipseIn: Self.square(around: center, radius: radius)),
                with: .color(Self.exposeStretchable)
            )
        }
    }

    private func drawVacantPoints(_ drawn: StickmanUnit, context: inout GraphicsContext, layout: SkeletonLayout) {
        let radius = Self.vacantExposeRadius * layout.scale
        for point in drawn.points {
            let center = layout.screenPoint(x: point.x, y: point.y)
            context.fill(
                Path(ellipseIn: Self.square(around: center, radius: radius)),
                with: .color(Self.vacantExpose)
            )
        }
    }

    private func drawTouchCapture(_ drawn: StickmanUnit, context: inout GraphicsContext, layout: SkeletonLayout) {
        let radius = Self.hitRadius
        let color = Color.cyan.opacity(180 / 255)
        for point in drawn.points {
            if !drawn.canBeDragged(point) {
                continue
            }
            let center = layout.screenPoint(x: point.x, y: point.y)
            let rect = CGRect(
                x: center.x - radius,
                y: center.y - radius,
                width: radius * 2,
                height: radius * 2
            )
            context.stroke(
                Path(ellipseIn: rect),
                with: .color(color),
                style: StrokeStyle(lineWidth: 2)
            )
        }
    }

    private func drawTouchPoint(context: inout GraphicsContext) {
        guard let touch = touchScreen else { return }
        let radius: CGFloat = 5
        context.fill(
            Path(ellipseIn: CGRect(
                x: touch.x - radius,
                y: touch.y - radius,
                width: radius * 2,
                height: radius * 2
            )),
            with: .color(.red)
        )
        var cross = Path()
        cross.move(to: CGPoint(x: touch.x - 10, y: touch.y))
        cross.addLine(to: CGPoint(x: touch.x + 10, y: touch.y))
        cross.move(to: CGPoint(x: touch.x, y: touch.y - 10))
        cross.addLine(to: CGPoint(x: touch.x, y: touch.y + 10))
        context.stroke(cross, with: .color(.red), style: StrokeStyle(lineWidth: 1))
    }

    private func drawBitmaps(
        _ drawn: StickmanUnit,
        context: inout GraphicsContext,
        layout: SkeletonLayout,
        assets: UnitAssets,
        ignoreSample: Bool
    ) {
        struct Bone {
            var weight: Int
            var start: CGPoint
            var end: CGPoint
            var edge: StickmanEdge
            var asset: UnitAssets.EdgeAsset
        }
        var bones: [Bone] = []
        let name = UnitAssets.removeNumber(drawn.name)
        for edge in drawn.edges {
            let key = UnitAssets.EdgeKey(unitName: name, start: edge.from, end: edge.to, flipped: drawn.flipped)
            guard let asset = assets.getDrawable(key, state: drawn.assetsState) else { continue }
            guard let from = drawn.point(optionalId: edge.from), let to = drawn.point(optionalId: edge.to) else { continue }
            bones.append(
                Bone(
                    weight: asset.weight,
                    start: CGPoint(x: from.x, y: from.y),
                    end: CGPoint(x: to.x, y: to.y),
                    edge: edge,
                    asset: asset
                )
            )
        }
        bones.sort { $0.weight < $1.weight }
        for bone in bones {
            let angle = atan2(bone.end.y - bone.start.y, bone.end.x - bone.start.x)
            // Android `BonePictureStretch.apply` — stretch along the bone so the picture
            // still covers it. Nil draws the picture as authored.
            let stretchRatio = BoneStretch.ratio(unit: drawn, edge: bone.edge, assets: assets)
            // Unit flipped=true with no flipped PNG (nativeFlipped): Android mirrors
            // the unflipped bitmap (scale y, negate y_offset). Looking up a flipped
            // key and drawing as-is left dino head/torso upside-down.
            let mirror = drawn.flipped && !bone.asset.nativeFlipped
            let live = liveShift(for: bone.asset)
            let yOffset = (mirror ? -(bone.asset.yOffset + live.dy) : bone.asset.yOffset + live.dy) * drawn.scale
            let picture = bone.asset.drawnPicture(ignoreSample: ignoreSample, unitScale: drawn.scale)
            let bitmapScale = drawn.scale / picture.divisor
            context.drawLayer { ctx in
                ctx.translateBy(
                    x: layout.originX - layout.minX * layout.scale,
                    y: layout.originY - layout.minY * layout.scale
                )
                ctx.scaleBy(x: layout.scale, y: layout.scale)
                ctx.translateBy(x: bone.start.x, y: bone.start.y)
                ctx.rotate(by: Angle(radians: angle))
                if let stretchRatio {
                    ctx.scaleBy(x: stretchRatio, y: 1)
                }
                ctx.translateBy(
                    x: (bone.asset.xOffset + live.dx) * drawn.scale,
                    y: yOffset
                )
                ctx.scaleBy(
                    x: bitmapScale,
                    y: mirror ? -bitmapScale : bitmapScale
                )
                ctx.draw(
                    Image(decorative: picture.image, scale: 1),
                    at: .zero,
                    anchor: .topLeading
                )
            }
        }
    }

    private func resolvedLayout(size: CGSize) -> SkeletonLayout {
        if let posterLayout {
            return posterLayout
        }
        if let layout, sizesMatch(layoutSize, size) {
            return layout
        }
        return SkeletonLayout.fit(sceneWidth: sceneWidth, sceneHeight: sceneHeight, in: size)
    }

    /// Sub-point differences show up on iPad between the reader and the canvas.
    private func sizesMatch(_ a: CGSize, _ b: CGSize) -> Bool {
        abs(a.width - b.width) < 1 && abs(a.height - b.height) < 1
    }

    private func freezeLayout(in size: CGSize) {
        if size.width < 1 || size.height < 1 {
            return
        }
        let fit = SkeletonLayout.fit(sceneWidth: sceneWidth, sceneHeight: sceneHeight, in: size)
        layout = fit
        editSession?.layout = fit
        layoutSize = size
        fitScale = fit.scale
    }

    private func handlePinch(focus: CGPoint, factor: CGFloat) {
        guard allowsSceneMovements, let current = layout else { return }
        let next = current.pinched(
            around: focus,
            factor: factor,
            minScale: fitScale * 0.6,
            maxScale: fitScale * 6
        )
        layout = next
        editSession?.layout = next
        reportTrailingChromeOverlap(in: layoutSize)
    }

    private func handlePinchPan(dx: CGFloat, dy: CGFloat) {
        guard allowsSceneMovements, let current = layout else { return }
        let next = current.panned(dx: dx, dy: dy)
        layout = next
        editSession?.layout = next
        reportTrailingChromeOverlap(in: layoutSize)
    }

    private func reportTrailingChromeOverlap(in size: CGSize) {
        guard let onTrailingChromeOverlapChange, size.width >= 1, size.height >= 1 else {
            return
        }
        let current = resolvedLayout(size: size)
        let overlaps = computeTrailingChromeOverlap(in: size, layout: current)
        if overlaps != lastReportedOverlap {
            lastReportedOverlap = overlaps
            onTrailingChromeOverlapChange(overlaps)
        }
    }

    private func computeTrailingChromeOverlap(in size: CGSize, layout: SkeletonLayout) -> Bool {
        let barZone = CGRect(
            x: max(size.width - SeekFramesBar.barWidth, 0),
            y: 0,
            width: SeekFramesBar.barWidth,
            height: size.height
        )
        let sceneRect = sceneScreenRect(layout: layout)
        var baseTransform = CGAffineTransform(translationX: sceneRect.minX, y: sceneRect.minY)
            .scaledBy(x: layout.scale, y: layout.scale)

        if mode == .camera {
            baseTransform = cameraMove.toTransform().concatenating(baseTransform)
        }

        let sceneBoxInScreen = CGRect(x: 0, y: 0, width: sceneWidth, height: sceneHeight)
            .applying(baseTransform)
        if sceneBoxInScreen.intersects(barZone) {
            return true
        }

        if let name = bgName,
           name.hasPrefix("usermade:"),
           let backgrounds,
           let image = backgrounds.image(for: name) {
            let sampleScale = backgrounds.sampleScale(for: name)
            let bgW = CGFloat(image.width) * sampleScale
            let bgH = CGFloat(image.height) * sampleScale
            let bgTransform = bgMove.toTransform().concatenating(baseTransform)
            let bgBoxInScreen = CGRect(x: 0, y: 0, width: bgW, height: bgH)
                .applying(bgTransform)
            if bgBoxInScreen.intersects(barZone) {
                return true
            }
        }
        return false
    }

    private func sceneScreenRect(layout: SkeletonLayout) -> CGRect {
        let origin = layout.screenPoint(x: 0, y: 0)
        return CGRect(
            x: origin.x,
            y: origin.y,
            width: sceneWidth * layout.scale,
            height: sceneHeight * layout.scale
        )
    }

    private func drawScene(context: inout GraphicsContext, layout: SkeletonLayout) {
        let origin = layout.screenPoint(x: 0, y: 0)
        var background = context
        background.translateBy(x: origin.x, y: origin.y)
        background.scaleBy(x: layout.scale, y: layout.scale)
        drawSceneContent(context: background)
    }

    private func drawAppliedCamera(
        context: inout GraphicsContext,
        layout: SkeletonLayout,
        clip: Bool,
        ignoreSample: Bool
    ) {
        context.drawLayer { layer in
            let viewportRect = sceneScreenRect(layout: layout)
            if clip {
                layer.clip(to: Path(viewportRect))
            }
            if let cm = cameraEffect.swiftUIColorMatrix {
                layer.addFilter(.colorMatrix(cm))
            }
            layer.drawLayer { camLayer in
                camLayer.concatenate(cameraMove.canvasTransform(layout: layout))
                drawSceneContent(context: camLayer)
                for drawn in unitsToDraw {
                    drawUnitContent(drawn, context: &camLayer, layout: .sceneSpace, ignoreSample: ignoreSample)
                }
                for drawn in unitsToDraw {
                    drawUnitSkeleton(drawn, context: &camLayer, layout: .sceneSpace)
                }
            }
            if let overlay = cameraEffect.overlayColor {
                layer.fill(Path(viewportRect), with: .color(overlay))
            }
        }
    }

    private func drawCameraWindow(context: inout GraphicsContext, layout: SkeletonLayout) {
        context.stroke(
            Path(sceneScreenRect(layout: layout)),
            with: .color(Self.cameraFrame),
            style: StrokeStyle(lineWidth: 4 * layout.scale, lineCap: .square)
        )
    }

    private func drawSceneBound(context: inout GraphicsContext, layout: SkeletonLayout) {
        let rect = sceneScreenRect(layout: layout)
        context.stroke(
            Path(rect),
            with: .color(Self.sceneBound),
            style: StrokeStyle(lineWidth: 2 * layout.scale, lineCap: .square)
        )
    }

    private func drawSceneContent(context: GraphicsContext) {
        let rect = CGRect(x: 0, y: 0, width: sceneWidth, height: sceneHeight)
        var background = context
        if let matrix = backgroundEffect.unitSwiftUIColorMatrix {
            background.addFilter(.colorMatrix(matrix))
        }
        if let name = bgName, name.hasPrefix("usermade:") {
            let _ = backgroundRevision
            guard let backgrounds else {
                assertionFailure("SkeletonCanvas missing BackgroundAssets for '\(name)'")
                context.fill(Path(rect), with: .color(sceneFill))
                return
            }
            guard let image = backgrounds.image(for: name) else {
                // A scene that references a background which never installed draws the fill.
                context.fill(Path(rect), with: .color(sceneFill))
                return
            }
            let sampleScale = backgrounds.sampleScale(for: name)
            background.concatenate(bgMove.toTransform())
            if sampleScale != 1 {
                background.scaleBy(x: sampleScale, y: sampleScale)
            }
            background.draw(
                Image(decorative: image, scale: 1),
                at: .zero,
                anchor: .topLeading
            )
            return
        }
        if let name = bgName, let rgba = HexRGB.parse(name) {
            background.fill(
                Path(rect),
                with: .color(Color(red: rgba.r, green: rgba.g, blue: rgba.b, opacity: rgba.a))
            )
            return
        }
        context.fill(Path(rect), with: .color(sceneFill))
    }

    private func drawCameraRectangle(context: inout GraphicsContext, layout: SkeletonLayout) {
        if cameraMove.isZero {
            return
        }
        let transform = cameraMove.toTransform()
        if transform.a * transform.d - transform.b * transform.c == 0 {
            assertionFailure("SkeletonCanvas camera transform is not invertible")
            return
        }
        let inverse = transform.inverted()
        let corners = [
            CGPoint(x: 0, y: 0),
            CGPoint(x: sceneWidth, y: 0),
            CGPoint(x: sceneWidth, y: sceneHeight),
            CGPoint(x: 0, y: sceneHeight)
        ].map { point -> CGPoint in
            let mapped = point.applying(inverse)
            return layout.screenPoint(x: mapped.x, y: mapped.y)
        }
        var path = Path()
        path.move(to: corners[0])
        path.addLine(to: corners[1])
        path.addLine(to: corners[2])
        path.addLine(to: corners[3])
        path.closeSubpath()
        context.stroke(
            path,
            with: .color(Self.cameraFrame),
            style: StrokeStyle(lineWidth: 4 * layout.scale, lineCap: .square)
        )
    }

    /// The selected scene unit, when it is still on this frame. A name left over from undo is not a unit.
    private func selectedFrameUnit() -> StickmanUnit? {
        guard let name = selectedUnitName.wrappedValue else { return nil }
        return frameUnits.first { $0.name == name }
    }

    /// Scene editor: handles follow the selected frame unit.
    /// Item preview binds one unit and passes no frame list, so the handles stay on that unit.
    private var editorHandlersOn: Bool {
        if selectedFrameUnit() != nil { return true }
        return frameUnits.isEmpty && unit != nil
    }

    private func drawHandlers(context: inout GraphicsContext, layout: SkeletonLayout) {
        guard showsHandlers else { return }
        guard mode != .editor || editorHandlersOn else { return }
        if dragRef.handler != nil || dragRef.nodeId != nil { return }
        let side = CGFloat(HandlerArtwork.move.width) / UIScreen.main.scale
        context.withCGContext { cg in
            for handle in visibleHandlers(layout: layout) {
                let icon: CGImage
                switch handle.kind {
                case .move: icon = HandlerArtwork.move
                case .rotate: icon = HandlerArtwork.rotate
                case .scale: icon = HandlerArtwork.scale
                }
                let center = layout.screenPoint(x: handle.x, y: handle.y)
                cg.saveGState()
                cg.translateBy(x: center.x, y: center.y)
                if handle.kind == .rotate || handle.kind == .scale {
                    cg.scaleBy(x: -1, y: 1)
                }
                cg.draw(
                    icon,
                    in: CGRect(x: -side / 2, y: -side / 2, width: side, height: side)
                )
                cg.restoreGState()
            }
        }
    }

    private func visibleHandlers(layout: SkeletonLayout) -> [(kind: ItemHandlerKind, x: CGFloat, y: CGFloat)] {
        if drawnUnits.isEmpty {
            return []
        }
        guard let assets else {
            return []
        }
        guard let centers = try? liveUnit.handlerCenters(sceneScale: layout.scale, assets: assets) else {
            return []
        }
        return [
            (.move, centers.move.x, centers.move.y),
            (.rotate, centers.rotate.x, centers.rotate.y),
            (.scale, centers.scale.x, centers.scale.y)
        ]
    }

    private func handleDrag(at location: CGPoint, size: CGSize, began: Bool) {
        touchScreen = location
        let current = resolvedLayout(size: size)
        if mode == .skeleton, shiftHoldFlag {
            handleShift(at: location, layout: current, began: began)
            return
        }
        if mode == .skeleton, !structureLocked, boneCreateHoldFlag {
            handleBoneCreate(at: location, layout: current, began: began)
            return
        }
        if mode == .skeleton, !structureLocked, let draft = boneSplit.wrappedValue ?? editSession?.boneSplit {
            if handleBoneSplitDrag(at: location, layout: current, began: began, draft: draft) {
                return
            }
        }
        if began {
            if mode == .editor, showsHandlers, editorHandlersOn,
               let handle = hitHandler(at: location, layout: current) {
                if !poseEditable(for: selectedUnitName.wrappedValue ?? liveUnit.name) {
                    onLockedEdit?()
                    dragRef.handler = nil
                    dragRef.nodeId = nil
                    dragRef.panning = false
                    dragRef.lastScreen = location
                    return
                }
                dragRef.handler = handle.kind
                dragRef.handlerX = handle.x
                dragRef.handlerY = handle.y
                dragRef.nodeId = nil
                dragRef.panning = false
                do {
                    if handle.kind == .rotate {
                        dragRef.rotateDiff = try liveUnit.handlerRotateDiff(handler: CGPoint(x: handle.x, y: handle.y))
                    } else if handle.kind == .scale {
                        let base = try liveUnit.basePoint()
                        let dist = hypot(handle.x - base.x, handle.y - base.y)
                        if dist <= 0 {
                            throw SceneLoadError(message: "SkeletonCanvas scale handler sits on the base")
                        }
                        dragRef.scalePivotDist = dist
                        dragRef.scaleStart = liveUnit.scale
                    }
                } catch {
                    onEditError?(error)
                    dragRef.handler = nil
                    return
                }
            } else {
                dragRef.handler = nil
                if mode == .editor, let hit = hitAnyUnit(at: location, layout: current) {
                    selectedUnitName.wrappedValue = hit.name
                    if !poseEditable(for: hit.name) {
                        onLockedEdit?()
                        dragRef.nodeId = nil
                        dragRef.panning = false
                        dragRef.lastScreen = location
                        return
                    }
                    dragRef.nodeId = hit.pointId
                    let graph = current.graphPoint(screen: location)
                    guard let node = hit.unit.point(optionalId: hit.pointId) else {
                        dragRef.nodeId = nil
                        return
                    }
                    dragRef.touchOffsetX = graph.x - node.x
                    dragRef.touchOffsetY = graph.y - node.y
                } else {
                    dragRef.nodeId = drawnUnits.isEmpty ? nil : hitNode(at: location, layout: current)
                    if let id = dragRef.nodeId {
                        let graph = current.graphPoint(screen: location)
                        guard let node = liveUnit.point(optionalId: id) else {
                            dragRef.nodeId = nil
                            return
                        }
                        dragRef.touchOffsetX = graph.x - node.x
                        dragRef.touchOffsetY = graph.y - node.y
                    } else {
                        dragRef.touchOffsetX = 0
                        dragRef.touchOffsetY = 0
                    }
                }
                // Capture intent only. Each selected frame resolves IK before stretch.
                dragRef.stretching = mode == .editor && stretchHoldFlag
                dragRef.panning = allowsSceneMovements && dragRef.nodeId == nil
                if mode == .skeleton {
                    selectedPointId.wrappedValue = dragRef.nodeId
                    if structureLocked {
                        dragRef.nodeId = nil
                    } else if dragRef.nodeId != nil, !dragRef.undoPushed {
                        dragRef.undoPushed = true
                        onPrepareUndo?()
                    }
                }
            }
            if mode == .editor, (dragRef.handler != nil || dragRef.nodeId != nil), !dragRef.undoPushed {
                dragRef.undoPushed = true
                onPrepareUndo?()
            }
            if mode == .editor {
                if dragRef.handler != nil || dragRef.nodeId != nil {
                    capturedUnitName.wrappedValue = selectedUnitName.wrappedValue ?? liveUnit.name
                } else {
                    capturedUnitName.wrappedValue = nil
                }
                let holdingBase = dragRef.nodeId.flatMap { liveUnit.point(optionalId: $0) }?.isBase ?? false
                if dragRef.handler == .move || holdingBase {
                    attachHold = SlavesRegistry.isStraying(liveUnit)
                } else {
                    attachHold = false
                }
            }
            dragRef.lastScreen = location
        }
        if let kind = dragRef.handler {
            if !began {
                dragRef.moved = true
            }
            let graph = current.graphPoint(screen: location)
            let dx = graph.x - dragRef.handlerX
            let dy = graph.y - dragRef.handlerY
            dragRef.handlerX = graph.x
            dragRef.handlerY = graph.y
            switch kind {
            case .move:
                if let onPoseEdit {
                    onPoseEdit(.translate(dx: dx, dy: dy))
                } else {
                    liveUnit.translateAll(dx: dx, dy: dy)
                }
            case .rotate:
                if let onPoseEdit {
                    onPoseEdit(.rotateHandler(handler: CGPoint(x: dragRef.handlerX, y: dragRef.handlerY), constDiff: dragRef.rotateDiff))
                } else {
                    do {
                        try liveUnit.rotateToHandler(
                            handler: CGPoint(x: dragRef.handlerX, y: dragRef.handlerY),
                            constDiff: dragRef.rotateDiff
                        )
                    } catch {
                        onEditError?(error)
                        return
                    }
                }
            case .scale:
                do {
                    let base = try liveUnit.basePoint()
                    let dist = hypot(dragRef.handlerX - base.x, dragRef.handlerY - base.y)
                    if dist <= 1 { return }
                    let ratio = dist / dragRef.scalePivotDist
                    if let onPoseEdit {
                        onPoseEdit(.scaleHandler(ratio: ratio))
                    } else {
                        try liveUnit.scaleAt(
                            pivotX: base.x,
                            pivotY: base.y,
                            target: dragRef.scaleStart * ratio
                        )
                    }
                } catch {
                    onEditError?(error)
                    return
                }
            }
            return
        }
        if let id = dragRef.nodeId {
            if !began {
                dragRef.moved = true
            }
            let graphPoint = current.graphPoint(screen: location)
            let destX = graphPoint.x - dragRef.touchOffsetX
            let destY = graphPoint.y - dragRef.touchOffsetY
            if mode == .editor, let onPoseEdit {
                onPoseEdit(.dragNode(id: id, destX: destX, destY: destY, stretch: dragRef.stretching))
                return
            }
            do {
                if mode == .skeleton {
                    try liveUnit.movePointAndDescendants(id: id, destX: destX, destY: destY)
                } else {
                    try liveUnit.drag(id: id, destX: destX, destY: destY, stretch: dragRef.stretching)
                }
            } catch {
                onEditError?(error)
                return
            }
            return
        }
        guard dragRef.panning, let last = dragRef.lastScreen else { return }
        let next = current.panned(dx: location.x - last.x, dy: location.y - last.y)
        layout = next
        editSession?.layout = next
        dragRef.lastScreen = location
        reportTrailingChromeOverlap(in: layoutSize)
    }

    private func handleEmptyDoubleTap(at location: CGPoint, size: CGSize) {
        guard mode == .editor else { return }
        let current = resolvedLayout(size: size)
        if stretchHoldFlag, restoreRestLength(at: location, layout: current) {
            return
        }
        if hitAnyUnit(at: location, layout: current) == nil {
            selectedUnitName.wrappedValue = nil
            endTouch()
        }
    }

    /// Android `PointManipulator.restoreRestLength` — the point snaps back onto its parent's ray
    /// at the model rest length. Only stretchable, non-kinematic points qualify.
    private func restoreRestLength(at location: CGPoint, layout: SkeletonLayout) -> Bool {
        guard let hit = hitAnyUnit(at: location, layout: layout, radius: Self.hitRadius, in: [liveUnit]) else {
            return false
        }
        guard let point = hit.unit.point(optionalId: hit.pointId),
              PoseKinematics(hit.unit).canStretch(point)
        else {
            return false
        }
        guard let assets else {
            assertionFailure("SkeletonCanvas stretch restore without assets")
            return false
        }
        let rest = assets.restLength(unitName: hit.unit.name, endId: hit.pointId)
        if rest <= 0 {
            // Android `R.string.bone_rest_length_missing`
            onMessage?("This bone has no rest length to restore")
            return true
        }
        onPrepareUndo?()
        if let onPoseEdit {
            onPoseEdit(.restoreRestLength(id: hit.pointId, rest: rest))
        } else {
            do {
                try liveUnit.restoreRestLength(id: hit.pointId, rest: rest)
            } catch {
                onEditError?(error)
                return true
            }
        }
        editSession?.select(hit.pointId)
        selectedPointNameIfNeeded(hit.unit.name)
        onPoseEditEnded?()
        return true
    }

    private func selectedPointNameIfNeeded(_ name: String) {
        if selectedUnitName.wrappedValue != name {
            selectedUnitName.wrappedValue = name
        }
    }

    private func endTouch() {
        if mode == .skeleton, shiftHoldFlag || !boneShift.isIdentity {
            commitBoneShift()
            touchScreen = nil
            dragRef.lastScreen = nil
            return
        }
        if mode == .skeleton, boneCreateHoldFlag || boneCreateStartId != nil {
            commitBoneCreate()
            touchScreen = nil
            return
        }
        let didPoseEdit = mode == .editor && dragRef.undoPushed
        let unitMoved = didPoseEdit && dragRef.moved
        let editedStray = didPoseEdit && SlavesRegistry.isStraying(liveUnit)
        let sceneScale = layout?.scale
        touchScreen = nil
        dragRef.nodeId = nil
        dragRef.handler = nil
        dragRef.splitKind = nil
        dragRef.lastScreen = nil
        dragRef.panning = false
        dragRef.stretching = false
        dragRef.undoPushed = false
        dragRef.moved = false
        dragRef.touchOffsetX = 0
        dragRef.touchOffsetY = 0
        attachHold = false
        capturedUnitName.wrappedValue = nil
        if didPoseEdit {
            if editedStray {
                if let sceneScale, sceneScale > 0 {
                    if onTryAttach?(sceneScale) == true {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    }
                } else {
                    assertionFailure("SkeletonCanvas attach without layout scale")
                }
            }
            onPoseEditEnded?()
        }
        if unitMoved {
            onUnitMoved?()
        }
    }

    private func poseEditable(for name: String) -> Bool {
        canMutatePoseFor?(name) ?? canMutatePose
    }

    private func liveShift(for asset: UnitAssets.EdgeAsset) -> (dx: CGFloat, dy: CGFloat) {
        guard let id = selectedPointId.wrappedValue, let edge = liveUnit.upperEdge(of: id) else {
            return (0, 0)
        }
        return boneShift.live(
            assetStart: asset.start,
            assetEnd: asset.end,
            edgeFrom: edge.from,
            edgeTo: edge.to,
            active: shiftHoldFlag
        )
    }

    private func handleShift(at location: CGPoint, layout: SkeletonLayout, began: Bool) {
        if began {
            dragRef.lastScreen = location
            return
        }
        guard let last = dragRef.lastScreen else { return }
        guard let id = selectedPointId.wrappedValue, let edge = liveUnit.upperEdge(of: id) else {
            dragRef.lastScreen = location
            return
        }
        guard let from = liveUnit.point(optionalId: edge.from), let to = liveUnit.point(optionalId: edge.to) else {
            dragRef.lastScreen = location
            return
        }
        let prev = layout.graphPoint(screen: last)
        let now = layout.graphPoint(screen: location)
        boneShift.addDrag(
            move: CGPoint(x: now.x - prev.x, y: now.y - prev.y),
            edgeFrom: CGPoint(x: from.x, y: from.y),
            edgeTo: CGPoint(x: to.x, y: to.y),
            unitScale: liveUnit.scale
        )
        dragRef.lastScreen = location
    }

    private func commitBoneShift() {
        let shift = boneShift
        boneShift.reset()
        dragRef.lastScreen = nil
        if shift.isIdentity {
            return
        }
        guard let id = selectedPointId.wrappedValue, let edge = liveUnit.upperEdge(of: id) else {
            return
        }
        guard let onApplyBoneShift else {
            assertionFailure("SkeletonCanvas shift apply missing onApplyBoneShift")
            return
        }
        onApplyBoneShift(edge.from, edge.to, shift.dx, shift.dy)
    }

    private func cancelShiftDrag() {
        dragRef.nodeId = nil
        dragRef.panning = false
        dragRef.lastScreen = nil
        dragRef.undoPushed = false
        dragRef.moved = false
    }

    private func handleBoneCreate(at location: CGPoint, layout: SkeletonLayout, began: Bool) {
        let graph = layout.graphPoint(screen: location)
        if began {
            boneCreateStartId = hitNode(
                at: location,
                layout: layout,
                radius: Self.boneCreateCapture * layout.scale
            )
            if let id = boneCreateStartId, let start = liveUnit.point(optionalId: id) {
                boneCreateEnd = CGPoint(x: start.x, y: start.y)
            } else {
                boneCreateStartId = nil
                boneCreateEnd = nil
            }
            return
        }
        if boneCreateStartId != nil {
            boneCreateEnd = graph
        }
    }

    private func commitBoneCreate() {
        defer { resetBoneCreateGesture() }
        guard let startId = boneCreateStartId, let end = boneCreateEnd else {
            return
        }
        guard let start = liveUnit.point(optionalId: startId) else { return }
        let drag = hypot(end.x - start.x, end.y - start.y)
        // Android BONE_CREATE_MIN_DRAG is in unscaled item units; iOS points are already scaled.
        let minDrag = Self.boneCreateMinDrag * max(liveUnit.scale, 0.01)
        if drag < minDrag {
            return
        }
        onPrepareUndo?()
        do {
            let newId = try liveUnit.addPointWithEdge(parentId: startId, destX: end.x, destY: end.y)
            selectedPointId.wrappedValue = newId
        } catch {
            onEditError?(error)
        }
    }

    private func resetBoneCreateGesture() {
        boneCreateStartId = nil
        boneCreateEnd = nil
    }

    private func handleBoneSplitDrag(
        at location: CGPoint,
        layout: SkeletonLayout,
        began: Bool,
        draft: BoneSplitDraft
    ) -> Bool {
        guard let geom = splitScreenGeometry(draft: draft, layout: layout) else {
            return false
        }
        if began {
            let distRim = hypot(location.x - geom.rimScreen.x, location.y - geom.rimScreen.y)
            let distCenter = hypot(location.x - geom.centerScreen.x, location.y - geom.centerScreen.y)
            let distRing = abs(hypot(location.x - geom.centerScreen.x, location.y - geom.centerScreen.y) - geom.radiusScreen)
            if draft.shape != .line && distRim <= Self.hitRadius {
                dragRef.splitKind = .rim
                dragRef.lastScreen = location
                return true
            }
            if distCenter <= Self.hitRadius {
                dragRef.splitKind = .center
                dragRef.lastScreen = location
                return true
            }
            if draft.shape != .line && distRing <= 18 {
                dragRef.splitKind = .rim
                dragRef.lastScreen = location
                return true
            }
            if hitNode(at: location, layout: layout) != nil {
                dragRef.splitKind = nil
                boneSplit.wrappedValue = nil
                editSession?.setBoneSplit(nil)
                return false
            }
            dragRef.splitKind = nil
            dragRef.panning = allowsSceneMovements
            dragRef.lastScreen = location
            return true
        }

        if let kind = dragRef.splitKind {
            var next = draft
            let graph = layout.graphPoint(screen: location)
            let unitScale = max(liveUnit.scale, 0.01)
            switch kind {
            case .center:
                let dx = geom.endScene.x - geom.startScene.x
                let dy = geom.endScene.y - geom.startScene.y
                let lenSq = dx * dx + dy * dy
                if lenSq > 1e-6 {
                    let rawT = ((graph.x - geom.startScene.x) * dx + (graph.y - geom.startScene.y) * dy) / lenSq
                    next.t = BoneSplitDraft.clampT(rawT, boneLength: geom.boneLengthItem)
                }
            case .rim:
                let distScene = hypot(graph.x - geom.centerScene.x, graph.y - geom.centerScene.y)
                next.radius = BoneSplitDraft.clampRadius(distScene / unitScale, boneLength: geom.boneLengthItem)
            }
            boneSplit.wrappedValue = next
            editSession?.setBoneSplit(next)
            dragRef.lastScreen = location
            return true
        }

        if dragRef.panning, let last = dragRef.lastScreen {
            let nextLayout = layout.panned(dx: location.x - last.x, dy: location.y - last.y)
            self.layout = nextLayout
            editSession?.layout = nextLayout
            dragRef.lastScreen = location
        }
        return true
    }

    private func hitHandler(at location: CGPoint, layout: SkeletonLayout) -> (kind: ItemHandlerKind, x: CGFloat, y: CGFloat)? {
        var best: (kind: ItemHandlerKind, x: CGFloat, y: CGFloat)?
        var bestDist = Self.handlerHitRadius
        for handle in visibleHandlers(layout: layout) {
            let center = layout.screenPoint(x: handle.x, y: handle.y)
            let dist = hypot(location.x - center.x, location.y - center.y)
            if dist <= bestDist {
                bestDist = dist
                best = handle
            }
        }
        return best
    }

    private func hitNode(at location: CGPoint, layout: SkeletonLayout, radius: CGFloat = Self.hitRadius) -> Int? {
        hitAnyUnit(at: location, layout: layout, radius: radius, in: [liveUnit])?.pointId
    }

    /// Nearest node within `radius`. Android `Frame.findNearestDraggablePoint`:
    /// nearest first, radius check second — never first-in-draw-order, so a far
    /// point can't steal the touch from a closer one sharing the radius.
    private func hitAnyUnit(
        at location: CGPoint,
        layout: SkeletonLayout,
        radius: CGFloat = Self.hitRadius,
        in candidates: [StickmanUnit]? = nil
    ) -> (name: String, pointId: Int, unit: StickmanUnit)? {
        let pool = candidates ?? drawnUnits
        var best: (name: String, pointId: Int, unit: StickmanUnit)?
        var bestDist = radius
        for drawn in pool {
            for point in drawn.points {
                if mode != .skeleton, !drawn.canBeDragged(point) {
                    continue
                }
                let center = layout.screenPoint(x: point.x, y: point.y)
                let dist = hypot(location.x - center.x, location.y - center.y)
                if dist <= bestDist {
                    bestDist = dist
                    best = (drawn.name, point.id, drawn)
                }
            }
        }
        return best
    }
}

/// Counts fingers on the background so a frame change can copy the held move
/// before the pan recognizer has moved far enough to begin.
private final class FingerCountView: UIView {
    var onChange: (Int) -> Void = { _ in }
    private var active: Set<ObjectIdentifier> = []
    private var last = -1

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) {
        fatalError("FingerCountView is not decoded")
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            active.insert(ObjectIdentifier(touch))
        }
        report()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            active.remove(ObjectIdentifier(touch))
        }
        report()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            active.remove(ObjectIdentifier(touch))
        }
        report()
    }

    /// Only fingers that hit this view. `event.allTouches` also contains the hand on the frame bar.
    private func report() {
        let count = active.count
        if count == last {
            return
        }
        last = count
        onChange(count)
    }
}

private struct CameraTouchOverlay: UIViewRepresentable {
    var currentIndex: Int
    var cameraMove: PictureMove
    var layoutScale: CGFloat
    var windowCenter: CGPoint
    var allowsRotation: Bool
    var canMutate: Bool
    var onTouchCount: (Int) -> Void = { _ in }
    var onLocked: () -> Void
    var onPrepareUndo: (() -> Void)?
    var onChange: (PictureMove) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> FingerCountView {
        let view = FingerCountView()
        view.onChange = { [weak coordinator = context.coordinator] count in
            coordinator?.setFingerCount(count)
        }
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan))
        pan.maximumNumberOfTouches = 2
        pan.delegate = context.coordinator
        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePinch))
        pinch.delegate = context.coordinator
        let rotate = UIRotationGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleRotate))
        rotate.delegate = context.coordinator
        rotate.isEnabled = allowsRotation
        // A recognized pan would cancel the view's touches and drop the finger count mid-hold.
        for gesture in [pan, pinch, rotate] as [UIGestureRecognizer] {
            gesture.cancelsTouchesInView = false
            gesture.delaysTouchesBegan = false
        }
        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(pinch)
        view.addGestureRecognizer(rotate)
        return view
    }

    func updateUIView(_ uiView: FingerCountView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onTouchCount = onTouchCount
        coordinator.onLocked = onLocked
        coordinator.onPrepareUndo = onPrepareUndo
        coordinator.onChange = onChange
        if coordinator.currentIndex != currentIndex {
            // An in-progress hold must not adopt the frame we just landed on
            // when that frame is editable — its stored move was just overwritten.
            if canMutate, coordinator.working != nil {
                uiView.gestureRecognizers?.forEach { gesture in
                    switch gesture {
                    case let pan as UIPanGestureRecognizer:
                        pan.setTranslation(.zero, in: uiView)
                    case let pinch as UIPinchGestureRecognizer:
                        pinch.scale = 1
                    case let rotation as UIRotationGestureRecognizer:
                        rotation.rotation = 0
                    default:
                        break
                    }
                }
            } else {
                coordinator.working = nil
            }
            coordinator.currentIndex = currentIndex
        }
        coordinator.cameraMove = cameraMove
        coordinator.layoutScale = layoutScale
        coordinator.windowCenter = windowCenter
        coordinator.allowsRotation = allowsRotation
        coordinator.canMutate = canMutate
        uiView.gestureRecognizers?
            .compactMap { $0 as? UIRotationGestureRecognizer }
            .forEach { $0.isEnabled = allowsRotation }
    }

    static func dismantleUIView(_ uiView: FingerCountView, coordinator: Coordinator) {
        coordinator.setFingerCount(0)
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        static let minScale: CGFloat = 0.2
        static let maxScale: CGFloat = 4.4

        var currentIndex = 0
        var cameraMove = PictureMove.identity
        var layoutScale: CGFloat = 1
        var windowCenter = CGPoint.zero
        var allowsRotation = true
        var canMutate = true
        var onTouchCount: (Int) -> Void = { _ in }
        var onLocked: () -> Void = {}
        var onPrepareUndo: (() -> Void)?
        var onChange: (PictureMove) -> Void = { _ in }
        var working: PictureMove?
        private var reportedFingers = 0

        func setFingerCount(_ count: Int) {
            if count == reportedFingers {
                return
            }
            reportedFingers = count
            onTouchCount(count)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            true
        }

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            switch gesture.state {
            case .began:
                if !beginSession() {
                    return
                }
            case .changed:
                if working == nil {
                    return
                }
                if layoutScale <= 0 {
                    assertionFailure("CameraTouchOverlay layoutScale is \(layoutScale)")
                    return
                }
                let delta = gesture.translation(in: gesture.view)
                gesture.setTranslation(.zero, in: gesture.view)
                mutate {
                    $0.x += delta.x / layoutScale
                    $0.y += delta.y / layoutScale
                }
                publish()
            case .ended, .cancelled, .failed:
                if working != nil {
                    publish()
                }
                endIfIdle(gesture)
            default:
                break
            }
        }

        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            switch gesture.state {
            case .began:
                if !beginSession() {
                    return
                }
                gesture.scale = 1
            case .changed, .ended, .cancelled, .failed:
                if working == nil {
                    return
                }
                let factor = gesture.scale
                gesture.scale = 1
                if factor <= 0 {
                    assertionFailure("CameraTouchOverlay pinch factor is \(factor)")
                    return
                }
                mutate { move in
                    let oldScale = move.scale
                    let newScale = min(max(oldScale * sqrt(factor), Self.minScale), Self.maxScale)
                    let f = newScale / oldScale
                    move.scale = newScale
                    move.x = f * move.x + (1 - f) * windowCenter.x
                    move.y = f * move.y + (1 - f) * windowCenter.y
                }
                publish()
                if gesture.state != .changed {
                    endIfIdle(gesture)
                }
            default:
                break
            }
        }

        @objc func handleRotate(_ gesture: UIRotationGestureRecognizer) {
            guard allowsRotation else {
                gesture.state = .cancelled
                return
            }
            switch gesture.state {
            case .began:
                if !beginSession() {
                    return
                }
                gesture.rotation = 0
            case .changed, .ended, .cancelled, .failed:
                if working == nil {
                    return
                }
                let degrees = gesture.rotation * 180 / .pi
                gesture.rotation = 0
                mutate { move in
                    if degrees != 0 {
                        let dx = move.x - windowCenter.x
                        let dy = move.y - windowCenter.y
                        let rad = degrees * .pi / 180
                        let c = cos(rad)
                        let s = sin(rad)
                        move.x = windowCenter.x + dx * c - dy * s
                        move.y = windowCenter.y + dx * s + dy * c
                        move.rotate = Self.wrapDegrees(move.rotate + degrees)
                    }
                }
                publish()
                if gesture.state != .changed {
                    endIfIdle(gesture)
                }
            default:
                break
            }
        }

        @discardableResult
        private func beginSession() -> Bool {
            if working != nil {
                return true
            }
            if !canMutate {
                onLocked()
                return false
            }
            onPrepareUndo?()
            working = cameraMove
            return true
        }

        private func mutate(_ body: (inout PictureMove) -> Void) {
            guard var move = working else {
                assertionFailure("CameraTouchOverlay mutate with no working move")
                return
            }
            body(&move)
            working = move
        }

        private func publish() {
            guard let move = working else {
                assertionFailure("CameraTouchOverlay publish with no working move")
                return
            }
            onChange(
                PictureMove(
                    scale: move.scale,
                    rotate: move.rotate,
                    x: move.x,
                    y: move.y
                )
            )
        }

        private func endIfIdle(_ gesture: UIGestureRecognizer) {
            guard let recognizers = gesture.view?.gestureRecognizers else {
                working = nil
                return
            }
            let active = recognizers.contains {
                $0.state == .began || $0.state == .changed
            }
            if !active {
                working = nil
            }
        }

        static func wrapDegrees(_ degrees: CGFloat) -> CGFloat {
            if degrees > 180 {
                return degrees - 360
            }
            if degrees < -180 {
                return degrees + 360
            }
            return degrees
        }
    }
}

private struct SkeletonTouchOverlay: UIViewRepresentable {
    var useRawTouches: Bool = false
    var onBegan: (CGPoint) -> Void
    var onChanged: (CGPoint) -> Void
    var onEnded: (CGPoint) -> Void
    var onDoubleTap: (CGPoint) -> Void = { _ in }
    /// When true, a pinch does not end the in-progress drag. Shift uses this to scale the picture.
    var swallowPinch: () -> Bool = { false }
    var onPinchBegan: () -> Void
    var onPinch: (CGPoint, CGFloat) -> Void
    /// Two-finger slide: how far the pinch midpoint moved since the last update.
    var onPinchPan: (CGFloat, CGFloat) -> Void = { _, _ in }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> TouchForwardView {
        let view = TouchForwardView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true
        view.coordinator = context.coordinator
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan))
        pan.maximumNumberOfTouches = 1
        pan.cancelsTouchesInView = false
        view.pan = pan
        view.addGestureRecognizer(pan)
        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.cancelsTouchesInView = false
        doubleTap.delaysTouchesEnded = false
        view.addGestureRecognizer(doubleTap)
        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePinch))
        pinch.cancelsTouchesInView = false
        view.addGestureRecognizer(pinch)
        context.coordinator.apply(useRawTouches: useRawTouches, to: view)
        return view
    }

    func updateUIView(_ uiView: TouchForwardView, context: Context) {
        context.coordinator.onBegan = onBegan
        context.coordinator.onChanged = onChanged
        context.coordinator.onEnded = onEnded
        context.coordinator.onDoubleTap = onDoubleTap
        context.coordinator.swallowPinch = swallowPinch
        context.coordinator.onPinchBegan = onPinchBegan
        context.coordinator.onPinch = onPinch
        context.coordinator.onPinchPan = onPinchPan
        context.coordinator.apply(useRawTouches: useRawTouches, to: uiView)
    }

    final class Coordinator: NSObject {
        var onBegan: (CGPoint) -> Void = { _ in }
        var onChanged: (CGPoint) -> Void = { _ in }
        var onEnded: (CGPoint) -> Void = { _ in }
        var onDoubleTap: (CGPoint) -> Void = { _ in }
        var swallowPinch: () -> Bool = { false }
        var onPinchBegan: () -> Void = {}
        var onPinch: (CGPoint, CGFloat) -> Void = { _, _ in }
        var onPinchPan: (CGFloat, CGFloat) -> Void = { _, _ in }
        private var pinchFocus: CGPoint?
        var useRawTouches = false
        private var rawActive = false
        weak var host: TouchForwardView?

        func apply(useRawTouches: Bool, to view: TouchForwardView) {
            self.useRawTouches = useRawTouches
            host = view
            view.pan?.isEnabled = !useRawTouches
            view.forwardsTouches = useRawTouches
        }

        func rawBegan(_ point: CGPoint) {
            guard useRawTouches else { return }
            rawActive = true
            onBegan(point)
        }

        func rawChanged(_ point: CGPoint) {
            guard useRawTouches, rawActive else { return }
            onChanged(point)
        }

        func rawEnded(_ point: CGPoint) {
            guard useRawTouches, rawActive else { return }
            rawActive = false
            onEnded(point)
        }

        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            host?.finishTracking()
            if rawActive {
                rawActive = false
                onEnded(gesture.location(in: gesture.view))
            }
            onDoubleTap(gesture.location(in: gesture.view))
        }

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            if useRawTouches { return }
            let point = gesture.location(in: gesture.view)
            switch gesture.state {
            case .began:
                onBegan(point)
            case .changed:
                onChanged(point)
            case .ended, .cancelled, .failed:
                onEnded(point)
            default:
                break
            }
        }

        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            let focus = gesture.location(in: gesture.view)
            switch gesture.state {
            case .began:
                pinchFocus = nil
                if swallowPinch() {
                    rawActive = false
                    onPinch(focus, 1)
                    break
                }
                if rawActive {
                    rawActive = false
                    onEnded(focus)
                }
                onPinchBegan()
                onPinch(focus, 1)
                pinchFocus = focus
            case .changed:
                // Lifting one of three fingers jumps the midpoint; a pinch here is always two.
                if gesture.numberOfTouches == 2, let last = pinchFocus {
                    onPinchPan(focus.x - last.x, focus.y - last.y)
                }
                pinchFocus = gesture.numberOfTouches == 2 && !swallowPinch() ? focus : nil
                onPinch(focus, gesture.scale)
                gesture.scale = 1
            case .ended, .cancelled, .failed:
                onPinch(focus, gesture.scale)
                gesture.scale = 1
                pinchFocus = nil
            default:
                break
            }
        }
    }
}

/// Delivers touchesBegan immediately (no pan-threshold delay) when bone-create needs it.
private final class TouchForwardView: UIView {
    weak var coordinator: SkeletonTouchOverlay.Coordinator?
    weak var pan: UIPanGestureRecognizer?
    var forwardsTouches = false
    private var tracking: UITouch?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard forwardsTouches, let touch = touches.first else {
            super.touchesBegan(touches, with: event)
            return
        }
        if let current = tracking, !Self.isLive(current) {
            let point = current.location(in: self)
            tracking = nil
            coordinator?.rawEnded(point)
        }
        if tracking != nil {
            super.touchesBegan(touches, with: event)
            return
        }
        tracking = touch
        coordinator?.rawBegan(touch.location(in: self))
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard forwardsTouches, let tracking, touches.contains(tracking) else {
            super.touchesMoved(touches, with: event)
            return
        }
        coordinator?.rawChanged(tracking.location(in: self))
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard forwardsTouches, let tracking, touches.contains(tracking) else {
            super.touchesEnded(touches, with: event)
            return
        }
        let point = tracking.location(in: self)
        self.tracking = nil
        coordinator?.rawEnded(point)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard forwardsTouches, let tracking, touches.contains(tracking) else {
            super.touchesCancelled(touches, with: event)
            return
        }
        let point = tracking.location(in: self)
        self.tracking = nil
        coordinator?.rawEnded(point)
    }

    func finishTracking() {
        tracking = nil
    }

    private static func isLive(_ touch: UITouch) -> Bool {
        switch touch.phase {
        case .ended, .cancelled:
            return false
        default:
            return true
        }
    }
}
