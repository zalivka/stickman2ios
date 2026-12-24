import SwiftUI

struct CameraAnimatorScreen: View {
    @Binding var scene: StickmanScene
    var assets: UnitAssets
    var backgrounds: BackgroundAssets

    @State private var navMode: DualNavigation.Mode = .frames
    @State private var range: ClosedRange<Int>
    @State private var showingPreview = false
    @State private var showingEffects = false
    @State private var showingTweenRange = false
    @State private var showingTweenEasing = false
    @State private var tweenDraftRange: ClosedRange<Int> = 0...0
    @State private var tweenDraftChannel: TweenChannel = .both
    @State private var tweenApplyRange: ClosedRange<Int>?
    @State private var toast = ""
    @State private var cameraHold = CameraHold()
    @State private var trailingChromeOverlapped = false
    @StateObject private var undo = SceneUndo()

    init(scene: Binding<StickmanScene>, assets: UnitAssets, backgrounds: BackgroundAssets) {
        if scene.wrappedValue.frames.isEmpty {
            assertionFailure("CameraAnimatorScreen has no frames")
        }
        _scene = scene
        self.assets = assets
        self.backgrounds = backgrounds
        _range = State(
            initialValue: DualNavigation.defaultRange(
                current: scene.wrappedValue.currentIndex,
                frameCount: scene.wrappedValue.frames.count
            )
        )
        _tweenDraftRange = State(
            initialValue: RangePicker.suggestedTweenRange(
                current: scene.wrappedValue.currentIndex,
                frameCount: scene.wrappedValue.frames.count
            )
        )
    }

    var body: some View {
        ZStack(alignment: .leading) {
            HStack(spacing: 0) {
                MainPanel(
                    onPlay: { showingPreview = true },
                    playEnabled: scene.frames.count >= 2,
                    onCameraEffects: { showingEffects.toggle() },
                    cameraEffectsActivated: showingEffects,
                    onUndo: performUndo,
                    undoEnabled: undo.canUndo,
                    onReset: resetCamera,
                    onTween: openTweenRange,
                    tweenEnabled: scene.frames.count >= 2
                )
                if showingEffects {
                    CameraEffectPanel(
                        effect: scene.currentFrameOrNil?.cameraEffect ?? .none,
                        locked: !canMutateCameraColor,
                        onSelectKind: selectEffectKind,
                        onSelectColor: selectEffectColor,
                        onPickCustomColor: pickCustomColor
                    )
                }
                SkeletonCanvas(
                    unit: (scene.currentFrameOrNil?.units.isEmpty == false) ? unitBinding : nil,
                    frameUnits: scene.currentFrameOrNil?.units ?? [],
                    assets: assets,
                    backgrounds: backgrounds,
                    bgName: scene.currentFrameOrNil?.bgName,
                    bgMove: scene.currentFrameOrNil?.bgMove ?? .identity,
                    backgroundEffect: scene.currentFrameOrNil?.backgroundEffect ?? .none,
                    cameraMove: scene.currentFrameOrNil?.cameraMove ?? .identity,
                    cameraEffect: scene.currentFrameOrNil?.cameraEffect ?? .none,
                    sceneWidth: scene.width,
                    sceneHeight: scene.height,
                    currentIndex: scene.currentIndex,
                    mode: .camera,
                    showSkeleton: false,
                    onPrepareUndo: prepareCameraUndo,
                    onLockedEdit: { showToast("Locked") },
                    onCameraChange: applyCamera,
                    canMutateCamera: canMutateCamera,
                    onCameraTouchCount: noteCameraFingers,
                    onTrailingChromeOverlapChange: { trailingChromeOverlapped = $0 }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(SkeletonCanvas.pane)
                .overlay(alignment: .bottom) {
                    if showingEffects,
                       let currentEffect = scene.currentFrameOrNil?.cameraEffect,
                       currentEffect.kind != .none {
                        CameraEffectPowerBar(
                            effect: currentEffect,
                            locked: !canMutateCameraColor,
                            onPowerDragBegan: prepareCameraUndo,
                            onPowerChanged: updateEffectPower,
                            onPowerEnded: { noteCameraFingers(0) }
                        )
                        .padding(.leading, 12)
                        .padding(.trailing, SeekFramesBar.barWidth + 12)
                        .padding(.bottom, 10)
                        .paddingBottomSafeArea()
                    }
                }
            }
        }
        .overlay(alignment: .trailing) {
            DualNavigationChrome(
                frameCount: scene.frames.count,
                currentIndex: currentIndexBinding,
                range: $range,
                mode: $navMode,
                onNextAtEnd: {
                    do {
                        try scene.addFrame()
                    } catch {
                        bail(error)
                    }
                },
                stickStyle: tweenStickStyle,
                showsBackdrop: trailingChromeOverlapped
            )
        }
        .overlay(alignment: .top) {
            if navMode == .frames, let chip = currentCameraSpan {
                HStack(spacing: 0) {
                    Button {
                        openTweenEasing(for: chip)
                    } label: {
                        Text(cameraChipTitle(chip))
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .frame(minHeight: 40)
                    }
                    .background(chip.easingType.chipColor)
                    Button {
                        deleteCurrentTween()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                    }
                    .background(Color(red: 0x1a / 255, green: 0x1a / 255, blue: 0x1a / 255))
                }
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .padding(.top, 10)
                .frame(maxWidth: .infinity)
                .padding(.leading, MainPanel.width + (showingEffects ? CameraEffectPanel.width : 0) + 60)
                .padding(.trailing, SeekFramesBar.barWidth)
                .paddingLeadingIsland()
                .paddingTrailingIsland()
            }
        }
        .ignoresSafeArea(edges: [.horizontal, .bottom])
        .modifier(StatusBarClearance())
        .overlay(alignment: .topLeading) {
            FullscreenBackButton(
                extraLeading: showingEffects ? CameraEffectPanel.width : 0
            )
        }
        .overlay {
            if !toast.isEmpty {
                Text(toast)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(Color.black.opacity(0.78))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .padding(.bottom, 48)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .analyticsScreen("camera_animator")
        .fullScreenCover(isPresented: $showingPreview) {
            FullscreenPreviewScreen(source: scene, assets: assets, backgrounds: backgrounds)
        }
        .sheet(isPresented: $showingTweenRange) {
            RangePicker(
                title: "Smooth camera movement",
                frameCount: scene.frames.count,
                initialRange: tweenDraftRange,
                showsChannelPicker: true,
                initialChannel: tweenDraftChannel,
                preview: { index in
                    AnyView(
                        RangeFramePreview(
                            scene: scene,
                            index: index,
                            assets: assets,
                            backgrounds: backgrounds
                        )
                    )
                },
                canApplyWithChannel: canApplyTween(range:channel:),
                warningWithChannel: tweenRangeWarning(range:channel:),
                onApplyWithChannel: { next, channel in
                    showingTweenRange = false
                    tweenApplyRange = next
                    tweenDraftChannel = channel
                    showingTweenEasing = true
                }
            )
            .id("\(tweenDraftRange.lowerBound):\(tweenDraftRange.upperBound):\(scene.frames.count)")
        }
        .sheet(isPresented: $showingTweenEasing) {
            let span = tweenEasingInitial
            EasingChoiceSheet(
                initialType: span.type,
                initialStrength: span.strength,
                initialFrequency: span.frequency,
                showsCartwheel: false,
                channel: tweenDraftChannel,
                onApply: applyTweenEasing
            )
        }
    }

    private var canMutateCamera: Bool {
        switch navMode {
        case .frames:
            return !scene.isCameraPoseLocked(frameIndex: scene.currentIndex)
        case .range:
            return !range.contains(where: { scene.isCameraPoseLocked(frameIndex: $0) })
        }
    }

    private var canMutateCameraColor: Bool {
        switch navMode {
        case .frames:
            return !scene.isCameraColorLocked(frameIndex: scene.currentIndex)
        case .range:
            return !range.contains(where: { scene.isCameraColorLocked(frameIndex: $0) })
        }
    }

    private var currentCameraSpan: CameraAutoTweenRange? {
        scene.cameraTweens.findContaining(frameIndex: scene.currentIndex)
    }

    private func cameraChipTitle(_ span: CameraAutoTweenRange) -> String {
        if span.channel == .both {
            return span.easingType.displayName
        }
        return "\(span.easingType.displayName) (\(span.channel.displayName))"
    }

    private func tweenStickStyle(_ index: Int) -> (color: Color?, scale: CGFloat) {
        guard let span = scene.cameraTweens.findContaining(frameIndex: index) else {
            return (nil, 1)
        }
        let scale: CGFloat
        if index == span.fromFrame || index == span.toFrame {
            scale = 1.5
        } else if span.containsInterior(index) {
            scale = 1 / 1.5
        } else {
            scale = 1
        }
        return (span.easingType.chipColor, scale)
    }

    private func applyCamera(_ move: PictureMove) {
        if !canMutateCamera {
            return
        }
        switch navMode {
        case .frames:
            let index = scene.currentIndex
            if index < 0 || index >= scene.frames.count {
                assertionFailure("CameraAnimatorScreen currentIndex \(index) out of \(scene.frames.count)")
                return
            }
            scene.frames[index].cameraMove = move
            scene.retweenCameraEndpoints(frames: [index])
        case .range:
            if range.lowerBound < 0 || range.upperBound >= scene.frames.count {
                assertionFailure("CameraAnimatorScreen range \(range) out of \(scene.frames.count)")
                return
            }
            for index in range {
                scene.frames[index].cameraMove = move
            }
            scene.retweenCameraEndpoints(frames: Array(range))
        }
    }

    private func selectEffectKind(_ kind: CameraEffect.Kind) {
        if !canMutateCameraColor {
            showToast("Locked")
            return
        }
        let current = scene.currentFrameOrNil?.cameraEffect ?? .none
        let next: CameraEffect
        if kind == .none {
            if current.isZero {
                return
            }
            next = .none
        } else {
            let power: Float = current.isZero ? 0.5 : current.power
            next = CameraEffect(kind: kind, colorIndex: current.colorIndex, power: power)
        }
        commitTimeline()
        writeCameraEffect(next)
    }

    private func selectEffectColor(_ kind: CameraEffect.Kind, _ colorIndex: Int) {
        if !canMutateCameraColor {
            showToast("Locked")
            return
        }
        let current = scene.currentFrameOrNil?.cameraEffect ?? .none
        let power: Float = current.isZero ? 0.5 : current.power
        let next = CameraEffect(kind: kind, colorIndex: colorIndex, power: power)
        if current.kind == kind && current.rgbInt == next.rgbInt && !current.isZero {
            return
        }
        commitTimeline()
        writeCameraEffect(next)
    }

    private func pickCustomColor(_ kind: CameraEffect.Kind, _ rgb: Int) {
        if !canMutateCameraColor {
            showToast("Locked")
            return
        }
        let existed = kind.palette.contains(rgb & 0xFFFFFF)
        let slot = AppSettings.pushPaletteColor(rgb, for: kind)
        if existed {
            selectEffectColor(kind, slot)
            return
        }

        let current = scene.currentFrameOrNil?.cameraEffect ?? .none
        let power: Float = current.isZero ? 0.5 : current.power
        let next = CameraEffect(kind: kind, colorIndex: slot, power: power)
        commitTimeline()
        writeCameraEffect(next)
        showToast("Color added to palette")
    }

    private func updateEffectPower(_ power: Float) {
        if !canMutateCameraColor {
            showToast("Locked")
            return
        }
        guard let current = scene.currentFrameOrNil?.cameraEffect, current.kind != .none else {
            return
        }
        let clamped = min(max(power, 0), 1)
        let next = CameraEffect(
            kind: current.kind,
            colorIndex: current.colorIndex,
            snapshot: current.rgb,
            power: clamped < 0.05 ? 0 : clamped
        )
        writeCameraEffect(next)
    }

    private func writeCameraEffect(_ effect: CameraEffect) {
        switch navMode {
        case .frames:
            let index = scene.currentIndex
            if index < 0 || index >= scene.frames.count {
                assertionFailure("CameraAnimatorScreen currentIndex \(index) out of \(scene.frames.count)")
                return
            }
            scene.frames[index].cameraEffect = effect
            if scene.retweenCameraEndpoints(frames: [index]) {
                showToast("Can't tween: start and end frames have different color effects")
            }
        case .range:
            if range.lowerBound < 0 || range.upperBound >= scene.frames.count {
                assertionFailure("CameraAnimatorScreen range \(range) out of \(scene.frames.count)")
                return
            }
            for index in range {
                scene.frames[index].cameraEffect = effect
            }
            if scene.retweenCameraEndpoints(frames: Array(range)) {
                showToast("Can't tween: start and end frames have different color effects")
            }
        }
    }

    private func resetCamera() {
        switch navMode {
        case .frames:
            if scene.cameraTweens.findContaining(frameIndex: scene.currentIndex) != nil {
                deleteCurrentTween()
                return
            }
            let frame = scene.currentFrameOrNil
            if (frame?.cameraMove.isZero ?? true) && (frame?.cameraEffect.isZero ?? true) {
                return
            }
            commitTimeline()
            scene.frames[scene.currentIndex].cameraMove = .identity
            scene.frames[scene.currentIndex].cameraEffect = .none
            scene.retweenCameraEndpoints(frames: [scene.currentIndex])
        case .range:
            resetRangeMode()
        }
    }

    private func resetRangeMode() {
        var deleted = false
        for index in range {
            if scene.cameraTweens.findContaining(frameIndex: index) != nil {
                deleted = true
                break
            }
        }
        if deleted {
            commitTimeline()
            for index in range {
                _ = scene.removeCameraTweenContaining(frameIndex: index)
            }
            showToast("Tweening removed")
            return
        }
        if !canMutateCamera {
            showToast("Locked")
            return
        }
        commitTimeline()
        for index in range {
            scene.frames[index].cameraMove = .identity
            scene.frames[index].cameraEffect = .none
        }
        scene.retweenCameraEndpoints(frames: Array(range))
    }

    private func openTweenRange() {
        if scene.frames.count < 2 {
            return
        }
        tweenDraftRange = resolveTweenInitialRange()
        tweenDraftChannel = .both
        showingTweenRange = true
    }

    private func resolveTweenInitialRange() -> ClosedRange<Int> {
        if navMode == .range, range.upperBound - range.lowerBound >= 2 {
            return range
        }
        if let existing = scene.cameraTweens.findContaining(frameIndex: scene.currentIndex) {
            return existing.fromFrame...existing.toFrame
        }
        return RangePicker.suggestedTweenRange(current: scene.currentIndex, frameCount: scene.frames.count)
    }

    private func canApplyTween(range: ClosedRange<Int>, channel: TweenChannel) -> Bool {
        if range.upperBound - range.lowerBound < 2 {
            return false
        }
        if let intersecting = scene.cameraTweens.findIntersecting(
            from: range.lowerBound,
            to: range.upperBound,
            channel: channel
        ), intersecting.fromFrame != range.lowerBound || intersecting.toFrame != range.upperBound {
            return false
        }
        return CameraInbetweener.rangeWarning(
            scene: scene,
            from: range.lowerBound,
            to: range.upperBound,
            channel: channel
        ) == nil
    }

    private func tweenRangeWarning(range: ClosedRange<Int>, channel: TweenChannel) -> String? {
        if range.upperBound - range.lowerBound < 2 {
            return nil
        }
        return CameraInbetweener.rangeWarning(
            scene: scene,
            from: range.lowerBound,
            to: range.upperBound,
            channel: channel
        )
    }

    private var tweenEasingInitial: (type: TweenEasing, strength: Float, frequency: Float) {
        let range = tweenApplyRange ?? tweenDraftRange
        if let span = scene.cameraTweens.findExact(from: range.lowerBound, to: range.upperBound, channel: tweenDraftChannel)
            ?? scene.cameraTweens.findExact(from: range.lowerBound, to: range.upperBound)
        {
            return (span.easingType, span.easingStrength, span.shakeFrequency)
        }
        return (.NO, Easing.defaultStrength, UnitTweenStorage.defaultShakeFrequency)
    }

    private func openTweenEasing(for span: CameraAutoTweenRange) {
        tweenApplyRange = span.fromFrame...span.toFrame
        tweenDraftChannel = span.channel
        showingTweenEasing = true
    }

    private func applyTweenEasing(type: TweenEasing, strength: Float, frequency: Float) {
        let range = tweenApplyRange ?? tweenDraftRange
        let from = range.lowerBound
        let to = range.upperBound
        let channel = tweenDraftChannel
        if to - from < 2 {
            assertionFailure("CameraAnimatorScreen tween range \(from)..\(to) too short")
            return
        }
        if !canApplyTween(range: from...to, channel: channel) {
            return
        }
        commitTimeline()
        CameraInbetweener.propagate(
            scene: &scene,
            from: from,
            to: to,
            easing: type,
            strength: strength,
            shakeFrequency: frequency,
            channel: channel
        )
        scene.currentIndex = to
        clampRange()
        tweenApplyRange = nil
    }

    private func deleteCurrentTween() {
        if scene.cameraTweens.findContaining(frameIndex: scene.currentIndex) == nil {
            return
        }
        commitTimeline()
        if scene.removeCameraTweenContaining(frameIndex: scene.currentIndex) != nil {
            showToast("Tweening removed")
        }
    }

    private func performUndo() {
        if !undo.canUndo {
            return
        }
        do {
            try undo.restore(into: &scene)
        } catch {
            bail(error)
            return
        }
        clampRange()
    }

    private func clampRange() {
        let last = scene.frames.count - 1
        if last < 0 {
            assertionFailure("CameraAnimatorScreen clampRange empty scene")
            return
        }
        if scene.currentIndex < 0 || scene.currentIndex > last {
            assertionFailure("CameraAnimatorScreen currentIndex \(scene.currentIndex) out of \(scene.frames.count)")
            return
        }
        let low = min(max(range.lowerBound, 0), last)
        let high = min(max(range.upperBound, 0), last)
        self.range = min(low, high)...max(low, high)
    }

    private func showToast(_ text: String) {
        toast = text
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if toast == text {
                toast = ""
            }
        }
    }

    private func bail(_ error: Error) {
        print("CameraAnimatorScreen: \(error)")
        showToast(ItemLoadError.text(error))
    }

    private func commitTimeline() {
        do {
            try undo.commitTimeline(from: scene)
        } catch {
            bail(error)
        }
    }

    /// One snapshot for the whole hold: the drag and every frame it lands on.
    private func prepareCameraUndo() {
        if cameraHold.undoArmed {
            return
        }
        commitTimeline()
        cameraHold.undoArmed = true
    }

    private func noteCameraFingers(_ count: Int) {
        cameraHold.fingers = count
        if count == 0 {
            cameraHold.undoArmed = false
        }
    }

    private var currentIndexBinding: Binding<Int> {
        Binding(
            get: { scene.currentIndex },
            set: { newIndex in
                if newIndex < 0 || newIndex >= scene.frames.count {
                    assertionFailure("CameraAnimatorScreen currentIndex \(newIndex) out of \(scene.frames.count)")
                    return
                }
                let source = scene.currentIndex
                if cameraHold.fingers > 0, newIndex != source {
                    if source < 0 || source >= scene.frames.count {
                        assertionFailure("CameraAnimatorScreen hold-copy source \(source) out of \(scene.frames.count)")
                    } else if scene.isCameraPoseLocked(frameIndex: newIndex) {
                        showToast("Locked")
                    } else {
                        prepareCameraUndo()
                        scene.frames[newIndex].cameraMove = scene.frames[source].cameraMove
                        scene.frames[newIndex].cameraEffect = scene.frames[source].cameraEffect
                        scene.retweenCameraEndpoints(frames: [newIndex])
                    }
                }
                scene.currentIndex = newIndex
            }
        )
    }

    private var unitBinding: Binding<StickmanUnit> {
        Binding(
            get: {
                guard let first = scene.currentFrameOrNil?.units.first else {
                    bail(SceneLoadError(message: "CameraAnimatorScreen frame has no units"))
                    return StickmanUnit(name: "", points: [], edges: [])
                }
                return first
            },
            set: { _ in
                assertionFailure("CameraAnimatorScreen canvas is not an editor")
            }
        )
    }
}

/// Finger count for the camera hold. A class so a touch does not rebuild the canvas.
private final class CameraHold {
    var fingers = 0
    var undoArmed = false
}
