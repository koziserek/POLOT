#!/usr/bin/env bash
# Build ArduPlane and ArduCopter for a flight controller board with
# ArduPilot's external AHRS driver (its InertialLabs backend) compiled in, so
# that the sim can feed the board every sensor over a serial port and fly it
# in the loop (crates/runtime/src/ardupilot_hitl.rs).
#
#   scripts/build-ardupilot-hitl.sh [BOARD]      default FlywooF405S-AIO
#
# ArduPilot leaves that driver out of boards with 1 MB of flash. The two
# files patches/ardupilot-hitl-plane.hwdef and -copter.hwdef put it back
# (given to its build as --extra-hwdef); to make room, the plane's build
# has no airspeed sensor through that port.
# Writes third_party/build/ardupilot_hitl_<BOARD>_{arduplane,arducopter}.apj
# (and .bin).
#
# NEVER RUN ON A BOARD: these builds have been compiled and nothing more.
# And unlike the Betaflight hardware-in-the-loop firmware, which never
# drives its motor pins, THIS IS ORDINARY ARDUPILOT: armed, it drives the
# motor and servo pins. Props off, no battery, before it goes near a craft.
#
# Needs scripts/build-ardupilot.sh to have been run (the pinned source and
# its Python environment), rsync, and the Arm compiler: with Nix installed
# and no arm-none-eabi-gcc on PATH it re-runs itself inside `nix shell`.
# The build is made in a copy of the source (third_party/ardupilot-hitl),
# so that third_party/ardupilot stays as it was fetched.
set -euo pipefail

BOARD=${1:-FlywooF405S-AIO}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
THIRD=${POLOT_THIRD_PARTY:-$ROOT/third_party}
SRC=$THIRD/ardupilot
VENV=$THIRD/ardupilot-venv
WORK=$THIRD/ardupilot-hitl
OUT=$THIRD/build
JOBS=$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)

warn() {
    echo "!! This firmware has NEVER RUN ON A BOARD."
    echo "!! Unlike the Betaflight hardware-in-the-loop firmware it CAN DRIVE THE MOTOR PINS:"
    echo "!! props off and no battery whenever a board with it is powered."
}

if ! command -v arm-none-eabi-gcc >/dev/null && command -v nix >/dev/null; then
    exec nix shell nixpkgs#gcc-arm-embedded-13 nixpkgs#python3 nixpkgs#git nixpkgs#rsync nixpkgs#gnumake -c "$0" "$@"
fi
[ -d "$SRC/.git" ] && [ -x "$VENV/bin/python" ] \
    || { echo "run scripts/build-ardupilot.sh first: no ArduPilot source at $SRC"; exit 1; }

warn
echo "== Copying ArduPilot's source to $WORK"
mkdir -p "$WORK" "$OUT"
rsync -a --delete --exclude /build "$SRC/" "$WORK/"
cd "$WORK"
LOG=$OUT/build-ardupilot-hitl-$BOARD.log
: >"$LOG"
for vehicle in plane copter; do
    echo "== Building Ardu${vehicle^} for $BOARD with the external AHRS driver"
    PATH="$VENV/bin:$PATH" ./waf configure --board "$BOARD" \
        --extra-hwdef "$ROOT/patches/ardupilot-hitl-$vehicle.hwdef" >>"$LOG" 2>&1 \
        || { tail -30 "$LOG"; exit 1; }
    PATH="$VENV/bin:$PATH" ./waf "$vehicle" -j"$JOBS" >>"$LOG" 2>&1 \
        || { tail -30 "$LOG"; exit 1; }
    for kind in apj bin; do
        cp "build/$BOARD/bin/ardu$vehicle.$kind" "$OUT/ardupilot_hitl_${BOARD}_ardu$vehicle.$kind"
    done
    grep '^bin/ardu' "$LOG" | tail -1
    echo "Built $OUT/ardupilot_hitl_${BOARD}_ardu$vehicle.apj"
done
warn
