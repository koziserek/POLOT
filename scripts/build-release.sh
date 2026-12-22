#!/bin/sh
# Make a build of POLOT to hand out: a folder that runs on an x86-64 Linux
# without Godot, Rust or this repository.
#   scripts/build-release.sh [--windows | --macos] [--no-check]
# Runs scripts/check.sh first (some minutes) and stops if anything is wrong.
# Writes dist/POLOT-linux/ and dist/POLOT-linux.tar.gz; with --windows,
# dist/POLOT-windows/ and dist/POLOT-windows.zip, for 64-bit Windows 10 and
# 11, built here: the library cross-compiled (a Rust toolchain of its own
# through rustup, with zig as the MinGW linker), Terrain3D likewise
# (scripts/build-terrain3d.sh --windows), and Godot's Windows template. On
# Windows only the built-in flight controller flies (the firmwares are
# Linux programs), and gamepads and radios are read through Godot rather
# than straight from the system.
#
# With --macos, dist/POLOT-macos/POLOT.app and dist/POLOT-macos.zip, for
# Macs with Apple Silicon, also built here: the library cross-compiled in
# the flake's `macos` shell, Terrain3D's own Mac library, and Godot's Mac
# template. The app is signed ad hoc, with no certificate: a Mac runs it,
# but blocks a downloaded copy until its owner allows it. The built-in
# flight controller, Betaflight on a board of the pilot's own, and no
# Bistro, as on Windows.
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
WINDOWS=0
MACOS=0
CHECK=1
for arg in "$@"; do
	case "$arg" in
	--windows) WINDOWS=1 ;;
	--macos) MACOS=1 ;;
	--no-check) CHECK=0 ;;
	*) echo "usage: $0 [--windows | --macos] [--no-check]"; exit 2 ;;
	esac
done
if [ $WINDOWS = 1 ]; then
	OUT=$ROOT/dist/POLOT-windows
	PRESET=Windows
	EXE=POLOT.exe
	LIB=polot_godot.dll
	TERRAIN=libterrain.windows.release.x86_64.dll
elif [ $MACOS = 1 ]; then
	OUT=$ROOT/dist/POLOT-macos
	PRESET=macOS
	EXE=POLOT.zip
	LIB=libpolot_godot.dylib
	TERRAIN=libterrain.macos.release.framework
else
	OUT=$ROOT/dist/POLOT-linux
	PRESET=Linux
	EXE=POLOT.x86_64
	LIB=libpolot_godot.so
	TERRAIN=libterrain.linux.release.x86_64.so
fi
cd "$ROOT"

# What is in the game's folder and not in the repository goes into the build:
# nothing should be there but what is ignored on purpose.
STRAY=$(git status --porcelain --untracked-files=all godot | grep '^??' | grep -v '\.uid$' || true)
[ -z "$STRAY" ] || { echo "Files in godot/ that are not in the repository would go into the build:"; echo "$STRAY"; exit 1; }
if [ $CHECK = 1 ]; then
	scripts/check.sh >"$ROOT/dist/check.log" 2>&1 || { grep -A4 -E "^FAIL|FAILED|panicked|^error" "$ROOT/dist/check.log" | head -40; echo "The checks failed: see dist/check.log"; exit 1; }
	echo "The checks passed ($(grep -c '^ok ' "$ROOT/dist/check.log") of the game and the scripts, and the tests)."
fi

echo "Building the library..."
if [ $WINDOWS = 1 ]; then
	# Rust's standard library for Windows comes from rustup, as a toolchain
	# of its own (pinned, so the one in use for Linux is left alone). A
	# toolchain rustup installed under Nix calls its linker through a script
	# of the rustup it came with: if that has since been collected, install
	# it again.
	RUST=1.97.1
	LLD=$HOME/.rustup/toolchains/$RUST-x86_64-unknown-linux-gnu/lib/rustlib/x86_64-unknown-linux-gnu/bin/gcc-ld/ld.lld
	WRAPPER=$(grep -o '/nix/store/[^"]*ld-wrapper.sh' "$LLD" 2>/dev/null || true)
	if [ ! -e "$LLD" ] || { [ -n "$WRAPPER" ] && [ ! -e "$WRAPPER" ]; }; then
		nix shell nixpkgs#rustup -c sh -c "rustup toolchain uninstall $RUST >/dev/null 2>&1; rustup toolchain install $RUST --profile minimal --target x86_64-pc-windows-gnu"
	fi
	nix shell nixpkgs#rustup nixpkgs#cargo-zigbuild nixpkgs#zig nixpkgs#gcc -c \
		cargo +$RUST zigbuild -q --release --locked -p polot-godot --target x86_64-pc-windows-gnu --target-dir target/windows
elif [ $MACOS = 1 ]; then
	nix develop "$ROOT#macos" -c \
		cargo zigbuild -q --release --locked -p polot-godot --target aarch64-apple-darwin --target-dir target/macos
else
	nix shell nixpkgs#cargo nixpkgs#rustc nixpkgs#cargo-zigbuild nixpkgs#zig -c \
		cargo zigbuild -q --release --locked -p polot-godot --target x86_64-unknown-linux-gnu.2.31 --target-dir target/portable
fi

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
if [ $WINDOWS = 1 ] && [ ! -e godot/addons/terrain_3d/bin/$TERRAIN ]; then
	echo "Building the Terrain3D plugin for Windows..."
	scripts/build-terrain3d.sh --windows
fi
if [ $MACOS = 1 ] && [ ! -e godot/addons/terrain_3d/bin/$TERRAIN ]; then
	echo "Fetching the Terrain3D plugin for macOS..."
	scripts/build-terrain3d.sh --macos
fi

echo "Exporting..."
rm -rf "$OUT"
mkdir -p "$OUT"
if [ $MACOS = 1 ]; then
	# Godot exports for Apple Silicon only with every texture imported a
	# second time, as ASTC. Macs with Apple Silicon read the textures of the
	# other desktops just as well: so the export is made as for an Intel Mac,
	# from Godot's template with its program for both kinds of Mac under the
	# name of the one for Intel.
	nix develop "$ROOT#macos" -c sh -eu -c '
		work=$(mktemp -d)
		unzip -q "$1" -d "$work"
		cd "$work/macos_template.app/Contents/MacOS"
		mv godot_macos_release.universal godot_macos_release.x86_64
		rm -f godot_macos_debug.universal
		cd "$work"
		rm -f "$2"
		zip -qr1 "$2" macos_template.app
		rm -rf "$work"
	' sh "$TEMPLATES/macos.zip" "$ROOT/dist/macos-template.zip"
fi
# Headless runs reorder the project file: put it back afterwards.
cp godot/project.godot "$ROOT/dist/project.godot.keep"
godot --headless --path godot --export-release $PRESET "$OUT/$EXE" >"$ROOT/dist/export.log" 2>&1 || true
cp "$ROOT/dist/project.godot.keep" godot/project.godot
rm -f "$ROOT/dist/project.godot.keep"
# (Its exit code says little: a warning is enough for a failure.)
if grep -E "SCRIPT ERROR|Parse Error|^ERROR" "$ROOT/dist/export.log"; then
	echo "The export had errors: see dist/export.log"
	exit 1
fi
if [ $MACOS = 1 ]; then
	[ -s "$OUT/$EXE" ] || { echo "The export failed: see dist/export.log"; tail -20 "$ROOT/dist/export.log"; exit 1; }
	nix develop "$ROOT#macos" -c sh -eu -c '
		cd "$1"
		unzip -q POLOT.zip
		rm POLOT.zip
	' sh "$OUT"
	APP=$OUT/POLOT.app/Contents
	[ -s "$APP/Resources/POLOT.pck" ] || { echo "No POLOT.pck in the app: see dist/export.log"; exit 1; }
	for lib in $LIB $TERRAIN; do
		[ -e "$APP/Frameworks/$lib" ] || { echo "$lib was not exported: see dist/export.log"; exit 1; }
	done
else
[ -s "$OUT/$EXE" ] && [ -s "$OUT/POLOT.pck" ] || { echo "The export failed: see dist/export.log"; tail -20 "$ROOT/dist/export.log"; exit 1; }
for lib in $LIB $TERRAIN; do
	[ -s "$OUT/$lib" ] || { echo "$lib was not exported: see dist/export.log"; exit 1; }
done
fi

if [ -d Music ]; then
	if [ $MACOS = 1 ]; then
		cp -r Music "$OUT/POLOT.app/Contents/Resources/Music"
	else
		cp -r Music "$OUT/Music"
	fi
fi
cp LICENSE "$OUT/LICENSE"
# The missions for QGroundControl (see the README there).
cp -r missions "$OUT/missions"
# (Not in the Windows and Mac builds, which leave it out to stay under 2 GiB.)
if [ $WINDOWS = 0 ] && [ $MACOS = 0 ] && [ -f godot/bistro/ATTRIBUTION ]; then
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
if [ $WINDOWS = 1 ]; then
	RUN="Run POLOT.exe. It needs 64-bit Windows 10 or 11 and a graphics card
with Vulkan. Windows may warn that it does not know the program (it is not
signed): \"More info\", then \"Run anyway\". Nobody has checked this build on
a real Windows computer yet, only under Wine: please report what does not
work. The built-in flight controller flies, and Betaflight on a flight
controller of your own, plugged in by USB with POLOT's firmware on it.
ArduPilot, PX4, Rotorflight and Betaflight without a board need the Linux
version."
elif [ $MACOS = 1 ]; then
	RUN="Open POLOT.app. It needs a Mac with Apple Silicon (M1 or later). It is not
signed with an Apple certificate, so macOS blocks a downloaded copy at
first: try to open it, then allow it in System Settings, Privacy &
Security, \"Open Anyway\". The built-in flight controller flies, and
Betaflight on a flight controller of your own, plugged in by USB with
POLOT's firmware on it. ArduPilot, PX4, Rotorflight and Betaflight without
a board need the Linux version."
else
	RUN="Run ./POLOT.x86_64. It needs a graphics card with Vulkan."
fi
STATIONS="Music/ here"
[ $MACOS = 0 ] || STATIONS="POLOT.app/Contents/Resources/Music (Show Package Contents)"
cat >"$OUT/README.txt" <<TXT
POLOT: a flight simulator for FPV drones

$RUN

Fly with a gamepad or a radio in USB joystick mode; the start screen has
"Controller map" if the sticks come out wrong. Without either,
W and S are the throttle, the arrow keys roll and pitch, A and D yaw, and
Space arms. F1 in flight lists every key.

Folders of music put into $STATIONS are the radio's stations.

The folder credits/ names what in here is other people's work.

This is an early version. POLOT is free software under the GNU General
Public License, version 3 (see LICENSE); its source is at
https://github.com/koziserek/POLOT
TXT
if [ $WINDOWS = 1 ]; then
	rm -f "$ROOT/dist/POLOT-windows.zip"
	(cd "$ROOT/dist" && nix shell nixpkgs#zip -c zip -qr POLOT-windows.zip POLOT-windows)
	du -sh "$OUT" "$ROOT/dist/POLOT-windows.zip"
elif [ $MACOS = 1 ]; then
	# Signed last, when nothing in the app changes any more.
	nix develop "$ROOT#macos" -c rcodesign sign "$OUT/POLOT.app" >"$ROOT/dist/codesign.log" 2>&1 \
		|| { echo "Signing failed: see dist/codesign.log"; tail -20 "$ROOT/dist/codesign.log"; exit 1; }
	rm -f "$ROOT/dist/POLOT-macos.zip"
	(cd "$ROOT/dist" && nix shell nixpkgs#zip -c zip -qry POLOT-macos.zip POLOT-macos)
	du -sh "$OUT" "$ROOT/dist/POLOT-macos.zip"
else
	tar -C "$ROOT/dist" -czf "$ROOT/dist/POLOT-linux.tar.gz" POLOT-linux
	du -sh "$OUT" "$ROOT/dist/POLOT-linux.tar.gz"
fi
