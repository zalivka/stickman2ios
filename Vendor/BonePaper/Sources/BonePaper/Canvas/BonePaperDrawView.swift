import QuartzCore
import UIKit

final class BonePaperDrawView: UIView {
    weak var stageView: BonePaperStageView?
    var document: BonePaperDocument?
    var tool: BonePaperTool = .pen
    var color: UIColor = .black
    var brushSize: CGFloat = 16
    var opacity: CGFloat = 1
    var boneStart: CGPoint?
    var boneTip: CGPoint?
    var onion: CGImage?
    /// Source-colour twin of `onion`. Shown while the pipette is armed or dragged.
    var onionColor: CGImage?
    var pipetteArmed = false {
        didSet {
            if pipetteArmed == oldValue { return }
            if !pipetteArmed {
                isPipetteTouching = false
            }
            applyOnionImage()
        }
    }
    private var pipetteDragging = false
    private var isPipetteTouching = false
    /// Sheet colour drawn under the bitmap rect in place of the checker.
    var paperColor: UIColor?
    var onCommitStroke: (() -> Void)?
    var onPipetteHover: ((UIColor?) -> Void)?
    var onPipetteComplete: ((UIColor?) -> Void)?

    private let checker = UIView()
    private let paperView = UIView()
    private let onionView = UIImageView()
    private weak var displayedOnion: CGImage?
    private let bitmapClipView = UIView()
    private let bitmap = UIImageView()
    private let placementClipView = UIView()
    private let placementImageView = UIImageView()
    private weak var displayedPlacementImage: CGImage?
    /// Displays `document.maskOverlay` above the drawing to dim the area outside the active mask.
    /// Named `maskOverlayView` to avoid colliding with `UIView.mask`.
    private let maskOverlayClipView = UIView()
    private let maskOverlayFadeLayer = CALayer()
    private let maskOverlayView = UIImageView()
    private weak var displayedMaskOverlay: CGImage?
    private let frameLayer = CAShapeLayer()
    private let boneLayer = CAShapeLayer()
    private struct ActiveStroke {
        let tool: BonePaperTool
        let color: UIColor
        let brushSize: CGFloat
        let opacity: CGFloat
    }

    private var lastWorld: CGPoint?
    private var strokeStartWorld: CGPoint?
    private var leftCloseZone = false
    private var pendingView: CGPoint?
    private var activeStroke: ActiveStroke?
    private var zoomScale: CGFloat = 1
    // Screen points before a brush/eraser stroke starts. Lets a still finger wait for pinch.
    // Divided by zoom when zoomed in, so the same gap is not a long stretch of the paper.
    private static let strokeSlop: CGFloat = 12
    private static let closeRadius: CGFloat = 24

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = false
        isOpaque = false
        backgroundColor = .clear
        checker.isUserInteractionEnabled = false
        checker.backgroundColor = Self.checkerColor
        paperView.isUserInteractionEnabled = false
        paperView.isHidden = true
        onionView.isUserInteractionEnabled = false
        onionView.contentMode = .scaleToFill
        onionView.backgroundColor = .clear
        bitmapClipView.isUserInteractionEnabled = false
        bitmapClipView.clipsToBounds = true
        bitmapClipView.backgroundColor = .clear
        bitmap.isUserInteractionEnabled = false
        bitmap.contentMode = .scaleToFill
        bitmap.backgroundColor = .clear
        bitmapClipView.addSubview(bitmap)
        placementClipView.isUserInteractionEnabled = false
        placementClipView.clipsToBounds = true
        placementClipView.backgroundColor = .clear
        placementClipView.isHidden = true
        placementImageView.isUserInteractionEnabled = false
        placementImageView.contentMode = .scaleToFill
        placementImageView.backgroundColor = .clear
        placementClipView.addSubview(placementImageView)
        maskOverlayClipView.isUserInteractionEnabled = false
        maskOverlayClipView.clipsToBounds = true
        maskOverlayClipView.backgroundColor = .clear
        maskOverlayClipView.isHidden = true
        maskOverlayFadeLayer.backgroundColor = UIColor.black.withAlphaComponent(115.0 / 255.0).cgColor
        maskOverlayClipView.layer.addSublayer(maskOverlayFadeLayer)
        maskOverlayView.isUserInteractionEnabled = false
        maskOverlayView.contentMode = .scaleToFill
        maskOverlayView.backgroundColor = .clear
        maskOverlayClipView.addSubview(maskOverlayView)
        frameLayer.fillColor = nil
        frameLayer.strokeColor = UIColor(red: 1, green: 0.35, blue: 0.72, alpha: 1).cgColor
        frameLayer.lineWidth = 1
        boneLayer.fillColor = UIColor(red: 0, green: 0.75, blue: 1, alpha: 1).cgColor
        boneLayer.strokeColor = UIColor(red: 0, green: 0.75, blue: 1, alpha: 1).cgColor
        boneLayer.lineWidth = 3
        addSubview(checker)
        addSubview(paperView)
        addSubview(onionView)
        addSubview(bitmapClipView)
        addSubview(placementClipView)
        addSubview(maskOverlayClipView)
        layer.addSublayer(frameLayer)
        layer.addSublayer(boneLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("BonePaperDrawView coder")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        checker.frame = bounds
        onionView.frame = bounds
    }

    /// Checker and onion; the bitmap and bone marks stay visible through the transition. Animatable inside `UIView.animate`.
    func setBackdropAlpha(_ alpha: CGFloat) {
        checker.alpha = alpha
        onionView.alpha = alpha
        maskOverlayClipView.alpha = alpha
    }

    /// The pink frame is a bare layer, so `UIView.animate` does not drive it.
    func setFrameOpacity(_ opacity: Float, duration: TimeInterval) {
        CATransaction.begin()
        if duration > 0 {
            CATransaction.setAnimationDuration(duration)
        } else {
            CATransaction.setDisableActions(true)
        }
        frameLayer.opacity = opacity
        CATransaction.commit()
    }

    func setZoom(_ zoom: CGFloat) {
        zoomScale = zoom
        document?.recorder.zoom = zoom
        frameLayer.lineWidth = 1 / max(zoom, 0.01)
        if let document {
            layoutMarks(document)
        }
    }

    func setPipetteDragging(_ dragging: Bool) {
        if pipetteDragging == dragging {
            return
        }
        pipetteDragging = dragging
        applyOnionImage()
    }

    private var visibleOnion: CGImage? {
        if (pipetteArmed || pipetteDragging), let onionColor {
            return onionColor
        }
        return onion
    }

    private func applyOnionImage() {
        let image = visibleOnion
        if displayedOnion === image {
            return
        }
        displayedOnion = image
        if let image {
            onionView.image = UIImage(cgImage: image)
            onionView.isHidden = false
        } else {
            onionView.image = nil
            onionView.isHidden = true
        }
    }

    func show(_ document: BonePaperDocument) {
        onionView.frame = bounds
        applyOnionImage()
        let rect = bitmapRect(document)
        let clipRect = (boneStart != nil && boneTip != nil) ? bounds : rect
        bitmapClipView.frame = clipRect
        bitmap.transform = .identity
        bitmap.frame = CGRect(
            x: rect.minX - clipRect.minX,
            y: rect.minY - clipRect.minY,
            width: rect.width,
            height: rect.height
        )
        bitmap.image = UIImage(cgImage: document.preview)
        maskOverlayClipView.frame = clipRect
        maskOverlayView.transform = .identity
        maskOverlayView.frame = CGRect(
            x: rect.minX - clipRect.minX,
            y: rect.minY - clipRect.minY,
            width: rect.width,
            height: rect.height
        )
        if displayedMaskOverlay !== document.maskOverlay {
            displayedMaskOverlay = document.maskOverlay
            if let overlay = document.maskOverlay {
                maskOverlayView.image = UIImage(cgImage: overlay)
                maskOverlayClipView.isHidden = false
            } else {
                maskOverlayView.image = nil
                maskOverlayClipView.isHidden = true
            }
        }
        paperView.frame = rect
        paperView.backgroundColor = paperColor
        paperView.isHidden = paperColor == nil
        layoutMarks(document)
        updatePlacementLayer(stageView?.imagePlacement)
        updateCanvasTransformLayer(stageView?.canvasTransform)
    }

    func updatePlacementLayer(_ placement: BonePaperImagePlacement?) {
        guard let placement, let document else {
            placementClipView.isHidden = true
            placementImageView.image = nil
            displayedPlacementImage = nil
            return
        }
        let clipRect = (boneStart != nil && boneTip != nil) ? bounds : bitmapRect(document)
        placementClipView.frame = clipRect
        placementClipView.isHidden = false
        if displayedPlacementImage !== placement.image {
            displayedPlacementImage = placement.image
            placementImageView.image = UIImage(cgImage: placement.image)
            placementImageView.bounds = CGRect(
                x: 0,
                y: 0,
                width: CGFloat(placement.image.width),
                height: CGFloat(placement.image.height)
            )
        }
        let side = CGFloat(document.worldSize)
        let scaleFactor = bounds.width > 0 ? bounds.width / side : 1
        placementImageView.transform = CGAffineTransform(
            scaleX: placement.scale * scaleFactor,
            y: placement.scale * scaleFactor
        ).rotated(by: placement.angleRadians)
        placementImageView.center = CGPoint(
            x: placement.centerWorld.x * scaleFactor - clipRect.minX,
            y: placement.centerWorld.y * scaleFactor - clipRect.minY
        )
    }

    func updateCanvasTransformLayer(_ canvasTransform: BonePaperCanvasTransform?) {
        guard let document else { return }
        let rect = bitmapRect(document)
        let clipRect = (boneStart != nil && boneTip != nil) ? bounds : rect
        bitmapClipView.frame = clipRect
        maskOverlayClipView.frame = clipRect

        let baseFrame = CGRect(
            x: rect.minX - clipRect.minX,
            y: rect.minY - clipRect.minY,
            width: rect.width,
            height: rect.height
        )

        guard let canvasTransform else {
            isMultipleTouchEnabled = false
            bitmap.transform = .identity
            bitmap.frame = baseFrame
            maskOverlayView.transform = .identity
            maskOverlayView.frame = baseFrame
            updateMaskOuterHole(document: document, clipRect: clipRect, bitmapBaseRect: baseFrame, transform: .identity)
            return
        }

        isMultipleTouchEnabled = true
        let side = CGFloat(document.worldSize)
        let scaleFactor = bounds.width > 0 ? bounds.width / side : 1
        let oldCenterWorld = CGPoint(
            x: CGFloat(canvasTransform.initialOriginX) + CGFloat(canvasTransform.initialWidth) * 0.5,
            y: CGFloat(canvasTransform.initialOriginY) + CGFloat(canvasTransform.initialHeight) * 0.5
        )
        let newCenterWorld = oldCenterWorld.applying(canvasTransform.worldTransform)
        let newCenterInClip = CGPoint(
            x: newCenterWorld.x * scaleFactor - clipRect.minX,
            y: newCenterWorld.y * scaleFactor - clipRect.minY
        )

        var linear = canvasTransform.worldTransform
        linear.tx = 0
        linear.ty = 0

        let unscaledBounds = CGRect(x: 0, y: 0, width: baseFrame.width, height: baseFrame.height)
        bitmap.transform = .identity
        bitmap.bounds = unscaledBounds
        bitmap.center = newCenterInClip
        bitmap.transform = linear

        maskOverlayView.transform = .identity
        maskOverlayView.bounds = unscaledBounds
        maskOverlayView.center = newCenterInClip
        maskOverlayView.transform = linear

        let fullTransform = CGAffineTransform(translationX: -baseFrame.midX, y: -baseFrame.midY)
            .concatenating(linear)
            .concatenating(CGAffineTransform(translationX: newCenterInClip.x, y: newCenterInClip.y))
        updateMaskOuterHole(document: document, clipRect: clipRect, bitmapBaseRect: baseFrame, transform: fullTransform)
    }

    private func updateMaskOuterHole(
        document: BonePaperDocument,
        clipRect: CGRect,
        bitmapBaseRect: CGRect,
        transform: CGAffineTransform
    ) {
        if document.maskOverlay == nil {
            maskOverlayFadeLayer.isHidden = true
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        maskOverlayFadeLayer.frame = CGRect(origin: .zero, size: clipRect.size)
        let outerPath = CGMutablePath()
        outerPath.addRect(CGRect(origin: .zero, size: clipRect.size))
        let corners = [
            CGPoint(x: bitmapBaseRect.minX, y: bitmapBaseRect.minY).applying(transform),
            CGPoint(x: bitmapBaseRect.maxX, y: bitmapBaseRect.minY).applying(transform),
            CGPoint(x: bitmapBaseRect.maxX, y: bitmapBaseRect.maxY).applying(transform),
            CGPoint(x: bitmapBaseRect.minX, y: bitmapBaseRect.maxY).applying(transform)
        ]
        outerPath.move(to: corners[0])
        outerPath.addLine(to: corners[1])
        outerPath.addLine(to: corners[2])
        outerPath.addLine(to: corners[3])
        outerPath.closeSubpath()
        let maskShape = (maskOverlayFadeLayer.mask as? CAShapeLayer) ?? {
            let layer = CAShapeLayer()
            layer.fillRule = .evenOdd
            maskOverlayFadeLayer.mask = layer
            return layer
        }()
        maskShape.path = outerPath
        maskOverlayFadeLayer.isHidden = false
        CATransaction.commit()
    }

    private func layoutMarks(_ document: BonePaperDocument) {
        let rect = bitmapRect(document)
        let inset = frameLayer.lineWidth / 2
        frameLayer.path = CGPath(rect: rect.insetBy(dx: inset, dy: inset), transform: nil)
        guard let start = boneStart, let tip = boneTip else {
            boneLayer.path = nil
            return
        }
        let from = viewPoint(start, document: document, bitmap: rect)
        let to = viewPoint(tip, document: document, bitmap: rect)
        let path = CGMutablePath()
        path.move(to: from)
        path.addLine(to: to)
        path.addEllipse(in: CGRect(x: from.x - 6, y: from.y - 6, width: 12, height: 12))
        path.addEllipse(in: CGRect(x: to.x - 6, y: to.y - 6, width: 12, height: 12))
        boneLayer.path = path
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if document?.filling == true { return }
        if let stageView, let canvasTransform = stageView.canvasTransform {
            canvasTransform.onTouchesBegan(touches: touches, event: event, stageView: stageView)
            stageView.syncCanvasTransform()
            return
        }
        if let stageView, let placement = stageView.imagePlacement {
            if event?.allTouches?.count != 1 {
                placement.cancelGesture()
                stageView.syncImagePlacement()
                return
            }
            guard let touch = touches.first else { return }
            let screenPt = touch.location(in: stageView)
            placement.onDown(
                screenPoint: screenPt,
                worldToScreen: { stageView.stagePoint(fromWorld: $0) },
                screenToWorld: { stageView.worldPoint(fromStage: $0) }
            )
            stageView.syncImagePlacement()
            return
        }
        if pipetteArmed {
            if event?.allTouches?.count != 1 {
                cancelPipetteTouch()
                return
            }
            guard let touch = touches.first else { return }
            isPipetteTouching = true
            let sampled = stageView?.sampleColor(atWindow: touch.location(in: nil))
            onPipetteHover?(sampled)
            return
        }
        if tool == .pan { return }
        if event?.allTouches?.count != 1 {
            abortStroke()
            return
        }
        guard let touch = touches.first else { return }
        updateStageCursor(for: touch)
        document?.recorder.touchDown(samples(touch, event), input: touch.type)
        let start = worldPoint(touch)
        lastWorld = start
        strokeStartWorld = start
        leftCloseZone = false
        if tool == .bucket {
            return
        }
        pendingView = touch.location(in: self)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        if document?.filling == true { return }
        if let stageView, let canvasTransform = stageView.canvasTransform {
            canvasTransform.onTouchesMoved(touches: touches, event: event, stageView: stageView)
            stageView.syncCanvasTransform()
            return
        }
        if let stageView, let placement = stageView.imagePlacement {
            if event?.allTouches?.count != 1 {
                placement.cancelGesture()
                stageView.syncImagePlacement()
                return
            }
            guard let touch = touches.first else { return }
            let screenPt = touch.location(in: stageView)
            placement.onMove(
                screenPoint: screenPt,
                stageMirror: stageView.isStageMirrored,
                screenToWorld: { stageView.worldPoint(fromStage: $0) }
            )
            stageView.syncImagePlacement()
            return
        }
        if pipetteArmed {
            if event?.allTouches?.count != 1 {
                cancelPipetteTouch()
                return
            }
            guard isPipetteTouching, let touch = touches.first else { return }
            let sampled = stageView?.sampleColor(atWindow: touch.location(in: nil))
            onPipetteHover?(sampled)
            return
        }
        if event?.allTouches?.count != 1 {
            abortStroke()
            return
        }
        guard let touch = touches.first, let document else { return }
        updateStageCursor(for: touch)
        document.recorder.touchMoved(samples(touch, event))
        let point = worldPoint(touch)
        if tool == .bucket {
            lastWorld = point
            return
        }
        let closeThresholdWorld = Self.closeRadius / max(zoomScale, 0.01)
        let view = touch.location(in: self)
        if activeStroke == nil {
            guard let startView = pendingView, let startWorld = lastWorld else { return }
            let dx = view.x - startView.x
            let dy = view.y - startView.y
            let slop = Self.strokeSlop / max(zoomScale, 1)
            if hypot(dx, dy) < slop {
                return
            }
            if tool != .eraser, color.cgColor.alpha == 0 {
                return
            }
            if document.hasOpenStroke {
                document.endStroke()
            }
            let stroke = ActiveStroke(tool: tool, color: color, brushSize: brushSize, opacity: opacity)
            if stroke.tool.isTwoPointShape {
                if stroke.tool == .line {
                    document.beginStroke(erase: false, opacity: stroke.opacity)
                } else {
                    document.beginBrushfillStroke(color: stroke.color, opacity: stroke.opacity)
                }
                activeStroke = stroke
                strokeStartWorld = startWorld
                updateShapeToolWorld(document: document, stroke: stroke, from: startWorld, to: point)
                lastWorld = point
                return
            }
            if stroke.tool == .brushfill {
                document.beginBrushfillStroke(color: stroke.color, opacity: stroke.opacity)
                activeStroke = stroke
                strokeStartWorld = startWorld
                document.stampBrushfillWorld(from: startWorld, to: point)
                lastWorld = point
                return
            }
            let isErase = stroke.tool == .eraser
            document.beginStroke(erase: isErase, opacity: stroke.opacity)
            activeStroke = stroke
            strokeStartWorld = startWorld
            if hypot(point.x - startWorld.x, point.y - startWorld.y) > closeThresholdWorld {
                leftCloseZone = true
            }
            document.stampDotWorld(at: startWorld, color: stroke.color, size: stroke.brushSize, erase: isErase)
            document.stampWorld(from: startWorld, to: point, color: stroke.color, size: stroke.brushSize, erase: isErase)
            lastWorld = point
            return
        }
        guard let stroke = activeStroke else { return }
        if !document.hasOpenStroke {
            lastWorld = nil
            strokeStartWorld = nil
            leftCloseZone = false
            pendingView = nil
            activeStroke = nil
            return
        }
        if stroke.tool.isTwoPointShape {
            guard let startWorld = strokeStartWorld else { return }
            updateShapeToolWorld(document: document, stroke: stroke, from: startWorld, to: point)
            lastWorld = point
            return
        }
        guard let last = lastWorld else { return }
        if stroke.tool == .brushfill {
            document.stampBrushfillWorld(from: last, to: point)
            lastWorld = point
            return
        }
        if !leftCloseZone, let startWorld = strokeStartWorld,
           hypot(point.x - startWorld.x, point.y - startWorld.y) > closeThresholdWorld {
            leftCloseZone = true
        }
        document.stampWorld(
            from: last,
            to: point,
            color: stroke.color,
            size: stroke.brushSize,
            erase: stroke.tool == .eraser
        )
        lastWorld = point
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let stageView, let canvasTransform = stageView.canvasTransform {
            let shouldCancel = canvasTransform.onTouchesEnded(touches: touches, event: event, stageView: stageView)
            if shouldCancel {
                stageView.cancelCanvasTransform()
            } else {
                stageView.syncCanvasTransform()
            }
            return
        }
        if let stageView, let placement = stageView.imagePlacement {
            placement.endGesture()
            stageView.syncImagePlacement()
            return
        }
        if pipetteArmed {
            guard isPipetteTouching else { return }
            isPipetteTouching = false
            let picked = touches.first.flatMap { stageView?.sampleColor(atWindow: $0.location(in: nil)) }
            stageView?.hideOffsetCursor()
            onPipetteComplete?(picked)
            return
        }
        if let touch = touches.first {
            document?.recorder.touchMoved(samples(touch, event))
            if let stroke = activeStroke,
               stroke.tool.isTwoPointShape,
               let document,
               document.hasOpenStroke,
               let startWorld = strokeStartWorld {
                let point = worldPoint(touch)
                updateShapeToolWorld(document: document, stroke: stroke, from: startWorld, to: point)
                lastWorld = point
            }
        }
        finishStroke()
        document?.recorder.touchUp()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let stageView, let canvasTransform = stageView.canvasTransform {
            canvasTransform.onTouchesCancelled()
            stageView.syncCanvasTransform()
            return
        }
        if isPipetteTouching {
            cancelPipetteTouch()
            return
        }
        abortStroke()
    }

    private func cancelPipetteTouch() {
        isPipetteTouching = false
        stageView?.hideOffsetCursor()
        onPipetteHover?(nil)
    }

    // Second finger or pinch: discard, do not endStroke() which would keep the speck.
    func abortStroke() {
        if isPipetteTouching {
            cancelPipetteTouch()
        }
        stageView?.hideOffsetCursor()
        if let stageView, let canvasTransform = stageView.canvasTransform {
            canvasTransform.onTouchesCancelled()
            stageView.syncCanvasTransform()
        }
        if let stageView, let placement = stageView.imagePlacement {
            placement.cancelGesture()
            stageView.syncImagePlacement()
        }
        if activeStroke != nil, document?.hasOpenStroke == true {
            document?.cancelStroke()
        }
        document?.recorder.touchAbort()
        lastWorld = nil
        strokeStartWorld = nil
        leftCloseZone = false
        pendingView = nil
        activeStroke = nil
    }

    private func finishStroke() {
        stageView?.hideOffsetCursor()
        if document?.filling == true {
            lastWorld = nil
            strokeStartWorld = nil
            leftCloseZone = false
            pendingView = nil
            activeStroke = nil
            return
        }
        if activeStroke == nil, tool == .bucket {
            if let point = lastWorld {
                let fill: BonePaperFill = color.cgColor.alpha == 0
                    ? .clear
                    : .color(color, opacity: opacity)
                document?.fillWorld(at: point, fill: fill, onCommitted: onCommitStroke)
            }
        } else if let stroke = activeStroke, document?.hasOpenStroke == true {
            if BonePaperFlags.autoCloseStroke,
               stroke.tool == .pen,
               leftCloseZone,
               let startWorld = strokeStartWorld,
               let endWorld = lastWorld,
               endWorld != startWorld,
               hypot(endWorld.x - startWorld.x, endWorld.y - startWorld.y) <= Self.closeRadius / max(zoomScale, 0.01) {
                document?.stampWorld(
                    from: endWorld,
                    to: startWorld,
                    color: stroke.color,
                    size: stroke.brushSize,
                    erase: false
                )
            }
            document?.endStroke()
            onCommitStroke?()
        }
        lastWorld = nil
        strokeStartWorld = nil
        leftCloseZone = false
        pendingView = nil
        activeStroke = nil
    }

    private func updateShapeToolWorld(
        document: BonePaperDocument,
        stroke: ActiveStroke,
        from start: CGPoint,
        to end: CGPoint
    ) {
        switch stroke.tool {
        case .line:
            document.updateLineWorld(from: start, to: end, color: stroke.color, size: stroke.brushSize)
        case .rectangle:
            document.updateRectWorld(from: start, to: end)
        case .circle:
            document.updateCircleWorld(center: start, edge: end)
        default:
            break
        }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if stageView?.canvasTransform != nil {
            return true
        }
        if pipetteArmed {
            return true
        }
        if let stageView, let placement = stageView.imagePlacement {
            let screenPt = convert(point, to: stageView)
            let geom = placement.computeScreenGeometry { stageView.stagePoint(fromWorld: $0) }
            let r = BonePaperImagePlacement.handleHitRadiusPt
            if hypot(screenPt.x - geom.rotateHandle.x, screenPt.y - geom.rotateHandle.y) <= r {
                return true
            }
            for corner in geom.corners {
                if hypot(screenPt.x - corner.x, screenPt.y - corner.y) <= r {
                    return true
                }
            }
            return true
        }
        return super.point(inside: point, with: event)
    }

    /// Every coalesced sample of `touch` in this event (up to 240 Hz), in world coordinates with touch timestamps.
    private func samples(_ touch: UITouch, _ event: UIEvent?) -> [(CGPoint, TimeInterval)] {
        let all = event?.coalescedTouches(for: touch) ?? [touch]
        return all.map { (worldPoint($0), $0.timestamp) }
    }

    private func updateStageCursor(for touch: UITouch) {
        guard let stageView else { return }
        let rawStage = touch.location(in: stageView)
        let targetStage = CGPoint(x: rawStage.x, y: rawStage.y - BonePaperFlags.brushOffset)
        stageView.updateOffsetCursor(atStage: targetStage, tool: tool, brushSize: brushSize)
    }

    private func offsetLocation(for touch: UITouch) -> CGPoint {
        let offset = BonePaperFlags.brushOffset
        guard offset > 0, let stageView else {
            return touch.location(in: self)
        }
        let rawStage = touch.location(in: stageView)
        let targetStage = CGPoint(x: rawStage.x, y: rawStage.y - offset)
        return convert(targetStage, from: stageView)
    }

    private func worldPoint(_ touch: UITouch) -> CGPoint {
        guard let document else {
            fatalError("BonePaperDrawView worldPoint with no document")
        }
        let p = offsetLocation(for: touch)
        let side = CGFloat(document.worldSize)
        return CGPoint(
            x: p.x / bounds.width * side,
            y: p.y / bounds.height * side
        )
    }

    private func bitmapRect(_ document: BonePaperDocument) -> CGRect {
        let side = CGFloat(document.worldSize)
        return CGRect(
            x: CGFloat(document.originX) / side * bounds.width,
            y: CGFloat(document.originY) / side * bounds.height,
            width: CGFloat(document.width) / side * bounds.width,
            height: CGFloat(document.height) / side * bounds.height
        )
    }

    private func viewPoint(_ png: CGPoint, document: BonePaperDocument, bitmap: CGRect) -> CGPoint {
        let x = png.x + CGFloat(document.extraLeft)
        let y = png.y + CGFloat(document.extraTop)
        return CGPoint(
            x: bitmap.minX + x / CGFloat(document.width) * bitmap.width,
            y: bitmap.minY + y / CGFloat(document.height) * bitmap.height
        )
    }

    static let paneGray = UIColor(white: 0.78, alpha: 1)

    private static let checkerColor: UIColor = {
        let cell: CGFloat = 16
        let size = CGSize(width: cell * 2, height: cell * 2)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            paneGray.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            UIColor(white: 0.86, alpha: 1).setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: cell, height: cell))
            ctx.fill(CGRect(x: cell, y: cell, width: cell, height: cell))
        }
        return UIColor(patternImage: image)
    }()
}
