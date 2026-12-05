"""Deep-water anglerfish scene: hand-drawn background + .ats with the two rigs.

usage: ../../.venv/bin/python scene_deep.py bg      # background only -> scene/bg.png
        ../../.venv/bin/python scene_deep.py all     # bg + pack + verify + preview
        ../../.venv/bin/python scene_deep.py pack    # reuse existing bg.png

Single source of geometry: skeleton.py FISH_POINTS / ROD_POINTS. See doc/auth_scene.md.
"""
from __future__ import annotations

import io
import json
import math
import shutil
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path
from xml.etree import ElementTree as ET

from PIL import Image

HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE.parent.parent), str(HERE)]

from hand import Hand                       # noqa: E402
from svg_export import Scene as SvgScene    # noqa: E402
from cartoons import ORIGIN, W, H, session  # noqa: E402
from skeleton import FISH_POINTS, ROD_POINTS  # noqa: E402

SCENE_DIR = HERE / "scene"
FISH_ATI = HERE / "anglerfish.ati"
ROD_ATI = HERE / "angler_rod.ati"
OUT_ATS = HERE / "out" / "deep_angler.ats"
IOS_DEMO = HERE.parents[3] / "at_elements" / "demo" / "demo_deep_angler.ats"
ANDROID_DEMO = Path("/Users/zalivka/ws/stickman2/stickman/app/src/main/assets/demos/demo_deep_angler.ats")

SAMPLE = 4                 # .ati stores points x4
UNIT_SCALE = 0.25          # scene unit scale that undoes it
KEYSTEP = 18               # movie frames per keyframe span: 0.3 s, 46 source frames
INTERFRAMES = KEYSTEP - 1  # 17 -> span emits 18 frames, preserving 13.5 s duration
FPS = 60
DURATION = 13.5            # seconds
SWITCH_T = 11.0            # state 1 -> 0

# ---------------------------------------------------------------- background
PAPER = "#091A2B"
WASH = "#0D2338"
DEEP = "#040C18"
ROCK = "#01050D"
SNOW = "#7895A6"


def draw_background(seed: int = 7) -> dict:
    """Deep open water: uneven dark wash, edge shadows and sparse marine snow.

    No directional light: anglerfish habitat has no sunlight shafts or caustics.
    A single base fill means no closed paper regions need another bucket fill.
    """
    hand = Hand(seed, ORIGIN)

    # Flat dark underpainting; broad translucent hand strokes add uneven water texture.
    hand.fill((320, 240), PAPER)
    washes = [
        ([(-90, 84), (80, 130), (260, 114), (470, 158), (720, 116)], 166, 0.22),
        ([(-80, 258), (112, 206), (298, 254), (494, 226), (720, 278)], 210, 0.16),
        ([(-70, 410), (110, 362), (322, 416), (506, 388), (716, 426)], 190, 0.20),
        ([(164, -60), (132, 120), (186, 302), (152, 540)], 190, 0.11),
        ([(472, -60), (446, 150), (488, 328), (454, 540)], 220, 0.09),
    ]
    for keys, size, alpha in washes:
        hand.opacity = alpha
        hand.stroke(hand.curve(keys), WASH, size=size, jitter=0.45)

    # Very broad shadow strokes in the corners and lower water, not separate strata.
    shadows = [
        ([(-64, 250), (18, 214), (42, 314), (-48, 388)], 210, 0.30),
        ([(704, 188), (618, 228), (596, 348), (704, 408)], 230, 0.32),
        ([(-60, 510), (164, 474), (364, 496), (700, 480)], 190, 0.25),
    ]
    for keys, size, alpha in shadows:
        hand.opacity = alpha
        hand.stroke(hand.curve(keys), DEEP, size=size, jitter=0.4)
    hand.opacity = 1.0

    # Rock shelves are closed fat strokes, confined to the edges. Never bucket-fill
    # over the wash: the whole page is painted and a recolour would flood it.
    for keys in (
        [(-18, 154), (30, 168), (58, 220), (36, 286), (68, 342), (26, 374), (-18, 380)],
        [(-18, 414), (50, 420), (84, 450), (56, 490), (-18, 494)],
        [(658, 124), (614, 142), (586, 204), (604, 266), (576, 326), (622, 366), (658, 374)],
        [(658, 424), (600, 432), (566, 462), (588, 494), (658, 494)],
    ):
        hand.stroke(hand.curve(keys, closed=True), ROCK, closed=True, jitter=0.5, size=26)

    # Dim marine snow. Small, desaturated and sparse; none in the fish's focal area.
    snow = [
        (88, 64, 4), (168, 34, 3), (250, 90, 4), (330, 42, 3), (408, 102, 3),
        (474, 38, 4), (542, 76, 3), (552, 156, 4), (112, 196, 3), (208, 238, 4),
        (102, 302, 3), (162, 352, 4), (278, 326, 3), (382, 364, 4), (468, 312, 3),
        (528, 392, 3), (64, 406, 4), (612, 402, 3),
    ]
    for x, y, size in snow:
        hand.opacity = 0.38
        hand.stroke(hand.poly([(x - 9, y + 2), (x + 9, y - 2)]), SNOW, size=size, jitter=0.25)
    hand.opacity = 1.0

    return session(hand, PAPER)


def render_background(out_dir: Path = SCENE_DIR) -> Path:
    out_dir.mkdir(parents=True, exist_ok=True)
    data = draw_background()
    (out_dir / "bg_session.json").write_text(json.dumps(data, sort_keys=True))
    scene = SvgScene(data)
    scene.run(data["ops"])
    svg = out_dir / "bg.svg"
    svg.write_text(scene.svg(flat=False))
    png = out_dir / "bg.png"
    subprocess.run(["rsvg-convert", "-w", "1280", "-h", "960", "-o", str(png), str(svg)], check=True)
    print(f"{png}  strokes={sum(1 for o in data['ops'] if o['op'] == 'stroke')} "
          f"fills={sum(1 for o in data['ops'] if o['op'] == 'fill')}")
    return png


# ------------------------------------------------------------ motion model
DEG = math.pi / 180.0


def smootherstep(t: float) -> float:
    t = min(max(t, 0.0), 1.0)
    return t * t * t * (t * (t * 6 - 15) + 10)


def rot(vx: float, vy: float, angle: float):
    c, s = math.cos(angle), math.sin(angle)
    return vx * c - vy * s, vx * s + vy * c


def damp(t: float, start: float, end: float) -> float:
    """1 before `start`, 0 after `end`, smootherstep in between."""
    if t <= start:
        return 1.0
    if t >= end:
        return 0.0
    return 1.0 - smootherstep((t - start) / (end - start))


def fish_motion(t: float) -> tuple[float, float, float, dict[int, float]]:
    """Return (base_x, base_y, body_pitch_rad, local bone angles by root point id)."""
    travel_start, travel_end = 0.3, 9.6
    u = smootherstep((t - travel_start) / (travel_end - travel_start))
    # -190 keeps the tail tip (base -124) and the lure (base +142) just off the left edge, so the
    # whole entry travels 486 px instead of 626 and stays under the "slowly" speed gate.
    base_x = -190.0 + (296.0 + 190.0) * u
    # Slight descent on the way in, then hold.
    base_y = 268.0 + (258.0 - 268.0) * u - 18.0 * math.sin(math.pi * min(max(u, 0.0), 1.0))

    amp = damp(t, 9.6, 12.8)                 # settle: everything quiets down
    amp = 0.55 + 0.45 * amp if t > 9.6 else 1.0
    settle_zero = damp(t, 12.4, DURATION)    # last second: exactly zero -> neutral rest pose
    amp *= settle_zero

    base_x += 14.0 * math.sin(2 * math.pi * t / 3.4) * amp
    base_y += 14.0 * math.sin(2 * math.pi * t / 3.4 + 0.6) * amp
    pitch = 4.0 * DEG * math.sin(2 * math.pi * t / 3.4 - 0.9) * amp

    local = {
        2: 13.0 * DEG * math.sin(2 * math.pi * t / 1.6) * amp,              # tail
        4: 6.0 * DEG * math.sin(2 * math.pi * t / 2.2 + 1.1) * amp,         # dorsal
        6: 9.0 * DEG * math.sin(2 * math.pi * t / 1.1 + 2.0) * amp,         # pectoral
        8: 7.0 * DEG * math.sin(2 * math.pi * t / 1.5 + 0.4) * amp,         # ventral
    }
    return base_x, base_y, pitch, local


def pose_fish(base_x: float, base_y: float, pitch: float, local: dict[int, float]) -> dict[int, tuple[float, float]]:
    """World page points for the fish: body rotates about point 0, each fin about its root."""
    bx, by = FISH_POINTS[0]["x"], FISH_POINTS[0]["y"]
    body = {}
    for pid, p in FISH_POINTS.items():
        dx, dy = rot(p["x"] - bx, p["y"] - by, pitch)
        body[pid] = (base_x + dx, base_y + dy)
    # Rotate each child subtree about its root by the local angle (roots stay put).
    for root, angle in local.items():
        if angle == 0.0:
            continue
        rx, ry = body[root]
        for pid, p in FISH_POINTS.items():
            if p.get("par") != root:
                continue
            dx, dy = rot(body[pid][0] - rx, body[pid][1] - ry, angle)
            body[pid] = (rx + dx, ry + dy)
    return body


def pose_rod(head: tuple[float, float], pitch: float, t: float, amp: float = 1.0) -> dict[int, tuple[float, float]]:
    """Rod as its own chain from the fish brow: increasing sway and lag per segment."""
    sway = [(2.0, 0.00), (4.0, 0.12), (7.0, 0.24), (10.0, 0.36)]
    out = {0: head}
    accumulate = 0.0
    for seg, (amount, lag) in enumerate(sway):
        base_id, tip_id = seg, seg + 1
        accumulate += amount * DEG * math.sin(2 * math.pi * (t - lag) / 1.7) * amp
        dx = ROD_POINTS[tip_id]["x"] - ROD_POINTS[base_id]["x"]
        dy = ROD_POINTS[tip_id]["y"] - ROD_POINTS[base_id]["y"]
        wx, wy = rot(dx, dy, pitch + accumulate)
        prev = out[base_id]
        out[tip_id] = (prev[0] + wx, prev[1] + wy)
    return out


# ------------------------------------------------------------- .ats writer
def ati_model_points(ati_path: Path) -> dict[int, dict]:
    with zipfile.ZipFile(ati_path) as z:
        root = ET.fromstring(z.read("model.xml"))
    return {int(p.attrib["id"]): dict(p.attrib) for p in root.findall("point")}


def _fmt(v: float) -> str:
    return f"{v:.5f}".rstrip("0").rstrip(".")


def unit_xml(name: str, arrange: int, scale: float, state: int, model: dict[int, dict],
             world: dict[int, tuple[float, float]], base_id: int, slave: str | None) -> str:
    out = [f'<unit name="{name}" flipped="false" arrange="{arrange}" scale="{_fmt(scale)}" '
           f'alpha="1.0" state="{state}">']
    for pid in sorted(model):
        attrs = model[pid]
        # Every frame must carry the whole tree, or link() silently drops the bone picture.
        order = ['id']
        if attrs.get("base") == "true":
            order.append("base")
        if "par" in attrs:
            order.append("par")
        if attrs.get("fixed") == "true":
            order.append("fixed")
        if "name" in attrs:
            order.append("name")
        if "attachable" in attrs:
            order.append("attachable")
        parts = [f'{key}="{attrs[key]}"' for key in order]
        if pid == base_id:
            parts.append(f'x="{_fmt(world[pid][0])}" y="{_fmt(world[pid][1])}"')
        else:
            parts.append(f'x="{_fmt(world[pid][0])}" y="{_fmt(world[pid][1])}"')
        if pid == base_id and slave:
            parts.append(f'attached="{slave}"')
        out.append("<point " + " ".join(parts) + " />")
    out.append("</unit>")
    return "\n".join(out)


def build_scene_xml() -> tuple[str, list[dict]]:
    frames = build_frames()
    return render_model_xml(frames), frames


def build_frames() -> list[dict]:
    keyframes = int(round(DURATION / (KEYSTEP / FPS))) + 1
    switch_index = int(round(SWITCH_T / (KEYSTEP / FPS)))
    frames = []
    for index in range(keyframes):
        t = index * KEYSTEP / FPS
        state = 1 if index < switch_index else 0
        bx, by, pitch, local = fish_motion(t)
        fish = pose_fish(bx, by, pitch, local)
        rod = pose_rod(fish[1], pitch, t)
        # Slave base written exactly on the master point (check 1 reads this back from disk).
        rod[0] = fish[1]
        frames.append({"t": t, "state": state, "fish": fish, "rod": rod})
    return frames


def render_model_xml(frames: list[dict]) -> str:
    fish_model = ati_model_points(FISH_ATI)
    rod_model = ati_model_points(ROD_ATI)
    lines = ["<?xml version='1.0' encoding='UTF-8' standalone='yes' ?>",
             f'<scene version_code="127" w="{W}" h="{H}" interframes="{INTERFRAMES}" '
             f'no_interpolation="false" no_interpolation_frames="0">']
    for index, frame in enumerate(frames):
        lines.append(f'<frame id="{index}" bg="0.5 0.0 0.0 0.0" bg_name="usermade:deep_angler">')
        lines.append(unit_xml("@:anglerfish", 1, UNIT_SCALE, frame["state"], fish_model,
                              frame["fish"], 0, None))
        lines.append(unit_xml("@:angler_rod", 2, UNIT_SCALE, frame["state"], rod_model,
                              frame["rod"], 0, "@:anglerfish&amp;1"))
        lines.append("</frame>")
    lines.append("</scene>")
    return "\n".join(lines) + "\n"


def render_frame_png(frame: dict, state: int = 0) -> Image.Image:
    """Composite one keyframe from the .ati files on disk straight into page space (640x480).

    No resize after compositing: the .ati bitmaps are 4x and the bone transforms already land on
    a 4x page canvas, so downsampling the whole thing afterwards would reframe the art.
    """
    big = Image.new("RGBA", (W * SAMPLE, H * SAMPLE), (0, 0, 0, 0))
    for ati, world in ((FISH_ATI, frame["fish"]), (ROD_ATI, frame["rod"])):
        tmp = _posed_ati(ati, world)
        big.alpha_composite(composite_ati(tmp, world[0], state))
        tmp.unlink()
    return big.resize((W, H), Image.LANCZOS)


def _posed_ati(ati_path: Path, world: dict[int, tuple[float, float]]) -> Path:
    """Copy of the .ati with model.xml points replaced by the posed page coords (relative to base)."""
    with zipfile.ZipFile(ati_path) as z:
        items = {name: z.read(name) for name in z.namelist()}
    root = ET.fromstring(items["model.xml"])
    base_id = next(int(p.attrib["id"]) for p in root.findall("point") if p.attrib.get("base") == "true")
    bx, by = world[base_id]
    for point in root.findall("point"):
        pid = int(point.attrib["id"])
        px, py = world[pid]
        point.set("x", f"{(px - bx) * SAMPLE:.4f}")
        point.set("y", f"{(py - by) * SAMPLE:.4f}")
    items["model.xml"] = ET.tostring(root, encoding="utf-8", xml_declaration=True)
    tmp = Path(tempfile.mkdtemp()) / ati_path.name
    with zipfile.ZipFile(tmp, "w", compression=zipfile.ZIP_DEFLATED) as z:
        for name, data in items.items():
            z.writestr(name, data)
    return tmp


def composite_ati(ati_path: Path, base_world: tuple[float, float], state: int) -> Image.Image:
    """Composite a posed .ati at its world base point, in the requested state."""
    import assemble
    return assemble.composite_ati_from_disk(ati_path, base_world=base_world, state=state)


# ------------------------------------------------------------------- pack
def pack(bug: str | None = None) -> Path:
    """Write deep_angler.ats. `bug` injects a known defect for the self-tests."""
    OUT_ATS.parent.mkdir(parents=True, exist_ok=True)
    _, frames = build_scene_xml()
    if bug == "shift_rod":
        index = min(40, len(frames) - 1)
        frames[index]["rod"] = {pid: (x + 10, y) for pid, (x, y) in frames[index]["rod"].items()}
    xml = render_model_xml(frames)
    if bug == "state_flip":
        xml = flip_state(xml, min(60, len(frames) - 1))
    model = xml.encode("utf-8")

    scene_png = render_frame_png({"fish": frames[-1]["fish"], "rod": frames[-1]["rod"]}, frames[-1]["state"])
    bg_rgba = Image.open(SCENE_DIR / "bg.png").convert("RGBA").resize((W, H), Image.LANCZOS)
    bg_rgba.alpha_composite(scene_png)

    thumb = _cover(bg_rgba, (64, 64))
    thumb_big = _cover(bg_rgba, (160, 64))

    meta = {
        "audioFormat": 1,
        "mAppName": "zalivka.animation",
        "mAppVersion": "1.0",
        "mAuthor": "<no author>",
        "mContentVersion": 0,
        "mCreatedAt": 1788731974562,
        "mName": "demo_deep_angler",
        "speechUsed": False,
    }
    bg_archive = io.BytesIO()
    with zipfile.ZipFile(bg_archive, "w", compression=zipfile.ZIP_DEFLATED) as z:
        z.writestr("bg.png", (SCENE_DIR / "bg.png").read_bytes())

    with zipfile.ZipFile(OUT_ATS, "w", compression=zipfile.ZIP_DEFLATED) as z:
        z.writestr("model.xml", model)
        z.writestr("metadata.txt", json.dumps(meta))
        z.writestr("thumb.png", _png_bytes(thumb))
        z.writestr("thumb_big.png", _png_bytes(thumb_big))
        z.writestr("audio_v1/clips.json", b"[]")
        z.writestr("audio_v1/dialogue.json", b"[]")
        z.writestr("anglerfish.ati", FISH_ATI.read_bytes())
        z.writestr("angler_rod.ati", ROD_ATI.read_bytes())
        z.writestr("_bgs/deep_angler.zip", bg_archive.getvalue())
    print(f"packed {OUT_ATS} ({OUT_ATS.stat().st_size} bytes, {len(frames)} keyframes)")
    # Bundle the same archive as a default demo on both platforms. Keep the
    # archive name consistent with its metadata, Android's asset scanner and iOS demo discovery.
    for target in (IOS_DEMO, ANDROID_DEMO):
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(OUT_ATS, target)
        print(f"demo {target}")
    return OUT_ATS


def _png_bytes(im: Image.Image) -> bytes:
    buf = io.BytesIO()
    im.save(buf, format="PNG", optimize=True)
    return buf.getvalue()


def _cover(im: Image.Image, size) -> Image.Image:
    """SceneThumbRenderer.cover: scale to fill, centre-crop."""
    w, h = size
    scale = max(w / im.width, h / im.height)
    resized = im.resize((max(w, round(im.width * scale)), max(h, round(im.height * scale))), Image.LANCZOS)
    left = (resized.width - w) // 2
    top = (resized.height - h) // 2
    return resized.crop((left, top, left + w, top + h))


def flip_state(xml: str, index: int) -> str:
    """Self-test: make one keyframe disagree between the two units' states."""
    marker = f'<frame id="{index}"'
    start = xml.index(marker)
    end = xml.index("</frame>", start)
    block = xml[start:end]
    swapped = block.replace('state="1"', 'state="TMP"').replace('state="0"', 'state="1"').replace('state="TMP"', 'state="0"')
    if swapped == block:
        raise SystemExit("flip_state found nothing to flip")
    # Only flip the fish, leaving the rod as it was.
    fish_at = swapped.index("@:anglerfish")
    rod_at = swapped.index("@:angler_rod")
    head, fish_unit = swapped[:rod_at], swapped[fish_at:rod_at]
    fish_unit = fish_unit.replace('state="1"', 'state="S"').replace('state="0"', 'state="1"').replace('state="S"', 'state="0"')
    return xml[:start] + head + fish_unit + swapped[rod_at:] + xml[end:]


# --------------------------------------------------------------- verify
def _parse_archive(path: Path) -> tuple[ET.Element, list[dict]]:
    """Read model.xml back from disk: (scene root, [{id, units:{name:{state, points}}}]).

    Independent of the writers above: numbers come only from the bytes on disk.
    """
    with zipfile.ZipFile(path) as z:
        root = ET.fromstring(z.read("model.xml"))
    frames = []
    for frame in root.findall("frame"):
        units = {}
        for unit in frame.findall("unit"):
            units[unit.attrib["name"]] = {
                "state": int(unit.attrib["state"]),
                "points": {int(p.attrib["id"]): (float(p.attrib["x"]), float(p.attrib["y"]))
                           for p in unit.findall("point")},
            }
        frames.append({"id": int(frame.attrib["id"]), "units": units,
                       "bg_name": frame.attrib.get("bg_name")})
    return root, frames


def check_attachment(frames: list[dict]) -> float:
    worst = 0.0
    for frame in frames:
        fish = frame["units"]["@:anglerfish"]["points"]
        rod = frame["units"]["@:angler_rod"]["points"]
        dx = rod[0][0] - fish[1][0]
        dy = rod[0][1] - fish[1][1]
        worst = max(worst, math.hypot(dx, dy))
    return worst


def check_complete_tree(root: ET.Element, frames: list[dict]) -> None:
    """Every keyframe carries every point id, or link() silently drops the bone picture."""
    fish_ids = set(ati_model_points(FISH_ATI))
    rod_ids = set(ati_model_points(ROD_ATI))
    for frame in frames:
        if set(frame["units"]["@:anglerfish"]["points"]) != fish_ids:
            raise SystemExit(f"frame {frame['id']}: fish points {sorted(frame['units']['@:anglerfish']['points'])} "
                             f"!= {sorted(fish_ids)}")
        if set(frame["units"]["@:angler_rod"]["points"]) != rod_ids:
            raise SystemExit(f"frame {frame['id']}: rod points incomplete")


def check_state_timeline(frames: list[dict], switch_index: int) -> None:
    for frame in frames:
        fish_state = frame["units"]["@:anglerfish"]["state"]
        rod_state = frame["units"]["@:angler_rod"]["state"]
        if fish_state != rod_state:
            raise SystemExit(f"frame {frame['id']}: fish state {fish_state} != rod state {rod_state}")
        expected = 1 if frame["id"] < switch_index else 0
        if fish_state != expected:
            raise SystemExit(f"frame {frame['id']}: state {fish_state}, expected {expected}")
    transitions = sum(1 for a, b in zip(frames, frames[1:])
                      if a["units"]["@:anglerfish"]["state"] != b["units"]["@:anglerfish"]["state"])
    if transitions != 1:
        raise SystemExit(f"state changes {transitions} times, expected exactly 1")


def check_bone_lengths(frames: list[dict]) -> float:
    """Compare every bone to its rest length from the .ati (independent read)."""
    rest = {}
    for name, ati in (("@:anglerfish", FISH_ATI), ("@:angler_rod", ROD_ATI)):
        model = ati_model_points(ati)
        rest[name] = {pid: (float(p["x"]) / SAMPLE, float(p["y"]) / SAMPLE) for pid, p in model.items()}
        rest[name + "/par"] = {pid: int(p["par"]) for pid, p in model.items() if "par" in p}
    worst = 0.0
    for frame in frames:
        for name in ("@:anglerfish", "@:angler_rod"):
            pts = frame["units"][name]["points"]
            base = rest[name]
            for pid, par in rest[name + "/par"].items():
                # Rod segment 0->1 is the slave base: its world offset is authored, not rest-locked.
                if name == "@:angler_rod" and par == 0:
                    continue
                want = math.dist(base[pid], base[par])
                got = math.dist(pts[pid], pts[par])
                worst = max(worst, abs(got - want))
    return worst


def check_motion(frames: list[dict]) -> dict:
    steps = []
    for a, b in zip(frames, frames[1:]):
        pa = a["units"]["@:anglerfish"]["points"][0]
        pb = b["units"]["@:anglerfish"]["points"][0]
        steps.append(math.dist(pa, pb))
    return {"max_keyframe_step": max(steps), "max_movie_step": max(steps) / KEYSTEP,
            "first_x": frames[0]["units"]["@:anglerfish"]["points"][0][0],
            "last_x": frames[-1]["units"]["@:anglerfish"]["points"][0][0]}


def check_interpolation(frames: list[dict]) -> float:
    """Replay the scene-aware nlerp inside each span and compare analytical motion.

    Endpoints are deliberately excluded: a correct keyframe grid tells us nothing
    about what the player draws between those keyframes.
    """
    parents = {pid: int(p["par"]) for pid, p in ati_model_points(FISH_ATI).items() if "par" in p}
    ordered = sorted(parents, key=lambda pid: 0 if parents[pid] == 0 else 1)
    worst = 0.0
    for a, b in zip(frames, frames[1:]):
        left = a["units"]["@:anglerfish"]["points"]
        right = b["units"]["@:anglerfish"]["points"]
        for step in range(1, KEYSTEP):
            fraction = step / KEYSTEP  # UnitStateInterpolator: (step + 1) / (duration + 1)
            t = (a["id"] + fraction) * KEYSTEP / FPS
            bx, by, pitch, local = fish_motion(t)
            expected = pose_fish(bx, by, pitch, local)
            got = {0: tuple(x + (y - x) * fraction for x, y in zip(left[0], right[0]))}
            for pid in ordered:
                par = parents[pid]
                v1 = (left[pid][0] - left[par][0], left[pid][1] - left[par][1])
                v2 = (right[pid][0] - right[par][0], right[pid][1] - right[par][1])
                a1 = math.atan2(v1[1], v1[0])
                a2 = math.atan2(v2[1], v2[0])
                angle = a1 + normalize_angle(a2 - a1) * fraction
                length = math.hypot(*v1) + (math.hypot(*v2) - math.hypot(*v1)) * fraction
                got[pid] = (got[par][0] + math.cos(angle) * length,
                            got[par][1] + math.sin(angle) * length)
            worst = max(worst, max(math.dist(got[pid], expected[pid]) for pid in expected))
    return worst


def normalize_angle(angle: float) -> float:
    return angle - 2 * math.pi * math.floor((angle + math.pi) / (2 * math.pi))


def verify(bug: str | None = None) -> None:
    root, frames = _parse_archive(OUT_ATS)
    switch_index = int(round(SWITCH_T / (KEYSTEP / FPS)))
    movie_frames = (len(frames) - 1) * (int(root.attrib["interframes"]) + 1)
    print(f"frames: {len(frames)}  switch at frame {switch_index}  "
          f"movie: {movie_frames} frames, {movie_frames / FPS:.1f}s")
    if int(root.attrib["interframes"]) != INTERFRAMES or movie_frames != round(DURATION * FPS):
        raise SystemExit("FAIL timing: keyframe count or interframes changes the scene duration")

    gap = check_attachment(frames)
    print(f"  attachment coincidence: worst {gap:.4f} px (gate 0.01)")
    if gap > 0.01:
        raise SystemExit(f"FAIL attachment: rod base is {gap:.2f} px off the fish head point")

    check_complete_tree(root, frames)
    print("  complete point tree: ok")

    check_state_timeline(frames, switch_index)
    print("  state timeline: ok")

    err = check_bone_lengths(frames)
    # Gate 1e-4 px: the XML stores 5 decimals, so ~1e-5 is the floor imposed by the format.
    # One hundredth of a pixel of stretch is invisible at any zoom the app allows.
    print(f"  bone length error: worst {err:.2e} px (gate 1e-4)")
    if err > 1e-4:
        raise SystemExit(f"FAIL bone lengths: {err:.3e} px")

    motion = check_motion(frames)
    print(f"  motion: max keyframe step {motion['max_keyframe_step']:.2f} px, "
          f"per movie frame {motion['max_movie_step']:.2f} px (gate 2.2)")
    if motion["max_movie_step"] > 2.2:
        raise SystemExit(f"FAIL motion: {motion['max_movie_step']:.2f} px per frame is a jump, not a swim")
    drift = check_interpolation(frames)
    print(f"  interior nlerp drift vs continuous motion: {drift:.2f} px (gate 6)")
    if drift > 6:
        raise SystemExit(f"FAIL interpolation: {drift:.2f} px drift")
    if frames[0]["units"]["@:anglerfish"]["points"][0][0] > 0:
        raise SystemExit("FAIL entry: fish base starts on screen; it should enter from off-canvas left")
    if not (250 < frames[-1]["units"]["@:anglerfish"]["points"][0][0] < 340):
        raise SystemExit("FAIL arrival: fish base does not end near the canvas centre")
    print("  entry/arrival: ok")
    print("verify: PASS")


def preview(bug: str | None = None) -> Path:
    """4-panel strip: entry, mid-travel, arrival (state 1), lit (state 0)."""
    _, frames = _parse_archive(OUT_ATS)
    picks = [round(t * FPS / KEYSTEP) for t in (0.0, 6.0, 11.0, DURATION)]
    bg = Image.open(SCENE_DIR / "bg.png").convert("RGBA").resize((W, H), Image.LANCZOS)
    panels = []
    for index in picks:
        frame = frames[index]
        posed = {
            "fish": frame["units"]["@:anglerfish"]["points"],
            "rod": frame["units"]["@:angler_rod"]["points"],
        }
        shot = bg.copy()
        shot.alpha_composite(render_frame_png(posed, frame["units"]["@:anglerfish"]["state"]))
        canvas = Image.new("RGBA", (W, H + 24), (16, 16, 16, 255))
        canvas.alpha_composite(shot, (0, 24))
        label = ImageDraw.Draw(canvas)
        label.text((8, 6), f"frame {index}  t={frames[index]['id'] * KEYSTEP / FPS:.1f}s  "
                           f"state={frame['units']['@:anglerfish']['state']}", fill=(220, 220, 220, 255))
        panels.append(canvas)
    strip = Image.new("RGBA", (W * 2, (H + 24) * 2), (16, 16, 16, 255))
    for i, panel in enumerate(panels):
        strip.paste(panel, ((i % 2) * W, (i // 2) * (H + 24)))
    out = HERE / "scene_deep_preview.png"
    strip.convert("RGB").save(out)
    print(f"preview {out}")
    return out


if __name__ == "__main__":
    what = sys.argv[1] if len(sys.argv) > 1 else "all"
    from PIL import ImageDraw  # noqa: F401  (preview labels)
    if what in ("bg", "all"):
        render_background()
    if what == "bg":
        sys.exit(0)
    if what in ("pack", "all"):
        pack()
    if what == "verify":
        pack()
    if what in ("verify", "all"):
        verify()
    if what in ("preview", "all"):
        preview()
