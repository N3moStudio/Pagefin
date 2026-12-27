"""Experimental camera shutter for the RGB replay. No labels or timestamps as inputs."""
from collections import deque

import cv2 as cv
import numpy as np
from PIL import Image

from metrics import steady

cv.setNumThreads(1)
GRID = np.array([384., 216.])
UNIT = np.array([[0, 0], [1, 0], [1, 1], [0, 1]], dtype=np.float32)


def geometry(p):
    """Back-project two axes using the same approximate focal length as detector.cpp."""
    matrix = cv.getPerspectiveTransform(UNIT, p.astype(np.float32))
    axes = np.array([[1., 0., -192.], [0., 1., -108.], [0., 0., 330.24]]) @ matrix[:, :2]
    x, y = np.linalg.norm(axes, axis=0)
    if min(x, y) < 1e-6:
        return np.inf, np.inf
    return abs(axes[:, 0] @ axes[:, 1]) / (x * y), x / y


def interior(gray, p, fraction):
    mask = np.zeros(gray.shape, np.uint8)
    hull = (fraction * p + (1 - fraction) * p.mean(axis=0)) * 2
    cv.fillConvexPoly(mask, hull.round().astype(np.int32), 255)
    return mask


def contrast(gray, p):
    # A capped Laplacian prevents one dark object on a blurry page from
    # dominating the score. Only consider reasonably bright interior pixels.
    bright = cv.GaussianBlur(gray, (5, 5), 0) > 130
    valid = (interior(gray, p, .87) > 0) & bright
    if valid.sum() < 500:
        return 0.
    edges = np.abs(cv.Laplacian(gray, cv.CV_32F)[valid])
    return np.minimum(edges, 45).mean()


def estimate(previous, current, p):
    """Track print features between two frames. Reject sparse or inconsistent motion."""
    u = cv.goodFeaturesToTrack(previous, 120, .02, 8, mask=interior(previous, p, .90), blockSize=5)
    if u is None or len(u) < 15:
        return None
    v, status, errors = cv.calcOpticalFlowPyrLK(previous, current, u, None, winSize=(17, 17), maxLevel=2)
    valid = (status.ravel() == 1) & (errors.ravel() < 22)
    if valid.sum() < 12:
        return None
    src = u[valid].reshape(-1, 2) * .5
    dst = v[valid].reshape(-1, 2) * .5
    matrix, inliers = cv.estimateAffinePartial2D(src, dst, ransacReprojThreshold=1.5)
    if matrix is None or inliers.sum() < 12 or inliers.mean() < .60:
        return None
    return matrix


def registered(history, sharpness):
    """Require four detections. Check prior outlines in the current camera view."""
    pages = np.array([p for p, _, _ in history])
    current = pages[-1]
    aligned = pages.copy()
    speed = 0.
    for i in range(1, 4):
        matrix = estimate(history[i-1][1], history[i][1], pages[i-1])
        if matrix is None:
            return None
        aligned[:i] = aligned[:i] @ matrix[:, :2].T + matrix[:, 2]
        speed = max(speed, np.linalg.norm(aligned[i-1] - pages[i-1], axis=1).mean())
    travel = np.linalg.norm(aligned - pages, axis=2).mean(axis=1).max()
    skew, ratio = geometry(current)
    error = skew + abs(ratio - .7071)
    if speed > 6 or travel > 14:
        return None
    # Only let a slow, fully supported motion rescue an edge fit. An
    # isolated jump on a narrow card has no printed page prior.
    if any(mode == "edge" for _, _, mode in history):
        if np.linalg.norm(aligned[:-1] - current, axis=2).max() <= 4:
            return "registered"
        return None
    if error > .11:
        return None

    residuals = np.linalg.norm(aligned[:-1] - current, axis=2)
    # Stronger detail is required when any one fit disagrees substantially.
    if sharpness < (10.5 if residuals.max() > 9 else 8):
        return None
    if residuals.max() <= 6:
        return "registered"

    # Allow one transient bad fit if two complete predictions independently
    # agree with the newest one and it is close to the four-frame median.
    consensus = np.median(aligned, axis=0)
    if (speed <= 4 and (residuals.max(axis=1) <= 6).sum() >= 2
            and np.linalg.norm(current - consensus, axis=1).max() < 3):
        return "consensus"

    # A single corner can jump off an underlying sheet onto the top sheet.
    # Require the other three corners in every prior frame, strong details,
    # and an improvement toward an orthogonal A-series sheet.
    if sharpness >= 10.5 and (residuals.max(axis=0) <= 6).sum() == 3 and abs(ratio - .7071) < .03:
        previous = [geometry(p) for p in pages[:-1]]
        if error + .04 < np.mean([s + abs(r - .7071) for s, r in previous]):
            return "realigned"
    return None


def continues_outside(gray, page):
    """Detect a textured panel continuing along only one side of an edge fit."""
    fractions = []
    along = np.linspace(.05, .95, 100)
    for a, b in zip(page, np.roll(page, -1, axis=0)):
        edge = b - a
        normal = np.array([edge[1], -edge[0]]) / np.linalg.norm(edge)
        samples = a + edge * along[None, :, None] + normal * np.arange(4, 11)[:, None, None]
        strip = cv.remap(gray, (samples * 2).astype(np.float32), None, cv.INTER_LINEAR,
                         borderMode=cv.BORDER_REPLICATE)
        fractions.append((np.ptp(strip, axis=0) > 20).mean())
    return max(fractions) - np.median(fractions) > .20


class Shutter:
    """Reset per clip. The shutter can only select the newest frame."""
    def __init__(self):
        self.history = deque(maxlen=4)
        self.reason = None

    def update(self, points, mode, rgb=None, gray=None):
        self.reason = None
        if not points:
            self.history.clear()
            return False
        if gray is None:
            gray = np.asarray(Image.frombytes("RGB", (768, 432), rgb).convert("L"))
        page = np.array(points) * GRID
        self.history.append((page, gray, mode))
        if len(self.history) < 4:
            return False
        skew, aspect = geometry(page)
        # Leave a visible border. Avoid small internal panels and slivers.
        ratio = min(aspect, 1 / max(aspect, 1e-6))
        if np.minimum(page, GRID - page).min() < 6 or skew > .15 or not .58 <= ratio <= .85:
            return False
        printed = mode in ("print", "tracked")
        detail = contrast(gray, page)
        if printed:
            center = cv.pointPolygonTest(page.astype(np.float32), (192., 108.), True)
            area = cv.contourArea(page.astype(np.float32)) / np.prod(GRID)
            # Small, peripheral boxes within a poster can resemble a page.
            # Allow a crisp, high-detail sheet even if it is off center.
            if detail < 7.5 or (detail < 14 and (center < 0 or area < .10)):
                return False
            if ratio < .64 and (center < 15 or detail < 9 or area < .15):
                return False
        elif continues_outside(gray, page):
            return False
        if steady([p / GRID for p, _, _ in self.history]):
            self.reason = "steady"
        elif detail >= 8:
            self.reason = registered(self.history, detail)
        return self.reason is not None
