#!/usr/bin/env python3
"""Set the oldest macOS a Mach-O library says it needs (LC_BUILD_VERSION).

    macos_min_version.py LIBRARY 11.0

Every kind of processor in the file is changed. Its signature, if it has
one, no longer fits afterwards: sign it again.
"""
import struct
import sys

LC_BUILD_VERSION = 0x32

path, version = sys.argv[1:]
major, minor = (int(n) for n in version.split("."))
data = bytearray(open(path, "rb").read())

starts = [0]
if data[:4] == b"\xca\xfe\xba\xbe":
    count = struct.unpack_from(">I", data, 4)[0]
    starts = [struct.unpack_from(">I", data, 8 + 20 * i + 8)[0] for i in range(count)]
changed = 0
for start in starts:
    if struct.unpack_from("<I", data, start)[0] != 0xFEEDFACF:
        sys.exit(f"{path}: not a 64-bit Mach-O file")
    commands = struct.unpack_from("<I", data, start + 16)[0]
    at = start + 32
    for _ in range(commands):
        kind, size = struct.unpack_from("<II", data, at)
        if kind == LC_BUILD_VERSION:
            struct.pack_into("<I", data, at + 12, major << 16 | minor << 8)
            changed += 1
        at += size
if changed != len(starts):
    sys.exit(f"{path}: {changed} of {len(starts)} parts have a build version")
open(path, "wb").write(data)
