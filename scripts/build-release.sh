#!/bin/sh
# Make a build of POLOT to hand out: a folder that runs on an x86-64 Linux
# without Godot, Rust or this repository.
#   scripts/build-release.sh
# Writes dist/POLOT-linux/ and dist/POLOT-linux.tar.gz.
#
# What goes in: the game with its own maps, the Bistro if it has been
# fetched (scripts/fetch-bistro.sh; it more than doubles the size), the
# built-in flight controller, the Terrain3D plugin (built here if it is not
# yet: scripts/build-terrain3d.sh), and the music in Music/ if there is any. Not
# the scenery packs from Fab (godot/fab_assets: the citadels draw their own
# houses without them), and not the flight-controller firmwares. Citadel v2
# goes in with the copies of the Fab pieces it is built from, if they are
# there (godot/maps/citadel_v2/fab/, made by tools/bake_citadel_v2.gd and
# not in the repository); without them it is left off the start screen.
#
# Needs Nix (as the rest of this project does on this machine): it brings
# cargo-zigbuild, which links the library against glibc 2.31 so that it
# loads on systems older than the one it was built on (the Steam Runtime
# "sniper" has 2.31), and Godot's official export templates.
set -e
ROOT=$(cd "$(dirname "$0")/.." && pwd)
OUT=$ROOT/dist/POLOT-linux
cd "$ROOT"

echo "Building the library..."
nix shell nixpkgs#cargo nixpkgs#rustc nixpkgs#cargo-zigbuild nixpkgs#zig -c \
	cargo zigbuild -q --release -p polot-godot --target x86_64-unknown-linux-gnu.2.31 --target-dir target/portable

# Godot looks for its export templates in the user's data folder, under its
# own version's name.
VERSION=$(godot --version | sed 's/\.nixpkgs.*//; s/\.official.*//')
TEMPLATES=${XDG_DATA_HOME:-$HOME/.local/share}/godot/export_templates/$VERSION
if [ ! -e "$TEMPLATES/linux_release.x86_64" ]; then
	echo "Fetching Godot's export templates for $VERSION..."
	STORE=$(nix build --no-link --print-out-paths nixpkgs#godot-export-templates-bin | tail -1)
	mkdir -p "$(dirname "$TEMPLATES")"
	ln -sfn "$STORE/share/godot/export_templates/$VERSION" "$TEMPLATES"
fi

if [ -f godot/maps/citadel_v2/fab/present.tres ]; then
	echo "Citadel v2 goes in with its Fab pieces ($(du -sh godot/maps/citadel_v2/fab | cut -f1))."
else
	echo "No godot/maps/citadel_v2/fab: Citadel v2 will not be offered in this build."
fi

# Citadel v2's mountain is a Terrain3D height map: the plugin goes in.
if [ ! -e godot/addons/terrain_3d/bin/libterrain.linux.release.x86_64.so ]; then
	echo "Building the Terrain3D plugin..."
	scripts/build-terrain3d.sh
fi

echo "Exporting..."
rm -rf "$OUT"
mkdir -p "$OUT"
# Headless runs reorder the project file: put it back afterwards.
cp godot/project.godot "$ROOT/dist/project.godot.keep"
godot --headless --path godot --export-release Linux "$OUT/POLOT.x86_64" >"$ROOT/dist/export.log" 2>&1 || true
cp "$ROOT/dist/project.godot.keep" godot/project.godot
rm -f "$ROOT/dist/project.godot.keep"
[ -x "$OUT/POLOT.x86_64" ] && [ -s "$OUT/POLOT.pck" ] || { echo "The export failed: see dist/export.log"; tail -20 "$ROOT/dist/export.log"; exit 1; }
ls "$OUT"/libpolot_godot.so >/dev/null 2>&1 || { echo "The library was not exported: see dist/export.log"; exit 1; }

if [ -d Music ]; then
	cp -r Music "$OUT/Music"
fi
cp LICENSE "$OUT/LICENSE"
# The missions for QGroundControl (see the README there).
cp -r missions "$OUT/missions"
if [ -f godot/bistro/ATTRIBUTION ]; then
	# The level is CC BY 4.0: its credits go wherever it goes.
	if [ ! -f godot/bistro/Audio/silence.wav ] || [ "$(ls godot/bistro/Audio | grep -vc '^silence\.wav')" != 0 ]; then
		echo "The Bistro was fetched with its sounds, one of which may not be sold: run scripts/fetch-bistro.sh --silence first"
		exit 1
	fi
	mkdir -p "$OUT/credits"
	cp godot/bistro/ATTRIBUTION "$OUT/credits/Bistro-ATTRIBUTION.txt"
	cp godot/bistro/LICENSE-ASSETS "$OUT/credits/Bistro-LICENSE-ASSETS.txt"
	printf '%s\n' "The Bistro map is \"Bistro-Demo-Tweaked\" by John James Gutib, built from Logan Preshaw's Godot port of the Amazon Lumberyard Bistro (CC BY 4.0). It is here without the sounds its attribution lists, and lit and made solid by POLOT's own script." >"$OUT/credits/Bistro-README.txt"
fi
mkdir -p "$OUT/credits"
cp godot/maps/shore/LICENSE.txt "$OUT/credits/Shoreline-and-Ocean-Waves-LICENSE.txt"
cp godot/maps/shore/ocean/LICENSE.txt "$OUT/credits/GodotOceanWaves-LICENSE.txt"
cp godot/addons/terrain_3d/LICENSE.txt "$OUT/credits/Terrain3D-LICENSE.txt"
cat >"$OUT/README.txt" <<'TXT'
POLOT: a flight simulator for FPV drones

Run ./POLOT.x86_64. It needs a graphics card with Vulkan.

Fly with a gamepad or a radio in USB joystick mode; the start screen has
"Controller and its mapping" if the sticks come out wrong. Without either,
W and S are the throttle, the arrow keys roll and pitch, A and D yaw, and
Space arms. F1 in flight lists every key.

Folders of music put into Music/ here are the radio's stations.

The folder credits/ names what in here is other people's work.

This is an early version. POLOT is free software under the GNU General
Public License, version 3 (see LICENSE); its source is at
https://github.com/koziserek/POLOT
TXT
tar -C "$ROOT/dist" -czf "$ROOT/dist/POLOT-linux.tar.gz" POLOT-linux
du -sh "$OUT" "$ROOT/dist/POLOT-linux.tar.gz"
