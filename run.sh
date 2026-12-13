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
# For recording: a window of a set size and a capped frame rate, for example
#   POLOT_WINDOW=1920x1080 POLOT_FPS=60 ./run.sh
# The window then has no title bar, so that a recording of it is the picture
# alone. The size is in the desktop's own units: on a desktop scaled to 200 %,
# 960x540 gives a picture of 1920x1080 pixels.
exec godot ${driver:+--display-driver "$driver"} \
	${POLOT_WINDOW:+--windowed --resolution "$POLOT_WINDOW"} \
	${POLOT_FPS:+--max-fps "$POLOT_FPS"} --path "$(dirname "$0")/godot" -- --fc=betaflight-sitl \
	${POLOT_WINDOW:+--borderless} "$@"
