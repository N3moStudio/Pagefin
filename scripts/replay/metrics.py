"""Shared replay metrics for all Pagefin detector experiments."""
import math
from PIL import Image, ImageDraw

# IoU on a raster in the camera coordinate space. This is not the official
# competition score, which first projects both polygons into page coordinates.
def mask(points):
    image = Image.new("1", (768, 432))
    ImageDraw.Draw(image).polygon([(round(x*768), round(y*432)) for x,y in points], 1)
    return int.from_bytes(image.tobytes(), "big")

def steady(buffer):
    """Use only previous predictions. Never use ground truth to pick the shutter frame."""
    if len(buffer) < 4:
        return False
    return all(math.hypot((x-u)*384, (y-v)*216) <= 6
               for previous in list(buffer)[:-1]
               for (x,y),(u,v) in zip(previous,buffer[-1]))
