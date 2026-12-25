#!/bin/sh
# Everything that can be checked without a pilot, a radio, a board or a
# window: run before a release (scripts/build-release.sh does). The cargo
# tests stop at the first thing wrong; every game test in
# godot/tests/*_test.gd is run (a new one needs no line here), each
# headless with no rendering device and no window, and what failed is
# listed at the end.
#   scripts/check.sh [--quick]    (--quick: without starting every map)
#
# The game is started with an empty data folder of its own, as for somebody
# new; no serial port and no flight controller is touched.
set -eu
cd "$(dirname "$0")/.."
if [ -z "${POLOT_CHECK_IN_NIX:-}" ] && command -v nix >/dev/null; then
	POLOT_CHECK_IN_NIX=1 exec nix shell nixpkgs#godot_4 nixpkgs#cargo nixpkgs#rustc nixpkgs#gcc -c sh "$0" "$@"
fi
QUICK=0
[ "${1:-}" = --quick ] && QUICK=1
export POLOT_RECEIVER=off

echo "== The scripts that touch flight controllers"
scripts/tests/fc_image_test.sh

echo "== Core and runtime"
cargo test -q --release --locked --workspace
if [ -e third_party/build/libbetaflight_inprocess.so ]; then
	# Real Betaflight, in this process: one at a time (it has fixed ports).
	cargo test -q --release --locked -p polot-runtime --test betaflight -- --ignored in_process
fi

echo "== The game, headless"
cargo build -q --locked -p polot-godot
keep=$(mktemp)
data=$(mktemp -d)
log=$data/log
cp godot/project.godot "$keep"
trap 'cp "$keep" godot/project.godot; find "$keep" "$data" -delete' EXIT
export XDG_DATA_HOME="$data/share" XDG_CONFIG_HOME="$data/config"
mkdir -p "$XDG_DATA_HOME" "$XDG_CONFIG_HOME"
wrong=0
# What `$@` says and how it ends: `$1` is its name.
game() {
	name=$1
	shift
	if timeout 300 godot --headless --audio-driver Dummy --path godot "$@" >"$log" 2>&1 &&
		! grep -qE "SCRIPT ERROR|Parse Error|panicked|^FAIL" "$log"; then
		# A test that needs what is not here (the bought kits' copies for
		# Citadel v2) says "skipped: why" and checks nothing: said, not
		# counted as passed.
		checks=$(grep -c "^ok " "$log" || true)
		if [ "$checks" = 0 ] && grep -q "^skipped:" "$log"; then
			echo "skip  $name: $(grep -m1 "^skipped:" "$log" | cut -c10-)"
		elif [ "$checks" != 0 ]; then
			echo "ok    $name ($checks checks)"
		else
			echo "ok    $name"
		fi
	else
		echo "FAIL  $name"
		grep -E -A3 "SCRIPT ERROR|Parse Error|panicked|^FAIL" "$log" | head -20 || true
		tail -5 "$log"
		wrong=1
	fi
}
for test in godot/tests/*_test.gd; do
	game "$(basename "$test" .gd)" -s "tests/$(basename "$test")"
done
game "the start screen, for the first time" --quit-after 120
if [ $QUICK = 0 ]; then
	for scene in godot/maps/*.tscn; do
		map=$(basename "$scene" .tscn)
		# (Some need what is not in the repository.)
		case "$map" in
		citadel_v2*) [ -e godot/maps/citadel_v2/fab/present.tres ] || continue ;;
		bistro) [ -e godot/bistro/MainScene.tscn ] || continue ;;
		esac
		game "$map" --quit-after 120 -- --map="res://maps/$map.tscn"
	done
	for drone in $(sed -n '/^const DRONES/,/^}/s/^\t"\([a-z0-9]*\)".*/\1/p' godot/settings.gd); do
		game "$drone" --quit-after 120 -- --map=res://maps/flat.tscn --drone="$drone"
	done
fi
[ $wrong = 0 ] || { echo "Something is wrong: see above"; exit 1; }
echo "All is well."
