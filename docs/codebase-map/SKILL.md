---
name: ios-codebase-map
description: >-
  Routing table for the iOS codebase (at_elements): maps UI/product terms (pack
  list, scene editor, constructor, BonePaper, paywall, audio, backgrounds,
  export, etc.) to exact Swift files and buried sheets/views. Read first when
  locating iOS code.
---

# iOS Codebase Map

Quick routing table for finding the right files in `at_elements`. Not an exhaustive file tree—covers the areas where names don't obviously match UI terms, plus types buried inside larger files.

## Roots

- `at_elements/App/` — app entry (`at_elementsApp.swift`, `ContentView.swift`, `Analytics.swift`)
- `at_elements/Screens/` — top-level screens & modal sheets
- `Shared/Model/` — scene, skeleton, tween, audio, undo, settings, limits
- `Shared/UI/` — panels, canvas, bars, dialogs, paywall
- `Shared/Loaders/` — `.ats`/`.ati`/`.atp` I/O, interpolators, video/audio export, seeding
- `Shared/Manifest/` — pack manifest parsing, aliases, translation, external packs
- `Shared/Background/` — background catalog, store, resolver
- `Shared/Billing/` — StoreKit 2 (`Purchases.swift`)
- `Vendor/BonePaper/Sources/BonePaper/` — drawing/paint editor (Swift package)
- Ignore `Vendor/FFmpeg/` and `Vendor/FlexColorPicker/` when searching app code.

## Concept / UI Term → Files

| When asked about… | Look here |
|---|---|
| **Pack list (in-editor Insert chooser)** | `Shared/UI/ItemChooserPanel.swift` (`packsList`, `itemsList`, custom `@` tile) |
| **Pack list (Settings → Installed Packs)** | `InstalledPacksSheet` inside `Shared/UI/AppSettingsSheet.swift` |
| **Pack storage, import, manifest, aliases** | `Shared/Loaders/InstalledPacks.swift`, `IncomingPack.swift`; `Shared/Manifest/{Manifest,ExternalPack,ManifestXML,PackModels,PackAlias,PackTranslator}.swift` |
| **Landing / Home screen & projects grid** | `at_elements/Screens/LandingScreen.swift`; `LandingProjectsGrid` inside `SavedScenesScreen.swift`; `SavedScenes.swift`, `SavedSceneThumbProvider.swift` |
| **Scene editor (main animation editor)** | `at_elements/Screens/SceneEditorScreen.swift`, `Shared/UI/{MainPanel,SideMenu,DualNavigation,DualNavigationChrome,SeekFramesBar,FrameOpsPanel,UnitPropertiesPanel,PresentUnitsPanel,AdvancedUnitSheet,EditSceneSheet}.swift` |
| **Canvas / hit-testing / pose dragging** | `Shared/UI/SkeletonCanvas.swift`, `Shared/Model/StickmanScene.swift`, `Shared/Model/UnitAssets.swift` |
| **Frames bar / page jump / scrubbing / range bar** | `Shared/UI/SeekFramesBar.swift`, `Shared/UI/DualNavigationChrome.swift`, `Shared/UI/VerticalRangeBar.swift`, `at_elements/Screens/RangeDialogSheet.swift` |
| **Constructor / Skeleton / Item editor** | `at_elements/Screens/{SkeletonScreen,SkeletonPreviewScreen,SkeletonSaveScreen}.swift`, `Shared/UI/{SkeletonToolsPanel,SkeletonEditSession,BonesGalleryPanel,EditPointDialog,BoneShiftPreview}.swift`, `Shared/Model/{SkeletonUndo,SkeletonOnion,BoneStretch,BonePictureSplit}.swift`, `Shared/Loaders/{ItemConstructor,ItemLoader,ItemSaver}.swift` |
| **Custom items (`@` pack) & templates** | `at_elements/Screens/{CustomItemsListScreen,CustomItemThumbProvider,TemplatePosterProvider}.swift`, `Shared/Loaders/{CustomItems,CustomsSeeder,IncomingItem,AssetTemplates}.swift` |
| **BonePaper (drawing / brush / fill / colors)** | `Vendor/BonePaper/Sources/BonePaper/{Screen,Canvas,Document,Chrome,Config,Replay}/` (`BonePaperScreen.swift`, `BonePaperDocument.swift`, `BonePaperDrawView.swift`, `BonePaperStageView.swift`) |
| **Backgrounds (chooser & animator)** | `at_elements/Screens/{BgChooserSheet,BgAnimatorScreen}.swift`, `Shared/Background/{BackgroundCatalog,BackgroundStore,BackgroundResolver,BackgroundEntry}.swift`, `Shared/Model/{BackgroundAssets,BackgroundTweenStorage}.swift`, `Shared/Loaders/BackgroundInbetweener.swift` |
| **Camera & camera effects** | `at_elements/Screens/CameraAnimatorScreen.swift`, `Shared/UI/CameraEffectPanel.swift`, `Shared/Model/{CameraEffect,CameraTweenStorage,PictureMove}.swift`, `Shared/Loaders/{CameraInbetweener,CameraMoveInterpolator}.swift` |
| **Audio / sounds / timeline** | `at_elements/Screens/AudioScreen.swift`, `Shared/UI/SceneAudioViews.swift`, `Shared/Model/{SceneAudio,SceneAudioUndo}.swift`, `Shared/Loaders/{AudioFiles,AudioPlayback,AudioMerger,PreviewSoundtrack,SceneAudioArchive}.swift` |
| **Assets library (user images & sounds)** | `at_elements/Screens/AssetsLibrarySheet.swift`, `Shared/Loaders/{ImageLibrary,AudioFiles}.swift` |
| **Tweens, easing, speed, FBF** | `at_elements/Screens/{EasingChoiceSheet,SpeedEffectsScreen,FBFAnimationSheet}.swift`, `Shared/UI/{EasingCurvePreview,SpeedCurveEditor}.swift`, `Shared/Model/{UnitTweenStorage,UnitTweenEffects,Easing,SpeedModifier,FBFAnimation}.swift`, `Shared/Loaders/{UnitInbetweener,UnitStateInterpolator,NlerpInterpolator,NullInterpolator}.swift` |
| **Scene save / load / autosave / incoming files** | `Shared/Loaders/{SceneLoader,SceneSaver,SceneAutosaver,SceneThumbRenderer,VerifiedArchive,IncomingScene,IncomingItem,IncomingPack}.swift`, `Shared/UI/SceneOpener.swift`, `at_elements/App/at_elementsApp.swift` (`onOpenURL`) |
| **Video export & fullscreen playback** | `at_elements/Screens/{VideoExport,JpegVideoAssembler,FullscreenPreviewScreen}.swift`, `Shared/Loaders/{MovieGenerator,FrameRasterizer,JpegSequenceWriter,OutroSlateRenderer}.swift`, `Shared/UI/PreviewSeekBar.swift` |
| **Monetization, PRO, paywall, limits, early adopters** | `Shared/Billing/Purchases.swift`, `Shared/UI/{PaywallSheet,RiderView,RiderFall}.swift`, `Shared/Model/{Records,AppSettings}.swift`, `docs/StoreKitConfig.storekit` |
| **Settings & debug flags** | `Shared/UI/AppSettingsSheet.swift`, `Shared/Model/{AppSettings,DevFlags}.swift`, `Shared/FeatureFlags.swift` |
| **Speech bubbles & fonts** | `Shared/Model/BubbleMeta.swift`, `Shared/Loaders/StickmanFonts.swift`, `SetTextSheet` in `SceneEditorScreen.swift` |
| **Tutorial** | `Shared/UI/{TutorialSpotlight,ReplayOverlay}.swift`, `TutorialStep` in `SceneEditorScreen.swift` |

## Buried Views & Sheets (not discoverable by filename)

- `InstalledPacksSheet` → `Shared/UI/AppSettingsSheet.swift`
- `LandingProjectsGrid` → `at_elements/Screens/SavedScenesScreen.swift`
- `ScenePropsSheet`, `SetTextSheet`, `SaveProjectSheet`, `DemoSceneScreen` → `at_elements/Screens/SceneEditorScreen.swift`
- `SkeletonPreviewPanel`, `SkeletonLeftPanel`, `SkeletonSecondaryPanel`, `SkeletonSideMenu` → `Shared/UI/SkeletonToolsPanel.swift`
- `BackgroundThumbContextMenu`, `FlexColorPickerSheet` → `at_elements/Screens/BgAnimatorScreen.swift`
- `AudioVolumeSheet` → `at_elements/Screens/AudioScreen.swift`
- `CopyCustomItemSheet` → `at_elements/Screens/CustomItemsListScreen.swift`
- `CustomSceneSizeSheet` → `Shared/UI/EditSceneSheet.swift`
- `TutorialFinishOverlay` → `Shared/UI/ReplayOverlay.swift`
- `SceneLoadingOverlay` → `Shared/UI/SceneOpener.swift`

## Related Docs

- `doc/gotchas.md` — non-obvious invariants (PictureMove order, PackAlias, StoreKit local config, gesture traps, iPad pinch zoom)
- `docs/monies.md`, `docs/ios_monetization.md` — monetization rules & cohort limits
- `docs/error-handling.md` — fail-loud policy & archive verification
- `doc/analytics_events.md` — PostHog event inventory
