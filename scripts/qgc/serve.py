#!/usr/bin/env python3
"""Serve a folder of map tiles (z/x/y.webp or z/x/y.png) to QGroundControl.

serve.py <tiles dir> [port]

QGroundControl asks for every zoom up to 23 and shows nothing where a tile is missing. So: a zoom finer than
the folder has is cut from the finest tile there and enlarged (this needs Pillow), and anywhere the map does
not reach gets a plain green tile.

QGroundControl is handed PNG whatever the folder holds: its releases up to 5.1 show a tile only if it is PNG,
JPEG or GIF. A WebP tile (what scripts/qgc-map.sh makes now) is turned into a PNG as it is asked for, which
needs Pillow too; a PNG tile of an older set goes out as it is.

In QGroundControl the server's address is  http://localhost:<port>/{z}/{x}/{y}.png"""
import io, os, struct, sys, zlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

try:
    from PIL import Image
except ImportError:
    Image = None

ROOT = sys.argv[1]
PORT = int(sys.argv[2]) if len(sys.argv) > 2 else 8123
FINEST = max((int(n) for n in os.listdir(ROOT) if n.isdigit()), default=0)
GRASS = (62, 74, 40)


def plain_png(colour):
    row = b"\x00" + bytes(colour) * 256
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 256, 256, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(row * 256, 9)) + chunk(b"IEND", b""))


PLAIN = plain_png(GRASS)


def file_of(z, x, y):
    """The tile's file: WebP, or PNG as older sets are. None if the folder has neither."""
    for ending in (".webp", ".png"):
        path = os.path.join(ROOT, str(z), str(x), "%d%s" % (y, ending))
        if os.path.isfile(path):
            return path
    return None


def png_of(picture):
    out = io.BytesIO()
    picture.save(out, "PNG")
    return out.getvalue()


def tile(z, x, y):
    path = file_of(z, x, y)
    if path is not None:
        data = open(path, "rb").read()
        webp = path.endswith(".webp")
        if Image is None:
            if webp:
                raise OSError("a WebP tile and no Pillow")
            return data
        # Clear edges of the map are laid on the green.
        picture = Image.open(io.BytesIO(data))
        if picture.mode != "RGBA" or picture.getextrema()[3][0] == 255:
            return png_of(picture.convert("RGB")) if webp else data
        under = Image.new("RGBA", picture.size, GRASS + (255,))
        under.alpha_composite(picture)
        return png_of(under.convert("RGB"))
    if z > FINEST and Image is not None and z - FINEST <= 4:
        shift = z - FINEST
        path = file_of(FINEST, x >> shift, y >> shift)
        if path is not None:
            side = 256 >> shift
            left, top = (x & ((1 << shift) - 1)) * side, (y & ((1 << shift) - 1)) * side
            under = Image.new("RGBA", (256, 256), GRASS + (255,))
            under.alpha_composite(Image.open(path).convert("RGBA"))
            part = under.crop((left, top, left + side, top + side)).resize((256, 256), Image.BICUBIC)
            return png_of(part.convert("RGB"))
    return PLAIN


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        try:
            z, x, y = self.path.split("?")[0].strip("/").split("/")
            data = tile(int(z), int(x), int(y.split(".")[0]))
        except (ValueError, OSError):
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Content-Type", "image/png")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-cache")
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *args):
        pass


if Image is None and any(n.endswith(".webp") for _, _, names in os.walk(os.path.join(ROOT, str(FINEST))) for n in names):
    sys.exit("the tiles in %s are WebP, and QGroundControl is handed PNG: this needs Pillow (scripts/qgc-map.sh serve fetches it)" % ROOT)

print("tiles from %s (finest zoom %d%s) at http://localhost:%d/{z}/{x}/{y}.png" % (
    ROOT, FINEST, "" if Image else "; no Pillow: finer zooms come out plain", PORT), flush=True)
ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
