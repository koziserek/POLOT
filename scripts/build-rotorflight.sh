#!/usr/bin/env bash
# Fetch Rotorflight (the Betaflight fork for RC helicopters) at a pinned
# revision and build its SITL executable into third_party/rotorflight/build/:
#
#   rotorflight_SITL.elf     separate process: sensor data in on UDP 9003,
#                            motors/servos out on UDP 9002, MSP and CLI on
#                            TCP 5761 and 5762 (RC too, as MSP_SET_RAW_RC)
#
# Pinned to master, not a release: the SITL target does not build in 4.6.0
# (the latest release) and was revived upstream only after it (PR #596).
# POLOT flies the helicopter with it (`--fc=rotorflight-sitl`, see docs/firmware.md).
#
# Needs git, make, gcc and python3. With Nix installed and no make on PATH it
# re-runs itself inside `nix shell`.
set -euo pipefail

REV=e8092cb4358e20d83dd930f688cbafd70120c282 # master, 2026-12-14 (4.7.0-dev)
ROOT=$(cd "$(dirname "$0")/.." && pwd)
THIRD=${POLOT_THIRD_PARTY:-$ROOT/third_party}
SRC=$THIRD/rotorflight/src
OUT=$THIRD/rotorflight/build
JOBS=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)

if ! command -v make >/dev/null && command -v nix >/dev/null; then
    exec nix shell nixpkgs#gnumake nixpkgs#gcc nixpkgs#python3 nixpkgs#git -c "$0" "$@"
fi

if [ ! -d "$SRC/.git" ]; then
    mkdir -p "$SRC"
    git init -q "$SRC"
    git -C "$SRC" remote add origin https://github.com/rotorflight/rotorflight-firmware.git
fi
if [ "$(git -C "$SRC" rev-parse -q --verify HEAD 2>/dev/null)" != "$REV" ]; then
    git -C "$SRC" fetch -q --depth 1 origin "$REV"
    git -C "$SRC" checkout -q -f FETCH_HEAD
fi
git -C "$SRC" checkout -q -f "$REV"
if [ "${1:-}" = "--fetch-only" ]; then
    exit 0
fi

mkdir -p "$OUT"
cd "$SRC"
echo "== Building Rotorflight SITL"
rm -rf obj/main
# Only the executable: the default goal goes on to make an Intel hex image
# for flashing, which means nothing for SITL. The makefile insists on an ARM
# cross-compiler before it knows the target is SITL (which then uses the host
# gcc); naming any existing folder as the ARM SDK gets past that check.
# Warnings are errors there, and GCC 16 finds a variable in cli.c that is
# only used in builds with custom defaults: keep that one a warning.
make TARGET=SITL ARM_SDK_DIR="$OUT" EXTRA_FLAGS="-Wno-error=unused-but-set-variable" \
    -j"$JOBS" obj/main/rotorflight_SITL.elf \
    >"$OUT/build-sitl.log" 2>&1 \
    || { tail -30 "$OUT/build-sitl.log"; exit 1; }
cp obj/main/rotorflight_SITL.elf "$OUT/rotorflight_SITL.elf"

echo "Done:"
ls -l "$OUT/rotorflight_SITL.elf"
