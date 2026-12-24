import BonePaper
import FlexColorPicker
import SwiftUI
import UIKit

enum SolidBackgrounds {
    /// Android BgAnimatorActivity2 default solid suggestions.
    static let presets = [
        "#FFFFFF",
        "#18574A",
        "#F5BE67",
        "#DA9EE6",
        "#5899A6",
        "#F79779",
        "#486641"
    ]

    static let reset = "#FFFFFF"

    /// Android `R.array.bg_thumbs`: frame & range-bar colors for non-solid backgrounds.
    static let thumbPalette: [Color] = [
        Color(red: 0xF9 / 255, green: 0xF2 / 255, blue: 0x84 / 255),
        Color(red: 0xED / 255, green: 0x4E / 255, blue: 0x0A / 255),
        Color(red: 0x32 / 255, green: 0xFC / 255, blue: 0x7C / 255),
        Color(red: 0x32 / 255, green: 0xFC / 255, blue: 0xF5 / 255),
        Color(red: 0xFC / 255, green: 0x32 / 255, blue: 0xE1 / 255)
    ]

    static func hex(from color: UIColor) -> String? {
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        if !color.getRed(&r, green: &g, blue: &b, alpha: &a) {
            guard let converted = color.cgColor.converted(
                to: CGColorSpaceCreateDeviceRGB(),
                intent: .defaultIntent,
                options: nil
            ) else {
                print("SolidBackgrounds color is not RGB")
                return nil
            }
            if !UIColor(cgColor: converted).getRed(&r, green: &g, blue: &b, alpha: &a) {
                print("SolidBackgrounds converted color is not RGB")
                return nil
            }
        }
        let ri = min(max(Int((r * 255).rounded()), 0), 255)
        let gi = min(max(Int((g * 255).rounded()), 0), 255)
        let bi = min(max(Int((b * 255).rounded()), 0), 255)
        return String(format: "#%02X%02X%02X", ri, gi, bi)
    }
}

private struct DrawSession: Identifiable {
    let id = UUID()
    let sheet: BonePaperSheet
    let buffer: CGImage?
    /// When set, Apply overwrites this `usermade:` background instead of creating a new one.
    var replaceName: String? = nil
    /// When set, Apply saves a new background and points every frame using this name at it.
    var retargetName: String? = nil
}

private struct SingleFrameApplyPrompt: Equatable {
    let bgName: String
    let frameIndex: Int
    let token: Int
}

struct BgAnimatorScreen: View {
    @Binding var scene: StickmanScene
    var assets: UnitAssets
    var backgrounds: BackgroundAssets

    @State private var navMode: DualNavigation.Mode = .frames
    @State private var range: ClosedRange<Int>
    @State private var showingPreview = false
    @State private var showingColorPicker = false
    @State private var extraColors: [String] = []
    /// Android `mTempBgs`: every background applied in this session, kept in the strip.
    @State private var tempBackgrounds: [String] = []
    @State private var showingChooser = false
    @State private var pendingRangeBg: String?
    @State private var showingTweenRange = false
    @State private var showingEffects = false
    @State private var powerRange: ClosedRange<Int>?
    @State private var tweenTarget: TweenTarget?
    @State private var pendingTween: TweenTarget?
    @State private var replacement: TweenChoice?
    @State private var confirmReplacement = false

    private struct TweenTarget: Identifiable {
        let id = UUID()
        let bounds: ClosedRange<Int>
        let channel: TweenChannel
        let bgName: String
    }

    private struct TweenChoice {
        let target: TweenTarget
        let easing: TweenEasing
        let strength: Float
        let frequency: Float
    }
    @State private var drawSession: DrawSession?
    @State private var toast = ""
    @State private var singleFramePrompt: SingleFrameApplyPrompt?
    @State private var singleFramePromptToken = 0
    @State private var backgroundRevision = 0
    @State private var bgHold = BgHold()
    @State private var trailingChromeOverlapped = false
    @StateObject private var undo = SceneUndo()

    init(scene: Binding<StickmanScene>, assets: UnitAssets, backgrounds: BackgroundAssets) {
        if scene.wrappedValue.frames.isEmpty {
            assertionFailure("BgAnimatorScreen has no frames")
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
        _extraColors = State(initialValue: Self.nonStandardSolids(in: scene.wrappedValue))
        _tempBackgrounds = State(initialValue: Self.distinctBackgrounds(in: scene.wrappedValue))
    }

    var body: some View {
        let names = stripNames
        let isPictureStrip = !names.allSatisfy { $0.hasPrefix("#") }
        let sidebarWidth = showingEffects ? CameraEffectPanel.width : BackgroundStrip.width(pictureMode: isPictureStrip)
        let colorMap = Self.buildBgColorMap(names: names)
        let colorForBg: (String) -> Color = { bgName in
            if let cached = colorMap[bgName] {
                return cached
            }
            return Self.resolveBgThumbColor(bgName, in: names)
        }
        ZStack(alignment: .leading) {
            HStack(spacing: 0) {
                MainPanel(
                    onPlay: { showingPreview = true },
                    playEnabled: scene.frames.count >= 2,
                    onCameraEffects: {
                        singleFramePrompt = nil
                        showingEffects.toggle()
                    },
                    cameraEffectsActivated: showingEffects,
                    onDraw: openDraw,
                    onAdd: { showingChooser = true },
                    onUndo: performUndo,
                    undoEnabled: undo.canUndo,
                    onReset: resetBackground,
                    onTween: openTweenRange,
                    tweenEnabled: scene.frames.count >= 2
                )
                ZStack(alignment: .leading) {
                    workArea
                    if showingEffects {
                        CameraEffectPanel(
                            effect: currentEffect,
                            locked: colorLocked,
                            onSelectKind: { selectEffect($0, currentEffect.colorIndex) },
                            onSelectColor: selectEffect,
                            onPickCustomColor: pickEffectColor
                        )
                        .padding(.top, 60)
                        .background(CameraEffectPanel.pane)
                    } else {
                        BackgroundStrip(
                            names: names,
                            pictureMode: isPictureStrip,
                            backgrounds: backgrounds,
                            selected: scene.currentFrameOrNil?.bgName,
                            canApplyRange: scene.frames.count >= 2,
                            frameColor: colorForBg,
                            onPick: applyBackground,
                            onApplyRange: beginRangePick,
                            onEdit: { openEdit(bgName: $0) },
                            onAdd: { showingColorPicker = true }
                        )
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
                    stripeColor: { frameIndex in
                        guard frameIndex >= 0, frameIndex < scene.frames.count else {
                            return nil
                        }
                        let bgName = scene.frames[frameIndex].bgName ?? SolidBackgrounds.reset
                        return colorForBg(bgName)
                    },
                    rangeTickColor: { frameIndex in
                        if let color = tweenStickStyle(frameIndex).color { return color }
                        guard frameIndex >= 0, frameIndex < scene.frames.count else {
                            return VerticalRangeBar.tickColor
                        }
                        let bgName = scene.frames[frameIndex].bgName ?? SolidBackgrounds.reset
                        return colorForBg(bgName)
                    },
                    showsBackdrop: trailingChromeOverlapped
                )
        }
        .overlay(alignment: .top) {
            let chips = backgroundChips
            if !chips.isEmpty {
                TweenChipRow(chips: chips)
                    .padding(.top, 10)
                    .padding(.leading, MainPanel.width + sidebarWidth)
                    .padding(.trailing, SeekFramesBar.barWidth)
                    .paddingLeadingIsland()
                    .paddingTrailingIsland()
            }
        }
        .overlay(alignment: .topLeading) {
            FullscreenBackButton(
                extraLeading: (sidebarWidth - 44) / 2 - 8
            )
        }
        #if DEBUG
        .overlay(alignment: .top) {
            if let info = debugBackgroundInfo {
                Text(info)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.black.opacity(0.72), in: Capsule())
                    .padding(.top, backgroundChips.isEmpty ? 8 : 58)
                    .frame(maxWidth: .infinity)
                    .padding(.leading, MainPanel.width + sidebarWidth)
                    .padding(.trailing, SeekFramesBar.barWidth)
                    .paddingLeadingIsland()
                    .paddingTrailingIsland()
                    .allowsHitTesting(false)
            }
        }
        #endif
        .overlay {
            if let bgName = pendingRangeBg {
                RangePicker(
                    title: "Apply the background to a range of frames",
                    frameCount: scene.frames.count,
                    initialRange: rangePickInitial,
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
                    tickColorForFrame: rangeBarTickColor,
                    onCancel: { pendingRangeBg = nil },
                    onApply: { span in
                        applyBackground(bgName, to: span)
                        range = span
                        navMode = .range
                        pendingRangeBg = nil
                    }
                )
                .ignoresSafeArea(edges: [.horizontal, .bottom])
                .modifier(StatusBarClearance())
            }
        }
        .overlay(alignment: .bottom) {
            if let prompt = singleFramePrompt,
               toast.isEmpty,
               pendingRangeBg == nil,
               navMode == .frames,
               scene.frames.count >= 2 {
                HStack(spacing: 10) {
                    Text("Applied to frame \(prompt.frameIndex + 1)")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.trailing, 2)
                    Button {
                        let bgName = prompt.bgName
                        singleFramePrompt = nil
                        applyBackground(bgName, to: 0...(scene.frames.count - 1))
                    } label: {
                        Text("Apply to All")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(MainPanel.insert, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    Button {
                        let bgName = prompt.bgName
                        singleFramePrompt = nil
                        beginRangePick(bgName)
                    } label: {
                        Text("Apply to Range")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(MainPanel.tween, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(MainPanel.pane)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.white.opacity(0.22), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.45), radius: 8, y: 3)
                .padding(.bottom, 16)
                .paddingBottomSafeArea()
            }
        }
        .ignoresSafeArea(edges: [.horizontal, .bottom])
        .modifier(StatusBarClearance())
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
                    .allowsHitTesting(false)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .analyticsScreen("bg_animator")
        .fullScreenCover(isPresented: $showingPreview) {
            FullscreenPreviewScreen(source: scene, assets: assets, backgrounds: backgrounds)
        }
        .sheet(isPresented: $showingTweenRange, onDismiss: {
            tweenTarget = pendingTween
            pendingTween = nil
        }) {
            let name = scene.frames[scene.currentIndex].bgName ?? SolidBackgrounds.reset
            RangePicker(
                title: "Background tween",
                frameCount: scene.frames.count,
                initialRange: initialTweenRange(name),
                showsChannelPicker: true,
                channelDefault: { replacesBackground(in: $0, with: name) ? .color : .both },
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
                tickColorForFrame: rangeBarTickColor,
                warningWithChannel: tweenWarning,
                onApplyWithChannel: { bounds, channel in
                    pendingTween = TweenTarget(bounds: bounds, channel: channel, bgName: name)
                    showingTweenRange = false
                }
            )
        }
        .sheet(item: $tweenTarget, onDismiss: {
            confirmReplacement = replacement != nil
        }) { target in
            let span = tweenEasingInitial(target)
            EasingChoiceSheet(
                initialType: span.type,
                initialStrength: span.strength,
                initialFrequency: span.frequency,
                showsCartwheel: false,
                channel: target.channel
            ) { easing, strength, frequency in
                let choice = TweenChoice(target: target, easing: easing, strength: strength, frequency: frequency)
                if target.channel.includesMotion && replacesBackground(in: target.bounds, with: target.bgName) {
                    replacement = choice
                } else {
                    commitTween(choice)
                }
            }
        }
        .alert("Replace backgrounds?", isPresented: $confirmReplacement, presenting: replacement) { choice in
            Button("Cancel", role: .cancel) { replacement = nil }
            Button("Replace", role: .destructive) {
                replacement = nil
                commitTween(choice)
            }
        } message: { _ in
            Text("Motion will replace different backgrounds in this range with the current background. Choose Color to keep them.")
        }
        .sheet(isPresented: $showingColorPicker) {
            FlexColorPickerSheet(initial: pickerInitialColor) { color in
                if let hex = SolidBackgrounds.hex(from: color) {
                    applyBackground(hex)
                }
                showingColorPicker = false
            }
        }
        .sheet(isPresented: $showingChooser) {
            BgChooserSheet(
                sceneWidth: scene.width,
                sceneHeight: scene.height,
                backgrounds: backgrounds,
                colorInitial: pickerInitialColor,
                usedNames: Set(scene.frames.compactMap(\.bgName)),
                onPick: { bgName in
                    showingChooser = false
                    applyBackground(bgName)
                },
                onEdit: { entry in
                    if openEdit(entry) {
                        showingChooser = false
                    }
                },
                onDelete: deleteCustomBackground,
                onCancel: { showingChooser = false }
            )
        }
        .fullScreenCover(item: $drawSession) { session in
            let _ = AssetsLibrarySheet.configureBonePaperImagePicker()
            Group {
                if let buffer = session.buffer {
                    BonePaperScreen(
                        sheet: session.sheet,
                        buffer: buffer
                    ) { export in
                        applyDrawn(
                            export,
                            sheet: session.sheet,
                            replaceName: session.replaceName,
                            retargetName: session.retargetName
                        )
                    }
                } else {
                    BonePaperScreen(
                        sheet: session.sheet
                    ) { export in
                        applyDrawn(export, sheet: session.sheet, replaceName: nil)
                    }
                }
            }
            .analyticsScreen("bonepaper_draw_bg")
        }
    }

    /// Solid color: blank scene-sized page over that color. Picture: the picture itself,
    /// saved as a new background on Apply with every use of the old one retargeted.
    private func openDraw() {
        guard let frame = scene.currentFrameOrNil else {
            showToast("Scene has no current frame")
            return
        }
        guard let bgName = frame.bgName, !bgName.hasPrefix("#") else {
            let width = Int(scene.width.rounded())
            let height = Int(scene.height.rounded())
            let limit = BonePaperScreen.worldSide
            if width > limit || height > limit {
                showToast("This scene is too big to draw (\(width)×\(height)). Maximum side is \(limit).")
                return
            }
            drawSession = DrawSession(
                sheet: BonePaperSheet(width: width, height: height, paper: pickerInitialColor.withAlphaComponent(1)),
                buffer: nil
            )
            return
        }
        guard let image = backgrounds.fullResolutionImage(for: bgName) else {
            showToast("Cannot process the background \(bgName)")
            return
        }
        guard let session = sessionForImage(image, label: bgName) else {
            return
        }
        if Self.isUserArchive(bgName) {
            drawSession = DrawSession(sheet: session.sheet, buffer: session.buffer, replaceName: bgName)
            return
        }
        drawSession = DrawSession(sheet: session.sheet, buffer: session.buffer, retargetName: bgName)
    }

    /// True when `bgName` is a drawing in My Backgrounds (`bgs/`). A sized pack cache in
    /// `bgs_ro/` must never be overwritten, so those go through the save-new-and-retarget path.
    private static func isUserArchive(_ bgName: String) -> Bool {
        guard let url = try? BackgroundStore.archiveURL(usermade: bgName) else {
            return false
        }
        return url.deletingLastPathComponent().standardizedFileURL.path
            == BackgroundStore.userDirectory().standardizedFileURL.path
    }

    /// The PNG is the paint buffer, copied in without scaling. Nil after toasting on a bad size
    /// or when the paper-color probe cannot allocate its 1x1 context.
    private func sessionForImage(_ image: CGImage, label: String) -> DrawSession? {
        let sample = BonePaperDocument.sample
        if image.width % sample != 0 || image.height % sample != 0 {
            showToast("Cannot process the background \(label)")
            return nil
        }
        let width = image.width / sample
        let height = image.height / sample
        let limit = BonePaperScreen.worldSide
        if width > limit || height > limit {
            showToast("This picture is too big (\(image.width)×\(image.height)). Maximum side is \(limit).")
            return nil
        }
        guard let paper = Self.topLeftColor(image) else {
            showToast("Cannot process the background \(label)")
            return nil
        }
        return DrawSession(
            sheet: BonePaperSheet(width: width, height: height, paper: paper),
            buffer: image
        )
    }

    /// Reopens a saved custom background. The PNG is the paint buffer, copied in without scaling.
    private func openEdit(_ entry: BackgroundEntry) -> Bool {
        guard case .user(let own) = entry.source else {
            assertionFailure("BgAnimatorScreen edit of non-user background \(entry.id)")
            return false
        }
        let bgName = BackgroundStore.usermadePrefix + own
        let image: CGImage
        do {
            let url = try BackgroundStore.archiveURL(usermade: bgName)
            let archive = try Data(contentsOf: url)
            guard let raster = BackgroundStore.rasterEntry(in: archive) else {
                throw BackgroundStore.Failure.noRaster(bgName)
            }
            guard let decoded = BackgroundAssets.tryDecode(try ZipStore.dataThrowing(named: raster, in: archive)) else {
                throw BackgroundStore.Failure.notAnImage(bgName)
            }
            image = decoded
        } catch {
            print("BgAnimatorScreen edit \(entry.id): \(error)")
            showToast("Cannot process the background \(entry.id)")
            return false
        }
        guard let session = sessionForImage(image, label: entry.id) else {
            return false
        }
        drawSession = DrawSession(sheet: session.sheet, buffer: session.buffer, replaceName: bgName)
        return true
    }

    private func openEdit(bgName: String) {
        guard bgName.hasPrefix(BackgroundStore.usermadePrefix) else {
            return
        }
        let own = SceneLoader.ownName(bgName)
        _ = openEdit(BackgroundEntry(source: .user(ownName: own), thumb: nil))
    }

    private func deleteCustomBackground(_ entry: BackgroundEntry) -> Bool {
        guard case .user(let own) = entry.source else {
            assertionFailure("BgAnimatorScreen delete of non-user background \(entry.id)")
            return false
        }
        let bgName = BackgroundStore.usermadePrefix + own
        do {
            try BackgroundStore.deleteUser(ownName: own)
        } catch {
            print("BgAnimatorScreen delete \(entry.id): \(error)")
            showToast("Cannot process the background \(entry.id)")
            return false
        }
        tempBackgrounds.removeAll { $0 == bgName }
        scene.backgroundTweens.removeSpans(named: bgName)
        for index in scene.frames.indices where scene.frames[index].bgName == bgName {
            scene.frames[index].bgName = SolidBackgrounds.reset
            scene.frames[index].bgMove = .identity
        }
        return true
    }

    private static func topLeftColor(_ image: CGImage) -> UIColor? {
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(
            data: &pixel,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            print("BgAnimatorScreen top-left color context failed")
            return nil
        }
        ctx.draw(
            image,
            in: CGRect(x: 0, y: 1 - CGFloat(image.height), width: CGFloat(image.width), height: CGFloat(image.height))
        )
        let a = CGFloat(pixel[3]) / 255
        if a == 0 {
            return .white
        }
        return UIColor(red: CGFloat(pixel[0]) / 255 / a, green: CGFloat(pixel[1]) / 255 / a, blue: CGFloat(pixel[2]) / 255 / a, alpha: 1)
    }

    private func applyDrawn(
        _ export: BonePaperExport,
        sheet: BonePaperSheet,
        replaceName: String? = nil,
        retargetName: String? = nil
    ) {
        let scale = 2
        if export.image.width != sheet.width * scale || export.image.height != sheet.height * scale {
            assertionFailure("BgAnimatorScreen drawn \(export.image.width)x\(export.image.height) != \(sheet.width * scale)x\(sheet.height * scale)")
            showToast("Cannot save this drawing")
            return
        }
        guard let image = Self.flatten(export.image, over: sheet.paper) else {
            showToast("Cannot save this drawing")
            return
        }
        if let replaceName {
            let archive: Data
            do {
                archive = try BackgroundStore.replaceDrawn(replaceName, image: image)
            } catch {
                print("BgAnimatorScreen draw: \(error)")
                showToast("\(error)")
                return
            }
            backgrounds.install(name: replaceName, image: image, archive: archive)
            backgroundRevision += 1
            return
        }
        if let retargetName {
            let saved: (bgName: String, archive: Data)
            do {
                saved = try BackgroundStore.saveDrawn(image)
            } catch {
                print("BgAnimatorScreen draw: \(error)")
                showToast("\(error)")
                return
            }
            backgrounds.install(name: saved.bgName, image: image, archive: saved.archive)
            guard commitTimeline() else { return }
            scene.backgroundTweens.retargetSpans(from: retargetName, to: saved.bgName)
            for index in scene.frames.indices where scene.frames[index].bgName == retargetName {
                scene.frames[index].bgName = saved.bgName
            }
            if let slot = tempBackgrounds.firstIndex(of: retargetName) {
                if tempBackgrounds.contains(saved.bgName) {
                    tempBackgrounds.remove(at: slot)
                } else {
                    tempBackgrounds[slot] = saved.bgName
                }
            } else if !tempBackgrounds.contains(saved.bgName) {
                tempBackgrounds.append(saved.bgName)
            }
            backgroundRevision += 1
            return
        }
        let saved: (bgName: String, archive: Data)
        do {
            saved = try BackgroundStore.saveDrawn(image)
        } catch {
            print("BgAnimatorScreen draw: \(error)")
            showToast("\(error)")
            return
        }
        backgrounds.install(name: saved.bgName, image: image, archive: saved.archive)
        applyBackground(saved.bgName)
    }

    private static func flatten(_ image: CGImage, over paper: UIColor) -> CGImage? {
        let size = CGSize(width: image.width, height: image.height)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let rendered = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            paper.withAlphaComponent(1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            UIImage(cgImage: image).draw(in: CGRect(origin: .zero, size: size))
        }
        guard let flat = rendered.cgImage else {
            print("BgAnimatorScreen flatten failed")
            return nil
        }
        return flat
    }

    private func showToast(_ text: String) {
        toast = text
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if toast == text {
                toast = ""
            }
        }
    }

    private func bail(_ error: Error) {
        print("BgAnimatorScreen: \(error)")
        showToast(ItemLoadError.text(error))
    }

    private func commitTimeline() -> Bool {
        do {
            try undo.commitTimeline(from: scene)
            return true
        } catch {
            bail(error)
            return false
        }
    }

    /// One snapshot for the whole hold: the drag and every frame it lands on.
    private func prepareBgUndo() {
        if bgHold.undoArmed {
            return
        }
        guard commitTimeline() else { return }
        bgHold.undoArmed = true
    }

    private func noteBgFingers(_ count: Int) {
        bgHold.fingers = count
        if count == 0 {
            bgHold.undoArmed = false
        }
    }

    #if DEBUG
    private var debugBackgroundInfo: String? {
        _ = backgroundRevision
        guard let frame = scene.currentFrameOrNil,
              let bgName = frame.bgName,
              !bgName.hasPrefix("#"),
              let img = backgrounds.image(for: bgName) else {
            return nil
        }
        let sampleScale = backgrounds.sampleScale(for: bgName)
        let realW = Int((CGFloat(img.width) * sampleScale).rounded())
        let realH = Int((CGFloat(img.height) * sampleScale).rounded())
        let scale = frame.bgMove.scale
        let zoomText: String
        if scale > 0 && scale < 1 {
            zoomText = String(format: "%.2fx (÷%.2f, %.0f%%)", scale, 1.0 / scale, scale * 100)
        } else {
            zoomText = String(format: "%.2fx (%.0f%%)", scale, scale * 100)
        }
        if sampleScale > 1 {
            return "\(realW)×\(realH) px (tex \(img.width)×\(img.height)) · zoom \(zoomText)"
        }
        return "\(realW)×\(realH) px · zoom \(zoomText)"
    }
    #endif

    private var workArea: some View {
        let frame = scene.currentFrameOrNil
        return SkeletonCanvas(
                unit: (frame?.units.isEmpty == false) ? unitBinding : nil,
                frameUnits: frame?.units ?? [],
                assets: assets,
                backgrounds: backgrounds,
                bgName: frame?.bgName,
                backgroundRevision: backgroundRevision,
                bgMove: frame?.bgMove ?? .identity,
                backgroundEffect: frame?.backgroundEffect ?? .none,
                cameraMove: frame?.cameraMove ?? .identity,
                sceneWidth: scene.width,
                sceneHeight: scene.height,
                currentIndex: scene.currentIndex,
                mode: .background,
                showSkeleton: false,
                onPrepareUndo: prepareBgUndo,
                onLockedEdit: { showToast("Locked") },
                onBackgroundChange: { move in
                    if bgHold.undoArmed { applyBgMove(move) }
                },
                canMutateBackground: canMutateBackground,
                onBackgroundTouchCount: noteBgFingers,
                onTrailingChromeOverlapChange: { trailingChromeOverlapped = $0 }
            )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(SkeletonCanvas.pane)
        .overlay(alignment: .bottom) {
            if showingEffects, currentEffect.kind != .none {
                CameraEffectPowerBar(
                    effect: currentEffect,
                    locked: colorLocked,
                    onPowerDragBegan: beginPowerDrag,
                    onPowerChanged: updatePower,
                    onPowerEnded: finishPowerDrag
                )
                .padding(.leading, CameraEffectPanel.width + 12)
                .padding(.trailing, SeekFramesBar.barWidth + 12)
                .padding(.bottom, 10)
                .paddingBottomSafeArea()
                .onDisappear(perform: finishPowerDrag)
            }
        }
    }

    private var editRange: ClosedRange<Int> {
        navMode == .range ? range : scene.currentIndex...scene.currentIndex
    }

    private var currentEffect: CameraEffect {
        scene.frames[scene.currentIndex].backgroundEffect
    }

    private var colorLocked: Bool {
        editRange.contains { scene.isBackgroundColorLocked(frameIndex: $0) }
    }

    private func selectEffect(_ kind: CameraEffect.Kind, _ slot: Int) {
        guard !colorLocked else { return }
        let effect: CameraEffect = kind == .none ? .none : CameraEffect(
            kind: kind, colorIndex: slot, power: currentEffect.isZero ? 0.5 : currentEffect.power
        )
        let bounds = editRange
        guard bounds.contains(where: { scene.frames[$0].backgroundEffect != effect }) else { return }
        singleFramePrompt = nil
        guard commitTimeline() else { return }
        for index in bounds { scene.frames[index].backgroundEffect = effect }
        finishEffectEdit(bounds)
    }

    private func pickEffectColor(_ kind: CameraEffect.Kind, _ rgb: Int) {
        guard !colorLocked else { return }
        let isNew = !kind.palette.contains(rgb & 0xFFFFFF)
        let slot = AppSettings.pushPaletteColor(rgb, for: kind)
        if isNew { showToast("Color added to palette") }
        selectEffect(kind, slot)
    }

    private func beginPowerDrag() {
        guard !colorLocked else { return }
        singleFramePrompt = nil
        guard commitTimeline() else { return }
        powerRange = editRange
    }

    private func updatePower(_ power: Float) {
        guard let bounds = powerRange, bounds == editRange, !colorLocked else { return }
        var effect = currentEffect
        effect.power = power < 0.05 ? 0 : min(power, 1)
        for index in bounds { scene.frames[index].backgroundEffect = effect }
    }

    private func finishPowerDrag() {
        guard let bounds = powerRange else { return }
        powerRange = nil
        finishEffectEdit(bounds)
    }

    private func finishEffectEdit(_ bounds: ClosedRange<Int>) {
        if !scene.retweenBackgroundColorEndpoints(frames: Array(bounds)) {
            showToast("Color tween removed: start and end frames have different color effects")
        }
    }

    private var canMutateBackground: Bool {
        switch navMode {
        case .frames:
            return !scene.isBackgroundPoseLocked(frameIndex: scene.currentIndex)
        case .range:
            return !range.contains(where: { scene.isBackgroundPoseLocked(frameIndex: $0) })
        }
    }

    private var backgroundChips: [TweenChip] {
        guard navMode == .frames else { return [] }
        let move = scene.backgroundTweens.findContaining(frameIndex: scene.currentIndex)
        let color = scene.backgroundColorTweens.findContaining(frameIndex: scene.currentIndex)
        var chips: [TweenChip] = []
        if let move {
            let combined = color?.fromFrame == move.fromFrame && color?.toFrame == move.toFrame
                && color?.easingType == move.easingType && color?.easingStrength == move.easingStrength
                && color?.shakeFrequency == move.shakeFrequency
            let target = TweenTarget(bounds: move.fromFrame...move.toFrame,
                                     channel: combined ? .both : .motion, bgName: move.bgName)
            chips.append(backgroundChip(target, easing: move.easingType))
            if combined { return chips }
        }
        if let color {
            let target = TweenTarget(bounds: color.fromFrame...color.toFrame, channel: .color,
                                     bgName: scene.frames[scene.currentIndex].bgName ?? SolidBackgrounds.reset)
            chips.append(backgroundChip(target, easing: color.easingType))
        }
        return chips
    }

    private func backgroundChip(_ target: TweenTarget, easing: TweenEasing) -> TweenChip {
        TweenChip(
            title: "\(target.channel.displayName) · \(easing.displayName)",
            color: easing.chipColor,
            edit: { tweenTarget = target },
            delete: {
                let from = target.bounds.lowerBound, to = target.bounds.upperBound
                guard commitTimeline() else { return }
                if target.channel.includesMotion {
                    _ = scene.backgroundTweens.removeExact(from: from, to: to)
                }
                if target.channel.includesColor {
                    _ = scene.backgroundColorTweens.removeExact(from: from, to: to, channel: .color)
                }
                showToast("Tweening removed")
            }
        )
    }

    private func tweenStickStyle(_ index: Int) -> (color: Color?, scale: CGFloat) {
        let move = scene.backgroundTweens.findContaining(frameIndex: index)
        let color = scene.backgroundColorTweens.findContaining(frameIndex: index)
        if let color, !color.containsInterior(index) {
            return (color.easingType.chipColor, 1.5)
        }
        if let move {
            return (move.easingType.chipColor, move.containsInterior(index) ? 1 / 1.5 : 1.5)
        }
        if let color { return (color.easingType.chipColor, 1 / 1.5) }
        return (nil, 1)
    }

    /// Android `BgAnimatorActivity2.setupRangeBar` `IBgStyle.color(String)`:
    /// solid colors use their own RGB; picture backgrounds cycle through `R.array.bg_thumbs`.
    private static func buildBgColorMap(names: [String]) -> [String: Color] {
        var map: [String: Color] = [SolidBackgrounds.reset: .white]
        map.reserveCapacity(names.count + 1)
        for (index, name) in names.enumerated() {
            if name.hasPrefix("#") {
                if let rgba = HexRGB.parse(name) {
                    map[name] = Color(red: rgba.r, green: rgba.g, blue: rgba.b, opacity: rgba.a)
                } else {
                    map[name] = .white
                }
            } else if !SolidBackgrounds.thumbPalette.isEmpty {
                map[name] = SolidBackgrounds.thumbPalette[index % SolidBackgrounds.thumbPalette.count]
            } else {
                map[name] = .red
            }
        }
        return map
    }

    private static func resolveBgThumbColor(_ bgName: String, in names: [String]) -> Color {
        if bgName.hasPrefix("#") {
            if let rgba = HexRGB.parse(bgName) {
                return Color(red: rgba.r, green: rgba.g, blue: rgba.b, opacity: rgba.a)
            }
            return .white
        }
        guard let index = names.firstIndex(of: bgName), !SolidBackgrounds.thumbPalette.isEmpty else {
            return .red
        }
        return SolidBackgrounds.thumbPalette[index % SolidBackgrounds.thumbPalette.count]
    }

    /// Android `BgAnimatorActivity2.setupRangeBar` `IBgStyle.color(int)`:
    /// tween span color if inside a background tween, else the frame's background color.
    private func rangeBarTickColor(_ frameIndex: Int) -> Color {
        if let color = tweenStickStyle(frameIndex).color { return color }
        guard frameIndex >= 0, frameIndex < scene.frames.count else {
            return VerticalRangeBar.tickColor
        }
        let bgName = scene.frames[frameIndex].bgName ?? SolidBackgrounds.reset
        return Self.resolveBgThumbColor(bgName, in: stripNames)
    }

    private var pickerInitialColor: UIColor {
        guard let name = scene.currentFrameOrNil?.bgName, name.hasPrefix("#") else {
            return UIColor.white
        }
        guard let rgba = HexRGB.parse(name) else {
            return UIColor.white
        }
        return UIColor(red: rgba.r, green: rgba.g, blue: rgba.b, alpha: rgba.a)
    }

    /// Android `BgAdapter.reset`: once any non-solid background is in play, the strip lists the
    /// scene's backgrounds (solids included) plus this session's picks, instead of color suggestions.
    /// `tempBackgrounds` is seeded in `init` so applying a background to frame 0 does not reorder the strip.
    private var stripNames: [String] {
        var seen = Set<String>()
        var used: [String] = []
        for name in tempBackgrounds + scene.frames.compactMap(\.bgName) where !seen.contains(name) {
            seen.insert(name)
            used.append(name)
        }
        if used.allSatisfy({ $0.hasPrefix("#") }) {
            return thumbColors
        }
        return used
    }

    private static func distinctBackgrounds(in scene: StickmanScene) -> [String] {
        var seen = Set<String>()
        var list: [String] = []
        for name in scene.frames.compactMap(\.bgName) where !seen.contains(name) {
            seen.insert(name)
            list.append(name)
        }
        return list
    }

    private var thumbColors: [String] {
        var seen = Set<String>()
        var list: [String] = []
        func add(_ hex: String) {
            if !hex.hasPrefix("#") {
                return
            }
            guard HexRGB.parse(hex) != nil else {
                return
            }
            let key = hex.uppercased()
            if seen.contains(key) {
                return
            }
            seen.insert(key)
            list.append(hex)
        }
        for preset in SolidBackgrounds.presets {
            add(preset)
        }
        for hex in extraColors {
            add(hex)
        }
        return list
    }

    private static func nonStandardSolids(in scene: StickmanScene) -> [String] {
        var seen = Set<String>()
        var list: [String] = []
        for frame in scene.frames {
            guard let name = frame.bgName, name.hasPrefix("#") else {
                continue
            }
            guard HexRGB.parse(name) != nil else {
                continue
            }
            let key = name.uppercased()
            if seen.contains(key) {
                continue
            }
            if SolidBackgrounds.presets.contains(where: { $0.uppercased() == key }) {
                continue
            }
            seen.insert(key)
            list.append(name)
        }
        return list
    }

    private func rememberColor(_ hex: String) {
        guard HexRGB.parse(hex) != nil else {
            return
        }
        let key = hex.uppercased()
        if SolidBackgrounds.presets.contains(where: { $0.uppercased() == key }) {
            return
        }
        if extraColors.contains(where: { $0.uppercased() == key }) {
            return
        }
        extraColors.append(hex)
    }

    private var rangePickInitial: ClosedRange<Int> {
        switch navMode {
        case .range:
            if range.lowerBound < 0 || range.upperBound >= scene.frames.count {
                assertionFailure("BgAnimatorScreen range \(range) out of \(scene.frames.count)")
                return scene.currentIndex...scene.currentIndex
            }
            return range
        case .frames:
            return 0...(scene.frames.count - 1)
        }
    }

    private func beginRangePick(_ bgName: String) {
        if scene.frames.count < 2 {
            applyBackground(bgName)
            return
        }
        singleFramePrompt = nil
        pendingRangeBg = bgName
    }

    private func applyBackground(_ bgName: String) {
        switch navMode {
        case .frames:
            let index = scene.currentIndex
            applyBackground(bgName, to: index...index)
            if scene.frames.count >= 2 {
                showSingleFramePrompt(bgName: bgName, frameIndex: index)
            }
        case .range:
            singleFramePrompt = nil
            applyBackground(bgName, to: range)
        }
    }

    private func showSingleFramePrompt(bgName: String, frameIndex: Int) {
        singleFramePromptToken += 1
        let token = singleFramePromptToken
        singleFramePrompt = SingleFrameApplyPrompt(bgName: bgName, frameIndex: frameIndex, token: token)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            if singleFramePrompt?.token == token {
                singleFramePrompt = nil
            }
        }
    }

    /// Android `applyBackground`: every frame in the span gets the name and the fitted move.
    private func applyBackground(_ bgName: String, to span: ClosedRange<Int>) {
        if span.lowerBound < 0 || span.upperBound >= scene.frames.count {
            assertionFailure("BgAnimatorScreen range \(span) out of \(scene.frames.count)")
            return
        }
        let move: PictureMove
        if bgName.hasPrefix("#") {
            rememberColor(bgName)
            move = .identity
        } else {
            guard let image = backgrounds.image(for: bgName) else {
                showToast("Cannot process the background \(bgName)")
                return
            }
            move = BackgroundResolver.fittedMove(
                image: image,
                sampleScale: backgrounds.sampleScale(for: bgName),
                sceneWidth: scene.width,
                sceneHeight: scene.height
            )
        }
        guard commitTimeline() else { return }
        let hadTweenToDelete = removeMotionSpans(in: span)
        if !tempBackgrounds.contains(bgName) {
            tempBackgrounds.append(bgName)
        }
        for index in span {
            scene.frames[index].bgName = bgName
            scene.frames[index].bgMove = move
        }
        if hadTweenToDelete {
            showToast("Tweening removed")
        }
    }

    private func applyBgMove(_ move: PictureMove) {
        if !canMutateBackground {
            return
        }
        let span: ClosedRange<Int>
        switch navMode {
        case .frames:
            let index = scene.currentIndex
            span = index...index
        case .range:
            span = range
        }
        if span.lowerBound < 0 || span.upperBound >= scene.frames.count {
            assertionFailure("BgAnimatorScreen range \(span) out of \(scene.frames.count)")
            return
        }
        for index in span {
            scene.frames[index].bgMove = move
        }
        scene.retweenBackgroundEndpoints(frames: Array(span))
    }

    private func removeMotionSpans(in bounds: ClosedRange<Int>) -> Bool {
        let spans = scene.backgroundTweens.ranges.filter { bounds.overlaps($0.fromFrame...$0.toFrame) }
        for span in spans {
            _ = scene.backgroundTweens.removeExact(from: span.fromFrame, to: span.toFrame)
        }
        return !spans.isEmpty
    }

    private func resetBackground() {
        singleFramePrompt = nil
        let bounds = editRange
        if showingEffects {
            let spans = scene.backgroundColorTweens.ranges.filter { bounds.overlaps($0.fromFrame...$0.toFrame) }
            if spans.isEmpty {
                selectEffect(.none, 0)
                return
            }
            guard commitTimeline() else { return }
            for span in spans {
                _ = scene.backgroundColorTweens.removeExact(from: span.fromFrame, to: span.toFrame, channel: .color)
            }
            showToast("Tweening removed")
            return
        }
        guard canMutateBackground else {
            showToast("Locked")
            return
        }
        let removesTween = navMode == .range && scene.backgroundTweens.ranges.contains {
            bounds.overlaps($0.fromFrame...$0.toFrame)
        }
        guard removesTween || bounds.contains(where: { !scene.frames[$0].bgMove.isZero }) else { return }
        guard commitTimeline() else { return }
        if removesTween, removeMotionSpans(in: bounds) { showToast("Tweening removed") }
        applyBgMove(.identity)
    }

    private func openTweenRange() {
        if scene.frames.count < 2 {
            return
        }
        singleFramePrompt = nil
        showingTweenRange = true
    }

    private func sameBackground(at index: Int, as name: String) -> Bool {
        let other = scene.frames[index].bgName ?? SolidBackgrounds.reset
        return name.hasPrefix("#") ? name.caseInsensitiveCompare(other) == .orderedSame : name == other
    }

    private func initialTweenRange(_ name: String) -> ClosedRange<Int> {
        if navMode == .range { return range }
        var end = scene.currentIndex
        while end + 1 < scene.frames.count, sameBackground(at: end + 1, as: name) { end += 1 }
        return scene.currentIndex...end
    }

    private func replacesBackground(in bounds: ClosedRange<Int>, with name: String) -> Bool {
        bounds.contains { !sameBackground(at: $0, as: name) }
    }

    private func tweenWarning(_ bounds: ClosedRange<Int>, _ channel: TweenChannel) -> String? {
        let from = bounds.lowerBound, to = bounds.upperBound
        guard bounds.count >= 3 else { return "Select at least three frames" }
        if channel.includesColor {
            guard scene.frames[from].backgroundEffect.canTween(with: scene.frames[to].backgroundEffect) else {
                return "Can't tween: start and end frames have different color effects"
            }
            if let span = scene.backgroundColorTweens.findIntersecting(from: from, to: to, channel: .color),
               span.fromFrame != from || span.toFrame != to {
                return "This range overlaps another color tween"
            }
        }
        if channel.includesMotion, let span = scene.backgroundTweens.findIntersecting(from: from, to: to),
           span.fromFrame != from || span.toFrame != to {
            return "This range overlaps another motion tween"
        }
        return nil
    }

    private func tweenEasingInitial(_ target: TweenTarget) -> (type: TweenEasing, strength: Float, frequency: Float) {
        let from = target.bounds.lowerBound, to = target.bounds.upperBound
        if target.channel.includesMotion, let span = scene.backgroundTweens.findExact(from: from, to: to) {
            return (span.easingType, span.easingStrength, span.shakeFrequency)
        }
        if target.channel.includesColor, let span = scene.backgroundColorTweens.findExact(from: from, to: to, channel: .color) {
            return (span.easingType, span.easingStrength, span.shakeFrequency)
        }
        return (.NO, Easing.defaultStrength, UnitTweenStorage.defaultShakeFrequency)
    }

    private func commitTween(_ choice: TweenChoice) {
        let target = choice.target
        if let warning = tweenWarning(target.bounds, target.channel) {
            showToast(warning)
            return
        }
        let from = target.bounds.lowerBound, to = target.bounds.upperBound
        var next = scene
        if target.channel.includesColor {
            next.backgroundColorTweens.register(
                fromFrame: from, toFrame: to, easingType: choice.easing,
                easingStrength: choice.strength, shakeFrequency: choice.frequency,
                channel: .color, frameCount: next.frames.count
            )
            guard let span = next.backgroundColorTweens.findExact(from: from, to: to, channel: .color),
                  next.retweenBackgroundColorSpan(span) else {
                showToast("Cannot apply this background color tween")
                return
            }
        }
        if target.channel.includesMotion {
            BackgroundInbetweener.propagate(
                scene: &next, from: from, to: to, bgName: target.bgName,
                easing: choice.easing, strength: choice.strength, shakeFrequency: choice.frequency
            )
        }
        next.currentIndex = to
        guard commitTimeline() else { return }
        scene = next
        clampRange()
    }

    private func performUndo() {
        if !undo.canUndo {
            return
        }
        singleFramePrompt = nil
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
            assertionFailure("BgAnimatorScreen clampRange empty scene")
            return
        }
        if scene.currentIndex < 0 || scene.currentIndex > last {
            assertionFailure("BgAnimatorScreen currentIndex \(scene.currentIndex) out of \(scene.frames.count)")
            return
        }
        let low = min(max(range.lowerBound, 0), last)
        let high = min(max(range.upperBound, low), last)
        range = low...high
    }

    private var currentIndexBinding: Binding<Int> {
        Binding(
            get: { scene.currentIndex },
            set: { newIndex in
                if newIndex < 0 || newIndex >= scene.frames.count {
                    assertionFailure("BgAnimatorScreen currentIndex \(newIndex) out of \(scene.frames.count)")
                    return
                }
                let source = scene.currentIndex
                if bgHold.fingers > 0, newIndex != source {
                    if source < 0 || source >= scene.frames.count {
                        assertionFailure("BgAnimatorScreen hold-copy source \(source) out of \(scene.frames.count)")
                    } else if scene.isBackgroundPoseLocked(frameIndex: newIndex) {
                        showToast("Locked")
                    } else {
                        prepareBgUndo()
                        guard bgHold.undoArmed else { return }
                        scene.frames[newIndex].bgMove = scene.frames[source].bgMove
                        scene.retweenBackgroundEndpoints(frames: [newIndex])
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
                    bail(SceneLoadError(message: "BgAnimatorScreen frame has no units"))
                    return StickmanUnit(name: "", points: [], edges: [])
                }
                return first
            },
            set: { _ in
                assertionFailure("BgAnimatorScreen canvas is not an editor")
            }
        )
    }
}

/// Finger count for the background hold. A class so a touch does not rebuild the canvas.
private final class BgHold {
    var fingers = 0
    var undoArmed = false
}

/// Android `showThumbContextMenu`: long-press opens a menu with "Apply the background to a range of frames"
/// and (for user-drawn backgrounds only) "Edit".
private struct BackgroundThumbContextMenu: ViewModifier {
    var name: String
    var canApplyRange: Bool
    var onApplyRange: (String) -> Void
    var onEdit: (String) -> Void

    private var isEditable: Bool {
        name.hasPrefix(BackgroundStore.usermadePrefix)
    }

    func body(content: Content) -> some View {
        if canApplyRange || isEditable {
            content.contextMenu {
                if canApplyRange {
                    Button("Apply the background to a range of frames") {
                        onApplyRange(name)
                    }
                }
                if isEditable {
                    Button("Edit") {
                        onEdit(name)
                    }
                }
            }
        } else {
            content
        }
    }
}

private struct BackgroundStrip: View {
    static let colorWidth: CGFloat = 52
    static let pictureWidth: CGFloat = 88
    private static let colorSwatch: CGFloat = 36
    private static let pictureSwatch: CGFloat = 72
    private static let editableMarkerColor = Color(red: 0x99 / 255, green: 0xC9 / 255, blue: 0x3C / 255)

    var names: [String]
    var pictureMode: Bool
    var backgrounds: BackgroundAssets
    var selected: String?
    var canApplyRange: Bool
    var frameColor: (String) -> Color
    var onPick: (String) -> Void
    var onApplyRange: (String) -> Void
    var onEdit: (String) -> Void
    var onAdd: () -> Void

    static func width(pictureMode: Bool) -> CGFloat {
        pictureMode ? pictureWidth : colorWidth
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                ForEach(names, id: \.self) { name in
                    let side = pictureMode ? Self.pictureSwatch : Self.colorSwatch
                    let selectedSwatch = isSelected(name)
                    let isSolid = name.hasPrefix("#")
                    swatchCard(name: name, side: side, isSolid: isSolid)
                        .frame(width: side, height: side)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .overlay {
                            ZStack {
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .strokeBorder(
                                        Color.white.opacity(selectedSwatch ? 1 : 0.75),
                                        lineWidth: selectedSwatch ? 3 : 2
                                    )
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .inset(by: selectedSwatch ? 1.5 : 1)
                                    .strokeBorder(
                                        Color(white: 0.15),
                                        lineWidth: selectedSwatch ? 1.5 : 1
                                    )
                            }
                        }
                        .overlay(alignment: .topTrailing) {
                            if name.hasPrefix(BackgroundStore.usermadePrefix) {
                                Circle()
                                    .fill(Self.editableMarkerColor)
                                    .frame(width: 8, height: 8)
                                    .padding(6)
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .onTapGesture {
                            onPick(name)
                        }
                        .modifier(
                            BackgroundThumbContextMenu(
                                name: name,
                                canApplyRange: canApplyRange,
                                onApplyRange: onApplyRange,
                                onEdit: onEdit
                            )
                        )
                        .accessibilityLabel(name)
                        .accessibilityAddTraits(.isButton)
                }
                if !pictureMode {
                    let side = Self.colorSwatch
                    Button(action: onAdd) {
                        Image(systemName: "plus")
                            .font(.system(size: side * 0.4, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: side, height: side)
                            .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                            .overlay {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.75), lineWidth: 2)
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .inset(by: 1)
                                        .strokeBorder(Color(white: 0.15), lineWidth: 1)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Add color")
                }
            }
            .padding(.top, 70)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity)
        }
        .frame(width: Self.width(pictureMode: pictureMode))
        .frame(maxHeight: .infinity)
        .accessibilityIdentifier("background colors")
    }

    @ViewBuilder
    private func swatchCard(name: String, side: CGFloat, isSolid: Bool) -> some View {
        if isSolid {
            swatch(name)
                .frame(width: side, height: side)
        } else {
            let colorBarHeight: CGFloat = 6
            let separatorHeight: CGFloat = 1
            let imageHeight = side - colorBarHeight - separatorHeight * 2
            VStack(spacing: 0) {
                swatch(name)
                    .frame(width: side, height: imageHeight)
                    .clipped()
                Color.black
                    .frame(width: side, height: separatorHeight)
                frameColor(name)
                    .frame(width: side, height: colorBarHeight)
                Color.black
                    .frame(width: side, height: separatorHeight)
            }
        }
    }

    @ViewBuilder
    private func swatch(_ name: String) -> some View {
        if name.hasPrefix("#"), let rgba = HexRGB.parse(name) {
            Color(red: rgba.r, green: rgba.g, blue: rgba.b, opacity: rgba.a)
        } else if name.hasPrefix("#") {
            Color.white
        } else if let image = backgrounds.image(for: name) {
            Image(decorative: image, scale: 1)
                .resizable()
                .scaledToFill()
        } else {
            Color.white
        }
    }

    private func isSelected(_ name: String) -> Bool {
        guard let selected else {
            return false
        }
        if !name.hasPrefix("#") || !selected.hasPrefix("#") {
            return name == selected
        }
        guard let a = HexRGB.parse(name), let b = HexRGB.parse(selected) else {
            return name == selected
        }
        return a.r == b.r && a.g == b.g && a.b == b.b && a.a == b.a
    }
}

struct FlexColorPickerSheet: UIViewControllerRepresentable {
    var initial: UIColor
    var onApply: (UIColor) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onApply: onApply)
    }

    func makeUIViewController(context: Context) -> UINavigationController {
        let picker = DefaultColorPickerViewController()
        picker.selectedColor = initial
        picker.delegate = context.coordinator
        picker.title = "Color"
        picker.navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .cancel,
            target: context.coordinator,
            action: #selector(Coordinator.cancel)
        )
        picker.navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "Apply",
            style: .done,
            target: context.coordinator,
            action: #selector(Coordinator.apply)
        )
        context.coordinator.picker = picker
        let nav = UINavigationController(rootViewController: picker)
        context.coordinator.navigation = nav
        return nav
    }

    func updateUIViewController(_ uiViewController: UINavigationController, context: Context) {
        context.coordinator.onApply = onApply
        context.coordinator.navigation = uiViewController
        if let picker = uiViewController.viewControllers.first as? DefaultColorPickerViewController {
            context.coordinator.picker = picker
            picker.delegate = context.coordinator
        }
    }

    final class Coordinator: NSObject, ColorPickerDelegate {
        var onApply: (UIColor) -> Void
        weak var picker: DefaultColorPickerViewController?
        weak var navigation: UINavigationController?

        init(onApply: @escaping (UIColor) -> Void) {
            self.onApply = onApply
        }

        func colorPicker(
            _ colorPicker: ColorPickerController,
            confirmedColor: UIColor,
            usingControl: ColorControl
        ) {
            onApply(confirmedColor)
        }

        @objc func apply() {
            guard let picker else {
                assertionFailure("FlexColorPickerSheet Apply with no picker")
                return
            }
            onApply(picker.selectedColor)
        }

        @objc func cancel() {
            navigation?.dismiss(animated: true)
        }
    }
}
