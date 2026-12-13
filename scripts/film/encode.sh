#!/bin/sh
# Cut the kept stretches out of promo/<name>.avi and encode them:
# scripts/film/encode.sh promo/<name>
set -e
BASE=${1:?which film}
[ -s "$BASE.segments" ] || { echo "no stretches listed in $BASE.segments: nothing was kept"; exit 1; }
# The movie's frames count from 0; a stretch "a b" is frames a to b-1.
VSEL=$(awk '{printf "%sbetween(n\\,%d\\,%d)", (NR>1?"+":""), $1, $2-1}' "$BASE.segments")
ASEL=$(awk '{printf "%sbetween(t\\,%f\\,%f)", (NR>1?"+":""), $1/60.0, $2/60.0}' "$BASE.segments")
nix shell nixpkgs#ffmpeg -c ffmpeg -y -loglevel error -stats -i "$BASE.avi" \
	-vf "select='$VSEL',setpts=N/60/TB" -af "aselect='$ASEL',asetpts=N/SR/TB" \
	-c:v libx264 -preset slow -crf 16 -pix_fmt yuv420p -r 60 -c:a aac -b:a 256k -movflags +faststart "$BASE.mp4"
nix shell nixpkgs#ffmpeg -c ffprobe -v error -show_entries format=duration,size -show_entries stream=codec_name,width,height,r_frame_rate -of default=nw=1 "$BASE.mp4"
