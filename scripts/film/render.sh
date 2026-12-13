#!/bin/sh
# Render a film: scripts/film/render.sh <film script .gd> <name> [width height]
# Writes promo/<name>.mp4, and keeps promo/<name>.avi and .segments beside
# it until the encode has been looked at. Run from anywhere.
#
# Draws off screen in a private Wayland compositor, 3840x2160 at 60 frames a
# second with 8x antialiasing, however long each frame takes.
set -e
SCRIPT=$(realpath "$1")
NAME=${2:?give the film a name}
W=${3:-3840}
H=${4:-2160}
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
OUT=$ROOT/promo
mkdir -p "$OUT"
export XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}
SOCK=wl-film-$$
# --idle-time=0: left to itself the compositor goes to sleep after five
# minutes and stops asking for frames, and the render stands still for ever.
nix shell nixpkgs#weston -c weston --backend=headless --renderer=gl --idle-time=0 --socket=$SOCK --width=$W --height=$H >"$OUT/$NAME.weston.log" 2>&1 &
WPID=$!
sleep 2
# An old list of kept stretches must not outlive a run that keeps nothing.
: >"$OUT/$NAME.segments"
# The movie writer takes its picture size from the project's settings, not
# from the window: they are overridden while Godot starts and put back as
# soon as it has read them. One film starts at a time (the lock), so that
# two renders do not take the override from under each other.
(
	flock 9
	printf '[display]\n\nwindow/size/viewport_width=%s\nwindow/size/viewport_height=%s\n' "$W" "$H" >"$ROOT/godot/override.cfg"
	# No stick device is read; the film's script holds the sticks.
	env -u DISPLAY WAYLAND_DISPLAY=$SOCK DRONESIM_INPUT=off DRONESIM_RECEIVER=off FILM_SEGMENTS="$OUT/$NAME.segments" \
		godot --path "$ROOT/godot" --display-driver wayland --fullscreen --fixed-fps 60 \
		--write-movie "$OUT/$NAME.avi" -s "$SCRIPT" -- --aa=8x >"$OUT/$NAME.full.log" 2>&1 9>&- &
	echo $! >"$OUT/$NAME.pid"
	sleep 12
	rm -f -- "${ROOT:?}/godot/override.cfg"
) 9>"$OUT/.start.lock"
GPID=$(cat "$OUT/$NAME.pid")
while kill -0 "$GPID" 2>/dev/null; do
	sleep 2
done
grep -v "requires tangents\|_geometry_instance_add" "$OUT/$NAME.full.log" >"$OUT/$NAME.log" || true
grep -i "film:\|error\|SCRIPT" "$OUT/$NAME.log" || true
kill $WPID 2>/dev/null || true
# Headless runs reorder the project file.
git -C "$ROOT" checkout -q godot/project.godot 2>/dev/null || true
"$ROOT/scripts/film/encode.sh" "$OUT/$NAME"
