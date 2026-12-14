#!/usr/bin/env python3
"""Serve a folder of map tiles (z/x/y.png) to QGroundControl.

serve.py <tiles dir> [port]

QGroundControl asks for every zoom up to 23 and shows nothing where a tile is missing. So: a zoom finer than
the folder has is cut from the finest tile there and enlarged (this needs Pillow), and anywhere the map does
not reach gets a plain green tile.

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


def tile(z, x, y):
    path = os.path.join(ROOT, str(z), str(x), "%d.png" % y)
    if os.path.isfile(path):
        data = open(path, "rb").read()
        if Image is None:
            return data
        # Clear edges of the map are laid on the green.
        picture = Image.open(io.BytesIO(data))
        if picture.mode != "RGBA" or picture.getextrema()[3][0] == 255:
            return data
        under = Image.new("RGBA", picture.size, GRASS + (255,))
        under.alpha_composite(picture)
        out = io.BytesIO()
        under.convert("RGB").save(out, "PNG")
        return out.getvalue()
    if z > FINEST and Image is not None and z - FINEST <= 4:
        shift = z - FINEST
        path = os.path.join(ROOT, str(FINEST), str(x >> shift), "%d.png" % (y >> shift))
        if os.path.isfile(path):
            side = 256 >> shift
            left, top = (x & ((1 << shift) - 1)) * side, (y & ((1 << shift) - 1)) * side
            under = Image.new("RGBA", (256, 256), GRASS + (255,))
            under.alpha_composite(Image.open(path).convert("RGBA"))
            part = under.crop((left, top, left + side, top + side)).resize((256, 256), Image.BICUBIC)
            out = io.BytesIO()
            part.convert("RGB").save(out, "PNG")
            return out.getvalue()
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


print("tiles from %s (finest zoom %d%s) at http://localhost:%d/{z}/{x}/{y}.png" % (
    ROOT, FINEST, "" if Image else "; no Pillow: finer zooms come out plain", PORT), flush=True)
ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
