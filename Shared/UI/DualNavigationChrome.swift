import SwiftUI
import UIKit

struct DualNavigationChrome: View {
    let frameCount: Int
    @Binding var currentIndex: Int
    @Binding var range: ClosedRange<Int>
    @Binding var mode: DualNavigation.Mode
    /// The editor saves the state reached by Next/Previous, not just the frame cursor.
    var onFrameChanged: (() -> Void)? = nil
    /// Android `MainEditor.onNextFramePressed` when `isEnd()` — clone the last frame.
    var onNextAtEnd: (() -> Void)? = nil
    /// Android `copyTouchHeldStructureToFrameIfNoConflicts` after a next/prev tap.
    var onHoldCopy: ((_ sourceIndex: Int, _ destIndex: Int) -> Void)? = nil
    var flashToken: Int = 0
    var stickStyle: ((Int) -> (color: Color?, scale: CGFloat))? = nil
    var stripeColor: ((Int) -> Color?)? = nil
    var rangeTickColor: ((Int) -> Color)? = nil
    var showsBackdrop: Bool = false
    /// Android tutorial `MainEditor.onNextFramePressed` → `InEditor.onNextFrame`: Next moved onto an existing frame.
    var onNextAdvanced: (() -> Void)? = nil
    /// Tutorial hint hole on the Next button.
    var spotlightsNext: Bool = false
    /// Android `FullscreenHint` hole tap → `performClick`: each bump presses Next.
    var nextPressToken: Int = 0

    #if DEBUG
    @Environment(RangeCoach.self) private var rangeCoach: RangeCoach?
    #endif
    @State private var pageWindow = SeekFramesPageWindow()

    var body: some View {
        Group {
            switch mode {
            case .frames:
                framesColumn
                #if DEBUG
                    .overlay(alignment: .trailing) {
                        if rangeCoach?.step == .preview, frameCount >= 3 {
                            GhostRangePreview(frameCount: frameCount, index: currentIndex)
                                .padding(.vertical, 24)
                                .padding(.trailing, 16)
                                .paddingBottomSafeArea()
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                #endif
            case .range:
                VerticalRangeBar(
                    frameCount: frameCount,
                    currentIndex: $currentIndex,
                    range: $range,
                    tickColorForFrame: rangeTickColor,
                    onDoubleTap: enterFrames
                )
                #if DEBUG
                .onChange(of: range) { _, selection in
                    if rangeCoach?.step == .drag, selection.count > 1 {
                        rangeCoach?.step = .insert
                    }
                }
                #endif
                .padding(.top, 24)
                .padding(.bottom, 24)
                .padding(.trailing, 16)
                .frame(maxHeight: .infinity)
                .paddingBottomSafeArea()
            }
        }
        .paddingTrailingIsland()
        .onChange(of: nextPressToken) { _, _ in
            next()
        }
    }

    private var framesColumn: some View {
        VStack(spacing: 0) {
            navButton(idle: Self.prevIdle, pressed: Self.prevPressed, identifier: "frame_prev") {
                let source = currentIndex
                currentIndex = max(0, currentIndex - 1)
                if currentIndex != source {
                    onHoldCopy?(source, currentIndex)
                    onFrameChanged?()
                }
            } longPress: {
                currentIndex = SeekFramesBar.prevPage(
                    current: currentIndex,
                    windowSize: pageWindow.size
                )
            }

            SeekFramesBar(
                frameCount: frameCount,
                currentIndex: $currentIndex,
                onDoubleTap: enterRange,
                flashToken: flashToken,
                pageWindow: pageWindow,
                stickStyle: stickStyle,
                stripeColor: stripeColor,
                showsBackdrop: showsBackdrop
            )
            .frame(maxHeight: .infinity)
            #if DEBUG
            .opacity(rangeCoach?.step == .preview ? 0.12 : 1)
            .overlay {
                if let rangeCoach, rangeCoach.step.isDemo, rangeCoach.step != .preview {
                    RangeTapHint(step: rangeCoach.step, index: currentIndex)
                        .allowsHitTesting(false)
                }
            }
            #endif

            navButton(idle: Self.nextIdle, pressed: Self.nextPressed, identifier: "frame_next", tap: next) {
                currentIndex = SeekFramesBar.nextPage(
                    current: currentIndex,
                    frameCount: frameCount,
                    windowSize: pageWindow.size
                )
            }
            .tutorialHole(spotlightsNext)
        }
        .frame(width: SeekFramesBar.barWidth)
        .background(Color.clear)
    }

    private func next() {
        let source = currentIndex
        if currentIndex >= frameCount - 1 {
            onNextAtEnd?()
            if currentIndex != source {
                onHoldCopy?(source, currentIndex)
                onFrameChanged?()
            }
            return
        }
        currentIndex += 1
        onHoldCopy?(source, currentIndex)
        onFrameChanged?()
        onNextAdvanced?()
    }

    private func enterRange() {
        range = DualNavigation.defaultRange(current: currentIndex, frameCount: frameCount)
        mode = .range
        #if DEBUG
        if rangeCoach?.step.isDemo == true { rangeCoach?.step = .drag }
        #endif
    }

    private func enterFrames() {
        #if DEBUG
        rangeCoach?.step = .idle
        #endif
        mode = .frames
    }

    private func navButton(idle: CGImage, pressed: CGImage, tap: @escaping () -> Void, longPress: @escaping () -> Void) -> some View {
        FrameNavButton(idle: idle, pressed: pressed, tap: tap, longPress: longPress)
    }

    private func navButton(idle: CGImage, pressed: CGImage, identifier: String, tap: @escaping () -> Void, longPress: @escaping () -> Void) -> some View {
        FrameNavButton(idle: idle, pressed: pressed, identifier: identifier, tap: tap, longPress: longPress)
    }

    private static let prevIdle = chromeImage("main_prev_frame_np")
    private static let prevPressed = chromeImage("main_prev_frame_pr")
    private static let nextIdle = chromeImage("main_next_frame_np")
    private static let nextPressed = chromeImage("main_next_frame_pr")

    private static func chromeImage(_ name: String) -> CGImage {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "chrome")
            ?? Bundle.main.url(forResource: name, withExtension: "png")
        else {
            // bundled resource: a failure here ships broken, fires on first debug run
            fatalError("DualNavigationChrome missing chrome/\(name).png")
        }
        do {
            let data = try Data(contentsOf: url)
            return PNGImage.cgImage(from: data, name: "chrome/\(name).png")
        } catch {
            // bundled resource: a failure here ships broken, fires on first debug run
            fatalError("DualNavigationChrome could not read \(url.path): \(error)")
        }
    }
}

private struct FrameNavButton: View {
    let idle: CGImage
    let pressed: CGImage
    var identifier: String? = nil
    var tap: () -> Void
    var longPress: () -> Void

    var body: some View {
        FrameNavUIButton(idle: idle, pressed: pressed, identifier: identifier, tap: tap, longPress: longPress)
            .frame(width: Self.artwork + 16, height: Self.artwork + 16)
            .clipped()
            .accessibilityAddTraits(.isButton)
    }

    static let artwork = SeekFramesBar.barWidth / 1.5
}

/// Landscape Dynamic Island is a side inset. Callers ignore the horizontal safe area, so pad from the window inset.
extension View {
    func paddingTrailingIsland() -> some View {
        modifier(TrailingIslandPad())
    }

    func paddingLeadingIsland(background: Color? = nil) -> some View {
        modifier(LeadingIslandPad(background: background))
    }

    /// Callers ignore the horizontal/bottom safe area, so the home indicator or
    /// an iPad bottom bar would sit on top of the content. Pad by the window inset.
    func paddingBottomSafeArea(extra: CGFloat = 0) -> some View {
        modifier(BottomSafeAreaPad(extra: extra))
    }
}

private struct TrailingIslandPad: ViewModifier {
    @State private var trailingInset: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .padding(.trailing, trailingInset)
            .background {
                IslandInsetProbe(edge: .trailing) { inset in
                    if inset != trailingInset {
                        trailingInset = inset
                    }
                }
                .allowsHitTesting(false)
            }
    }
}

private struct LeadingIslandPad: ViewModifier {
    var background: Color?
    @State private var leadingInset: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .padding(.leading, leadingInset)
            .background {
                ZStack {
                    if let background {
                        background.ignoresSafeArea()
                    }
                    IslandInsetProbe(edge: .leading) { inset in
                        if inset != leadingInset {
                            leadingInset = inset
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
    }
}

/// Bottom gap above the home indicator / iPad bottom bar. The screen ignores the
/// bottom safe area so its canvas reaches the edge, but the chip row must not.
private struct BottomSafeAreaPad: ViewModifier {
    var extra: CGFloat = 0
    @State private var inset: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .padding(.bottom, max(inset, extra))
            .background {
                IslandInsetProbe(edge: .bottom) { value in
                    if value != inset {
                        inset = value
                    }
                }
                .allowsHitTesting(false)
            }
    }
}

/// Window side inset. A SwiftUI safe-area read is 0 once an ancestor ignores the horizontal edges.
private struct IslandInsetProbe: UIViewRepresentable {
    var edge: Edge.Set
    var onChange: (CGFloat) -> Void

    func makeUIView(context: Context) -> Probe {
        let view = Probe()
        view.isUserInteractionEnabled = false
        view.edge = edge
        view.onChange = onChange
        return view
    }

    func updateUIView(_ uiView: Probe, context: Context) {
        uiView.edge = edge
        uiView.onChange = onChange
        uiView.report()
    }

    final class Probe: UIView {
        var edge: Edge.Set = .trailing
        var onChange: ((CGFloat) -> Void)?
        private var last: CGFloat?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            report()
        }

        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            report()
        }

        func report() {
            guard let window else { return }
            let inset: CGFloat
            if edge == .bottom {
                inset = window.safeAreaInsets.bottom
            } else {
                let ltr = UIView.userInterfaceLayoutDirection(for: semanticContentAttribute) == .leftToRight
                let trailing = ltr ? window.safeAreaInsets.right : window.safeAreaInsets.left
                let leading = ltr ? window.safeAreaInsets.left : window.safeAreaInsets.right
                inset = edge == .trailing ? trailing : leading
            }
            guard inset != last else { return }
            last = inset
            DispatchQueue.main.async { [weak self] in
                self?.onChange?(inset)
            }
        }
    }
}

/// Android `ImageButton` next/prev: click and long-click must not share a SwiftUI gesture.
private struct FrameNavUIButton: UIViewRepresentable {
    let idle: CGImage
    let pressed: CGImage
    var identifier: String? = nil
    var tap: () -> Void
    var longPress: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> UIButton {
        let button = UIButton(type: .custom)
        button.adjustsImageWhenHighlighted = false
        button.clipsToBounds = true
        button.imageView?.contentMode = .scaleAspectFit
        button.contentHorizontalAlignment = .center
        button.contentVerticalAlignment = .center
        button.addTarget(context.coordinator, action: #selector(Coordinator.tapped), for: .touchUpInside)
        let hold = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.held(_:)))
        hold.minimumPressDuration = 0.35
        hold.cancelsTouchesInView = true
        button.addGestureRecognizer(hold)
        context.coordinator.haptic.prepare()
        apply(button, context: context)
        button.accessibilityIdentifier = identifier
        button.isAccessibilityElement = true
        return button
    }

    func updateUIView(_ button: UIButton, context: Context) {
        apply(button, context: context)
        button.accessibilityIdentifier = identifier
    }

    private func apply(_ button: UIButton, context: Context) {
        context.coordinator.tap = tap
        context.coordinator.longPress = longPress
        let side = FrameNavButton.artwork
        let idleImage = UIImage(cgImage: idle, scale: CGFloat(idle.width) / side, orientation: .up)
        let pressedImage = UIImage(cgImage: pressed, scale: CGFloat(pressed.width) / side, orientation: .up)
        button.setImage(idleImage, for: .normal)
        button.setImage(pressedImage, for: .highlighted)
        button.setImage(pressedImage, for: [.highlighted, .focused])
    }

    final class Coordinator: NSObject {
        var tap: () -> Void = {}
        var longPress: () -> Void = {}
        let haptic = UIImpactFeedbackGenerator(style: .medium)
        /// Swallow `touchUpInside` for this press only. Clear on the next turn so a same-press
        /// tap cannot clone the last frame after a last-page jump; `cancelsTouchesInView` may
        /// also drop tracking so that event never comes.
        private var consumedByHold = false

        @objc func tapped() {
            if consumedByHold {
                consumedByHold = false
                return
            }
            tap()
        }

        @objc func held(_ gesture: UILongPressGestureRecognizer) {
            switch gesture.state {
            case .began:
                consumedByHold = true
                haptic.impactOccurred(intensity: 0.85)
                longPress()
            case .ended, .cancelled, .failed:
                DispatchQueue.main.async { [weak self] in
                    self?.consumedByHold = false
                }
            default:
                break
            }
        }
    }
}
