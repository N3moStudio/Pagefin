"""Experimental offline OpenCV comparison. This is never bundled into Pagefin."""
import sys
import cv2 as cv
import numpy as np

cv.setNumThreads(1)
width, height = 384, 216
kernel = np.ones((3,3), np.uint8)

def detect(frame):
    smooth = cv.GaussianBlur(frame, (5,5), 0)
    for low, high in [(25,65), (7,19)]:
        edges = cv.Canny(smooth, low, high, L2gradient=True)
        closed = cv.morphologyEx(edges, cv.MORPH_CLOSE, kernel, iterations=2)
        contours = cv.findContours(closed, cv.RETR_LIST, cv.CHAIN_APPROX_SIMPLE)[0]
        for c in sorted(contours, key=cv.contourArea, reverse=True):
            if cv.contourArea(c) < width*height*.055:
                break
            hull = cv.convexHull(c)
            if cv.contourArea(c) < .80*cv.contourArea(hull):
                continue
            poly = cv.approxPolyDP(hull, .032*cv.arcLength(hull, True), True).reshape(-1,2)
            if len(poly) != 4 or np.any(poly<2) or np.any(poly>=[width-2,height-2]):
                continue
            side = np.roll(poly,1,axis=0)-poly
            if min(np.linalg.norm(side,axis=1)) < 38:
                continue
            pts = np.roll(poly, -np.argmin(poly.sum(axis=1)),axis=0)
            if cv.contourArea(pts,oriented=True)<0:
                pts=pts[[0,3,2,1]]
            return pts/[width,height]
    return None

if __name__ == "__main__":
    while data := sys.stdin.buffer.read(width*height):
        pts = detect(np.frombuffer(data, dtype=np.uint8).reshape(height,width))
        print("-" if pts is None else " ".join(map(str,pts.flat)), flush=True)
