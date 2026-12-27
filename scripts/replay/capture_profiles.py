"""Offline camera experiment for IDs and mixed paper. Takes RGB pixels only."""

from collections import deque
from dataclasses import dataclass

import cv2 as cv
import numpy as np

W = 384
H = 216
GRID = np.array([W, H])


@dataclass(frozen=True)
class Outline:
    """One observation in grid units, before applying shutter gates."""

    corners: np.ndarray
    score: float
    area: float
    ratio: float
    offset: float
    weakest_edge: float
    separation: float
    pale_background: float
    texture: float
    edge_isolation: float
    highlight: float
    streaks: float

    @property
    def points(self):
        return (self.corners / GRID).tolist()


def length(v):
    return np.sqrt((v * v).sum(axis=-1))


def cross(a, b):
    return a[..., 0] * b[..., 1] - a[..., 1] * b[..., 0]


def lines(im):
    """Find strong edges on the half-resolution detection grid."""
    gray = cv.cvtColor(im, cv.COLOR_RGB2GRAY)
    blue = cv.addWeighted(im[:, :, 2], 0.8, im[:, :, 0], -0.8, 120)
    # A red/blue opponent channel recovers borders with similar luminance.
    groups = []
    detector = cv.createLineSegmentDetector(cv.LSD_REFINE_STD, 0.8)
    for plane in (gray, cv.addWeighted(blue, 0.8, gray, 0.6, -50)):
        result = detector.detect(plane)[0]
        if result is not None:
            groups.append(result.reshape(-1, 2, 2))
    if not groups:
        return
    segments = np.concatenate(groups)
    direct = segments[:, 1] - segments[:, 0]
    sizes = length(direct)
    idx = np.argsort(-sizes)[:100]
    idx = idx[sizes[idx] > 14]
    if len(idx) < 4:
        return
    sizes = sizes[idx]
    centers = segments[idx].mean(axis=1)
    dirs = direct[idx] / sizes[:, None]
    # Keep the longest segment on each nearly coincident infinite line.
    alignment = abs(dirs @ dirs.T)
    dist = abs(cross(centers[:, None] - centers[None, :], dirs[:, None]))
    keep = np.triu((alignment > 0.997) & (dist < 3), 1).sum(axis=0) == 0
    return dirs[keep][:54], centers[keep][:54], sizes[keep][:54]


def quads(im, profile):
    """Intersect opposite edge pairs, keeping in-frame, clockwise quadrilaterals."""
    result = lines(im)
    if result is None:
        return
    u, p, lengths = result
    same = np.triu(abs(u @ u.T) > 0.958, 1)
    a, b = np.where(same)
    d = p[a] - p[b]
    gap = abs(cross(d, u[a]))
    keep = (gap > 25) & (gap < 355) & (abs((u[a] * d).sum(axis=-1)) < gap * 3)
    a, b, gap = [x[keep] for x in [a, b, gap]]
    if len(a) < 2:
        return
    # Bound the search before crossing two approximately perpendicular pairs.
    top = np.argsort(-(lengths[a] + lengths[b] + 0.18 * gap))[:200]
    a, b, gap = [x[top] for x in [a, b, gap]]
    i, j = np.where((gap[:, None] < gap[None, :]) & (abs(u[a] @ u[a].T) < 0.43))
    if len(i) == 0:
        return
    ratio = gap[i] / gap[j]
    if profile == "card":
        keep = (ratio > 0.38) & (ratio < 0.95) & (gap[i] > 45) & (gap[j] > 92)
    else:
        keep = (ratio > 0.09) & (gap[j] > 105)
    i, j = i[keep], j[keep]
    if len(i) == 0:
        return
    # order the longer sides first
    s = np.column_stack((a[i], a[i], b[i], b[i]))
    t = np.column_stack((a[j], b[j], b[j], a[j]))
    r = u[s]
    v = u[t]
    diff = p[t] - p[s]
    denom = cross(r, v)
    along = cross(diff, v) / denom
    across = cross(diff, r) / denom
    h = np.stack((along[:, [0, 2]], along[:, [1, 3]]), axis=2)
    w = np.stack((across[:, [0, 1]], across[:, [3, 2]]), axis=2)

    # line midpoints must lie on side and lengths must fit
    def onside(t, seg):
        margin = (t.max(axis=-1) - t.min(axis=-1)) * 0.125 + 4
        return (
            (t.max(axis=-1) + margin >= seg * 0.42) & (t.min(axis=-1) - margin <= -seg * 0.42)
        ).all(axis=1)

    mask = onside(h, lengths[s[:, [0, 2]]]) & onside(w, lengths[t[:, :2]])
    if not mask.any():
        return
    q = p[s[mask]] + along[mask, :, None] * r[mask]
    # clockwise
    reverse = cross(q[:, 1] - q[:, 0], q[:, 2] - q[:, 1]) < 0
    q[reverse] = q[reverse, ::-1]
    sides = length(q - np.roll(q, -1, axis=1))
    area = abs(cross(q[:, 2] - q[:, 0], q[:, 3] - q[:, 1])) * 0.5
    ratios = sides[:, 1::2].mean(axis=1) / sides[:, ::2].mean(axis=1)
    mask = (
        ((q > 1) & (q < GRID - 1)).all(axis=(1, 2))
        & (area > W * H * 0.05)
        & (sides.min(axis=1) > 24)
    )
    mask &= (
        np.maximum(sides[:, 2:], sides[:, :2]) < np.minimum(sides[:, 2:], sides[:, :2]) * 1.5
    ).all(axis=1)
    if profile == "card":
        mask &= (ratios > 0.40) & (ratios < 0.92)
    if not mask.any():
        return
    return q[mask]


def features(im, q):
    """Measure support along each edge in the original RGB frame."""
    a = q
    d = np.roll(q, -1, axis=1) - a
    size = length(d)
    n = np.stack((d[:, :, 1], -d[:, :, 0]), axis=2) / size[:, :, None]
    t = np.linspace(0.04, 0.96, 36, dtype=np.float32)
    xy = a[:, :, None] + d[:, :, None] * t[:, None]

    def sample(offset):
        pts = (xy + n[:, :, None] * offset).reshape(-1, len(t), 2) * 2 - 0.5
        return (
            cv.remap(im, pts, None, cv.INTER_LINEAR, borderMode=cv.BORDER_REPLICATE)
            .reshape(-1, 4, len(t), 3)
            .astype(np.float32)
        )

    inside = sample(-2.4)
    outside = sample(2.4)
    lum = inside.mean(axis=3)
    contrast = np.abs(inside - outside).max(axis=3)
    ed = np.maximum(np.abs(sample(-1) - sample(1)).max(axis=3), contrast * 0.63)
    strength = np.clip((ed - 5) / 35, 0, 1) * np.clip((lum - 40) / 70, 0, 1)
    edge = strength.mean(axis=2)
    ends = (strength[:, :, :6].mean(axis=2) + strength[:, :, -6:].mean(axis=2)) * 0.5
    light = np.clip((lum - 60) / 100, 0, 1).mean(axis=2)
    upper = (inside - outside).mean(axis=3)
    bright = np.clip((upper + 10) / 55, 0, 1).mean(axis=2)
    area = abs(cross(q[:, 2] - q[:, 0], q[:, 3] - q[:, 1])) * 0.5 / (W * H)
    ratio = size[:, 1::2].mean(axis=1) / size[:, ::2].mean(axis=1)
    center = length((q.mean(axis=1) - GRID / 2) / GRID)
    # Look beyond a dark printed rule. A narrow dark line followed by
    # more paper is usually not the outer border.
    inner = sample(-5)
    external = sample(6)
    further = sample(11)
    ref = inner * 0.5 + inside * 0.5
    spill = np.minimum(np.abs(ref - external).max(axis=-1), np.abs(ref - further).max(axis=-1))
    separation = np.clip((spill - 7) / 42, 0, 1).mean(axis=2)
    pale = (np.minimum(external.mean(axis=-1), further.mean(axis=-1)) > 164).mean(axis=2)
    texture = np.clip((np.abs(external - further).max(axis=-1) - 12) / 45, 0, 1).mean(axis=2)
    clarity = (
        (np.maximum(0, ed - 5) / (1 + np.abs(external - further).max(axis=-1)))
        .clip(0, 1)
        .mean(axis=2)
    )
    remain = np.minimum(external.min(axis=-1), further.min(axis=-1)).mean(axis=2) / 255
    return np.stack(
        [
            area,
            ratio,
            center,
            edge.mean(axis=1),
            edge.min(axis=1),
            ends.mean(axis=1),
            ends.min(axis=1),
            light.mean(axis=1),
            light.min(axis=1),
            bright.mean(axis=1),
            bright.min(axis=1),
            separation.mean(axis=1),
            separation.min(axis=1),
            pale.max(axis=1),
            texture.max(axis=1),
            clarity.min(axis=1),
            remain.max(axis=1),
        ],
        axis=1,
    )


TRACKING_FLOOR = {"card": 4.6, "wide": 4.8}


def detect(im, profile, *, minimum_score=None):
    """Rank candidate outlines. The score is relative, not a probability."""
    if profile not in ("card", "wide"):
        raise ValueError(profile)
    if im.shape != (432, 768, 3) or im.dtype != np.uint8:
        raise ValueError("Expected a 768 x 432 RGB8 frame")
    q = quads(cv.resize(im, (384, 216), interpolation=cv.INTER_AREA), profile)
    if q is None:
        return
    # Limit interpolation buffers on busy backgrounds.
    f = np.concatenate([features(im, q[i : i + 256]) for i in range(0, len(q), 256)])
    (
        area,
        ratio,
        center,
        edge,
        weak,
        ends,
        endmin,
        light,
        dark,
        bright,
        bmin,
        sep,
        min_separation,
        pale,
        texture,
        cl,
        rem,
    ) = f.T
    # Rank complete, bright-edged objects above weaker partial regions.
    score = (
        2 * edge
        + weak
        + ends
        + endmin * 0.5
        + light
        + dark * 0.3
        + 0.8 * bright
        + 0.35 * bmin
        + 1.8 * area
        - 1.3 * center
    )
    score += 1.1 * (sep - 1) + 0.8 * (min_separation - 1) + 0.35 * (cl - 1)
    if profile == "card":
        score -= 2 * abs(ratio - 0.655) + 0.6 * pale + rem * 0.5
    else:
        score += 1.5 * area - 1.5 * center - 0.8 * texture - 2 * np.clip(0.13 - area, 0, 1)
    idx = score.argmax()
    # Below the tracking floor, an observation cannot contribute to a shutter.
    floor = TRACKING_FLOOR[profile] if minimum_score is None else minimum_score
    if score[idx] < floor:
        return None
    p = q[idx]
    return Outline(
        p,
        float(score[idx]),
        area[idx],
        ratio[idx],
        center[idx],
        weak[idx],
        min_separation[idx],
        pale[idx],
        texture[idx],
        cl[idx],
        *highlights(im, p),
    )


def highlights(im, p):
    # Estimate a connected clipped patch in page space. This is conservative
    # on bright stock and cannot distinguish all reflections from white ink.
    x = p * 2
    lens = length(x[1] - x[0]), length(x[2] - x[1])
    scale = 225 / max(lens)
    w, h = np.maximum(45, np.round(np.array(lens) * scale).astype(int))
    M = cv.getPerspectiveTransform(x.astype("f"), np.array([[0, 0], [w, 0], [w, h], [0, h]], "f"))
    warp = cv.warpPerspective(im, M, (w, h))
    low = np.min(warp, axis=2)
    mask = cv.morphologyEx((low >= 242).astype("uint8"), cv.MORPH_OPEN, np.ones((5, 5), np.uint8))
    _, _, stats, _ = cv.connectedComponentsWithStats(mask, connectivity=8)
    # Thin reflections can vanish under the opening. Check for unusually
    # bright streaks against a darker page even when they are disconnected.
    bright = float((low >= 232).mean())
    streaks = bright if bright > 0.015 and np.median(low) < 155 else 0.0
    return float(stats[1:, cv.CC_STAT_AREA].max(initial=0) / mask.size), streaks


def quality(outline, profile):
    """Explain why an outline cannot be used, independently of camera motion."""
    if profile not in ("card", "wide"):
        raise ValueError(profile)
    if outline is None:
        return "missing"
    o = outline
    margin = np.minimum(o.corners, GRID - o.corners).min()
    if o.highlight > 0.05 or o.streaks > 0.015:
        return "highlight"
    if profile == "card":
        if margin < 2 or not 0.45 < o.ratio < 0.86:
            return "border"
        if o.separation < 0.40:
            return "interior"
        if o.score < 5.3 or o.weakest_edge < 0.53:
            return "weak"
    else:
        # A longer receipt can legitimately fill much less of the frame.
        if margin < 1 or o.offset > 0.18 or o.area < (0.10 if o.ratio < 0.48 else 0.25):
            return "border"
        if o.separation < 0.70 or o.pale_background > 0.80 or o.edge_isolation < 0.80:
            return "interior"
        if o.ratio < 0.48:
            if o.score < 5.3 or o.weakest_edge < 0.60 or o.texture > 0.4:
                return "weak"
        elif (
            o.score < 5.25 or o.weakest_edge < 0.42 or o.texture > 0.60 or not 0.60 < o.ratio < 0.84
        ):
            return "weak"
    return "ok"


class Shutter:
    """Consume observations in order. Use a new instance for each video."""

    def __init__(self, profile):
        if profile not in ("card", "wide"):
            raise ValueError(profile)
        self.profile = profile
        self.history = deque(maxlen=4)

    def observe(self, outline):
        """Return a reason each frame. Only 'capture' admits the current frame."""
        reason = quality(outline, self.profile)
        if outline is None or outline.score < TRACKING_FLOOR[self.profile]:
            self.history.clear()
            return reason
        p = outline.corners
        if self.history:
            # Clockwise, long side first. Either end can appear first.
            p = min(
                (p, np.roll(p, 2, axis=0)),
                key=lambda x: np.linalg.norm(x - self.history[-1], axis=1).max(),
            )
        self.history.append(p)
        if reason != "ok":
            return reason
        if len(self.history) < self.history.maxlen:
            return "settling"
        # Permit modest common translation, but reject deformation or a sudden jump.
        h = np.array(self.history, dtype=np.float64)
        move = np.linalg.norm(np.diff(h.mean(axis=1), axis=0), axis=1).max()
        centered = h - h.mean(axis=1, keepdims=True)
        error = np.linalg.norm(centered - centered[-1], axis=2).max()
        if move > 10 or error > 7:
            return "moving"
        return "capture"
