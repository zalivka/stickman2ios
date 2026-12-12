import BonePaper
import SwiftUI

struct SkeletonScreen: View {
    enum Source {
        case custom(CustomItems.Item)
        case template(Item)
        case unit(StickmanUnit)
    }

    enum SaveMode {
        case saveAs(prefill: String?)
        case inPlace(systemName: String, displayName: String)
    }

    let title: String
    let source: Source
    let saveMode: SaveMode
    let structureLocked: Bool
    let lockedSystemNames: Set<String>
    var onSaved: ((String) -> Void)?
    @State private var scene: StickmanScene?
    @State private var assets: UnitAssets?
    /// The archive the item came from. Saving copies non-bone entries; bone PNGs come from live bitmaps.
    @State private var sourceZip: Data?
    @State private var toolsPanel: SkeletonToolsPanel = .bones
    @State private var showingMenu = false
    @State private var boneCreateHoldMode = false
    @State private var shiftHoldMode = false
    @State private var toast = ""
    @State private var selectedPointId: Int?
    @State private var layerEpoch = 0
    @State private var exposeVacantPoints = false
    @State private var previewTicket: PreviewTicket?
    @State private var showingSettings = false
    @State private var showingSave = false
    @State private var bonePaperEdit: BonePaperEdit?
    @State private var editSession = SkeletonEditSession()
    @State private var canUndo = false
    @State private var canRedo = false
    @State private var pointProps: PointPropsEdit?
    @State private var boneSplit: BoneSplitDraft?
    @Environment(\.dismiss) private var dismiss

    init(item: CustomItems.Item, lockedSystemNames: Set<String> = []) {
        title = item.name
        source = .custom(item)
        saveMode = .saveAs(prefill: nil)
        structureLocked = false
        self.lockedSystemNames = lockedSystemNames
        onSaved = nil
    }

    init(template: Item, lockedSystemNames: Set<String> = []) {
        title = template.humanName
        source = .template(template)
        saveMode = .saveAs(prefill: nil)
        structureLocked = false
        self.lockedSystemNames = lockedSystemNames
        onSaved = nil
    }

    init(title: String, unit: StickmanUnit, lockedSystemNames: Set<String> = []) {
        self.title = title
        source = .unit(unit)
        saveMode = .saveAs(prefill: nil)
        structureLocked = false
        self.lockedSystemNames = lockedSystemNames
        onSaved = nil
    }

    init(editCustom item: CustomItems.Item, onSaved: ((String) -> Void)? = nil) {
        title = item.name
        source = .custom(item)
        saveMode = .inPlace(systemName: item.systemName, displayName: item.name)
        structureLocked = true
        lockedSystemNames = []
        self.onSaved = onSaved
    }

    init(editPackItem item: Item, lockedSystemNames: Set<String> = [], onSaved: ((String) -> Void)? = nil) {
        title = item.humanName
        source = .template(item)
        saveMode = .saveAs(prefill: item.systemName + "_copy")
        structureLocked = false
        self.lockedSystemNames = lockedSystemNames
        self.onSaved = onSaved
    }

    var body: some View {
        ZStack(alignment: .leading) {
            if let scene, let assets {
                SkeletonCanvas(
                    unit: unitBinding,
                    assets: assets,
                    sceneWidth: scene.width,
                    sceneHeight: scene.height,
                    mode: .skeleton,
                    editSession: editSession,
                    selectedPointId: $selectedPointId,
                    boneSplit: $boneSplit,
                    layerEpoch: layerEpoch,
                    exposeVacantPoints: exposeVacantPoints,
                    structureLocked: structureLocked,
                    onPrepareUndo: { prepareUndo() },
                    onApplyBoneShift: applyBoneShift
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            HStack(spacing: 0) {
                SkeletonLeftPanel(
                    panel: toolsPanel,
                    onMenu: toggleMenu,
                    onSelect: { next in
                        if next != .bones {
                            setHoldMode(false)
                            setBoneSplit(nil)
                        }
                        if next != .draw {
                            setShiftHold(false)
                        }
                        toolsPanel = next
                    },
                    menuActivated: showingMenu,
                    editEnabled: canEditBone,
                    onEdit: openBonePaper,
                    canUndo: canUndo,
                    onUndo: performUndo,
                    canRedo: canRedo,
                    onRedo: performRedo
                )
                if toolsPanel == .bones {
                    SkeletonSecondaryPanel(
                        accent: SkeletonChrome.bonesAccent,
                        content: .bones(
                            structureLocked: structureLocked,
                            onBoneHoldStart: {
                                setBoneSplit(nil)
                                setHoldMode(true)
                            },
                            onBoneHoldEnd: { setHoldMode(false) },
                            onProps: {
                                setBoneSplit(nil)
                                openPointProps()
                            },
                            canProps: selectedPointId != nil,
                            onSplit: startBoneSplit,
                            canSplit: canSplitBone,
                            onDelete: {
                                setBoneSplit(nil)
                                deleteSelected()
                            },
                            onMoveDown: { moveSelected(up: false) },
                            onMoveUp: { moveSelected(up: true) }
                        )
                    )
                } else if toolsPanel == .draw {
                    SkeletonSecondaryPanel(
                        accent: SkeletonChrome.drawAccent,
                        content: .draw(
                            onShiftHoldStart: { setShiftHold(true) },
                            onShiftHoldEnd: { setShiftHold(false) },
                            onClear: clearArtwork
                        )
                    )
                }
                // Keep the open canvas area pass-through for touches under this chrome stack.
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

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

            if showingMenu {
                Color.black.opacity(0.35)
                    .ignoresSafeArea()
                    .onTapGesture { showingMenu = false }
                SkeletonSideMenu(
                    saveLabel: saveMenuLabel,
                    onSaveAs: saveAs,
                    onPreview: openPreview,
                    onSettings: openSettings
                )
                .transition(.move(edge: .leading))
            }
        }
        .overlay(alignment: .topLeading) {
            FullscreenBackButton(
                besideMainPanel: false,
                extraLeading: showingMenu ? SideMenu.width : SkeletonChrome.leadingWidth(panel: toolsPanel),
                action: {
                    if showingMenu {
                        showingMenu = false
                    } else {
                        dismiss()
                    }
                }
            )
            .paddingLeadingIsland()
        }
        .overlay(alignment: .trailing) {
            if scene != nil, assets != nil {
                BonesGalleryPanel(
                    bones: galleryBones,
                    highlightedBmName: highlightedBmName,
                    bitmapsOnly: structureLocked,
                    onNewBone: createNewGalleryBone,
                    onAttach: attachBone,
                    onEdit: editGalleryBone
                )
                .paddingTrailingIsland()
            }
        }
        .overlay(alignment: .topTrailing) {
            if let banner = holdBannerText {
                Text(banner)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.black)
                    .multilineTextAlignment(.trailing)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(SkeletonChrome.holdBanner)
                    .padding(.trailing, 16)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .bottom) {
            if boneSplit != nil {
                boneSplitConfirmBar
                    .padding(.bottom, 24)
            }
        }
        .background(SkeletonCanvas.checkerLight)
        .animation(.easeInOut(duration: 0.2), value: showingMenu)
        .ignoresSafeArea(edges: [.horizontal, .bottom])
        .modifier(StatusBarClearance())
        .accessibilityLabel(title)
        .analyticsScreen("skeleton_editor")
        .onAppear(perform: loadIfNeeded)
        .fullScreenCover(item: $previewTicket) { _ in
            previewScreen
        }
        .sheet(isPresented: $showingSettings) {
            AppSettingsSheet()
        }
        .sheet(isPresented: $showingSave) {
            SkeletonSaveScreen(
                prefill: saveSheetPrefill,
                lockedSystemNames: lockedSystemNames,
                onClose: { showingSave = false },
                onSaveNew: { name in
                    saveItem(name: name) { savedName in
                        showingSave = false
                        finishSave(systemName: savedName)
                    }
                },
                onOverwrite: { item in
                    saveItemInPlace(systemName: item.systemName, displayName: item.name) { savedName in
                        showingSave = false
                        finishSave(systemName: savedName)
                    }
                }
            )
        }
        .fullScreenCover(item: $bonePaperEdit) { session in
            let _ = AssetsLibrarySheet.configureBonePaperImagePicker()
            BonePaperScreen(
                frames: session.frames,
                initialState: session.initialState,
                boneLength: session.boneLength,
                defaultWidth: session.baseAsset.bitmapWidth,
                defaultHeight: session.baseAsset.bitmapHeight,
                defaultXOffset: session.baseAsset.xOffset,
                defaultYOffset: session.baseAsset.yOffset,
                onion: session.onion,
                onionColor: session.onionColor,
                placement: session.placement,
                onApplyFrames: { exportedFrames, selectedState in
                    applyBonePaper(
                        baseAsset: session.baseAsset,
                        frames: exportedFrames,
                        selectedState: selectedState
                    )
                },
                onClose: session.placement == nil ? nil : {
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        bonePaperEdit = nil
                    }
                }
            )
            .presentationBackground(.clear)
            .analyticsScreen("bonepaper_draw")
        }
        .sheet(item: $pointProps) { draft in
            EditPointDialog(
                isBase: draft.isBase,
                attachable: draft.attachable,
                fixed: draft.fixed,
                stretchable: draft.stretchable,
                canStretch: draft.canStretch
            ) { attachable, fixed, stretchable in
                // Android keeps the stored flag while the checkbox is disabled.
                applyPointProps(
                    id: draft.pointId,
                    attachable: attachable,
                    fixed: fixed,
                    stretchable: draft.canStretch ? stretchable : nil
                )
            }
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    private var galleryBones: [UnitAssets.GalleryBone] {
        _ = layerEpoch
        guard let assets, let unit = optionalUnit else { return [] }
        return assets.galleryBones(unitName: unit.name)
    }

    private var highlightedBmName: String? {
        _ = layerEpoch
        guard let assets, let unit = optionalUnit, let id = selectedPointId else { return nil }
        guard let edge = unit.upperEdge(of: id) else { return nil }
        return assets.bmName(forEdge: edge.from, end: edge.to, unitName: unit.name)
    }

    private var canEditBone: Bool {
        guard let unit = optionalUnit, let id = selectedPointId else { return false }
        return unit.upperEdge(of: id) != nil
    }

    private var canSplitBone: Bool {
        guard let unit = optionalUnit, let id = selectedPointId else { return false }
        guard let edge = unit.upperEdge(of: id),
              let start = unit.point(optionalId: edge.from),
              let end = unit.point(optionalId: edge.to)
        else { return false }
        let unitScale = max(unit.scale, 0.01)
        let length = hypot(end.x - start.x, end.y - start.y) / unitScale
        return length >= BoneSplitDraft.minEndMargin * 2
    }

    private var boneSplitConfirmBar: some View {
        let activeShape = boneSplit?.shape ?? .circle
        return HStack(spacing: 10) {
            HStack(spacing: 12) {
                Button {
                    setBoneSplit(nil)
                } label: {
                    Text("Cancel")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(SkeletonChrome.pane))
                }
                .buttonStyle(.plain)

                Button {
                    applyBoneSplit()
                } label: {
                    Text("Split Bone")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(SkeletonChrome.bonesAccent))
                }
                .buttonStyle(.plain)
            }
            .padding(6)
            .background(Capsule().fill(Color.black.opacity(0.65)))
            .shadow(color: .black.opacity(0.3), radius: 6, y: 2)

            HStack(spacing: 6) {
                splitShapeButton(.circle, icon: "circle", label: "Circle split", active: activeShape == .circle)
                splitShapeButton(.square, icon: "square", label: "Square split", active: activeShape == .square)
                splitShapeButton(.line, icon: "line.diagonal", label: "Line split", active: activeShape == .line)
            }
            .padding(6)
            .background(Capsule().fill(Color.black.opacity(0.65)))
            .shadow(color: .black.opacity(0.3), radius: 6, y: 2)
        }
    }

    private func splitShapeButton(
        _ shape: BoneSplitShape,
        icon: String,
        label: String,
        active: Bool
    ) -> some View {
        Button {
            guard var draft = boneSplit else { return }
            draft.shape = shape
            setBoneSplit(draft)
        } label: {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(active ? .black : .white)
                .frame(width: 36, height: 36)
                .background(
                    Circle().fill(active ? SkeletonChrome.bonesAccent : SkeletonChrome.pane)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private struct BonePaperEdit: Identifiable {
        let id = UUID()
        let baseAsset: UnitAssets.EdgeAsset
        let frames: [BonePaperFrameInput]
        let initialState: Int
        let boneLength: CGFloat
        let onion: CGImage?
        let onionColor: CGImage?
        let placement: BonePaperPlacement?
    }

    /// Present-attempt marker: existence means the fatal preview guards already passed.
    private struct PreviewTicket: Identifiable {
        let id = UUID()
    }

    private struct PointPropsEdit: Identifiable {
        var id: Int { pointId }
        let pointId: Int
        let isBase: Bool
        let attachable: Attachable
        let fixed: Bool
        let stretchable: Bool
        /// False for the base and for points on a kinematic chain (Android `EditPointDialog`).
        let canStretch: Bool
    }

    private func openBonePaper() {
        setBoneSplit(nil)
        guard let unit = optionalUnit else {
            bail("edit with no unit")
            return
        }
        guard let id = selectedPointId, let edge = unit.upperEdge(of: id) else {
            bail("edit with no selected edge")
            return
        }
        openBonePaper(from: edge.from, to: edge.to)
    }

    /// Android gallery long-press Edit: Kurwa for that picture; onion if some edge uses it.
    private func editGalleryBone(_ bmName: String) {
        guard let unit = optionalUnit, let assets else {
            bail("gallery edit with no unit")
            return
        }
        if bmName.isEmpty {
            bail("gallery edit empty bmName")
            return
        }
        if let ends = assets.firstEdgeUsing(bmName: bmName, unitName: unit.name) {
            openBonePaper(from: ends.start, to: ends.end)
            return
        }
        guard let asset = assets.firstAsset(bmName: bmName, unitName: unit.name) else {
            bail("gallery edit unknown bm '\(bmName)'")
            return
        }
        let stateList = assets.stateAssets(forBmName: bmName, unitName: unit.name)
        presentBonePaper(
            baseAsset: asset,
            stateAssets: stateList.isEmpty ? [asset] : stateList,
            initialState: unit.assetsState,
            length: UnitAssets.defaultBoneLength,
            onion: nil,
            onionColor: nil,
            placement: nil
        )
    }

    private func openBonePaper(from: Int, to: Int) {
        guard let unit = optionalUnit, let assets else {
            bail("edit with no unit")
            return
        }
        guard let startPt = unit.point(optionalId: from), let endPt = unit.point(optionalId: to) else {
            bail("edit missing points \(from)/\(to)")
            return
        }
        if unit.scale <= 0 {
            bail("scale is \(unit.scale)")
            return
        }
        // PNG offsets are item-pixel units. Scene points already include unit.scale
        // (Android skeleton editor stores unscaled model coords, so getLength() is 1:1).
        let length = hypot(endPt.x - startPt.x, endPt.y - startPt.y) / unit.scale
        guard let defaultAsset = assets.ensureDrawable(
            start: from,
            end: to,
            unitName: unit.name,
            length: length
        ) else {
            bail("cannot allocate an empty picture")
            return
        }
        let drawnKey = UnitAssets.EdgeKey(
            unitName: UnitAssets.removeNumber(unit.name),
            start: from,
            end: to,
            flipped: unit.flipped
        )
        let activeAsset = assets.getDrawable(drawnKey, state: unit.assetsState) ?? defaultAsset
        let stateList = assets.stateAssets(for: drawnKey)
        let start = CGPoint(x: -activeAsset.xOffset, y: -activeAsset.yOffset)
        let nativeFlipped = activeAsset.nativeFlipped
        let mirror = FeatureFlags.bonePaperKeepsBoneAngle && unit.flipped && !nativeFlipped
        // A failed onion preview does not block editing; the drawer opens without it.
        let overlay = try? SkeletonOnion.worldOverlay(
            unit: unit,
            assets: assets,
            excludeFrom: from,
            excludeTo: to,
            worldSize: BonePaperScreen.worldSide,
            pngWidth: activeAsset.bitmapWidth,
            pngHeight: activeAsset.bitmapHeight,
            boneStartPNG: start,
            mirror: mirror
        )
        layerEpoch += 1
        presentBonePaper(
            baseAsset: activeAsset,
            stateAssets: stateList.isEmpty ? [activeAsset] : stateList,
            initialState: unit.assetsState,
            length: length,
            onion: overlay?.pale,
            onionColor: overlay?.color,
            placement: FeatureFlags.bonePaperKeepsBoneAngle
                ? bonePaperPlacement(start: startPt, end: endPt, mirror: mirror, unitScale: unit.scale)
                : nil
        )
    }

    private func bonePaperPlacement(start: StickmanPoint, end: StickmanPoint, mirror: Bool, unitScale: CGFloat) -> BonePaperPlacement? {
        guard let layout = editSession.layout else {
            print("SkeletonScreen '\(title)' placement before the canvas laid out; opening without placement")
            return nil
        }
        let joint = layout.screenPoint(x: start.x, y: start.y)
        return BonePaperPlacement(
            jointScreen: CGPoint(
                x: editSession.canvasOrigin.x + joint.x,
                y: editSession.canvasOrigin.y + joint.y
            ),
            angle: atan2(end.y - start.y, end.x - start.x),
            mirror: mirror,
            pointsPerPixel: layout.scale * unitScale
        )
    }

    /// Android gallery NEW BONE: dummy picture at `DEFAULT_LENGTH`, then Kurwa with pen.
    private func createNewGalleryBone() {
        guard let unit = optionalUnit, let assets else {
            bail("new bone with no unit")
            return
        }
        prepareUndo(includeAssets: true)
        let length = UnitAssets.defaultBoneLength
        guard let asset = assets.createEmptyGalleryBone(unitName: unit.name, length: length) else {
            bail("cannot allocate a gallery bone")
            return
        }
        layerEpoch += 1
        presentBonePaper(
            baseAsset: asset,
            stateAssets: [asset],
            initialState: 0,
            length: length,
            onion: nil,
            onionColor: nil,
            placement: nil
        )
    }

    private func presentBonePaper(
        baseAsset: UnitAssets.EdgeAsset,
        stateAssets: [UnitAssets.EdgeAsset],
        initialState: Int,
        length: CGFloat,
        onion: CGImage?,
        onionColor: CGImage?,
        placement: BonePaperPlacement?
    ) {
        let limit = BonePaperScreen.worldSide
        for item in stateAssets {
            let width = item.bitmapWidth
            let height = item.bitmapHeight
            if width > limit || height > limit {
                showToast("This picture is too big (\(width)×\(height)). Maximum side is \(limit).")
                return
            }
        }
        let config = (optionalUnit.flatMap { assets?.drawingConfig(for: $0.name) }) ?? BonePaperDrawingConfig()
        let frameInputs = stateAssets.map { item in
            let sourceImage = assets?.fullResolutionBitmap(for: item) ?? item.bitmap
            return BonePaperFrameInput(
                state: item.state,
                weight: item.weight,
                source: sourceImage,
                buffer: validatedBuffer(asset: item),
                mask: validatedMask(asset: item),
                xOffset: item.xOffset,
                yOffset: item.yOffset,
                drawingConfig: config
            )
        }
        let edit = BonePaperEdit(
            baseAsset: baseAsset,
            frames: frameInputs,
            initialState: initialState,
            boneLength: length,
            onion: onion,
            onionColor: onionColor,
            placement: placement
        )
        var transaction = Transaction()
        transaction.disablesAnimations = placement != nil
        withTransaction(transaction) {
            bonePaperEdit = edit
        }
    }

    /// Decoded paint buffer for `asset`, or nil with a log when it is missing or stale.
    /// Nil reopens from the upscaled 1x path, same as before this feature.
    private func validatedBuffer(asset: UnitAssets.EdgeAsset) -> CGImage? {
        let sample = BonePaperDocument.sample
        let baseW = asset.bitmapWidth
        let baseH = asset.bitmapHeight
        if let sidecar = asset.sidecarImage,
           sidecar.width == baseW * sample,
           sidecar.height == baseH * sample {
            return sidecar
        }
        guard let data = asset.paintBuffer, !data.isEmpty else { return nil }
        guard let image = UnitAssets.pngImage(from: data) else {
            print("SkeletonScreen '\(title)' dropped unreadable paint buffer for '\(asset.bmName)'")
            return nil
        }
        guard image.width == baseW * sample,
              image.height == baseH * sample else {
            print("SkeletonScreen '\(title)' dropped paint buffer for '\(asset.bmName)': \(image.width)x\(image.height) != \(baseW * sample)x\(baseH * sample)")
            return nil
        }
        return image
    }

    /// Decoded mask sidecar for `asset`, or nil when none was saved or dimensions do not match `bitmap * sample`.
    private func validatedMask(asset: UnitAssets.EdgeAsset) -> CGImage? {
        let sample = BonePaperDocument.sample
        let baseW = asset.bitmapWidth
        let baseH = asset.bitmapHeight
        if let mask = asset.maskImage,
           mask.width == baseW * sample,
           mask.height == baseH * sample {
            return mask
        }
        guard let data = asset.maskBuffer, !data.isEmpty else { return nil }
        guard let image = UnitAssets.pngImage(from: data) else {
            print("SkeletonScreen '\(title)' dropped unreadable mask buffer for '\(asset.bmName)'")
            return nil
        }
        guard image.width == baseW * sample,
              image.height == baseH * sample else {
            print("SkeletonScreen '\(title)' dropped mask buffer for '\(asset.bmName)': \(image.width)x\(image.height) != \(baseW * sample)x\(baseH * sample)")
            return nil
        }
        return image
    }

    private func applyBonePaper(
        baseAsset: UnitAssets.EdgeAsset,
        frames: [BonePaperFrameExport],
        selectedState: Int
    ) {
        guard let assets else {
            bail("apply with no assets")
            return
        }
        prepareUndo(includeAssets: true)
        do {
            try assets.replaceBoneFrames(
                baseAsset: baseAsset,
                frameExports: frames
            )
            if var unit = optionalUnit {
                if let activeExport = frames.first(where: { $0.state == selectedState }) ?? frames.last {
                    assets.setDrawingConfig(activeExport.export.drawingConfig, for: unit.name)
                }
                unit.assetsState = selectedState
                writeUnit(unit)
            }
        } catch {
            showToast("Could not apply the picture: \(ItemLoadError.text(error))")
            return
        }
        layerEpoch += 1
    }

    private var holdBannerText: String? {
        if boneCreateHoldMode {
            return "Hold the button and drag from a point to add a bone"
        }
        if shiftHoldMode {
            return "Hold the button and drag the bone picture"
        }
        return nil
    }

    private func setHoldMode(_ on: Bool) {
        editSession.boneCreateHoldMode = on
        boneCreateHoldMode = on
    }

    private func setShiftHold(_ on: Bool) {
        editSession.shiftHoldMode = on
        shiftHoldMode = on
    }

    private func setBoneSplit(_ draft: BoneSplitDraft?) {
        editSession.setBoneSplit(draft)
        boneSplit = draft
    }

    private func startBoneSplit() {
        guard let unit = optionalUnit, let assets, let id = selectedPointId else { return }
        guard let edge = unit.upperEdge(of: id),
              let start = unit.point(optionalId: edge.from),
              let end = unit.point(optionalId: edge.to)
        else { return }
        let unitScale = max(unit.scale, 0.01)
        let length = hypot(end.x - start.x, end.y - start.y) / unitScale
        guard length >= BoneSplitDraft.minEndMargin * 2 else {
            showToast("Bone is too short to split")
            return
        }
        let t = BoneSplitDraft.clampT(0.5, boneLength: length)
        let splitDist = t * length
        let key = UnitAssets.EdgeKey(
            unitName: UnitAssets.removeNumber(unit.name),
            start: edge.from,
            end: edge.to,
            flipped: false
        )
        let radius: CGFloat
        if let asset = assets.getDrawable(key, state: unit.assetsState) {
            radius = BoneSplitDraft.clampRadius(
                BonePictureSplit.defaultRadius(
                    bitmap: assets.fullResolutionBitmap(for: asset),
                    xOffset: asset.xOffset,
                    yOffset: asset.yOffset,
                    splitDistance: splitDist,
                    boneLength: length
                ),
                boneLength: length
            )
        } else {
            radius = BoneSplitDraft.clampRadius(min(max(length * 0.18, 8), 60), boneLength: length)
        }
        setBoneSplit(
            BoneSplitDraft(
                edgeFrom: edge.from,
                edgeTo: edge.to,
                t: t,
                radius: radius
            )
        )
    }

    private func applyBoneSplit() {
        guard var unit = optionalUnit, let assets, let draft = boneSplit else { return }
        guard let start = unit.point(optionalId: draft.edgeFrom),
              let end = unit.point(optionalId: draft.edgeTo)
        else {
            setBoneSplit(nil)
            return
        }
        let unitScale = max(unit.scale, 0.01)
        let length = hypot(end.x - start.x, end.y - start.y) / unitScale
        let splitDistance = draft.t * length

        prepareUndo(includeAssets: true)
        do {
            let midId = try unit.splitEdge(from: draft.edgeFrom, to: draft.edgeTo, t: draft.t)
            try assets.splitEdgeAssets(
                from: draft.edgeFrom,
                mid: midId,
                to: draft.edgeTo,
                unitName: unit.name,
                splitDistance: splitDistance,
                radius: draft.radius,
                shape: draft.shape
            )
            setBoneSplit(nil)
            writeUnit(unit)
            selectedPointId = midId
            editSession.select(midId)
            layerEpoch += 1
        } catch {
            setBoneSplit(nil)
            showToast("Could not split bone: \(ItemLoadError.text(error))")
        }
    }

    private func clearArtwork() {
        guard let unit = optionalUnit, let assets else {
            bail("clear with no unit")
            return
        }
        guard let id = selectedPointId, let edge = unit.upperEdge(of: id) else {
            showToast("Select a point")
            return
        }
        prepareUndo(includeAssets: true)
        assets.clearEdgeArtwork(start: edge.from, end: edge.to, unitName: unit.name)
        layerEpoch += 1
    }

    private func applyBoneShift(from: Int, to: Int, dx: CGFloat, dy: CGFloat) {
        guard let unit = optionalUnit, let assets else {
            bail("shift with no unit")
            return
        }
        guard let bmName = assets.bmName(forEdge: from, end: to, unitName: unit.name) else {
            return
        }
        prepareUndo(includeAssets: true)
        assets.applyShift(bmName: bmName, dx: dx, dy: dy)
        layerEpoch += 1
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

    /// Log, toast, and close the screen: an unexpected state that used to be
    /// `fatalError` now ends the session instead of killing the app.
    private func bail(_ text: String) {
        print("SkeletonScreen '\(title)': \(text)")
        showToast(text)
        DispatchQueue.main.async { dismiss() }
    }

    private func bail(_ error: Error) {
        bail(ItemLoadError.text(error))
    }

    private func attachBone(_ bmName: String) {
        guard var unit = optionalUnit, let assets else { return }
        guard let parentId = selectedPointId else {
            pulseVacantPoints()
            return
        }
        prepareUndo(includeAssets: true)
        let newId: Int
        do {
            newId = try unit.addGalleryBonePoint(parentId: parentId, length: UnitAssets.defaultBoneLength)
        } catch {
            bail(error)
            return
        }
        assets.attachBone(bmName: bmName, toEdge: parentId, end: newId, unitName: unit.name)
        writeUnit(unit)
        selectedPointId = newId
        editSession.select(newId)
        layerEpoch += 1
    }

    /// Android Handler pulse: on 0, off 200, on 400, off 600.
    private func pulseVacantPoints() {
        Task { @MainActor in
            let steps: [(Bool, UInt64)] = [
                (true, 0),
                (false, 200_000_000),
                (true, 200_000_000),
                (false, 200_000_000),
            ]
            for (on, delay) in steps {
                if delay > 0 {
                    try? await Task.sleep(nanoseconds: delay)
                }
                exposeVacantPoints = on
                editSession.setExposeVacantPoints(on)
            }
        }
    }

    private func openPointProps() {
        guard let unit = optionalUnit, let id = selectedPointId else {
            return
        }
        guard let point = unit.point(optionalId: id) else {
            return
        }
        pointProps = PointPropsEdit(
            pointId: id,
            isBase: point.isBase,
            attachable: point.attachable,
            fixed: point.fixed,
            stretchable: point.stretchable,
            canStretch: !point.isBase && !unit.kinematicChainPointIds().contains(id)
        )
    }

    private func applyPointProps(
        id: Int,
        attachable: Attachable,
        fixed: Bool,
        stretchable: Bool?
    ) {
        guard var unit = optionalUnit else {
            bail("point props with no unit")
            return
        }
        prepareUndo()
        do {
            try unit.applyPointProps(id: id, attachable: attachable, fixed: fixed, stretchable: stretchable)
        } catch {
            bail(error)
            return
        }
        writeUnit(unit)
        layerEpoch += 1
    }

    private func deleteSelected() {
        guard var unit = optionalUnit, let id = selectedPointId else { return }
        guard let point = unit.point(optionalId: id) else {
            return
        }
        if point.isBase {
            return
        }
        prepareUndo(includeAssets: true)
        do {
            try unit.deletePointSubtree(id: id)
        } catch {
            bail(error)
            return
        }
        selectedPointId = nil
        writeUnit(unit)
        layerEpoch += 1
    }

    private func moveSelected(up: Bool) {
        guard let unit = optionalUnit, let id = selectedPointId, let assets else { return }
        guard let edge = unit.upperEdge(of: id) else { return }
        prepareUndo(includeAssets: true)
        if assets.moveEdgeOrder(unitName: unit.name, start: edge.from, end: edge.to, moveUp: up) {
            layerEpoch += 1
        }
    }

    private var optionalUnit: StickmanUnit? {
        guard let scene, let frame = scene.currentFrameOrNil, !frame.units.isEmpty else { return nil }
        return frame.units[0]
    }

    private func captureUndoEntry(includeAssets: Bool) -> SkeletonUndo.Entry? {
        guard let unit = optionalUnit else {
            return nil
        }
        let snap: UnitAssets.Snapshot?
        if includeAssets {
            guard let assets else {
                return nil
            }
            snap = assets.snapshot()
        } else {
            snap = nil
        }
        return SkeletonUndo.Entry(unit: unit, selectedPointId: selectedPointId, assets: snap)
    }

    private func applyUndoEntry(_ entry: SkeletonUndo.Entry) {
        if let snap = entry.assets {
            guard let assets else {
                bail("undo with no assets")
                return
            }
            assets.restore(snap)
        }
        writeUnit(entry.unit)
        selectedPointId = entry.selectedPointId
        editSession.select(entry.selectedPointId)
        layerEpoch += 1
    }

    private func prepareUndo(includeAssets: Bool = false) {
        guard let entry = captureUndoEntry(includeAssets: includeAssets) else {
            return
        }
        editSession.undo.push(unit: entry.unit, selectedPointId: entry.selectedPointId, assets: entry.assets)
        refreshUndoChrome(async: true)
    }

    private func performUndo() {
        setBoneSplit(nil)
        guard let previous = editSession.undo.peek() else {
            return
        }
        guard let current = captureUndoEntry(includeAssets: previous.assets != nil) else {
            return
        }
        _ = editSession.undo.pop()
        editSession.undo.setRedo(current)
        applyUndoEntry(previous)
        refreshUndoChrome(async: false)
    }

    private func performRedo() {
        setBoneSplit(nil)
        guard let next = editSession.undo.takeRedo() else {
            return
        }
        guard let current = captureUndoEntry(includeAssets: next.assets != nil) else {
            editSession.undo.setRedo(next)
            return
        }
        editSession.undo.push(unit: current.unit, selectedPointId: current.selectedPointId, assets: current.assets)
        applyUndoEntry(next)
        refreshUndoChrome(async: false)
    }

    private func refreshUndoChrome(async: Bool) {
        let nextUndo = editSession.undo.canUndo
        let nextRedo = editSession.undo.canRedo
        if canUndo == nextUndo && canRedo == nextRedo {
            return
        }
        let apply = {
            canUndo = nextUndo
            canRedo = nextRedo
        }
        if async {
            DispatchQueue.main.async(execute: apply)
        } else {
            apply()
        }
    }

    private func writeUnit(_ unit: StickmanUnit) {
        guard var loaded = scene else {
            bail("has no scene loaded")
            return
        }
        let frameIndex = loaded.currentIndex
        loaded.frames[frameIndex].units[0] = unit
        scene = loaded
    }

    private func toggleMenu() {
        setBoneSplit(nil)
        showingMenu.toggle()
    }

    private func openPreview() {
        showingMenu = false
        guard let scene, let frame = scene.currentFrameOrNil, assets != nil else {
            bail("preview before load")
            return
        }
        if frame.units.isEmpty {
            bail("preview with no unit")
            return
        }
        // Android SkeletonActivity.readyToSave: a base point alone is not a bone.
        if frame.units[0].points.count < 2 {
            showToast("Add more points")
            return
        }
        previewTicket = PreviewTicket()
    }

    private func openSettings() {
        showingMenu = false
        showingSettings = true
    }

    private var previewScreen: some View {
        guard let scene, let frame = scene.currentFrameOrNil, let assets else {
            // Cover content is only built while previewTicket exists, which openPreview
            // sets only after these checks; the fallback just avoids a fatalError.
            bail("preview cover with no scene")
            return AnyView(Color.clear)
        }
        if frame.units.isEmpty {
            bail("preview with no unit")
            return AnyView(Color.clear)
        }
        return AnyView(
            SkeletonPreviewScreen(
                unit: frame.units[0],
                assets: assets,
                sceneWidth: scene.width,
                sceneHeight: scene.height
            )
        )
    }

    private var saveMenuLabel: String {
        switch saveMode {
        case .inPlace:
            return "Save"
        case .saveAs:
            return "Save as"
        }
    }

    private var saveSheetPrefill: String? {
        switch saveMode {
        case .saveAs(let prefill):
            return prefill
        case .inPlace:
            return nil
        }
    }

    private func finishSave(systemName: String) {
        if let onSaved {
            onSaved(systemName)
            dismiss()
        } else {
            showToast("Saved!")
        }
    }

    private func saveAs() {
        showingMenu = false
        guard let scene, let frame = scene.currentFrameOrNil else {
            bail("save before load")
            return
        }
        guard assets != nil else {
            bail("has no assets to save")
            return
        }
        if frame.units.isEmpty {
            bail("save with no unit")
            return
        }
        if frame.units[0].points.count < 2 {
            showToast("Add more points")
            return
        }
        switch saveMode {
        case .inPlace(let systemName, let displayName):
            saveItemInPlace(systemName: systemName, displayName: displayName) { savedName in
                finishSave(systemName: savedName)
            }
        case .saveAs:
            showingSave = true
        }
    }

    private func saveItem(name: String, then finish: @escaping (String) -> Void) {
        prepareSave(isNew: true) { unit, assets, source, images in
            let url = try ItemSaver.save(
                unit: unit,
                assets: assets,
                source: source,
                name: name,
                thumb: images.thumb,
                poster: images.poster
            )
            return url.deletingPathExtension().lastPathComponent
        } then: { savedName in
            finish(savedName)
        }
    }

    private func saveItemInPlace(
        systemName: String,
        displayName: String,
        then finish: @escaping (String) -> Void
    ) {
        prepareSave(isNew: false) { unit, assets, source, images in
            let url = try ItemSaver.saveInPlace(
                unit: unit,
                assets: assets,
                source: source,
                systemName: systemName,
                displayName: displayName,
                thumb: images.thumb,
                poster: images.poster
            )
            return url.deletingPathExtension().lastPathComponent
        } then: { savedName in
            finish(savedName)
        }
    }

    private func prepareSave(
        isNew: Bool,
        write: @escaping (StickmanUnit, UnitAssets, Data?, (thumb: Data, poster: Data)) throws -> String,
        then finish: @escaping (String) -> Void
    ) {
        guard let scene, let frame = scene.currentFrameOrNil else {
            bail("save before load")
            return
        }
        guard let assets else {
            bail("has no assets to save")
            return
        }
        if frame.units.isEmpty {
            bail("save with no unit")
            return
        }
        var unit = frame.units[0]
        // Android `SkeletonActivity.doSave`: IK wins over stretch, so covered flags never
        // reach the saved item — and the editor must show the same thing.
        if unit.clearStretchableOnKinematicChain() {
            writeUnit(unit)
            layerEpoch += 1
            guard let refreshed = optionalUnit else {
                bail("save after clearing stretchable flags lost the unit")
                return
            }
            unit = refreshed
        }
        let bonesCount = unit.edges.count
        let hasBonePaperArt = assets.hasBonePaperArt(unitName: unit.name)
        let source = sourceZip
        let images: (thumb: Data, poster: Data)
        do {
            images = try SceneThumbRenderer.itemPair(unit: unit, assets: assets)
        } catch {
            showingSave = false
            showToast("Could not save: \(ItemLoadError.text(error))")
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let savedName: String
            do {
                savedName = try write(unit, assets, source, images)
            } catch {
                DispatchQueue.main.async {
                    showingSave = false
                    showToast("Could not save: \(ItemLoadError.text(error))")
                }
                return
            }
            DispatchQueue.main.async {
                Analytics.event("custom_item_saved", [
                    "is_new": isNew,
                    "bones_count": bonesCount,
                    "has_bonepaper_art": hasBonePaperArt
                ])
                finish(savedName)
            }
        }
    }

    private func loadIfNeeded() {
        if scene != nil {
            return
        }
        let source = source
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let built = try Self.load(source)
                DispatchQueue.main.async {
                    scene = built.scene
                    assets = built.assets
                    sourceZip = built.zip
                }
            } catch {
                let message = ItemLoadError.text(error)
                DispatchQueue.main.async {
                    ToastCenter.show(message)
                    dismiss()
                }
            }
        }
    }

    private struct Loaded {
        var scene: StickmanScene
        var assets: UnitAssets
        var zip: Data?
    }

    private static func load(_ source: Source) throws -> Loaded {
        switch source {
        case .custom(let item):
            let zip: Data
            do {
                zip = try Data(contentsOf: item.url)
            } catch {
                throw ItemLoadError("SkeletonScreen could not read \(item.url.path): \(error)")
            }
            return try build(zip: zip, defaultScale: 1)
        case .template(let template):
            let zip = try Manifest.shared.itemZip(fullname: template.makeFullName())
            return try build(zip: zip, defaultScale: template.scale)
        case .unit(let unit):
            return Loaded(scene: try ItemConstructor.scene(unit: unit), assets: UnitAssets(), zip: nil)
        }
    }

    private static func build(zip: Data, defaultScale: CGFloat) throws -> Loaded {
        let unit = try ItemLoader.unit(from: zip)
        let assets = UnitAssets()
        // A skeleton with no bone pictures yet is a valid state here, so assets.xml may be absent.
        let names = try ZipStore.namesThrowing(in: zip)
        if names.contains("assets.xml") {
            try assets.loadItemFromArchive(
                zip,
                entryName: UnitAssets.atiEntryName(for: unit.name),
                forceReload: false
            )
        }
        var scale = defaultScale
        if names.contains("meta.txt") {
            let atiScale = try ItemMeta.scale(from: try ZipStore.dataThrowing(named: "meta.txt", in: zip))
            if atiScale > 0.01 {
                scale = atiScale
            }
        }
        return Loaded(scene: try ItemConstructor.scene(unit: unit, scale: scale), assets: assets, zip: zip)
    }

    private var unitBinding: Binding<StickmanUnit> {
        Binding(
            get: {
                guard let scene, let frame = scene.currentFrameOrNil else {
                    bail("has no scene loaded")
                    return StickmanUnit(name: optionalUnit?.name ?? title, points: [], edges: [])
                }
                if frame.units.isEmpty {
                    bail("frame \(frame.id) has no units")
                    return StickmanUnit(name: title, points: [], edges: [])
                }
                return frame.units[0]
            },
            set: { newUnit in
                guard var loaded = scene else {
                    bail("has no scene loaded")
                    return
                }
                let frameIndex = loaded.currentIndex
                if loaded.frames[frameIndex].units.isEmpty {
                    bail("frame \(loaded.frames[frameIndex].id) has no units")
                    return
                }
                loaded.frames[frameIndex].units[0] = newUnit
                scene = loaded
            }
        )
    }
}

#Preview {
    NavigationStack {
        SkeletonScreen(title: "Skeleton", unit: ItemConstructor.spider())
    }
}
