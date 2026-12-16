import BonePaper
import Kingfisher
import SwiftUI
import UIKit

/// Android `OBPracticeMove.InEditor`: pose the character, step through the frames, watch.
private enum TutorialStep {
    /// Everything but the canvas hidden until the first pose drag.
    case move
    /// Frames column shown, hint hole on Next.
    case nextFrame
    /// Posing the remaining frames.
    case animate
    /// Last frame reached: only Play, hint hole on it.
    case play
}

private enum ScenePropsSheet: String, Identifiable {
    case edit
    case customSize
    var id: String { rawValue }
}

private enum ItemEditTicket: Identifiable {
    case custom(unitName: String, item: CustomItems.Item)
    case packItem(unitName: String, item: Item)

    var id: String {
        switch self {
        case .custom(let unitName, let item):
            return "custom:\(unitName):\(item.systemName)"
        case .packItem(let unitName, let item):
            return "pack:\(unitName):\(item.makeFullName())"
        }
    }
}

struct SceneEditorScreen: View {
    @State private var scene: StickmanScene
    @State private var assets: UnitAssets
    @State private var backgrounds: BackgroundAssets
    @State private var mode: DualNavigation.Mode = .frames
    @State private var range: ClosedRange<Int>
    @State private var showingPreview = false
    /// True only for the preview opened from the tutorial Play hint.
    @State private var previewFinishesTutorial = false
    @State private var showingCamera = false
    @State private var showingBackground = false
    @State private var showingAudio = false
    @State private var showingSpeedEffects = false
    @State private var showingTweenRange = false
    @State private var showingTweenEasing = false
    @State private var tweenDraftRange: ClosedRange<Int> = 0...0
    @State private var tweenDraftChannel: TweenChannel = .both
    @State private var tweenApplyRange: ClosedRange<Int>?
    @State private var showingInsert = false
    @State private var showingEditUnit = false
    @State private var showingUnitEffects = false
    @State private var editUnitBackTick = 0
    @State private var showingEditFrame = false
    @State private var showingMenu = false
    @State private var showingSettings = false
    @State private var showingAssetsLibrary = false
    @State private var showingCreateItems = false
    @State private var editableItem: Item?
    @State private var itemEditor: ItemEditTicket?
    @State private var assetsEpoch = 0
    @State private var scenePropsSheet: ScenePropsSheet?
    @State private var selectedUnitName: String?
    @State private var capturedUnitName: String?
    @State private var scaleStartByFrame: [Int: [String: CGFloat]] = [:]
    @State private var stretchHold = false
    @State private var showingSave = false
    @State private var savingProject = false
    @State private var showingSlotsFullAlert = false
    @State private var showingLastSlotAlert = false
    @State private var showingExportLimitAlert = false
    @State private var paywallSource: String? = nil
    @State private var saveName = ""
    @State private var saveError = ""
    @State private var lastSavedName: String?
    @State private var saveToast = ""
    @State private var exportToast: ExportToast?
    /// Background cancel happens off-screen. Show the toast once the editor is visible again.
    @State private var announceCancelOnActive = false
    @State private var showingPhotosDenied = false
    @State private var showingFBF = false
    @State private var showingAdvanced = false
    @State private var showingSetText = false
    @State private var setTextDraft = ""
    @State private var setTextColor = Color.black
    @State private var setTextError = ""
    @State private var showingLeaveAlert = false
    @State private var dismissAfterSave = false
    @State private var openedAt = Date.now

    /// Backing out within this long after open never asks to save.
    private static let leaveGraceSeconds = 10.0
    @State private var savedSceneSnapshot: StickmanScene
    @StateObject private var videoExport = VideoExport()
    @State private var autosaver = SceneAutosaver()
    @ObservedObject private var clipboard = CopyPasteBuffer.shared
    @StateObject private var undo = SceneUndo()
    @State private var frameInsertFlash = 0
    @State private var tutorialStep: TutorialStep?
    @State private var playHintScheduled = false
    @State private var tutorialFallbackScheduled = false
    /// Invalidates pending tutorial hint tasks when the whole scene is replaced.
    @State private var tutorialGeneration = 0
    @State private var tutorialNextPress = 0
    @State private var trailingChromeOverlapped = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    /// Android `MainEditor.SIMPLE_TUTORIAL` — set once Play is pressed from the tutorial hint.
    static let tutorialDoneKey = "simple_tutorial"
    /// Android `PrefUtils.PREF_FIRST_LAUNCH` — the intro auto-opens once on first
    /// launch and never again. Redeemed immediately when it fires, not on completion.
    static let introAutoLaunchKey = "intro_auto_launched"

    init(
        scene: StickmanScene,
        assets: UnitAssets,
        backgrounds: BackgroundAssets = BackgroundAssets(),
        tutorial: Bool = false,
        initialSavedName: String? = nil
    ) {
        _scene = State(initialValue: scene)
        _assets = State(initialValue: assets)
        _backgrounds = State(initialValue: backgrounds)
        if scene.frames.isEmpty {
            _range = State(initialValue: 0...0)
            _tweenDraftRange = State(initialValue: 0...0)
        } else {
            _range = State(
                initialValue: DualNavigation.defaultRange(
                    current: scene.currentIndex,
                    frameCount: scene.frames.count
                )
            )
            _tweenDraftRange = State(
                initialValue: RangePicker.suggestedTweenRange(
                    current: scene.currentIndex,
                    frameCount: scene.frames.count
                )
            )
        }
        _selectedUnitName = State(initialValue: nil)
        _lastSavedName = State(initialValue: initialSavedName)
        _savedSceneSnapshot = State(initialValue: scene)
        _tutorialStep = State(initialValue: tutorial ? .move : nil)
    }

    var body: some View {
        if scene.frames.isEmpty {
            Color.clear
                .onAppear {
                    ToastCenter.show("Scene has no frames")
                    dismiss()
                }
        } else {
            editorReady
                .disabled(savingProject)
                .overlay { if savingProject && !showingSave { ProgressView() } }
                .interactiveDismissDisabled(savingProject)
                .analyticsScreen("scene_editor")
                .onAppear { autosaver.resetInterval() }
        }
    }

    /// A model invariant broke while the editor was live: say so and leave the screen.
    private func bail(_ error: Error) {
        let text = ItemLoadError.text(error)
        print("SceneEditorScreen: \(text)")
        showToast(text)
        DispatchQueue.main.async { dismiss() }
    }

    /// Split out of `body` so the type checker does not solve one expression for the whole screen.
    @ViewBuilder
    private var editorStage: some View {
        if let frame = scene.currentFrameOrNil {
            editorStageContent(frame)
        } else {
            Color.clear.onAppear {
                bail(SceneLoadError(message: "StickmanScene currentIndex \(scene.currentIndex) out of \(scene.frames.count)"))
            }
        }
    }

    private func editorStageContent(_ frame: StickmanFrame) -> some View {
        ZStack(alignment: .leading) {
            HStack(spacing: 0) {
                MainPanel(
                    onPlay: play,
                    onInsert: toggleInsert,
                    onEditUnit: toggleEditUnit,
                    onEditFrame: toggleEditFrame,
                    onUndo: performUndo,
                    undoEnabled: undo.canUndo,
                    onMenu: toggleMenu,
                    insertActivated: showingInsert,
                    editUnitActivated: showingEditUnit,
                    editFrameActivated: showingEditFrame,
                    menuActivated: showingMenu,
                    onlyPlay: tutorialStep != nil,
                    spotlightsPlay: tutorialStep == .play,
                    showsPlay: tutorialStep == nil || tutorialStep == .play
                )
                SkeletonCanvas(
                    unit: frame.units.isEmpty ? nil : unitBinding,
                    frameUnits: frame.units,
                    previousFrameUnits: tutorialStep == nil && scene.currentIndex > 0 && scene.currentIndex <= scene.frames.count ? scene.frames[scene.currentIndex - 1].units : [],
                    assets: assets,
                    backgrounds: backgrounds,
                    bgName: frame.bgName,
                    bgMove: frame.bgMove,
                    cameraMove: frame.cameraMove,
                    sceneWidth: scene.width,
                    sceneHeight: scene.height,
                    currentIndex: scene.currentIndex,
                    stretchHold: $stretchHold,
                    onMessage: { showToast($0) },
                    selectedUnitName: $selectedUnitName,
                    capturedUnitName: $capturedUnitName,
                    layerEpoch: assetsEpoch,
                    onPrepareUndo: prepareSelectionUndo,
                    canMutatePoseFor: { name in
                        rearrangeFrames.contains(scene.currentIndex)
                            && !rearrangeFrames.contains(where: { scene.isPoseLocked(unitName: name, frameIndex: $0) })
                    },
                    onLockedEdit: {
                        if !rearrangeFrames.contains(scene.currentIndex) {
                            return
                        }
                        showToast("Locked")
                    },
                    onPoseEdit: applyCanvasPoseEdit,
                    onPoseEditEnded: {
                        autosaveCheckpoint()
                        scaleStartByFrame.removeAll()
                        do {
                            try retweenSelectedAfterPoseEdit(frames: rearrangeFrames)
                        } catch {
                            bail(error)
                        }
                    },
                    onTryAttach: { scale in
                        tryAttachSelected(sceneScale: scale)
                    },
                    onUnitMoved: tutorialUnitMoved,
                    showsHandlers: tutorialStep == nil,
                    allowsSceneMovements: tutorialStep == nil,
                    onEditError: bail,
                    onTrailingChromeOverlapChange: { trailingChromeOverlapped = $0 }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(SkeletonCanvas.pane)
                .accessibilityIdentifier("editor_canvas")
                .ignoresSafeArea(edges: .bottom)
                .overlay(alignment: .bottom) {
                    if UIDevice.current.userInterfaceIdiom != .pad,
                       showingEditUnit,
                       showingUnitEffects,
                       let selectedUnit,
                       selectedUnit.effect.kind != .none {
                        CameraEffectPowerBar(
                            effect: selectedUnit.effect,
                            locked: scene.isColorLocked(unitName: selectedUnit.name, frameIndex: scene.currentIndex),
                            onPowerDragBegan: prepareSelectionUndo,
                            onPowerChanged: previewSelectedEffectPower,
                            onPowerEnded: {
                                _ = commitSelectedEffectPower(selectedUnit.effect.power)
                            }
                        )
                        .padding(.leading, UnitPropertiesPanel.effectsWidth + 12)
                        .padding(.trailing, SeekFramesBar.barWidth + 12)
                        .padding(.bottom, 10)
                        .paddingBottomSafeArea()
                    }
                }
            }
            if showingInsert {
                ItemChooserPanel(
                    onPick: insert,
                    onClose: { showingInsert = false },
                    onCreateItems: {
                        autosaveCheckpoint()
                        Analytics.event("item_constructor_opened", ["source": "editor"])
                        showingCreateItems = true
                    }
                )
                .equatable()
                .padding(.leading, MainPanel.width)
                .paddingLeadingIsland()
            }
            if showingEditFrame {
                FrameOpsPanel(
                    canDelete: scene.canDeleteFrames(at: rearrangeFrames),
                    canPaste: clipboard.hasFrames,
                    onAdd: addFrame,
                    onDelete: deleteSelectedFrames,
                    onCopy: copySelectedFrames,
                    onPaste: pasteFrames
                )
                .padding(.leading, MainPanel.width)
                .paddingLeadingIsland()
            }
            if showingEditUnit {
                Group {
                    if let selectedUnit {
                        UnitPropertiesPanel(
                            unit: selectedUnit,
                            assets: assets,
                            availableStates: assets.states(for: selectedUnit.name),
                            animationActive: fbfActive(for: selectedUnit.name),
                            onDeselect: { selectedUnitName = nil },
                            onDelete: deleteSelectedUnit,
                            onFlip: flipSelectedUnit,
                            onDetach: detachSelectedUnit,
                            onMoveForward: { moveSelectedUnit(forward: true) },
                            onMoveBackward: { moveSelectedUnit(forward: false) },
                            canMoveForward: canMoveSelectedUnit(forward: true),
                            canMoveBackward: canMoveSelectedUnit(forward: false),
                            onSelectState: setSelectedUnitState,
                            onOpenAnimation: { showingFBF = true },
                            onCopy: copySelectedUnit,
                            onEditItem: selectedUnit.unitType != .bubble && editableItem != nil ? { openItemEditor() } : nil,
                            onSetText: selectedUnit.unitType == .bubble ? { openSetText() } : nil,
                            poseLocked: scene.isPoseLocked(
                                unitName: selectedUnit.name,
                                frameIndex: scene.currentIndex
                            ),
                            colorLocked: scene.isColorLocked(
                                unitName: selectedUnit.name,
                                frameIndex: scene.currentIndex
                            ),
                            structureOwned: scene.isStructureLocked(
                                unitName: selectedUnit.name,
                                frameIndex: scene.currentIndex
                            ),
                            tweenEnabled: tweenButtonEnabled(for: selectedUnit),
                            onTween: openTweenRange,
                            onMore: { showingAdvanced = true },
                            onOpacityDragBegan: prepareSelectionUndo,
                            onOpacityPreview: previewSelectedOpacity,
                            onOpacityCommit: commitSelectedOpacity,
                            showingEffects: $showingUnitEffects,
                            onSelectEffectKind: selectSelectedEffectKind,
                            onSelectEffectColor: selectSelectedEffectColor,
                            onPickEffectCustomColor: pickSelectedEffectCustomColor,
                            onEffectPowerDragBegan: prepareSelectionUndo,
                            onEffectPowerPreview: previewSelectedEffectPower,
                            onEffectPowerCommit: commitSelectedEffectPower,
                            backTick: editUnitBackTick,
                            onClose: {
                                showingUnitEffects = false
                                showingEditUnit = false
                            }
                        )
                    } else {
                        PresentUnitsPanel(
                            units: frame.units,
                            selectedName: nil,
                            assets: assets,
                            onSelect: { selectedUnitName = $0 },
                            onMove: movePresentUnits,
                            canPaste: clipboard.hasUnits,
                            onPaste: pasteUnits
                        )
                    }
                }
                .padding(.leading, MainPanel.width)
                .paddingLeadingIsland()
            }
            if showingMenu {
                Color.black.opacity(0.35)
                    .ignoresSafeArea()
                    .padding(.leading, MainPanel.width)
                    .paddingLeadingIsland()
                    .onTapGesture { showingMenu = false }
                SideMenu(onPick: pickMenu, exportDisabled: videoExport.phase == .saving)
                    .padding(.leading, MainPanel.width)
                    .paddingLeadingIsland()
                    .transition(.move(edge: .leading))
            }
        }
    }

    private var editorChrome: some View {
        editorStage
        .overlay(alignment: .trailing) {
            if tutorialStep != .move {
                DualNavigationChrome(
                    frameCount: scene.frames.count,
                    currentIndex: currentIndexBinding,
                    range: $range,
                    mode: $mode,
                    onFrameChanged: {
                        autosaveCheckpoint()
                    },
                    onNextAtEnd: addFrame,
                    onHoldCopy: copyHeldStructure,
                    flashToken: frameInsertFlash,
                    stickStyle: tweenStickStyle,
                    showsBackdrop: trailingChromeOverlapped,
                    onNextAdvanced: tutorialNextAdvanced,
                    spotlightsNext: tutorialStep == .nextFrame,
                    nextPressToken: tutorialNextPress
                )
            }
        }
        .animation(.easeInOut(duration: 0.2), value: showingMenu)
        .onChange(of: selectedUnitName) { _, next in
            if next == nil {
                showingUnitEffects = false
            }
            refreshEditableItem(for: next)
        }
        .ignoresSafeArea(edges: [.horizontal, .bottom])
        .modifier(StatusBarClearance())
        .background {
            HStack(spacing: 0) {
                MainPanel.pane
                    .frame(width: MainPanel.width)
                    .paddingLeadingIsland(background: MainPanel.pane)
                SkeletonCanvas.pane.frame(maxWidth: .infinity)
            }
            .ignoresSafeArea(edges: [.horizontal, .bottom])
        }
        .overlay(alignment: .top) {
            if tutorialStep == .move {
                Text("Move me to start animating")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .background(Self.moveChip)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .padding(.top, 16)
                    .allowsHitTesting(false)
            } else if let chip = selectedUnitTweenSpan {
                HStack(spacing: 0) {
                    Button {
                        openTweenEasing(for: chip)
                    } label: {
                        Text(tweenChipTitle(chip))
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .frame(minHeight: 40)
                    }
                    .background(chip.easingType.chipColor)
                    Button {
                        deleteSelectedTween()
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
                .padding(.leading, MainPanel.width + backExtraLeading + 60)
                .padding(.trailing, SeekFramesBar.barWidth)
                .paddingLeadingIsland()
                .paddingTrailingIsland()
            }
        }
        .overlay(alignment: .topLeading) {
            if tutorialStep == nil, !showingInsert {
                FullscreenBackButton(
                    extraLeading: backExtraLeading,
                    action: screenBack
                )
            }
        }
        .overlay(alignment: .bottom) {
            if stretchHold {
                StretchHoldBanner()
                    .padding(.bottom, 24)
            }
        }
        .overlayPreferenceValue(TutorialHoleKey.self) { anchor in
            tutorialSpotlight(anchor)
        }
        .overlay(alignment: .bottomLeading) {
            if tutorialStep != nil {
                Button(action: skipTutorial) {
                    Text("Skip")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Self.tutorialSkipFill)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.leading, 12)
                .padding(.bottom, 16)
                .paddingBottomSafeArea()
            } else if stretchButtonVisible {
                StretchHoldButton(
                    leading: MainPanel.width + backExtraLeading + 8,
                    isActive: stretchHold,
                    onHoldStart: {
                        stretchHold = true
                        onStretchHoldChanged(true)
                    },
                    onHoldEnd: {
                        stretchHold = false
                        onStretchHoldChanged(false)
                    }
                )
                .paddingBottomSafeArea()
            }
        }
        .onAppear {
            if !backgrounds.loadErrors.isEmpty {
                showToast(backgrounds.loadErrors.joined(separator: "\n"), seconds: 3.5)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    private var editorCovers: some View {
        editorChrome
        .fullScreenCover(isPresented: $showingPreview) {
            FullscreenPreviewScreen(
                source: scene,
                assets: assets,
                backgrounds: backgrounds,
                finishesTutorial: previewFinishesTutorial
            )
        }
        .fullScreenCover(isPresented: $showingCamera) {
            CameraAnimatorScreen(scene: $scene, assets: assets, backgrounds: backgrounds)
        }
        .fullScreenCover(isPresented: $showingBackground) {
            BgAnimatorScreen(scene: $scene, assets: assets, backgrounds: backgrounds)
        }
        .fullScreenCover(isPresented: $showingAudio) {
            AudioScreen(scene: $scene, assets: assets, backgrounds: backgrounds)
        }
        .fullScreenCover(isPresented: $showingSpeedEffects) {
            SpeedEffectsScreen(scene: $scene, assets: assets, backgrounds: backgrounds)
        }
        .navigationDestination(isPresented: $showingCreateItems) {
            CustomItemsListScreen(lockedSystemNames: usedCustomSystemNames)
        }
        .fullScreenCover(item: $itemEditor) { ticket in
            switch ticket {
            case .custom(let unitName, let item):
                SkeletonScreen(editCustom: item) { _ in
                    reloadEditedUnitAssets(unitName: unitName)
                }
            case .packItem(_, let item):
                SkeletonScreen(editPackItem: item, lockedSystemNames: usedCustomSystemNames) { _ in
                    assetsEpoch += 1
                }
            }
        }
        .sheet(item: $scenePropsSheet) { sheet in
            switch sheet {
            case .edit:
                EditSceneSheet(
                    draft: editSceneDraft,
                    onAddCustom: { scenePropsSheet = .customSize },
                    onApply: applySceneProps
                )
            case .customSize:
                CustomSceneSizeSheet { size in
                    applySceneSize(size)
                }
            }
        }
        .sheet(isPresented: $showingSettings) {
            AppSettingsSheet(onTutorial: relaunchTutorial)
        }
        .sheet(isPresented: $showingAssetsLibrary) {
            AssetsLibrarySheet(
                mode: .browse,
                onCancel: { showingAssetsLibrary = false }
            )
        }
        .sheet(isPresented: $showingSave) {
            SaveProjectSheet(
                name: $saveName,
                error: $saveError,
                onCancel: cancelSave,
                onSave: { confirmSave() },
                onOverride: { replaced in confirmSave(replacing: replaced) }
            )
            .disabled(savingProject)
            .interactiveDismissDisabled(savingProject)
            .overlay { if savingProject { ProgressView() } }
        }
        .sheet(isPresented: Binding(
            get: { paywallSource != nil },
            set: { if !$0 { paywallSource = nil } }
        )) {
            if let source = paywallSource {
                PaywallSheet(source: source)
            }
        }
        .alert("Need More Space?", isPresented: $showingSlotsFullAlert) {
            Button("Upgrade to Pro") {
                paywallSource = "slots_limit_save"
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You've reached the limit of \(AppSettings.defaultMaxProjectSlots) saved cartoons. Upgrade to Pro to save more cartoons, or override one of your recent cartoons.")
        }
        .alert("Last Free Slot", isPresented: $showingLastSlotAlert) {
            Button("Save Anyway") {
                saveProject()
            }
            Button("Upgrade to Pro") {
                paywallSource = "last_project_slot"
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This will use your last free project slot. After saving, you must delete a project or upgrade to Pro to save a new one.")
        }
        .alert("Export Limit Reached", isPresented: $showingExportLimitAlert) {
            Button("Upgrade to Pro") {
                paywallSource = "export_frames_limit"
            }
            Button("Export First \(AppSettings.defaultMaxExportKeyframes) Frames") {
                exportFirstKeyframes(limit: AppSettings.defaultMaxExportKeyframes)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Free export is limited to \(AppSettings.defaultMaxExportKeyframes) keyframes (this cartoon has \(scene.frames.count)). Upgrade to Pro for unlimited export length.")
        }
        .alert(leaveAlertTitle, isPresented: $showingLeaveAlert) {
            Button("Save") { saveFromLeave() }
            Button("Don't Save", role: .destructive) { dismiss() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("If you don't save, your changes will be lost.")
        }
        .sheet(isPresented: $showingFBF) {
            if let selectedUnit {
                FBFAnimationSheet(
                    unitName: selectedUnit.name,
                    scene: scene,
                    assets: assets,
                    unit: selectedUnit,
                    existing: scene.unitAnimations[selectedUnit.name]
                ) { next in
                    if let next {
                        scene.unitAnimations[selectedUnit.name] = next
                    } else {
                        scene.unitAnimations.removeValue(forKey: selectedUnit.name)
                    }
                }
            }
        }
        .sheet(isPresented: $showingAdvanced) {
            if let selectedUnit {
                AdvancedUnitSheet(currentNumber: UnitName.numberOrNil(selectedUnit.name) ?? 0) { number in
                    applyUnitNumber(number)
                }
            }
        }
        .sheet(isPresented: $showingSetText) {
            SetTextSheet(
                text: $setTextDraft,
                color: $setTextColor,
                error: $setTextError,
                onCancel: { showingSetText = false },
                onApply: applySetText
            )
        }
        .sheet(isPresented: $showingTweenRange) {
            RangePicker(
                title: "Tweening",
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
                channel: tweenDraftChannel,
                onApply: applyTweenEasing
            )
        }
    }

    private var editorReady: some View {
        editorCovers
        .overlay(alignment: .bottom) {
            if videoExport.phase == .saving {
                HStack(spacing: 12) {
                    ProgressView(value: videoExport.progress)
                        .progressViewStyle(.linear)
                        .frame(width: 120)
                    Text("Saving video… \(Int(videoExport.progress * 100))%")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.black)
                    Button("Cancel") { videoExport.cancel() }
                        .buttonStyle(.plain)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.red)
                        .accessibilityLabel("Cancel video export")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Color.yellow)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(.bottom, 20)
            }
        }
        .overlay {
            if let exportToast {
                Text(exportToast.text)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(exportToast.foreground)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(exportToast.background)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .padding(.bottom, 20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .allowsHitTesting(false)
            } else if !saveToast.isEmpty {
                Text(saveToast)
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
        .onChange(of: videoExport.phase) { _, phase in
            switch phase {
            case .saving:
                break
            case .saved:
                showExportToast(ExportToast(
                    text: "Video is ready — saved to Photos",
                    background: Color(red: 0.18, green: 0.65, blue: 0.30),
                    foreground: .white
                ))
            case .cancelled:
                if scenePhase == .active {
                    showCancelledExportToast()
                } else {
                    announceCancelOnActive = true
                }
            case .failed(let failure):
                switch failure {
                case .photosDenied:
                    showingPhotosDenied = true
                    showExportToast(ExportToast(text: "Photos access denied — allow in Settings to save video", background: .red, foreground: .white))
                case .exportFailed(let message):
                    showExportToast(ExportToast(text: message, background: .red, foreground: .white))
                }
            case .idle:
                break
            }
        }
        .alert("Photos access denied", isPresented: $showingPhotosDenied) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("Not Now", role: .cancel) {}
        } message: {
            Text("Allow photo access in Settings to save exported videos.")
        }
        .onDisappear {
            if videoExport.phase == .saving {
                videoExport.cancel()
                ToastCenter.show("Export cancelled")
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                autosaveCheckpoint(force: true)
            }
            if phase == .background, videoExport.phase == .saving {
                videoExport.cancel()
            }
            if phase == .active, announceCancelOnActive {
                announceCancelOnActive = false
                showCancelledExportToast()
            }
        }
    }

    private func autosaveCheckpoint(force: Bool = false) {
        autosaver.save(
            scene: scene,
            assets: assets,
            backgrounds: backgrounds,
            tutorial: tutorialStep != nil,
            force: force
        )
    }

    private func play() {
        if scene.frames.count < 2 {
            showToast("Add more frames")
            return
        }
        autosaveCheckpoint()
        previewFinishesTutorial = tutorialStep == .play
        if tutorialStep == .play {
            tutorialStep = nil
            UserDefaults.standard.set(true, forKey: Self.tutorialDoneKey)
            Analytics.event("simple_tutorial_finished")
        }
        showingPreview = true
    }

    /// Android `OBInterpolation` Skip — leave without the save prompt.
    private func skipTutorial() {
        UserDefaults.standard.set(true, forKey: Self.tutorialDoneKey)
        Analytics.event("simple_tutorial_skipped")
        dismiss()
    }

    /// DEBUG settings → Tutorial: discards the current scene (no save prompt)
    /// and replays the intro in place, mirroring a fresh tutorial open.
    private func relaunchTutorial() {
        showingSettings = false
        do {
            let built = try SceneLoader.load(resource: "intro_scene", subdirectory: "demo")
            replaceScene(scene: built.0, assets: built.1, backgrounds: built.2)
        } catch {
            showToast(ItemLoadError.text(error))
        }
    }

    /// Swaps the whole scene without touching the navigation stack. Mirrors
    /// `init` plus a reset of every transient/editor state that references the
    /// old scene, so no stale undo, export, selection, or sheet can leak into
    /// the new one.
    private func replaceScene(scene: StickmanScene, assets: UnitAssets, backgrounds: BackgroundAssets) {
        videoExport.cancel()
        undo.clear()
        self.scene = scene
        self.assets = assets
        self.backgrounds = backgrounds
        mode = .frames
        if scene.frames.isEmpty {
            range = 0...0
        } else {
            range = DualNavigation.defaultRange(
                current: scene.currentIndex,
                frameCount: scene.frames.count
            )
        }
        tweenDraftRange = 0...0
        tweenApplyRange = nil
        showingPreview = false
        previewFinishesTutorial = false
        showingCamera = false
        showingBackground = false
        showingSpeedEffects = false
        showingTweenRange = false
        showingInsert = false
        showingEditUnit = false
        showingUnitEffects = false
        editUnitBackTick = 0
        showingEditFrame = false
        showingMenu = false
        showingCreateItems = false
        editableItem = nil
        itemEditor = nil
        scenePropsSheet = nil
        selectedUnitName = nil
        capturedUnitName = nil
        scaleStartByFrame.removeAll()
        showingSave = false
        saveName = ""
        saveError = ""
        lastSavedName = nil
        saveToast = ""
        exportToast = nil
        announceCancelOnActive = false
        showingPhotosDenied = false
        showingFBF = false
        showingAdvanced = false
        showingSetText = false
        setTextDraft = ""
        setTextColor = Color.black
        setTextError = ""
        showingLeaveAlert = false
        dismissAfterSave = false
        savedSceneSnapshot = scene
        frameInsertFlash = 0
        tutorialStep = .move
        playHintScheduled = false
        tutorialFallbackScheduled = false
        tutorialGeneration += 1
        tutorialNextPress = 0
        openedAt = Date.now
    }

    private func tutorialTargetTap() {
        switch tutorialStep {
        case .nextFrame:
            tutorialNextPress += 1
        case .play:
            play()
        case .move, .animate, nil:
            assertionFailure("SceneEditorScreen tutorial hole tap without a hint")
            return
        }
    }

    private func tutorialUnitMoved() {
        if tutorialStep == .move {
            tutorialStep = .nextFrame
        }
    }

    /// Android `InEditor.onNextFrame` — the Play hint 1 s after Next lands on the last frame.
    /// Plus an 8 s fallback: once Next has been pressed at least once, Play is
    /// highlighted anyway even if the last frame was never reached.
    private func tutorialNextAdvanced() {
        guard tutorialStep == .nextFrame || tutorialStep == .animate else { return }
        tutorialStep = .animate
        scheduleTutorialPlayFallback()
        if playHintScheduled || scene.currentIndex != scene.frames.count - 1 {
            return
        }
        playHintScheduled = true
        let gen = tutorialGeneration
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard gen == tutorialGeneration, tutorialStep == .animate else { return }
            tutorialStep = .play
        }
    }

    /// Starts the 8 s fallback timer on the first Next press. When it fires, Play
    /// is highlighted even mid-scene, so a user who never reaches the last frame
    /// still discovers playback.
    private func scheduleTutorialPlayFallback() {
        if tutorialFallbackScheduled {
            return
        }
        tutorialFallbackScheduled = true
        let gen = tutorialGeneration
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            guard gen == tutorialGeneration,
                  tutorialStep == .nextFrame || tutorialStep == .animate
            else { return }
            tutorialStep = .play
        }
    }

    private var tutorialHint: Text? {
        switch tutorialStep {
        case .nextFrame:
            let title = Text("Good to be alive!")
                .font(.system(size: 28, weight: .bold))
            let detail = Text("\nTap the blue arrow to go to the next frame")
                .font(.system(size: 22, weight: .semibold))
            return title + detail
        case .play:
            return Text("Watch the cartoon")
                .font(.system(size: 28, weight: .bold))
        case .move, .animate, nil:
            return nil
        }
    }

    @ViewBuilder
    private func tutorialSpotlight(_ anchor: Anchor<CGRect>?) -> some View {
        if let anchor, let text = tutorialHint {
            GeometryReader { geo in
                TutorialSpotlight(target: geo[anchor], text: text, onTargetTap: tutorialTargetTap)
            }
            .ignoresSafeArea()
        }
    }

    /// `#8F40E9`
    private static let moveChip = Color(red: 0x8F / 255, green: 0x40 / 255, blue: 0xE9 / 255)
    private static let tutorialSkipFill = Color(white: 0.28)

    private func toggleMenu() {
        showingMenu.toggle()
        if showingMenu {
            showingInsert = false
            showingEditUnit = false
            showingUnitEffects = false
            showingEditFrame = false
        }
    }

    private func toggleInsert() {
        showingInsert.toggle()
        if showingInsert {
            showingMenu = false
            showingEditUnit = false
            showingUnitEffects = false
            showingEditFrame = false
        }
    }

    private func toggleEditUnit() {
        showingEditUnit.toggle()
        if !showingEditUnit {
            showingUnitEffects = false
        }
        if showingEditUnit {
            showingMenu = false
            showingInsert = false
            showingEditFrame = false
        }
    }

    private func toggleEditFrame() {
        showingEditFrame.toggle()
        if showingEditFrame {
            showingMenu = false
            showingInsert = false
            showingEditUnit = false
            showingUnitEffects = false
        }
    }

    /// Android list is arrange-desc; after move, arrange = count-1-index.
    private func movePresentUnits(from: IndexSet, to: Int) {
        guard let frame = scene.currentFrameOrNil else {
            bail(SceneLoadError(message: "StickmanScene currentIndex \(scene.currentIndex) out of \(scene.frames.count)"))
            return
        }
        prepareSelectionUndo()
        var names = frame.units
            .sorted {
                if $0.arrange != $1.arrange { return $0.arrange > $1.arrange }
                return $0.name < $1.name
            }
            .map(\.name)
        names.move(fromOffsets: from, toOffset: to)
        let weights = Dictionary(uniqueKeysWithValues: names.enumerated().map { index, name in
            (name, names.count - 1 - index)
        })
        for frameIndex in rearrangeFrames {
            for i in scene.frames[frameIndex].units.indices {
                let name = scene.frames[frameIndex].units[i].name
                if let arrange = weights[name] {
                    scene.frames[frameIndex].units[i].arrange = arrange
                }
            }
        }
    }

    private var selectedUnit: StickmanUnit? {
        guard let selectedUnitName else { return nil }
        return scene.currentFrameOrNil?.units.first { $0.name == selectedUnitName }
    }

    private var usedCustomSystemNames: Set<String> {
        let prefix = "\(Pack.customName):"
        var names = Set<String>()
        for frame in scene.frames {
            for unit in frame.units {
                let pure = UnitAssets.removeNumber(unit.name)
                if pure.hasPrefix(prefix) {
                    names.insert(String(pure.dropFirst(prefix.count)))
                }
            }
        }
        return names
    }

    /// Android `ItemInformation.isEditableAsCustom(fullname)`: `@` custom pack or a pack with `editable_items="true"`.
    private func refreshEditableItem(for unitName: String?) {
        guard let unitName else {
            editableItem = nil
            return
        }
        let pure = UnitAssets.removeNumber(unitName)
        Task {
            let resolved: Item? = await Manifest.shared.schedule {
                guard let item = Manifest.shared.findItem(fullname: pure) else {
                    return nil
                }
                if item.packName == Pack.customName {
                    return item
                }
                if Manifest.shared.pack(named: item.packName)?.editableItems == true {
                    return item
                }
                return nil
            }
            if selectedUnitName == unitName {
                editableItem = resolved
            }
        }
    }

    private func openItemEditor() {
        guard let unit = selectedUnit, unit.unitType != .bubble, let item = editableItem else {
            return
        }
        if item.packName == Pack.customName {
            guard let custom = CustomItems.item(systemName: item.systemName) else {
                showToast("Custom item not found")
                return
            }
            itemEditor = .custom(unitName: unit.name, item: custom)
        } else {
            itemEditor = .packItem(unitName: unit.name, item: item)
        }
    }

    private func reloadEditedUnitAssets(unitName: String) {
        let pure = UnitAssets.removeNumber(unitName)
        Task {
            do {
                let zip = try await Manifest.shared.scheduleThrowing {
                    _ = Manifest.shared.reloadCustomPack()
                    return try Manifest.shared.itemZip(fullname: pure)
                }
                try assets.reloadItemFromArchive(zip, entryName: UnitAssets.atiEntryName(for: pure))
                ThumbCache.dropPropThumbs(unitName: pure)
                assetsEpoch += 1
            } catch {
                showToast(ItemLoadError.text(error))
            }
        }
    }

    /// Android `MainEditor.hasSelectedUnitWithStretchableBone`; forced on while held for the
    /// same reason: hiding the button cancels the touch.
    private var stretchButtonVisible: Bool {
        if stretchHold {
            return true
        }
        guard tutorialStep == nil, let selectedUnit else { return false }
        return BoneStretch.hasStretchablePoint(selectedUnit)
    }

    private func onStretchHoldChanged(_ on: Bool) {
        if !on {
            stretchHold = false
        }
    }

    private func deleteSelectedUnit() {
        guard let selectedUnitName else {
            assertionFailure("SceneEditorScreen delete without selected unit")
            return
        }
        prepareSelectionUndo()
        do {
            for frameIndex in rearrangeFrames where scene.frames[frameIndex].units.contains(where: { $0.name == selectedUnitName }) {
                try scene.breakTweensTouching(unitName: selectedUnitName, frameIndex: frameIndex)
                try scene.frames[frameIndex].deleteConnectedUnit(named: selectedUnitName)
            }
        } catch {
            bail(error)
            return
        }
        self.selectedUnitName = nil
    }

    private func setSelectedUnitState(_ state: Int) {
        guard let selectedUnitName else {
            assertionFailure("SceneEditorScreen set state without selected unit")
            return
        }
        if rearrangeFrames.contains(where: { scene.isPoseLocked(unitName: selectedUnitName, frameIndex: $0) }) {
            showToast("Locked")
            return
        }
        prepareSelectionUndo()
        for frameIndex in rearrangeFrames {
            guard let index = scene.frames[frameIndex].units.firstIndex(where: { $0.name == selectedUnitName }) else {
                continue
            }
            scene.frames[frameIndex].units[index].assetsState = state
        }
    }

    private func fbfActive(for name: String) -> Bool {
        guard let animation = scene.unitAnimations[name] else { return false }
        return animation.inRange(scene: scene, index: scene.currentIndex)
    }

    private func previewSelectedOpacity(_ alpha: CGFloat) {
        guard let selectedUnitName else {
            assertionFailure("SceneEditorScreen opacity preview without selected unit")
            return
        }
        do {
            try scene.frames[scene.currentIndex].setUnitAlpha(alpha, unitNamed: selectedUnitName)
        } catch {
            bail(error)
        }
    }

    /// Android seek-up: snap under 5% to 0, write the selected frames, rebake AUTO.
    /// An interior lock leaves the live preview and returns false.
    private func commitSelectedOpacity(_ alpha: CGFloat) -> Bool {
        guard let selectedUnitName else {
            assertionFailure("SceneEditorScreen opacity commit without selected unit")
            return false
        }
        if let locked = rearrangeFrames.first(where: {
            scene.isColorLocked(unitName: selectedUnitName, frameIndex: $0)
        }) {
            showToast(scene.unitTweens.colorLockMessage(unitName: selectedUnitName, frameIndex: locked))
            return false
        }
        do {
            for frameIndex in rearrangeFrames
            where scene.frames[frameIndex].units.contains(where: { $0.name == selectedUnitName }) {
                try scene.frames[frameIndex].setUnitAlpha(alpha, unitNamed: selectedUnitName)
            }
            try retweenSelectedAfterPoseEdit(frames: rearrangeFrames)
        } catch {
            bail(error)
            return false
        }
        return true
    }

    private func selectSelectedEffectKind(_ kind: CameraEffect.Kind) {
        guard let selectedUnit else {
            assertionFailure("SceneEditorScreen effect kind without selected unit")
            return
        }
        if let locked = rearrangeFrames.first(where: {
            scene.isColorLocked(unitName: selectedUnit.name, frameIndex: $0)
        }) {
            showToast(scene.unitTweens.colorLockMessage(unitName: selectedUnit.name, frameIndex: locked))
            return
        }
        let current = selectedUnit.effect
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
        prepareSelectionUndo()
        applySelectedUnitEffect(next)
    }

    private func selectSelectedEffectColor(_ kind: CameraEffect.Kind, _ colorIndex: Int) {
        guard let selectedUnit else {
            assertionFailure("SceneEditorScreen effect color without selected unit")
            return
        }
        if let locked = rearrangeFrames.first(where: {
            scene.isColorLocked(unitName: selectedUnit.name, frameIndex: $0)
        }) {
            showToast(scene.unitTweens.colorLockMessage(unitName: selectedUnit.name, frameIndex: locked))
            return
        }
        let current = selectedUnit.effect
        let power: Float = current.isZero ? 0.5 : current.power
        let next = CameraEffect(kind: kind, colorIndex: colorIndex, power: power)
        if current.kind == kind && current.rgbInt == next.rgbInt && !current.isZero {
            return
        }
        prepareSelectionUndo()
        applySelectedUnitEffect(next)
    }

    private func pickSelectedEffectCustomColor(_ kind: CameraEffect.Kind, _ rgb: Int) {
        guard let selectedUnit else {
            assertionFailure("SceneEditorScreen custom effect color without selected unit")
            return
        }
        if let locked = rearrangeFrames.first(where: {
            scene.isColorLocked(unitName: selectedUnit.name, frameIndex: $0)
        }) {
            showToast(scene.unitTweens.colorLockMessage(unitName: selectedUnit.name, frameIndex: locked))
            return
        }
        let existed = kind.palette.contains(rgb & 0xFFFFFF)
        let slot = AppSettings.pushPaletteColor(rgb, for: kind)
        if existed {
            selectSelectedEffectColor(kind, slot)
            return
        }

        let current = selectedUnit.effect
        let power: Float = current.isZero ? 0.5 : current.power
        let next = CameraEffect(kind: kind, colorIndex: slot, power: power)
        prepareSelectionUndo()
        applySelectedUnitEffect(next)
        showToast("Color added to palette")
    }

    private func previewSelectedEffectPower(_ power: Float) {
        guard let selectedUnit else {
            assertionFailure("SceneEditorScreen effect preview without selected unit")
            return
        }
        let current = selectedUnit.effect
        guard current.kind != .none else { return }
        let clamped = min(max(power, 0), 1)
        let next = CameraEffect(
            kind: current.kind,
            colorIndex: current.colorIndex,
            snapshot: current.rgb,
            power: clamped
        )
        do {
            try scene.frames[scene.currentIndex].setUnitEffect(next, unitNamed: selectedUnit.name)
        } catch {
            bail(error)
        }
    }

    private func commitSelectedEffectPower(_ power: Float) -> Bool {
        guard let selectedUnit else {
            assertionFailure("SceneEditorScreen effect commit without selected unit")
            return false
        }
        if let locked = rearrangeFrames.first(where: {
            scene.isColorLocked(unitName: selectedUnit.name, frameIndex: $0)
        }) {
            showToast(scene.unitTweens.colorLockMessage(unitName: selectedUnit.name, frameIndex: locked))
            return false
        }
        let current = selectedUnit.effect
        guard current.kind != .none else { return true }
        let clamped = min(max(power, 0), 1)
        let next = CameraEffect(
            kind: current.kind,
            colorIndex: current.colorIndex,
            snapshot: current.rgb,
            power: clamped < 0.05 ? 0 : clamped
        )
        applySelectedUnitEffect(next)
        return true
    }

    private func applySelectedUnitEffect(_ effect: CameraEffect) {
        guard let selectedUnitName else { return }
        do {
            for frameIndex in rearrangeFrames
            where scene.frames[frameIndex].units.contains(where: { $0.name == selectedUnitName }) {
                try scene.frames[frameIndex].setUnitEffect(effect, unitNamed: selectedUnitName)
            }
            if try retweenSelectedAfterPoseEdit(frames: rearrangeFrames) {
                showToast("Can't tween: start and end frames have different color effects")
            }
        } catch {
            bail(error)
        }
    }

    /// Android `AdvancedUnitProperties` number picker. Returns false when the number is taken.
    private func applyUnitNumber(_ number: Int) -> Bool {
        guard let oldName = selectedUnitName else {
            assertionFailure("SceneEditorScreen unit number without selected unit")
            return false
        }
        let newName: String
        do {
            newName = try UnitName.withNumber(oldName, number)
        } catch {
            bail(error)
            return false
        }
        if newName == oldName {
            return true
        }
        for frameIndex in rearrangeFrames {
            let units = scene.frames[frameIndex].units
            if units.contains(where: { $0.name == oldName }) && units.contains(where: { $0.name == newName }) {
                showToast("Number \(number) already used on a frame")
                return false
            }
        }
        do {
            try undo.commitTimeline(from: scene)
            for frameIndex in rearrangeFrames where scene.frames[frameIndex].units.contains(where: { $0.name == oldName }) {
                try scene.frames[frameIndex].renameUnit(from: oldName, to: newName)
            }
        } catch {
            bail(error)
            return false
        }
        let stillHasOld = scene.frames.contains { $0.units.contains { $0.name == oldName } }
        if !stillHasOld, var animation = scene.unitAnimations.removeValue(forKey: oldName) {
            if scene.unitAnimations[newName] != nil {
                // Deleting a unit leaves its animations_v2 entry behind, so newName can hold a
                // stale record for a unit that no longer exists. The live rename wins.
                print("SceneEditorScreen dropping stale animation for '\(newName)'")
            }
            animation.unitname = newName
            scene.unitAnimations[newName] = animation
        }
        selectedUnitName = newName
        if capturedUnitName == oldName {
            capturedUnitName = newName
        }
        return true
    }

    private func flipSelectedUnit() {
        guard let selectedUnitName else {
            assertionFailure("SceneEditorScreen flip without selected unit")
            return
        }
        if rearrangeFrames.contains(where: { scene.isPoseLocked(unitName: selectedUnitName, frameIndex: $0) }) {
            showToast("Locked")
            return
        }
        prepareSelectionUndo()
        do {
            for frameIndex in rearrangeFrames {
                guard scene.frames[frameIndex].units.contains(where: { $0.name == selectedUnitName }) else {
                    continue
                }
                try scene.frames[frameIndex].flipUnit(named: selectedUnitName)
            }
            if try retweenSelectedAfterPoseEdit(frames: rearrangeFrames) {
                showToast("Can't tween: the first and last frame are flipped differently")
            }
        } catch {
            bail(error)
        }
    }

    private func detachSelectedUnit() {
        guard let selectedUnitName else {
            assertionFailure("SceneEditorScreen detach without selected unit")
            return
        }
        if rearrangeFrames.contains(where: { scene.isStructureLocked(unitName: selectedUnitName, frameIndex: $0) }) {
            showToast("Locked")
            return
        }
        prepareSelectionUndo()
        do {
            var detached = false
            for frameIndex in rearrangeFrames {
                if try scene.frames[frameIndex].detachAndShift(named: selectedUnitName) {
                    detached = true
                }
            }
            if detached {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            }
        } catch {
            bail(error)
        }
    }

    /// Android `TouchPointUseCase.tryAttach` — snap a straying unit onto a master inside the hold circles.
    private func tryAttachSelected(sceneScale: CGFloat) -> Bool {
        guard let name = selectedUnitName else {
            assertionFailure("SceneEditorScreen attach without selected unit")
            return false
        }
        if sceneScale <= 0 {
            assertionFailure("SceneEditorScreen attach scale \(sceneScale)")
            return false
        }
        let radius = StickmanUnit.exposeMarkerRadius / sceneScale
        do {
            guard let target = try scene.frames[scene.currentIndex].nearestAttachTarget(for: name, radius: radius) else {
                return false
            }
            if rearrangeFrames.contains(where: {
                scene.isStructureLocked(unitName: name, frameIndex: $0)
                    || scene.isStructureLocked(unitName: target.unitName, frameIndex: $0)
            }) {
                showToast("Locked")
                return false
            }
            let attached = try scene.frames[scene.currentIndex].attach(named: name, to: target)
            if !attached {
                throw SceneLoadError(message: "SceneEditorScreen attach missed '\(name)' inside the snap radius")
            }
            for frameIndex in rearrangeFrames where frameIndex != scene.currentIndex {
                _ = try scene.frames[frameIndex].attach(named: name, to: target)
            }
            return true
        } catch {
            bail(error)
            return false
        }
    }

    private func canMoveSelectedUnit(forward: Bool) -> Bool {
        guard let selectedUnitName, let frame = scene.currentFrameOrNil else { return false }
        return (try? frame.canRearrange(unitNamed: selectedUnitName, forward: forward)) ?? false
    }

    private func moveSelectedUnit(forward: Bool) {
        guard let selectedUnitName else {
            assertionFailure("SceneEditorScreen rearrange without selected unit")
            return
        }
        prepareSelectionUndo()
        do {
            for frameIndex in rearrangeFrames where scene.frames[frameIndex].units.contains(where: { $0.name == selectedUnitName }) {
                try scene.frames[frameIndex].rearrange(unitNamed: selectedUnitName, forward: forward)
            }
        } catch {
            bail(error)
        }
    }

    private var rearrangeFrames: [Int] {
        let last = scene.frames.count - 1
        guard last >= 0 else {
            assertionFailure("SceneEditorScreen rearrangeFrames empty scene")
            return []
        }
        switch mode {
        case .range:
            let low = min(max(range.lowerBound, 0), last)
            let high = min(max(range.upperBound, 0), last)
            return Array(min(low, high)...max(low, high))
        case .frames:
            return [min(max(scene.currentIndex, 0), last)]
        }
    }

    /// Android `MainEditor.copyTouchHeldStructureToFrameIfNoConflicts`.
    private func copyHeldStructure(from sourceIndex: Int, to destIndex: Int) {
        guard let capturedUnitName else {
            return
        }
        if sourceIndex < 0 || sourceIndex >= scene.frames.count {
            assertionFailure("SceneEditorScreen hold-copy source \(sourceIndex) out of \(scene.frames.count)")
            return
        }
        if destIndex < 0 || destIndex >= scene.frames.count {
            assertionFailure("SceneEditorScreen hold-copy dest \(destIndex) out of \(scene.frames.count)")
            return
        }
        let source = scene.frames[sourceIndex]
        guard let captured = source.units.first(where: { $0.name == capturedUnitName }) else {
            assertionFailure("SceneEditorScreen captured '\(capturedUnitName)' missing on source frame \(sourceIndex)")
            return
        }
        let root = SlavesRegistry.rootMaster(of: captured, in: source.units)
        if scene.isPoseLocked(unitName: capturedUnitName, frameIndex: destIndex) {
            showToast("Locked")
            return
        }
        do {
            _ = try scene.ensureStructureOnRange(root: root, in: source.units, range: destIndex...destIndex)
        } catch {
            bail(error)
            return
        }
        if scene.frames[destIndex].units.contains(where: { $0.name == capturedUnitName }) {
            selectedUnitName = capturedUnitName
        } else {
            selectedUnitName = nil
            self.capturedUnitName = nil
        }
    }

    private func addFrame() {
        let currentIndex = scene.currentIndex
        let animations = scene.unitAnimations
        let tweens = scene.unitTweens
        let cameraTweens = scene.cameraTweens
        let backgroundTweens = scene.backgroundTweens
        let audio = scene.audio.clips
        do {
            try scene.addFrame()
            undo.commitFramesInserted(
                ids: [try scene.currentFrame().id],
                currentIndex: currentIndex,
                animations: animations,
                tweens: tweens,
                cameraTweens: cameraTweens,
                backgroundTweens: backgroundTweens,
                audio: audio
            )
        } catch {
            bail(error)
            return
        }
        collapseRangeToCurrent()
        frameInsertFlash += 1
    }

    private func deleteSelectedFrames() {
        let indices = rearrangeFrames
        if !scene.canDeleteFrames(at: indices) {
            return
        }
        let at = indices.min()!
        let currentIndex = scene.currentIndex
        let animations = scene.unitAnimations
        let tweens = scene.unitTweens
        let cameraTweens = scene.cameraTweens
        let backgroundTweens = scene.backgroundTweens
        let audio = scene.audio.clips
        do {
            let deleted = try indices.map { try scene.frames[$0].clone() }
            try scene.removeFrames(at: indices)
            undo.commitFramesDeleted(
                frames: deleted,
                at: at,
                currentIndex: currentIndex,
                animations: animations,
                tweens: tweens,
                cameraTweens: cameraTweens,
                backgroundTweens: backgroundTweens,
                audio: audio
            )
        } catch {
            bail(error)
            return
        }
        collapseRangeToCurrent()
        dropSelectionMissingFromCurrentFrame()
    }

    private func copySelectedFrames() {
        let indices = rearrangeFrames
        do {
            try clipboard.copyFrames(from: scene, indices: indices, assets: assets, backgrounds: backgrounds)
        } catch {
            bail(error)
            return
        }
        showToast("Copied \(indices.count) frames")
    }

    private func pasteFrames() {
        if !clipboard.hasFrames {
            return
        }
        if scene.wouldPasteSplitTweens() {
            showToast("Can't paste inside a tween span")
            return
        }
        let currentIndex = scene.currentIndex
        let animations = scene.unitAnimations
        let tweens = scene.unitTweens
        let cameraTweens = scene.cameraTweens
        let backgroundTweens = scene.backgroundTweens
        let audio = scene.audio.clips
        do {
            let inserted = try clipboard.pasteFrames(into: &scene, assets: assets, backgrounds: backgrounds)
            let ids = inserted.map { scene.frames[$0].id }
            undo.commitFramesInserted(
                ids: ids,
                currentIndex: currentIndex,
                animations: animations,
                tweens: tweens,
                cameraTweens: cameraTweens,
                backgroundTweens: backgroundTweens,
                audio: audio
            )
        } catch {
            bail(error)
            return
        }
        clampRange()
        frameInsertFlash += 1
        showToast("Pasted \(clipboard.framesInBuffer) frames")
    }

    private func openSetText() {
        guard let selectedUnit else {
            assertionFailure("SceneEditorScreen set text with no selection")
            return
        }
        guard let bubble = selectedUnit.bubble else {
            assertionFailure("SceneEditorScreen unit '\(selectedUnit.name)' type=bubble missing meta")
            return
        }
        setTextDraft = bubble.text
        let rgba = bubble.rgba
        setTextColor = Color(red: rgba.r, green: rgba.g, blue: rgba.b, opacity: rgba.a)
        setTextError = ""
        showingSetText = true
    }

    private func applySetText() {
        if setTextDraft.isEmpty {
            setTextError = "Text is empty"
            return
        }
        guard let selectedUnitName else {
            assertionFailure("SceneEditorScreen set text without selected unit")
            return
        }
        prepareSelectionUndo()
        for frameIndex in rearrangeFrames {
            guard let index = scene.frames[frameIndex].units.firstIndex(where: { $0.name == selectedUnitName }) else {
                continue
            }
            if scene.frames[frameIndex].units[index].unitType != .bubble {
                assertionFailure("SceneEditorScreen unit '\(selectedUnitName)' is not bubble")
                continue
            }
            guard var bubble = scene.frames[frameIndex].units[index].bubble else {
                assertionFailure("SceneEditorScreen unit '\(selectedUnitName)' bubble missing meta")
                continue
            }
            bubble.text = setTextDraft
            if let argb = Self.bubbleARGB(setTextColor) {
                bubble.color = argb
            }
            scene.frames[frameIndex].units[index].bubble = bubble
        }
        showingSetText = false
    }

    /// Android `BubbleMeta.setColor` writes `#` + ARGB hex, for example `#ff000000`.
    /// Nil when the picked color cannot be read as RGB — the caller then keeps the old color.
    private static func bubbleARGB(_ color: Color) -> String? {
        let ui = UIColor(color)
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        if !ui.getRed(&r, green: &g, blue: &b, alpha: &a) {
            guard let converted = ui.cgColor.converted(
                to: CGColorSpaceCreateDeviceRGB(),
                intent: .defaultIntent,
                options: nil
            ) else {
                print("SceneEditorScreen set-text color is not RGB")
                return nil
            }
            if !UIColor(cgColor: converted).getRed(&r, green: &g, blue: &b, alpha: &a) {
                print("SceneEditorScreen set-text converted color is not RGB")
                return nil
            }
        }
        func byte(_ channel: CGFloat) -> Int {
            min(max(Int((channel * 255).rounded()), 0), 255)
        }
        return String(format: "#%02x%02x%02x%02x", byte(a), byte(r), byte(g), byte(b))
    }

    private func copySelectedUnit() {
        guard let selectedUnit, let frame = scene.currentFrameOrNil else {
            assertionFailure("SceneEditorScreen copy unit with no selection")
            return
        }
        do {
            let connected = try SlavesRegistry.allConnected(of: selectedUnit, in: frame.units)
            clipboard.copyUnits(connected, assets: assets)
        } catch {
            bail(error)
            return
        }
        selectedUnitName = nil
    }

    private func pasteUnits() {
        if !clipboard.hasUnits {
            return
        }
        prepareSelectionUndo()
        do {
            try clipboard.pasteUnits(into: &scene, at: rearrangeFrames, assets: assets)
        } catch {
            bail(error)
        }
    }

    private func prepareSelectionUndo() {
        do {
            scaleStartByFrame.removeAll()
            try undo.commitSelection(from: scene, indices: rearrangeFrames)
        } catch {
            bail(error)
        }
    }

    private func applyCanvasPoseEdit(_ edit: CanvasPoseEdit) {
        guard let unitName = selectedUnitName ?? scene.currentFrameOrNil?.units.first?.name else {
            return
        }
        selectedUnitName = unitName
        do {
            switch edit {
            case .translate(let dx, let dy):
                if dx == 0 && dy == 0 { return }
                for frameIndex in rearrangeFrames {
                    guard let index = scene.frames[frameIndex].units.firstIndex(where: { $0.name == unitName }) else {
                        continue
                    }
                    let old = scene.frames[frameIndex].units[index]
                    scene.frames[frameIndex].units[index].translateAll(dx: dx, dy: dy)
                    let new = scene.frames[frameIndex].units[index]
                    try carrySlaves(old: old, new: new, frameIndex: frameIndex)
                }
            case .rotateHandler(let handler, let constDiff):
                guard let currentUnit = scene.frames[scene.currentIndex].units.first(where: { $0.name == unitName }),
                      !currentUnit.edges.isEmpty
                else {
                    return
                }
                let base = try currentUnit.basePoint()
                let pivotAngle = atan2(handler.y - base.y, handler.x - base.x)
                let from = try currentUnit.point(id: currentUnit.edges[0].from)
                let to = try currentUnit.point(id: currentUnit.edges[0].to)
                let edgeAngle = atan2(to.y - from.y, to.x - from.x)
                let angleRad = constDiff - (edgeAngle - pivotAngle)
                for frameIndex in rearrangeFrames {
                    guard let index = scene.frames[frameIndex].units.firstIndex(where: { $0.name == unitName }) else {
                        continue
                    }
                    let old = scene.frames[frameIndex].units[index]
                    let frameBase = try old.basePoint()
                    scene.frames[frameIndex].units[index].rotate(
                        radians: angleRad,
                        pivotX: frameBase.x,
                        pivotY: frameBase.y
                    )
                    let new = scene.frames[frameIndex].units[index]
                    try carrySlaves(old: old, new: new, frameIndex: frameIndex)
                }
            case .scaleHandler(let ratio):
                if scaleStartByFrame.isEmpty {
                    for frameIndex in rearrangeFrames {
                        guard let host = scene.frames[frameIndex].units.first(where: { $0.name == unitName }) else {
                            continue
                        }
                        try scene.frames[frameIndex].refreshAttachments()
                        let names = [unitName] + scene.frames[frameIndex].slaves.allSlaves(of: unitName)
                        var scales: [String: CGFloat] = [host.name: host.scale]
                        for slaveName in names where slaveName != unitName {
                            if let slave = scene.frames[frameIndex].units.first(where: { $0.name == slaveName }) {
                                scales[slaveName] = slave.scale
                            }
                        }
                        scaleStartByFrame[frameIndex] = scales
                    }
                }
                for frameIndex in rearrangeFrames {
                    guard let scales = scaleStartByFrame[frameIndex],
                          let hostStart = scales[unitName],
                          let index = scene.frames[frameIndex].units.firstIndex(where: { $0.name == unitName })
                    else {
                        continue
                    }
                    let old = scene.frames[frameIndex].units[index]
                    let frameBase = try old.basePoint()
                    try scene.frames[frameIndex].units[index].scaleAt(
                        pivotX: frameBase.x,
                        pivotY: frameBase.y,
                        target: hostStart * ratio
                    )
                    let new = scene.frames[frameIndex].units[index]
                    try carrySlaves(old: old, new: new, frameIndex: frameIndex)
                }
            case .dragNode(let id, let destX, let destY, let stretch):
                for frameIndex in rearrangeFrames {
                    guard let index = scene.frames[frameIndex].units.firstIndex(where: { $0.name == unitName }),
                          scene.frames[frameIndex].units[index].point(optionalId: id) != nil
                    else {
                        continue
                    }
                    let old = scene.frames[frameIndex].units[index]
                    if stretch {
                        try scene.frames[frameIndex].units[index].stretchMove(id: id, destX: destX, destY: destY)
                    } else {
                        try scene.frames[frameIndex].units[index].drag(id: id, destX: destX, destY: destY)
                    }
                    let new = scene.frames[frameIndex].units[index]
                    try carrySlaves(old: old, new: new, frameIndex: frameIndex)
                }
            case .restoreRestLength(let id, let rest):
                for frameIndex in rearrangeFrames {
                    guard let index = scene.frames[frameIndex].units.firstIndex(where: { $0.name == unitName }),
                          let point = scene.frames[frameIndex].units[index].point(optionalId: id),
                          !point.isBase, point.stretchable, !point.kinematicStart
                    else {
                        continue
                    }
                    let old = scene.frames[frameIndex].units[index]
                    try scene.frames[frameIndex].units[index].restoreRestLength(id: id, rest: rest)
                    let new = scene.frames[frameIndex].units[index]
                    try carrySlaves(old: old, new: new, frameIndex: frameIndex)
                }
            }
        } catch {
            bail(error)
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
        dropSelectionMissingFromCurrentFrame()
    }

    /// Insert undo restores a frame without the unit just added. The name would stay selected
    /// and the rotate/move/scale handles would stay on screen with no unit behind them.
    private func dropSelectionMissingFromCurrentFrame() {
        guard let frame = scene.currentFrameOrNil else { return }
        let names = Set(frame.units.map(\.name))
        if let selectedUnitName, !names.contains(selectedUnitName) {
            self.selectedUnitName = nil
        }
        if let capturedUnitName, !names.contains(capturedUnitName) {
            self.capturedUnitName = nil
        }
    }

    private func collapseRangeToCurrent() {
        let index = scene.currentIndex
        range = index...index
        clampRange()
    }

    private func clampRange() {
        let last = scene.frames.count - 1
        if last < 0 {
            assertionFailure("SceneEditorScreen clampRange empty scene")
            return
        }
        if scene.currentIndex < 0 || scene.currentIndex > last {
            assertionFailure("SceneEditorScreen currentIndex \(scene.currentIndex) out of \(scene.frames.count)")
            return
        }
        let low = min(max(range.lowerBound, 0), last)
        let high = min(max(range.upperBound, 0), last)
        range = min(low, high)...max(low, high)
    }

    private func pickMenu(_ action: SideMenuAction) {
        print("menu: \(action.rawValue)")
        showingMenu = false
        if action == .unlockPro {
            paywallSource = "side_menu"
            return
        }
        if action == .save {
            dismissAfterSave = false
            saveError = ""
            saveName = lastSavedName ?? SceneSaver.generateName()
            showingSave = true
        }
        if action == .export {
            startVideoExport()
        }
        if action == .createItems {
            Analytics.event("item_constructor_opened", ["source": "editor"])
            showingCreateItems = true
        }
        if action == .editScene {
            scenePropsSheet = .edit
        }
        if action == .camera {
            autosaveCheckpoint()
            showingCamera = true
        }
        if action == .audio {
            if scene.frames.count < 2 {
                showToast("Add more frames first")
                return
            }
            showingAudio = true
        }
        if action == .background {
            autosaveCheckpoint()
            showingBackground = true
        }
        if action == .speedEffects {
            if scene.frames.count < 3 {
                showToast("Add more frames first")
                return
            }
            autosaveCheckpoint()
            showingSpeedEffects = true
        }
        if action == .assets {
            showingAssetsLibrary = true
        }
        if action == .autosave {
            autosaveCheckpoint(force: true)
        }
        if action == .debug || action == .settings {
            showingSettings = true
        }
    }

    private var backExtraLeading: CGFloat {
        if showingMenu {
            return SideMenu.width
        }
        if showingInsert {
            return ItemChooserPanel.width
        }
        if showingEditUnit {
            if selectedUnit == nil {
                return PresentUnitsPanel.width
            }
            return showingUnitEffects ? UnitPropertiesPanel.effectsWidth : UnitPropertiesPanel.width
        }
        if showingEditFrame {
            return FrameOpsPanel.width
        }
        return 0
    }

    private func screenBack() {
        if showingEditUnit {
            if selectedUnit == nil {
                showingEditUnit = false
            } else {
                editUnitBackTick += 1
            }
            return
        }
        if showingEditFrame {
            showingEditFrame = false
            return
        }
        goBack()
    }

    private func goBack() {
        if showingMenu {
            showingMenu = false
            return
        }
        if Date.now.timeIntervalSince(openedAt) < Self.leaveGraceSeconds {
            dismiss()
            return
        }
        // nil documentBytes means serialization failed; treat as dirty and offer the save.
        if let bytes = SceneSaver.documentBytes(scene: scene),
           let savedBytes = SceneSaver.documentBytes(scene: savedSceneSnapshot),
           bytes == savedBytes
        {
            dismiss()
            return
        }
        showingLeaveAlert = true
    }

    private var leaveAlertTitle: String {
        if let lastSavedName {
            return "Do you want to save the changes to “\(lastSavedName)”?"
        }
        return "Do you want to save the changes to this scene?"
    }

    private func saveFromLeave() {
        dismissAfterSave = true
        if let lastSavedName {
            saveName = lastSavedName
            confirmSave()
            return
        }
        saveError = ""
        saveName = SceneSaver.generateName()
        showingSave = true
    }

    private func cancelSave() {
        dismissAfterSave = false
        showingSave = false
    }

    private func confirmSave(replacing replaced: SavedScenes.Item? = nil) {
        if !SceneSaver.isGoodFileName(saveName) {
            saveError = "Illegal symbols"
            return
        }
        if replaced == nil, AppSettings.limitProjectSlots && !SavedScenes.canSave(name: saveName) {
            Analytics.event("slots_limit_hit", [
                "location": "save_sheet",
                "saved_count": SavedScenes.collectSaved().count
            ])
            showingSave = false
            dismissAfterSave = false
            showingSlotsFullAlert = true
            return
        }
        if replaced == nil, AppSettings.limitProjectSlots, SavedScenes.usesLastFreeSlot(name: saveName) {
            showingSave = false
            showingLastSlotAlert = true
            return
        }
        saveProject(replacing: replaced)
    }

    private func saveProject(replacing replaced: SavedScenes.Item? = nil) {
        guard !savingProject else { return }
        savingProject = true
        Task { [scene, saveName] in
            defer { savingProject = false }
            await writeProject(snapshot: scene, name: saveName, replacing: replaced)
        }
    }

    private func writeProject(snapshot: StickmanScene, name: String, replacing replaced: SavedScenes.Item?) async {
        do {
            let saved = try await SceneSaver.save(
                scene: snapshot,
                assets: assets,
                backgrounds: backgrounds,
                name: name
            )
            if let replaced, replaced.name != saved {
                // A case-only rename can refer to the file we just committed.
                let destination = SceneSaver.savedDirectory().appendingPathComponent("\(saved).\(SceneSaver.ext)")
                let old = try replaced.url.resourceValues(forKeys: [.fileResourceIdentifierKey])
                let new = try destination.resourceValues(forKeys: [.fileResourceIdentifierKey])
                if let oldID = old.fileResourceIdentifier, let newID = new.fileResourceIdentifier,
                   !oldID.isEqual(newID) {
                    try FileManager.default.removeItem(at: replaced.url)
                }
            }
            lastSavedName = saved
            savedSceneSnapshot = snapshot
            Analytics.event("scene_saved")
            NotificationCenter.default.post(name: .savedScenesDidChange, object: nil)
            showingSave = false
            if dismissAfterSave {
                dismissAfterSave = false
                dismiss()
                return
            }
            showToast("The project has been saved as  \(saved)")
        } catch {
            let text = ItemLoadError.text(error)
            print("Scene save failed: \(text)")
            showingSave = false
            dismissAfterSave = false
            showToast("Could not save the project: \(text)")
        }
    }

    private struct ExportToast: Equatable {
        let id = UUID()
        let text: String
        let background: Color
        let foreground: Color
    }

    private func showCancelledExportToast() {
        showExportToast(ExportToast(text: "Export cancelled", background: Color.black.opacity(0.78), foreground: .white))
    }

    private func showExportToast(_ toast: ExportToast) {
        exportToast = toast
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if exportToast?.id == toast.id {
                exportToast = nil
            }
        }
    }

    private func startVideoExport() {
        if scene.frames.count < 2 {
            showToast("Add more frames first")
            return
        }
        if AppSettings.limitExportKeyframes && scene.frames.count > AppSettings.defaultMaxExportKeyframes {
            Analytics.event("export_limit_hit", [
                "frames_number": scene.frames.count
            ])
            showingExportLimitAlert = true
            return
        }
        launchVideoExport(scene)
    }

    private func exportFirstKeyframes(limit: Int) {
        var trimmed = scene
        if trimmed.frames.count > limit {
            do {
                try trimmed.removeFrames(at: Array(limit..<trimmed.frames.count))
            } catch {
                showToast("Could not trim frames: \(ItemLoadError.text(error))")
                return
            }
        }
        launchVideoExport(trimmed)
    }

    private func launchVideoExport(_ snapshot: StickmanScene) {
        Analytics.event("requested_video", ["frames_number": snapshot.frames.count])
        videoExport.start(scene: snapshot, assets: assets, backgrounds: backgrounds)
    }

    private func showToast(_ text: String, seconds: Double = 2) {
        saveToast = text
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            if saveToast == text {
                saveToast = ""
            }
        }
    }

    private var editSceneDraft: EditSceneDraft {
        EditSceneDraft(
            width: scene.width,
            height: scene.height,
            interframes: scene.interframes,
            noInterpolation: scene.noInterpolation,
            noInterpolationFrames: scene.noInterpolationFrames
        )
    }

    private func applySceneProps(_ draft: EditSceneDraft) {
        undo.commitSceneProps(from: scene)
        scene.width = draft.width
        scene.height = draft.height
        scene.interframes = draft.interframes
        scene.noInterpolation = draft.noInterpolation
        scene.noInterpolationFrames = draft.noInterpolationFrames
        scenePropsSheet = nil
    }

    private func applySceneSize(_ size: SceneSize) {
        undo.commitSceneProps(from: scene)
        scene.width = size.width
        scene.height = size.height
        scenePropsSheet = nil
    }

    private func insert(_ item: Item) {
        prepareSelectionUndo()
        do {
            selectedUnitName = try InstantiateUnit.insert(
                item: item,
                into: &scene,
                assets: assets,
                frameIndices: rearrangeFrames
            )
        } catch {
            showToast(ItemLoadError.text(error))
        }
    }

    private var currentIndexBinding: Binding<Int> {
        Binding(
            get: { scene.currentIndex },
            set: { newIndex in
                if newIndex < 0 || newIndex >= scene.frames.count {
                    assertionFailure("SceneEditorScreen currentIndex \(newIndex) out of \(scene.frames.count)")
                    return
                }
                scene.currentIndex = newIndex
                let units = scene.frames[newIndex].units
                if let selectedUnitName, units.contains(where: { $0.name == selectedUnitName }) {
                    self.selectedUnitName = selectedUnitName
                } else {
                    selectedUnitName = nil
                }
            }
        )
    }

    private func tweenButtonEnabled(for unit: StickmanUnit) -> Bool {
        if scene.frames.count < 2 {
            return false
        }
        if SlavesRegistry.isEnslaved(unit) {
            return false
        }
        let poseLocked = scene.isPoseLocked(unitName: unit.name, frameIndex: scene.currentIndex)
        let colorLocked = scene.isColorLocked(unitName: unit.name, frameIndex: scene.currentIndex)
        if poseLocked && colorLocked {
            return false
        }
        return true
    }

    private var selectedUnitTweenSpan: AutoTweenRange? {
        guard let selectedUnit else { return nil }
        return scene.unitTweens.findContaining(unitName: selectedUnit.name, frameIndex: scene.currentIndex)
    }

    private func tweenChipTitle(_ span: AutoTweenRange) -> String {
        if span.channel == .both {
            return span.easingType.displayName
        }
        return "\(span.easingType.displayName) (\(span.channel.displayName))"
    }

    private func tweenStickStyle(_ index: Int) -> (color: Color?, scale: CGFloat) {
        guard let selectedUnit else {
            return (nil, 1)
        }
        guard let span = scene.unitTweens.findContaining(unitName: selectedUnit.name, frameIndex: index) else {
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

    private func openTweenRange() {
        guard let selectedUnit else {
            return
        }
        if SlavesRegistry.isEnslaved(selectedUnit) {
            return
        }
        if scene.frames.count < 2 {
            return
        }
        tweenDraftRange = resolveTweenInitialRange(unitName: selectedUnit.name)
        tweenDraftChannel = .both
        showingTweenRange = true
    }

    private func resolveTweenInitialRange(unitName: String) -> ClosedRange<Int> {
        if mode == .range, range.upperBound - range.lowerBound >= 2 {
            return range
        }
        if let existing = scene.unitTweens.findContaining(unitName: unitName, frameIndex: scene.currentIndex) {
            return existing.fromFrame...existing.toFrame
        }
        return RangePicker.suggestedTweenRange(current: scene.currentIndex, frameCount: scene.frames.count)
    }

    private func canApplyTween(range: ClosedRange<Int>, channel: TweenChannel) -> Bool {
        guard let selectedUnit else {
            return false
        }
        if range.upperBound - range.lowerBound < 2 {
            return false
        }
        guard range.lowerBound >= 0, range.upperBound < scene.frames.count else {
            return false
        }
        let name = rootTweenName(of: selectedUnit)
        if let intersecting = scene.unitTweens.findIntersecting(
            unitName: name,
            from: range.lowerBound,
            to: range.upperBound,
            channel: channel
        ), intersecting.fromFrame != range.lowerBound || intersecting.toFrame != range.upperBound {
            return false
        }
        return UnitInbetweener.canPropagate(
            scene: scene,
            rootName: name,
            from: range.lowerBound,
            to: range.upperBound,
            channel: channel
        )
    }

    private func tweenRangeWarning(range: ClosedRange<Int>, channel: TweenChannel) -> String? {
        guard let selectedUnit else {
            return nil
        }
        if range.upperBound - range.lowerBound < 2 {
            return nil
        }
        guard range.lowerBound >= 0, range.upperBound < scene.frames.count else {
            return nil
        }
        let name = rootTweenName(of: selectedUnit)
        return UnitInbetweener.rangeWarning(
            scene: scene,
            rootName: name,
            from: range.lowerBound,
            to: range.upperBound,
            channel: channel
        )
    }

    private var tweenEasingInitial: (type: TweenEasing, strength: Float, frequency: Float) {
        let range = tweenApplyRange ?? tweenDraftRange
        if let selectedUnit,
           let span = scene.unitTweens.findExact(
            unitName: rootTweenName(of: selectedUnit),
            from: range.lowerBound,
            to: range.upperBound,
            channel: tweenDraftChannel
           ) ?? scene.unitTweens.findExact(
            unitName: rootTweenName(of: selectedUnit),
            from: range.lowerBound,
            to: range.upperBound
           )
        {
            return (span.easingType, span.easingStrength, span.shakeFrequency)
        }
        return (.NO, Easing.defaultStrength, UnitTweenStorage.defaultShakeFrequency)
    }

    private func openTweenEasing(for span: AutoTweenRange) {
        tweenApplyRange = span.fromFrame...span.toFrame
        tweenDraftChannel = span.channel
        showingTweenEasing = true
    }

    private func applyTweenEasing(type: TweenEasing, strength: Float, frequency: Float) {
        guard let selectedUnit else {
            return
        }
        let range = tweenApplyRange ?? tweenDraftRange
        let from = range.lowerBound
        let to = range.upperBound
        let channel = tweenDraftChannel
        if to - from < 2 {
            assertionFailure("SceneEditorScreen tween range \(from)..\(to) too short")
            return
        }
        let rootName = rootTweenName(of: selectedUnit)
        if !canApplyTween(range: from...to, channel: channel) {
            return
        }
        do {
            try undo.commitTimeline(from: scene)
            let warning = UnitInbetweener.rangeWarning(
                scene: scene,
                rootName: rootName,
                from: from,
                to: to,
                channel: channel
            )
            if try !UnitInbetweener.propagate(
                scene: &scene,
                rootName: rootName,
                from: from,
                to: to,
                easing: type,
                strength: strength,
                shakeFrequency: frequency,
                channel: channel
            ) {
                showToast(warning ?? "Items are different")
                return
            }
        } catch {
            bail(error)
            return
        }
        scene.currentIndex = to
        clampRange()
        tweenApplyRange = nil
    }

    private func deleteSelectedTween() {
        guard let selectedUnit else {
            return
        }
        if scene.unitTweens.findContaining(unitName: selectedUnit.name, frameIndex: scene.currentIndex) == nil {
            return
        }
        do {
            try undo.commitTimeline(from: scene)
            if try scene.removeUnitTweenContaining(unitName: selectedUnit.name, frameIndex: scene.currentIndex) != nil {
                showToast("Tweening removed")
            }
        } catch {
            bail(error)
        }
    }

    @discardableResult
    private func retweenSelectedAfterPoseEdit(frames: [Int]) throws -> Bool {
        guard let selectedUnit, let frame = scene.currentFrameOrNil else {
            return false
        }
        let root = SlavesRegistry.rootMaster(of: selectedUnit, in: frame.units)
        return try scene.retweenEndpoints(unitName: root.name, frames: frames)
    }

    private func rootTweenName(of unit: StickmanUnit) -> String {
        guard let frame = scene.currentFrameOrNil else { return unit.name }
        return SlavesRegistry.rootMaster(of: unit, in: frame.units).name
    }

    private func carrySlaves(old: StickmanUnit, new: StickmanUnit, frameIndex: Int) throws {
        try scene.frames[frameIndex].followAttachedSlaves(old: old, new: new)
    }

    private var unitBinding: Binding<StickmanUnit> {
        Binding(
            get: {
                guard let frame = scene.currentFrameOrNil else {
                    bail(SceneLoadError(message: "StickmanScene currentIndex \(scene.currentIndex) out of \(scene.frames.count)"))
                    return StickmanUnit(name: selectedUnitName ?? "", points: [], edges: [])
                }
                if frame.units.isEmpty {
                    assertionFailure("SceneEditorScreen frame \(frame.id) has no units")
                    return StickmanUnit(name: selectedUnitName ?? "", points: [], edges: [])
                }
                if let selectedUnitName, let unit = frame.units.first(where: { $0.name == selectedUnitName }) {
                    return unit
                }
                return frame.units[0]
            },
            set: { newUnit in
                let frameIndex = scene.currentIndex
                let units = scene.frames[frameIndex].units
                if units.isEmpty {
                    assertionFailure("SceneEditorScreen frame \(scene.frames[frameIndex].id) has no units")
                    return
                }
                do {
                    if let index = units.firstIndex(where: { $0.name == newUnit.name }) {
                        let old = units[index]
                        scene.frames[frameIndex].units[index] = newUnit
                        selectedUnitName = newUnit.name
                        try carrySlaves(old: old, new: newUnit, frameIndex: frameIndex)
                        return
                    }
                    if let activeName = selectedUnitName,
                       let index = units.firstIndex(where: { $0.name == activeName }) {
                        let old = units[index]
                        scene.frames[frameIndex].units[index] = newUnit
                        selectedUnitName = newUnit.name
                        try carrySlaves(old: old, new: newUnit, frameIndex: frameIndex)
                        return
                    }
                    throw SceneLoadError(message: "SceneEditorScreen frame \(scene.frames[frameIndex].id) missing unit '\(newUnit.name)'")
                } catch {
                    bail(error)
                }
            }
        )
    }
}

private struct SetTextSheet: View {
    @Binding var text: String
    @Binding var color: Color
    @Binding var error: String
    var onCancel: () -> Void
    var onApply: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            topPanel
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Text")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(SkeletonChrome.toolLabel)
                        .textCase(.uppercase)
                    TextField("Text", text: $text, axis: .vertical)
                        .font(.system(size: 22))
                        .foregroundStyle(.black)
                        .tint(.black)
                        .textFieldStyle(.plain)
                        .padding(.vertical, 14)
                        .padding(.horizontal, 16)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .lineLimit(1...6)
                    Text("Color")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(SkeletonChrome.toolLabel)
                        .textCase(.uppercase)
                    BonePaperColorRow(color: $color)
                    if !error.isEmpty {
                        Text(error)
                            .font(.system(size: 16))
                            .foregroundStyle(.red)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 18)
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(SkeletonChrome.pane.ignoresSafeArea())
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        .presentationBackground(SkeletonChrome.pane)
    }

    private var topPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                BackCircleButton(action: onCancel)
                Text("Set text")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: onApply) {
                    Text("Apply")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(minWidth: 72)
                        .padding(.vertical, 8)
                        .background(SkeletonChrome.boneNew)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Apply")
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 10)
            SkeletonChrome.bonesAccent.frame(height: 3)
        }
        .background(SkeletonChrome.pane)
    }
}

private struct SaveProjectSheet: View {
    @Binding var name: String
    @Binding var error: String
    var onCancel: () -> Void
    var onSave: () -> Void
    var onOverride: (SavedScenes.Item) -> Void

    @State private var recentItems: [SavedScenes.Item] = []
    @State private var totalSavedCount = 0
    @State private var overrideTarget: SavedScenes.Item?

    var body: some View {
        VStack(spacing: 0) {
            topPanel
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Name")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(SkeletonChrome.toolLabel)
                        .textCase(.uppercase)
                    TextField("Name", text: $name)
                        .font(.system(size: 22))
                        .foregroundStyle(.black)
                        .tint(.black)
                        .textFieldStyle(.plain)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(.vertical, 14)
                        .padding(.horizontal, 16)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .accessibilityIdentifier("save_name_field")
                    if !error.isEmpty {
                        Text(error)
                            .font(.system(size: 16))
                            .foregroundStyle(.red)
                    }
                    if !recentItems.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Or override recent")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(SkeletonChrome.toolLabel)
                                .textCase(.uppercase)
                            HStack(spacing: 10) {
                                ForEach(recentItems) { item in
                                    Button {
                                        if !SceneSaver.isGoodFileName(name) {
                                            error = "Illegal symbols"
                                        } else {
                                            error = ""
                                            overrideTarget = item
                                        }
                                    } label: {
                                        recentSceneTile(item)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("save_recent_\(item.name)")
                                }
                                Spacer(minLength: 0)
                            }
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 18)
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(SkeletonChrome.pane.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(SkeletonChrome.pane)
        .onAppear {
            let allSaved = SavedScenes.collectSaved()
            totalSavedCount = allSaved.count
            recentItems = Array(allSaved.prefix(3))
        }
        .alert(
            "Override?",
            isPresented: Binding(
                get: { overrideTarget != nil },
                set: { if !$0 { overrideTarget = nil } }
            )
        ) {
            Button("Override", role: .destructive) {
                if let item = overrideTarget {
                    overrideTarget = nil
                    error = ""
                    Analytics.event("save_override_recent", [
                        "slots_full": AppSettings.limitProjectSlots && totalSavedCount >= AppSettings.defaultMaxProjectSlots
                    ])
                    onOverride(item)
                }
            }
            Button("Cancel", role: .cancel) {
                overrideTarget = nil
            }
        } message: {
            Text("Delete “\(overrideTarget?.name ?? "")” and save this cartoon as “\(name)”?")
        }
    }

    private func recentSceneTile(_ item: SavedScenes.Item) -> some View {
        ZStack(alignment: .bottomLeading) {
            KFImage.dataProvider(SavedSceneThumbProvider(item: item))
                .fade(duration: 0.2)
                .cancelOnDisappear(true)
                .resizable()
                .scaledToFill()
                .frame(width: 160, height: 64)
                .clipped()
            Text(item.name)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(red: 34 / 255, green: 34 / 255, blue: 34 / 255).opacity(0x55 / 255))
        }
        .frame(width: 160, height: 64)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.white.opacity(0.2), lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var topPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                BackCircleButton(action: onCancel)
                Text("Save project as")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: onSave) {
                    Text("Save")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(minWidth: 72)
                        .padding(.vertical, 8)
                        .background(SkeletonChrome.boneNew)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Save")
                .accessibilityIdentifier("save_confirm")
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 10)
            SkeletonChrome.bonesAccent.frame(height: 3)
        }
        .background(SkeletonChrome.pane)
    }
}

struct Ter2Screen: View {
    var body: some View {
        DemoSceneScreen(resource: "ter2", subdirectory: "testdata")
    }
}

struct StonedummyScreen: View {
    var body: some View {
        DemoSceneScreen(resource: "demo_stonedummy")
    }
}

struct DemoSceneScreen: View {
    private let load: () throws -> (StickmanScene, UnitAssets, BackgroundAssets)
    private let tutorial: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var loaded: (StickmanScene, UnitAssets, BackgroundAssets)?
    @State private var loadStarted = false

    init(resource: String, subdirectory: String = "demo", tutorial: Bool = false) {
        load = { try SceneLoader.load(resource: resource, subdirectory: subdirectory) }
        self.tutorial = tutorial
    }

    var body: some View {
        Group {
            if let loaded {
                SceneEditorScreen(
                    scene: loaded.0,
                    assets: loaded.1,
                    backgrounds: loaded.2,
                    tutorial: tutorial
                )
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.white.ignoresSafeArea(edges: [.horizontal, .bottom]))
                    .ignoresSafeArea(edges: .horizontal)
                    .modifier(StatusBarClearance())
                    .overlay(alignment: .topLeading) {
                        FullscreenBackButton()
                    }
                    .toolbar(.hidden, for: .navigationBar)
            }
        }
        .onAppear(perform: loadIfNeeded)
    }

    private func loadIfNeeded() {
        if loaded != nil || loadStarted { return }
        loadStarted = true
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let built = try load()
                DispatchQueue.main.async {
                    loaded = built
                }
            } catch {
                failSceneLoad(ItemLoadError.text(error))
            }
        }
    }

    private func failSceneLoad(_ text: String) {
        print("Scene load failed: \(text)")
        DispatchQueue.main.async {
            ToastCenter.show(text)
            dismiss()
        }
    }
}

#Preview {
    NavigationStack {
        Ter2Screen()
    }
}
