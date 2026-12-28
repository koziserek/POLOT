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
# flight controller and Betaflight on a board of the pilot's own.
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
# With it, in a folder licences/ (in the Mac's app: Contents/Resources),
# the licences of everything in the build that is other people's: Godot's
# and those of what is built into Godot, written out by the engine itself
# (godot/licences.gd), those of the Rust crates in the library
# (scripts/rust-licences.py), Terrain3D's, the sea's, and POLOT's own. The
# build stops if any of them cannot be made.
#
# GitHub takes files of up to 2 GiB each in a release: an archive larger
# than 1.9 GiB is cut into pieces of that size, NAME.part-0, NAME.part-1 and
# so on, and how to join them is printed. Beside every archive goes
# NAME.sha256, to check the pieces and the whole (sha256sum -c).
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
	TARGET=x86_64-pc-windows-gnu
	PRESET=Windows
	EXE=POLOT.exe
	LIB=polot_godot.dll
	TERRAIN=libterrain.windows.release.x86_64.dll
elif [ $MACOS = 1 ]; then
	OUT=$ROOT/dist/POLOT-macos
	TARGET=aarch64-apple-darwin
	PRESET=macOS
	EXE=POLOT.zip
	LIB=libpolot_godot.dylib
	TERRAIN=libterrain.macos.release.framework
else
	OUT=$ROOT/dist/POLOT-linux
	TARGET=x86_64-unknown-linux-gnu
	PRESET=Linux
	EXE=POLOT.x86_64
	LIB=libpolot_godot.so
	TERRAIN=libterrain.linux.release.x86_64.so
fi
cd "$ROOT"

# The most one file of a release may weigh, bytes: 1.9 GiB, under GitHub's
# 2 GiB. (POLOT_PART_BYTES: another size, to try the cutting out.)
MOST=${POLOT_PART_BYTES:-2040109465}

# Leave `$1` (an archive) as files a release takes: whole if it is small
# enough, else cut into $1.part-0, $1.part-1 and so on, the whole removed.
# Either way $1.sha256 lists the checksums, of the pieces and of the whole.
# `$2` is the system it is for: the way to join the pieces differs.
in_parts() {
	archive=$1
	folder=$(dirname "$archive")
	name=$(basename "$archive")
	[ -s "$archive" ] || { echo "No archive $archive to hand out"; return 1; }
	# (Pieces of an earlier, larger build.)
	find "$folder" -maxdepth 1 -name "$name.part-*" -delete
	size=$(wc -c <"$archive")
	if [ "$size" -le "$MOST" ]; then
		(cd "$folder" && sha256sum "$name" >"$name.sha256")
		echo "$name: $size bytes, one file (checksum in $name.sha256)."
		return 0
	fi
	# (One figure after "part-": ten pieces at most, 19 GiB.)
	(cd "$folder" && sha256sum "$name" >"$name.sha256.whole" \
		&& split -b "$MOST" -d -a 1 "$name" "$name.part-" \
		&& sha256sum "$name".part-* >"$name.sha256" \
		&& cat "$name.sha256.whole" >>"$name.sha256" \
		&& rm -f "$name.sha256.whole" "$name")
	pieces=$(cd "$folder" && ls "$name".part-*)
	echo "$name: $size bytes, more than a release takes in one file: cut into"
	for piece in $pieces; do
		echo "  $piece  ($(wc -c <"$folder/$piece") bytes)"
	done
	echo "with their checksums and the whole's in $name.sha256. To join them:"
	if [ "$2" = windows ]; then
		echo "  copy /b $(echo "$pieces" | tr '\n' ' ' | sed 's/ $//; s/ /+/g') $name"
		echo "(in the Command Prompt; in PowerShell put  cmd /c  before it)."
	else
		echo "  cat $name.part-* > $name"
	fi
	echo "To check them first:  sha256sum -c --ignore-missing $name.sha256"
}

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
if [ $WINDOWS = 0 ] && [ $MACOS = 0 ]; then
	# The Linux build asks for Godot's Wayland display driver first: on a
	# Wayland desktop it talks to it directly, and where there is none
	# Godot goes on to X11 by itself. In the build only (the source tree's
	# way in is run.sh, which chooses the same), and for Linux only: the
	# setting is written into the project for the export and taken out
	# again with the rest.
	sed -i 's|^\[display\]$|[display]\n\ndisplay_server/driver.linuxbsd="wayland"|' godot/project.godot
fi
godot --headless --path godot --export-release $PRESET "$OUT/$EXE" >"$ROOT/dist/export.log" 2>&1 || true
cp "$ROOT/dist/project.godot.keep" godot/project.godot
rm -f "$ROOT/dist/project.godot.keep"
# (Its exit code says little: a warning is enough for a failure.)
if grep -E "SCRIPT ERROR|Parse Error|^ERROR" "$ROOT/dist/export.log"; then
	echo "The export had errors: see dist/export.log"
	exit 1
fi
if [ $WINDOWS = 0 ] && [ $MACOS = 0 ] && ! grep -aq 'display/display_server/driver.linuxbsd' "$OUT/POLOT.pck"; then
	echo "The export did not take the Wayland display driver as its first choice (godot/project.godot was changed under it?): build again"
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
# The citadel's map for QGroundControl (scripts/qgc-map.sh draws it; 59 MB
# as WebP), where the game's map server (godot/map_server.gd) looks for it.
if [ -d dist/qgc/citadel/tiles ]; then
	# A set from before the tiles were WebP is 760 MB and would go into
	# every download: said, not stopped (the game serves and shows either).
	if [ -n "$(find dist/qgc/citadel/tiles -name '*.png' -print -quit)" ]; then
		echo "dist/qgc/citadel/tiles has PNG tiles ($(du -sh dist/qgc/citadel/tiles | cut -f1)): scripts/qgc-map.sh cuts them anew as WebP, 59 MB."
	fi
	if [ $MACOS = 1 ]; then
		cp -r dist/qgc/citadel/tiles "$OUT/POLOT.app/Contents/Resources/qgc-tiles"
	else
		cp -r dist/qgc/citadel/tiles "$OUT/qgc-tiles"
	fi
else
	echo "No map tiles in dist/qgc/citadel/tiles: the build goes without the citadel's map for QGroundControl (scripts/qgc-map.sh draws it)."
fi
# Citadel v2's own map for the minimap (scripts/qgc-map.sh minimap draws
# it; 25 MB), where godot/minimap_ground.gd looks for it.
if [ -d dist/minimap ]; then
	if [ $MACOS = 1 ]; then
		cp -r dist/minimap "$OUT/POLOT.app/Contents/Resources/minimap-tiles"
	else
		cp -r dist/minimap "$OUT/minimap-tiles"
	fi
else
	echo "No dist/minimap: over Citadel v2 the build's minimap shows the generated citadel (scripts/qgc-map.sh minimap draws v2's own map)."
fi
cp LICENSE "$OUT/LICENSE"
# The missions for QGroundControl (docs/autonomy.md, "Missions with QGroundControl").
cp -r missions "$OUT/missions"

# The licences of what is in the build: beside the program, and in a Mac's
# app, which is moved about alone. "Licences" on the start screen shows what
# is in this folder (godot/licences.gd).
if [ $MACOS = 1 ]; then
	NOTICES=$OUT/POLOT.app/Contents/Resources/licences
else
	NOTICES=$OUT/licences
fi
mkdir -p "$NOTICES"
cp LICENSE "$NOTICES/POLOT-LICENSE.txt"
# Godot's, and those of what is built into it, as the engine itself gives
# them (this Godot is of the same version as the templates the build is
# made from: see VERSION above).
godot --headless --audio-driver Dummy -s "$ROOT/godot/licences.gd" -- --write="$NOTICES/Godot-Engine.txt" >"$ROOT/dist/licences.log" 2>&1 \
	|| { cat "$ROOT/dist/licences.log"; echo "Godot's licences could not be written out: no build without them"; exit 1; }
grep -q "Godot Engine contributors" "$NOTICES/Godot-Engine.txt" && grep -q "^The licences in full" "$NOTICES/Godot-Engine.txt" \
	|| { echo "Godot's licences came out wrong ($NOTICES/Godot-Engine.txt): no build without them"; exit 1; }
# Those of the Rust crates in the library, for the system it was built for.
nix shell nixpkgs#cargo nixpkgs#rustc nixpkgs#python3 -c sh -c '
	cargo metadata --format-version 1 --locked --filter-platform "$1" | python3 scripts/rust-licences.py polot-godot >"$2"
' sh "$TARGET" "$NOTICES/Rust-crates.txt" \
	|| { echo "The Rust crates' licences could not be listed: no build without them"; exit 1; }
grep -q "^The licence texts the crates come with" "$NOTICES/Rust-crates.txt" \
	|| { echo "The Rust crates' licences came out wrong ($NOTICES/Rust-crates.txt): no build without them"; exit 1; }
if [ -f godot/bistro/ATTRIBUTION ]; then
	# The level is CC BY 4.0: its credits go wherever it goes.
	if [ ! -f godot/bistro/Audio/silence.wav ] || [ "$(ls godot/bistro/Audio | grep -vc '^silence\.wav')" != 0 ]; then
		echo "The Bistro was fetched with its sounds, one of which may not be sold: run scripts/fetch-bistro.sh --silence first"
		exit 1
	fi
	cp godot/bistro/ATTRIBUTION "$NOTICES/Bistro-ATTRIBUTION.txt"
	cp godot/bistro/LICENSE-ASSETS "$NOTICES/Bistro-LICENSE-ASSETS.txt"
	printf '%s\n' "The Bistro map is \"Bistro-Demo-Tweaked\" by John James Gutib, built from Logan Preshaw's Godot port of the Amazon Lumberyard Bistro (CC BY 4.0). It is here without the sounds its attribution lists, and lit and made solid by POLOT's own script." >"$NOTICES/Bistro-README.txt"
fi
cp godot/maps/shore/LICENSE.txt "$NOTICES/Shoreline-and-Ocean-Waves-LICENSE.txt"
cp godot/maps/shore/ocean/LICENSE.txt "$NOTICES/GodotOceanWaves-LICENSE.txt"
cp godot/addons/terrain_3d/LICENSE.txt "$NOTICES/Terrain3D-LICENSE.txt"
# The start screen's typefaces (SIL Open Font License).
cp godot/ui/fonts/BarlowCondensed-OFL.txt godot/ui/fonts/IBMPlexSans-OFL.txt "$NOTICES/"
for notice in POLOT-LICENSE Godot-Engine Rust-crates Terrain3D-LICENSE Shoreline-and-Ocean-Waves-LICENSE GodotOceanWaves-LICENSE; do
	[ -s "$NOTICES/$notice.txt" ] || { echo "No $notice.txt among the licences: no build without it"; exit 1; }
done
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
	RUN="Run ./POLOT.x86_64 (or ./POLOT.sh). It needs a graphics card with Vulkan.

On a Wayland desktop it talks to Wayland itself; where there is no Wayland
(an X11 desktop) it goes on to X11 by itself, after a few lines of Godot's
(\"ERROR: Can't connect to a Wayland display\" and what follows) saying
that Wayland could not be had: they are no fault. To have it run through
XWayland on a Wayland desktop:  POLOT_DISPLAY=x11 ./POLOT.sh  (or
./POLOT.x86_64 --display-driver x11). Wayland has been tried on one
computer only (KDE, NVIDIA): if the picture or the window is wrong on
yours, try X11 so, and please report it.

If the display asked for cannot be had (X11 without all of its libraries
on the system, say), the game says so in one line beginning \"POLOT:\" and
runs on the other; with no display at all it says what is missing and
ends. On NixOS, whose nix-ld lacks some of the X11 libraries, ./POLOT.sh
takes them from nixpkgs when X11 is wanted and nix is at hand;
nix run github:koziserek/POLOT  is the other way there."
	# The way in for that: POLOT_DISPLAY names Godot's display driver.
	cat >"$OUT/POLOT.sh" <<'SH'
#!/bin/sh
# Starts POLOT. POLOT_DISPLAY=x11 (or wayland) chooses how it talks to the
# desktop; without it, the build's own choice: Wayland where there is one,
# else X11 (on a Wayland desktop that is XWayland).
# Anything given here goes to the game.
#
# NixOS runs other systems' programs through nix-ld, which brings some of
# the X11 libraries Godot loads and not others (libXext, libXinerama):
# without them there is no X11 for the game, only Wayland. Where X11 is
# wanted there (asked for, or no Wayland desktop) and nix is at hand, those
# not found are taken from nixpkgs (fetched the first time) for this run.
# Nothing is done on other systems, or where they are all there. The game
# itself says in one line if a display it was asked for cannot be had.
if [ -e /etc/NIXOS ] && [ "${POLOT_DISPLAY:-}" != wayland ] && { [ "${POLOT_DISPLAY:-}" = x11 ] || [ -z "${WAYLAND_DISPLAY:-}" ]; }; then
	new= old= names=
	for lib in libX11.so.6:libx11:libX11 libXcursor.so.1:libxcursor:libXcursor libXext.so.6:libxext:libXext \
		libXinerama.so.1:libxinerama:libXinerama libXrandr.so.2:libxrandr:libXrandr \
		libXrender.so.1:libxrender:libXrender libXi.so.6:libxi:libXi; do
		file=${lib%%:*}
		found=0
		for dir in $(printf '%s' "${LD_LIBRARY_PATH:-}:${NIX_LD_LIBRARY_PATH:-}" | tr ':' ' '); do
			[ -e "$dir/$file" ] && found=1
		done
		if [ $found = 0 ]; then
			package=${lib#*:}
			names="$names $file"
			# (nixpkgs' names for them, today's and the older.)
			new="$new nixpkgs#${package%%:*}"
			old="$old nixpkgs#xorg.${package#*:}"
		fi
	done
	if [ -n "$names" ] && command -v nix >/dev/null 2>&1; then
		echo "POLOT: taking the X11 libraries nix-ld has not got ($(echo $names | sed 's/ /, /g')) from nixpkgs..." >&2
		for out in $(nix build --no-link --print-out-paths $new 2>/dev/null || nix build --no-link --print-out-paths $old 2>/dev/null); do
			[ -d "$out/lib" ] && LD_LIBRARY_PATH="${LD_LIBRARY_PATH:+$LD_LIBRARY_PATH:}$out/lib"
		done
		export LD_LIBRARY_PATH
	fi
fi
exec "$(dirname "$0")/POLOT.x86_64" ${POLOT_DISPLAY:+--display-driver "$POLOT_DISPLAY"} "$@"
SH
	chmod +x "$OUT/POLOT.sh"
fi
STATIONS="Music/ here"
[ $MACOS = 0 ] || STATIONS="POLOT.app/Contents/Resources/Music (Show Package Contents)"
LICENCES="The folder licences/"
[ $MACOS = 0 ] || LICENCES="POLOT.app/Contents/Resources/licences"
cat >"$OUT/README.txt" <<TXT
POLOT: a flight simulator for FPV drones

$RUN

Fly with a gamepad or a radio in USB joystick mode; the start screen has
"Controller map" if the sticks come out wrong. Without either,
W and S are the throttle, the arrow keys roll and pitch, A and D yaw, and
Space arms. F1 in flight lists every key.

Folders of music put into $STATIONS are the radio's stations.

"Map server for QGroundControl" on the start screen serves the citadel's
map to QGroundControl on this computer; the address to give it is shown
beside the switch.

$LICENCES names what in here is other people's work, with
its licences: the Godot Engine and what is built into it, the Rust crates,
Terrain3D, the sea. "Licences" on the start screen shows the same.

This is an early version. POLOT is free software under the GNU General
Public License, version 3 (see LICENSE); its source is at
https://github.com/koziserek/POLOT
TXT
if [ $WINDOWS = 1 ]; then
	rm -f "$ROOT/dist/POLOT-windows.zip"
	(cd "$ROOT/dist" && nix shell nixpkgs#zip -c zip -qr POLOT-windows.zip POLOT-windows)
	du -sh "$OUT"
	in_parts "$ROOT/dist/POLOT-windows.zip" windows
elif [ $MACOS = 1 ]; then
	# Signed last, when nothing in the app changes any more.
	nix develop "$ROOT#macos" -c rcodesign sign "$OUT/POLOT.app" >"$ROOT/dist/codesign.log" 2>&1 \
		|| { echo "Signing failed: see dist/codesign.log"; tail -20 "$ROOT/dist/codesign.log"; exit 1; }
	rm -f "$ROOT/dist/POLOT-macos.zip"
	(cd "$ROOT/dist" && nix shell nixpkgs#zip -c zip -qry POLOT-macos.zip POLOT-macos)
	du -sh "$OUT"
	in_parts "$ROOT/dist/POLOT-macos.zip" macos
else
	tar -C "$ROOT/dist" -czf "$ROOT/dist/POLOT-linux.tar.gz" POLOT-linux
	du -sh "$OUT"
	in_parts "$ROOT/dist/POLOT-linux.tar.gz" linux
fi
