#!/bin/sh
# The frame-rate benchmark (godot/tools/bench.gd): fly fixed paths over a map
# and report frame times, CPU and GPU time and draw calls. See
# docs/testing.md, "Benchmark".
#
#   scripts/bench.sh [--resolution=3840x2160] [--repeat=2] [--offscreen]
#       [--out-dir=bench-results] [--godot=godot] -- <bench.gd options>
#
# e.g.
#   scripts/bench.sh --resolution=2560x1440 -- --map=res://maps/citadel_v2.tscn --path=street
#   scripts/bench.sh --offscreen -- --map=res://maps/valley.tscn --toggle=sun_shadows
#
# Without --offscreen the game opens a window of that size (full screen on a
# display that size is the fair test). --offscreen draws into a private
# headless Wayland compositor (weston) instead, on the same graphics card,
# so the benchmark can run while the desktop is in use. The game draws into
# it through XWayland, as it does on a Wayland desktop (Godot's X11 driver is
# its default): drawn into weston as a Wayland client instead
# (--offscreen=wayland), NVIDIA's driver waits in every present until the
# graphics card has finished the frame, since weston's headless backend
# offers no explicit sync (wp_linux_drm_syncobj); the main thread and the
# graphics card then take turns and their times add up. Through XWayland
# they overlap. The game runs without sound. Each run writes
# <out-dir>/<map>-<label>-<n>.json and the table lines to <out-dir>/bench.log.
set -e
ROOT=$(cd "$(dirname "$0")/.." && pwd)
RES=3840x2160
REPEAT=1
OFFSCREEN=0
OUT=$ROOT/bench-results
GODOT=${GODOT:-godot}
while [ $# -gt 0 ]; do
	case "$1" in
		--resolution=*) RES=${1#*=} ;;
		--repeat=*) REPEAT=${1#*=} ;;
		--offscreen) OFFSCREEN=1 ;;
		--offscreen=wayland) OFFSCREEN=wayland ;;
		--out-dir=*) OUT=${1#*=} ;;
		--godot=*) GODOT=${1#*=} ;;
		--set=*) SETS="$SETS ${1#*=}" ;;
		--) shift; break ;;
		*) echo "unknown option $1" >&2; exit 2 ;;
	esac
	shift
done
mkdir -p "$OUT"
W=${RES%x*}
H=${RES#*x}
MAP=valley
LABEL=
TOGGLES=base
for arg in "$@"; do
	case "$arg" in
		--map=*) MAP=$(basename "${arg#*=}" .tscn) ;;
		--label=*) LABEL=${arg#*=} ;;
		--toggle=*) TOGGLES=$(echo "${arg#*=}" | tr ',' '+') ;;
	esac
done
LABEL=${LABEL:-$TOGGLES}

# --set=rendering/rendering_device/vsync/swapchain_image_count=3: project
# settings for this benchmark only, through godot/override.cfg (which Godot
# reads over project.godot; taken away again afterwards).
if [ -n "$SETS" ]; then
	OVERRIDE=$ROOT/godot/override.cfg
	[ -e "$OVERRIDE" ] && { echo "godot/override.cfg exists already" >&2; exit 2; }
	trap 'rm -f "$OVERRIDE"' EXIT INT TERM
	for s in $SETS; do
		key=${s%%=*}
		echo "[${key%%/*}]"
		echo "${key#*/}=${s#*=}"
	done > "$OVERRIDE"
fi

run() {
	if [ "$OFFSCREEN" != 0 ]; then
		export XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}
		SOCK=wl-bench-$$
		# A 1000 Hz output, so that the compositor never holds a frame back.
		XCFG=$(mktemp)
		XWL=$(command -v Xwayland || true)
		if [ "$OFFSCREEN" = 1 ] && [ -n "$XWL" ]; then
			printf '[core]\nxwayland=true\n[xwayland]\npath=%s\n' "$XWL" >"$XCFG"
		elif [ "$OFFSCREEN" = 1 ]; then
			echo "no Xwayland found: drawing into weston as a Wayland client (CPU and GPU times add up)" >&2
			OFFSCREEN=wayland
		fi
		# The compositor gets none of our open files beyond stdio (3-9 closed):
		# a lock the caller holds (flock) must not live on in it, and it is
		# killed when this script ends however it ends.
		weston --config="$XCFG" --backend=headless --renderer=gl --idle-time=0 --socket=$SOCK \
			--width="$W" --height="$H" --refresh-rate=1000000 >"$OUT/weston.log" 2>&1 \
			3>&- 4>&- 5>&- 6>&- 7>&- 8>&- 9>&- &
		WPID=$!
		trap 'kill $WPID 2>/dev/null; rm -f "$OVERRIDE"' EXIT
		trap 'exit 130' INT TERM
		sleep 1.5
		if [ "$OFFSCREEN" = 1 ]; then
			# XWayland starts on the first X client; weston says which display.
			sleep 1
			DPY=$(grep -o "xserver listening on display :[0-9]*" "$OUT/weston.log" | grep -o ":[0-9]*" | head -1)
			env -u WAYLAND_DISPLAY DISPLAY=$DPY "$@" || true
		else
			env -u DISPLAY WAYLAND_DISPLAY=$SOCK "$@" || true
		fi
		rm -f "$XCFG"
		kill $WPID 2>/dev/null || true
	else
		"$@" || true
	fi
}

i=1
while [ $i -le "$REPEAT" ]; do
	FILE="$OUT/$MAP-$LABEL-${RES}-$i.json"
	echo "== $MAP $LABEL $RES run $i" | tee -a "$OUT/bench.log"
	run timeout -k 10 "${BENCH_TIMEOUT:-900}" "$GODOT" --audio-driver Dummy $GODOT_ARGS --path "$ROOT/godot" --resolution "$RES" -s res://tools/bench.gd -- "$@" --out="$FILE" 2>&1 \
		| grep --line-buffered "^BENCH\|ERROR\|SCRIPT ERROR" | tee -a "$OUT/bench.log"
	i=$((i + 1))
done
