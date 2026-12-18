# Bone-Scoped Picture Transforms (iOS)

Companion to `docs/bonescoped/bone_scoped.md`. Explores attaching a **per-frame, per-bone picture transform** (translation, rotation, non-uniform scale) to the bitmap drawn on a bone, without moving the skeleton itself and without introducing bone-scoped tween spans.

**Scope**: iOS only (`at_elements`). Incompatible with bone stretch (`point.stretchable`). Includes engine architecture/math/interpolation/persistence plus shared UI pattern analysis with `bone_scoped.md`.

---

## 1. Scope, Motivation & Non-Goals

### What exists today

A bone picture's placement is static and baked into the item's `.ati` archive (`UnitAssets.EdgeAsset`):
- `xOffset`, `yOffset` (translation in item pixels along/perpendicular to the bone, editable only in the item editor via `BoneShiftPreview` — permanently mutates the `.ati` asset for all frames).
- `BoneStretch.ratio(unit:edge:assets:)` (`Shared/Model/BoneStretch.swift`): automatically scales the bitmap along the bone's X axis when a `stretchable` point's length differs from its rest length.

Neither lets an animator in the **scene editor** squash-and-stretch a single limb, puff up a head, slide a prop slightly along a bone, or tilt a hat/blade off its bone axis on a specific keyframe — **without** altering the skeleton topology, child joints, or attached slaves.

### What this feature adds

A per-keyframe, per-bone picture transform stored on non-base, **non-stretchable** `StickmanPoint` values in `model.xml`:

1. **Offset** (`dx`, `dy` in item-local bone-space pixels, additive to `EdgeAsset.xOffset`/`yOffset`).
2. **Scale** (`sx`, `sy` — independent along-bone and across-bone multipliers; default `1, 1`, strictly `> 0`). Enables squash & stretch (`sx = 1.3, sy = 0.75`), breathing/bulging limbs, and scaling props.
3. **Rotation** (`rotate` in degrees around the proximal joint pivot; default `0`). Tilts the picture relative to the bone without rotating child bones or slave attachments.
4. **Interpolation** between keyframes during playback/export (`NlerpInterpolator`) and inside existing **unit-level** AUTO motion spans (`UnitStateInterpolator` / `UnitInbetweener`).

### Non-Goals & Hard Constraints

- **Incompatible with bone stretch (`point.stretchable == true`).** A bone can use *either* skeleton-driven `BoneStretch` *or* `BonePictureTransform`, never both (see §2.3 & §3.5). This eliminates stretch-vs-rotation shear ambiguity and leaves all existing stretched rigs untouched.
- **No bone-scoped tween spans.** No per-bone easing curves, ranges, or locks. Between plain keyframes, bone transforms interpolate linearly via `NlerpInterpolator`. Inside a unit-level AUTO motion span, they ride that span's eased `t` automatically.
- **No skeleton mutation.** Moving/rotating/scaling a bone's picture never changes `point.x`/`point.y`, never affects child bones, and never moves attached slaves.
- **No `.ati` format change.** `EdgeAsset` keeps its authored `xOffset`/`yOffset` per state. Scene bone transforms are purely per-frame deltas layered on top, never duplicating `xOffset`/`yOffset` inside a raw matrix.

---

## 2. Bone Identity, Data Model & Stretch Incompatibility

Same anchor rule as `bone_scoped.md`: `StickmanEdge` is derived and rebuilt by `StickmanUnit.link()`. Store the picture transform on the **non-base `StickmanPoint`** (`Shared/Model/StickmanScene.swift`). Base points, `.bubble` units, and stretchable points reject it.

### 2.1 Transform value type (`BonePictureTransform`)

Do **not** reuse `PictureMove` (`Shared/Model/PictureMove.swift`), which only supports uniform `scale`, and do **not** store a raw 2×3 affine matrix (element-wise matrix lerp collapses at `180°` and shrinks ~30% at `90°`, while seeding a matrix with `EdgeAsset.xOffset`/`yOffset` breaks multi-state items and item edits).

Introduce a decomposed TRS value type in `Shared/Model/BonePictureTransform.swift`:

```swift
struct BonePictureTransform: Equatable, Hashable {
    static let identity = BonePictureTransform()

    /// Additive offset in item-local bone space (same units as EdgeAsset.xOffset / yOffset).
    /// +dx = along the bone (from -> to), +dy = perpendicular to the bone (unflipped item Y).
    var dx: CGFloat = 0
    var dy: CGFloat = 0
    /// Extra rotation around the proximal joint pivot (0, 0), in degrees (clockwise in Y-down unflipped space).
    var rotate: CGFloat = 0
    /// Non-uniform scale along bone X and perpendicular Y. Strictly > 0; default 1, 1.
    var sx: CGFloat = 1
    var sy: CGFloat = 1
}
```

Add on `StickmanPoint`:

```swift
/// Per-bone picture transform layered on top of EdgeAsset xOffset/yOffset.
/// Always .identity on base points, stretchable points, and .bubble units.
var pictureTransform: BonePictureTransform = .identity
```

Because `StickmanPoint` is a Swift value type (`struct`), `SceneUndo`, `CopyPasteBuffer`, frame cloning, and `NlerpInterpolator` (`var endPoint = end1`) carry it automatically.

### 2.2 `isIdentity` check & scale guard

```swift
var isIdentity: Bool {
    let eps: CGFloat = 1e-4
    return abs(dx) < eps
        && abs(dy) < eps
        && abs(rotate) < eps
        && abs(sx - 1) < eps
        && abs(sy - 1) < eps
}
```

Require `sx > 0` and `sy > 0` loudly on parse and mutation (matching `PictureMove`, `PictureMove.swift:41`):
- Prevents singular matrices and collapsed bounding boxes.
- Avoids accidental 0-width paper-turn inversion when interpolating between opposite signs.

### 2.3 Incompatibility with Bone Stretch (`point.stretchable`)

Enforce mutual exclusion cleanly at every boundary — no silent override, no mixed-mode math:

1. **Eligibility helper** on `StickmanPoint` / `StickmanUnit`:
   ```swift
   var canTransformPicture: Bool {
       !isBase && !stretchable
   }
   ```
   *(Note: even if a stretchable point happens to sit on a kinematic chain where `BoneStretch` is currently inactive, keep `!stretchable` as the simple, unambiguous rule so enabling/disabling kinematics never silently turns a transform on or off.)*
2. **Scene mutation (`StickmanFrame.setBonePictureTransform`)**:
   - Throw `SceneLoadError` loudly if the unit is `.bubble`, the point is `isBase`, or `point.stretchable == true`.
3. **XML Parse (`SceneXML.FastSink.parsePointFast`)**:
   - If a `<point>` tag carries both `stretchable="true"` and a non-identity `ptx="..."`, fail loudly with `SceneLoadError` ("point N cannot combine stretchable and picture transform").
4. **Item-editor attribute mutation (`StickmanUnit.applyPointProps`, `StickmanScene.swift:166-184`)**:
   - Setting `stretchable = true` resets `points[index].pictureTransform = .identity` (parallel to `clearStretchableOnKinematicChain()` at line 290).
5. **Draw-time invariant (`BoneDrawTransform.bitmapToScene`)**:
   - Assert `stretchRatio == nil || pictureTransform.isIdentity` so the two paths can never silently compose.

---

## 3. Coordinate Space, Pivot & Transform Order

### 3.1 Existing bone draw pipeline (`SkeletonCanvas.swift:1013-1050` & `FrameRasterizer.swift:328-349`)

Today, for an edge `(from → to)` with `angle = atan2(to.y - from.y, to.x - from.x)`, `scale = unit.scale`, `ratio = BoneStretch.ratio(...) ?? 1`, `mirror = unit.flipped && !asset.nativeFlipped`:

1. `T(from.x, from.y)`
2. `R(angle)`
3. `S(ratio, 1)` (only when `point.stretchable`)
4. `T(asset.xOffset * scale, (mirror ? -asset.yOffset : asset.yOffset) * scale)`
5. `S(scale / divisor, (mirror ? -scale : scale) / divisor)`
6. Draw bitmap at `(0, 0)` with `.topLeading`.

*(In `FrameRasterizer.swift:336-345`, `T(-start) * T(start + offset)` simplifies to `T(offset)`, identical to `SkeletonCanvas`.)*

### 3.2 Pivot choice — Proximal joint `(0, 0)`

Anchor `rotate` and `(sx, sy)` at the **proximal joint `(0, 0)` in bone-local item space**:

- **State-independent**: Switching `assetsState` / `stateOverride` or running FBF animation changes bitmap `W/H` and `xOffset`/`yOffset` per state, yet `(0, 0)` never moves — the transform never jumps when states change.
- **Joint-pinned**: Scaling along X (`sx`) keeps the shoulder/wrist joint pinned at `from`; scaling along Y (`sy`) keeps the bone centerline `(y = 0)` centered so squash-and-stretch (`sx = 1.25, sy = 0.8`) produces zero drift; rotating around `(0, 0)` hinges the sprite at its joint.
- **UI flexibility**: If a future direct-manipulation gizmo lets the user pinch/rotate around the visual sprite center, the gesture handler can convert that delta into `(dx, dy, rotate, sx, sy)` around `(0, 0)` at edit time without polluting the data model.

### 3.3 `unit.scale` Independence & `unit.flipped` Mirroring

Store `dx, dy` in **item-local pixels** (same units as `EdgeAsset.xOffset`/`yOffset`, matching `BoneShiftPreview.swift:36-37`). Scaling the whole unit from `1.0` to `2.0` scales `dx, dy` proportionally so the picture stays locked to the character.

For **unit flipping (`unit.flipped`)**:
- `flipBones(around: axisX)` reflects bone vectors across the vertical axis, inverting the bone's local `+Y` handedness relative to the world.
- Wrap `BonePictureTransform` inside `S(1, -1)` whenever `unit.flipped == true`, and then undo `S(1, -1)` before the bitmap only if `asset.nativeFlipped == true`:
  - `unit.flipped && !asset.nativeFlipped`: `S(1, -1)` applies once, mirroring both `BonePictureTransform` (`dy`, `rotate`) and the unflipped PNG identically to today's `mirror` path.
  - `unit.flipped && asset.nativeFlipped`: `S(1, -1)` before `t` mirrors `dy` and `rotate` consistently, and `S(1, -1)` after `t` leaves the pre-flipped PNG upright.
- Result: `unit.flip()` mirrors bone picture transforms consistently across **all** items (whether they ship native flipped PNGs or not) with zero special-casing inside `flipBitmaps()`.

### 3.4 Simplified Draw Matrix (Zero Stretch/Transform Interaction)

Because `stretchable` and `pictureTransform` are mutually exclusive (§2.3), the draw matrix has two clean, non-overlapping branches after `T(from) * R(angle)`:

```swift
var m = CGAffineTransform.identity
    .translatedBy(x: start.x, y: start.y)
    .rotated(by: angle)

if let stretchRatio {
    // Stretchable bone — pictureTransform is guaranteed .identity.
    assert(pictureTransform.isIdentity)
    m = m.scaledBy(x: stretchRatio, y: 1)
    if unitFlipped && !asset.nativeFlipped {
        m = m.scaledBy(x: 1, y: -1)
    }
} else {
    // Non-stretchable bone — optional BonePictureTransform.
    if unitFlipped {
        m = m.scaledBy(x: 1, y: -1)
    }
    if !pictureTransform.isIdentity {
        m = m.translatedBy(x: pictureTransform.dx * unitScale, y: pictureTransform.dy * unitScale)
        if pictureTransform.rotate != 0 {
            m = m.rotated(by: pictureTransform.rotate * .pi / 180)
        }
        if pictureTransform.sx != 1 || pictureTransform.sy != 1 {
            m = m.scaledBy(x: pictureTransform.sx, y: pictureTransform.sy)
        }
    }
    if unitFlipped && asset.nativeFlipped {
        m = m.scaledBy(x: 1, y: -1)
    }
}

let bitmapScale = unitScale / pictureDivisor
m = m.translatedBy(
    x: (asset.xOffset + liveShift.dx) * unitScale,
    y: (asset.yOffset + liveShift.dy) * unitScale
).scaledBy(x: bitmapScale, y: bitmapScale)
```

Verify both guarantees:
1. **Stretchable bones** execute the exact legacy math with zero behavior change and zero shear risk.
2. **Non-stretchable bones with `.identity`** collapse to the exact legacy math for both `nativeFlipped == false` (`S(1, -1)` once) and `nativeFlipped == true` (`S(1, -1) * S(1, -1) = I`).

### 3.5 Single Shared Transform Builder

Consolidate the currently 4× duplicated bone matrix math into one `BoneDrawTransform.bitmapToScene(...)` helper:

| Call site | How it uses `BoneDrawTransform.bitmapToScene` |
|---|---|
| `SkeletonCanvas.drawBitmaps` (`Shared/UI/SkeletonCanvas.swift:1013-1050`) | Concatenates layout transform + `bitmapToScene(..., liveShift: live, pictureDivisor: picture.divisor)` |
| `FrameRasterizer.drawBitmaps` (`Shared/Loaders/FrameRasterizer.swift:328-349`) | Concatenates `bitmapToScene(..., pictureDivisor: picture.divisor)` |
| `UnitAssets.assetCornerPoints` (`Shared/Model/UnitAssets.swift:393-427`) | Transforms `(0,0), (W,0), (W,H), (0,H)` via `bitmapToScene(..., pictureDivisor: 1)` — automatically fixes export camera culling (`FrameRasterizer.isOutOfSight`), `SceneThumbRenderer.posterLayout`, and `combinedBounds` |
| `SkeletonOnion.worldOverlay` (`Shared/Model/SkeletonOnion.swift:95-112`) | Item-editor onion (`pictureTransform == .identity`) can share the same helper or stay on unitScale = 1 |

Also pass `effectiveScale = drawn.scale * max(pt.sx, pt.sy)` to `asset.drawnPicture(ignoreSample:unitScale:)` in both `SkeletonCanvas` and `FrameRasterizer` so scaling a bone picture up (`sx = 3`) selects the high-res sidecar instead of a downsampled bitmap.

---

## 4. Interpolation (No Bone-Scoped Tweening, Full Keyframe & Unit-Span Interpolation)

### 4.1 Automatic coverage through `NlerpInterpolator.inbetween`

Both interpolation paths in `at_elements` funnel through `NlerpInterpolator.inbetween(unit1:unit2:t:)` (`Shared/Loaders/NlerpInterpolator.swift:124-238`):
- **Plain keyframes** (playback/export via `MovieGenerator.streamFrames`): `UnitStateInterpolator.inbetween` calls `NlerpInterpolator.inbetween` with linear `localProgress`.
- **Unit-level AUTO motion spans** (`UnitInbetweener.propagate` and playback): `UnitStateInterpolator.inbetweenStatesAt` calls `NlerpInterpolator.inbetween` with the span's eased `t`.
- **`noInterpolation == true`**: `NullInterpolator` repeats `frame1` unchanged (bone transforms hold until `frame2`).

Interpolating `endPoint.pictureTransform` inside `NlerpInterpolator.inbetween`'s edge loop therefore handles both plain keyframe interpolation and unit-level AUTO motion spans with zero bone-level tween spans, storage, or locks.

### 4.2 Interpolation Math (`BonePictureTransform.lerp`)

```swift
extension BonePictureTransform {
    func lerp(_ other: BonePictureTransform, t: CGFloat) -> BonePictureTransform {
        if self == other { return self }
        return BonePictureTransform(
            dx: dx + (other.dx - dx) * t,
            dy: dy + (other.dy - dy) * t,
            rotate: rotate + (other.rotate - rotate) * t,
            sx: max(sx + (other.sx - sx) * t, 0.01),
            sy: max(sy + (other.sy - sy) * t, 0.01)
        )
    }
}
```

- **Raw linear `rotate`**: Matches `PictureMove.lerp` (`PictureMove.swift:62`) so intentional multi-turn spins (`0° → 360°`, `0° → 720°`) work instead of collapsing to `0°` under shortest-arc normalization.
- **Overshoot scale guard (`max(..., 0.01)`)**: Spring/back easings (`Easing.sample`) on a unit-level motion span can produce `t < 0` or `t > 1`. Clamping prevents `sx`/`sy` from crossing `0` and inverting the sprite mid-span.
- **Flipped mismatch (`unit1.flipped != unit2.flipped`, `NlerpInterpolator.swift:136-143`)**: Hold `unit1`'s `pictureTransform` along with `unit1`'s held bone pose until `frame2`.
- **Channel isolation (`StickmanUnit.applyPose(from:channel:)`, `StickmanScene.swift:525-544`)**: Copy `points[i].pictureTransform = src.pictureTransform` inside `if channel.includesMotion` only. Never touch it inside `if channel.includesColor`, so baking a unit-level color tween never clobbers keyed bone picture transforms.
- **Unit tween effects (`UnitTweenEffects`)**: Shake and cartwheel move the skeleton points; because `BonePictureTransform` is bone-local, transformed pictures ride along automatically.

---

## 5. XML Persistence (`Shared/Loaders/SceneLoader.swift`)

- **Wire format**: Single compact `<point>` attribute `ptx="dx dy rotate sx sy"` (5 floats via `XMLWrite.float`), omitted completely when `pictureTransform.isIdentity`.
  - Identity bone: `<point id="4" x="120.5" y="88" par="2" />`
  - Transformed bone: `<point id="4" x="120.5" y="88" par="2" ptx="12 -4 -15 1.25 0.8" />`
- **Serialize** (`SceneXML.serialize(_ point:unitName:)`, lines 447-487): emit `ptx` only when `!point.isBase && !point.stretchable && !point.pictureTransform.isIdentity`.
- **Parse** (`SceneXML.FastSink.parsePointFast`, lines 879-975): add `ptx` (`112, 116, 120`) under `case 3:`; validate 5 finite numbers with `sx > 0 && sy > 0`; throw `SceneLoadError` if malformed or combined with `stretchable="true"`; reject/ignore on `isBase == true`.
- **`.ati` item templates (`ItemLoader.swift`)**: Do **not** emit `ptx`. Authored offsets remain on `<edgeAsset x_offset y_offset>`.

---

## 6. Common UI Patterns vs Differences with `bone_scoped.md`

Now that **four** bone-scoped scene tools exist in the design space — **State**, **Opacity**, **Color Effects** (`bone_scoped.md`), and **Picture Transform** (this doc) — look at what they truly share vs where forcing identical UI would break UX.

### 6.1 What genuinely shares one UI pattern

1. **Persistent bone selection & canvas bone-pick state (`selectedBonePointId: Int?`)**:
   - Today `SkeletonCanvas` clears `dragRef.nodeId` on every `endTouch()` (`SkeletonCanvas.swift:1635`), so `.editor` mode has no selected bone after finger lift.
   - All four bone tools need the exact same `selectedBonePointId: Int?` lifecycle in `SceneEditorScreen` (reset when `selectedUnitName` changes or becomes `nil`; preserved across frames if the point id exists) and the exact same **bone-segment hit-testing** (distance to `from → to`, falling back to nearest non-base joint).
2. **Canvas bone highlight & ineligible-bone feedback**:
   - One highlight style in `SkeletonCanvas`: active bone drawn at `2.5×` width in accent color with a ring around `to`; other edges of the selected unit dimmed.
   - Same ineligible-bone rule with clear feedback toast instead of silent no-op:
     - Transform: dims `point.stretchable` bones → toast `"Not available on stretchable bones"`.
     - State: dims 1-state bones → compact `"1 state only"` note in the panel.
3. **Bone identity header inside the `86pt` inspector**:
   - Most bones have `semanticName == nil`. Every bone tool needs the same compact header: a **40×40pt thumbnail of that edge's real bitmap** (from `UnitAssets`) + optional `semanticName` caption, or `"Tap bone"` when `selectedBonePointId == nil`.
4. **Multi-frame range (`rearrangeFrames`), Undo, and Channel Lock**:
   - All four write across `rearrangeFrames`, push one `prepareSelectionUndo()`, and call `retweenSelectedAfterPoseEdit(frames: rearrangeFrames)`.
   - Same disabled-state + lock-toast UX, gated by the matching channel:
     - Opacity & Color Effects → `scene.isColorLocked(...)`.
     - State & Picture Transform → `scene.isPoseLocked(...)`.
5. **Single-bone Reset & Whole-Unit Escape Hatch**:
   - Every bone tool needs a 1-tap `Reset` for the selected bone (across `rearrangeFrames`).
   - `AdvancedUnitSheet` (`More` sheet) gets one unified `"Reset bone overrides"` section that clears bone state/opacity/color/transform overrides (and bone FBF animations) when any exist on the unit.

### 6.2 Where Color Effects and Picture Transforms MUST differ

Do **not** force these two into the same interaction model:

1. **No `ALL | BONE` symmetry for Transform**:
   - `States`, `Opacity`, and `Effects` already exist as unit-level overlays inside `UnitPropertiesPanel`.
   - Whole-unit Move/Rotate/Scale does **not** live in `UnitPropertiesPanel` — it happens via canvas handlers. Adding an `ALL | BONE` toggle to Transform would be fake symmetry.
2. **Canvas touch while the tool is open**:
   - **Color Effects / Opacity / State**: All controls live in the side panel (`EffectPaletteControls`, `VerticalOpacityBar`, state rows) and bottom `CameraEffectPowerBar`. The canvas is **pure tap-to-pick** (zero dragging), which protects the pose from accidental nudges.
   - **Picture Transform**: The canvas is the **primary direct-manipulation surface** (drag to shift `dx/dy`, handles/pinch for `sx/sy` and `rotate`). Tap-without-drag on *another* bone switches `selectedBonePointId`, while dragging the active bone's gizmo mutates `pictureTransform`.

### 6.3 Architectural Impact on `UnitPropertiesPanel` (Important Layout Verdict)

In `bone_scoped.md` (with only 3 features), putting an `ALL | BONE` toggle inside `statesOverlay`, `opacityOverlay`, and `effectsOverlay` looked attractive because it added zero top-level buttons.

**Adding Picture Transform + the `+ Attached` slave toggle exposes a concrete layout problem in `UnitPropertiesPanel` (`86pt` wide on iPhone landscape, ~375pt tall):**
- In `opacityOverlay` / `effectsOverlay`, stacking `Apply` + `ALL | BONE` + `+ Attached | Only this` + bone thumbnail eats ~140–170pt before the slider or palette even starts.
- Switching between tinting a bone and scaling that *same* bone would require exiting `Effects` and entering a separate `Transform` button, fragmenting bone editing across 4 places.

**Recommended unified pattern once both docs are considered together — a single `Bone` (or `Part`) sub-inspector in `UnitPropertiesPanel`:**
- **Main `UnitPropertiesPanel` (Unit scope)**:
  - `States`, `Opacity`, `Effects` stay cleanly **unit-scoped**; `Opacity` and `Effects` only ever show the optional `+ Attached` / `Only this` slave toggle when the unit has slaves. Zero vertical crowding.
  - Add **one** `Bone` button (hidden for `.bubble` units).
- **Inside the `Bone` sub-inspector (`86pt` / `112pt` wide)**:
  - Top: `Apply` (exit bone mode) + **shared 40×40pt selected-edge thumbnail** (tap any bone on canvas to switch).
  - Compact tool list for the selected bone:
    1. `Transform` (disabled on `stretchable` bones) → enables canvas picture-transform gizmo + numeric/reset controls.
    2. `States` (shown when selected edge has `> 1` state, or all bones with `"1 state only"` fallback) → `Auto` + edge states + bone `Animate` (`FBFAnimationSheet`).
    3. `Opacity` → `VerticalOpacityBar` for `point.alpha`.
    4. `Effects` → `EffectPaletteControls` (with `"Inherit"` when `!unit.effect.isZero`) + power bar.
    5. `Reset` (shown when selected bone has any override) → resets selected bone's overrides on `rearrangeFrames`.

This gives **one** bone selection lifecycle, **one** canvas highlight mode, **one** edge-thumbnail header, zero `ALL | BONE` + `+ Attached` vertical collision, and effortless jumping between Transform, State, Opacity, and Effects on the same bone.

---

## 7. Implementation Checklist (Engine Only)

1. **Create `Shared/Model/BonePictureTransform.swift`**:
   - `BonePictureTransform` (`dx`, `dy`, `rotate`, `sx`, `sy`), `identity`, `isIdentity`, `parse(_:)`, `serialize()`, `lerp(_:t:)` with `max(..., 0.01)` scale guard.
   - `BoneDrawTransform.bitmapToScene(...)` with mutually exclusive `stretchRatio` vs `pictureTransform` branches and `assert(stretchRatio == nil || pictureTransform.isIdentity)`.
2. **Update `Shared/Model/StickmanScene.swift`**:
   - Add `var pictureTransform: BonePictureTransform = .identity` and `var canTransformPicture: Bool` to `StickmanPoint`.
   - Clear `pictureTransform = .identity` when `applyPointProps` sets `stretchable = true`.
   - Copy `points[i].pictureTransform` inside `StickmanUnit.applyPose(from:channel:)` when `channel.includesMotion`.
   - Add `StickmanFrame.setBonePictureTransform(_:unitNamed:pointId:)` rejecting `.bubble`, `isBase`, and `stretchable` loudly.
3. **Update `Shared/Loaders/SceneLoader.swift`**:
   - Serialize `ptx` on non-base, non-stretchable `<point>` when `!pictureTransform.isIdentity`.
   - Parse `ptx` in `FastSink.parsePointFast` (`case 3:`), throwing `SceneLoadError` on malformed input, `sx <= 0 || sy <= 0`, or `stretchable == true`.
4. **Update Renderers & Bounds to use `BoneDrawTransform.bitmapToScene`**:
   - `Shared/UI/SkeletonCanvas.swift` (`drawBitmaps` + `effectiveScale` for `drawnPicture`).
   - `Shared/Loaders/FrameRasterizer.swift` (`drawBitmaps` + `effectiveScale` for `drawnPicture`).
   - `Shared/Model/UnitAssets.swift` (`assetCornerPoints` via `bitmapToScene(..., pictureDivisor: 1)`).
5. **Update `Shared/Loaders/NlerpInterpolator.swift`**:
   - Interpolate `endPoint.pictureTransform = end1.pictureTransform.lerp(end2.pictureTransform, t: t)` in `NlerpInterpolator.inbetween`.
6. **Verification**:
   - Confirm `BoneDrawTransform.bitmapToScene` with `.identity` matches existing corners within `1e-4` across unflipped, flipped (`nativeFlipped: false` and `true`), stretched, and sampled cases.
   - Confirm stretchable points reject `setBonePictureTransform` and `ptx` XML parse loudly.
   - Confirm `SkeletonCanvas` and `FrameRasterizer` produce matching geometry for shifted/rotated/non-uniformly-scaled bones (flipped and unflipped).
   - Confirm `.ats` round-trip preserves `ptx` and omits it on identity points.
   - Confirm `MovieGenerator.streamFrames` interpolates `pictureTransform` across plain keyframes and unit-level AUTO `MOTION` spans without clobbering it during `COLOR`-only spans.
