"""Additional checks for cards moving over textured or light surfaces."""

from collections import deque

import cv2 as cv
import numpy as np

from capture_profiles import GRID, TRACKING_FLOOR, Shutter, detect


def consistent_motion(history, strong):
    """Fit scale, rotation and translation. Measure the remaining error at every corner."""
    q = np.asarray(history, dtype=np.float64)
    centers = q.mean(axis=1, keepdims=True)
    if np.linalg.norm(np.diff(centers, axis=0), axis=-1).max() > 18:
        return False
    centered = q - centers
    # Multiplication by a complex number is uniform scale plus in-plane rotation.
    # Fitting a full homography here would allow any four corners to agree.
    points = centered[:, :, 0] + 1j * centered[:, :, 1]
    energy = (np.abs(points) ** 2).sum(axis=1)
    if np.any(energy < 1):
        return False
    fit = (points[-1] * points.conj()).sum(axis=1) / energy
    if (
        np.max(np.abs(np.angle(fit))) > 0.17
        or np.any(np.abs(fit) < 0.915)
        or np.any(np.abs(fit) > 1.095)
    ):
        return False
    error = np.abs(fit[:, None] * points - points[-1]).max()
    return error <= (5.5 if strong else 3.5)


def enough_detail(rgb, corners):
    """Reject low-detail interiors and small blown-out patches in the extra capture path."""
    destination = np.array([[0, 0], [320, 0], [320, 200], [0, 200]], np.float32)
    transform = cv.getPerspectiveTransform((corners * 2).astype(np.float32), destination)
    page = cv.warpPerspective(rgb, transform, (320, 200))[10:-10, 10:-10]
    # A single local reflection can cover a number without occupying 5% of the page.
    clipped = (page.min(axis=2) >= 249).astype(np.uint8)
    if cv.distanceTransform(clipped, cv.DIST_L2, 3).max() > 9:
        return False
    gray = cv.cvtColor(page, cv.COLOR_RGB2GRAY)
    edges = cv.Canny(gray, 65, 155) > 0
    # Require structure in many places, away from the border. This is a
    # sharpness proxy and makes no assumptions about language or printed text.
    tiles = edges.reshape(6, 30, 10, 30).mean(axis=(1, 3))
    return (
        np.count_nonzero(tiles > 0.035) >= 20 and np.abs(cv.Laplacian(gray, cv.CV_32F)).mean() >= 3
    )


class CardRecovery:
    """Keep the original four-frame path and independently check a stricter geometric fit."""

    def __init__(self):
        self.original = Shutter("card")
        self.history = deque(maxlen=3)

    def read(self, rgb):
        outline = detect(rgb, "card", minimum_score=3.1)
        return outline, self.observe(outline, rgb)

    def observe(self, outline, rgb):
        o = outline
        baseline = o if o is not None and o.score >= TRACKING_FLOOR["card"] else None
        decision = self.original.observe(baseline)
        if (
            o is None
            or o.score < 3.1
            or o.separation < 0.43
            or o.weakest_edge < 0.35
            or not 0.52 < o.ratio < 0.79
            or o.area < 0.125
        ):
            self.history.clear()
            return decision

        p = o.corners
        if self.history:
            p = min(
                (p, np.roll(p, 2, axis=0)),
                key=lambda q: np.linalg.norm(q - self.history[-1], axis=1).max(),
            )
        self.history.append(p)
        if decision == "capture" or len(self.history) < 3:
            return decision
        if o.highlight > 0.05 or o.streaks > 0.015:
            return "highlight"
        if (
            o.score < 3.2
            or o.weakest_edge < 0.52
            or o.separation <= 0.53
            or not 0.56 < o.ratio < 0.765
            or o.area <= 0.13
        ):
            return decision

        # A printed panel inside a clipped document can remain stable too.
        # Require room on all four sides and tighter geometry than the main path.
        strong = o.weakest_edge >= 0.70
        if np.minimum(p, GRID - p).min() < (4 if strong else 6):
            return "border"
        edges = np.roll(p, -1, axis=0) - p
        sizes = np.linalg.norm(edges, axis=1)
        if np.any(sizes < 1) or np.max(np.abs(np.log(sizes[:2] / sizes[2:]))) >= 0.16:
            return "shape"
        vectors = edges / sizes[:, None]
        if np.max(np.abs((vectors * np.roll(vectors, 1, axis=0)).sum(axis=1))) >= 0.245:
            return "shape"
        if not consistent_motion(self.history, strong):
            return "moving"
        if not enough_detail(rgb, p):
            return "detail"
        return "capture"
