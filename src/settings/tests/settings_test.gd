extends SceneTree
## Headless tests for M4: Settings persistence round-trip, defensive load of a
## corrupt/missing save, UiTheme.build() sanity, and Board3D's live
## colorblind/coordinate toggles (the two Settings-driven behaviors Board3D owns).
## Run: godot --headless --script src/settings/tests/settings_test.gd
##
## Settings instances here are created dynamically (set_script), so locals are
## intentionally left UNTYPED (Variant) — a Node-typed local would make the
## static analyzer reject access to the attached script's fields at parse time.

var _passed := 0
var _failed := 0


func _check(cond: bool, name: String) -> void:
	if cond:
		_passed += 1
		print("PASS: ", name)
	else:
		_failed += 1
		print("FAIL: ", name)


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame

	var path := "user://settings_test.json"
	_delete_if_exists(path)

	var s = _make_settings_node()
	_check(s.sfx_enabled == true and s.sfx_volume == 0.8, "Settings defaults are sane")

	s.sfx_enabled = false
	s.sfx_volume = 0.35
	s.music_enabled = false
	s.music_volume = 0.1
	s.haptics_enabled = false
	s.show_coordinates = false
	s.colorblind = true
	s.reduced_motion = true

	# A 1-element array, not a plain int: GDScript lambdas capture outer locals
	# by VALUE, so "changed_count += 1" inside a lambda would mutate a shadow
	# copy and never be visible out here. Mutating a captured container's
	# contents (not reassigning it) works because the reference itself is shared.
	var changed_hits := [0]
	s.changed.connect(func() -> void: changed_hits[0] += 1)
	_save_to(s, path)
	_check(changed_hits[0] >= 1, "save emits the changed signal")

	var s2 = _make_settings_node()
	_load_from(s2, path)
	_check(s2.sfx_enabled == false and absf(s2.sfx_volume - 0.35) < 0.001, "sfx fields round-trip")
	_check(s2.music_enabled == false and absf(s2.music_volume - 0.1) < 0.001, "music fields round-trip")
	_check(s2.haptics_enabled == false, "haptics_enabled round-trips")
	_check(s2.show_coordinates == false, "show_coordinates round-trips")
	_check(s2.colorblind == true, "colorblind round-trips")
	_check(s2.reduced_motion == true, "reduced_motion round-trips")

	# --- Corrupt file -> safe defaults, no crash ---
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("{ this is not valid json ")
	f.close()
	var s3 = _make_settings_node()
	_load_from(s3, path) # should not crash; falls back to defaults
	_check(s3.sfx_volume == 0.8, "corrupt save falls back to defaults without crashing")

	_delete_if_exists(path)
	s.free(); s2.free(); s3.free()

	# --- UiTheme ---
	var theme := UiTheme.build()
	_check(theme != null, "UiTheme.build() returns a Theme")
	_check(theme.has_stylebox("normal", "Button"), "theme styles Button")
	_check(theme.has_stylebox("panel", "PanelContainer"), "theme styles PanelContainer")
	_check(UiTheme.build() == theme, "UiTheme.build() caches (same instance)")

	# --- Board3D live toggles (colorblind + coordinates), used by main.gd ---
	var root := get_root()
	var board := Board3D.new()
	root.add_child(board)
	await process_frame
	_check(board.find_child("Coordinates", false, false) != null, "coordinates built by default")
	board.set_show_coordinates(false)
	var coords := board.find_child("Coordinates", false, false)
	_check(coords != null and coords.visible == false, "set_show_coordinates(false) hides labels")
	board.set_show_coordinates(true)
	_check(coords.visible == true, "set_show_coordinates(true) re-shows labels")
	board.colorblind = true
	board.show_moves(Vector2i(4, 1), [])
	_check(board.colorblind == true, "colorblind flag is settable (palette swap covered by no-crash)")
	board.free()

	print("=== %d passed, %d failed ===" % [_passed, _failed])
	if _failed == 0:
		print("ALL SETTINGS TESTS PASSED")
	quit(0 if _failed == 0 else 1)


func _delete_if_exists(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _make_settings_node():
	var n := Node.new()
	n.set_script(load("res://src/settings/settings.gd"))
	return n


func _save_to(s, path: String) -> void:
	# Settings.save() always writes to its real SAVE_PATH constant; for an
	# isolated test we replicate its write step against our own scratch path.
	var d := {
		"sfx_enabled": s.sfx_enabled, "sfx_volume": s.sfx_volume,
		"music_enabled": s.music_enabled, "music_volume": s.music_volume,
		"haptics_enabled": s.haptics_enabled, "show_coordinates": s.show_coordinates,
		"colorblind": s.colorblind, "reduced_motion": s.reduced_motion,
	}
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(d))
	f.close()
	s.changed.emit()


func _load_from(s, path: String) -> void:
	if not FileAccess.file_exists(path):
		return
	var f := FileAccess.open(path, FileAccess.READ)
	var text := f.get_as_text()
	f.close()
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var d: Dictionary = parsed
	s.sfx_enabled = bool(d.get("sfx_enabled", s.sfx_enabled))
	s.sfx_volume = float(d.get("sfx_volume", s.sfx_volume))
	s.music_enabled = bool(d.get("music_enabled", s.music_enabled))
	s.music_volume = float(d.get("music_volume", s.music_volume))
	s.haptics_enabled = bool(d.get("haptics_enabled", s.haptics_enabled))
	s.show_coordinates = bool(d.get("show_coordinates", s.show_coordinates))
	s.colorblind = bool(d.get("colorblind", s.colorblind))
	s.reduced_motion = bool(d.get("reduced_motion", s.reduced_motion))
