# Stretchable Speech Bubbles on iOS & Cross-Platform Unification (Killing `.9.png`)

**Date:** 2026-12-17  
**Repositories:** `at_elements` (iOS) & `stickman2` (Android)  
**Key Files:**
- Android: `SpeechBubble.java`, `SpeechBubbleDrawer.java`, `BubbleMeta.java`, `AssetsOpsImpl.java`, `assets/scenes/common/bubble/`, `assets/scenes/common/sign/`
- iOS: `Shared/Model/BubbleMeta.swift`, `Shared/UI/SkeletonCanvas.swift`, `Shared/Loaders/FrameRasterizer.swift`, `Shared/Model/UnitAssets.swift`

---

## 1. Current State & Why Speech Bubbles Are Divided Today

Both Android and iOS represent text and speech bubbles with `type="bubble"` and `BubbleMeta` (JSON URL-encoded in `meta=""`), rigged on a single two-point bone (`point 1` at `(0, 0)` as base, `point 2` at `(120, 0)` as tip).

However, the `common` pack actually contains **two distinct items** that share `type="bubble"`:

| Item | Default `meta` | Android `assets.xml` | Visual Intent |
| :--- | :--- | :--- | :--- |
| **`common:sign`** (`zalivka.common:sign`) | `scale=2.0`, `oneLiner=true`, red `#ffff0000` | `empty.9.png` (transparent 9-patch) | Floating plain text label (no balloon background). |
| **`common:bubble`** (`zalivka.common:bubble`) | `scale=1.0`, `oneLiner=false`, black `#ff000000` | `bubble.9.png` & `bubble_flip.9.png` (`90×80` px, `y_offset="-25"`) | Comic speech balloon with a white fill, dark border, and bottom tail that expands around wrapped text. |

![Current State: Android vs. iOS and Why Naive BoneStretch Fails](speech_bubbles/01_current_state.png)

### What Android Does (`SpeechBubble.java` + `SpeechBubbleDrawer.java`)
1. **Text sizing & wrapping:**
   - Computes `mTextSize = max(22, 30 - text.length() / 4f)`.
   - Measures single-line width with `TextPaint` at `mTextSize * scale`.
   - Clamps width to `[MIN_WIDTH, MAX_WIDTH]` (`ScrProps.scale(90)` to `ScrProps.scale(150)`) when `oneLiner == false`, or `[MIN_WIDTH, ∞)` when `oneLiner == true`.
   - Builds an Android `StaticLayout` with line-spacing multiplier `0.8f`.
2. **Balloon box sizing:**
   - `mWidth = 2 * TEXT_OFFSET + mTextLayout.getWidth()` (`TEXT_OFFSET = 15`)
   - `mHeight = BUBBLE_ADD_HEIGHT + mTextLayout.getHeight()` (`BUBBLE_ADD_HEIGHT = 60`, which reserves ~33 px at the bottom for the speech tail in `bubble.9.png`).
3. **Drawing:**
   - Looks up the edge asset (`bubble.9.png` or `bubble_flip.9.png` when `unit.isFlipped()`), constructs an Android `NinePatchDrawable` from the PNG's compiled `npTc` chunk, sets bounds to `(0, 0, mWidth, mHeight)` shifted by `(0, y_offset * scale)` (`y_offset = -25`), and draws it before translating by `(15, ScrProps.scale(7))` to draw `mTextLayout`.

### What iOS Does Today (`SkeletonCanvas.swift` + `FrameRasterizer.swift`)
1. **`UnitAssets.decodeItemFromArchive` skips `assets.xml` whenever `model.unitType == .bubble`** — so `common/items/bubble.ati` (which is packed inside scenes like `demo_lion.ats`) has its `bubble.9.png` ignored.
2. **Draws plain text only:** Both `common:sign` and `common:bubble` render as bare text at `start` (`point 1`), wrapping at hardcoded width `150` when `oneLiner == false`.
3. **Bone length `1 → 2` is ignored:** Moving `point 2` only changes `atan2(end.y - start.y, end.x - start.x)` (rotation). The distance between `point 1` and `point 2` has no effect on text wrapping or bubble width.

---

## 2. Three Architectural Choices for Stretchable Speech Bubbles on iOS

Depending on what we want "stretchable" to mean — **(A)** stretching the balloon graphic around measured text like Android's 9-patch, **(B)** replacing `.9.png` with a procedural vector balloon, or **(C)** letting the user stretch bone `1 → 2` to reflow text width — here are the three designs and how they interact.

---

### Option A: 9-Patch Cap-Inset Slicing (`UIImage.resizableImage` / 3×3 `CGImage` Grid)

This approach ports Android's `NinePatchDrawable` behavior directly to iOS so existing `.ati` archives containing `bubble.9.png` and `bubble_flip.9.png` render their bitmap balloons.

![Option A: 9-Patch Cap-Inset Slicing](speech_bubbles/02_option_a_ninepatch.png)

#### How It Works
- Inspection of `bubble.9.png` (`90×80` px) in `demo_lion.ats` and Android `assets/scenes/common/bubble/` shows that the file contains **both** the unstripped 1 px black 9-patch border frame **and** a compiled 84-byte PNG `npTc` chunk:
  - 1 px border markers (in `88×78` inner pixels): `stretchX = [11..77]`, `stretchY = [11..45]`.
  - Compiled `npTc` chunk: `xDivs = [59, 71]`, `yDivs = [18, 44]`, `pad = (left: 59, right: 19, top: 18, bottom: 36)`.
- On load in `UnitAssets.swift`:
  1. Strip the 1 px outer border (`crop(1, 1, width - 2, height - 2)`) or read `npTc` divs.
  2. Convert the stretch ranges into `UIEdgeInsets(top: 11, left: 11, bottom: 33, right: 11)` (keeping the 33 px bottom tail inside the unstretched bottom cap).
  3. Render into `(0, 0, mWidth, mHeight)` via `UIImage.resizableImage(withCapInsets:resizingMode:.stretch)` in `FrameRasterizer` and a 3×3 helper in `SkeletonCanvas`.

#### Why Option A Is a Dead End for Codebase Unification
- **Preserves `.9.png` technical debt:** Android's `.9.png` format requires either AAPT compilation (`npTc` chunk) or 1 px marker parsing, plus `NinePatchDrawable` caching (`sLocalDrawableCash` in `SpeechBubbleDrawer.java`).
- **Low-resolution 2019 raster:** `bubble.9.png` is `90×80` px with a baked grey drop-shadow and anti-aliased black outline. When scaled up or exported at 1080p, the borders and tail look blurry compared to crisp vector fonts and 4× `BonePaper` items.
- **Cannot style or aim the tail:** Because the tail is baked into the bottom-left (or bottom-right for `bubble_flip.9.png`) of the bitmap, you cannot change stroke thickness, fill color, or tail direction without shipping more `.9.png` bitmaps.

---

### Option B: Procedural Vector Speech Balloon (Recommended to Retire `.9.png`)

Instead of loading `bubble.9.png`, `bubble_flip.9.png`, and `empty.9.png`, the engine draws the speech balloon **procedurally** as a vector path (`CGPath` on iOS, `android.graphics.Path` on Android) around the measured text layout.

![Option B: Procedural Vector Speech Balloon](speech_bubbles/03_option_b_procedural.png)

#### How It Works
1. **Distinguishing Balloon vs. Plain Sign Without `.9.png`:**
   - How do we know whether a `type="bubble"` unit should draw a balloon (`common:bubble`) or plain text (`common:sign`) once `.9.png` and `assets.xml` are removed?
   - **Rule:** Check `BubbleMeta` (with fallback to unit own-name for legacy scenes):
     - Add an explicit boolean or style field in `BubbleMeta` (e.g. `hasBox` / `style`, defaulting to `true` when `ownName == "bubble"` and `false` when `ownName == "sign"`).
     - Even simpler for 100% backward compatibility with every existing `.ats` scene on disk: in existing scenes, `common:bubble` units have own-name `"bubble"` (or `oneLiner == false`), whereas `common:sign` units have own-name `"sign"`. Checking `ownName == "bubble"` (plus an optional `BubbleMeta.style` override for future UI) requires **zero migration** of existing `.ats` files and **zero `.9.png` files**.
2. **Unified Scene-Space Geometry (Identical on iOS & Android):**
   Given measured text size `(W_text, H_text)` in local unit coordinates:
   - `padX = 15`, `padY = 10`, `tailHeight = 24`, `cornerRadius = 16`, `strokeWidth = 3.5`
   - Balloon body rect: `x in [0, W_text + 2 * padX]`, `y in [-25, -25 + H_text + 2 * padY]` (preserving Android's `y_offset = -25` so existing scenes position the balloon identically relative to `point 1`).
   - Tail triangle: attached to the bottom edge at `x = flipped ? (W_box - 32) : 32`, extending down by `tailHeight = 24` px.
   - Boolean union of the rounded rectangle and tail triangle (or single contour walk: top-left → top-right → bottom-right → tail base right → tail tip → tail base left → bottom-left → close) filled with white (`#FFFFFF`), stroked with dark ink (`#1A1C22`), with a subtle offset shadow.
3. **Fits `BonePaper` Aesthetics:**
   - Because it is a vector contour, it is razor-sharp at any camera zoom (`CameraMove`) and any export resolution, and can optionally use `BonePaper`'s comic stroke weight or background fill color in the future.

---

### Option C: Interactive Bone-Driven Width Reflow (Stretching `Point 1 → Point 2` Reflows Text)

Right now, both `common:bubble` and `common:sign` hardcode their wrap width to `150` (`oneLiner == false`). Users cannot make a wide 2-line speech bubble or a narrow tall column without turning on `oneLiner` and manually inserting `\n` line breaks.

Option C makes the `1 → 2` bone **genuinely stretchable** using the existing `BoneStretch` / Shift-hold infrastructure (`doc/2026-10-30-stretchable-bones-design.md`).

![Option C: Interactive Bone-Driven Width Reflow](speech_bubbles/04_option_c_bone_stretch.png)

#### How It Works
1. **`point 2` becomes `stretchable="true"`** (either in `model.xml` of `bubble.ati` / `sign.ati` or implicitly for all `type="bubble"` units on load, with rest length `L_rest = 120` from `<point id="2" x="120" y="0" />`).
2. **Normal drag on `point 2`:** Rotates the speech bubble around `point 1`, exactly as before.
3. **Shift-hold + drag on `point 2`:**
   - Uses the existing Shift hold button (`skel_edit_shift.png`) and `movePointAndDescendants` to change the distance `L = hypot(p2.x - p1.x, p2.y - p1.y)`.
   - Double-tapping `point 2` while holding Shift restores `L = 120 * unit.scale` via the existing `restoreRestLength` path.
4. **Wrap width derives from bone length `L`:**
   - Unscaled bone length in unit space: `localBoneLen = L / unit.scale` (which equals `120` in all existing scenes where `point 2` was never stretched).
   - Wrap width formula:
     \[
     W_{\text{wrap}} = \max\!\left(90,\; 150 \times \frac{\text{localBoneLen}}{120}\right)
     \]
   - **100% backward-compatible:** For every existing scene where `localBoneLen == 120`, \(W_{\text{wrap}} = 150\), matching current rendering pixel-for-pixel. When the user stretches `point 2` out to `240`, \(W_{\text{wrap}}\) doubles to `300`, dynamically reflowing the paragraph into fewer lines and widening the bubble!

---

## 3. Codebase Unification Perspective: Retiring `.9.png` & Fixing Android's Density Bug

Looking at `SpeechBubble.java` and `SpeechBubbleDrawer.java` with the goal of unifying Android and iOS around a single `.9.png`-free model reveals a major hidden bug in Android's current implementation.

![Why Killing .9.png Also Fixes Android's Screen-Density Bug](speech_bubbles/05_cross_platform_unification.png)

### The Hidden Bug in Android's `SpeechBubble.java`
Look at lines 16–25 and 149–162 of `stickman/app/src/main/java/ru/jecklandin/stickman/units/SpeechBubble.java`:

```java
public static final int DEFAULT_WIDTH = ScrProps.scale(120);
private static final int MIN_WIDTH = ScrProps.scale(90);
private static final int MAX_WIDTH = ScrProps.scale(150);
public static final int TEXT_OFFSET = 15;
private static final int BUBBLE_ADD_HEIGHT = 60;
```

- `MIN_WIDTH` and `MAX_WIDTH` are multiplied by `ScrProps.scale(...)` (`DisplayMetrics.density`, which is `2.0` on xhdpi, `3.0` on xxhdpi, `3.5` on xxxhdpi).
- Meanwhile, `mTextSize` (`22..30`), `TEXT_OFFSET` (`15`), and `BUBBLE_ADD_HEIGHT` (`60`) are **unscaled scene coordinates**!
- And in `SpeechBubbleDrawer.java` line 139:
  ```java
  textMatrix.postTranslate(SpeechBubble.TEXT_OFFSET, ScrProps.scale(7));
  ```
  The X padding (`15`) is unscaled scene units, while the Y padding (`ScrProps.scale(7)`) is multiplied by screen density!
- **Consequence:** Opening the exact same `.ats` scene on two Android phones with different screen densities wraps text at completely different character counts (`270` px vs `525` px), shifts the vertical text offset inside the bubble, and changes `mWidth` / `mHeight`.

### What Unifying Android & iOS Without `.9.png` Looks Like

By combining **Option B (Procedural Vector Balloon)** + **Option C (Bone-Driven Width Reflow)** across both platforms:

| Aspect | Legacy Android (`.9.png`) | Unified Cross-Platform Spec (iOS + Android) |
| :--- | :--- | :--- |
| **Asset files needed** | `assets.xml`, `bubble.9.png`, `bubble_flip.9.png`, `empty.9.png` | **None** (`model.xml` + `thumb.png` only, just like `sign.ati`). |
| **Runtime caches** | `sLocalDrawableCash` (`NinePatchDrawable` per edge/state) + `sLayoutCache` | Text layout cache only; vector balloon path is a trivial 8-segment contour. |
| **Coordinate space** | Mixed `ScrProps.scale()` (DPI-dependent) and raw scene units | **100% scene coordinates** on both platforms (`MIN_WIDTH = 90`, `BASE_MAX_WIDTH = 150`, `PAD_X = 15`, `PAD_Y = 10`, `Y_OFFSET = -25`, `TAIL_H = 24`). |
| **Balloon vs. Sign** | Implicitly determined by whether `bm` is `bubble.9.png` or `empty.9.png` | Determined by `unit.ownName == "bubble"` (or `BubbleMeta.box` flag), zero bitmaps required. |
| **Flipping (`unit.flipped`)** | Swaps `bubble.9.png` for `bubble_flip.9.png` | Mirrors the vector tail X offset across `mWidth / 2`: `tailX = flipped ? (mWidth - 32) : 32`. |
| **Stretching (`point 2`)** | Point 2 only rotates; width is locked | Point 2 has `stretchable="true"`; Shift-dragging Point 2 scales wrap width \(W_{\text{wrap}} = 150 \times (L_{\text{local}} / 120)\). |
| **Unit color effects (`unit.effect`)** | Applies `ColorFilter` to `NinePatchDrawable` and `TextPaint` | Applies `unitColorMatrix` / `ColorFilter` to balloon fill/stroke and text identically. |

---

## 4. Summary & Recommended Path

1. **Do not implement `.9.png` parsing on iOS (Skip Option A).** Writing a `npTc` / 1 px border slicer on iOS just to stretch a blurry `90×80` bitmap from 2019 moves in the opposite direction of unifying the codebase.
2. **Adopt Option B (Procedural Vector Balloon) for `common:bubble` on iOS first, then port to Android:**
   - Ship `bubble.ati` in `zalivka.common.atp` (alongside `sign.ati`) with `model.xml` + `thumb.png` and **no `.9.png` or `assets.xml`**.
   - In `SkeletonCanvas`, `FrameRasterizer`, and bounding-box calculation (`bubbleBoundingBox`), when `ownName == "bubble"`, draw the procedural rounded-rect + tail vector path at `y_offset = -25` behind the text, and offset the text by `(15, -15)` in local bone coordinates (matching `y_offset + padY = -25 + 10 = -15`).
   - On Android, replace `NinePatchDrawable` in `SpeechBubbleDrawer.java` with the exact same `android.graphics.Path` procedural balloon, delete `bubble.9.png`, `bubble_flip.9.png`, and `empty.9.png`, and remove `ScrProps.scale()` from `SpeechBubble.java`.
3. **Layer Option C (Bone-Driven Width Reflow) on top:**
   - Mark `point 2` of `type="bubble"` units as `stretchable = true` with `restLength = 120`.
   - Derive `maxWrapWidth = max(90, 150 * (localBoneLength / 120))` so existing scenes (`localBoneLength == 120`) stay untouched while users gain interactive Shift-drag width resizing.
