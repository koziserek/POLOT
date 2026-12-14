#!/bin/sh
# Fetch the Bistro level for the map "Bistro" (godot/maps/bistro.tscn):
#   scripts/fetch-bistro.sh
#
# The level is "Bistro-Demo-Tweaked" by John James Gutib, a Godot port (by
# Logan Preshaw) of the Amazon Lumberyard Bistro: assets CC BY 4.0, code MIT.
# It is 900 MB, so it is not kept in this repository: this script downloads
# it into godot/bistro/ (which git ignores), where the map finds it. Its
# ATTRIBUTION and licence files come along; read them before passing the
# level on. Run it again to fetch the level afresh.
#
# What is changed on the way in:
# - the project's files sit under res://bistro/ instead of res://, so every
#   path in its scenes, materials and import settings is rewritten;
# - its walking character, its menu and its own project settings are left
#   out, and the three nodes of its main scene that need them are removed;
# - the brightness of glowing surfaces in physical units is dropped.
# Godot imports the level the next time it starts, which takes some minutes.
set -e
ROOT=$(cd "$(dirname "$0")/.." && pwd)
DEST=$ROOT/godot/bistro
URL=${BISTRO_URL:-https://github.com/Jamsers/Bistro-Demo-Tweaked.git}
# An untrusted download gets a new, empty directory of its own.
WORK=$(mktemp -d "${TMPDIR:-/tmp}/polot-bistro.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
if [ -n "$BISTRO_FROM" ]; then
	# A copy already on this machine.
	SRC=$BISTRO_FROM
else
	echo "Downloading the level (about 900 MB)..."
	git clone --depth 1 --quiet "$URL" "$WORK/repo"
	SRC=$WORK/repo
fi
[ -f "$SRC/MainScene.tscn" ] || { echo "No MainScene.tscn in $SRC: not the Bistro project"; exit 1; }
rm -rf "$DEST"
mkdir -p "$DEST"
for part in Audio Materials Meshes Resources Scenes Scripts Textures MainScene.tscn ATTRIBUTION LICENSE-ASSETS LICENSE-CODE; do
	cp -r "$SRC/$part" "$DEST/"
done
rm -f "$DEST/Scenes/UI.tscn" "$DEST/Scripts/UIController.gd" "$DEST/Scripts/UIController.gd.uid" "$DEST/Scripts/LightChangeUtil.gd" "$DEST/Scripts/LightChangeUtil.gd.uid"
# Godot must not take the folder for a project of its own.
rm -f "$DEST/project.godot"
find "$DEST" -type f \( -name '*.tscn' -o -name '*.tres' -o -name '*.import' -o -name '*.gd' \) -exec sed -i 's|res://|res://bistro/|g' {} +
# The level's lights are in physical units, which this project does not use:
# its glowing surfaces keep their plain strength.
find "$DEST" -type f \( -name '*.tscn' -o -name '*.tres' \) -exec sed -i '/^emission_intensity = /d' {} +
# The main scene without its menu, the tool that needs the menu, and the
# walking character.
awk '
	/^\[ext_resource/ && (/Scenes\/UI\.tscn/ || /Scripts\/LightChangeUtil\.gd/ || /Godot-Human-For-Scale/) { next }
	/^\[node name="(UI|Light Change Utility|Human-For-Scale)" / { skip = 1; next }
	/^\[/ { skip = 0 }
	!skip { print }
' "$DEST/MainScene.tscn" >"$DEST/MainScene.tscn.new"
mv "$DEST/MainScene.tscn.new" "$DEST/MainScene.tscn"
echo "The level is in $DEST."
echo "Start the sim (or run: godot --path $ROOT/godot --headless --import) to import it; then choose the map Bistro."
