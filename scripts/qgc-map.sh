#!/usr/bin/env bash
# The Citadel as a map for QGroundControl: drawn from straight above at
# 10 cm to the pixel and cut into tiles, into dist/qgc/citadel/tiles.
#
#   scripts/qgc-map.sh            draw and cut (some minutes, 800 MB)
#   scripts/qgc-map.sh serve      serve the tiles to QGroundControl
#
# Needs godot and python3 with Pillow. Where either is missing and there is
# Nix, it fetches them itself and starts again with them.
# See "Missions with QGroundControl" in docs/autonomy.md.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT=$ROOT/dist/qgc/citadel
PORT=${PORT:-8123}

if { ! command -v godot >/dev/null || ! python3 -c 'import PIL' 2>/dev/null; } \
        && [ -z "${POLOT_QGC_IN_NIX:-}" ] && command -v nix >/dev/null; then
    echo "fetching godot and python3 with Pillow from nixpkgs..." >&2
    export POLOT_QGC_IN_NIX=1
    exec nix shell nixpkgs#godot -c nix shell --impure --expr \
        '((builtins.getFlake "nixpkgs").legacyPackages.${builtins.currentSystem}).python3.withPackages (ps: [ ps.pillow ])' \
        -c "$0" "$@"
fi

if [ "${1:-}" = serve ]; then
    exec python3 "$ROOT/scripts/qgc/serve.py" "$OUT/tiles" "$PORT"
fi

python3 -c 'import PIL' 2>/dev/null || { echo "python3 has no Pillow" >&2; exit 1; }
command -v godot >/dev/null || { echo "no godot on the path" >&2; exit 1; }
mkdir -p "$OUT/pieces"
# West to east and north to south, in the map's metres: the city, the
# barbican and the roads' meeting before it.
godot --path "$ROOT/godot" -s "$ROOT/scripts/qgc/overhead.gd" -- \
    res://maps/citadel.tscn "$OUT/pieces" -560 873.6 -614.4 614.4 0.1 12
python3 "$ROOT/scripts/qgc/tiles.py" "$OUT/pieces" "$OUT/tiles" -560 -614.4 0.1 13 21
echo
echo "Now:  scripts/qgc-map.sh serve"
echo "and in QGroundControl give the map server as  http://localhost:$PORT/{z}/{x}/{y}.png"
