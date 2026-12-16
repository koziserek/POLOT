#!/usr/bin/env bash
# Fetch ArduPilot at a pinned release and build ArduCopter's and ArduPlane's
# SITL executables into third_party/build. POLOT starts it with `--model JSON`
# and plays the simulator to it (crates/runtime/src/ardupilot.rs).
#
# Needs git, gcc, python3 (with venv) and rsync. With Nix installed and no
# gcc on PATH it re-runs itself inside `nix shell`. The first run downloads
# about 1 GB and takes some minutes.
set -euo pipefail

# Copter-4.7.3
REV=d9c5097c3d8333435712ffed86bca8ce00c4bb46
ROOT=$(cd "$(dirname "$0")/.." && pwd)
# Where the sources and what is built from them go: third_party/ here, or
# the folder POLOT_THIRD_PARTY names (the flake builds into the user's data
# folder, this one being read-only there).
THIRD=${POLOT_THIRD_PARTY:-$ROOT/third_party}
SRC=$THIRD/ardupilot
OUT=$THIRD/build
JOBS=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)

if ! command -v gcc >/dev/null && command -v nix >/dev/null; then
    exec nix shell nixpkgs#gcc nixpkgs#python3 nixpkgs#git nixpkgs#rsync nixpkgs#gnumake -c "$0" "$@"
fi

if [ ! -d "$SRC/.git" ]; then
    git init -q "$SRC"
    git -C "$SRC" remote add origin https://github.com/ArduPilot/ardupilot.git
fi
if [ "$(git -C "$SRC" rev-parse -q --verify HEAD 2>/dev/null)" != "$REV" ]; then
    git -C "$SRC" fetch -q --depth 1 origin "$REV"
    git -C "$SRC" checkout -q -f FETCH_HEAD
fi
echo "== Fetching ArduPilot's submodules"
git -C "$SRC" submodule update -q --init --recursive --depth 1

# The build's own Python needs: kept apart from the system's.
VENV=$THIRD/ardupilot-venv
if [ ! -x "$VENV/bin/python" ]; then
    python3 -m venv "$VENV"
fi
"$VENV/bin/pip" install -q empy==3.3.4 pexpect future setuptools dronecan

mkdir -p "$OUT"
cd "$SRC"
echo "== Building ArduCopter SITL"
PATH="$VENV/bin:$PATH" ./waf configure --board sitl >"$OUT/build-ardupilot.log" 2>&1 \
    || { tail -30 "$OUT/build-ardupilot.log"; exit 1; }
PATH="$VENV/bin:$PATH" ./waf copter -j"$JOBS" >>"$OUT/build-ardupilot.log" 2>&1 \
    || { tail -30 "$OUT/build-ardupilot.log"; exit 1; }
cp build/sitl/bin/arducopter "$OUT/arducopter"
cp Tools/autotest/default_params/copter.parm "$OUT/arducopter-defaults.parm"
echo "== Building ArduPlane SITL"
PATH="$VENV/bin:$PATH" ./waf plane -j"$JOBS" >>"$OUT/build-ardupilot.log" 2>&1 \
    || { tail -30 "$OUT/build-ardupilot.log"; exit 1; }
cp build/sitl/bin/arduplane "$OUT/arduplane"
cp Tools/autotest/models/plane.parm "$OUT/arduplane-defaults.parm"
echo "== Building ArduCopter SITL for a traditional helicopter"
PATH="$VENV/bin:$PATH" ./waf heli -j"$JOBS" >>"$OUT/build-ardupilot.log" 2>&1 \
    || { tail -30 "$OUT/build-ardupilot.log"; exit 1; }
cp build/sitl/bin/arducopter-heli "$OUT/arducopter-heli"
cp Tools/autotest/default_params/copter-heli.parm "$OUT/arducopter-heli-defaults.parm"
echo "== Done: $OUT/arducopter, $OUT/arduplane, $OUT/arducopter-heli"
