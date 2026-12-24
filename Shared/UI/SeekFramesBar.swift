import SwiftUI
import UIKit

struct SeekFramesBar: View {
    static let barWidth: CGFloat = 60
    static let framesDistance: CGFloat = 12
    static let verticalPad: CGFloat = 5
    static let idleDiameter: CGFloat = 8
    static let currentDiameter: CGFloat = 13
    static let markWidth: CGFloat = 6
    static let markHeight: CGFloat = 12
    static let minimapIdleWidth: CGFloat = 3
    static let minimapScrubWidth: CGFloat = 8
    static let minimapCenterX: CGFloat = 10
    static let minimapVerticalInset: CGFloat = 20
    static let dotCenterX: CGFloat = 36
    static let windowScrubPreviewDelay: CFTimeInterval = 0.15
    static let windowScrubHoldDuration: CFTimeInterval = 0.5
    static let windowScrubHoldSlop: CGFloat = 8
    static let idleColor = Color(red: 0x99 / 255, green: 0x99 / 255, blue: 0x99 / 255)
    static let currentColor = Color(red: 0, green: 0x82 / 255, blue: 1)

    let frameCount: Int
    @Binding var currentIndex: Int
    var onDoubleTap: () -> Void = {}
    var flashToken: Int = 0
    var pageWindow: SeekFramesPageWindow? = nil
    var stickStyle: ((Int) -> (color: Color?, scale: CGFloat))? = nil
    var stripeColor: ((Int) -> Color?)? = nil
    var showsBackdrop: Bool = false

    @State private var holdingForMinimap = false
    @State private var scrubState: WindowScrubState?
    @State private var lastKnownWindow: Int?
    public static let windowSwitchHaptic = UISelectionFeedbackGenerator()

    private struct WindowScrubState: Equatable {
        let offsetInWindow: Int
        var currentY: CGFloat
    }

    var body: some View {
        let isWindowScrubbing = scrubState != nil
        GeometryReader { proxy in
            let layout = Self.layout(frameCount: frameCount, currentIndex: currentIndex, height: proxy.size.height)
            let windowCount = Self.windowCount(frameCount: frameCount, windowSize: layout.windowSize)
            FramesCanvas(expansion: holdingForMinimap ? 1 : 0) { context, size, expansion in
                let idleCenterX = Self.horizontalPad + Self.idleDiameter / 2
                let dotOpacity: Double = isWindowScrubbing ? 0.35 : 1.0

                for index in layout.visible {
                    let stickY = Self.stickY(index: index, windowSize: layout.windowSize)
                    let isCurrent = index == currentIndex
                    let style = stickStyle?(index)
                    let requestedScale = style?.scale ?? 1
                    let scale = isCurrent && requestedScale > 1 ? 1 : requestedScale
                    let diameter = (isCurrent ? Self.currentDiameter : Self.idleDiameter) * scale
                    let idleCenterY = stickY + Self.idleDiameter / 2

                    if let markColor = stripeColor?(index) {
                        let markRect = CGRect(
                            x: size.width - Self.markWidth,
                            y: idleCenterY - Self.markHeight / 2,
                            width: Self.markWidth,
                            height: Self.markHeight
                        )
                        context.fill(Path(markRect), with: .color(markColor))
                    }

                    let rect = CGRect(
                        x: idleCenterX - diameter / 2,
                        y: idleCenterY - diameter / 2,
                        width: diameter,
                        height: diameter
                    )
                    let color: Color
                    if let tint = style?.color {
                        color = tint
                    } else {
                        color = isCurrent ? Self.currentColor : Self.idleColor
                    }
                    context.fill(
                        Path(ellipseIn: rect),
                        with: .color(color.opacity(dotOpacity))
                    )
                    let strokeWidth: CGFloat = 1
                    let innerRect = rect.insetBy(dx: strokeWidth / 2, dy: strokeWidth / 2)
                    if innerRect.width > 0, innerRect.height > 0 {
                        context.stroke(
                            Path(ellipseIn: innerRect),
                            with: .color(.black.opacity(dotOpacity)),
                            lineWidth: strokeWidth
                        )
                    }
                }

                if windowCount > 1 {
                    drawMinimap(
                        context: &context,
                        size: size,
                        layout: layout,
                        windowCount: windowCount,
                        expansion: isWindowScrubbing ? 1 : expansion
                    )
                }

                let firstVisible = layout.visible.first ?? 0
                let lastVisible = layout.visible.last ?? 0
                let primaryFill = showsBackdrop ? Color.white : Color.black
                let secondaryFill = showsBackdrop ? Color.white.opacity(0.85) : Color.black.opacity(0.65)
                let labelBg: Color? = showsBackdrop
                    ? Color.black.opacity(0.38)
                    : (windowCount > 1 ? Color(white: 0.96).opacity(0.92) : nil)
                let minimapCenterX: CGFloat = Self.minimapCenterX

                if !isWindowScrubbing {
                    Self.drawLabel(
                        "\(currentIndex + 1)",
                        font: .system(size: 14, weight: .bold),
                        fill: primaryFill,
                        background: labelBg,
                        at: CGPoint(x: windowCount > 1 ? minimapCenterX : 5, y: size.height / 2),
                        anchor: windowCount > 1 ? .center : .leading,
                        bounds: size,
                        in: &context
                    )
                    Self.drawLabel(
                        "\(firstVisible + 1)",
                        font: .system(size: 10),
                        fill: secondaryFill,
                        background: labelBg,
                        at: CGPoint(x: windowCount > 1 ? minimapCenterX : 10, y: 10),
                        anchor: UnitPoint(x: windowCount > 1 ? 0.5 : 0, y: 1),
                        bounds: size,
                        in: &context
                    )
                    Self.drawLabel(
                        "\(lastVisible + 1)",
                        font: .system(size: 10),
                        fill: secondaryFill,
                        background: labelBg,
                        at: CGPoint(x: windowCount > 1 ? minimapCenterX : 10, y: size.height - 10),
                        anchor: UnitPoint(x: windowCount > 1 ? 0.5 : 0, y: 0),
                        bounds: size,
                        in: &context
                    )
                }
            }
            .overlay(alignment: .topLeading) {
                if let scrub = scrubState, windowCount > 1 {
                    GeometryReader { _ in
                        WindowScrubCallout(
                            visible: layout.visible,
                            frameCount: frameCount
                        )
                        .fixedSize()
                        .position(
                            x: -54,
                            y: min(max(scrub.currentY, 22), max(proxy.size.height - 22, 22))
                        )
                    }
                    .allowsHitTesting(false)
                }
            }
            .overlay {
                FramesBarTouchOverlay(
                    canEnterWindowScrub: windowCount > 1,
                    onSelectY: { selectNearest(atY: $0, height: proxy.size.height) },
                    onDoubleTap: onDoubleTap,
                    onPreview: { active in
                        let duration = Self.windowScrubHoldDuration - Self.windowScrubPreviewDelay
                        withAnimation(active ? .linear(duration: duration) : .easeOut(duration: 0.12)) {
                            holdingForMinimap = active
                        }
                    },
                    onBeginWindowScrub: { y in
                        beginWindowScrub(atY: y, height: proxy.size.height)
                    },
                    onUpdateWindowScrub: { y in
                        updateWindowScrub(atY: y, height: proxy.size.height)
                    },
                    onEndWindowScrub: {
                        scrubState = nil
                    }
                )
            }
            .overlay {
                FrameInsertFlash(
                    token: flashToken,
                    currentIndex: currentIndex,
                    windowSize: Self.windowSize(height: proxy.size.height)
                )
            }
            .onChange(of: proxy.size.height, initial: true) { _, height in
                pageWindow?.size = Self.windowSize(height: height)
                let size = max(Self.windowSize(height: height), 1)
                let count = Self.windowCount(frameCount: frameCount, windowSize: size)
                lastKnownWindow = count > 1 ? min(max(currentIndex / size, 0), count - 1) : nil
            }
            .onChange(of: currentIndex) { _, newIndex in
                let size = max(layout.windowSize, 1)
                guard windowCount > 1 else {
                    lastKnownWindow = nil
                    return
                }
                let newWindow = min(max(newIndex / size, 0), windowCount - 1)
                if let prevWindow = lastKnownWindow, prevWindow != newWindow {
                    Self.windowSwitchHaptic.selectionChanged()
                    Self.windowSwitchHaptic.prepare()
                }
                lastKnownWindow = newWindow
            }
            .onChange(of: frameCount) { _, newCount in
                let size = max(layout.windowSize, 1)
                let count = Self.windowCount(frameCount: newCount, windowSize: size)
                lastKnownWindow = count > 1 ? min(max(currentIndex / size, 0), count - 1) : nil
            }
        }
        .frame(width: Self.barWidth)
        .background(Color.clear)
    }

    private struct FramesCanvas: View, Animatable {
        var expansion: CGFloat
        let draw: (inout GraphicsContext, CGSize, CGFloat) -> Void

        var animatableData: CGFloat {
            get { expansion }
            set { expansion = newValue }
        }

        var body: some View {
            Canvas { context, size in
                draw(&context, size, expansion)
            }
        }
    }

    private func drawMinimap(
        context: inout GraphicsContext,
        size: CGSize,
        layout: (windowSize: Int, visible: Range<Int>),
        windowCount: Int,
        expansion: CGFloat
    ) {
        let trackTop = Self.minimapVerticalInset
        let trackHeight = max(size.height - 2 * Self.minimapVerticalInset, 1)
        let trackWidth = Self.minimapIdleWidth + (Self.minimapScrubWidth - Self.minimapIdleWidth) * expansion
        let trackX: CGFloat = Self.minimapCenterX - trackWidth / 2
        let trackRect = CGRect(x: trackX, y: trackTop, width: trackWidth, height: trackHeight)
        let trackPath = Path(trackRect)

        context.fill(
            trackPath,
            with: .color(Color.black.opacity(0.24 + 0.28 * Double(expansion)))
        )

        let windowSlotH = trackHeight / CGFloat(windowCount)
        let totalSlots = max(windowCount * layout.windowSize, 1)

        if scrubState != nil, frameCount >= 1 {
            var spanContext = context
            spanContext.clip(to: trackPath)
            let bandH = max(trackHeight / CGFloat(totalSlots), 1)
            for idx in 0..<frameCount {
                guard let tint = stickStyle?(idx).color else { continue }
                let y = trackTop + (CGFloat(idx) / CGFloat(totalSlots)) * trackHeight
                let bandRect = CGRect(x: trackX, y: y, width: trackWidth, height: ceil(bandH))
                spanContext.fill(Path(bandRect), with: .color(tint.opacity(0.85)))
            }

            for w in 1..<windowCount {
                let y = trackTop + CGFloat(w) * windowSlotH
                let tickRect = CGRect(x: trackX, y: y - 0.5, width: trackWidth, height: 1)
                spanContext.fill(Path(tickRect), with: .color(Color.white.opacity(0.45)))
            }
        }

        let currentWindow = min(max(currentIndex / max(layout.windowSize, 1), 0), windowCount - 1)
        let thumbY = trackTop + CGFloat(currentWindow) * windowSlotH
        let thumbRect = CGRect(x: trackX, y: thumbY, width: trackWidth, height: windowSlotH)
        let thumbPath = Path(thumbRect)

        context.fill(
            thumbPath,
            with: .color(Self.currentColor.opacity(0.85 + 0.15 * Double(expansion)))
        )
    }

    private func selectNearest(atY y: CGFloat, height: CGFloat) {
        let layout = Self.layout(frameCount: frameCount, currentIndex: currentIndex, height: height)
        if let nearest = Self.nearestIndex(atY: y, visible: layout.visible, windowSize: layout.windowSize) {
            currentIndex = nearest
        }
    }

    private func beginWindowScrub(atY y: CGFloat, height: CGFloat) {
        let layout = Self.layout(frameCount: frameCount, currentIndex: currentIndex, height: height)
        let windowCount = Self.windowCount(frameCount: frameCount, windowSize: layout.windowSize)
        guard windowCount > 1 else { return }
        let offsetInWindow = currentIndex % layout.windowSize
        scrubState = WindowScrubState(offsetInWindow: offsetInWindow, currentY: y)
        let targetWindow = Self.scrubbedWindowIndex(atY: y, windowCount: windowCount, height: height)
        lastKnownWindow = targetWindow
        let targetFrame = min(targetWindow * layout.windowSize + offsetInWindow, frameCount - 1)
        if currentIndex != targetFrame {
            currentIndex = targetFrame
        }
    }

    private func updateWindowScrub(atY y: CGFloat, height: CGFloat) {
        guard var scrub = scrubState else { return }
        scrub.currentY = y
        scrubState = scrub

        let layout = Self.layout(frameCount: frameCount, currentIndex: currentIndex, height: height)
        let windowCount = Self.windowCount(frameCount: frameCount, windowSize: layout.windowSize)
        guard windowCount > 1 else { return }

        let targetWindow = Self.scrubbedWindowIndex(
            atY: y,
            windowCount: windowCount,
            height: height
        )
        let targetFrame = min(targetWindow * layout.windowSize + scrub.offsetInWindow, frameCount - 1)
        if currentIndex != targetFrame {
            currentIndex = targetFrame
        }
    }

    private static func drawLabel(
        _ string: String,
        font: Font,
        fill: Color,
        background: Color?,
        at point: CGPoint,
        anchor: UnitPoint,
        bounds: CGSize,
        in context: inout GraphicsContext
    ) {
        let resolved = context.resolve(Text(string).font(font).foregroundColor(fill))
        let textSize = resolved.measure(in: CGSize(width: 200, height: 100))
        let padX: CGFloat = 4
        let padY: CGFloat = 2
        let pillW = max(textSize.width + padX * 2, textSize.height + padY * 2)
        let pillH = textSize.height + padY * 2

        let rawOrigin = CGPoint(
            x: point.x - anchor.x * textSize.width,
            y: point.y - anchor.y * textSize.height
        )
        let rawCenter = CGPoint(
            x: rawOrigin.x + textSize.width / 2,
            y: rawOrigin.y + textSize.height / 2
        )
        let clampedCenter = CGPoint(
            x: min(max(rawCenter.x, pillW / 2), max(bounds.width - pillW / 2, pillW / 2)),
            y: min(max(rawCenter.y, pillH / 2), max(bounds.height - pillH / 2, pillH / 2))
        )
        let adjustedPoint = CGPoint(
            x: point.x + (clampedCenter.x - rawCenter.x),
            y: point.y + (clampedCenter.y - rawCenter.y)
        )

        if let background {
            let pillRect = CGRect(
                x: clampedCenter.x - pillW / 2,
                y: clampedCenter.y - pillH / 2,
                width: pillW,
                height: pillH
            )
            context.fill(
                Path(pillRect),
                with: .color(background)
            )
        }
        context.draw(resolved, at: adjustedPoint, anchor: anchor)
    }

    static var horizontalPad: CGFloat {
        dotCenterX - idleDiameter / 2
    }

    static func windowSize(height: CGFloat) -> Int {
        max(Int((height - 2 * verticalPad) / framesDistance), 1)
    }

    static func windowCount(frameCount: Int, windowSize: Int) -> Int {
        guard frameCount >= 1 else { return 0 }
        let windowSize = max(windowSize, 1)
        return (frameCount + windowSize - 1) / windowSize
    }

    /// Direct 1:1 mapping onto the minimap track so each window slot matches
    /// its drawn band in `drawMinimap` and the thumb tracks the finger directly.
    static func scrubbedWindowIndex(
        atY y: CGFloat,
        windowCount: Int,
        height: CGFloat
    ) -> Int {
        guard windowCount > 1 else { return 0 }
        let trackTop = minimapVerticalInset
        let trackHeight = max(height - 2 * minimapVerticalInset, 1)
        let windowSlotH = trackHeight / CGFloat(windowCount)
        let rawIndex = Int(floor((y - trackTop) / windowSlotH))
        return min(max(rawIndex, 0), windowCount - 1)
    }

    static func stickY(index: Int, windowSize: Int) -> CGFloat {
        verticalPad + CGFloat(index % windowSize) * framesDistance
    }

    static func nearestIndex(atY y: CGFloat, visible: Range<Int>, windowSize: Int) -> Int? {
        var nearest = -1
        var minDiff = CGFloat.greatestFiniteMagnitude
        for index in visible {
            let centerY = stickY(index: index, windowSize: windowSize) + idleDiameter / 2
            let diff = abs(centerY - y)
            if diff < minDiff {
                minDiff = diff
                nearest = index
            }
        }
        return nearest < 0 ? nil : nearest
    }

    static func nextPage(current: Int, frameCount: Int, windowSize: Int) -> Int {
        let windowSize = max(windowSize, 1)
        guard frameCount >= 1 else {
            return 0
        }
        let current = min(max(current, 0), frameCount - 1)
        let nextStart = (current / windowSize + 1) * windowSize
        if nextStart >= frameCount {
            return frameCount - 1
        }
        return nextStart
    }

    static func prevPage(current: Int, windowSize: Int) -> Int {
        let windowIndex = current / windowSize
        if windowIndex == 0 {
            return 0
        }
        return (windowIndex - 1) * windowSize
    }

    private static func layout(frameCount: Int, currentIndex: Int, height: CGFloat) -> (windowSize: Int, visible: Range<Int>) {
        // The bound index can momentarily outrun a shrinking frame count during edits.
        guard frameCount >= 1 else {
            return (1, 0..<0)
        }
        let currentIndex = min(max(currentIndex, 0), frameCount - 1)
        let windowSize = windowSize(height: height)
        let windowStart = (currentIndex / windowSize) * windowSize
        let windowEnd = min(windowStart + windowSize, frameCount)
        return (windowSize, windowStart..<windowEnd)
    }
}

/// Android `SeekFramesBar.WINDOW_SIZE` after `onLayout`. Buttons read this at press time.
final class SeekFramesPageWindow {
    var size = 1
}

/// Android `ScreenFlash.TYPE.BLUE` at the active seek-bar dot after a new frame.
private struct FrameInsertFlash: View {
    let token: Int
    let currentIndex: Int
    let windowSize: Int

    @State private var progress: CGFloat = 1
    @State private var active = false

    var body: some View {
        let center = CGPoint(
            x: SeekFramesBar.horizontalPad + SeekFramesBar.idleDiameter / 2,
            y: SeekFramesBar.stickY(index: currentIndex, windowSize: windowSize)
                + SeekFramesBar.idleDiameter / 2
        )
        Circle()
            .stroke(Color(red: 0x91 / 255, green: 0xcb / 255, blue: 1), lineWidth: 2.5)
            .frame(width: diameter, height: diameter)
            .opacity(active ? Double(progress) : 0)
            .position(center)
            .allowsHitTesting(false)
            .animation(nil, value: currentIndex)
            .onChange(of: token) { _, newToken in
                if newToken <= 0 {
                    return
                }
                active = true
                progress = 0
                withAnimation(.easeIn(duration: 0.5)) {
                    progress = 1
                } completion: {
                    active = false
                }
            }
    }

    private var diameter: CGFloat {
        36 - 28 * progress
    }
}

private struct WindowScrubCallout: View {
    let visible: Range<Int>
    let frameCount: Int

    var body: some View {
        let first = (visible.first ?? 0) + 1
        let last = (visible.last ?? 0) + 1
        Text("\(first)–\(last) / \(frameCount)")
            .font(.system(size: 13, weight: .bold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Rectangle()
                    .fill(Color.black.opacity(0.84))
                    .overlay(
                        Rectangle()
                            .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                    )
            )
    }
}

private struct FramesBarTouchOverlay: UIViewRepresentable {
    var canEnterWindowScrub: Bool
    var onSelectY: (CGFloat) -> Void
    var onDoubleTap: () -> Void
    var onPreview: (Bool) -> Void
    var onBeginWindowScrub: (CGFloat) -> Void
    var onUpdateWindowScrub: (CGFloat) -> Void
    var onEndWindowScrub: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = false
        let press = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePress))
        press.minimumPressDuration = 0
        press.allowableMovement = .greatestFiniteMagnitude
        press.cancelsTouchesInView = false
        view.addGestureRecognizer(press)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.canEnterWindowScrub = canEnterWindowScrub
        context.coordinator.onSelectY = onSelectY
        context.coordinator.onDoubleTap = onDoubleTap
        context.coordinator.onPreview = onPreview
        context.coordinator.onBeginWindowScrub = onBeginWindowScrub
        context.coordinator.onUpdateWindowScrub = onUpdateWindowScrub
        context.coordinator.onEndWindowScrub = onEndWindowScrub
    }

    final class Coordinator: NSObject {
        var canEnterWindowScrub = false
        var onSelectY: (CGFloat) -> Void = { _ in }
        var onDoubleTap: () -> Void = {}
        var onPreview: (Bool) -> Void = { _ in }
        var onBeginWindowScrub: (CGFloat) -> Void = { _ in }
        var onUpdateWindowScrub: (CGFloat) -> Void = { _ in }
        var onEndWindowScrub: () -> Void = {}

        private var startY: CGFloat = 0
        private var currentY: CGFloat = 0
        private var lastTapTime: TimeInterval = 0
        private var holdTimer: DispatchSourceTimer?
        private var isWindowScrubbing = false

        private let entryHaptic = UIImpactFeedbackGenerator(style: .heavy)
        private let exitHaptic = UIImpactFeedbackGenerator(style: .light)

        @objc func handlePress(_ gesture: UILongPressGestureRecognizer) {
            let y = gesture.location(in: gesture.view).y
            currentY = y
            switch gesture.state {
            case .began:
                startY = y
                isWindowScrubbing = false
                onSelectY(y)
                scheduleHoldTimerIfEligible()
            case .changed:
                if isWindowScrubbing {
                    onUpdateWindowScrub(y)
                } else {
                    if abs(y - startY) >= SeekFramesBar.windowScrubHoldSlop {
                        cancelHoldTimer()
                    }
                    onSelectY(y)
                }
            case .ended:
                cancelHoldTimer()
                if isWindowScrubbing {
                    isWindowScrubbing = false
                    lastTapTime = 0
                    exitHaptic.impactOccurred(intensity: 0.6)
                    onEndWindowScrub()
                } else {
                    let now = CACurrentMediaTime()
                    if abs(y - startY) < 12, now - lastTapTime < 0.35 {
                        lastTapTime = 0
                        onDoubleTap()
                    } else if abs(y - startY) < 12 {
                        lastTapTime = now
                    } else {
                        lastTapTime = 0
                    }
                }
            default:
                cancelHoldTimer()
                if isWindowScrubbing {
                    isWindowScrubbing = false
                    onEndWindowScrub()
                }
                lastTapTime = 0
            }
        }

        private func scheduleHoldTimerIfEligible() {
            cancelHoldTimer()
            guard canEnterWindowScrub else { return }
            entryHaptic.prepare()
            SeekFramesBar.windowSwitchHaptic.prepare()
            exitHaptic.prepare()

            let start = DispatchTime.now()
            let deadline = start + SeekFramesBar.windowScrubHoldDuration
            let timer = DispatchSource.makeTimerSource(queue: .main)
            let preview = FeatureFlags.frameNavigationHints
            timer.schedule(deadline: preview ? start + SeekFramesBar.windowScrubPreviewDelay : deadline)
            timer.setEventHandler { [weak self] in
                guard let self, let timer = self.holdTimer else { return }
                guard self.canEnterWindowScrub,
                      abs(self.currentY - self.startY) < SeekFramesBar.windowScrubHoldSlop else {
                    self.cancelHoldTimer()
                    return
                }
                if preview && DispatchTime.now() < deadline {
                    self.onPreview(true)
                    timer.schedule(deadline: deadline)
                    return
                }
                timer.cancel()
                self.holdTimer = nil
                self.isWindowScrubbing = true
                self.lastTapTime = 0
                self.entryHaptic.impactOccurred(intensity: 0.9)
                SeekFramesBar.windowSwitchHaptic.prepare()
                self.onBeginWindowScrub(self.currentY)
            }
            holdTimer = timer
            timer.resume()
        }

        private func cancelHoldTimer() {
            guard holdTimer != nil || isWindowScrubbing else { return }
            holdTimer?.cancel()
            holdTimer = nil
            if FeatureFlags.frameNavigationHints { onPreview(false) }
        }
    }
}

#Preview {
    StatefulPreview()
}

private struct StatefulPreview: View {
    @State private var currentIndex = 0

    var body: some View {
        SeekFramesBar(frameCount: 100, currentIndex: $currentIndex)
            .frame(maxHeight: .infinity)
            .background(Color(white: 0.92))
    }
}
