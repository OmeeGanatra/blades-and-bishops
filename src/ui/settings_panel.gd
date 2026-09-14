extends CanvasLayer
## SettingsPanel — the full settings screen, built entirely in code.
##
## Two groups of controls:
##   GAME fields live on the Game autoload (gameplay options) — written back via
##   Game.save_now().
##   SOUND/FEEDBACK/ACCESSIBILITY fields live on the Settings autoload — written
##   back via Settings.save(), which also emits `changed` for live listeners
##   (Audio, Board3D, BattleAnimator).
##
## Public API: open() / close() / is_open(). Starts hidden.
class_name SettingsPanel

const LAYER := 120

var _scrim: ColorRect
var _card: PanelContainer
var _open: bool = false

var _opponent_opt: OptionButton
var _difficulty_opt: OptionButton
var _speed_opt: OptionButton
var _coach_check: CheckButton

var _sfx_check: CheckButton
var _sfx_slider: HSlider
var _music_check: CheckButton
var _music_slider: HSlider

var _haptics_check: CheckButton
var _coords_check: CheckButton
var _colorblind_check: CheckButton
var _reduced_motion_check: CheckButton

var _values_check: CheckButton
var _confirm_check: CheckButton
var _time_opt: OptionButton
var _mood_opt: OptionButton
var _quality_opt: OptionButton
var _bloom_check: CheckButton
var _fog_check: CheckButton
var _arena_check: CheckButton
var _powers_check: CheckButton
var _shake_check: CheckButton

# Guards against feedback loops while open() programmatically sets control values.
var _populating: bool = false


func _ready() -> void:
	layer = LAYER
	visible = false
	_build_ui()


func is_open() -> bool:
	return _open


func open() -> void:
	_populating = true
	_read_from_stores()
	_populating = false
	visible = true
	_open = true


func close() -> void:
	visible = false
	_open = false


# ----------------------------------------------------------------------------
# Construction
# ----------------------------------------------------------------------------

func _build_ui() -> void:
	_scrim = ColorRect.new()
	_scrim.color = Color(0, 0, 0, 0.6)
	_scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_scrim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	_card = PanelContainer.new()
	_card.custom_minimum_size = Vector2(660, 940)
	center.add_child(_card)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 18)
	_card.add_child(outer)

	var title := Label.new()
	title.text = "Settings"
	title.theme_type_variation = "TitleLabel"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outer.add_child(title)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 700)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(scroll)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 22)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(col)

	_build_game_section(col)
	col.add_child(HSeparator.new())
	_build_graphics_section(col)
	col.add_child(HSeparator.new())
	_build_battle_section(col)
	col.add_child(HSeparator.new())
	_build_sound_section(col)
	col.add_child(HSeparator.new())
	_build_accessibility_section(col)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(0, 88)
	close_btn.pressed.connect(close)
	outer.add_child(close_btn)


func _section_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = "SectionLabel"
	l.custom_minimum_size = Vector2(0, 44)
	return l


## Standard touch-friendly control size for OptionButton/CheckButton — well
## above the ~44pt(iOS)/48dp(Android) minimum tap-target guidelines.
func _touch(c: Control, min_width: float = 0.0) -> Control:
	c.custom_minimum_size = Vector2(min_width, 64)
	return c


func _row(label_text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.custom_minimum_size = Vector2(0, 64)
	row.add_theme_constant_override("separation", 16)
	var l := Label.new()
	l.text = label_text
	l.add_theme_font_size_override("font_size", 30)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(l)
	return row


func _build_game_section(col: VBoxContainer) -> void:
	col.add_child(_section_label("GAME"))

	var r1 := _row("Opponent")
	_opponent_opt = OptionButton.new()
	_touch(_opponent_opt, 230)
	_opponent_opt.add_item("vs AI")
	_opponent_opt.add_item("2 Players")
	_opponent_opt.item_selected.connect(_on_opponent_selected)
	r1.add_child(_opponent_opt)
	col.add_child(r1)

	var r2 := _row("Difficulty")
	_difficulty_opt = OptionButton.new()
	_touch(_difficulty_opt, 230)
	for i in range(1, 5):
		_difficulty_opt.add_item("Level %d" % i)
	_difficulty_opt.item_selected.connect(_on_difficulty_selected)
	r2.add_child(_difficulty_opt)
	col.add_child(r2)

	var r3 := _row("Battle speed")
	_speed_opt = OptionButton.new()
	_touch(_speed_opt, 230)
	_speed_opt.add_item("Full")
	_speed_opt.add_item("Fast")
	_speed_opt.add_item("Instant")
	_speed_opt.item_selected.connect(_on_speed_selected)
	r3.add_child(_speed_opt)
	col.add_child(r3)

	var r4 := _row("Coach mode")
	_coach_check = _make_check_button()
	_coach_check.toggled.connect(_on_coach_toggled)
	r4.add_child(_coach_check)
	col.add_child(r4)

	var r5 := _row("Piece values")
	_values_check = _make_check_button()
	_values_check.toggled.connect(_on_values_toggled)
	r5.add_child(_values_check)
	col.add_child(r5)

	var r6 := _row("Confirm moves")
	_confirm_check = _make_check_button()
	_confirm_check.toggled.connect(_on_confirm_toggled)
	r6.add_child(_confirm_check)
	col.add_child(r6)

	var r7 := _row("Time control")
	_time_opt = OptionButton.new()
	_touch(_time_opt, 230)
	for label in ["Casual", "Bullet 1m", "Blitz 3m", "Rapid 10m"]:
		_time_opt.add_item(label)
	_time_opt.item_selected.connect(_on_time_selected)
	r7.add_child(_time_opt)
	col.add_child(r7)


func _build_graphics_section(col: VBoxContainer) -> void:
	col.add_child(_section_label("GRAPHICS"))

	var r1 := _row("Quality")
	_quality_opt = OptionButton.new()
	_touch(_quality_opt, 230)
	for label in ["Low", "Medium", "High", "Ultra"]:
		_quality_opt.add_item(label)
	_quality_opt.item_selected.connect(_on_quality_selected)
	r1.add_child(_quality_opt)
	col.add_child(r1)

	var r2 := _row("Bloom / glow")
	_bloom_check = _make_check_button()
	_bloom_check.toggled.connect(_on_bloom_toggled)
	r2.add_child(_bloom_check)
	col.add_child(r2)

	var r3 := _row("Atmospheric fog")
	_fog_check = _make_check_button()
	_fog_check.toggled.connect(_on_fog_toggled)
	r3.add_child(_fog_check)
	col.add_child(r3)

	var r3b := _row("Arena mood")
	_mood_opt = OptionButton.new()
	_touch(_mood_opt, 260)
	for label in ["Midnight", "Rose Dawn", "Ember Dusk", "Deep Ocean", "Forest Twilight",
			"Aurora", "Sakura", "Desert Night", "Misty Morn", "Starlit Void"]:
		_mood_opt.add_item(label)
	_mood_opt.item_selected.connect(_on_mood_selected)
	r3b.add_child(_mood_opt)
	col.add_child(r3b)

	var r4 := _row("Arena scenery")
	_arena_check = _make_check_button()
	_arena_check.toggled.connect(_on_arena_toggled)
	r4.add_child(_arena_check)
	col.add_child(r4)


func _build_battle_section(col: VBoxContainer) -> void:
	col.add_child(_section_label("BATTLE SPECTACLE"))

	var r1 := _row("Special powers")
	_powers_check = _make_check_button()
	_powers_check.toggled.connect(_on_powers_toggled)
	r1.add_child(_powers_check)
	col.add_child(r1)

	var r2 := _row("Screen shake")
	_shake_check = _make_check_button()
	_shake_check.toggled.connect(_on_shake_toggled)
	r2.add_child(_shake_check)
	col.add_child(r2)


func _build_sound_section(col: VBoxContainer) -> void:
	col.add_child(_section_label("SOUND"))

	var r1 := _row("Sound effects")
	_sfx_check = _make_check_button()
	_sfx_check.toggled.connect(_on_sfx_enabled_toggled)
	r1.add_child(_sfx_check)
	col.add_child(r1)

	_sfx_slider = _slider()
	_sfx_slider.value_changed.connect(_on_sfx_volume_changed)
	col.add_child(_sfx_slider)

	var r2 := _row("Music")
	_music_check = _make_check_button()
	_music_check.toggled.connect(_on_music_enabled_toggled)
	r2.add_child(_music_check)
	col.add_child(r2)

	_music_slider = _slider()
	_music_slider.value_changed.connect(_on_music_volume_changed)
	col.add_child(_music_slider)


func _build_accessibility_section(col: VBoxContainer) -> void:
	col.add_child(_section_label("FEEDBACK & ACCESSIBILITY"))

	var r1 := _row("Haptics")
	_haptics_check = _make_check_button()
	_haptics_check.toggled.connect(_on_haptics_toggled)
	r1.add_child(_haptics_check)
	col.add_child(r1)

	var r2 := _row("Board coordinates")
	_coords_check = _make_check_button()
	_coords_check.toggled.connect(_on_coords_toggled)
	r2.add_child(_coords_check)
	col.add_child(r2)

	var r3 := _row("Colorblind-friendly highlights")
	_colorblind_check = _make_check_button()
	_colorblind_check.toggled.connect(_on_colorblind_toggled)
	r3.add_child(_colorblind_check)
	col.add_child(r3)

	var r4 := _row("Reduced motion")
	_reduced_motion_check = _make_check_button()
	_reduced_motion_check.toggled.connect(_on_reduced_motion_toggled)
	r4.add_child(_reduced_motion_check)
	col.add_child(r4)


func _make_check_button() -> CheckButton:
	var c := CheckButton.new()
	c.custom_minimum_size = Vector2(64, 64)
	# The default toggle glyph is small; scale it up so it reads clearly and
	# gives a comfortably large tap area on a phone.
	c.add_theme_font_size_override("font_size", 30)
	return c


func _slider() -> HSlider:
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.custom_minimum_size = Vector2(0, 56)
	return s


# ----------------------------------------------------------------------------
# Read current values into the controls (on open)
# ----------------------------------------------------------------------------

func _read_from_stores() -> void:
	_opponent_opt.selected = 1 if not Game.vs_ai else 0
	_difficulty_opt.selected = clampi(Game.difficulty, 0, 3)
	_speed_opt.selected = clampi(Game.battle_speed, 0, 2)
	_coach_check.button_pressed = Game.coach_mode

	_sfx_check.button_pressed = Settings.sfx_enabled
	_sfx_slider.value = Settings.sfx_volume
	_music_check.button_pressed = Settings.music_enabled
	_music_slider.value = Settings.music_volume

	_values_check.button_pressed = Settings.show_piece_values
	_confirm_check.button_pressed = Settings.confirm_moves
	_time_opt.selected = {0: 0, 1: 1, 3: 2, 10: 3}.get(Game.time_control, 0)
	_mood_opt.selected = clampi(Settings.arena_mood, 0, 9)
	_quality_opt.selected = clampi(Settings.graphics_quality, 0, 3)
	_bloom_check.button_pressed = Settings.bloom_enabled
	_fog_check.button_pressed = Settings.fog_enabled
	_arena_check.button_pressed = Settings.arena_enabled
	_powers_check.button_pressed = Settings.powers_enabled
	_shake_check.button_pressed = Settings.screen_shake

	_haptics_check.button_pressed = Settings.haptics_enabled
	_coords_check.button_pressed = Settings.show_coordinates
	_colorblind_check.button_pressed = Settings.colorblind
	_reduced_motion_check.button_pressed = Settings.reduced_motion


# ----------------------------------------------------------------------------
# Write-back handlers
# ----------------------------------------------------------------------------

func _on_opponent_selected(idx: int) -> void:
	if _populating:
		return
	Game.vs_ai = (idx == 0)
	Game.save_now()


func _on_difficulty_selected(idx: int) -> void:
	if _populating:
		return
	Game.difficulty = idx
	Game.save_now()


func _on_speed_selected(idx: int) -> void:
	if _populating:
		return
	Game.battle_speed = idx
	Game.save_now()


func _on_coach_toggled(pressed: bool) -> void:
	if _populating:
		return
	Game.coach_mode = pressed
	Game.save_now()


func _on_sfx_enabled_toggled(pressed: bool) -> void:
	if _populating:
		return
	Settings.sfx_enabled = pressed
	Settings.save()


func _on_sfx_volume_changed(v: float) -> void:
	if _populating:
		return
	Settings.sfx_volume = v
	Settings.save()


func _on_music_enabled_toggled(pressed: bool) -> void:
	if _populating:
		return
	Settings.music_enabled = pressed
	Settings.save()


func _on_music_volume_changed(v: float) -> void:
	if _populating:
		return
	Settings.music_volume = v
	Settings.save()


func _on_haptics_toggled(pressed: bool) -> void:
	if _populating:
		return
	Settings.haptics_enabled = pressed
	Settings.save()


func _on_coords_toggled(pressed: bool) -> void:
	if _populating:
		return
	Settings.show_coordinates = pressed
	Settings.save()


func _on_colorblind_toggled(pressed: bool) -> void:
	if _populating:
		return
	Settings.colorblind = pressed
	Settings.save()


func _on_reduced_motion_toggled(pressed: bool) -> void:
	if _populating:
		return
	Settings.reduced_motion = pressed
	Settings.save()


func _on_quality_selected(idx: int) -> void:
	if _populating:
		return
	Settings.graphics_quality = idx
	Settings.save()


func _on_bloom_toggled(pressed: bool) -> void:
	if _populating:
		return
	Settings.bloom_enabled = pressed
	Settings.save()


func _on_fog_toggled(pressed: bool) -> void:
	if _populating:
		return
	Settings.fog_enabled = pressed
	Settings.save()


func _on_arena_toggled(pressed: bool) -> void:
	if _populating:
		return
	Settings.arena_enabled = pressed
	Settings.save()


func _on_powers_toggled(pressed: bool) -> void:
	if _populating:
		return
	Settings.powers_enabled = pressed
	Settings.save()


func _on_shake_toggled(pressed: bool) -> void:
	if _populating:
		return
	Settings.screen_shake = pressed
	Settings.save()


func _on_values_toggled(pressed: bool) -> void:
	if _populating:
		return
	Settings.show_piece_values = pressed
	Settings.save()


func _on_confirm_toggled(pressed: bool) -> void:
	if _populating:
		return
	Settings.confirm_moves = pressed
	Settings.save()


func _on_time_selected(idx: int) -> void:
	if _populating:
		return
	Game.time_control = [0, 1, 3, 10][clampi(idx, 0, 3)]
	Game.reset_clocks()
	Game.save_now()


func _on_mood_selected(idx: int) -> void:
	if _populating:
		return
	Settings.arena_mood = idx
	Settings.save()
