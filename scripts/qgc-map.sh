#!/usr/bin/env bash
# The Citadel as a map for QGroundControl: drawn from straight above at
# 10 cm to the pixel and cut into tiles, into dist/qgc/citadel/tiles.
#
#   scripts/qgc-map.sh            draw and cut (some minutes, 59 MB)
#   scripts/qgc-map.sh serve      serve the tiles to QGroundControl
#   scripts/qgc-map.sh minimap    Citadel v2 for the game's minimap (some
#                                 minutes, 25 MB), into dist/minimap/citadel_v2
#
# The first is the generated citadel, which is what QGroundControl plans
# over. Citadel v2 is that city changed by hand and dressed: the game's
# minimap shows it from tiles of its own (godot/minimap_ground.gd), drawn
# the same way at midday under a clear sky and with no shadows, cut the same way to zoom 20
# (10 cm to the pixel, all the minimap can use). It needs
# godot/maps/citadel_v2/fab, as v2 does.
#
# Both sets are kept as WebP at quality 90, a sixteenth of what they are
# as PNG (the citadel's was 760 MB). QGroundControl shows only PNG, JPEG
# and GIF: the map servers (scripts/qgc/serve.py, godot/map_server.gd)
# hand it each tile as a PNG, made as it is asked for.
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

if [ "${1:-}" = minimap ]; then
    [ -d "$ROOT/godot/maps/citadel_v2/fab" ] || { echo "no godot/maps/citadel_v2/fab: Citadel v2 cannot be drawn" >&2; exit 1; }
    PIECES=$ROOT/dist/qgc/citadel_v2/pieces
    TILES=$ROOT/dist/minimap/citadel_v2
    mkdir -p "$PIECES"
    # What moves is left off the map: the smoke and the birds.
    POLOT_PROPS=flags,fire,laundry,street,works,mills,fields,boats,siege \
        godot --audio-driver Dummy --path "$ROOT/godot" -s "$ROOT/scripts/qgc/overhead.gd" -- \
        res://maps/citadel_v2.tscn "$PIECES" -560 873.6 -614.4 614.4 0.1 noon clear
    # (Cut anew: no tile of an older drawing is left among them.)
    [ ! -d "$TILES" ] || find "$TILES" -depth -delete
    python3 "$ROOT/scripts/qgc/tiles.py" "$PIECES" "$TILES" -560 -614.4 0.1 13 20 webp:90
    echo
    echo "The minimap over Citadel v2 now shows these: $TILES"
    exit 0
fi
mkdir -p "$OUT/pieces"
# West to east and north to south, in the map's metres: the city, the
# barbican and the roads' meeting before it.
godot --audio-driver Dummy --path "$ROOT/godot" -s "$ROOT/scripts/qgc/overhead.gd" -- \
    res://maps/citadel.tscn "$OUT/pieces" -560 873.6 -614.4 614.4 0.1 12
# (Cut anew: no tile of an older cutting, PNG as they were, is left among them.)
[ ! -d "$OUT/tiles" ] || find "$OUT/tiles" -depth -delete
python3 "$ROOT/scripts/qgc/tiles.py" "$OUT/pieces" "$OUT/tiles" -560 -614.4 0.1 13 21 webp:90 whole
echo
echo "Now:  scripts/qgc-map.sh serve"
echo "and in QGroundControl give the map server as  http://localhost:$PORT/{z}/{x}/{y}.png"
