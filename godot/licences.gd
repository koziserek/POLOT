extends SceneTree
## The licences of what POLOT is made with, for a build to carry and for the
## start screen to show ("Licences").
##
## Godot is under the MIT licence and has other people's work built into it
## (FreeType, mbedTLS, zlib and many more), each with a notice that has to go
## wherever the engine goes. The engine knows them all itself: `engine_text`
## writes them out, so that the text is that of the very engine at work.
##
## For a build (scripts/build-release.sh, flake.nix), run on its own, with no
## project:
##   godot --headless -s godot/licences.gd -- --write=FILE
## which ends with an error if the engine gave nothing to write.
##
## A build keeps the texts in a folder `licences` beside the program (in a
## Mac's app, in Contents/Resources); `documents` finds them there.


func _init() -> void:
	var file := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--write="):
			file = arg.trim_prefix("--write=")
	if file == "":
		printerr("licences.gd: say where to write: -- --write=FILE")
		quit(2)
		return
	var text := engine_text()
	# (The engine's own licence and at least a few of its parts.)
	if Engine.get_license_text().length() < 200 or Engine.get_copyright_info().size() < 5 \
			or Engine.get_license_info().is_empty():
		printerr("licences.gd: the engine does not tell its licences")
		quit(1)
		return
	var out := FileAccess.open(file, FileAccess.WRITE)
	if out == null:
		printerr("licences.gd: cannot write %s: %s" % [file, error_string(FileAccess.get_open_error())])
		quit(1)
		return
	out.store_string(text)
	out.close()
	print("licences.gd: %s, %d parts, %d licence texts" % [file, Engine.get_copyright_info().size(), Engine.get_license_info().size()])
	quit(0)


## Godot's licence, then each part built into it with whose it is and under
## which licence, then those licences in full: what Godot's own COPYRIGHT.txt
## and LICENSE.txt say, for the engine that is running.
static func engine_text() -> String:
	var version: Dictionary = Engine.get_version_info()
	var lines := PackedStringArray()
	lines.append("POLOT runs on the Godot Engine, version %d.%d.%d (https://godotengine.org)." % [
			version.get("major", 0), version.get("minor", 0), version.get("patch", 0)])
	lines.append("")
	lines.append(Engine.get_license_text().strip_edges())
	lines.append("")
	lines.append("")
	lines.append("What is built into the engine, and under which licence")
	lines.append("(the licences are given in full further down)")
	for component: Dictionary in Engine.get_copyright_info():
		lines.append("")
		lines.append(str(component.get("name", "")))
		for part: Dictionary in component.get("parts", []):
			var files: Array = part.get("files", [])
			if not files.is_empty():
				lines.append("  Files: " + ", ".join(PackedStringArray(files)))
			for owner: String in part.get("copyright", []):
				lines.append("  (c) " + owner)
			lines.append("  Licence: " + str(part.get("license", "")))
	var texts: Dictionary = Engine.get_license_info()
	var names := texts.keys()
	names.sort()
	lines.append("")
	lines.append("")
	lines.append("The licences in full")
	for licence: String in names:
		lines.append("")
		lines.append("=".repeat(78))
		lines.append(licence)
		lines.append("-".repeat(78))
		lines.append(str(texts[licence]).strip_edges())
	return "\n".join(lines) + "\n"


## Where a build keeps its licence texts; "" where there is no such folder.
static func folder() -> String:
	var beside := OS.get_executable_path().get_base_dir()
	for place: String in [
			beside.path_join("licences"),
			# A Mac's app: POLOT.app/Contents/MacOS/POLOT.
			beside.path_join("../Resources/licences"),
			# From the source tree, or as Nix installs it.
			ProjectSettings.globalize_path("res://").path_join("../licences")]:
		if DirAccess.dir_exists_absolute(place):
			return place
	return ""


## What there is to read: [title, the file it is in], the engine's own
## first, with no file: that one comes from the engine itself.
static func documents() -> Array:
	var found := [["Godot Engine and what is built into it", ""]]
	var seen := {}
	var kept := folder()
	if kept != "":
		var names := Array(DirAccess.get_files_at(kept))
		names.sort()
		for file: String in names:
			# (The engine's is shown from the engine.)
			if file.get_extension() == "txt" and file != "Godot-Engine.txt":
				found.append([file.get_basename().replace("-", " "), kept.path_join(file)])
				seen[file] = true
	# Without the folder (from the source tree): what the project itself holds.
	for known: Array in [
			["Terrain3D-LICENSE.txt", "res://addons/terrain_3d/LICENSE.txt"],
			["Shoreline-and-Ocean-Waves-LICENSE.txt", "res://maps/shore/LICENSE.txt"],
			["GodotOceanWaves-LICENSE.txt", "res://maps/shore/ocean/LICENSE.txt"],
			["BarlowCondensed-OFL.txt", "res://ui/fonts/BarlowCondensed-OFL.txt"],
			["IBMPlexSans-OFL.txt", "res://ui/fonts/IBMPlexSans-OFL.txt"],
			["POLOT-LICENSE.txt", "res://../LICENSE"]]:
		if not seen.has(known[0]) and FileAccess.file_exists(known[1]):
			found.append([String(known[0]).get_basename().replace("-", " "), known[1]])
	return found


## The window the start screen opens: a list of the documents, and the one
## chosen to read.
static func dialog() -> PopupPanel:
	var popup := PopupPanel.new()
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.custom_minimum_size = Vector2(900.0, 620.0)
	popup.add_child(box)
	var about := Label.new()
	about.text = "POLOT is free software under the GNU General Public License, version 3; its source is at https://github.com/koziserek/POLOT. It is made with other people's work, under these licences:"
	about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(about)
	var which := OptionButton.new()
	box.add_child(which)
	var text := TextEdit.new()
	text.editable = false
	text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	text.add_theme_font_size_override("font_size", 14)
	box.add_child(text)
	var all := documents()
	for document: Array in all:
		which.add_item(document[0])
	var show := func(i: int) -> void:
		var file: String = all[i][1]
		text.text = engine_text() if file == "" else FileAccess.get_file_as_string(file)
	which.item_selected.connect(show)
	show.call(0)
	var done := Button.new()
	done.text = "Done"
	done.pressed.connect(popup.hide)
	box.add_child(done)
	return popup
