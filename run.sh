#!/bin/sh
# Start POLOT on its start screen, with Betaflight SITL chosen as the
# flight controller. Pick the map, time of day and wind there.
#
# Anything given here is passed on, for example to skip the start screen:
#   ./run.sh --map=res://maps/citadel_race.tscn --time=golden --wind=20,270
#
# On a Wayland desktop the game talks to it directly rather than through
# XWayland, where it has frozen on a frame that never came back. Set
# POLOT_DISPLAY=x11 to go back.
driver=${POLOT_DISPLAY:-${WAYLAND_DISPLAY:+wayland}}
#
# The video to QGroundControl (--video) needs GStreamer. Where it is not on
# the PATH but Nix is at hand, it is fetched from nixpkgs and given its
# plugins (nix shell would set no plugin path).
if ! command -v gst-launch-1.0 >/dev/null 2>&1 && command -v nix >/dev/null 2>&1; then
	for p in gstreamer gst-plugins-base gst-plugins-good gst-plugins-bad gst-plugins-ugly; do
		for o in $(nix build --no-link --print-out-paths "nixpkgs#gst_all_1.$p.out" "nixpkgs#gst_all_1.$p.bin" 2>/dev/null \
			|| nix build --no-link --print-out-paths "nixpkgs#gst_all_1.$p" 2>/dev/null); do
			[ -d "$o/lib/gstreamer-1.0" ] && GST_PLUGIN_PATH_1_0="${GST_PLUGIN_PATH_1_0:+$GST_PLUGIN_PATH_1_0:}$o/lib/gstreamer-1.0"
			[ -x "$o/bin/gst-launch-1.0" ] && PATH="$o/bin:$PATH"
		done
	done
	export PATH GST_PLUGIN_PATH_1_0
fi
#
# Citadel v2's mountain is a Terrain3D height map. The plugin is not in the
# repository: where it has not been built and Nix is at hand, it is built
# here once (some minutes; scripts/build-terrain3d.sh). Without it v2 still
# loads, its mountain as it was before.
if [ ! -e "$(dirname "$0")/godot/addons/terrain_3d/bin/libterrain.linux.debug.x86_64.so" ] && command -v nix >/dev/null 2>&1; then
	echo "Building the Terrain3D plugin once (a few minutes)..."
	"$(dirname "$0")/scripts/build-terrain3d.sh" >/dev/null || echo "Terrain3D did not build: Citadel v2 is drawn without its terrain."
fi
#
# For recording: a window of a set size and a capped frame rate, for example
#   POLOT_WINDOW=1920x1080 POLOT_FPS=60 ./run.sh
# The window then has no title bar, so that a recording of it is the picture
# alone. The size is in the desktop's own units: on a desktop scaled to 200 %,
# 960x540 gives a picture of 1920x1080 pixels.
exec godot ${driver:+--display-driver "$driver"} \
	${POLOT_WINDOW:+--windowed --resolution "$POLOT_WINDOW"} \
	${POLOT_FPS:+--max-fps "$POLOT_FPS"} --path "$(dirname "$0")/godot" -- --fc=betaflight-sitl \
	${POLOT_WINDOW:+--borderless} "$@"
