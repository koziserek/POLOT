#!/bin/sh
# Replace a finished film's sound with one song, laid in one piece:
#   scripts/film/lay_music.sh <name> [song]
# For films in which the music is the only sound (the citadel film: the craft
# sits silent on its pad). A render records the game's radio as it plays,
# and the encode then drops the frames between shots, which makes the music
# jump at every cut; this puts the song under promo/<name>.mp4 whole, faded
# in at the start and out at the end. The picture is not touched.
set -e
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
FILM=$ROOT/promo/${1:?which film}.mp4
SONG=${2:-$ROOT/Music/Bardcore/001_Citadel_Reel.ogg}
GAIN=${MUSIC_GAIN:-0.7}
FF="nix shell nixpkgs#ffmpeg -c"
LENGTH=$($FF ffprobe -v error -select_streams v:0 -show_entries stream=duration -of csv=p=0 "$FILM")
OUT_AT=$(awk -v l=$LENGTH 'BEGIN { printf "%.3f", l - 2.0 }')
TMP=${FILM%.mp4}.music.mp4
$FF ffmpeg -y -loglevel error -i "$FILM" -stream_loop -1 -i "$SONG" \
	-filter_complex "[1:a]aresample=48000,atrim=end=$LENGTH,afade=t=in:d=0.4,afade=t=out:st=$OUT_AT:d=2.0,volume=$GAIN[a]" \
	-map 0:v -map "[a]" -c:v copy -c:a aac -b:a 256k -t "$LENGTH" -movflags +faststart "$TMP"
mv "$TMP" "$FILM"
$FF ffprobe -v error -show_entries format=duration,size -show_entries stream=codec_name,duration -of default=nw=1 "$FILM"
