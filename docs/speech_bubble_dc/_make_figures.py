#!/usr/bin/env python3
"""Generate the speech-bubble option diagrams (SVG -> PNG)."""
import base64
import io
import os
import subprocess
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
A = "/Users/zalivka/ws/stickman2/stickman/app/src/main/assets/scenes/common"
BUBBLE = f"{A}/bubble/bubble.9.png"
FLIP = f"{A}/bubble/bubble_flip.9.png"
EMPTY = f"{A}/sign/empty.9.png"

FONT = "Helvetica, Arial, sans-serif"
MONO = "Menlo, Consolas, monospace"
INK = "#1a1d23"
MUTED = "#5b6270"
BLUE = "#2f6fed"
ORANGE = "#d9741a"
GREEN = "#1f9d63"
RED = "#d64545"
LINE = "#d8dde5"
PAPER = "#ffffff"
SOFT = "#f3f5f8"


def esc(s):
    return (
        str(s)
        .replace("&", "&amp;")
        .replace("<", "&lt;")
        .replace(">", "&gt;")
        .replace('"', "&quot;")
    )


def txt(x, y, s, size=14, fill=INK, weight="normal", anchor="start", family=FONT, opacity=1.0, mono=False, style=""):
    fam = MONO if mono else family
    return (
        f'<text x="{x}" y="{y}" font-family="{fam}" font-size="{size}" fill="{fill}" '
        f'font-weight="{weight}" text-anchor="{anchor}" opacity="{opacity}"{(" " + style) if style else ""}>{esc(s)}</text>'
    )


def rect(x, y, w, h, fill=PAPER, stroke=LINE, rx=12, sw=1.5, dash=None, opacity=1.0):
    d = f' stroke-dasharray="{dash}"' if dash else ""
    return (
        f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{rx}" fill="{fill}" '
        f'stroke="{stroke}" stroke-width="{sw}"{d} opacity="{opacity}"/>'
    )


def path(d, fill="none", stroke=INK, sw=2, dash=None, opacity=1.0, linecap="round", linejoin="round"):
    da = f' stroke-dasharray="{dash}"' if dash else ""
    return (
        f'<path d="{d}" fill="{fill}" stroke="{stroke}" stroke-width="{sw}" '
        f'stroke-linecap="{linecap}" stroke-linejoin="{linejoin}" opacity="{opacity}"{da}/>'
    )


def circle(cx, cy, r, fill=PAPER, stroke=INK, sw=2):
    return f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="{fill}" stroke="{stroke}" stroke-width="{sw}"/>'


def line(x1, y1, x2, y2, stroke=INK, sw=1.5, dash=None, marker=False):
    da = f' stroke-dasharray="{dash}"' if dash else ""
    mk = ' marker-end="url(#arrow)"' if marker else ""
    return f'<line x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" stroke="{stroke}" stroke-width="{sw}"{da}{mk}/>'


def data_uri(path_or_bytes):
    if isinstance(path_or_bytes, (bytes, bytearray)):
        b = bytes(path_or_bytes)
    else:
        b = open(path_or_bytes, "rb").read()
    return "data:image/png;base64," + base64.b64encode(b).decode()


def img_href(uri, x, y, w, h, opacity=1.0):
    return (
        f'<image x="{x}" y="{y}" width="{w}" height="{h}" href="{uri}" '
        f'preserveAspectRatio="none" opacity="{opacity}"/>'
    )


def nine_slice(src, w, h, xdivs, ydivs):
    im = Image.open(src).convert("RGBA")
    W, H = im.size
    left, right = xdivs[0], W - xdivs[1]
    top, bottom = ydivs[0], H - ydivs[1]
    xs_src = [(0, left), (left, xdivs[1]), (xdivs[1], W)]
    xs_dst = [(0, left), (left, w - right), (w - right, w)]
    ys_src = [(0, top), (top, ydivs[1]), (ydivs[1], H)]
    ys_dst = [(0, top), (top, h - bottom), (h - bottom, h)]
    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    for j, (sy0, sy1) in enumerate(ys_src):
        for i, (sx0, sx1) in enumerate(xs_src):
            piece = im.crop((sx0, sy0, sx1, sy1))
            dx0, dx1 = xs_dst[i]
            dy0, dy1 = ys_dst[j]
            tw, th = dx1 - dx0, dy1 - dy0
            if tw <= 0 or th <= 0:
                continue
            piece = piece.resize((tw, th), Image.LANCZOS)
            out.paste(piece, (dx0, dy0))
    return out


def png_bytes(im):
    buf = io.BytesIO()
    im.save(buf, format="PNG")
    return buf.getvalue()


def svg_wrap(w, h, body, defs_extra=""):
    return f'''<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">
<defs>
  <marker id="arrow" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse">
    <path d="M 0 0 L 10 5 L 0 10 z" fill="{INK}"/>
  </marker>
  <marker id="arrowBlue" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse">
    <path d="M 0 0 L 10 5 L 0 10 z" fill="{BLUE}"/>
  </marker>
  <marker id="arrowOrange" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse">
    <path d="M 0 0 L 10 5 L 0 10 z" fill="{ORANGE}"/>
  </marker>
{defs_extra}
</defs>
{body}
</svg>'''


def save(name, svg):
    svg_path = os.path.join(HERE, name + ".svg")
    png_path = os.path.join(HERE, name + ".png")
    with open(svg_path, "w", encoding="utf-8") as f:
        f.write(svg)
    subprocess.run(["rsvg-convert", "-w", "2400", svg_path, "-o", png_path], check=True)


BUBBLE_URI = data_uri(BUBBLE)
FLIP_URI = data_uri(FLIP)
EMPTY_URI = data_uri(EMPTY)

# ---------------------------------------------------------------- figure 1
def fig1():
    W, H = 1200, 800
    b = []
    b.append(rect(0, 0, W, H, fill="#ffffff", stroke="none", rx=0, sw=0))
    b.append(txt(40, 46, "1 · Android speech bubble: text-driven layout", 25, INK, "bold"))
    b.append(txt(40, 72, 'common:bubble  ·  type="bubble"  ·  BubbleMeta JSON in meta=""  ·  bone 1→2 only provides the angle', 13, MUTED))

    # formulas card
    b.append(rect(40, 96, 560, 286, fill=SOFT, stroke=LINE))
    b.append(txt(60, 126, "SpeechBubble.java  ·  update()", 14, INK, "bold"))
    lines = [
        ("fontSize = max(22, 30 - len/4) * meta.scale", INK),
        ("naturalW = paint.measureText(text)", INK),
        ("wrapW    = clamp(naturalW, 90, 150)", BLUE),
        ("           // oneLiner=true: only min 90 applies", MUTED),
        ("layout   = StaticLayout(text, wrapW, lineSpacing=0.8)", INK),
        ("mWidth   = 2 * 15 + layout.width      // 30 + wrapW", BLUE),
        ("mHeight  = 60 + layout.height", BLUE),
        ("balloon  = rect(0, 0, mWidth, mHeight) + edge offset", INK),
        ("assets.xml: x_offset=0, y_offset=-25", INK),
    ]
    y = 156
    for s, col in lines:
        b.append(txt(60, y, s, 12.5, col, mono=True))
        y += 25

    # quirks card
    b.append(rect(40, 400, 560, 356, fill=SOFT, stroke=LINE))
    b.append(txt(60, 430, "Behavior to port (and Android quirks to decide on)", 14, INK, "bold"))
    quirks = [
        ("Bone 1→2:", "point 1 anchors the balloon; edge angle rotates it;"),
        ("", "bone length is unused."),
        ("Text origin:", "(x_offset + 15, y_offset + 7 * density) — NOT scaled by"),
        ("", "unit.scale."),
        ("Density leak:", "wrap caps 90 / 150 use ScrProps.scale(density), so text"),
        ("", "wraps differently per density. iOS: fixed scene units."),
        ("Bounding box:", "4 corners of (0, 0, mWidth, mHeight) scaled, offset,"),
        ("", "rotated by edge angle."),
        ("Color/alpha:", "unit color matrix and alpha apply to balloon AND text."),
        ("Flip:", "unit flipped=true picks the assets.xml row flipped=\"true\":"),
        ("", "bubble_flip.9.png (tail moved to the right side)."),
    ]
    y = 460
    for head, rest in quirks:
        x = 60
        if head:
            b.append(txt(x, y, head, 12, INK, "bold"))
        b.append(txt(x + 108, y, rest, 12, MUTED))
        y += 25

    # right: source bitmap anatomy
    b.append(txt(640, 124, "bubble.9.png  ·  90×80 px  (compiled npTc chunk)", 13, INK, "bold"))
    ix, iy, s = 690, 150, 2.0
    b.append(rect(ix - 8, iy - 8, 90 * s + 16, 80 * s + 16, fill=SOFT, stroke=LINE, rx=8))
    b.append(img_href(BUBBLE_URI, ix, iy, 90 * s, 80 * s))
    # div lines
    xd = [ix + 59 * s, ix + 71 * s]
    yd = [iy + 18 * s, iy + 44 * s]
    b.append(rect(xd[0], iy, xd[1] - xd[0], 80 * s, fill=BLUE, stroke="none", rx=0, sw=0, opacity=0.14))
    b.append(rect(ix, yd[0], 90 * s, yd[1] - yd[0], fill=BLUE, stroke="none", rx=0, sw=0, opacity=0.10))
    for x in xd:
        b.append(line(x, iy, x, iy + 80 * s, BLUE, 1.6, dash="5 4"))
    for y in yd:
        b.append(line(ix, y, ix + 90 * s, y, BLUE, 1.6, dash="5 4"))
    # labels on bitmap right
    lx = 900
    b.append(txt(lx, 190, "xDivs = [59, 71]", 12.5, BLUE, "bold", mono=True))
    b.append(txt(lx, 209, "→ 12 px stretchable columns", 12, MUTED))
    b.append(txt(lx, 238, "yDivs = [18, 44]", 12.5, BLUE, "bold", mono=True))
    b.append(txt(lx, 257, "→ 26 px stretchable rows", 12, MUTED))
    b.append(txt(lx, 294, "Fixed caps:", 12.5, INK, "bold"))
    b.append(txt(lx, 313, "L 59 · R 19 · T 18 · B 36", 12.5, INK, mono=True))
    b.append(txt(lx, 342, "Tail sits in the 36 px bottom cap.", 12, MUTED))
    b.append(txt(lx, 361, "No 1 px marker border exists in", 12, MUTED))
    b.append(txt(lx, 379, "these compiled PNGs.", 12, MUTED))

    # right: local transform diagram
    b.append(rect(640, 408, 520, 352, fill=SOFT, stroke=LINE))
    b.append(txt(660, 438, "Local frame before scene matrix  (example 180×130)", 13, INK, "bold"))
    # make stretched sample 180x130
    stretched = nine_slice(BUBBLE, 180, 130, (59, 71), (18, 44))
    sx, sy = 700, 486
    b.append(img_href(data_uri(png_bytes(stretched)), sx, sy, 180, 130))
    # origin P1 = balloon top-left + (0, +25)
    p1x, p1y = sx, sy + 25
    p2x, p2y = p1x + 120, p1y
    tx, ty = sx + 15, sy + 14  # text origin at density 2 (y_offset + 7*2 = -11 from P1 => +14 from top)
    # width bracket
    b.append(line(sx, sy - 14, sx + 180, sy - 14, MUTED, 1.2))
    b.append(line(sx, sy - 19, sx, sy - 9, MUTED, 1.2))
    b.append(line(sx + 180, sy - 19, sx + 180, sy - 9, MUTED, 1.2))
    b.append(txt(sx + 90, sy - 20, "mWidth = 30 + wrapW", 12, INK, "bold", anchor="middle"))
    # height bracket
    b.append(line(sx + 194, sy, sx + 194, sy + 130, MUTED, 1.2))
    b.append(line(sx + 189, sy, sx + 199, sy, MUTED, 1.2))
    b.append(line(sx + 189, sy + 130, sx + 199, sy + 130, MUTED, 1.2))
    b.append(txt(sx + 205, sy + 60, "mHeight", 12, INK, "bold"))
    b.append(txt(sx + 205, sy + 77, "= 60 + textH", 12, INK, "bold"))
    # bone
    b.append(line(p1x, p1y, p2x, p2y, ORANGE, 2.4, marker=True))
    b.append(circle(p1x, p1y, 5, ORANGE, INK, 1.5))
    b.append(circle(p2x, p2y, 5, PAPER, ORANGE, 2))
    b.append(txt(p1x - 10, p1y + 26, "point 1 (base, 0,0)", 12, ORANGE, "bold"))
    b.append(txt(p2x - 10, p2y + 26, "point 2 (rest 120)", 12, ORANGE, "bold"))
    # text origin
    b.append(circle(tx, ty, 4.5, BLUE, "#ffffff", 1.5))
    b.append(txt(tx + 112, ty + 34, "text origin: (+15, y_offset + 7·density)", 11.5, BLUE, "bold"))
    b.append(line(tx, ty, tx + 106, ty + 26, BLUE, 1.2, dash="3 3"))
    # y_offset bracket left
    b.append(line(sx - 22, sy, sx - 22, p1y, MUTED, 1.2))
    b.append(line(sx - 27, sy, sx - 17, sy, MUTED, 1.2))
    b.append(line(sx - 27, p1y, sx - 17, p1y, MUTED, 1.2))
    b.append(txt(sx - 30, sy + 34, "−25", 11.5, MUTED, anchor="end"))
    # rotation arrow around p1
    b.append(path(f"M {p1x + 150} {p1y - 74} A 165 165 0 0 1 {p1x + 178} {p1y - 20}", stroke=GREEN, sw=2))
    b.append(txt(sx + 330, sy + 67, "rotate by edge", 11.5, GREEN, "bold"))
    b.append(txt(sx + 330, sy + 83, "angle θ around point 1", 11.5, GREEN, "bold"))
    b.append(txt(660, 742, "No plane is drawn for flipped units — flip is an assets.xml bitmap row.", 11.5, MUTED))

    save("01_android_behavior", svg_wrap(W, H, "\n".join(b)))


# ---------------------------------------------------------------- figure 2
def fig2():
    W, H = 1200, 780
    b = []
    b.append(rect(0, 0, W, H, fill="#ffffff", stroke="none", rx=0, sw=0))
    b.append(txt(40, 46, "2 · iOS current path vs Android: why bubbles are plain text", 25, INK, "bold"))
    b.append(txt(40, 72, "Same scene data, one pipeline keeps the balloon and one discards it at load time", 13, MUTED))

    def pipeline(x, title, color, steps, y0=102):
        out = []
        out.append(rect(x, y0, 550, 290, fill=SOFT, stroke=LINE))
        out.append(txt(x + 20, y0 + 30, title, 15, color, "bold"))
        yy = y0 + 62
        for i, (head, sub) in enumerate(steps):
            out.append(rect(x + 18, yy - 19, 514, 52, fill=PAPER, stroke=LINE, rx=8))
            out.append(circle(x + 38, yy + 4, 11, color, color, 1.5))
            out.append(txt(x + 38, yy + 8, str(i + 1), 11, "#ffffff", "bold", anchor="middle"))
            out.append(txt(x + 58, yy - 1, head, 12.5, INK, "bold"))
            out.append(txt(x + 58, yy + 16, sub, 10.5, MUTED, mono=True))
            yy += 64
        return out

    right_steps = [
        ("UnitAssets.decodeItemFromArchive", 'if unitType == .bubble { return edgeAssets: [:], drawingConfig: nil }'),
        ("FrameRasterizer.drawBubble / SkeletonCanvas", "draw string only at point 1, rotated by edge angle, wrap 150"),
        ("Font resolution", "UIFont.systemFont(ofSize:) on export; StickmanFonts on Canvas"),
    ]
    left_steps = [
        ("decode item from .ati", "model.xml + assets.xml + bubble.9.png / bubble_flip.9.png"),
        ("SpeechBubble.update()", "fontSize, StaticLayout(width 90..150, line spacing 0.8) → mWidth/mHeight"),
        ("SpeechBubbleDrawer.draw()", "NinePatchDrawable(0,0,mWidth,mHeight) + text at (15, 7·density)"),
        ("AssetsOpsImpl.updateBoundingBoxFor", "rect (0,0,mWidth,mHeight) × scale + offset + edge angle"),
    ]
    b += pipeline(40, "Android (reference)", GREEN, left_steps)
    b += pipeline(610, "iOS today (at_elements)", RED, right_steps)
    # bottom box on right pipeline mismatch note
    b.append(rect(630, 358, 510, 32, fill="#fff5f5", stroke="#f0c7c7", rx=8))
    b.append(txt(646, 379, "Missing: assets.xml, 9-patch draw, offsets, balloon bbox, bubble font on export", 11.5, RED, "bold"))

    # visual comparison
    b.append(txt(40, 438, "What the same unit (common:bubble, text \"Rrrraaww!\") looks like", 14, INK, "bold"))
    # Android panel
    b.append(rect(40, 456, 550, 286, fill=SOFT, stroke=LINE))
    b.append(txt(60, 486, "Android", 14, GREEN, "bold"))
    b.append(txt(130, 486, "balloon + text offsets + rotation", 12, MUTED))
    sample = nine_slice(BUBBLE, 180, 110, (59, 71), (18, 44))
    ax, ay = 150, 520
    b.append(img_href(data_uri(png_bytes(sample)), ax, ay, 180, 110))
    b.append(txt(ax + 15, ay + 10 + 27, "Rrrraaww!", 28, "#000000", "normal"))
    # iOS panel
    b.append(rect(610, 456, 550, 286, fill=SOFT, stroke=LINE))
    b.append(txt(630, 486, "iOS", 14, RED, "bold"))
    b.append(txt(670, 486, "text only, no offsets, no balloon", 12, MUTED))
    b.append(rect(660, 520, 300, 150, fill=PAPER, stroke=LINE, rx=6))
    b.append(txt(675, 558, "Rrrraaww!", 28, "#000000"))
    b.append(txt(630, 704, "bubble.9.png and bubble_flip.9.png exist inside demo_lion.ats", 12, MUTED))
    b.append(txt(630, 724, "common/items/bubble.ati, but iOS skips them.", 12, MUTED))

    b.append(txt(60, 706, "Point 1 is the balloon's left edge at y = −25; text sits", 12, MUTED))
    b.append(txt(60, 724, "at (15, −11) for density 2 inside the inflated box.", 12, MUTED))
    save("02_ios_gap", svg_wrap(W, H, "\n".join(b)))


# ---------------------------------------------------------------- figure 3
def fig3():
    W, H = 1200, 820
    b = []
    b.append(rect(0, 0, W, H, fill="#ffffff", stroke="none", rx=0, sw=0))
    b.append(txt(40, 46, "Option A · Load assets.xml and 9-slice npTc on iOS", 25, INK, "bold"))
    b.append(txt(40, 72, "Direct port of Android's NinePatchDrawable; preserves existing .ati files and custom 9-patch items", 13, MUTED))

    # left: parser details
    b.append(rect(40, 96, 560, 334, fill=SOFT, stroke=LINE))
    b.append(txt(60, 126, "npTc chunk in the PNG (AOSP Res_png_9patch, big-endian)", 13, INK, "bold"))
    rows = [
        ("bytes 0..3", "wasDeserialized, numXDivs, numYDivs, numColors"),
        ("bytes 12..27", "paddingLeft, paddingRight, paddingTop, paddingBottom"),
        ("bytes 32..", "xDivs[numX] · yDivs[numY] · colors[numColors] (Int32 BE)"),
    ]
    yy = 156
    for k, v in rows:
        b.append(txt(60, yy, k, 12, BLUE, "bold", mono=True))
        b.append(txt(160, yy, v, 11.5, INK, mono=True))
        yy += 25
    b.append(rect(60, 232, 520, 84, fill=PAPER, stroke=LINE, rx=8))
    b.append(txt(74, 256, "bubble.9.png   numX=2 numY=2  xDivs=[59,71]  yDivs=[18,44]", 11.5, INK, mono=True))
    b.append(txt(74, 278, "caps from divs:  L=x0=59  R=w−x1=19  T=y0=18  B=h−y1=36", 11.5, BLUE, mono=True))
    b.append(txt(74, 300, "flip variant:   xDivs=[19,37]  yDivs=[18,46]  → L 19 R 53 T 18 B 34", 11, MUTED, mono=True))
    b.append(txt(60, 340, "ignored for draw: padding (59,19,18,36) is text padding hint;", 11.5, MUTED))
    b.append(txt(60, 358, "the bubble uses (15, 7·density) from SpeechBubbleDrawer instead.", 11.5, MUTED))
    b.append(txt(60, 382, "empty.9.png (sign): 100×52, fully transparent, xDivs=[1,100] yDivs=[0,52]", 11.5, MUTED, mono=True))
    b.append(txt(60, 404, "→ 9-slice of an empty bitmap draws nothing: plain text sign.", 11.5, MUTED))

    # middle: 9-slice visual
    b.append(rect(620, 96, 540, 334, fill=SOFT, stroke=LINE))
    b.append(txt(640, 126, "9-slice: fixed caps keep corners and tail; middle stretches", 13, INK, "bold"))
    sx, sy, ss = 660, 160, 1.5
    b.append(img_href(BUBBLE_URI, sx, sy, 90 * ss, 80 * ss))
    for x in [sx + 59 * ss, sx + 71 * ss]:
        b.append(line(x, sy, x, sy + 80 * ss, BLUE, 1.4, dash="4 3"))
    for y in [sy + 18 * ss, sy + 44 * ss]:
        b.append(line(sx, y, sx + 90 * ss, y, BLUE, 1.4, dash="4 3"))
    b.append(txt(sx, sy + 80 * ss + 20, "source 90×80", 11.5, MUTED, anchor="middle"))
    # arrow
    b.append(line(820, 220, 870, 220, BLUE, 2.2, marker=True))
    b.append(txt(845, 208, "stretch", 11, BLUE, "bold", anchor="middle"))
    # target: 190x140: caps scaled? Keep at source pixel scale, target 190x140 shown at 1.5
    tw, th = 190, 140
    target = nine_slice(BUBBLE, tw, th, (59, 71), (18, 44))
    tx, ty, ts = 890, 160, 1.3
    b.append(img_href(data_uri(png_bytes(target)), tx, ty, tw * ts, th * ts))
    for x in [tx + 59 * ts, tx + (tw - 19) * ts]:
        b.append(line(x, ty, x, ty + th * ts, BLUE, 1.4, dash="4 3"))
    for y in [ty + 18 * ts, ty + (th - 36) * ts]:
        b.append(line(tx, y, tx + tw * ts, y, BLUE, 1.4, dash="4 3"))
    b.append(txt(tx + tw * ts / 2, ty + th * ts + 20, "target bounds (0,0,mWidth,mHeight)", 11.5, MUTED, anchor="middle"))
    b.append(txt(640, 404, "bubble: white fill #ffffff, border ~#828282, baked shadow stays in caps", 11.5, MUTED))

    # bottom: implementation notes
    b.append(rect(40, 452, 1120, 336, fill=SOFT, stroke=LINE))
    b.append(txt(60, 482, "iOS changes", 14, INK, "bold"))
    items = [
        ("UnitAssets.decodeItemFromArchive", "remove early return for bubbles; if assets.xml exists decode rows + bitmaps;"),
        ("", "if it does not exist (sign.ati) keep edgeAssets empty instead of failing the item."),
        ("NinePatchImage", "parse npTc from PNG bytes once per asset; cache caps; draw with 9 cropped images"),
        ("", "(or UIImage.resizableImage(withCapInsets:) when there is exactly one stretch pair, like Android)."),
        ("BubbleLayout", "shared text measurement with line height ×0.8. mWidth = 30+wrapW, mHeight=60+textH."),
        ("FrameRasterizer.drawBubble", "translate(start) → rotate(angle) → scale(unit.scale); draw 9-patch in"),
        ("", "(x_offset, y_offset, mWidth, mHeight); draw text at (x_offset+15, y_offset+14);"),
        ("", "apply unit color matrix / alpha to the whole result."),
        ("SkeletonCanvas.drawBubbleText", "same geometry inside GraphicsContext; balloon image + pre-wrapped lines."),
        ("FrameRasterizer.bubbleBoundingBox", "transform the 4 balloon corners instead of the text rect."),
    ]
    yy = 514
    for head, sub in items:
        if head:
            b.append(txt(60, yy, head, 12, BLUE, "bold", mono=True))
            b.append(txt(300, yy, sub, 12, INK))
        else:
            b.append(txt(300, yy, sub, 12, MUTED))
        yy += 26
    save("03_option_a_nine_slice", svg_wrap(W, H, "\n".join(b)))


# ---------------------------------------------------------------- figure 4
def fig4():
    W, H = 1200, 780
    b = []
    b.append(rect(0, 0, W, H, fill="#ffffff", stroke="none", rx=0, sw=0))
    b.append(txt(40, 46, "Option B · Procedural vector balloon (drop .9.png on both platforms)", 25, INK, "bold"))
    b.append(txt(40, 72, "One rounded-rect + tail path replaces bubble.9.png / bubble_flip.9.png / empty.9.png", 13, MUTED))

    # left vector diagram 2.5x
    b.append(rect(40, 96, 620, 440, fill=SOFT, stroke=LINE))
    b.append(txt(60, 126, "Vector geometry (local scene units, ×2.2 shown)", 13, INK, "bold"))
    s = 2.2
    bx, by = 110, 180
    BW, BH, tailH = 190, 120, 18
    bodyH = BH - tailH
    r = 12
    # path with tail on bottom-left: base [17,47], tip (22.5, BH)
    x0, y0 = bx, by
    x1, y1 = bx + BW * s, by + BH * s
    xb1 = bx + 17 * s
    xb2 = bx + 47 * s
    xtip = bx + 18 * s
    ybody = by + bodyH * s
    ytip = y1
    # body rounded rect [x0,y0 to x1,ybody], tail attached bottom
    d = (
        f"M {x0 + r*s} {y0} "
        f"L {x1 - r*s} {y0} Q {x1} {y0} {x1} {y0 + r*s} "
        f"L {x1} {ybody - r*s} Q {x1} {ybody} {x1 - r*s} {ybody} "
        f"L {xb2} {ybody} L {xtip} {ytip} L {xb1} {ybody} "
        f"L {x0 + r*s} {ybody} Q {x0} {ybody} {x0} {ybody - r*s} "
        f"L {x0} {y0 + r*s} Q {x0} {y0} {x0 + r*s} {y0} Z"
    )
    b.append(path(d, fill="#ffffff", stroke="#828282", sw=1.6))
    # annotations
    b.append(line(x0, by - 16, x1, by - 16, MUTED, 1.2))
    b.append(txt((x0 + x1) / 2, by - 22, "mWidth = 30 + wrapW", 12, INK, "bold", anchor="middle"))
    b.append(line(x1 + 18, y0, x1 + 18, y1, MUTED, 1.2))
    b.append(txt(x1 + 26, (y0 + y1) / 2 - 4, "mHeight", 12, INK, "bold"))
    b.append(txt(x1 + 26, (y0 + y1) / 2 + 13, "= 60 + textH", 12, INK, "bold"))
    # body height / tail
    b.append(line(x0 - 18, y0, x0 - 18, ybody, ORANGE, 1.3))
    b.append(txt(x0 - 24, (y0 + ybody) / 2, "body", 11.5, ORANGE, "bold", anchor="end"))
    b.append(line(x0 - 18, ybody, x0 - 18, ytip, ORANGE, 2.2))
    b.append(txt(x0 - 24, (ybody + ytip) / 2 + 4, "tail 18", 11.5, ORANGE, "bold", anchor="end"))
    # tail metrics
    b.append(line(x0, ybody + 28, xb1, ybody + 28, BLUE, 1.2))
    b.append(line(xb1, ybody + 22, xb1, ybody + 34, BLUE, 1.2))
    b.append(line(xb2, ybody + 22, xb2, ybody + 34, BLUE, 1.2))
    b.append(line(xb2, ybody + 28, xtip + 70, ybody + 28, BLUE, 1.2, dash="3 3"))
    b.append(txt(xb2 + 22, ybody + 32, "tip x≈22.5 (fixed, not centered)", 11.5, BLUE, "bold"))
    b.append(txt(bx, y1 + 82, "corner radius 12  ·  stroke 1 px #828282  ·  fill #ffffff", 11.5, MUTED))
    # text inset annotation
    tx, ty = x0 + 15 * s, y0 + 14 * s
    b.append(circle(tx, ty, 4.5, BLUE, "#ffffff", 1.5))
    b.append(txt(tx + 10, ty + 34, "text origin (+15, +14 at scale 1)", 11.5, BLUE, "bold"))
    # flipped mini
    fw, fh = BW * 0.62, BH * 0.62
    fs = s * 0.62
    fx, fy = 60 + 330, 128
    # draw flipped mini from actual bitmap for comparison
    b.append(txt(60, 484, "flipped=true mirrors tail: base [mWidth−47, mWidth−17], tip ≈ mWidth−22.5", 11.5, MUTED))
    b.append(txt(60, 504, "No bitmap lookup needed — mirroring the Path handles flip in one place.", 11.5, MUTED))

    # right: balloon vs sign rules + tradeoffs
    b.append(rect(680, 96, 480, 440, fill=SOFT, stroke=LINE))
    b.append(txt(700, 126, "Balloon or plain text without assets.xml?", 13, INK, "bold"))
    b.append(rect(700, 142, 440, 92, fill=PAPER, stroke=LINE, rx=8))
    b.append(txt(714, 168, "Rule 1 (asset-driven, zero model changes)", 12, BLUE, "bold"))
    b.append(txt(714, 190, "non-empty opaque 9-patch  →  draw balloon", 11.5, INK))
    b.append(txt(714, 210, "empty.9.png or no assets.xml → plain text sign", 11.5, INK))
    b.append(rect(700, 246, 440, 118, fill=PAPER, stroke=LINE, rx=8))
    b.append(txt(714, 272, "Rule 2 (explicit BubbleMeta flag)", 12, BLUE, "bold"))
    b.append(txt(714, 294, 'add optional "box"/style field to meta JSON;', 11.5, INK))
    b.append(txt(714, 314, 'default by own name: "bubble" → balloon, "sign" → text', 11.5, INK))
    b.append(txt(714, 334, "Gson ignores unknown fields; old saves fall back cleanly.", 11.5, MUTED))
    b.append(txt(714, 354, "Needs Android parsing check before Android ships it.", 11.5, MUTED))
    b.append(txt(700, 396, "Tradeoffs", 12, INK, "bold"))
    pros = [
        ("+ crisp at every zoom and export size (CGPath / Path)"),
        ("+ no bitmap assets, no npTc parser, no cache"),
        ("+ identical geometry can be ported to Android Path"),
        ("− visible style change vs the 2019 Android bitmap"),
        ("− custom third-party bubble .9.png items lose their art"),
        ("− needs an explicit balloon/sign decision for new items"),
    ]
    yy = 422
    for p in pros:
        col = GREEN if p.startswith("+") else RED
        b.append(txt(700, yy, p, 11.5, col))
        yy += 21

    # bottom: shared API card
    b.append(rect(40, 560, 1120, 190, fill=SOFT, stroke=LINE))
    b.append(txt(60, 590, "Shared geometry contract (both platforms)", 13, INK, "bold"))
    code = [
        "func bubblePath(size: CGSize, tailHeight: CGFloat = 18, radius: CGFloat = 12, flipped: Bool) -> CGPath",
        "// body rect (0,0,W,H−18), tail base [17..47] or mirrored, tip x≈22.5",
        "// draw: fill #FFFFFF, stroke #828282 width 1; offset (0,−25); text at (+15,+14)",
        "// bounding box uses the same path bounds (0,−25,W,H) rotated by edge angle",
    ]
    yy = 620
    for c in code:
        b.append(txt(60, yy, c, 11.5, INK, mono=True))
        yy += 24
    save("04_option_b_procedural", svg_wrap(W, H, "\n".join(b)))


# ---------------------------------------------------------------- figure 5
def fig5():
    W, H = 1200, 760
    b = []
    b.append(rect(0, 0, W, H, fill="#ffffff", stroke="none", rx=0, sw=0))
    b.append(txt(40, 46, "Option C · Make point 2 stretchable so bone length controls wrap width", 25, INK, "bold"))
    b.append(txt(40, 72, "Independent of A/B: works with either the 9-patch or the vector balloon", 13, MUTED))

    # three stages
    stages = [
        ("Rest", "bone 120  →  maxWrap 150", 150, "clamp(prev)"),
        ("Shift-drag point 2 to 180", "bone 180  →  maxWrap 225", 225, ""),
        ("Shift-drag point 2 to 240", "bone 240  →  maxWrap 300", 300, ""),
    ]
    xs = [40, 420, 800]
    for (label, sub, maxWrap, note), x in zip(stages, xs):
        b.append(rect(x, 98, 360, 340, fill=SOFT, stroke=LINE))
        b.append(txt(x + 18, 126, label, 13.5, INK, "bold"))
        b.append(txt(x + 18, 146, sub, 11.5, MUTED, mono=True))
        bw = 30 + maxWrap
        # fit bubble width into card (max 330)
        fit = min(1.0, 300 / bw)
        wpx, hpx = bw * fit, 90 * fit
        bx, by = x + 28, 176
        # draw schematic: body + tail with text bars
        bodyH = hpx - 18 * fit
        r = 10
        d = (
            f"M {bx + r} {by} L {bx + wpx - 15} {by} Q {bx + wpx} {by} {bx + wpx} {by + r} "
            f"L {bx + wpx} {by + bodyH - r} Q {bx + wpx} {by + bodyH} {bx + wpx - r} {by + bodyH} "
            f"L {bx + 47 * fit} {by + bodyH} L {bx + 22 * fit} {by + hpx} L {bx + 17 * fit} {by + bodyH} "
            f"L {bx + r} {by + bodyH} Q {bx} {by + bodyH} {bx} {by + bodyH - r} "
            f"L {bx} {by + r} Q {bx} {by} {bx + r} {by} Z"
        )
        b.append(path(d, fill="#ffffff", stroke="#828282", sw=1.5))
        # text bars count roughly inversely to width
        lines = max(2, min(3, round(600 / maxWrap)))
        ty = by + 14
        for li in range(lines):
            wbar = (wpx - 30) * (0.92 if li < lines - 1 else 0.55)
            b.append(rect(bx + 15, ty, wbar, 9, fill="#c7ccd6", stroke="none", rx=2, sw=0))
            ty += 16
        b.append(txt(x + 18, 388, f"wrapW ≤ {maxWrap}", 11.5, BLUE, "bold", mono=True))
        b.append(txt(x + 18, 408, f"mWidth = {30 + maxWrap}   (shown ×{fit:.2f})", 11, MUTED, mono=True))
        # bone arrow below bubble
        byb = by + hpx + 28
        p1x = bx
        p2x = bx + 120 * fit * (1 if x == 40 else (1.5 if x == 420 else 2.0))
        scale_f = 1 if x == 40 else (1.5 if x == 420 else 2.0)
        p2x = bx + 120 * fit * scale_f
        p2x = min(p2x, x + 330)
        b.append(line(p1x, byb, p2x, byb, ORANGE, 2.2, marker=True))
        b.append(circle(p1x, byb, 5, ORANGE, INK, 1.5))
        b.append(circle(p2x, byb, 5, PAPER, ORANGE, 2))
        b.append(txt(p1x, byb + 20, "1", 11, ORANGE, "bold"))
        b.append(txt(p2x, byb + 20, "2", 11, ORANGE, "bold"))

    # formula + interaction card
    b.append(rect(40, 462, 560, 260, fill=SOFT, stroke=LINE))
    b.append(txt(60, 492, "Formula", 13, INK, "bold"))
    f = [
        "localBoneLen = hypot(p2 − p1) / unit.scale",
        "maxWrapWidth = max(90, 150 * localBoneLen / 120)",
        "",
        "All existing scenes: localBoneLen == 120",
        "→ maxWrapWidth == 150  (pixel-identical to today)",
    ]
    yy = 522
    for s in f:
        b.append(txt(60, yy, s, 11.5, BLUE if s.startswith("max") else INK, mono=True))
        yy += 25
    b.append(txt(60, 658, "point 2 gets stretchable=true (model edit or implicit for bubbles);", 11.5, MUTED))
    b.append(txt(60, 678, "Shift+drag changes length, double-tap with Shift restores rest 120;", 11.5, MUTED))
    b.append(txt(60, 698, "bone angle still rotates the bubble as it does today.", 11.5, MUTED))

    # open question card
    b.append(rect(620, 462, 540, 260, fill=SOFT, stroke=LINE))
    b.append(txt(640, 492, "Open design question: short text behavior", 13, INK, "bold"))
    b.append(txt(640, 518, "Option C controls the wrap threshold. For short text", 11.5, MUTED))
    b.append(txt(640, 536, "the balloon still shrinks to measured text, so dragging", 11.5, MUTED))
    b.append(txt(640, 554, "point 2 may look like nothing happened.", 11.5, MUTED))
    b.append(rect(640, 572, 236, 118, fill=PAPER, stroke=LINE, rx=8))
    b.append(txt(652, 594, "A · threshold only", 11.5, BLUE, "bold"))
    b.append(txt(652, 614, "width = 30 + clamp(textW, 90, max)", 10.5, INK, mono=True))
    b.append(txt(652, 636, "Short text stays narrow until", 11, MUTED))
    b.append(txt(652, 654, "the wrap threshold is crossed;", 11, MUTED))
    b.append(txt(652, 672, "zero change for existing scenes.", 11, MUTED))
    b.append(rect(896, 572, 244, 118, fill=PAPER, stroke=LINE, rx=8))
    b.append(txt(908, 594, "B · also set minimum width", 11.5, BLUE, "bold"))
    b.append(txt(908, 614, "width = 30 + max(textW, maxWrap)", 10.5, INK, mono=True))
    b.append(txt(908, 636, "Bubble visibly stretches with the", 11, MUTED))
    b.append(txt(908, 654, "bone, but at rest width becomes", 11, MUTED))
    b.append(txt(908, 672, "150 for every bubble (breaks scenes).", 11, MUTED))
    save("05_option_c_bone_stretch", svg_wrap(W, H, "\n".join(b)))


# ---------------------------------------------------------------- figure 6
def fig6():
    W, H = 1200, 560
    b = []
    b.append(rect(0, 0, W, H, fill="#ffffff", stroke="none", rx=0, sw=0))
    b.append(txt(40, 46, "Architecture · one layout, one balloon interface, three consumers", 25, INK, "bold"))
    b.append(txt(40, 72, "Fixes the current split where Canvas, export and bounding box compute geometry differently", 13, MUTED))

    def box(x, y, w, h, title, sub="", fill=SOFT, stroke=LINE, title_col=INK):
        out = [rect(x, y, w, h, fill=fill, stroke=stroke)]
        out.append(txt(x + 14, y + 26, title, 13, title_col, "bold"))
        if sub:
            out.append(txt(x + 14, y + 46, sub, 11, MUTED))
        return out

    b += box(40, 110, 250, 110, "Inputs", "BubbleMeta · StickmanFonts UIFont", fill=PAPER)
    b.append(txt(54, 188, "unit.scale · edges 1→2 · flipped", 11, MUTED))
    b += box(360, 96, 480, 140, "BubbleLayout (new, shared)", "fontSize = max(22, 30 - count/4) * scale", fill="#eef4ff", stroke="#bcd2fb", title_col=BLUE)
    b.append(txt(374, 176, "wrapW · line origins (0.8× line pitch) · bubbleSize", 11, INK, mono=True))
    b.append(txt(374, 196, "balloonRect = (x_offset, y_offset, 30+wrapW, 60+textH)", 11, INK, mono=True))
    b.append(txt(374, 216, "cache key = (text, font, scale, oneLiner)", 11, MUTED))
    b.append(line(290, 165, 360, 165, BLUE, 2, marker=True))

    b += box(910, 96, 250, 140, "BubblePainter", "Option A: 9-slice image", fill=PAPER)
    b.append(txt(924, 176, "Option B: vector Path", 11, MUTED))
    b.append(line(840, 165, 910, 165, BLUE, 2, marker=True))

    consumers = [
        ("FrameRasterizer.drawBubble", "CGContext export / video"),
        ("SkeletonCanvas.drawBubbleText", "SwiftUI Canvas editor"),
        ("bubbleBoundingBox", "camera culling + selection"),
    ]
    xs = [40, 430, 820]
    for (title, sub), x in zip(consumers, xs):
        b += box(x, 320, 340, 86, title, sub, fill=PAPER)
        b.append(line(600 + (x - 40) * 0.25 + (x - 600) * 0.0, 236, x + 170, 320, BLUE, 1.4))
    b.append(line(600, 236, 600, 280, BLUE, 1.4))
    b.append(line(210, 280, 990, 280, BLUE, 1.4))
    for x in xs:
        b.append(line(x + 170, 280, x + 170, 320, BLUE, 1.4))

    b.append(rect(40, 438, 1120, 86, fill=SOFT, stroke=LINE))
    b.append(txt(60, 466, "Scene-space constants (xhdpi parity, no device density):", 12, INK, "bold"))
    b.append(txt(60, 490, "MIN_WRAP 90 · MAX_WRAP 150 · TEXT_OFFSET_X 15 · TEXT_OFFSET_Y 15 (= y_offset −25 + 7×2 ≈ 14–15) · BUBBLE_ADD_HEIGHT 60 · LINE_SPACING 0.8 · Y_OFFSET −25", 11, MUTED, mono=True))
    b.append(txt(60, 510, "Decide TEXT_OFFSET_Y once and use it in all three consumers; Android's 7·density is the bug to remove.", 11, MUTED))
    save("06_architecture", svg_wrap(W, H, "\n".join(b)))


if __name__ == "__main__":
    fig1()
    fig2()
    fig3()
    fig4()
    fig5()
    fig6()
    print("done")
