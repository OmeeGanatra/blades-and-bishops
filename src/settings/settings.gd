extends Node
## Settings — global user preferences, persisted to user://settings.json.
##
## Registered as the autoload singleton "Settings". Holds cross-cutting prefs
## that aren't game state (that's Game/GameManager): sound, haptics, and
## accessibility. Any screen that mutates a field must call save() afterward,
## which persists to disk AND emits `changed` so listeners (Audio, Board3D,
## BattleAnimator) can react live.

signal changed

const SAVE_PATH := "user://settings.json"

var sfx_enabled: bool = true
var sfx_volume: float = 0.8
var music_enabled: bool = true
var music_volume: float = 0.5
var haptics_enabled: bool = true
var show_coordinates: bool = true
var colorblind: bool = false
var reduced_motion: bool = false

# --- Graphics & battle spectacle (M5) ---
## 0 Low, 1 Medium, 2 High, 3 Ultra. Phones default lower; the mobile renderer
## silently ignores the desktop-only features the upper tiers enable.
var graphics_quality: int = 1 if OS.has_feature("mobile") else 2
var bloom_enabled: bool = true
var fog_enabled: bool = true
var arena_enabled: bool = true
var powers_enabled: bool = true
var screen_shake: bool = true
var show_piece_values: bool = true
var confirm_moves: bool = true
## Arena mood preset index (see main.gd MOODS): 10 hand-tuned atmospheres.
var arena_mood: int = 0


func _ready() -> void:
	load_settings()


func load_settings() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		changed.emit()
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		push_warning("Settings: could not open %s for reading." % SAVE_PATH)
		changed.emit()
		return
	var text := f.get_as_text()
	f.close()

	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("Settings: save file was corrupt; using defaults.")
		changed.emit()
		return
	var d: Dictionary = parsed

	sfx_enabled = bool(d.get("sfx_enabled", sfx_enabled))
	sfx_volume = clampf(float(d.get("sfx_volume", sfx_volume)), 0.0, 1.0)
	music_enabled = bool(d.get("music_enabled", music_enabled))
	music_volume = clampf(float(d.get("music_volume", music_volume)), 0.0, 1.0)
	haptics_enabled = bool(d.get("haptics_enabled", haptics_enabled))
	show_coordinates = bool(d.get("show_coordinates", show_coordinates))
	colorblind = bool(d.get("colorblind", colorblind))
	reduced_motion = bool(d.get("reduced_motion", reduced_motion))
	graphics_quality = clampi(int(d.get("graphics_quality", graphics_quality)), 0, 3)
	bloom_enabled = bool(d.get("bloom_enabled", bloom_enabled))
	fog_enabled = bool(d.get("fog_enabled", fog_enabled))
	arena_enabled = bool(d.get("arena_enabled", arena_enabled))
	powers_enabled = bool(d.get("powers_enabled", powers_enabled))
	screen_shake = bool(d.get("screen_shake", screen_shake))
	show_piece_values = bool(d.get("show_piece_values", show_piece_values))
	confirm_moves = bool(d.get("confirm_moves", confirm_moves))
	arena_mood = clampi(int(d.get("arena_mood", arena_mood)), 0, 9)

	changed.emit()


func save() -> void:
	var d := {
		"sfx_enabled": sfx_enabled,
		"sfx_volume": sfx_volume,
		"music_enabled": music_enabled,
		"music_volume": music_volume,
		"haptics_enabled": haptics_enabled,
		"show_coordinates": show_coordinates,
		"colorblind": colorblind,
		"reduced_motion": reduced_motion,
		"graphics_quality": graphics_quality,
		"bloom_enabled": bloom_enabled,
		"fog_enabled": fog_enabled,
		"arena_enabled": arena_enabled,
		"powers_enabled": powers_enabled,
		"screen_shake": screen_shake,
		"show_piece_values": show_piece_values,
		"confirm_moves": confirm_moves,
		"arena_mood": arena_mood,
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		push_warning("Settings: could not open %s for writing." % SAVE_PATH)
		return
	f.store_string(JSON.stringify(d))
	f.close()
	changed.emit()
