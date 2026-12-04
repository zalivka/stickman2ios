"""Hand model: turns shape key points into BonePaper session ops the way a finger on the editor would.

Units are sheet pixels (y down). Numbers are fitted to the first real recording (iPhone SE, 60 Hz):
brush 14, 500–900 px/s mean, sample spacing ~13 px (max ~25), loops overshooting or missing their start by 10–35 px.
"""
import math
import random

HZ = 60
SLOP = 12.0
# Share of minimum-jerk in the speed profile; the rest is constant speed. Real strokes peak ~1.4x their mean.
EASE = 0.4
# Speed ~ (turn radius / PACE_R)^(1/3), clamped: tight curves slow the finger, straights speed it up a little.
PACE_R = 120.0
PACE_MIN = 0.55
PACE_MAX = 1.15
# A touch starting farther than this from the last one begins a new object (a longer think).
NEAR = 60.0
TAP = 0.07


class Hand:
    def __init__(self, seed: int, origin=(0, 0)):
        self.rng = random.Random(seed)
        self.origin = origin
        self.t = 0.5
        self.ops = []
        # (end point, colour, kind) of the previous op; None before the first.
        self.last = None
        self.size = 14
        self.opacity = 1.0

    # --- shapes -> dense paths -------------------------------------------------

    def curve(self, keys, closed=False):
        """Catmull-Rom through keys, ~2 px steps."""
        pts = list(keys)
        if closed:
            ext = [pts[-1]] + pts + [pts[0], pts[1]]
        else:
            ext = [pts[0]] + pts + [pts[-1]]
        out = []
        for i in range(1, len(ext) - 2):
            p0, p1, p2, p3 = ext[i - 1], ext[i], ext[i + 1], ext[i + 2]
            n = max(2, int(math.dist(p1, p2) / 2))
            for k in range(n):
                u = k / n
                out.append(tuple(
                    0.5 * ((2 * p1[j]) + (-p0[j] + p2[j]) * u
                           + (2 * p0[j] - 5 * p1[j] + 4 * p2[j] - p3[j]) * u * u
                           + (-p0[j] + 3 * p1[j] - 3 * p2[j] + p3[j]) * u ** 3)
                    for j in range(2)))
        out.append(pts[0] if closed else pts[-1])
        return [out]

    def poly(self, keys, closed=False):
        """Split into separate finger motions only at sharp corners (> 28°). Smooth arcs stay one continuous motion."""
        pts = list(keys) + ([keys[0]] if closed else [])
        if len(pts) < 2:
            return [pts]
        dense_segs = []
        for a, b in zip(pts, pts[1:]):
            n = max(2, int(math.dist(a, b) / 2))
            dense_segs.append([(a[0] + (b[0] - a[0]) * k / n, a[1] + (b[1] - a[1]) * k / n) for k in range(n + 1)])

        cos_thresh = math.cos(math.radians(28))
        pieces = [list(dense_segs[0])]
        for i in range(1, len(dense_segs)):
            p_prev, p_curr, p_next = pts[i - 1], pts[i], pts[i + 1]
            v1x, v1y = p_curr[0] - p_prev[0], p_curr[1] - p_prev[1]
            v2x, v2y = p_next[0] - p_curr[0], p_next[1] - p_curr[1]
            n1, n2 = math.hypot(v1x, v1y), math.hypot(v2x, v2y)
            if n1 > 1e-4 and n2 > 1e-4 and (v1x * v2x + v1y * v2y) / (n1 * n2) < cos_thresh:
                pieces.append(list(dense_segs[i]))
            else:
                pieces[-1].extend(dense_segs[i][1:])
        return pieces

    # --- motion ---------------------------------------------------------------

    def _close(self, pieces, closed):
        """Loops: run on past the start (so a fill holds) by 4–14% of the perimeter."""
        if not closed:
            return pieces
        flat = [p for piece in pieces for p in piece]
        per = self._length(flat)
        want = per * self.rng.uniform(0.04, 0.14)
        extra, acc = [], 0.0
        for a, b in zip(flat, flat[1:]):
            if acc > want:
                break
            extra.append(b)
            acc += math.dist(a, b)
        return pieces + [[pieces[-1][-1]] + extra]

    def _wobble(self, pieces, scale):
        """Zoom-proportional low-frequency sideways drift along arc length."""
        flat = [p for piece in pieces for p in piece]
        total_len = self._length(flat)
        lam_base = max(45.0, min(260.0, total_len * 0.55))
        waves = [(self.rng.uniform(0.3, 0.65) * scale, self.rng.uniform(0.75 * lam_base, 1.45 * lam_base), self.rng.uniform(0, 6.283))
                 for _ in range(2)]
        out, s = [], 0.0
        prev = pieces[0][0]
        for piece in pieces:
            q = []
            for i, p in enumerate(piece):
                s += math.dist(prev, p)
                prev = p
                a = piece[max(i - 1, 0)]
                b = piece[min(i + 1, len(piece) - 1)]
                tx, ty = b[0] - a[0], b[1] - a[1]
                n = math.hypot(tx, ty) or 1.0
                off = sum(amp * math.sin(2 * math.pi * s / lam + ph) for amp, lam, ph in waves)
                q.append((p[0] - ty / n * off, p[1] + tx / n * off))
            out.append(q)
        return out

    @staticmethod
    def _length(pts):
        return sum(math.dist(a, b) for a, b in zip(pts, pts[1:]))

    @staticmethod
    def _pace(piece):
        """Per-point speed factor from the turn radius over ~10 px either side."""
        k = 5
        out = []
        for i in range(len(piece)):
            a, b, c = piece[max(i - k, 0)], piece[i], piece[min(i + k, len(piece) - 1)]
            area2 = abs((b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0]))
            if area2 < 1e-6:
                out.append(PACE_MAX)
                continue
            radius = math.dist(a, b) * math.dist(b, c) * math.dist(c, a) / (2 * area2)
            out.append(min(PACE_MAX, max(PACE_MIN, (radius / PACE_R) ** (1 / 3))))
        return out

    def _sample(self, pieces, sigma=0.25):
        """Minimum-jerk speed per piece, slowed in turns, sampled at 60 Hz. Returns [(x, y, t)]."""
        total = sum(self._length(piece) for piece in pieces)
        speed = self.rng.uniform(500, 900) * min(1.1, max(0.75, (total / 250) ** 0.2))
        samples = []
        t = self.t
        for piece in pieces:
            length = self._length(piece)
            if length < 0.5:
                continue
            pace = self._pace(piece)
            # Cumulative time-weighted length: a unit of path in a tight turn costs more.
            cum = [0.0]
            for i, (a, b) in enumerate(zip(piece, piece[1:])):
                cum.append(cum[-1] + math.dist(a, b) * 2 / (pace[i] + pace[i + 1]))
            span = cum[-1]
            dur = max(span / speed, 0.08)
            frames = max(1, round(dur * HZ))
            for f in range(1 if samples else 0, frames + 1):
                tau = f / frames
                target = span * ((1 - EASE) * tau + EASE * (10 * tau ** 3 - 15 * tau ** 4 + 6 * tau ** 5))
                j = next((k for k in range(1, len(cum)) if cum[k] >= target), len(cum) - 1)
                a, b = piece[j - 1], piece[j]
                seg = cum[j] - cum[j - 1] or 1.0
                u = (target - cum[j - 1]) / seg
                x = a[0] + (b[0] - a[0]) * u + (self.rng.gauss(0, sigma) if sigma > 0 else 0.0)
                y = a[1] + (b[1] - a[1]) * u + (self.rng.gauss(0, sigma) if sigma > 0 else 0.0)
                samples.append((x, y, t + f / HZ))
            t += frames / HZ
        return samples

    # --- ops ------------------------------------------------------------------

    def _world(self, x, y):
        return [round(x + self.origin[0], 2), round(y + self.origin[1], 2)]

    def _pause(self, start, color, kind):
        """Idle time before the next touch-down."""
        if self.last is None:
            return 0.0
        end, last_color, last_kind = self.last
        if kind == "fill" and last_kind == "stroke" and color == last_color:
            return self.rng.uniform(0.3, 0.7)
        if math.dist(end, start) > NEAR:
            gap = self.rng.uniform(0.8, 2.5)
        else:
            gap = self.rng.uniform(0.15, 0.4)
        if color != last_color:
            gap += self.rng.uniform(1.0, 2.0)
        return gap

    def stroke(self, pieces, color, closed=False, jitter=1.0, size=None):
        size = size or self.size
        flat = [p for piece in pieces for p in piece]
        xs, ys = [p[0] for p in flat], [p[1] for p in flat]
        extent = max(max(xs) - min(xs), max(ys) - min(ys), 1)
        pieces = self._close(pieces, closed)
        zoom_scale = jitter * min(2.8, max(0.25, extent / 100.0))
        pieces = self._wobble(pieces, zoom_scale)
        self.t += self._pause(pieces[0][0], color, "stroke")
        sigma = min(0.22, 0.14 * (extent / 130.0)) * min(1.5, jitter)
        samples = self._sample(pieces, sigma=sigma)
        start = samples[0]
        taken = next((i for i, p in enumerate(samples) if math.dist(p[:2], start[:2]) >= SLOP), None)
        if taken is None:
            raise SystemExit(f"hand: stroke shorter than slop at {start[:2]}")
        points = [start] + samples[taken:]
        self.ops.append({
            "op": "stroke", "input": "finger", "erase": False, "color": color,
            "size": size, "opacity": self.opacity, "zoom": 0.715,
            "t": round(samples[taken][2], 4), "t1": round(samples[-1][2], 4), "end": "commit",
            "points": [self._world(x, y) + [round(t, 4)] for x, y, t in points],
            "raw": [self._world(x, y) + [round(t, 4)] for x, y, t in samples],
        })
        self.t = samples[-1][2]
        self.last = (samples[-1][:2], color, "stroke")

    def fill(self, at, color, wander=3):
        # wander 0 stays on a thin colour the ±3 px jitter would step off of.
        if wander:
            x = at[0] + self.rng.uniform(-wander, wander)
            y = at[1] + self.rng.uniform(-wander, wander)
        else:
            x, y = at
        self.t += self._pause((x, y), color, "fill")
        self.ops.append({
            "op": "fill", "input": "finger", "color": color, "opacity": self.opacity, "zoom": 0.715,
            "at": self._world(x, y), "t": round(self.t, 4),
            "raw": [self._world(x, y) + [round(self.t, 4)], self._world(x, y) + [round(self.t + TAP, 4)]],
        })
        self.t += TAP
        self.last = ((x, y), color, "fill")
