#!/usr/bin/env python3
"""Cut the overhead pieces of a POLOT map into web-map tiles (z/x/y.png, as OpenStreetMap numbers them).

tiles.py <pieces dir> <out dir> <x0> <z0> <metres per pixel> [min zoom] [max zoom] [png | webp[:quality]] [whole]

The pieces are piece_<col>_<row>.png, square, columns west to east from x0 and rows north to south from z0,
in the map's own metres (x east, z south). The map's origin is put on the globe where POLOT's PX4 and
ArduPilot links put it (crates/runtime/src/frames.rs).

The tiles are PNG unless `webp` is asked for (lossy, 90 unless said, with the PNG's clear edges): a
sixteenth of the size at 90, and what scripts/qgc-map.sh makes both its sets as. QGroundControl is still
handed PNG: the map servers (serve.py, godot/map_server.gd) turn each tile into one as it is asked for; the
game's minimap (godot/minimap_ground.gd) reads either. `whole` adds one picture of it all, whole.jpg, to
look at (PNG tiles always come with it)."""
import math, os, sys
from PIL import Image

Image.MAX_IMAGE_PIXELS = None
HOME_LAT, HOME_LON, EARTH = 47.397742, 8.545594, 6378137.0

def world_of(lat, lon):
    north = math.radians(lat - HOME_LAT) * EARTH
    east = math.radians(lon - HOME_LON) * EARTH * math.cos(math.radians(HOME_LAT))
    return east, -north

def latlon_of(x, z):
    return HOME_LAT + math.degrees(-z / EARTH), HOME_LON + math.degrees(x / (EARTH * math.cos(math.radians(HOME_LAT))))

def pixel_of(lat, lon, zoom):
    n = 256 * 2 ** zoom
    return (lon + 180.0) / 360.0 * n, (1.0 - math.asinh(math.tan(math.radians(lat))) / math.pi) / 2.0 * n

def latlon_of_pixel(px, py, zoom):
    n = 256 * 2 ** zoom
    return math.degrees(math.atan(math.sinh(math.pi * (1.0 - 2.0 * py / n)))), px / n * 360.0 - 180.0

def main():
    pieces, out, x0, z0, mpp = sys.argv[1], sys.argv[2], float(sys.argv[3]), float(sys.argv[4]), float(sys.argv[5])
    zmin = int(sys.argv[6]) if len(sys.argv) > 6 else 13
    zmax = int(sys.argv[7]) if len(sys.argv) > 7 else 21
    kind, _, quality = (sys.argv[8] if len(sys.argv) > 8 else "png").partition(":")
    if kind not in ("png", "webp"):
        sys.exit("tiles are png or webp, not " + kind)
    whole_too = kind == "png" or (len(sys.argv) > 9 and sys.argv[9] == "whole")
    names = [n for n in os.listdir(pieces) if n.startswith("piece_") and n.endswith(".png")]
    cols = 1 + max(int(n.split("_")[1]) for n in names)
    rows = 1 + max(int(n.split("_")[2].split(".")[0]) for n in names)
    side = Image.open(os.path.join(pieces, names[0])).size[0]
    whole = Image.new("RGB", (cols * side, rows * side))
    for n in names:
        c, r = int(n.split("_")[1]), int(n.split("_")[2].split(".")[0])
        whole.paste(Image.open(os.path.join(pieces, n)).convert("RGB"), (c * side, r * side))
    x1, z1 = x0 + cols * side * mpp, z0 + rows * side * mpp
    print("the map: x %.1f to %.1f, z %.1f to %.1f, %d x %d pixels" % (x0, x1, z0, z1, whole.size[0], whole.size[1]))
    north, west = latlon_of(x0, z0)
    south, east = latlon_of(x1, z1)
    print("on the globe: %.6f to %.6f north, %.6f to %.6f east" % (south, north, west, east))
    count = 0
    # The finest zoom straight from the picture, each tile by its own best-fitting straight mapping.
    ax, ay = pixel_of(north, west, zmax)
    bx, by = pixel_of(south, east, zmax)
    made = {}
    for ty in range(int(ay // 256), int(by // 256) + 1):
        for tx in range(int(ax // 256), int(bx // 256) + 1):
            def source(px, py):
                lat, lon = latlon_of_pixel(px, py, zmax)
                x, z = world_of(lat, lon)
                return (x - x0) / mpp, (z - z0) / mpp
            p00 = source(tx * 256, ty * 256)
            p10 = source(tx * 256 + 256, ty * 256)
            p01 = source(tx * 256, ty * 256 + 256)
            a, b = (p10[0] - p00[0]) / 256.0, (p01[0] - p00[0]) / 256.0
            d, e = (p10[1] - p00[1]) / 256.0, (p01[1] - p00[1]) / 256.0
            lo_x, hi_x = min(p00[0], p01[0]), max(p10[0], p10[0] + p01[0] - p00[0])
            lo_y, hi_y = min(p00[1], p10[1]), max(p01[1], p01[1] + p10[1] - p00[1])
            if hi_x <= 0 or hi_y <= 0 or lo_x >= whole.size[0] or lo_y >= whole.size[1]:
                continue
            tile = whole.transform((256, 256), Image.AFFINE, (a, b, p00[0], d, e, p00[1]), resample=Image.BICUBIC)
            # What lies outside the picture stays clear.
            alpha = Image.new("L", (256, 256), 255)
            if lo_x < 0 or lo_y < 0 or hi_x > whole.size[0] or hi_y > whole.size[1]:
                full = Image.new("L", whole.size, 255) if "full" not in made else made["full"]
                made["full"] = full
                alpha = full.transform((256, 256), Image.AFFINE, (a, b, p00[0], d, e, p00[1]), resample=Image.NEAREST, fillcolor=0)
            tile.putalpha(alpha)
            made[(zmax, tx, ty)] = tile
    made.pop("full", None)
    level = {k[1:]: v for k, v in made.items()}
    for zoom in range(zmax, zmin - 1, -1):
        for (tx, ty), tile in level.items():
            folder = os.path.join(out, str(zoom), str(tx))
            os.makedirs(folder, exist_ok=True)
            if kind == "webp":
                tile.save(os.path.join(folder, "%d.webp" % ty), quality=int(quality or 90), method=6)
            else:
                tile.save(os.path.join(folder, "%d.png" % ty), optimize=False)
            count += 1
        above = {}
        for (tx, ty), tile in level.items():
            key = (tx // 2, ty // 2)
            if key not in above:
                above[key] = Image.new("RGBA", (512, 512), (0, 0, 0, 0))
            above[key].paste(tile, ((tx % 2) * 256, (ty % 2) * 256))
        level = {k: v.resize((256, 256), Image.LANCZOS) for k, v in above.items()}
    print("%d tiles, zoom %d to %d, in %s" % (count, zmin, zmax, out))
    if whole_too:
        # (One picture of it all, to look at.)
        whole.resize((whole.size[0] // 4, whole.size[1] // 4), Image.LANCZOS).save(os.path.join(out, "whole.jpg"), quality=88)

main()
