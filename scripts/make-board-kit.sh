#!/bin/sh
# A folder (and a .zip) to flash one flight controller from another computer,
# a Mac say: the firmware that also flies, the tools, the settings, and what
# the firmware's licence asks to go with it.
#   scripts/make-board-kit.sh [--sim-only] BOARD SETTINGS.cli [NAME]
# --sim-only: the firmware for the sim alone, for a board that is in no craft.
# e.g. scripts/make-board-kit.sh BETAFPVG473 fc-backups/my-air75.cli air75
# Writes dist/board-kit-NAME/ and dist/board-kit-NAME.zip. SETTINGS.cli is the
# owner's own: a kit is for them, not for the world.
set -eu
KIND=_flyable
if [ "${1:-}" = --sim-only ]; then
	KIND=
	shift
fi
[ $# -ge 2 ] || { sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }
cd "$(dirname "$0")/.."
board=$1 settings=$2 name=${3:-$1}
hex=third_party/build/betaflight_hitl${KIND}_$board.hex
[ -e "$hex" ] || { echo "No $hex: scripts/build-betaflight-hitl.sh [--flyable] $board"; exit 1; }
[ "$hex" -nt patches/betaflight-hitl.patch ] || { echo "$hex is older than the patch: build it again"; exit 1; }
kit=dist/board-kit-$name
if [ -d "$kit" ]; then find "$kit" -delete; fi
mkdir -p "$kit/scripts" "$kit/licence"
cp "$hex" "$kit/"
cp "$settings" "$kit/settings.cli"
cp scripts/fc-image.sh scripts/fc_cli.py scripts/hitl_probe.py "$kit/scripts/"
cp third_party/betaflight-fc/LICENSE "$kit/licence/COPYING-Betaflight.txt"
cp LICENSE "$kit/licence/LICENSE-POLOT.txt"
cp patches/betaflight-hitl.patch scripts/build-betaflight-hitl.sh "$kit/licence/"
cp docs/FIRMWARE_SOURCE.txt "$kit/licence/"
cat >"$kit/apply-settings.sh" <<'S'
#!/bin/sh
# Give the board the settings in settings.cli, line by line, and save them. If
# any line is refused, nothing is saved and the refused ones are named.
#   sh apply-settings.sh /dev/cu.usbmodem...
set -eu
cd "$(dirname "$0")"
port=${1:?the port of the board, /dev/cu.usbmodem...}
set --
while IFS= read -r line; do
	case $line in ''|'#'*) ;; *) set -- "$@" "$line" ;; esac
done < settings.cli
exec python3 -I scripts/fc_cli.py "$port" - "$@"
S
if [ -z "$KIND" ]; then
	cat >"$kit/READ-ME-FIRST.txt" <<T
$board: firmware for POLOT alone
==========================================================
It never drives a motor pin and cannot fly a craft. Plug in this board ONLY:
no other flight controller, and no radio on its USB cable. Radio off for
steps 1 to 3. Close Betaflight Configurator and POLOT.

Once, on a Mac: brew install dfu-util
  python3 -m venv ~/.polot-fc && ~/.polot-fc/bin/pip install pyserial
In each terminal:
  export PATH=~/.polot-fc/bin:\$PATH FC_IMAGE_IN_NIX=1

1. Back up:   sh scripts/fc-image.sh backup ~/fc-backups/$board
2. Flash:     sh scripts/fc-image.sh flash $(basename "$hex") --backup ~/fc-backups/$board
3. Settings:  sh apply-settings.sh /dev/cu.usbmodem...
4. Unplug, plug in. "version" must say that it flies a simulator.
5. python3 scripts/hitl_probe.py /dev/cu.usbmodem... 10 --nav
   Good: 100 % answered, median about 1 ms or less.

The firmware is Betaflight, changed: see the folder licence/.
T
else
cat >"$kit/READ-ME-FIRST.txt" <<T
$board: firmware that flies the craft AND plays in POLOT
==========================================================
Nobody has flown a real craft with it. PROPELLERS OFF until every check below
has passed. No battery unless a step says so. Video antenna on. Stop if one
spot gets too hot to touch. Plug in this board ONLY: no other flight
controller, and no radio on its USB cable. Radio off for steps 1 to 3. Close
Betaflight Configurator and POLOT.

Once, on a Mac: brew install dfu-util
  python3 -m venv ~/.polot-fc && ~/.polot-fc/bin/pip install pyserial
In each terminal:
  export PATH=~/.polot-fc/bin:\$PATH FC_IMAGE_IN_NIX=1

1. Back up:   sh scripts/fc-image.sh backup ~/fc-backups/$board
   It must end with "Backed up to". If not, stop.
2. Flash:     sh scripts/fc-image.sh flash $(basename "$hex") --backup ~/fc-backups/$board
   It erases the board. It must end with "Flashed".
3. Settings:  sh apply-settings.sh /dev/cu.usbmodem...
   If any line is refused nothing is saved: stop there.
4. Unplug, plug in. In the command line, "version" must say that it flies now,
   "status" must name the gyro.
5. In Configurator: the model turns the right way, the radio's channels move,
   the arm switch arms. With a battery, WITHOUT PROPELLERS: motors 1 to 4 are
   the right ones and turn the way the Motors tab shows.
6. The loop:  python3 scripts/hitl_probe.py /dev/cu.usbmodem... 10 --nav
   (battery off). Good: 100 % answered, median about 1 ms or less.
7. It does not arm now (REBOOT_REQD) until its power has been cut: unplug,
   plug in, and "version" says that it flies again.

Back to the board as it was:
  sh scripts/fc-image.sh restore ~/fc-backups/$board

The firmware is Betaflight, changed: see the folder licence/.
T
fi
find dist -maxdepth 1 -name "board-kit-$name.zip" -delete
(cd dist && python3 -c 'import shutil,sys; shutil.make_archive(sys.argv[1], "zip", ".", sys.argv[1])' "board-kit-$name")
echo "Made $kit and $kit.zip"
