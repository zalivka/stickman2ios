# Bone-Scoped State, Opacity & Color Effects (iOS)

Architecture and UI plan for `at_elements` (iOS). Companion to `docs/bonescoped/bone_scoped_transform.md`.

---

## 1. Scope & Non-Goals

Move three unit-wide visual controls down to individual bones while keeping existing unit-wide behavior, plus decouple attached slave items from master opacity/color edits:

1. **Asset state change**, including frame-by-frame (`FBFAnimation`) state animation.
2. **Opacity** (`StickmanUnit.alpha` + per-bone multiplier).
3. **Color effects** (`CameraEffect`: `.fade`, `.desaturate`, `.colorize`).
4. **Master/slave decoupling for opacity & color effects** (§7): let users edit a master item's opacity or color effect without clobbering attached slave accessories (visors, swords, hats).

Non-goals:

- **No bone-scoped tweening.** Tween spans (`UnitTweenStorage` / `AutoTweenRange`) remain unit-scoped. Unit-level color spans (and plain playback/export in-betweens) interpolate bone-level alpha and color effects automatically (§5.3), but there are no bone-level spans, easing curves, or per-bone locks.
- **No bone-scoped flip.** Whole-unit `flipUnit(named:)` stays unit-wide.
- **No new `.ati`/`.atp` asset format.** `UnitAssets` already stores edge assets per `(EdgeKey, state)`. Only scene `.ats` `model.xml` `<point>` attributes and optional `FBFAnimation.boneId` in `animations_v2.txt` are added.

Both unit-level and bone-level forms coexist on the same item and frame: a bone with no override inherits the unit-level value.

---

## 2. Bone Identity & Data Model (`Shared/Model/StickmanScene.swift`)

A bone is the edge from a non-base `StickmanPoint` to its `parentId`. `StickmanEdge` is derived and rebuilt by `StickmanUnit.link()`, so per-bone state **must** live on the non-base `StickmanPoint`, keyed by `point.id`. Reject bone-scoped overrides on base points (`point.isBase == true`) and on `.bubble` units.

Because `StickmanPoint`, `StickmanUnit`, and `StickmanFrame` are Swift value types (`struct`), undo (`SceneUndo`), `CopyPasteBuffer`, frame cloning, and `NlerpInterpolator` (`var endPoint = end1` at `NlerpInterpolator.swift:194`) preserve all point fields automatically.

### 2.1 Fields on `StickmanPoint` (`StickmanScene.swift:19-33`)

```swift
struct StickmanPoint: Identifiable {
    ...
    /// Per-bone asset state override; nil inherits StickmanUnit.assetsState.
    var stateOverride: Int? = nil
    /// Per-bone opacity multiplier in 0...1; 1 inherits StickmanUnit.alpha unchanged.
    var alpha: CGFloat = 1
    /// Per-bone color effect override; .none (isZero) inherits StickmanUnit.effect.
    var effect: CameraEffect = .none
}
```

| State on `StickmanPoint` | Inherit sentinel | Combination with unit value |
|---|---|---|
| `stateOverride` | `nil` | Override (`stateOverride ?? unit.assetsState`) |
| `alpha` | `1` | Multiply (`unit.alpha * point.alpha`) |
| `effect` | `.none` (`isZero`) | Override (`point.effect.isZero ? unit.effect : point.effect`) |

Why these rules:
- **Opacity multiplies** so fading out a whole character still fades bones that have local opacity.
- **Color effect overrides** (no matrix composition in v1): composing two different effect kinds (e.g., unit `.fade` + bone `.colorize`) is non-commutative and hard to predict.
- **Asset state overrides** because each edge displays one discrete state index.

### 2.2 Single Shared Resolver on `StickmanUnit`

Route every draw, bounds, export, and tween consumer through one set of helpers:

```swift
extension StickmanUnit {
    func effectiveState(for point: StickmanPoint) -> Int {
        if point.isBase { return assetsState }
        return point.stateOverride ?? assetsState
    }

    func effectiveEffect(for point: StickmanPoint) -> CameraEffect {
        if point.isBase || point.effect.isZero { return effect }
        return point.effect
    }

    var hasBoneVisualOverrides: Bool {
        points.contains { !$0.isBase && ($0.stateOverride != nil || $0.alpha < 1 || !$0.effect.isZero) }
    }
}
```

### 2.3 `applyPose(from:channel:)` (`StickmanScene.swift:525-544`)

- `if channel.includesMotion`: already copies only `x`, `y`, `scale`, `flipped` — bone alpha and color effects will **not** leak during motion-only bakes.
- `if channel.includesColor`: extend to also copy `points[i].alpha` and `points[i].effect` (matched by `point.id`) alongside `unit.alpha` and `unit.effect`.

---

## 3. Per-Bone Asset State & FBF Animation

### 3.1 Current asset store (`Shared/Model/UnitAssets.swift`)

`UnitAssets` already stores edge bitmaps per `(EdgeKey, state)`:
- `getDrawable(_ key: EdgeKey, state: Int) -> EdgeAsset?` (`UnitAssets.swift:382-390`) resolves the requested state with fallback to `stateDefault` (`0`) and unflipped fallback.
- `states(for fullname: String) -> [Int]` (`UnitAssets.swift:1355`) collects all state numbers across every edge of a unit.

Add an edge-scoped lookup:
```swift
func states(for fullname: String, from: Int, to: Int, flipped: Bool) -> [Int]
```
For an explicit `point.stateOverride`, validate that the state exists on that edge rather than silently showing state `0` (keep default-state fallback only for inherited unit-level `assetsState`).

### 3.2 Consumers that must switch from `unit.assetsState` to `unit.effectiveState(for:)`

| File | Current read | Required change |
|---|---|---|
| `Shared/UI/SkeletonCanvas.swift:1000` (`drawBitmaps`) | `assets.getDrawable(key, state: drawn.assetsState)` | Pass `drawn.effectiveState(for: to)` before sorting `bones` by `asset.weight` (iOS sorts dynamically per draw, so z-order updates immediately) |
| `Shared/Loaders/FrameRasterizer.swift:315` (`drawBitmaps`) | `assets.getDrawable(key, state: drawn.assetsState)` | Pass `drawn.effectiveState(for: to)` before sorting `bones` by `asset.weight` |
| `Shared/Model/UnitAssets.swift:393-427` (`assetCornerPoints`) | Uses a single `state` for every edge | Resolve `unit.effectiveState(for: end)` per edge so export camera culling (`FrameRasterizer.unitBoundingBox`), `SceneThumbRenderer.posterLayout`, and `combinedBounds` reflect per-bone states |
| `Shared/Model/SkeletonOnion.swift:56` (`worldOverlay`) | `assets.getDrawable(key, state: unit.assetsState)` | Use `unit.effectiveState(for: to)` for parity |

### 3.3 Frame-by-Frame State Animation (`FBFAnimation.swift`, `OngoingAnimations.swift`)

1. **`FBFAnimation`** (`Shared/Model/FBFAnimation.swift`):
   - Add `var boneId: Int? = nil`. Swift `Codable` decodes absent JSON keys for `Int?` as `nil`, so legacy `animations_v2.txt` archives stay 100% compatible.
   - Add a composite key helper:
     ```swift
     var storageKey: String {
         boneId.map { "\(unitname)@\($0)" } ?? unitname
     }
     ```
     `StickmanScene.unitAnimations: [String: FBFAnimation]` holds both unit-level (`"hero#1"`) and bone-level (`"hero#1@5"`) entries without colliding. Multiple bones on the same unit can run independent FBF loops/periods/ranges simultaneously. If both a unit-level and bone-level FBF run on the same unit, the bone-level entry wins on its bone because `stateOverride != nil` takes precedence over `assetsState`.
2. **All callers indexing `scene.unitAnimations`** must switch from bare `unitName` to `storageKey` (or filter by `animation.unitname`):
   - `SceneLoader.loadAnimations` (`Shared/Loaders/SceneLoader.swift:125-150`): insert under `animation.storageKey`.
   - `SceneSaver.documentBytes` (`Shared/Loaders/SceneSaver.swift:115`): sort deterministically by `($0.unitname, $0.boneId ?? -1)`.
   - `CopyPasteBuffer.animations(from:copied:)` (`Shared/Model/CopyPasteBuffer.swift:210-225`): match copied units against `animation.unitname` (not dictionary key) and keep `animation.storageKey`.
   - `StickmanScene.pasteFrames` (`Shared/Model/StickmanScene.swift:1387-1400`): insert under `copy.storageKey`.
   - `SceneEditorScreen.applyUnitNumber` (`at_elements/Screens/SceneEditorScreen.swift:1430-1438`): migrate **every** entry whose `animation.unitname == oldName` (unit-level and all bone-level entries) to `newName` and its updated `storageKey`.
   - `MovieGenerator.swift:17-20` & `JpegSequenceWriter.swift:110-113`: build `stateLists` keyed by `storageKey` — for `boneId == nil` use `assets.states(for: anim.unitname)`, for `let boneId` resolve the edge `(parentId, boneId)` and use `assets.states(for: anim.unitname, from: parentId, to: boneId, flipped: unit.flipped)`.
3. **`OngoingAnimations`** (`Shared/Loaders/OngoingAnimations.swift:36-92`):
   - Iterate `(key, animation)` in `source.unitAnimations`, locate the unit by `animation.unitname`, and key `state.running` / `state.dropped` by `key`.
   - In `tick(...)`:
     - `animation.boneId == nil`: write `unit.assetsState` (existing behavior).
     - `let boneId = animation.boneId`: advance over the edge's `states` and write `unit.points[pointIndex].stateOverride = nextState`.
   - Because `MovieGenerator.streamFrames` generates fresh `StickmanFrame` values, FBF mutations never touch editor keyframes.

Note on interpolation: `NlerpInterpolator.inbetween` initializes every non-base point from `end1` (`NlerpInterpolator.swift:194`), so `stateOverride` is keyframe-hold between frames, matching unit-level `assetsState`.

---

## 4. Per-Bone Opacity

### 4.1 Live Editor & Preview (`Shared/UI/SkeletonCanvas.swift`)

Current `drawUnitContent` (`SkeletonCanvas.swift:556-596`) wraps `drawBitmaps` in one outer `context.drawLayer` applying `layer.opacity = Double(drawn.alpha)`.

- **Keep the outer unit `drawLayer` for `drawn.alpha`** (when `drawn.alpha < 1`) so whole-unit fades still composite cleanly without joint double-blending.
- **Inside `drawBitmaps`** (`SkeletonCanvas.swift:1026-1050`), apply **only** `toPoint.alpha` inside each bone's existing `context.drawLayer`:
  ```swift
  if toPoint.alpha < 1 {
      ctx.opacity = Double(min(max(toPoint.alpha, 0), 1))
  }
  ```
- **Never multiply `drawn.alpha` inside `drawBitmaps`** while the outer opacity layer is active, or a faded unit renders at `drawn.alpha * drawn.alpha * point.alpha`.
- Accept per-bitmap overlap semantics for bone-level opacity (a semi-transparent forearm over a torso shows the torso through it) rather than allocating extra composite layers per bone.

### 4.2 Export, Thumbnails & Paywall (`Shared/Loaders/FrameRasterizer.swift`)

Current `FrameRasterizer.drawBitmaps` (`FrameRasterizer.swift:303-350`) passes `alpha` directly to `drawImage(bitmap, alpha:)` per bone without a transparency layer.

- **Recommended parity with `SkeletonCanvas`**: when `drawn.alpha < 1`, wrap the bone loop in a unit-level transparency layer:
  ```swift
  context.setAlpha(drawn.alpha)
  context.beginTransparencyLayer(auxiliaryInfo: nil)
  // draw each bone with alpha: toPoint.alpha
  context.endTransparencyLayer()
  ```
  - **Verify carefully**: `UIImage.draw(in:blendMode:alpha:)` ignores `CGContext` global alpha during its own draw (`FrameRasterizer.swift:243`), while `endTransparencyLayer()` composites the offscreen layer using the context alpha set before `beginTransparencyLayer`. Confirm on a test frame (`unit.alpha = 0.5, point.alpha = 0.5`) that the output pixel alpha is `0.25` (not `0.125` or `0.5`).
  - If instead staying on flat per-bitmap alpha in `FrameRasterizer`, pass `alpha: drawn.alpha * toPoint.alpha` (never combine both).

---

## 5. Per-Bone Color Effects

### 5.1 Live Editor & Preview (`Shared/UI/SkeletonCanvas.swift`)

**Critical `GraphicsContext` double-filter trap:**
Current `drawUnitContent` (`SkeletonCanvas.swift:580-591`) puts `layer.addFilter(.colorMatrix(colorMatrix))` on the **outer** unit `drawLayer`. If that stays on the outer layer while `drawBitmaps` also applies a bone's color matrix:
- Inherited bones get the unit's color matrix applied **twice**.
- Overridden bones get their own matrix *followed by* the unit's matrix on top.

**Fix**:
1. **Fast path** (`!drawn.hasBoneVisualOverrides`): keep the existing single outer `drawLayer` with unit `opacity` + unit `colorMatrix` so normal units pay zero extra per-bone filter work.
2. **Per-bone path** (`drawn.hasBoneVisualOverrides`):
   - Outer `drawLayer`: apply **only** `layer.opacity = Double(drawn.alpha)` (when `< 1`), **no** `.colorMatrix`.
   - Inside each bone's `drawLayer` in `drawBitmaps`: resolve `let fx = drawn.effectiveEffect(for: toPoint)`. If `let cm = fx.unitSwiftUIColorMatrix`, call `ctx.addFilter(.colorMatrix(cm))` before `ctx.draw(Image(...))`.

Onion skins in `SkeletonCanvas` are skeleton-only (`drawSkeleton(..., dim: true)` at lines 320-322), so they are unaffected by bone color effects.

### 5.2 Export, Thumbnails & Paywall (`Shared/Loaders/FrameRasterizer.swift`)

In `FrameRasterizer.drawBitmaps` (`FrameRasterizer.swift:347`), replace `drawn.effect` with `let fx = drawn.effectiveEffect(for: toPoint)`:
```swift
let fx = drawn.effectiveEffect(for: toPoint)
let bitmap = fx.isZero ? picture.image : fx.applyUnitColorMatrix(to: picture.image)
```
Because `FrameRasterizer` already invokes `applyUnitColorMatrix` inside the bone loop, per-bone effects add zero extra CPU overhead — and when only 1 bone is tinted on an otherwise neutral unit, export is *faster* than a unit-wide tint because the remaining bones skip `applyMatrix`.

### 5.3 Color Tween & Playback Interpolation (`UnitStateInterpolator.swift`, `UnitInbetweener.swift`)

1. **`UnitStateInterpolator.applyUnitColorTween`** (`Shared/Loaders/UnitStateInterpolator.swift:38-64`):
   - After updating `unit.alpha` and `unit.effect`, loop over `unit.points.indices` where `!unit.points[i].isBase`:
     - Match `startPt` and `endPt` by `id`.
     - Interpolate `alpha`: `min(max(startPt.alpha + (endPt.alpha - startPt.alpha) * CGFloat(colorU), 0), 1)`.
     - Interpolate **effective** effects (`start.effectiveEffect(for: startPt)` → `end.effectiveEffect(for: endPt)`) via `CameraMoveInterpolator.tweenEffect(...)`:
       - Write the result to `unit.points[i].effect` only when `!startPt.effect.isZero || !endPt.effect.isZero`; otherwise keep `.none` so unmodified bones keep inheriting the tweened unit effect cleanly.
       - **Why effective effects matter**: If Frame A has unit `.fade` red 80% with bone `.none` (inheriting red) and Frame B has bone `.colorize` blue 80%, tweening raw `point.effect` (`NONE → COLORIZE`) causes a visual pop at `t = 0.01` where the bone abruptly stops inheriting unit red and jumps to near-neutral `COLORIZE 0.8%`. Using effective endpoints prevents the pop and lets `canTween` reject incompatible kinds loudly.
   - Note: `UnitStateInterpolator.inbetween` (`UnitStateInterpolator.swift:127-135`) already calls `applyUnitColorTween` linearly between adjacent keyframes when no color span exists, so bone alpha and bone effects automatically interpolate during playback/export.
2. **`UnitInbetweener.endpointEffectsCompatible`** (`Shared/Loaders/UnitInbetweener.swift:158-185`):
   - For the root unit and every attached slave, in addition to checking `start.effect.canTween(with: end.effect)`, verify `start.effectiveEffect(for: sPt).canTween(with: end.effectiveEffect(for: ePt))` for every non-base point.

---

## 6. XML Persistence (`Shared/Loaders/SceneLoader.swift`)

Optional `<point>` attributes in `model.xml`, omitted when at default so legacy scenes stay identical and older builds ignore unknown attributes:

| Attribute | Format | Omit when |
|---|---|---|
| `state="N"` | Non-negative `Int` | `stateOverride == nil` |
| `alpha="0.5"` | `XMLWrite.float` in `0...1` | `alpha == 1` |
| `fx="COLORIZE ..."` | `CameraEffect.serialize()` | `effect.isZero` |

1. **Serialize** (`SceneXML.serialize(_ point:unitName:)`, lines 447-487): emit only when `!point.isBase`.
2. **Parse** (`SceneXML.FastSink.parsePointFast`, lines 879-975):
   - `case 2:` `fx` (`102, 120`) → `CameraEffect.parse(Self.unescapeXML(valStart, valLen))`
   - `case 5:` `state` (`115, 116, 97, 116, 101`) → non-negative `Int` (reject `< 0` loudly)
   - `case 5:` `alpha` (`97, 108, 112, 104, 97`) → `Double` in `0...1` (reject out-of-range or NaN loudly)
   - Discard/reject on `isBase == true`.
3. **Item templates (`ItemLoader.swift`)**: Do **not** serialize scene bone overrides into `.ati` definitions.

---

## 7. Excluding Slaves from Master Opacity & Color Effects

### 7.1 Why it fails today

When a slave accessory (e.g., a glowing/pulsing visor, sword, or hat) is attached to a master stickman, the engine **already** supports independent master/slave opacity, color effects, and `TweenChannel.COLOR` (`PULSE_COLOR`):
- Each slave `StickmanUnit` stores and serializes its own `alpha` and `effect`.
- `UnitInbetweener.propagate` (`Shared/Loaders/UnitInbetweener.swift:53-65`) bakes the root master and each attached slave separately from their own start/end states. If master endpoints are `.none` and slave endpoints are `.colorize` with `PULSE_COLOR`, the master stays neutral while the visor pulses.

The only reason editing the master clobbers the visor today is that `StickmanFrame.setUnitAlpha(_:unitNamed:)` and `StickmanFrame.setUnitEffect(_:unitNamed:)` (`Shared/Model/StickmanScene.swift:638-667`) unconditionally expand `let names = [name] + slaves.allSlaves(of: name)`.

### 7.2 API Changes

Add `includingSlaves: Bool = true` to both mutators in `Shared/Model/StickmanScene.swift`:

```swift
mutating func setUnitAlpha(_ alpha: CGFloat, unitNamed name: String, includingSlaves: Bool = true) throws
mutating func setUnitEffect(_ effect: CameraEffect, unitNamed name: String, includingSlaves: Bool = true) throws
```

When `includingSlaves == false`, skip `slaves.allSlaves(of: name)` and mutate only `[name]`. Thread `includingSlaves` through `SceneEditorScreen`'s opacity and effect callbacks (`previewSelectedOpacity`, `commitSelectedOpacity`, `selectSelectedEffectKind`, `selectSelectedEffectColor`, `pickSelectedEffectCustomColor`, `previewSelectedEffectPower`, `commitSelectedEffectPower`, `applySelectedUnitEffect`).

`retweenEndpoints(unitName:frames:)` already locates the root master and checks `endpointEffectsCompatible` on each unit against its own endpoints, so editing the master with `includingSlaves = false` leaves valid slave color spans intact.

### 7.3 Slave Toggle UI (`UnitPropertiesPanel.swift`)

1. **Visibility**: Show only when the selected unit actually has attached slaves on the current frame (`!frame.slaves.allSlaves(of: unit.name).isEmpty`) and editing at unit scope.
2. **Placement**: Compact toggle inside `opacityOverlay` and `effectsOverlay` right below the `Apply` button — `+ Attached` (ON, accent) vs `Only this` (OFF, muted). Fits cleanly inside `86pt` / `112pt` widths.
3. **Smart default on overlay open**:
   - **Default ON (`true`)** when every attached slave currently matches the master's `alpha` (Opacity) or `effect` (Effects) — preserves existing muscle memory ("fade character + hat together").
   - **Default OFF (`false`)** when any attached slave already diverges from the master — prevents accidentally wiping a custom visor glow when returning to adjust the master.
4. **Tweening a slave while master stays neutral**: Because `UnitInbetweener.propagate` (`UnitInbetweener.swift:21`) starts from the root master, users create a `TweenChannel.COLOR` span on the root master with master endpoints at `.none` and slave endpoints at `.colorize` (verify `CameraMoveInterpolator.tweenEffect` returns `.none` when both endpoints are `.none`, even under `PULSE_COLOR`).

---

## 8. iOS UI Design (`UnitPropertiesPanel`, `SkeletonCanvas`, `SceneEditorScreen`)

### Constraints from `at_elements`

- Right-hand inspector (`UnitPropertiesPanel`) is **`86pt` wide** (`112pt` when `showingEffects == true`).
- On **iPhone**, the effect power slider (`CameraEffectPowerBar`) is a bottom canvas overlay in `SceneEditorScreen.swift:262-280`; on **iPad**, `VerticalOpacityBar` is embedded inside `UnitPropertiesPanel.effectsOverlay` (`UnitPropertiesPanel.swift:316-340`).
- `SkeletonCanvas` clears `dragRef.nodeId` on every `endTouch()` (`SkeletonCanvas.swift:1635`) — `.editor` mode currently has no persistent selected bone after finger lift.
- All edits must obey `rearrangeFrames` (multi-frame selection), push undo via `prepareSelectionUndo()`, respect `isColorLocked` / `isPoseLocked`, and trigger `retweenSelectedAfterPoseEdit`.

### 8.1 Entry Point: Unified `Bone` Sub-Inspector vs Per-Panel `ALL | BONE`

Two ways to expose bone-scoped controls in `UnitPropertiesPanel`:

- **Option 1 — `ALL | BONE` toggle inside `statesOverlay`, `opacityOverlay`, `effectsOverlay`**:
  - Adds zero new buttons to the main `UnitPropertiesPanel` list.
  - **Drawback once slave toggle (§7) and bone transforms (`bone_scoped_transform.md`) are included**: stacking `Apply` + `ALL | BONE` + `+ Attached | Only this` + bone thumbnail inside an `86pt` column on iPhone landscape (~375pt tall) crowds out `VerticalOpacityBar` and `EffectPaletteControls`, and Picture Transform has no unit-level overlay to host an `ALL | BONE` toggle anyway.
- **Option 2 — Dedicated `Bone` button in `UnitPropertiesPanel` (Recommended if pairing with `bone_scoped_transform.md`)**:
  - Keep unit-level `States`, `Opacity`, and `Effects` clean (only showing `+ Attached` when slaves exist).
  - Add one `Bone` button (hidden on `.bubble` units) that opens a `Bone` sub-inspector (`86pt` / `112pt`) with a shared 40×40pt selected-edge bitmap thumbnail at top and 4 bone tools (`Transform`, `States`, `Opacity`, `Effects`) + `Reset`.
  - Switching between fading, tinting, swapping state, and transforming the *same* bone takes one tap with zero accidental unit-vs-bone confusion.

*(If State/Opacity/Effects ship without Picture Transform, Option 1 remains viable — just suppress `+ Attached` whenever `BONE` scope is selected so the two toggles never stack.)*

### 8.2 Canvas Bone Selection & Visual Feedback (`SkeletonCanvas`)

1. **State in `SceneEditorScreen`**:
   - `@State private var selectedBonePointId: Int? = nil`
   - `@State private var bonePickMode: Bool = false`
   - Reset both to `nil` / `false` whenever `selectedUnitName` changes or becomes `nil`.
2. **Tap-to-pick without moving the pose**:
   - While in bone pick mode (`bonePickMode == true`), `SkeletonCanvas.handleDrag` hit-tests **bone segments** (`from → to`, falling back to nearest non-base point) on `selectedUnit` and updates `selectedBonePointId` without pushing undo or dragging any joint.
   - Draw the selected bone edge at `2.5×` width in high-contrast accent color with a ring on `to`, and dim the unit's other edges so the target bone is unmistakable on dense rigs.
3. **Bone identity header**:
   - Render a **40×40pt thumbnail of the selected edge's actual bitmap** from `UnitAssets` (plus `semanticName` if non-empty), or `"Tap bone"` when `selectedBonePointId == nil`. Avoid invented `"Bone #7"` labels.

### 8.3 Per-Feature Sub-Panel Details

- **States (`statesOverlay` / `FBFAnimationSheet`)**:
  - Populate from `assets.states(for: unit.name, from: edge.from, to: edge.to, flipped: unit.flipped)`. If the edge has only 1 state, show `"1 state only"`.
  - First row: `Auto` (`stateOverride = nil`, inherit unit state).
  - Consider showing actual edge bitmap thumbnails (44pt) with the state index badge instead of bare numbers.
  - `Animate` opens `FBFAnimationSheet` bound to `(unitName, boneId)` reading/writing `scene.unitAnimations[storageKey]`.
  - Unit-level state change leaves existing bone overrides intact.
- **Opacity (`opacityOverlay`)**:
  - Drives `VerticalOpacityBar` from `selectedPoint.alpha`, writing via `setBoneAlpha(_:unitNamed:pointId:)` across `rearrangeFrames` (gated by `colorLocked`).
  - Dragging to `100%` (or tapping `Reset`) restores neutral multiplier `1.0`.
- **Effects (`effectsOverlay` + iPhone `CameraEffectPowerBar`)**:
  - Reuses `EffectPaletteControls` and both power bars (iPad embedded `VerticalOpacityBar` and iPhone bottom `CameraEffectPowerBar` in `SceneEditorScreen.swift:262-280`), reading `selectedPoint.effect`.
  - **Label clarity**: when `!unit.effect.isZero`, label `.none` as **`Inherit`** (not `"None"`) so users understand clearing a bone effect falls back to the unit's effect rather than un-tinting over a tinted unit.
  - *(Open decision to settle before coding: if users want "keep eyes un-tinted on a dark-tinted character", `.none` vs an explicit neutral-override sentinel must be decided in §2.1 & §5.1.)*
- **Reset escape hatch (`AdvancedUnitSheet.swift`)**:
  - Add a `"Reset bone overrides"` button inside `AdvancedUnitSheet` when `unit.hasBoneVisualOverrides` or any bone `FBFAnimation` exists for `unit.name`.

---

## 9. Implementation Traps & Suggested Phasing

### Traps to guard against
1. **Double-filtering in `SkeletonCanvas`**: never leave `.colorMatrix` on the outer unit `drawLayer` while applying per-bone `.colorMatrix` inside `drawBitmaps`.
2. **Double-alpha in `SkeletonCanvas` / `FrameRasterizer`**: never multiply `unit.alpha` inside per-bone draws when an outer opacity `drawLayer` or `beginTransparencyLayer` already applies `unit.alpha`.
3. **Effective-fx tween pop**: interpolate and validate `canTween` against `effectiveEffect(for:)`, not raw `point.effect`.
4. **All `unitAnimations` callers**: `SceneLoader`, `SceneSaver`, `CopyPasteBuffer`, `StickmanScene.pasteFrames`, `SceneEditorScreen.applyUnitNumber`, `MovieGenerator`, `JpegSequenceWriter`, and `OngoingAnimations` must all respect `FBFAnimation.storageKey`.
5. **iPhone bottom `CameraEffectPowerBar`**: easy to forget because it lives in `SceneEditorScreen`, not `UnitPropertiesPanel`.

### Suggested Phasing
0. **Slave exclusion first (quick win)**: add `includingSlaves` to `StickmanFrame.setUnitAlpha` / `setUnitEffect` + `+ Attached` toggle in `UnitPropertiesPanel` (§7). Zero file-format change, immediately unlocks pulsing visors / glowing accessories.
1. **Model + `.ats` persistence**: `StickmanPoint` fields, `StickmanUnit` resolvers, `SceneXML.serialize` + `FastSink.parsePointFast`.
2. **Per-bone opacity**: `SkeletonCanvas` outer layer + per-bone `ctx.opacity`, `FrameRasterizer` transparency layer verification, `applyUnitColorTween` + `applyPose(channel: .color)`.
3. **Per-bone state & FBF**: `effectiveState` in `SkeletonCanvas`, `FrameRasterizer`, `UnitAssets.assetCornerPoints`, `FBFAnimation.boneId` + `OngoingAnimations` + all `storageKey` callers.
4. **Per-bone color effects**: `SkeletonCanvas` fast-path vs per-bone `.colorMatrix`, `FrameRasterizer` per-edge `applyUnitColorMatrix`, `endpointEffectsCompatible` + effective-fx interpolation.
5. **UI (§8)** — shared bone-pick mode in `SkeletonCanvas` + `Bone` sub-inspector in `UnitPropertiesPanel` + `AdvancedUnitSheet` reset (coordinated with `bone_scoped_transform.md`).
