#!/bin/sh
# Back up a flight controller's whole flash, and put it back: the firmware
# and its settings together, byte for byte, as they were. For STM32 boards
# (Betaflight's F4, F7, G4 and H7) through their ROM bootloader (USB DFU).
#   scripts/fc-image.sh backup [DIR]   (default fc-backups/<board>-<date>/)
#   scripts/fc-image.sh restore DIR
#   scripts/fc-image.sh flash FIRMWARE.hex|.bin --backup DIR   (whole flash erased first)
# The backup holds image.bin (the whole internal flash), layout.txt (the
# flash's sectors as the bootloader gives them, checked before a restore),
# sha256.txt, and the board's own account of itself from its command line:
# version, status, `diff all` and `dump all` (settings that can also be
# pasted into the command line of any firmware, by hand).
#
# Reading is done twice and compared. A restore writes the image back,
# reads the flash again and compares it with the image, then starts the
# board. Nothing is ever saved on the board from its command line.
#
# The board is found under /dev/serial/by-id (a Betaflight one), or named:
# POLOT_FC_PORT=/dev/ttyACM1. It goes into its bootloader by the command
# line's `bl`, and what is read or written after that is the one device that
# has just come up in a bootloader, by its serial number: a radio that is
# switched off but plugged in may show as one too. A board already in its
# bootloader (held boot button, or a failed flash) is taken only with
# --already-in-dfu, and only if it is the only one.
#
# `flash` wants the backup made of the board (--backup DIR, checked) or to be
# told there is none (--no-backup), and a file named for the board
# (..._<board_name>.hex) or --any-board.
#
# Needs read and write access to the board in its bootloader (USB 0483:df11)
# besides the serial port (dialout). On NixOS:
#   services.udev.extraRules = ''
#     SUBSYSTEM=="usb", ATTRS{idVendor}=="0483", ATTRS{idProduct}=="df11", MODE="0660", GROUP="dialout"
#   '';
# Flashing erases the whole flash, the settings with it (as Configurator's
# "full chip erase"): paste the backup's diff_all.txt back in, by
# fc_cli.py or by hand.
#
# Tools (dfu-util, pyserial) come from Nix; without it, from the system. On
# a Mac:
#   brew install dfu-util
#   python3 -m venv ~/.polot-fc && ~/.polot-fc/bin/pip install pyserial
#   PATH=~/.polot-fc/bin:$PATH scripts/fc-image.sh backup
# The board is there /dev/cu.usbmodem*; with several, name it.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
root=$(dirname "$here")

if [ -z "${FC_IMAGE_IN_NIX:-}" ] && command -v nix >/dev/null; then
	FC_IMAGE_IN_NIX=1 exec nix shell --impure \
		--expr 'with import <nixpkgs> {}; [ dfu-util (python3.withPackages (p: [ p.pyserial ])) ]' \
		-c sh "$0" "$@"
fi

die() {
	echo "fc-image: $*" >&2
	exit 1
}

for tool in dfu-util python3; do
	command -v $tool >/dev/null || die "$tool is missing (see the top of $0)"
done
python3 -c 'import serial' 2>/dev/null || die "Python's pyserial is missing (see the top of $0)"

size() {
	wc -c <"$1" | tr -d ' '
}

# In the current folder: write, or check, sha256.txt.
sha256() {
	if command -v sha256sum >/dev/null; then sha256sum "$@"; else shasum -a 256 "$@"; fi
}

usage() {
	sed -n '2,7p' "$0" | sed 's/^# \{0,1\}//'
	exit 2
}

port() {
	if [ -n "${POLOT_FC_PORT:-}" ]; then
		echo "$POLOT_FC_PORT"
		return
	fi
	set -- /dev/serial/by-id/*Betaflight*
	[ $# -le 1 ] || die "several flight controllers ($*): unplug the others, or name the board's port with POLOT_FC_PORT"
	[ -e "$1" ] && { echo "$1"; return; }
	# A Mac's name does not say what is on it: only if there is but one.
	set -- /dev/cu.usbmodem*
	if [ $# -gt 1 ]; then
		die "several USB serial devices ($*): name the board's with POLOT_FC_PORT"
	elif [ -e "$1" ]; then
		echo "$1"
	fi
}

# Every STM32 now in its bootloader, by serial number.
dfu_serials() {
	dfu-util -d 0483:df11 -l 2>/dev/null | grep '0483:df11' | grep 'alt=0' |
		sed -n 's/.*serial="\([^"]*\)".*/\1/p' | sort -u
}

# The one this run reads and writes, once known (`to_dfu`), and nothing else.
dfu_serial=
dfu() {
	[ -n "$dfu_serial" ] || die "no board chosen"
	dfu-util -d 0483:df11 -S "$dfu_serial" -a 0 "$@"
}

# The bootloader's line for alternate 0 (the internal flash).
dfu_flash() {
	dfu-util -d 0483:df11 -S "$dfu_serial" -l 2>/dev/null | grep '0483:df11' | grep 'alt=0' |
		grep "serial=\"$dfu_serial\"" | head -n 1
}

# Take `$1`, the serial numbers of one device or several, as the board.
take() {
	[ "$(echo "$1" | wc -l)" -eq 1 ] || die "several devices in their bootloader ($(echo $1)): unplug all but the board"
	[ "$1" != UNKNOWN ] || die "no access to the device in its bootloader: see the udev rule at the top of $0"
	dfu_serial=$1
}

# Into the bootloader: by the command line, unless told it is there.
to_dfu() {
	before=$(dfu_serials)
	if [ -n "$already" ]; then
		[ -n "$before" ] || die "nothing is in its bootloader"
		take "$before"
		return
	fi
	[ -z "$before" ] || die "a device is in its bootloader already ($(echo $before)). A radio or another board? Unplug it. If it is this board (after a failed flash, say), and nothing else: again with --already-in-dfu"
	p=$(port)
	[ -n "$p" ] || die "no Betaflight board found (under /dev/serial/by-id, or /dev/cu.usbmodem* on a Mac)"
	echo "Rebooting $p into its bootloader"
	python3 -I "$here/fc_cli.py" "$p" - bl
	i=0
	while [ -z "$(dfu_serials)" ]; do
		i=$((i + 1))
		[ "$i" -lt 30 ] || die "the board did not come up in its bootloader: if the kernel log (journalctl -k) shows \"device descriptor read\" errors, the bootloader failed to start its USB (it does, now and then): unplug the board, plug it in again and run this again (nothing was written); otherwise, see the udev rule at the top of $0"
		sleep 0.5
	done
	take "$(dfu_serials)"
}

# The flash's sector layout, e.g. "/0x08000000/04*016Kg,01*064Kg,07*128Kg".
layout() {
	dfu_flash | sed -n 's/.*name="@Internal Flash *\([^"]*\)".*/\1/p'
}

# Bytes in a layout: the sum of count*size over its sector groups. A flash
# of two banks may be given in two parts, each with its address: they must
# follow on from one another.
layout_bytes() {
	python3 -I -c '
import re, sys
parts = sys.argv[1].strip("/ ").split("/")
total = 0
for address, groups in zip(parts[::2], parts[1::2]):
    if int(address, 16) != 0x08000000 + total:
        sys.exit("fc-image: the flash is in parts that do not join: " + sys.argv[1])
    for group in groups.split(","):
        count, size, unit = re.match(r" *(\d+)\*(\d+)([ KM])", group).groups()
        total += int(count) * int(size) * {"K": 1024, "M": 1048576, " ": 1}[unit]
print(total)' "$1"
}

# An Intel hex file as the bytes to write from 0x08000000 on, gaps 0xff.
hex_to_bin() {
	python3 -I -c '
import sys
base, out = 0, {}
for line in open(sys.argv[1]):
    rec = bytes.fromhex(line.strip()[1:])
    if sum(rec) & 0xff or len(rec) != rec[0] + 5:
        sys.exit("fc-image: a damaged line in " + sys.argv[1])
    address, kind, data = rec[1] << 8 | rec[2], rec[3], rec[4:-1]
    if kind == 0:
        out[base + address] = data
    elif kind == 2:
        base = int.from_bytes(data, "big") << 4
    elif kind == 4:
        base = int.from_bytes(data, "big") << 16
    elif kind == 1:
        break
start = min(out)
if start != 0x08000000:
    sys.exit("fc-image: %s starts at 0x%08x, not 0x08000000" % (sys.argv[1], start))
image = bytearray(b"\xff" * (max(a + len(d) for a, d in out.items()) - start))
for a, d in out.items():
    image[a - start:a - start + len(d)] = d
open(sys.argv[2], "wb").write(image)' "$1" "$2"
}

# Back to the firmware: DfuSe's "leave", after a read of a few bytes (one
# after an empty download fails in dfu-util 0.11).
leave() {
	# (dfu-util may well say it failed: the board is gone before it answers.)
	dfu -s 0x08000000:4:leave -U "$tmp/leave.bin" >/dev/null 2>&1 || true
	i=0
	while dfu_serials | grep -qx "$dfu_serial"; do
		i=$((i + 1))
		if [ "$i" -ge 10 ]; then
			echo "Could not start the firmware: unplug the board and plug it in again."
			return
		fi
		sleep 0.5
	done
}

# The name the board on port `$1` gives itself.
board_name() {
	python3 -I "$here/fc_cli.py" "$1" - version |
		sed -n 's/.*# Betaflight \/ \([A-Z0-9_]*\) .*/\1/p; s/.*board_name: \([A-Za-z0-9_]*\).*/\1/p' |
		tail -n 1
}

tmp=$(mktemp -d)
trap 'find "$tmp" -delete' EXIT

backup() {
	p=
	[ -n "$already" ] || p=$(port)
	[ -z "$p" ] || board=$(board_name "$p")
	dir=${1:-$root/fc-backups/${board:-board}-$(date +%Y%m%d-%H%M%S)}
	mkdir -p "$dir"
	if [ -n "$p" ]; then
		echo "Reading the settings from $p"
		python3 -I "$here/fc_cli.py" "$p" "$dir" version status 'diff all' 'dump all'
	else
		echo "Board already in its bootloader: the flash only, no settings as text"
	fi
	to_dfu
	l=$(layout)
	[ -n "$l" ] || die "could not read the flash's layout from the bootloader"
	n=$(layout_bytes "$l")
	echo "$l" >"$dir/layout.txt"
	echo "Reading $n bytes of flash ($l), twice"
	dfu -s "0x08000000:$n" -U "$dir/image.bin" >"$tmp/log" 2>&1 || { cat "$tmp/log"; die "reading the flash failed"; }
	dfu -s "0x08000000:$n" -U "$tmp/again.bin" >"$tmp/log" 2>&1 || { cat "$tmp/log"; die "reading the flash failed"; }
	[ "$(size "$dir/image.bin")" = "$n" ] || die "read $(size "$dir/image.bin") bytes, not $n"
	cmp -s "$dir/image.bin" "$tmp/again.bin" || die "two readings of the flash differ"
	(cd "$dir" && sha256 image.bin >sha256.txt)
	leave
	echo "Backed up to $dir"
}

restore() {
	dir=${1:-}
	[ -n "$dir" ] && [ -f "$dir/image.bin" ] || usage
	(cd "$dir" && sha256 -c sha256.txt >/dev/null) || die "$dir/image.bin does not match its sha256.txt"
	to_dfu
	l=$(layout)
	[ "$l" = "$(cat "$dir/layout.txt")" ] ||
		die "this board's flash ($l) is not the backup's ($(cat "$dir/layout.txt")): another kind of board?"
	n=$(layout_bytes "$l")
	echo "Writing $n bytes of flash from $dir"
	dfu -s 0x08000000 -D "$dir/image.bin" >"$tmp/log" 2>&1 || { cat "$tmp/log"; die "writing the flash failed (the board stays in its bootloader: run the restore again, with --already-in-dfu)"; }
	dfu -s "0x08000000:$n" -U "$tmp/check.bin" >"$tmp/log" 2>&1 || { cat "$tmp/log"; die "reading the flash back failed"; }
	cmp -s "$dir/image.bin" "$tmp/check.bin" || die "the flash does not read back as the image (the board stays in its bootloader: run the restore again, with --already-in-dfu)"
	leave
	echo "Restored from $dir"
}

flash() {
	fw=${1:-}
	[ -n "$fw" ] && [ -f "$fw" ] || usage
	case "$fw" in
	*.hex) hex_to_bin "$fw" "$tmp/fw.bin" ;;
	*.bin) cp "$fw" "$tmp/fw.bin" ;;
	*) die "$fw: a .hex or .bin, please" ;;
	esac
	[ "$(size "$tmp/fw.bin")" -ge 100000 ] || die "$fw holds $(size "$tmp/fw.bin") bytes: no flight controller's firmware"
	if [ -n "$backup" ]; then
		[ -f "$backup/image.bin" ] || die "$backup holds no image.bin: make a backup first"
		(cd "$backup" && sha256 -c sha256.txt >/dev/null 2>&1) || die "$backup/image.bin does not match its sha256.txt"
	elif [ -z "$no_backup" ]; then
		die "this erases the board. Name its backup (--backup DIR, from \"$0 backup DIR\"), or say --no-backup"
	fi
	if [ -z "$already" ]; then
		p=$(port)
		[ -n "$p" ] || die "no Betaflight board found"
		board=$(board_name "$p")
		[ -n "$board" ] || die "the board on $p did not give its name"
		if [ -z "$any_board" ]; then
			case "$(basename "$fw")" in
			"$board".* | *_"$board".*) ;;
			*) die "the board is a $board, and $(basename "$fw") is not named for it (--any-board if you are sure)" ;;
			esac
		fi
		if [ -n "$backup" ] && [ -f "$backup/version.txt" ]; then
			grep -qw "$board" "$backup/version.txt" || die "the backup in $backup is not of a $board"
		fi
	fi
	to_dfu
	n=$(layout_bytes "$(layout)")
	[ "$(size "$tmp/fw.bin")" -le "$n" ] || die "$fw is bigger than the flash"
	echo "Erasing the flash and writing $(size "$tmp/fw.bin") bytes from $fw"
	dfu -s 0x08000000:mass-erase:force -D "$tmp/fw.bin" >"$tmp/log" 2>&1 || { cat "$tmp/log"; die "flashing failed (the board stays in its bootloader: flash again, or restore, with --already-in-dfu)"; }
	dfu -s "0x08000000:$(size "$tmp/fw.bin")" -U "$tmp/check.bin" >"$tmp/log" 2>&1 || { cat "$tmp/log"; die "reading the flash back failed"; }
	cmp -s "$tmp/fw.bin" "$tmp/check.bin" || die "the flash does not read back as the firmware (the board stays in its bootloader: flash again, or restore, with --already-in-dfu)"
	leave
	echo "Flashed $fw"
}

already= backup= no_backup= any_board= what= file=
while [ $# -gt 0 ]; do
	case "$1" in
	--already-in-dfu) already=1 ;;
	--no-backup) no_backup=1 ;;
	--any-board) any_board=1 ;;
	--backup)
		[ $# -ge 2 ] || usage
		backup=$2
		shift
		;;
	-*) usage ;;
	*) if [ -z "$what" ]; then what=$1; elif [ -z "$file" ]; then file=$1; else usage; fi ;;
	esac
	shift
done
case "$what" in
backup) backup "$file" ;;
restore) restore "$file" ;;
flash) flash "$file" ;;
*) usage ;;
esac
