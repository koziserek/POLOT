#!/bin/sh
# Lay the music under the technical film in one piece:
#   scripts/film/tech_sound.sh [raw name] [finished name]
# The film is rendered without music (FILM_NO_MUSIC=1 scripts/film/render.sh
# scripts/film/promo_tech.gd tech_raw), which leaves promo/tech_raw.mp4 with
# the aircraft's sound only, promo/tech_raw.segments (the kept stretches)
# and promo/tech_raw.log (where the script says when the radio changes
# station). This writes promo/tech.mp4: the same picture, untouched, with
# - the aircraft's sound, faded over a few milliseconds each side of every
#   picture cut so that it does not click there;
# - the first station's song from the start, crossfaded over a second into
#   the second station's song at the moment the station changes on screen,
#   faded in at the start and out at the end.
set -e
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
RAW=$ROOT/promo/${1:-tech_raw}
OUT=$ROOT/promo/${2:-tech}.mp4
FIRST=${FIRST:-$ROOT/Music/Jazz_Electro/001_Updraft_Swing.ogg}
SECOND=${SECOND:-$ROOT/Music/Rave/001_Prop_Wash.ogg}
# How loud each is in the mix (linear).
MUSIC_GAIN=${MUSIC_GAIN:-0.6}
CRAFT_GAIN=${CRAFT_GAIN:-1.0}
CROSS=1.0
EDGE=0.006
FF="nix shell nixpkgs#ffmpeg -c"
LENGTH=$($FF ffprobe -v error -show_entries format=duration -of csv=p=0 "$RAW.mp4")
CHANGE=$(sed -n 's/^film: station changes at \([0-9.]*\).*/\1/p' "$RAW.log" | tail -1)
[ -n "$CHANGE" ] || { echo "no 'film: station changes at' line in $RAW.log"; exit 1; }
# The aircraft's sound, stretch by stretch of the cut, each with soft edges.
GRAPH=$(awk -v edge=$EDGE '
	{ len = ($2 - $1) / 60.0
	  printf "[0:a]atrim=start=%.6f:end=%.6f,asetpts=PTS-STARTPTS,afade=t=in:d=%s,afade=t=out:st=%.6f:d=%s[c%d];", t, t + len, edge, len - edge, edge, NR
	  t += len; names = names "[c" NR "]" }
	END { printf "%sconcat=n=%d:v=0:a=1,volume=%s[craft];", names, NR, gain }' gain=$CRAFT_GAIN "$RAW.segments")
# The music: the first song until the change, then the second, crossed over.
FIRST_LEN=$(awk -v c=$CHANGE -v x=$CROSS 'BEGIN { printf "%.3f", c + x / 2 }')
SECOND_LEN=$(awk -v c=$CHANGE -v x=$CROSS -v l=$LENGTH 'BEGIN { printf "%.3f", l - c + x / 2 }')
OUT_AT=$(awk -v l=$LENGTH 'BEGIN { printf "%.3f", l - 1.2 }')
GRAPH="$GRAPH[1:a]aresample=48000,atrim=end=$FIRST_LEN,asetpts=PTS-STARTPTS[m1];[2:a]aresample=48000,atrim=end=$SECOND_LEN,asetpts=PTS-STARTPTS[m2];[m1][m2]acrossfade=d=$CROSS:c1=tri:c2=tri,afade=t=in:d=0.4,afade=t=out:st=$OUT_AT:d=1.2,volume=$MUSIC_GAIN[music];[craft][music]amix=inputs=2:duration=first:normalize=0,alimiter=limit=0.95[a]"
echo "film $LENGTH s, station changes at $CHANGE s"
$FF ffmpeg -y -loglevel error -i "$RAW.mp4" -i "$FIRST" -i "$SECOND" -filter_complex "$GRAPH" \
	-map 0:v -map "[a]" -c:v copy -c:a aac -b:a 256k -t "$LENGTH" -movflags +faststart "$OUT"
$FF ffprobe -v error -show_entries format=duration,size -show_entries stream=codec_name,width,height,r_frame_rate,nb_frames -of default=nw=1 "$OUT"
