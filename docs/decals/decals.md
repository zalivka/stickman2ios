# Decals — On-Scene Painting for Existing Items (iOS)

**Status:** Design draft (Phase 1 — existing items only)  
**Target repo:** `at_elements` (iOS), designed to stay compatible with Android `.ats` / `.ati` formats and `docs/bonescoped/bone_scoped.md`.

---

## 1. Fixed Vocabulary

Use these terms consistently across code, specs, and UI copy so "canvas", "decal", "effect", and "state" never get conflated:

| Term | Meaning | UI label (suggested) |
| :--- | :--- | :--- |
| **Base Artwork** | The original bone picture coming from a pack or custom `.ati` (`UnitAssets.EdgeAsset`). Never modified by decal painting. | *(implicit — the item itself)* |
| **Canvas** | A logical, transparent 2D drawing plane anchored to a **host bone's local coordinate system** (same origin, angle, scale, mirror, and stretch as the bone). Not a pre-allocated full-screen bitmap — only a coordinate frame during editing, cropped to painted pixels on save. | *(internal concept; user just taps **Paint**)* |
| **Decal** | One saved transparent bitmap painted on a Canvas, stored scene-locally inside the `.ats` archive as a cropped PNG plus bone-local `(xOffset, yOffset)` and optional `clipToBase` flag. Referenced by an immutable `decalId` on a non-base `StickmanPoint`. | **Paint / Drawing** |
| **Host Bone** | The `(unitName, pointId)` pair that owns a Canvas (`point.parentId -> point.id`). Because `StickmanEdge` is rebuilt by `StickmanUnit.link()`, per-bone decal references live on the non-base `StickmanPoint` — matching `docs/bonescoped/bone_scoped.md` §2. | Selected item (single-bone) or selected bone (multi-bone) |
| **Stay Inside** | Non-destructive alpha mask clipping a Decal against the Host Bone's **Base Artwork** silhouette (never against the composited scene). | **Stay inside** |
| **Clean** | Clearing the Decal reference (`decalId = nil`) on a single frame, a selected frame range, or from the current frame onward — restoring the clean Base Artwork without touching motion or earlier frames. | **Clean drawing** |
| **Bake to Item States** | Promoting one or more scene-local Decals on a Host Bone into ordinary numbered `EdgeAsset` states (`state = 1, 2, ...`) inside a custom `.ati` item so they become reusable across scenes and playable via `FBFAnimation`. | **Save as item states** |
| **Dummy Canvas** *(Phase 2 — deferred)* | A future independent, pictureless single-bone unit created on the spot when painting on empty stage (speed lines, sparks, improvised props). Uses the exact same Canvas & Decal pipeline with `Base Artwork = nil`. | **Draw on scene** *(Phase 2)* |

---

## 2. What "Canvas" Means

A **Canvas** is **not** a separate attached child item and **not** a full-stage transparent layer.

It is a transparent overlay plane bound directly to a Host Bone's local transform:

- **Origin:** `bone.start` (`parentId` point).
- **Orientation:** `atan2(end.y - start.y, end.x - start.x)`.
- **Scale, mirror, stretch:** Identical to the bone's `EdgeAsset` draw pass in `SkeletonCanvas.swift` (`drawBitmaps`, lines 1011–1034) and `FrameRasterizer.swift` (`drawBitmaps`, lines 328–349).
- **Z-order:** Drawn immediately after the Host Bone's Base Artwork, inside the same bone pass, before the renderer moves to the next bone by `asset.weight`. Foreground limbs therefore occlude a torso Decal automatically.
- **Instance isolation:** Keyed by the numbered scene instance (`sword#1`), not the shared item key (`weapons:sword`). Painting blood on `sword#1` never touches `sword#2` or the pack `.ati`.

![What a Canvas Is: Bone-Local Layer Stack](01_canvas_anatomy.png)

### Why not use `SlavesRegistry` attachment?

`StickmanFrame.moveUnitToMaster(named:)` (`StickmanScene.swift:742-753`) only translates a slave's base point to the master point (`translateAll(dx:dy:)`); it does not inherit bone rotation, scale, stretch, or mirroring, and it would introduce extra units, selection clutter, and wrong inter-bone occlusion. Hosting the Canvas directly on the bone eliminates all four issues.

---

## 3. Editing Experience & "Stay Inside" Masking

### Phase 1 Entry & Painting Flow

1. User selects an existing item on stage (single-bone items like a sword enter directly; multi-bone items target the selected bone, reusing the bone selection UX from `docs/bonescoped/bone_scoped.md`).
2. User taps **Paint** in `UnitPropertiesPanel` (or bone context menu).
3. The stage stays completely stationary (same camera, zoom, pan, pose). Skeleton handles hide; surrounding items dim slightly; a compact `BonePaper` toolbar appears.
4. Painting happens directly over the posed bone using `BonePaperPlacement` (`jointScreen`, `angle`, `mirror`, `pointsPerPixel` — already implemented in `SkeletonScreen.swift:557-572`).
5. When the user taps **Done**:
   - The painted buffer is cropped tightly around non-transparent pixels (plus small padding).
   - Bone-local `(xOffset, yOffset)` are computed so the Decal drops in with **zero perceptible pixel shift** regardless of camera zoom, rotation, flip, or stretch.
   - A single undo step is pushed to `SceneUndo`.

![Painting in Scene Context and Stay Inside Masking](02_clipping_and_space.png)

### Stay Inside (Silhouette Clipping)

- **Default ON** for Phase 1 existing items: sloppy finger strokes across a thin sword blade clip cleanly to the blade's alpha silhouette.
- **Toggleable OFF** inside the toolbar: lets strokes extend outside the Base Artwork (blood drips, flames, glow, sweat drops) while still riding with the bone transform.
- **Non-destructive:** Store the unclipped painted pixels plus `clipToBase: Bool` (or apply the base alpha mask at render time and on reopen) so toggling Stay Inside on/off later does not permanently destroy strokes.
- **Base alpha only:** Mask against the Host Bone's own Base Artwork PNG, never against the composited stage. A foreground character hand overlapping the sword during painting must not punch a hole in the blood stain.

---

## 4. Timeline Rules: Persistence, Cumulative Edits, Clean & Tweens

### 4.1 Default Scope: Persist Onward

Blood stains, dirt, bruises, and damage are world-state changes — they stay on the object until cleaned or modified again.

- **Painting on frame `K`** creates a new immutable `Decal` snapshot (`decalId`) and assigns it to `(unitName, pointId)` on frame `K` and **every subsequent frame `K+1, K+2, ...` that still carried frame `K`'s previous `decalId`**.
- **Propagation stops automatically** at the first subsequent frame that already holds a different explicitly authored `decalId` (including an explicit clean), or at the end of the scene.
- **Appending a new frame (`StickmanScene.addFrame()`)** clones the current frame, so the Decal naturally carries forward onto newly animated frames.
- **Earlier frames (`< K`)** are never modified.

### 4.2 Cumulative Painting

When the user taps **Paint** on a frame that already has `Stain A`:

- BonePaper opens preloaded with `Stain A`'s pixels on the transparent overlay (above the clean Base Artwork).
- Adding a scratch or erasing part of the stain produces a new immutable snapshot `Stain A+B` (`d02`), leaving `d01` untouched on earlier frames.
- The user never names states or manages layers.

### 4.3 Clean Button (Frame / Range / Onward)

Provide a direct **Clean drawing** action whenever the selected item/bone has a Decal on the current frame or within the selected frame range:

| Context | Action behavior |
| :--- | :--- |
| **Single frame selected** | Offers **Clean this frame** (clears `K` only; useful for a 1-frame flash/blink) and **Clean from here onward** (clears `K` and subsequent frames holding `K`'s `decalId`, e.g., wiping the sword clean at Frame 7). |
| **Frame range selected** (`SeekFramesBar` / `FrameOpsPanel` range) | **Clean in range** clears `decalId = nil` on every frame in `[from...to]` for the selected item/bone in one undoable operation. |

If the user is on a frame with no Decal, disable or hide the Clean button rather than silently doing nothing.

### 4.4 Interpolation, Playback & Motion Tweens

- **Motion tweens stay unbroken:** `UnitTweenStorage` spans (`F1 -> F8`) interpolate bone coordinates continuously. Painting or cleaning a Decal at `F3` or `F7` **never** splits, cancels, or locks a motion tween.
- **Discrete appearance across interframes:** During playback and export (`NlerpInterpolator`), every generated in-between frame between `frame1` and `frame2` inherits `frame1`'s `decalId` on each bone (`var endPoint = end1` at `NlerpInterpolator.swift:194` already copies point metadata from `frame1`). The destination keyframe `frame2` introduces any new Decal cleanly on arrival.
- **Single-frame temporary effect on an existing bone:** Paint on frame `K` with scope **This frame only** (or paint on `K` and hit **Clean from here onward** on `K+1`). Because the host sword exists on both `K` and `K+1`, the effect holds cleanly across the `K -> K+1` span and disappears at `K+1` — no `NlerpInterpolator.exclude` drop!

![Decal Timeline Semantics: Carry Forward, Cumulative Edits, Clean, and Tweens](03_timeline_propagation.png)

---

## 5. Converting Decals into Existing Item States ("Bake to Item")

A major upside of keeping Decals in bone-local coordinates is that temporary on-scene drawings can graduate into **first-class reusable item states** without redrawing them in the Constructor.

### 5.1 What Happens on Bake

Suppose the user painted two Decal snapshots on `sword#1`'s blade (`d01` on F3..F4, `d02` on F5..F6), or painted a 4-frame flickering flame sequence directly on the sword across F10..F13:

1. Collect the distinct Decal snapshots used on the Host Bone (in chronological or user-selected order; either **this frame's decal** or **all decals in selected range / scene**).
2. For each Decal, composite `Base Artwork` + `Decal` (respecting `clipToBase`) into a new bone PNG in the item's native pixel grid:
   - If `clipToBase == true`, output dimensions and `(xOffset, yOffset)` match the Base Artwork 1:1.
   - If `clipToBase == false` and strokes extend outside the Base Artwork bounds, expand the composited PNG bounds to the union rectangle and shift `(xOffset, yOffset)` by the top-left expansion delta so the baked state aligns pixel-for-pixel on stage.
   - Also preserve BonePaper sidecar (`sample = BonePaperDocument.sample`) if present, so reopening the new state in the Constructor remains crisp.
3. Assign sequential `EdgeAsset.state` indices (`maxExistingState + 1`, `+ 2`, ...).
4. **Target item policy:**
   - **Custom item (`@:*`):** Append the new states in place via `ItemSaver.saveInPlace` (with an option to **Save as copy** if the item is used elsewhere).
   - **Bundled / external pack item:** Never mutate the pack. Clone the item into `@` custom pack (`ItemSaver.save`) with the new states appended, and offer to **Replace in this scene** (swapping the unit's item reference to the new `@` item, setting `point.stateOverride` / `unit.assetsState` on the corresponding frames, and clearing the now-baked `decalId`s).

![Promoting Scene Decals into Reusable Item States](04_bake_to_states.png)

### 5.2 Turning a Temporary Multi-Frame Effect into an Item Loop (`FBFAnimation`)

Because baking produces ordinary numbered `EdgeAsset` states on that bone:

- Painting 4 frames of a flaming sword or glowing aura on stage → **Bake to Item States** → immediately usable with `FBFAnimation` (unit-level or bone-level per `docs/bonescoped/bone_scoped.md` §3.3).
- The resulting `.ati` works identically in the Constructor, in future scenes, and on Android with zero new `.ati` format changes.

### 5.3 Tradeoffs & Edge Cases to Flag Upfront

- **Flipped artwork (`nativeFlipped`):** If the base item has a separate flipped PNG (`foo_flip.png`), baking a Decal authored while unflipped either mirrors the Decal onto the flipped asset or bakes only the authored orientation and falls back to runtime mirroring. Decide explicitly before implementing (simplest honest rule: bake onto the active orientation; if a separate `nativeFlipped` PNG exists, composite the mirrored Decal onto it too so flipping stays consistent).
- **Base state dependency:** A Decal painted while the bone displayed `state = 0` assumes `state = 0`'s geometry. Record `baseState: Int` on the Decal metadata so:
  - Baking always composites against the exact base state it was painted on.
  - Switching a head from front-view (`state = 0`) to profile (`state = 1`) does not silently float a front-view bruise in midair (Phase 1 policy: hide or warn when `effectiveState != decal.baseState`, rather than guessing a warp).
- **Scale & BoneStretch:** Authoring and storing the Decal in unscaled, unstretched bone-local item pixels (same space as `EdgeAsset`) ensures stretched or scaled bones render identically before and after baking.

---

## 6. Storage & Data Model Sketch (Phase 1)

Designed to keep `.ats` self-contained and leave existing scenes untouched when no decals exist.

### 6.1 Per-Bone Reference (`StickmanPoint`)

```swift
struct StickmanPoint: Identifiable {
    // ... existing fields ...
    /// Scene-local decal asset ID rendered above this bone's base picture; nil = clean.
    var decalId: String? = nil
}
```

- Lives on the non-base `StickmanPoint` (`parentId -> id`), never on the base point or `.bubble` units.
- Value-type `struct` → automatically preserved by `SceneUndo`, frame cloning, copy/paste, and `NlerpInterpolator`.
- Serialized in `model.xml` only when non-nil (`decal="d01"`), so scenes without decals produce byte-identical XML.

### 6.2 Scene-Local Decal Store (`SceneDecals`)

Stored inside the `.ats` archive under `_decals/`:

```text
scene.ats
├── model.xml               # <point id="2" ... decal="d01" />
├── _decals/
│   ├── manifest.json       # [{ id, xOffset, yOffset, clipToBase, baseState, sample }]
│   ├── d01.png             # cropped 1x (or sample x) transparent RGBA PNG
│   └── d02.png
└── ... existing entries ...
```

- **Garbage collection on save (`SceneSaver`):** Collect the set of all `point.decalId` referenced across `scene.frames` (just like `seenItems` in `SceneSaver.swift:55-68`), and write only referenced entries into `_decals/`. Unreferenced decals from cleaned frames are pruned automatically on save while still staying available in `SceneUndo` during the active editing session.
- **Dirty check (`SceneSaver.documentBytes`):** Include decal manifest bytes (or decal IDs in `model.xml`, which are already serialized because every new edit mints a new immutable ID). Immutable IDs mean `model.xml` changes automatically whenever a decal is painted or cleaned — no hidden cache invalidation bugs.
- **Copy/paste across scenes:** If clipboard carries frames containing `decalId`, bundle the referenced `DecalAsset` payloads alongside the copied frames (same pattern as `CopyPasteBuffer` carrying unit/background assets).

---

## 7. Phased Roadmap & Open Decisions

### Phase 1 (This Spec — Existing Items Only)
1. Fixed vocabulary, `StickmanPoint.decalId`, `_decals/` archive persistence + GC.
2. Render pass in `SkeletonCanvas` and `FrameRasterizer` (base picture → optional clipped Decal, same bone transform, same weight sort).
3. On-scene **Paint** entry for existing items via `BonePaperPlacement`, **Stay inside** toggle (default ON), zero-shift crop/offset save.
4. Persist-onward propagation with stop-at-next-edit rule, cumulative re-editing, and **Clean drawing** (this frame / from here onward / selected range).
5. **Bake to Item States** action (custom item in-place or pack item cloned to `@`).

### Phase 2 (Deferred — Dummy Canvas for Ad-Hoc On-Scene Effects)
- Allow `Paint` with nothing selected to spawn a pictureless single-bone unit (**Dummy Canvas**), reusing the exact same Canvas, Decal, and Bake pipeline.
- Solve one-frame exposure on standalone units (where the unit itself is absent from `frame2`, which `NlerpInterpolator.exclude` currently drops on interframes).

### Open Questions to Lock Before Implementation
1. **Default scope when painting on an existing item:** Confirm **From here onward** is always the default, with **This frame only** as a quick toggle inside the Paint bar (useful for muzzle flashes / blinks without needing a second Clean step).
2. **Multi-bone items in Phase 1:** Should Phase 1 ship for **single-bone items first** or immediately allow **tap-a-bone-then-Paint** on multi-bone characters (sharing bone selection from `docs/bonescoped/bone_scoped.md`)?
3. **Pack item licensing / editability:** `SceneEditorScreen.swift:1096-1134` currently blocks editing non-editable pack items in the Constructor. Confirm whether non-destructive scene-local Decals are allowed on **all** pack items, and whether **Bake to Item States** should be restricted to custom (`@`) + `editable_items="true"` packs only (to avoid bypassing pack edit restrictions via clone-on-bake).
