#!/bin/sh
# scripts/fc-image.sh against pretend devices (no hardware, no dfu-util
# needed): that it reads and writes the board it was given and nothing else.
#   scripts/tests/fc_image_test.sh
set -u
here=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d)
trap 'find "$t" -delete' EXIT
mkdir -p "$t/scripts" "$t/bin" "$t/dev"
cp "$here/fc-image.sh" "$t/scripts/"
export T="$t"

# A dfu-util that knows the serial numbers in $T/dfu, each with its flash.
cat >"$t/bin/dfu-util" <<'S'
#!/bin/sh
echo "$*" >>"$T/calls"
list= serial= up= down= at=
while [ $# -gt 0 ]; do
	case "$1" in
	-l) list=1 ;;
	-S) serial=$2; shift ;;
	-U) up=$2; shift ;;
	-D) down=$2; shift ;;
	-s) at=$2; shift ;;
	-d | -a) shift ;;
	esac
	shift
done
if [ -n "$list" ]; then
	while read -r s; do
		[ -z "$serial" ] || [ "$s" = "$serial" ] || continue
		echo "Found DFU: [0483:df11] ver=2200, devnum=9, cfg=1, intf=0, path=\"1-1\", alt=0, name=\"@Internal Flash  /0x08000000/256*02Kg\", serial=\"$s\""
	done <"$T/dfu"
	exit 0
fi
[ -n "$serial" ] || { echo "no serial given"; exit 9; }
grep -qx "$serial" "$T/dfu" || exit 74
f=$T/flash.$serial
if [ -n "$down" ]; then
	{ cat "$down"; head -c $((524288 - $(wc -c <"$down"))) /dev/zero | tr '\0' '\377'; } >"$f"
elif [ -n "$up" ]; then
	n=$(echo "$at" | cut -d: -f2)
	head -c "$n" "$f" >"$up"
	case "$at" in *:leave) sed -i.old "/^$serial\$/d" "$T/dfu"; exit 74 ;; esac
fi
S
# A command line that gives a name, and goes to the bootloader on `bl`.
cat >"$t/scripts/fc_cli.py" <<'S'
import os, sys
t = os.environ["T"]
port, out, cmds = sys.argv[1], sys.argv[2], sys.argv[3:]
if not os.path.exists(port):
    sys.exit("no such port")
for c in cmds:
    if c == "bl":
        open(t + "/dfu", "a").write("BOARD1\n")
        continue
    text = "# Betaflight / STM32G47X (G473) 4.5.0\n# board: manufacturer_id: X, board_name: TESTBOARD\n"
    if out == "-":
        print(text, end="")
    else:
        open(os.path.join(out, c.replace(" ", "_") + ".txt"), "w").write(text)
S
cat >"$t/bin/python3" <<S
#!/bin/sh
[ "\$1" = -c ] && [ "\$2" = "import serial" ] && exit 0
exec $(command -v python3) "\$@"
S
chmod +x "$t/bin/dfu-util" "$t/bin/python3"
export PATH="$t/bin:$PATH" FC_IMAGE_IN_NIX=1 POLOT_FC_PORT="$t/dev/board"

fail=0
fresh() {
	: >"$t/dfu"; : >"$t/calls"; : >"$t/dev/board"
	head -c 524288 /dev/urandom >"$t/flash.BOARD1"
	head -c 524288 /dev/urandom >"$t/flash.RADIO"
	cp "$t/flash.BOARD1" "$t/was.BOARD1"; cp "$t/flash.RADIO" "$t/was.RADIO"
}
run() { sh "$t/scripts/fc-image.sh" "$@" >"$t/out" 2>&1; }
ok() { if [ "$2" = 0 ]; then echo "ok    $1"; else echo "FAIL  $1"; sed 's/^/        /' "$t/out"; fail=1; fi; }
same() { cmp -s "$t/flash.$1" "$t/was.$1"; }
no() { if "$@"; then return 1; else return 0; fi; }

head -c 200000 /dev/urandom >"$t/betaflight_TESTBOARD.bin"
cp "$t/betaflight_TESTBOARD.bin" "$t/betaflight_TESTBOARD_V2.bin"
head -c 16 /dev/urandom >"$t/tiny_TESTBOARD.bin"

fresh; run backup "$t/bk"; r=$?
[ $r = 0 ] && cmp -s "$t/bk/image.bin" "$t/was.BOARD1" && no grep -q "Could not start" "$t/out"; ok "a backup is the board's flash, and no false alarm" $?
fresh; cp "$t/bk/image.bin" "$t/flash.BOARD1"; run flash "$t/betaflight_TESTBOARD.bin" --backup "$t/bk"; r=$?
[ $r = 0 ] && head -c 200000 "$t/flash.BOARD1" | cmp -s - "$t/betaflight_TESTBOARD.bin"; ok "flashes the board, its backup named" $?
run restore "$t/bk"; r=$?
[ $r = 0 ] && cmp -s "$t/flash.BOARD1" "$t/bk/image.bin"; ok "and restores it" $?

fresh; echo RADIO >"$t/dfu"
no run flash "$t/betaflight_TESTBOARD.bin" --no-backup && same RADIO && same BOARD1; ok "another device in its bootloader: nothing is written" $?
no run restore "$t/bk" && same RADIO && same BOARD1; ok "nor restored" $?
no run backup "$t/bk2" && [ ! -e "$t/bk2/image.bin" ]; ok "nor taken for the board in a backup" $?
fresh; printf 'RADIO\nBOARD1\n' >"$t/dfu"
no run flash "$t/betaflight_TESTBOARD.bin" --no-backup --already-in-dfu && same RADIO && same BOARD1; ok "two in their bootloader: neither" $?
fresh; echo BOARD1 >"$t/dfu"
run flash "$t/betaflight_TESTBOARD.bin" --no-backup --already-in-dfu && no same BOARD1; ok "the only one, and said to be there: flashed" $?

fresh; no run flash "$t/betaflight_TESTBOARD.bin" && same BOARD1; ok "no backup named: refused" $?
fresh; mkdir -p "$t/bad"; cp "$t/bk/"* "$t/bad/"; echo x >>"$t/bad/image.bin"
no run flash "$t/betaflight_TESTBOARD.bin" --backup "$t/bad" && same BOARD1; ok "a damaged backup: refused" $?
fresh; no run flash "$t/betaflight_TESTBOARD_V2.bin" --no-backup && same BOARD1; ok "another board's file: refused" $?
fresh; run flash "$t/betaflight_TESTBOARD_V2.bin" --no-backup --any-board && no same BOARD1; ok "unless told" $?
fresh; no run flash "$t/tiny_TESTBOARD.bin" --no-backup && same BOARD1; ok "16 bytes of firmware: refused" $?
fresh; find "$t/dev/board" -delete; no run flash "$t/betaflight_TESTBOARD.bin" --no-backup && same BOARD1; ok "no board: refused" $?
exit $fail
