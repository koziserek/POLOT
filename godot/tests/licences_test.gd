extends SceneTree
## The licences a build carries and the start screen shows (licences.gd),
## headless:
##   godot --headless --path godot -s tests/licences_test.gd
## The engine tells its own licence, what is built into it and those
## licences in full; written out for a build the file holds the same, and
## without a place to write there is an error, not an empty notice; the
## start screen's window lists the engine first and has something to read
## for every entry. Quits with 1 if a check failed.

const Licences := preload("res://licences.gd")

var _failed := 0


func _check(what: String, ok: bool, detail := "") -> void:
	print("%s  %s %s" % ["ok  " if ok else "FAIL", what, detail])
	if not ok:
		_failed += 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var text := Licences.engine_text()
	_check("the engine's own licence is there", "Godot Engine contributors" in text and "Permission is hereby granted" in text)
	_check("with what is built into it", "FreeType" in text and "Licence: " in text, "%d parts" % Engine.get_copyright_info().size())
	_check("and those licences in full", "The licences in full" in text and "Apache License" in text and "Mozilla Public License" in text,
			"%d bytes" % text.length())
	var every := true
	for name: String in Engine.get_license_info():
		if not ("\n" + name + "\n") in text:
			every = false
	_check("every licence the engine names is given", every)

	# As a build has it written (a second Godot, with no project).
	var file := OS.get_user_data_dir().path_join("licences_test.txt")
	var script := ProjectSettings.globalize_path("res://licences.gd")
	var said := []
	var code := OS.execute(OS.get_executable_path(), ["--headless", "--audio-driver", "Dummy", "-s", script, "--", "--write=" + file], said, true)
	_check("written out for a build", code == 0 and FileAccess.get_file_as_string(file) == text, "exit %d" % code)
	DirAccess.remove_absolute(file)
	code = OS.execute(OS.get_executable_path(), ["--headless", "--audio-driver", "Dummy", "-s", script], said, true)
	_check("nowhere to write is an error", code != 0, "exit %d" % code)
	code = OS.execute(OS.get_executable_path(), ["--headless", "--audio-driver", "Dummy", "-s", script, "--", "--write=/no/such/folder/x.txt"], said, true)
	_check("a place that cannot be written is an error", code != 0, "exit %d" % code)

	var documents := Licences.documents()
	_check("the engine comes first on the start screen", documents.size() >= 4 and "Godot" in documents[0][0], "%d documents" % documents.size())
	var titles := PackedStringArray()
	for document: Array in documents:
		titles.append(document[0])
	_check("with Terrain3D's and the sea's", "Terrain3D LICENSE" in titles and "GodotOceanWaves LICENSE" in titles
			and "Shoreline and Ocean Waves LICENSE" in titles, ", ".join(titles))
	var dialog := Licences.dialog()
	root.add_child(dialog)
	var which: OptionButton = dialog.find_children("", "OptionButton", true, false)[0]
	var page: TextEdit = dialog.find_children("", "TextEdit", true, false)[0]
	var readable := page.text == text
	for i in which.item_count:
		which.select(i)
		which.item_selected.emit(i)
		if page.text.length() < 200:
			readable = false
			print("      nothing to read under \"%s\"" % which.get_item_text(i))
	_check("every entry has something to read", readable and which.item_count == documents.size())
	dialog.queue_free()
	quit(1 if _failed else 0)
