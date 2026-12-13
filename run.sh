#!/bin/sh
# Start droneSim on its start screen, with Betaflight SITL chosen as the
# flight controller. Pick the map, time of day and wind there.
#
# Anything given here is passed on, for example to skip the start screen:
#   ./run.sh --map=res://maps/citadel_race.tscn --time=golden --wind=20,270
#
# On a Wayland desktop the game talks to it directly rather than through
# XWayland, where it has frozen on a frame that never came back. Set
# DRONESIM_DISPLAY=x11 to go back.
driver=${DRONESIM_DISPLAY:-${WAYLAND_DISPLAY:+wayland}}
#
# For recording: a window of a set size and a capped frame rate, for example
#   DRONESIM_WINDOW=1920x1080 DRONESIM_FPS=60 ./run.sh
# The window then has no title bar, so that a recording of it is the picture
# alone. The size is in the desktop's own units: on a desktop scaled to 200 %,
# 960x540 gives a picture of 1920x1080 pixels.
exec godot ${driver:+--display-driver "$driver"} \
	${DRONESIM_WINDOW:+--windowed --resolution "$DRONESIM_WINDOW"} \
	${DRONESIM_FPS:+--max-fps "$DRONESIM_FPS"} --path "$(dirname "$0")/godot" -- --fc=betaflight-sitl \
	${DRONESIM_WINDOW:+--borderless} "$@"
