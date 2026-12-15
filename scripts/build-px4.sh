#!/usr/bin/env bash
# Fetch PX4 at a pinned release and build its SITL executable. POLOT runs
# it from the build directory (third_party/px4/build/px4_sitl_default) and
# plays the simulator to it (crates/runtime/src/px4.rs).
#
# Needs git, gcc, cmake, ninja and python3 (with venv). With Nix installed
# and no cmake on PATH it re-runs itself inside `nix shell`. The first run
# downloads about 1 GB and takes some minutes.
set -euo pipefail

# v1.18.0
REV=e148285b4e272964ae94e7f8a35fdde23a04c638
ROOT=$(cd "$(dirname "$0")/.." && pwd)
# Where the sources and what is built from them go: third_party/ here, or
# the folder POLOT_THIRD_PARTY names (the flake builds into the user's data
# folder, this one being read-only there).
THIRD=${POLOT_THIRD_PARTY:-$ROOT/third_party}
SRC=$THIRD/px4
OUT=$THIRD/build

if ! command -v cmake >/dev/null && command -v nix >/dev/null; then
    exec nix shell nixpkgs#gcc nixpkgs#cmake nixpkgs#ninja nixpkgs#gnumake nixpkgs#python3 nixpkgs#git -c "$0" "$@"
fi

if [ ! -d "$SRC/.git" ]; then
    git init -q "$SRC"
    git -C "$SRC" remote add origin https://github.com/PX4/PX4-Autopilot.git
fi
# REV is the release's tag: compare the commit it points to.
WANT=$(git -C "$SRC" rev-parse -q --verify "$REV^{commit}" 2>/dev/null || true)
if [ -z "$WANT" ] || [ "$(git -C "$SRC" rev-parse -q --verify HEAD 2>/dev/null)" != "$WANT" ]; then
    git -C "$SRC" fetch -q --depth 1 origin "$REV"
    git -C "$SRC" checkout -q -f FETCH_HEAD
fi
# A shallow fetch brings no tags, and PX4 takes its version from `git
# describe`: without one it calls itself v0.0.0, and QGroundControl warns
# of an old, unsupported firmware. Name the release here.
git -C "$SRC" tag -f v1.18.0 HEAD >/dev/null
echo "== Fetching PX4's submodules"
git -C "$SRC" submodule update -q --init --recursive --depth 1

# The build's own Python needs: kept apart from the system's.
VENV=$THIRD/px4-venv
if [ ! -x "$VENV/bin/python" ]; then
    python3 -m venv "$VENV"
fi
"$VENV/bin/pip" install -q 'empy>=3.3,<4' jinja2 jsonschema kconfiglib lark packaging pyros-genmsg \
    pyyaml 'setuptools<=81.0.0' six toml numpy future cerberus nunavut sympy

mkdir -p "$OUT"
cd "$SRC"
echo "== Building PX4 SITL"
# PX4 settles its version when the build is configured: a build configured
# before the tag above was there calls itself v0.0.0 until configured again.
HEADER=build/px4_sitl_default/src/lib/version/build_git_version.h
if [ -f "$HEADER" ] && grep -q '"v0.0.0"' "$HEADER"; then
    rm -f build/px4_sitl_default/CMakeCache.txt
fi
PATH="$VENV/bin:$PATH" PX4_VERSION_OVERRIDE=1 make px4_sitl_default >"$OUT/build-px4.log" 2>&1 \
    || { tail -40 "$OUT/build-px4.log"; exit 1; }
test -x build/px4_sitl_default/bin/px4
echo "== Done: $SRC/build/px4_sitl_default/bin/px4"
