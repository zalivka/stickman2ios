# BonePaper common reference

Collected from `doc/flat-item-scene.md`, `doc/vectorize-bone.md`, and the drawing sections of `doc/bone-paper-recording.md`. Those files stay the long source. Read this instead of hunting them.

## Classify a bone before tracing

Solid pixels are `alpha > 200`.

| Kind | Test | What to paint first |
|------|------|---------------------|
| Ink | At least 80% of solid pixels are `rgb <= 24` (black stickman, bullet) | Mark `alpha > 32` and `rgb <= 40` as `(160, 160, 160)`. Recolor every shape `#222222`. The tracer drops real black. |
| Line art | More than 40 black pixels and more than 40 near-white pixels (sword, pistol) | Near-white (`peak >= 220`, saturation `< 16`) becomes the sentinel `(255, 0, 180)`. Black becomes `(160, 160, 160)`. After the trace, sentinel → `#FFFFFF`, gray → `#222222`. |
| Colour | Anything else (hand, explosion, shuttle) | Trace as-is. |

`rgb >= 240` is paper to the tracer. A white fuselage, a white blade, or a blast core disappears unless it was marked with the sentinel first. Rename that sentinel back to `#FFFFFF`. Do not leave `(255, 0, 180)` in the item.

The tracer drops white (`rgb >= 240`) and black ink (`rgb <= 24`), plus a one-pixel fringe around that ink so the dark edge of a black stroke is not its own colour. Gray limbs (low saturation, peak `>= 70`) stay. A near-black outline such as `#2C2C2B` does not. Dark saturated colours stay too (peak `>= 60` with channel spread `>= 30`: a navy suit at peak ~90 is content, not fringe).

## Colour split

Round remaining pixels to 16, then merge centres within 36. Assign every solid pixel to the nearest centre. A blob under 40 pixels is ignored. The colour written later is the median of the solid pixels in that blob, not the rounded centre.

The moon's craters are gray 128 against gray 160 (difference 32), so a merge of 36 makes one blob. The moon run merges at 16. Put the tighter merge back when that item is done.

Black strokes used to sit between two colours and leave a white crack once they were removed. Grow each colour across the silhouette (`alpha > 32`) for up to 16 steps so neighbouring regions meet. Then `buffer(2.5)` the polygon before simplifying.

## Outline

Walk the pixel-corner edges of the mask. Interior is on the left, y down. At a corner, take the sharpest left turn so the loop stays on the boundary. A loop shorter than 4 corners, or a polygon under area 30, is dropped. A representative point must land inside the mask, which throws away a hole that was walked the wrong way.

`shapely` `simplify(1.8, preserve_topology=True)` removes the pixel stairs. Those stairs sit about half a pixel off the true edge, so 1.8 turns a straight side into a straight side. The bumps on the finished limbs are not from this step.

A ring loses its outline. The tracer keeps a loop only when a representative point lands inside the mask, so a star's red rim and a sword's black rim are thrown away and only the centre survives. `flat.py` keeps the largest loop anyway. Inner colours paint over that fill, which is how the explosion stays a red rim, an orange star, and a yellow centre.

## Brush numbers

`hand.stroke` at `jitter = 0.5`, brush 14.

**Corner-aware `hand.poly` vs. curve facets:**
`hand.poly` only splits a polygon into separate minimum-jerk finger motions (`dur >= 0.08 s`) at sharp corners where the turn angle exceeds **28°**. Shallow curve facets (`<= 28°`, such as the 32–96 vertices of `disc()`, `ellipse()`, or cubic Bezier samples) stay in **one continuous piece** so the finger sweeps smoothly around curves at 60 Hz (`~12–15 px` sample spacing). Treating every polygon vertex as a corner stop forces 80+ full stops around a circle, packing samples ~0.7 px apart and turning `gauss` tremor into a sawblade edge.

**Zoom-proportional wobble and tremor (`hand._wobble`, `hand.stroke`):**
When a human draws small details on a phone, they zoom in; when they draw a large body silhouette, they zoom out. `hand.stroke` and `hand._wobble` model this directly from the shape's bounding extent (`extent`) and perimeter (`total_len`):
- **Amplitude (`zoom_scale`)**: `jitter * min(2.8, max(0.25, extent / 100.0))` — small elements get sub-pixel drift; large bodies get organic hand drift.
- **Wavelength (`lam_base`)**: `max(45.0, min(260.0, total_len * 0.55))` (2 sine waves in `0.75..1.45 × lam_base`). Scaling wavelength with perimeter ensures closed rings/circles get a gentle 1–2 lobe hand-drawn ovalness rather than a 4–5 lobe wavy potato, and keeps concentric rings (such as glowing halos) roughly parallel in thickness.
- **Sample tremor (`sigma`)**: `min(0.22, 0.14 * (extent / 130.0)) * min(1.5, jitter)`.

**Pre-insetting shapes for `brush_svg` perimeter expansion (`_inset_for_brush`):**
`brush_svg` stamps a compact polygon (`_stamp` adds `+1.5 px`) and then strokes its exterior boundary with a round brush of diameter `size = 14.0` (for `short >= 35`) or `size = max(6.0, short * 0.4)` (for `short < 35`). Because SVG strokes are centered on the path, the stroke adds **`+size / 2` (`+7 px` radius / `+14 px` diameter)** *outside* every polygon!
- On a small shape like an `r = 16` lure bulb (`<circle r="16" stroke-width="6">` in SVG, where the inner fill radius is `13 px` and outer black rim is `19 px`), passing `disc(16)` and `rim = 7` directly to `brush_svg` expands the yellow core out to `r = 22.4 px` (nearly **2× wider** in radius and **3× larger** in area) and the black outline out to `r = 30 px`, swallowing surrounding rings.
- When porting a source SVG 1:1 into `parts()`, pre-inset compact polygons by half their brush width (`_inset_for_brush(geom)`) before `brush_svg` strokes them (guarding elongated shapes with `long_len > short * 1.9` so they do not drop below `WIDE = 36` and flip into single limb strokes):

```python
def _inset_for_brush(geom: Polygon) -> Polygon:
    rect = geom.minimum_rotated_rectangle
    corners = list(rect.exterior.coords)[:4]
    edges = [math.dist(corners[i], corners[(i + 1) % 4]) for i in range(4)]
    short, long_len = min(edges), max(edges)
    if short < 20 or (long_len > short * 1.9 and short < 60):
        return geom
    target_short = max(14.5, short - 12.0 if short >= 48 else short / 1.38)
    inset = max(0.0, (short - target_short) / 2.0)
    shrunk = geom.buffer(-inset, join_style="round")
    if shrunk.is_empty or shrunk.geom_type != "Polygon" or shrunk.area < 35:
        return geom
    return shrunk
```

**Closed rings in `details()` vs. `disc()` in `parts()`:**
Never draw a small filled bulb or ring in `details(hand)` using `stroke(hand, ring, ..., closed=True)`. `hand.stroke` drops all samples after the first until the finger travels `SLOP = 12 px` from the start point, which clips a flat chord across one side of a small circle. Put circles and bulbs in `parts()` as `disc()` (with `rimmed()`).

## Why not a tracing library

Potrace, vtracer, and autotrace return Bezier contours. `brush_svg` needs flat-colour shapely polygons and reads only the exterior: a limb uses the long axis of the minimum rotated rectangle, and a compact part uses the ring. The shipped SVG is rebuilt by `svg_export` from the stroke log, so no tracer path reaches the file.

None of them do the colour policy above: merge across black ink, use the white sentinel, drop `#2C2C2B`-style outlines, and drop blobs under 40 px and loops under area 30. Potrace is one bit per pass, so it would only replace `boundary_loops`. For speed, `cv2.findContours` on each colour mask replaces that same step without Beziers.

Tracing a soft or photographic raster fails either way, because quantization makes a band per shade. Draw that kind of picture from shapes (`out/storypic`).

## Hand-drawn item (`itemkit.py`, `flat.py draw`)

Nothing to trace (a mug, a hat, a new creature): the picture starts as flat
parts. `tools/bonepaper_gen/itemkit.py` holds the whole pipeline, so an item
script is data plus three functions and no boilerplate. One command, about 1 s:

```
.venv/bin/python flat.py draw out/beer_mug/build.py
```

The script exposes `NAME`, `W`, `H` (page px, no PAD), `JOINT` (where an edge
attaches, page px), `EDGE` (bone length in page px, along +x), `parts()`, and
optionally `underlay(hand)` and `details(hand)`. `draw` lints, brushes, rasterizes
the uncropped padded canvas at 4×, and packs `@:<NAME>`.

| Piece | Rule |
|-------|------|
| `parts()` | List of `(color, geom)` or `(color, geom, "limb"\|"compact")` in page px. Build with `poly`, `disc`, `ellipse`, `capsule`, `union`. |
| Outline | `ink_under(parts)` prepends `INK` (`#222222`) silhouettes grown by `RIM = 10`. The part's own stamp and closed stroke cover the middle, leaving a 10 px black ring — the rim a traced sword keeps. Never author the ink part by hand. |
| `expect` | Pass `"compact"` for every part meant to keep an outline. A C or an L fails the elongated test and comes out as a compact outline instead of a stroke, so it cannot be a part. |
| Handles, bows, ropes | `underlay(hand)`: strokes spliced under every part, so their ends vanish behind a neighbour. The mug handle is `stroke(HANDLE, INK, 46)` then `stroke(HANDLE, BEER, 26)`. |
| `details(hand)` | Strokes on top: light edge, shade edge, bubbles, cusps. `stroke(hand, points, color, size)` takes page px and adds PAD itself. |
| Minimum feature | Still 2× the brush: ≥ 22 px wide, ≥ 20 px clear inside a part you tap, a ring needs radius ≥ 8 px to get 12 px from its start. |
| Colours | Outline and fill must sit well over 0.06 OKLab apart, or one fill tap runs through both. |
| Source of truth | When the same art also runs through `ink.py svg` or any other renderer, one hand-authored SVG owns geometry, colours, and page size. `build.py` ports its coordinates 1:1 — no redesign, no simplification. Deviate only when the user says so. |

Joint and packing match the traced route: offset `-((JOINT + PAD) * 4)`, bone
`bm_1_state_0.png`, `meta.txt` scale `0.25`, unit name `@:<NAME>`, one edge point
at `x = EDGE * 4`. `pack()` writes it; do not rebuild the zip by hand.

For a hand-built **page** (a background, `out/red_square`), the same part list
goes through `brush()`, then `page_svg(scene, paper)`. The paper is a `<rect>`,
never a part: a full-page shape trips the 85% leak check.

Shipped this way: `out/beer_mug`, `out/shotgun`, `out/car`, `out/truck`,
`out/corvette` — each a declarative `build.py` of 60–75 lines plus one `draw`
run. `out/corvette/build.py` is the worked example for a curvy vehicle.

### Vehicle recipe

Learned over car, truck, and corvette:

- **One body silhouette**, roof and cabin included. A separate cabin polygon
  (a low quad on a long body) fails `expected compact`: its rotated rectangle
  reads as a limb. Merge it into the body and let the windows carry the shape.
- **Paint back to front** (stock, action, barrels, forend on the shotgun): each
  part's ink rim becomes the seam against the part in front of it, so no seam
  lines are drawn by hand between parts.
- **Wheels** are an ink `disc` with a hub `disc` painted after the body, so
  they read as filled arches. Hub spokes are ink strokes in `details()`.
- **Windows and glass** are separate compact parts and must reach short ≥ 42
  (corvette's windshield took three widening passes: 15 → 19 → 26).

### Two failure modes lint does not catch

1. **`expected compact` on a shallow part.** A part whose rotated-rect short
   side lands under 42 is classed as a limb; if it was declared `"compact"`
   the run stops. Fix the geometry: widen the short side past 42, shrink the
   long side, or merge the part into a neighbour. Thinning the *expect* away
   only turns it into one fat stroke.
2. **`hand: stroke shorter than slop` at render time.** Every stroke must get
   12 px from its start along its own path. A 10 px lamp tick or a 13 px pipe
   clamp survives the lint and dies in the hand. Stretch the tick (13 → 14 px
   worked), never thin it.

The exception reports only coordinates, not which call died. To find it, patch
and count:

```python
orig = Hand.stroke
count = [0]
def patched(self, pieces, color, closed=False, jitter=1.0, size=None):
    try:
        orig(self, pieces, color, closed, jitter, size)
        count[0] += 1
    except SystemExit:
        print(f"stroke #{count[0]} FAILED: {color} size={size}")
        raise
Hand.stroke = patched
```

**Name shadowing.** A module-level geometry list that reuses an imported
colour constant's name (corvette's `GLASS = [(...)]` over the colour `GLASS`)
crashes with `TypeError: int() can't convert non-string` deep in
`svg_export.oklab`, far from the cause. Name geometry `WIN`, `BODY`, `TYRES`,
never like a colour.

What `stroke()` does, in order:

1. Loop run-on (`closed=True`): the path continues past its start by 4–14% of its length, so a later fill holds.
2. Zoom-proportional wobble (`_wobble`): two sine waves, wavelength `0.75–1.45 × clamp(0.55 × total_len, 45, 260)` px, amplitude `0.3–0.65 × jitter × clamp(extent / 100, 0.25, 2.8)`.
3. Timing (`_sample`): base speed 500–900 px/s, scaled by `(length / 250)^0.2` and clamped to 0.75–1.1. Tight curves slow the finger. Each corner-delimited piece (`> 28°` turn) lasts at least 0.08 s; smooth arcs stay in one continuous piece. Samples are 60 Hz with zoom-scaled tremor `σ = min(0.22, 0.14 × extent / 130) × min(1.5, jitter)`.
4. Start threshold: the first sample plus every sample from the first one ≥ 12 px away. A stroke that never gets 12 px from its start raises `SystemExit`.
5. Same seed and same scene give the same log.

`hand.fill(at, color, wander=3)` jitters the tap ±3 px. `wander=0` stays on a thin colour that jitter would step off.

## Joint and 4× pixels

Rasterize the full padded canvas with `rsvg-convert` at 4×. Do not crop to the alpha box. `bluehairsvg` cropped each bone. `flat.py item` does not. Cropping moves the joint, and two frames cropped apart will not share one.

```text
joint in the source bitmap = (-old_x_offset, -old_y_offset)
new offset                 = -((joint + 40) * 4)
```

The sword's old offset is `-13, -13`. The joint sits at `(13, 13)`. The new offset is `-((13 + 40) * 4) = -212, -212`.

Write the offset with a normal f-string:

```python
f'x_offset="{xo:.4f}" y_offset="{yo:.4f}"'
```

An rf-string that ends in `\"` stores the backslash. `y_offset="-459\""` does not load.

Multiply every `<point x y>` by 4. `meta.txt` `scale` becomes the old scale divided by 4. A missing scale counts as 1, so a pack item lands at `0.25`. The camera stickman and the hand were `0.5`, so they land at `0.125`.

Keep `weight`, `flipped`, `start`, `end`, and `state`. The pistol's flipped edge is a second bitmap (`pistol_flip.png`) and the tag is split across lines, so the rewrite has to be `re.DOTALL` through `/>`. One converted PNG per bitmap. Each edge gets an offset from its own old offset.

A 1× picture stretched on the phone turns a one-pixel antialiased edge into a staircase. Keep the 4× pixels.

## A rig with several bones (`robot_dog`)

`flat.py draw` packs one bone. An articulated item — a quadruped, a crab, anything whose parts rotate independently — needs one bitmap per edge in one `.ati`. `out/robot_dog_flat/assemble.py` in stickman2 is the worked example. It brushes each bone from the same `BONES` table `draw` reads, so the flat preview and the rig cannot drift.

**Brush each bone on its own canvas — never merge a multi-bone rig into one `brush()` call.** In `itemkit`, `details(hand)` appends strokes on top of *every* shape in `parts()`. If a background bone (a tail behind the pelvis, a far limb) and a foreground bone (torso, near leg) are combined into one `parts()` + `details()` pass, detail strokes on the background bone (such as a white tail-tip patch) paint on top of the foreground torso/leg and its black `ink_under` rim. Even within a single bone, any detail that belongs to an occluded sub-part must be clipped against or drawn before the occluding part, or built by compositing per-bone bitmaps in `weight` order.

**Brush each bone once, from the parts table.** Do not point `flat.py item` at a rig whose bitmaps already carry outlines. `item` re-traces every region and adds its own 14 px stroke plus the 10 px `ink_under` rim on top of what is already there. A rig built from vector SVG has crisp `<path stroke>` edges, so the result carries two rims and merged shades. On the device that reads as the art being "drawn twice", because it was. Feed `item` an unbrushed bitmap or nothing at all.

**Rotate in the SVG before `rsvg-convert`, never with `PIL.Image.rotate(BICUBIC)` after rasterizing.** Rasterizing at 4× first and then rotating the bitmap with `BICUBIC` sprays thousands of intermediate anti-aliased RGBA shades across every flat edge (anglerfish body went from 1,370 to 7,123 unique colours and doubled in PNG byte size: `312 KB` vs `178 KB`). Worse, rotating in SVG and rotating in PIL have opposite sign conventions and different coordinate spaces (`itemkit` draws in padded SVG space where a page point `p` sits at `p + PAD`). Put `<g transform="rotate(-theta piv_x piv_y)">` inside the SVG around `piv = (start_x + PAD, start_y + PAD)` with an expanded `viewBox` margin (`margin_u = 100`) so nothing near the page edge clips, then call `flat.rasterize`:

```python
theta_deg = math.degrees(math.atan2(ey - sy, ex - sx))
piv_x, piv_y = sx + PAD, sy + PAD
margin_u = 100
cw, ch = drawing.canvas
tot_w, tot_h = cw + 2 * margin_u, ch + 2 * margin_u
svg = drawing.scene.svg(False)
svg = svg.replace(f'width="{cw}" height="{ch}"', f'width="{tot_w * SAMPLE}" height="{tot_h * SAMPLE}"', 1)
svg = svg.replace(
    f'viewBox="0 0 {cw} {ch}"',
    f'viewBox="{-margin_u} {-margin_u} {tot_w} {tot_h}" shape-rendering="geometricPrecision">'
    f'<g transform="rotate({-theta_deg:.6f} {piv_x:.4f} {piv_y:.4f})">',
    1,
)
svg = svg.replace("</svg>", "</g></svg>", 1)
rot = flat.rasterize(svg, tot_w * SAMPLE, tot_h * SAMPLE)
pivot_px = ((piv_x + margin_u) * SAMPLE, (piv_y + margin_u) * SAMPLE)
```

Leave `PAD` out of `piv_x`/`piv_y` (or double-count it after stripping `PAD`) and the rotation centre sits 160 px from where `x_offset`/`y_offset` pin the bitmap. The art moves, `model.xml` does not, and it looks like the skeleton is misplaced rather than the pictures.

**Union the crop box across all states of a multi-state bone, and size `poster.png` to 480×480.**
- If a bone has multiple states (`bm_<id>_state_0.png`, `bm_<id>_state_1.png`), compute the bounding box union across all states of that bone before cropping so every state shares the exact same bitmap dimensions and `(x_offset, y_offset)`.
- Never dump the unscaled 4× composite (`1816×1222`, `467 KB`) into `poster.png`. Fit the cropped rest-pose composite into a `480×480` square (`~88%` fit, transparent background, matching `SceneThumbRenderer.itemPosterSize` / `doc/item_upscale.md`) and `196×196` for `thumb.png`, saving all PNGs with `optimize=True`.

Offsets then follow the single-bone rule, measured from the bone start:

```text
x_offset = crop_left - pivot_x
y_offset = crop_top  - pivot_y
```

Multiply every `<point>` by 4 and set `meta.txt` `scale` to `0.25`, exactly as for one bone. Points, offsets, and the bitmap all share 4× units; `meta.scale` is the only page conversion.

**Bones with no picture** (connectors such as `pelvis → hip`) get a point pair in `model.xml` and no `<edgeAsset>`. `pack.py` already asserts that. Reuse its `POINTS` and `EDGES` rather than restating the skeleton, or the vector and flat rigs drift apart.

## Verifying a rig lands where the source says

A rest-pose composite proves nothing if the same variable feeds both the paste point and the rotation centre — the error cancels and a broken rig looks perfect. This happened: `rest_pose.png` and the first `verify()` both passed at the exact moment the deployed `.ati` had every bone 160 px off.

Derive the two independently. The paste point comes from `model.xml`; the rotation centre is whatever the bitmap was built around. Then check against a render that knows nothing about your offsets — `rsvg-convert` of the source SVG at 4× — and compare **alpha masks by IoU**, not a pixel diff. The brush is fatter than a hairline vector stroke, so a *correct* render still differs on 65% of inked pixels; IoU tolerates that but collapses on a real shift.

```python
a = got.getchannel("A").point(lambda v: 255 if v > 60 else 0)
b = want.getchannel("A").point(lambda v: 255 if v > 60 else 0)
iou = shared / union        # robot_dog: 0.606 correct, 0.317 with the PAD pivot bug
```

Prove the check can fail before trusting it: reintroduce the bug, confirm it trips, then put the fix back. A threshold nobody has ever seen fail is decoration.

**A sub-`SLOP` margin is not a margin.** The floor is 12 px along the stroke's own path, and the wobble is stochastic, so sitting at the threshold fails intermittently rather than never. A 12 px dash died, the same dash at 18 px held; `r = 6` discs died, `r = 8` held. Author above the floor, not on it.

## Scene scale

Once a unit is placed, playback draws `bitmap * unit.scale`. `meta.txt` scale is only the rest pose of a newly dropped item. Dividing the meta scale and leaving the scene scale paints the part four times too big.

Divide `scale` on the scene `<unit>` whose name is one of the redrawn items, including a `#1` / `#2` suffix. Then rename the pack prefix.

```text
newstickman:sword      →  @:sword          1.0        →  0.25
newstickman:bullet#1   →  @:bullet#1
@:Чёрный_СтикМан#1     stays that name     0.5        →  0.125
@:item_1477936548      stays that name     1.8505772  →  0.4626443
common:sign            stays that name     1.0        stays 1.0
```

`common:sign` is `type="bubble"`. No bitmap. Do not trace it and do not divide its scale.

Pack items are not embedded in the `.ats`. After the rename the scene looks up `@:sword`, so `sword.ati` has to sit at the archive root and in customs. Items that were already `@:` keep their filenames. Attachments such as `@:Чёрный_СтикМан#1&amp;7` resolve through `removeNumber`, which strips `#`.

Leave `camera=`, the thumbs, and `metadata.txt`. Leave the background unless asked. Do not add boil frames unless asked. Every boil frame uses the same uncropped canvas and the same offset.

When those frames are written into an `.ati`, name them `bm_<id>_state_<n>.png` with one `<id>` for the bone. `<n>` matches `<edgeAsset state>`. Android (`Utils.BM_NAME_PATTERN`, `bm_(\\d+)_state_(\\d+).png`) reads the bone id and the frame from that name and does not read `state` on the tag. iOS playback still reads the attribute. iOS `galleryBones` groups the same pattern and shows the lowest state. A name that does not match, such as `sun_0.png`, is its own bone.

## Scene-authoring rules

1. Anything you fill must be drawn with `closed=True`. Otherwise the fill leaks through the gap.
2. Minimum feature size is about 2× the brush (≥ 22–28 px at size 14). Castle battlements 13 px wide came out as blobs; 22 px worked.
3. The inside of a shape you will tap must be clearly wider than the brush. Aim for at least 20 px clear inside, and put the tap at least `size/2 + 3` px from any line (the tap jitters ±3 px).
4. Count the colours already inside an outline, and tap each one. A fill recolours only the tapped colour. `brush_svg` does this after a closed outline. A bone on empty paper is still one tap. A window drawn across two greys gets two. The other way is to fill the shape before those colours exist.
5. A line dividing a same-coloured shape must cross the whole outline band: reach radius + `size/2` + a few px past the edge. Otherwise a recolour runs along the outline around the line's end.
6. A tap on existing paint recolours the connected area of similar colour, bounded by lines of a different colour.
7. Draw order that works: background lines and their fills; each object's outline, then its fill; details as short strokes after the fills; the sky or wall as one final tap.
8. A dot is a short stroke of at least 12 px. Use a dash of 14–18 px, or two crossing strokes for a star.
9. Lines ending on the page edge run 10–12 px past the edge so an edge-bounded fill does not leak around the end.
10. Keep brush 14 and opacity 1 unless there is a reason to change them.
11. Outline and fill colours must differ clearly (well over 0.06 OKLab). A similar-coloured outline is treated as part of the region and the recolour runs through it.
12. Small rings need a radius of at least about 8 px, and short strokes need well over 12 px. Both limits are minimums that the hand's randomness can land under, so author above them: `r = 6` discs failed while `r = 8` worked, and a 12 px dash failed while the same stroke at 18 px held.

`_stamp` order, which is rule 4 for a traced shape: append `buffer(1.5)` of the shape when it is drawn, then the outline (`hand.poly`), then a tap for each colour still showing inside. Do not splice every flat fill to the start of the SVG. Later wall fills cover those early rectangles, and the window tap recolours only the patch it hits.

## Stars

Drawn first, then spliced to the first non-sky layer so they sit behind every other object. Source opacity × 0.4 over the sky. Size from the radius. Slightly different colours. The 12 px minimum turns a 1 px dot into a plus, so draw the plus on purpose. A radius cutoff around 1.5 px keeps a tiny crater from becoming a star.

## SVG fill model

`svg_export.py` replays the log as shapely geometry, bottom to top.

- Stroke: `LineString(points).buffer(size/2) ∩ page`, appended on top.
- Empty-paper fill: the piece of `page − covered` that contains the tap, grown by `FILL_RING = 1.5`, inserted at the bottom.
- Recolour: topmost colour at the tap, joined with layers within `NEIGHBOUR = 0.06` OKLab, appended on top.
- A tap in no piece uses the nearest piece within 1 px, otherwise the script exits.
- Output paths are simplified at 0.25 px. Opacity below 1 becomes `stroke-opacity` or `fill-opacity`.

## Antialiasing

| Renderer | Strokes | Fills | Use |
|----------|---------|-------|-----|
| BonePaper | Antialiased | Empty-paper fills grow under the fringe | Editor only. Not available from `replay.py`. |
| `replay.py` (Pillow) | No antialiasing | Hard flood fill | Leak checks only. A Lanczos shrink of `replay.png` hides the steps. |
| `rsvg-convert` on the editable SVG | Antialiased round caps | Fill polygon under the stroke | The bitmap to ship. |

Ship `rsvg-convert -w <width×sample> -h <height×sample>` of the editable SVG (polylines, not `--flat`). `--flat` turns each stroke into an 8-segment cap.

## Page SVG and pack storage

The brushed drawing is a padded canvas: page plus `PAD` on every side (640×480 → 720×560), with `width`/`height` rewritten to `SAMPLE` times that and `viewBox` of the padded canvas. Cropping for a page SVG replaces the header with:

```xml
width="640" height="480" viewBox="40 40 640 480"
```

Android `SVGParser` reads `path` and `polyline`.

A pack background zip holds `bg.png` (1280×960 for a 640×480 page), `bg.svg` (the cropped drawing), and `thumb.png`. Existing pack thumbs are 90×90 cover crops. `BackgroundStore.thumbSide` for a usermade background is 100.

iOS `BackgroundStore.rasterEntry` returns `bg.png`, then `bg.jpg`, and ignores `bg.svg`. `fittedMove` scales a 1280×960 png onto a 640×480 scene by 0.5.

Android pack load (`BackgroundAsyncCache.loadFromArchive`, `processPackBg`) tries `bg.svg`, then `bg.png`, then `bg.jpg`. Both files can sit in the zip and Android still draws the SVG. A usermade archive is the exception: the SVG is used only when png and jpg are both absent.

iOS chooser folder is one `.atp`. Backgrounds inside it are flat `bgs/<name>.zip`. The folder title is `pack_name` from `translate_en.xml`, otherwise `mHumanName`. `mSysName` must contain a `.` and must equal the archive filename. `BackgroundCatalog` lists every bundle `.atp` that contains `bgs/*.zip`. Hiding an item-less pack from the item chooser is `Manifest.chooserHidden`, separate from the background list.

Day, evening, and night of one layout share one seed (`17 + sum(name) % 80` on the day name) so the brush wobble matches. Evening puts the sun in the horizon band, clipped by the sea drawn later. Night sets the sun to none and draws no moon.

## Backgrounds from a picture

Three commands pick by content, all in `tools/bonepaper_gen` with `.venv/bin/python`. Worked examples live only on the working machine under `out/` (git-ignored), not in the repo: `out/redface` (marker face on red), `out/lineflower` (one-line flower on white), `out/whale` (cartoon minus water), `out/busnight` (dark Futurama still). Each is an input picture plus its outputs; recreate them from the rules here.

| Picture | Command | Notes |
|---------|---------|-------|
| Flat-colour regions (bay, meme) | `flat.py bg picture.png` | Region engine, no ink model. See bonepaper-flat SKILL.md |
| Full-colour cartoon with ink over flats | `flat.py bg picture.png --comic` | Ink is stripped, the palette is cut, the ink is redrawn as centre lines |
| Line art: strokes on one paper colour | `ink.py sketch picture.png` | Centre-line route (`out/redface`, `out/lineflower`) |

Line art that also has solid areas (hair, brows, pupils) needs no extra flag: `ink.py sketch` splits the ink by width automatically, so wide ink becomes a filled region and thin ink stays a stroke (`out/glasses`). `--auto-tint` is only about colour — it washes the enclosed pockets.

The older per-picture entry point `lineart.line_art_bg` is still in `lineart.py`, and `ink.py` imports its helpers (`close_breaks`, `compare`), but `ink.py sketch` replaced it as the route to run. Do not write a new `build.py` for a picture.

`regions()` is never the route for curvy line art: every stroke blob is a limb brushed along its rotated-rect axis, so wiggly strokes come out as disconnected straight sausages.

### Centre-line route (`lineart.py`)

`line_art_bg(NAME, SRC, PAPER, ...)`. The per-picture script is data: `PAPER(arr)` is the ink test; optional `FADE=(fade_test, max_walk)` extends path ends through a fade band; knobs `CONTACT=5`, `COS_MIN=0.65`, `MIN_BLOB=40`, `MAX_SIZE=8`. The engine closes 1 px mask breaks (Max3→Min3), skeletonizes (Zhang-Suen), splits paths at tips and junctions, glues split ends, and draws one `hand.curve` per chain over a paper rect. `lineart.compare(src, out)` writes the review stack: fit_page'd source over `bg.png`, both 640×480.

| Fact | Detail |
|------|--------|
| Ink test is per-picture data | Luma cannot separate black from mid-luma paper: red `rgb(169,1,0)` has luma 51, inside the ink band; redface uses chroma `R − max(G,B) < 80`. White paper uses `default_paper`. |
| `default_paper` delta | 60 is the JPEG-safe default. Thin clean PNG strokes lose their antialiased edge under it and lines break: delta 35 fixed the flower (43 → 10 lone ends). Lower starts catching shading noise. |
| Bridge gates | Endpoints ≤ 2.5 px apart merge unconditionally (`TOUCH`): at junctions the 4-point direction window is meaningless, and a visible "gap" is usually two strokes stopping 1 px short. Farther pairs need ≥ 0.65 cosine on both sides. A 14 px gate at cosine 0.25 chains eye → brow → hair into one line across the face: closeness is not continuity. |
| Faded marker strokes | The mask ends where the fade begins while the visible line runs on. Extending the whole mask fattens every stroke and welds parallel strands (redface: +5350 px, mush everywhere). `FADE` walks each raw-skeleton END outward through the fade band instead (28 px total), aborting on direction change: ends move, strokes never widen. |
| Coverage metrics lie | "Fraction of the visible line within 6 px of a centre-line" went 0.9949 → 0.9997 while the picture got worse: the metric sees presence, not extra strokes or welds. Score candidate fixes on the rendered `bg.png` itself (zoomed crops of it), never on a derived score alone. |

### Hybrid: solid areas plus strokes (glasses)

A picture can be both: filled hair, thick brow wedges and pupils AND thin face/glasses strokes. Neither route alone works — the centre-line trace scribbles a solid area into a parallel-line lattice; the region trace brushes thin strokes as disconnected sausages. Split by EROSION DEPTH (how many 3×3 erosions a pixel survives = local half-width), not by a pass/fail erosion bar: `depth >= 7` is a region core, grown back `MaxFilter(5)`, everything else stroke. What the glasses run got wrong first, in order:

| Wrong attempt | Symptom | Rule |
|---|---|---|
| Pass/fail erosion `MinFilter(11)` (bar 5 px) | brows, half-width ~5, classified as regions → fill + fat outline blobs | the bar must exceed the THICKEST stroke's half-width, and line art thickness varies 2–13 px: one bar cannot pass/fail it. Depth sorts continuously instead. |
| Region grow `MaxFilter(21)` (+10 px) | pupils (25 px) swelled to ~45 px, "huge and outside the eyes" | grow recovers only the antialias fringe: +2 px (`MaxFilter(5)`). The core already came from depth, it needs no swelling. |
| Fixed 14 px region outline | a 25 px pupil read as ~39 px | outline is a wobble trim, not a fatten: `0.15 × short side`, floor 3. Only big shapes (short ≥ 70, hair) keep a hefty outline. |
| Stroke width fixed 4.0, or per-blob max | 2 px lashes drawn at 7.3 px (the max of the chain they glued to) | width is `area / run length + 1.0` per SKELETON RUN, clamped 2–8. Chains inherit runs, so split a chain where width jumps ≥ 2 px between consecutive runs. |
| Grow clipped to `& ink` only | (latent) a donut's hole floods when a grown disc bridges the gap | constrain the grow to the seed's own ink island (`tracer.components` label). `& ink` alone does not stop a disc from landing on the FAR side of a hole. |

Verify features against the source with per-element ink budgets or side-by-side ASCII maps of the masks — whole-image metrics hid every one of these defects. `fit_page` RELOCATES pixels (glasses: 507×605 got 150 columns per side, then ×0.793): probe coordinates must be in fitted-page space, not source space, or the probes inspect the wrong pixels and every measurement lies.

### Pale wide-brush hatching for regions and skin (watercolor / marker wash)

Flat vector fills (`_stamp` with solid `<path fill=...>`) look like mechanical sticker cutouts when placed on line art. Replacing solid fills with parallel pale wide-brush strokes gives an organic marker / watercolor wash where paper texture and overlap tones breathe through:

1. **Hatching generator**:
   - Rotate the polygon by an angle (e.g. \(-20^\circ\) for hair, \(+25^\circ\) for skin so contrasting layers slant oppositely).
   - Slice the rotated polygon with horizontal test lines spaced by `spacing` (e.g. 13–16 px).
   - Intersect with the polygon, alternating scanline directions (left-to-right, right-to-left) to mimic natural continuous hand shading.
   - Rotate back to canvas space.
2. **Sub-SLOP segment guard**:
   - Every hatch line fragment must satisfy `part.length >= shape_lint.SLOP + 1` (≥ 13 px). Slicing concave shapes or jagged hair tips produces tiny corner slivers (3–6 px) that fatally abort the hand runner (`stroke shorter than slop`).
3. **Brush & Opacity**:
   - Broad brush: `size = 18..22` px.
   - Low opacity: `hand.opacity = 0.30..0.45`, `jitter = 0.5..0.6`. Multiple passes build up translucent marker saturation at overlaps while single passes let paper show through.
4. **Order of layers**:
   - Pale washes (skin, large tints) go **first** (underneath), followed by dark hatched regions (hair), followed by linework / centre-line strokes. Facial features (eyes, lashes, brows, wrinkles) and glasses rims stay crisp on top.
5. **Silhouette enclosure for unclosed line art (skin/face)**:
   - Line art rarely has a closed polygon around skin: the jaw/neck/collar is open at the bottom, and hairline/ears have stroke breaks.
   - Bridge specific open gaps with synthetic line segments on an ink mask copy (e.g. jaw-to-chin bridge and collar bottom).
   - Invert outside flood-fill to get the enclosed silhouette.
   - Subtract the hair mask trimmed to `MaxFilter(3)` (not `MaxFilter(7)`, which bites into the upper forehead) and clamp to the actual hairline (`y >= 50`, not arbitrary brow cutoffs like `y >= 150` which leaves the forehead white).

### Removing an object from a `--comic` build (whale)

Wave stripes shared exact palette colours with the whale body (`(103,198,252)` spans both), so no colour test inside a bounding box separates them. What separates them is topology: flood the page borders through non-ink pixels; every blue or pink pixel reachable from outside is water. Erase dark pixels per COMPONENT, never per pixel — the whale outline touches both its interior and the water, so per-pixel rules bite slits into it, and a bitten shape dies later as `FATAL loop never gets 12 px` (a 107 px crescent). Keep a component that borders the interior; drop one that only borders water. Water pockets erased from between belly plates leave notches: close the silhouette (Max31→Min31) and repaint each closed-in notch with its surrounding colour, iterating — one close only seals a gulf's mouth, each repainted ring lets the next close reach deeper. Lines whose fills vanished become ink-on-white and the caption rule drops them by itself: whiten the fills before `ink_strokes` runs.

### Dark stills (busnight)

A dark animation frame fails three ways, all rules from the busnight run (local-only under `out/`):

1. Key colours sit below the tracer's floor (`peak ≥ 110`; gray needs `peak ≥ 70`). Gamma-lift the source: `(v/255)^g × 255`. The lift must clear the floor for the PAD band too — `fit_page` pads with the darkest edge shade, and g = 0.55 left it at peak 104, so nothing touched the top edge and the run stopped at "no shape reaches three page edges". g = 0.45 worked.
2. Letterbox bars are player chrome, not content: trim near-black full-height/width strips before lifting. Guard the trim: the kept box must stay ≥ half the frame.
3. Shading gradients quantize into tiny rings (area < 250, fitting a 24 px box) that fatally fail the 12 px loop test and the brush cannot draw. Drop them loudly in the build script.

`--comic` cannot run on a dark still: its ink test (luma < 90 or local contrast) reads the whole night as ink, and 64 grow steps cannot fill it.

### Canvas contract and verification

A page build must `fit_page` to 640×480 before `mark_page`/`regions`. `page_svg` writes a PAGE viewBox, so shapes traced from a different canvas make an SVG that crops and rescales the scene — busnight shipped cropped before the guards existed. `flat.checked(..., page=True)` (used by `cmd_bg`), `lineart.line_art_bg`, and the uniform-render check in both engines now fail loudly. Verify the shipped artifact (`bg.png` at 1280×960), never a compare image alone: `lineart.compare` fit-pages both panels, which normalized away exactly this defect once.

A stale extracted folder (`<zip name>/` beside the zip, from Archive Utility) masquerades as "the build is old" — the IDE happily keeps showing it. Check mtimes and zip-vs-disk sha before debugging.

## Where a finished scene goes

`at_elements/demo/` is bundled on the next build. `DemoSeeder` copies bundle demos once, so an install that already ran will not see a new file. Copy the `.ats` into Application Support `at_elements/saved/` and each `.ati` into `at_elements/customs/` with one `devicectl` file copy per file (`flat.deploy(device, source, dest)`). Do not pass `--remove-existing-content`. A directory copy with that flag hands the folder to root. Do not build unless asked.

**In-memory caching on device when overwriting `.ati` files via `devicectl`:**
- `UnitAssets.loadItemFromArchive(..., forceReload: false)` skips decoding if `hasAssetsFor(unitName:)` is already true in the active scene, and `ThumbCache` keeps decoded chooser thumbnails until `.customItemsDidChange` fires. Overwriting a file in `customs/` via `devicectl` does not fire in-app notifications; force-close and relaunch the app on the device (or run `xcrun devicectl device process launch --terminate-existing`) so the new `.ati` bitmaps are loaded from disk.
- Also watch out for unzipped directories (`out/<dir>/<name>/`) sitting next to `<name>.ati` in the workspace — refresh or remove them whenever repacking so inspecting local files never shows stale bitmaps.

A drawn background the app saves itself is `Library/Application Support/at_elements/bgs/<millis>.zip`, chooser name `usermade:<millis>`, entries `bg.png` and `thumb.png`.
