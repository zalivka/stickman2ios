# Authoring a scene offline (`.ats`)

Everything needed to regenerate `deep_angler.ats` without re-reading the loader. Written after
building the item rigs (`out/anglerfish/`) and before the scene existed; the scene generator is
`tools/bonepaper_gen/out/anglerfish/scene_deep.py`.

Packing writes the identical `demo_deep_angler.ats` archive to both default demo locations:
`at_elements/demo/` (iOS folder-synchronized bundle resource) and
`stickman2/stickman/app/src/main/assets/demos/` (Android asset scanner). When adding another demo
to an existing Android install, advance the `.demosNN` marker in `StickmanApp.copyDemosIfNeeded`;
without that, the seeding pass never runs again.

## Author coarse keyframes; let playback interpolate

**Do not bake every subtle motion sample into source keyframes.** Dense keyframes are not smoother
by default: they enlarge the archive, make editing tedious, and can preserve tiny unintended
wobbles. Key the pose at meaningful phases and let `NlerpInterpolator` fill the gaps.

Start at **0.3 s per source-keyframe span** at 60 fps:

```python
KEYSTEP = 18
interframes = KEYSTEP - 1  # 17: each span emits 18 movie frames
```

For `deep_angler`, this reduced **136 keyframes to 46** while preserving the **13.5 s** duration and
the **11.0 s** state switch. A 0.3 s grid gives 3.67 source samples per fastest 1.1 s fin cycle.
Only add local keyframes for a genuine contact, impact, direction reversal, or abrupt pose change.

The keyframe count alone cannot prove that the interpolation is good. Compare **interior** movie
poses with the continuous motion using the app's actual `t=(step+1)/(duration+1)` sampling, and
watch the result. `scene_deep.py check_interpolation` does this and fails above 6 px drift; the
0.3 s grid's worst fish-point drift is 4.17 px. State changes also need to land on an authored
keyframe: choose a grid where `switch_time × FPS / KEYSTEP` is an integer.

If you only want the file format, read `stickman2/.cursor/skills/stickman-custom-items-scenes/reference.md`
and [flat-item-scene.md](flat-item-scene.md). This page is the part those two do not say: the frame
maths, what the interpolator actually does, and where the traps are. Every claim here was read out
of `Shared/` or confirmed against a shipped demo archive — file and symbol are named so a future
reader can re-check it instead of trusting this page.

## 1. The items you already have

| Item | Path | Points | States |
|---|---|---|---|
| `@:anglerfish` | `tools/bonepaper_gen/out/anglerfish/anglerfish.ati` | `skeleton.py` `FISH_POINTS` | body `0` eyes+mouth open, `1` eyes shut, jaw clamped |
| `@:angler_rod` | `tools/bonepaper_gen/out/anglerfish/angler_rod.ati` | `skeleton.py` `ROD_POINTS` | lure `0` lit (halos), `1` unlit bulb |

`FISH_POINTS` / `ROD_POINTS` are page-space coordinates on a **640×480** page, y down. They are the
single source: `assemble.py` feeds them to both the SVG previews and the packer.

Attachment contract, already baked into the rigs:

- fish point `0` is `base="true" attachable="slave"` (a straying slave; nothing to attach it to);
- fish point `1` is `name="head" attachable="master"` — this is the brow point the rod clips onto;
- rod point `0` is `base="true" attachable="slave"`.

So in a scene the rod's base carries `attachable="slave" attached="@:anglerfish&amp;1"` and the
interpolator keeps it on the fish's head point (section 4).

Only two edges have pictures in more than one state: fish `0→1` (body) and rod `3→4` (lure). Bones
`0→2, 0→4, 0→6, 0→8` are connectors with no bitmap — they exist so the tail and fins can pivot from
points inside the silhouette.

### Scale

The packer stores every point × `SAMPLE = 4` (`itemkit.SAMPLE`, 4× authoring for quality) and writes
`meta.txt` with `"scale": 0.25`.

**In a scene, put `scale="0.25"` on the `<unit>`.** Then

```text
scene point = ati point × 0.25 = page coordinates
```

and `BoneStretch.ratio` is exactly 1 (`rest * unit.scale` == rendered bone length). Playback uses
the **unit attribute only**. `meta.txt` `scale` is read from the item archive but only where the
editor turns an item into a scene unit — `InstantiateUnit` and `SkeletonScreen` (`ItemMeta.scale`,
falling back to the manifest scale when absent or ≤ 0.01) — it is never re-applied at scene load.
Dropping the item in the editor therefore lands on exactly the same numbers as writing the unit by
hand, which is why a hand-packed scene and an editor-made one agree.
If you author new art at 1× and pack at `SAMPLE=1`, put `scale="1.0"` on the unit instead.

Sanity check against the shipped `demo_trex` (item `meta.txt` scale `0.5`, placed at
`scale="0.7"`): trex `ati` point `2` is `(-289, -63)` relative to base `1`; its scene point `2` is
`(17.7, 373.9)` with base `(220.0, 418.0)`. And `220.0 + (-289)×0.7 = 17.7`,
`418.0 + (-63)×0.7 = 373.9` — exact, no rotation in that frame. Bone length also matches:
`hypot(289, 63) × 0.7 = 207.05` = the scene length.

Two lessons from it: the formula is exact and rotation-only (no extra offset), and **`unit.scale`
need not equal the item's `meta.txt` scale** — `demo_trex` stores `0.5` in the item and places the
unit at `0.7`, so the art draws 1.4× the size the item says it should. Set `0.25` when you want the
authored 640×480 page coordinates back.

## 2. Scene `<point>` values are the *pose*, not the item rest tree

This is the single most important fact, and it is not in the format docs.

`SceneLoader` gives each `<unit>` its own point list. A unit's edges come from `StickmanUnit.link()`
on **that** list — the `.ati` model tree is only used for rest bone lengths
(`UnitAssets.computeRestLengths`) and for the bitmaps' offsets.

Consequence: you can write any pose you like as long as the point **ids, parents and tree shape**
match the `.ati` model:

- Every non-base point keeps its `par`, the ids must line up with `assets.xml` edges.
- Write the world position of each joint, already scaled and posed:

```text
p = base + R(θ) · ((rest_p − rest_base) · unit.scale)
```

Note the two coordinate systems: `model.xml` inside the `.ati` stores points **relative to its own
base, ×4** (rod point 1 is `(72, -216)` = page `(406,114) − (388,168)` × 4). Scene points are
**absolute page/scene coordinates**.

- Off-page and behind-camera positions are fine; nothing clamps them.
- Motion is then pure keyframe work. No unit-level `angle` attribute exists — you move points.

**Silent-failure trap: write the whole tree, including the connector points.** `StickmanUnit.link()`
walks the point list, creates one edge per parent→child pair, and only then checks
`seen.count == points.count` (throwing `disconnected points`). A missing **leaf** changes nothing
that fails — the edge just does not exist, and playback looks the bitmap up by
`EdgeKey(start, end, flipped)`, so the picture simply never draws. Omit fish point `3` and the tail
vanishes; omit `5`, `7`, `9` or rod `4` and the same. A missing **parent** with the child still
listed does throw (`point N parent M missing`), which is the only part that is loud.

So every fish frame carries all 10 points `0..9`, every rod frame all `0..4`, with the `.ati` `par`
values unchanged. Also enforced by `link()`: exactly one `base`, no duplicate ids, no cycles, no
parented base.

## 3. How many movie frames a scene really has

`MovieGenerator.streamFrames` calls `NlerpInterpolator.interpolate(from:to:duration:scene:originIndex:)`.
Two different `t` formulas live in that file and it matters which one you get:

```text
for step in 0 ..< duration:
    camera / bg:  t = (step + 1) / (duration + 1)
    units (scene path, UnitStateInterpolator): t = (step + 1) / (framesNumber + 1)
emit frame2                       # the destination keyframe itself, t = 1
```

The plain `NlerpInterpolator.inbetween(unit1:unit2:t:)` uses `step / duration`, but
`MovieGenerator` always goes through the scene-aware path, so a movie span samples at
`1/(N+1) … N/(N+1)` and then the destination. That is a **uniform** grid of `N + 1` steps with no
duplicated first frame — the frame at `t = 0` is the previous span's destination.

- So a span emits **duration + 1** frames, with `duration = interframes` (`no_interpolation` uses
  `no_interpolation_frames` instead).
- Total movie frames for `K` keyframes: `(K − 1) × (interframes + 1)`.
- `interframes=0` is clamped to `duration = 1`, so each span is **2 frames** (t = 1/2, then the
  destination) — not a one-frame-per-span mode, and an easy way to silently halve a scene's speed.
- Playback is 60 fps (`SceneSizes.fps`, also `OutroSlateRenderer.fps`).
- The **editor** steps through the `K` keyframes you wrote; the movie is only expanded when you hit
  play (`FullscreenPreviewScreen.startGenerate` → `MovieGenerator.generate`) or export
  (`JpegSequenceWriter`). So a mistake in `interframes` is invisible in the editor's frame strip and
  shows up only in the preview/export. A viewer who scrubs the editor will never see the mistake.

**Recommended authoring pattern — bake to a uniform grid with `interframes = N − 1`:**

```python
KEYSTEP = 18                # aggressive thinning: 0.3 s per source-keyframe span
interframes = KEYSTEP - 1   # 17 → each span emits frames at t = 1/18, 2/18, ... 17/18, then the keyframe
```

Keyframe `i` lands on movie frame `18i`. 46 keyframes cover 13.5 s (810 movie frames), and the
state switch at 11.0 s is keyframe 37. This grid leaves 3.67 samples per fastest (1.1 s) fin cycle.
The generator checks every interior fish pose against the continuous motion using the same nlerp
sampling as playback; it fails above 6 px drift. Do not thin further without looking at that number.

The earlier fine grid (`KEYSTEP=6`, 136 keyframes) remains useful for reference:

```python
KEYSTEP = 6
interframes = KEYSTEP - 1
```

With either grid, keyframe `i` lands on movie frame `KEYSTEP * i`; the emitted frames are samples
of whatever continuous motion you sampled into the keyframes; the app adds no curve of its own
(easing is linear unless a tween span says otherwise).

Do not sample a sine below about 3 source keyframes per period; below that, nlerp chord-cutting
becomes visible. The 0.1 s grid gives 16 source samples per 1.6 s tail cycle; the 0.3 s grid still
gives 5.33. Check the interior-pose drift after changing the grid rather than assuming the keyframes
alone prove smooth playback.

Interiors that need a *non-uniform* speed inside one 0.1 s cell do not exist at this scale. If you
ever need them, `unit_tweens_v1.txt` spans (`easingType` `CARTWHEEL_CCW`, `SHAKE_X`, `IN_OUT_EXPO`,
…) are the lever, not more keyframes. A span covers a **keyframe range** `from..to` (indices into
`model.xml` frames, not movie frames), and `UnitInbetweener.propagate` bakes every interior
keyframe of that range plus the attached slaves, then re-seats the slaves frame by frame. It
refuses the span (returns false) rather than half-applying it when the endpoints flip differently,
have incompatible `fx` kinds, drop a unit mid-range, or disagree structurally. If you hand-write a
span, you must also bake its interiors — a span whose stored interiors were never baked plays the
unbaked poses.

Backgrounds follow the same rule as the camera: `bgMove` lerps with `t = (step + 1) / (duration + 1)`
when the two frames share `bg_name`, and holds the from-frame value when the name changes. A
background tween span (`BackgroundInbetweener.propagate` → `bakeInteriors`) pre-bakes its interior
*keyframes* at `t = step / duration` of its own keyframe range — a different grid from movie frames.
Another reason to key `bg=` yourself and leave background spans alone.

## 4. Slaves: what the interpolator does per span

`SlavesRegistry.attachment(of:)` reads the base point's `attachable="slave"` plus
`attached="<masterUnit>&<masterPointId>"`. `attached` is parsed per frame; a frame that omits it
detaches the unit for that frame (`NlerpInterpolator.adjustSlavesPositions` strips the attachment
when the two endpoint frames disagree, else `moveUnitToMaster`).

- `moveUnitToMaster` **only translates** the slave: `base → master point`. It does not rotate the
  slave to follow the master's rotation. If you want the rod to swing with the fish, rotate the
  rod's own points.
- `SlavesRegistry.populate` throws `"SlavesRegistry stuck"` when an `attached` name resolves to no
  unit in the frame — so the master unit must be in **every** keyframe too.
- The snap happens after the in-between pose is computed, so you may write the rod's base exactly
  on the fish head point in every keyframe and the result is identical — but writing it exactly is
  what makes the "attachment coincidence" check meaningful (section 6).
- `canAttach` refuses a master already occupied by another slave: one rod per fish point.
- Master point must be `attachable="master"` and, for a whole skeletal unit, the slave must already
  be a `slave` base. Both are true here.

Order matters for `arrange`: the slave has to be drawn after its master (`arrange` 1 = fish,
2 = rod). `weight` inside the `.ati` still decides bone order *within* a unit; `arrange` orders the
units.

**A unit that exists in only one of the two endpoint frames is not tweened at all.** `exclude()`
computes `names1 symmetricDifference names2`, adds their slaves, and `interpolate` skips those names
for the whole span. So "fish enters the scene at keyframe 0 and the rod at keyframe 12" does not
fade the rod in — the rod simply does not exist on frames before keyframe 12 and pops in on it.
Two working alternatives: keep the unit in every keyframe and animate `alpha` 0 → 1, or place it
off-page and move it in. `refreshAttachments` is called once per in-between afterwards, so the
registry never goes stale mid-span.

**Rod chain that reads as attached-but-limp.** Treat the rod as its own chain rooted on the fish head
point and rotate each segment by `θ_body + sway_k`:

```python
p[0] = head                       # = fish point 1
p[i+1] = p[i] + R(θ_body + sum_{k<=i} sway_k) · (rest[i+1] − rest[i]) · 0.25
```

with small amplitudes and increasing lag down the chain (`2°, 4°, 7°, 10°`; phase `−0.12 s` per
segment). The lure tip then trails the body without a visible hinge, and `BoneStretch` stays at 1.

## 5. States switch on a keyframe, not in between

`StickmanUnit.assetsState` is copied from the span's **start** unit inside `NlerpInterpolator`
(`result.assetsState = unit1.assetsState`), and `MovieGenerator` emits `frame2` itself. So:

- all in-between frames of a span use the *from* frame's `state`;
- the destination keyframe uses its own `state`.

Put `state="1"` on frames `0..K-1` and `state="0"` from frame `K` on and the swap is a hard cut at
the exact movie frame where frame `K` lands. There is no cross-fade, so a "blink" must be budgeted
as a cut, or by swapping on two adjacent keyframes (one cell = 0.1 s).

State lists come from the `.ati` `assets.xml`; `assets.states(for:)` drives the in-app state rail and
the FBF (`animations_v2.txt`) machine. With no FBF entry for the unit, the keyframe `state` is the
final word. If you *do* add an FBF animation, `OngoingAnimations.apply` overwrites `assetsState` on
every emitted movie frame (ticking once per frame with `animation.period`), including the destination
keyframes — an FBF unit and a hand-keyed two-state cut cannot coexist for the same unit.

**Dimming without a state.** A unit carries `alpha="…"` and an optional `fx="…"` on the `<unit>`
element (`SceneLoader`, `XMLWrite`), both of which are tweened across a span:

- `alpha` is straight-lerped (`NlerpInterpolator.inbetween` → `alphaVal`), clamped to 0…1.
- `fx="FADE #RRGGBB <0..1>"` multiplies RGB toward the colour while **preserving alpha**
  (`CameraEffect.unitColorMatrix`), so a dark-tinted fish keeps its silhouette instead of ghosting.
  `DESATURATE <0..1>` and `COLORIZE #hex <0..1>` also work per unit. The parser accepts a bare
  `RRGGBB` as well as `#RRGGBB`, legacy names (`AQUA`, `NIGHT`, `SEPIA`, `RED`, `GREEN`, `PURPLE`),
  and `FADE_BLACK <p>` / `FADE_WHITE <p>`; anything with two active *different* kinds cannot tween
  (`CameraEffect.canTween`), and a power < 0.005 parses as `.none`. `fx` on the **camera**
  (`camera_fx` on the `<frame>`) is a full-screen overlay, not a per-unit blend.

So "same two art states, but darker while unlit" is `fx` + `alpha` keyframes, not extra bitmaps.

## 6. Checks that can actually fail

The item pipeline already proves its own packing (`assemble.py`: composite from the `.ati` on disk,
IoU vs `rsvg-convert` of the source SVG, plus a deliberate PAD-pivot bug that must drop below the
gate). Measured on the shipped rigs (`.venv/bin/python`, 2026-12-05):

```text
fish_s0 0.917 (gate 0.75)   fish_s1 0.924 (0.75)
rod_s0  0.968 (gate 0.65)   rod_s1  0.949 (0.55)
```

Reuse those absolute numbers, not "IoU looks fine". Do the same three things for a scene:

1. **Attachment coincidence, read from the written `.ats`.** For every frame, `rod base` must equal
   `fish point 1` within ~0.05 px. Derive both sides from `model.xml` only (no shared python
   object). Self-test: nudge one frame's rod by 10 px and confirm the check reports ~10 px.
2. **Pose oracle.** Compose fish + rod from the `.ati`s *on disk* into page space with that
   keyframe's rotation, and compare against `rsvg-convert` of `fish_state0.svg` + `rod_state0.svg`
   with mask IoU (`alpha > 60`). Keep the item gates above. Self-test: apply a 20 px offset and
   record the IoU collapse.
3. **Timeline invariants.** `fish.state == rod.state` on every frame, exactly one transition, at
   the expected movie frame (`keyframe_index × (interframes+1)`), and max per-frame base movement
   under the intended px/frame.

A check that only prints "ok" without a number that moves when you break the code is decoration.

**Run python from the tool venv** — `tools/bonepaper_gen/.venv/bin/python`. The system `python3`
has no `numpy`, and `assemble.py` dies on import (`ModuleNotFoundError: numpy`), which reads like a
broken tool rather than a wrong interpreter.

## 7. Background: `_bgs/<own>.zip`, and the camera is not auto-fitted

`bg_name="usermade:<own>"` on every frame plus `_bgs/<own>.zip` inside the `.ats`, where the inner
zip holds `bg.png` (or `bg.jpg`). `BackgroundStore.rasterEntry` looks for exactly `bg.png` or
`bg.jpg`; a zip with only `bg.svg` throws `noRaster`.

`SceneLoader.installSceneBackground` tries the embedded `_bgs/<own>.zip` first, then falls back to
`BackgroundResolver.install` (device-installed `bgs` / `bgs_ro` archives). A name that resolves
neither way is **not** fatal: the loader prints `background: …`, records `backgrounds.loadErrors`,
drops that name's tween spans and rewrites those frames to `bgName="#ffffff"`, `bgMove=.identity`.
So a typo in `bg_name` silently produces a white scene — check `loadErrors`, not the absence of a
crash. Any `bg_name` that is neither `#RRGGBB` nor `usermade:…` throws `unsupported` and lands in
the same silent-white path.

`SkeletonCanvas` draws the raster as `bgMove.toTransform()` → `scaleBy(sampleScale)` →
`draw(cgImage)`. **Nothing calls `BackgroundResolver.fittedMove` on load** (only `BgAnimatorScreen`
when picking a background in the editor). So the frame's `bg=` attribute is the whole placement.

`PictureMove` is `scale, rotate, x, y` and composes as translate ∘ rotate ∘ scale (`toTransform`),
and `sampleScale` is the power-of-two downsample factor applied by `tryDecodeSampled`
(`maxEditorDimension = 2048`).

Practical recipe for a full-bleed background:

- rasterise at exactly `2 × scene size` (1280×960 for 640×480), JPEG or PNG;
- write `bg="0.5 0.0 0.0 0.0"` on every frame;
- `sampleScale` is 1 below 2048, so the visual scale is 0.5 and the image covers the scene.

Two shipped examples prove the value: `demo_space` (`w=640 h=480`, root `bg.png` 1280×960,
`bg="0.5 0.0 0.0 0.0"`) and `demo_camera_s2` (`w=640 h=480`, `_bgs/*.zip` with a 748×486 `bg.jpg`,
same `bg=`). Note `demo_camera_s2`'s 748-wide raster is *narrower* than the 640 scene after `0.5`
(374 px) — it letterboxes; it is a demo, not a template. `demo_lion` (320×480 raster in a 320×480
scene) uses `bg="1.0 …"`.

There is a second, simpler route: put `bg.png` at the **zip root** and omit `bg_name` entirely.
`SceneLoader.loadBackgrounds` wraps it as `usermade:<millis>` and stamps every frame (`demo_space`
does this). Use it when you do not need per-frame background names; the `_bgs/<own>.zip` route is
what the app itself writes back, so prefer it if the scene should survive an in-app save.

Avoid `bg="1.0 …"` with an oversized raster unless you *want* a 2× zoom. An undersized raster
letterboxes in the middle of the frame. `sampleScale` is never written to the `.ats`; it is
recomputed from the baked image, so a 2560×1920 raster becomes `sampleScale=2` and `bg="0.5 …"`
would then show it at 1:1 (cropped). Do not go over 2048 on the long edge for the background
(`BackgroundAssets.maxEditorDimension`); bone bitmaps have a lower cap still,
`UnitAssets.maxBitmapDimension = 1024`, which is why a 4× pack draws scaled-down but stays crisp.

Changing `bg=` per frame is legal and tweens (`NlerpInterpolator` lerps `bgMove` when the two
frames share `bg_name`, holds it when the name changes). A slow push-in on a still background is a
keyframe pair on `bg=`, not a new raster.

## 8. Rendering a preview without the app

`assemble.py` already has the pieces; reuse rather than rewrite:

- `composite_ati_from_disk(ati, base_world, state)` — reads `model.xml` + `assets.xml` + PNGs out of
  the `.ati` on disk and composites one unit onto a 4× page canvas, honouring bone rotation,
  offsets and `weight` order. It has zero shared symbols with the packer, which is what makes it an
  honest oracle.
- `alpha_iou`, `rsvg_4x` — mask comparison against the source SVG.
- `flat.py`/`itemkit` — the brush itself, if you need to redraw a bone.

For a scene frame, the only extra step is rotating the whole composite by the keyframe's `θ` about
the unit base before pasting it over `bg.png`. Draw the background at 2× and the units at 4× then
downscale, or the brush edges will look different from the device.

## 9. Packing and installing

Archive layout (see `reference.md` for the full list):

```text
model.xml                 <scene w h interframes> <frame id bg camera bg_name> <unit …>
metadata.txt              {"mName":…, "mAppName":"com.zalivka.animation2", …}
thumb.png                 192×192, thumb_big.png 480×192  (SavedScenes requires one of them)
anglerfish.ati            custom items at ZIP ROOT, name == ownName + ".ati"
angler_rod.ati            (SceneLoader decodes any *.ati entry; still keep them at root)
_bgs/deep_angler.zip      bg.png inside
```

Audio is optional — omit it entirely for a silent scene. Do **not** leave a stray `.wav`/`.mp3`/
`.ogg`/`.m4a` at the zip root: `SceneAudioArchive.load` sees no `audio_v1/` prefix, falls into
`loadLegacy`, and turns the first such file into a clip at frame 0 with its real duration.
`audio_v1/clips.json = []` with no `palette.json` is also legal and yields no audio.

- `version_code` is informational; saved scenes are written with `CFBundleVersion`.
- `unit name` must be `@:anglerfish` — item archives embed `@:` and `PackAlias` only rewrites
  native packs (`jungle`, `common`, …). The matching archive entry is
  `UnitAssets.atiEntryName(for:)`: `@:name` → `name.ati` at the root.
- `metadata.txt` keys are `m`-prefixed and optional in practice: `demo_lion` ships only
  `mAppName / mAppVersion / mCreatedAt / mContentVersion`. Copy `demo_trex`'s shape
  (`audioFormat`, `mName`, `mAuthor`, `speechUsed`, …). `thumb.png` is normally 100–196 px and
  `thumb_big.png` 480×192; `SavedScenes.isListable` only needs `model.xml` plus a readable
  `thumb_big.png` **or** `thumb.png`.
- Tweak/ratio files are optional and only needed for app-side tweens.
- Items travel **inside** the `.ats`, so pushing the scene needs nothing in `customs/`.
  `SceneLoader` decodes every `*.ati` entry concurrently and `ensureAssets` then fails loudly with
  `"SceneLoader assets missing unit …"` if a unit's archive is neither embedded nor installed.
- Install: `tools/push_scene.sh --device deep_angler` (iPad) or `tools/push_scene.sh deep_angler`
  (booted simulator → `Library/Application Support/at_elements/saved`). It resolves a bare name
  against `.`, `files/`, `tools/out/` and the stickman demo dirs, so an `.ats` elsewhere must be
  passed as a path. The grid lists only archives with `model.xml` and a readable thumb
  (`SavedScenes.isListable`), and skips names starting with `~` or `best_`.
- The app caches decoded items in memory; pushing over an already-open scene will not refresh
  pixels. Close and reopen the scene (or relaunch) after a push.
- Layout is *fit*, not 1:1: `SkeletonLayout.fit` contains the scene in the canvas with a 24 px pad,
  and on iPad clamps the scale to at least `availH / 640` and `460 / min(w, h)`. A 640×480 scene on
  a ~1000×700 pt iPad canvas therefore draws at roughly `1.1–1.4×`, filling the screen — so brush
  weight reads a little heavier than in a 640-wide preview, and a lot heavier than in the 192 px
  thumbnail. Judge detail on a preview rendered near device pt size.

## 10. Concrete XML shape

Ground truth taken from `demo_space.ats` (a slave chain) plus `demo_trex.ats` (a custom unit).
Order of `<unit>` children is: all `<point>`s, then nothing else — no unit-level angle.

```xml
<?xml version='1.0' encoding='UTF-8' standalone='yes' ?>
<scene version_code="127" w="640" h="480" interframes="5">
<frame id="0" bg="0.5 0.0 0.0 0.0" bg_name="usermade:deep_angler">
<unit name="@:anglerfish" flipped="false" arrange="1" scale="0.25" alpha="1.0" state="1">
<point id="0" x="286" y="264" base="true" attachable="slave" />
<point id="1" x="388" y="168" par="0" name="head" attachable="master" />
<point id="2" x="162" y="262" par="0" fixed="true" />
…
</unit>
<unit name="@:angler_rod" flipped="false" arrange="2" scale="0.25" alpha="1.0" state="1">
<point id="0" x="388" y="168" base="true" fixed="true" attachable="slave" attached="@:anglerfish&amp;1" />
<point id="1" x="406" y="114" par="0" />
…
</unit>
</frame>
…
</scene>
```

Notes that this example settles:

- The slave's base is `fixed="true"` as well as `attachable="slave"` in every shipped example
  (`demo_space`: sun → earth → moon → mks). `fixed` only hides the bone and blocks dragging; the
  attachment still works. Write it, so the rod's base shows as a slave handle in the editor exactly
  like an editor-made scene.
- `attached` must be XML-escaped (`&amp;`), and it is `unit&amp;pointId` — the unit name carries
  its `@:` prefix.
- `arrange` increases with draw order; every unit in the frame needs `flipped`, `arrange`, `scale`,
  `alpha`.
- Omitting `state` defaults to `0` (`SceneLoader` `stateVal = 0`) — write it explicitly anyway.
- Omitting `camera` leaves the identity move; `PictureMove` scale must be > 0, so if you write it,
  write `camera="1.0 0.0 0.0 0.0"`, never `0 0 0 0`.
- `version_code` is the CFBundleVersion of the app that wrote the file (`demo_space` has 127, a
  current `demo_trex` 381); the loader ignores it.
- `interframes` and `no_interpolation` are per scene, not per frame. A scene-wide speed ramp is
  `pivot_points` JSON (`demo_trex` shows the shape: a list of `{index, speedValue}`).

## 11. Checklist
```text
- [ ] Copy FISH_POINTS/ROD_POINTS from skeleton.py; unit scale 0.25; ids/par identical to .ati model
- [ ] Every frame carries all fish points 0..9 and all rod points 0..4
- [ ] Keyframe every KEYSTEP=6 movie frames, interframes=5
- [ ] Rod base written on fish point 1 in every keyframe, base fixed="true" attached="@:anglerfish&1"
- [ ] Rod points as a swayed chain, not a rigid copy
- [ ] fish arrange=1, rod arrange=2, both in every frame
- [ ] state="1" until the reveal keyframe, "0" after; fish and rod switch together
- [ ] bg raster 2× scene, bg="0.5 0.0 0.0 0.0" on every frame, _bgs/<own>.zip {bg.png}
- [ ] thumbs + metadata, no stray audio files at the zip root
- [ ] checks run with deliberate-bug self-tests, numbers recorded
- [ ] push_scene.sh, then close/reopen the scene (item cache is in memory)
```
