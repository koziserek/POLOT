#!/usr/bin/env bash
# Build Betaflight for your own flight controller with hardware in the loop
# (patches/betaflight-hitl.patch): the sim flies it over USB, sending it the
# craft's gyro, accelerometer and motor speeds in place of its own and
# taking its motor outputs, which it never sends to its motor pins. Such a
# build is for the sim only: it cannot fly a real craft.
#
#   scripts/build-betaflight-hitl.sh [--flyable] BOARD...   e.g. FLYWOOF405S_AIO
#
# With --flyable, a build that does either: ordinary Betaflight that flies a
# real craft when powered up, restarting into hardware in the loop (its
# motors then not set up at all) when the sim asks. EXPERIMENTAL: not flown.
# Written as betaflight_hitl_flyable_<BOARD>.hex.
#
# BOARD is the board's name as Betaflight's `version` command gives it
# (`board_name`); several are built one after another, and one that does
# not build (too big for its flash, say) is reported and passed over.
# Writes third_party/build/betaflight_hitl_<BOARD>.hex;
# flash it with scripts/fc-image.sh flash (back the board up first:
# scripts/fc-image.sh backup), then paste your settings back in (the
# backup's diff_all.txt). STM32F4 boards are what it has been tried on.
#
# Uses Betaflight's own build: its pinned Arm toolchain (fetched into the
# source tree by `make arm_sdk_install`; on NixOS it runs through nix-ld)
# and its board configs (`make configs`). With Nix installed and no make
# on PATH it re-runs itself inside `nix shell`.
set -euo pipefail
ARGS=("$@")

TAG=2026.12.2
KIND=hitl
FLAGS=-DUSE_HITL
if [ "${1:-}" = --flyable ]; then
    KIND=hitl_flyable
    FLAGS="-DUSE_HITL -DUSE_HITL_FLIGHT"
    shift
fi
[ $# -gt 0 ] || { echo "usage: $0 [--flyable] BOARD... (the board_name Betaflight's version command gives)"; exit 2; }
ROOT=$(cd "$(dirname "$0")/.." && pwd)
THIRD=${POLOT_THIRD_PARTY:-$ROOT/third_party}
SRC=$THIRD/betaflight-fc
OUT=$THIRD/build
JOBS=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)

if ! command -v make >/dev/null && command -v nix >/dev/null; then
    exec nix shell nixpkgs#gnumake nixpkgs#python3 nixpkgs#git nixpkgs#openssl nixpkgs#curl \
        nixpkgs#gnutar nixpkgs#xz -c "$0" ${ARGS[@]+"${ARGS[@]}"}
fi

if [ ! -d "$SRC/.git" ]; then
    git clone -q --depth 1 --branch "$TAG" https://github.com/betaflight/betaflight.git "$SRC"
fi
# The pinned release, then our patch.
git -C "$SRC" fetch -q --depth 1 origin tag "$TAG"
git -C "$SRC" checkout -q -f "$TAG"
git -C "$SRC" clean -q -fd src
# Its new files marked as to be added, so that `git diff` there gives the
# whole patch back (after changing the source: git diff > patches/betaflight-hitl.patch).
git -C "$SRC" apply --intent-to-add "$ROOT/patches/betaflight-hitl.patch"

mkdir -p "$OUT"
cd "$SRC"
[ -d src/config ] || make configs >/dev/null
ls tools/arm-gnu-toolchain-* >/dev/null 2>&1 || make arm_sdk_install >/dev/null

# Make does not track compiler flags: from scratch, so that nothing built
# without USE_HITL is linked in.
find obj -mindepth 2 -maxdepth 2 -type d -path 'obj/main/*' -exec rm -rf {} + 2>/dev/null || true
failed=""
for BOARD in "$@"; do
    echo "== Building Betaflight $TAG for $BOARD with hardware in the loop"
    if make -j"$JOBS" CONFIG="$BOARD" EXTRA_FLAGS="$FLAGS" >"$OUT/build-$KIND-$BOARD.log" 2>&1; then
        hex=$(ls -t obj/betaflight_"$TAG"_*_"$BOARD".hex | head -n 1)
        cp "$hex" "$OUT/betaflight_${KIND}_$BOARD.hex"
        echo "Built $OUT/betaflight_${KIND}_$BOARD.hex"
    else
        tail -5 "$OUT/build-$KIND-$BOARD.log"
        failed="$failed $BOARD"
    fi
done
if [ -n "$failed" ]; then
    echo "Not built:$failed"
    exit 1
fi
