"""Write camera buffers for check_buffer.cpp. Set PYTHONPATH=scripts/replay/live."""
import sys
import cv2 as cv
from conditions import samples
from print_checks import ticket, lookalike


def cases():
    for i in range(4):
        for k in ("even", "pale", "busy", "dim", "tilt", "shadow", "receipt", "receipt-wide",
                  "receipt-blank", "glare", "partial", "empty"):
            yield next(samples(k, 1600 + i))
        for k in ("framed", "muted", "bare", "partial", "empty", "blank"):
            yield next(ticket(k, 4410 + i))
        for k in ("clutter", "reflection", "rim", "low_noise"):
            yield next(lookalike(k, 4910 + i))


if __name__ == "__main__":
    for rgb, _ in cases():
        pixels = cv.cvtColor(cv.rotate(rgb, cv.ROTATE_90_CLOCKWISE), cv.COLOR_RGB2BGRA)
        sys.stdout.buffer.write(pixels.tobytes())
