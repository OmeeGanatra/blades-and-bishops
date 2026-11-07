extends Node3D
## Main — the view/controller that turns Game logic into a playable 3D scene.
##
## Builds the camera/lights/board/HUD, spawns pieces, translates taps AND drags
## into moves, sequences each move (capture "battle" -> glide -> commit), asks a
## background-threaded AI for its reply so the UI never freezes, and wires the
## promotion picker, game-over/rematch overlay, undo and save/resume.
##
## All rules live in the Game autoload; all fight choreography lives in
## BattleAnimator. This file is the glue between logic and presentation.

const INVALID := Vector2i(-1, -1)
const GLIDE_TIME := 0.28
const DRAG_THRESHOLD := 14.0     # px of movement before a press becomes a drag
const DRAG_LIFT := 0.6           # world-units a dragged piece floats above board

# Scene nodes.
var _board: Board3D
var _battle: BattleAnimator
var _fx: BattleFX
# Online duel state (see src/net/net_play.gd).
var _net: NetPlay
var _net_color: int = ChessTypes.PieceColor.WHITE
var _net_waiting: bool = false
var _remote_queue: Array[String] = []
var _online_panel: Control
var _online_error: Label
var _online_join_edit: LineEdit
var _online_setup_box: VBoxContainer
var _online_wait_box: VBoxContainer
var _online_code_label: Label
var _online_link_label: Label
var _camera: Camera3D
# Live-tunable rendering handles (see _apply_graphics).
var _env: Environment
var _we: WorldEnvironment
var _cam_attrs: CameraAttributesPractical
var _arena: Arena
var _sky_mat: ShaderMaterial
var _sun: DirectionalLight3D
var _fill: DirectionalLight3D
var _rim: DirectionalLight3D
# Debris tint for the piece currently being captured (set just before each
# battle so _on_battle_impact can color the burst like the dying piece).
var _impact_debris_color: Color = Color(0.9, 0.87, 0.8)
var _impact_element: int = 0
var _impact_victim: Piece3D = null
var _picker: PromotionPicker
var _overlay: GameOverlay

# HUD.
var _status_label: Label
var _clock_panel: Control
var _clock_white: Label
var _clock_black: Label
var _pts_white_total: Label
var _pts_white_list: Label
var _pts_black_total: Label
var _pts_black_list: Label
var _undo_btn: Button
var _settings_btn: Button
var _menu_sheet: Control
var _cam_home: Vector3
var _cam_dollied: bool = false
# Orbital camera: the player can spin the table (drag from empty space or
# right-drag), tilt a little, and zoom. Yaw 0 = White's classic seat.
var _orbit_yaw: float = 0.0
var _pitch_off: float = 0.0
var _zoom: float = 1.0
var _pan: Vector3 = Vector3.ZERO   # orbit centre offset (free-look over the board)
var _orbit_is_pan: bool = false    # current empty-drag gesture: pan vs orbit
var _touches: Dictionary = {}      # active touch index -> position (pinch)
var _pinch_dist: float = -1.0
var _pinch_mid: Vector2 = Vector2.ZERO
var _base_pitch: float = deg_to_rad(50.7)
var _base_dist: float = 14.2
var _orbiting: bool = false
var _orbit_candidate: bool = false
var _orbit_last: Vector2 = Vector2.ZERO
var _settings_panel: SettingsPanel

# Coach mode.
var _coach: CoachService
var _coach_panel: CoachPanel
var _coach_btn: Button
var _hint_btn: Button

# Logical square -> Piece3D node.
var _pieces: Dictionary = {}

# Selection / input state.
var _selected: Vector2i = INVALID
var _legal_targets: Array[ChessMove] = []
var _busy: bool = false          # true while an animation / AI turn runs
var _game_over: bool = false

# Press/drag tracking.
var _press_active: bool = false
var _press_pos: Vector2 = Vector2.ZERO
var _press_sq: Vector2i = INVALID
var _maybe_drag: Piece3D = null
var _dragging: bool = false
var _drag_from: Vector2i = INVALID
var _drag_piece: Piece3D = null


# Edge-anchored HUD containers plus their design margins, re-inset whenever the
# viewport changes so rotation and split-view keep clear of the notch.
var _safe_area_targets: Array = []


## Apply the safe-area inset to `mc` now, and again on every viewport change.
func _track_safe_area(mc: MarginContainer, base: Vector4) -> void:
	_safe_area_targets.append([mc, base])
	SafeArea.apply(mc, base)


func _refresh_safe_areas() -> void:
	for t in _safe_area_targets:
		if is_instance_valid(t[0]):
			SafeArea.apply(t[0], t[1])


## Release the process-lifetime caches while the servers are still alive.
##
## GDScript static vars are torn down AFTER the rendering server finalizes, so a
## cached Theme or material keeps its textures alive past the point where they
## can be freed cleanly and Godot reports them as leaked RIDs on quit. Harmless
## on desktop, where the OS reclaims everything — it matters on iOS.
func _exit_tree() -> void:
	MaterialLibrary.clear_cache()
	UiTheme.clear_cache()


func _ready() -> void:
	get_window().theme = UiTheme.build()

	_build_environment()
	_build_board()
	_build_ui_overlays()
	_build_hud()
	# Rotation, split view and any resize change the usable area.
	get_viewport().size_changed.connect(_refresh_safe_areas)
	_force_theme()

	Game.turn_changed.connect(_on_turn_changed)
	Game.check.connect(_on_check)
	Game.game_over.connect(_on_game_over)
	_overlay.rematch_requested.connect(_on_rematch_pressed)
	Settings.changed.connect(_on_settings_changed)

	_spawn_all_pieces()
	_update_last_move_highlight()
	_update_turn_label()
	_refresh_option_buttons()
	_apply_battle_speed()
	_on_settings_changed()
	Audio.start_music()

	# Simmering hostility: every few seconds a piece near enemy lines turns,
	# rattles its weapon at the closest foe, and settles back.
	var war_timer := Timer.new()
	war_timer.wait_time = 5.0
	war_timer.timeout.connect(_war_ambience)
	add_child(war_timer)
	war_timer.start()

	# The Game autoload may have resumed a finished or AI-to-move game.
	await get_tree().process_frame
	_check_initial_over()
	if not _game_over:
		_busy = true
		await _maybe_ai_turn()
		_busy = false

	# Web deep link: …/bnb/#room=CODE drops the visitor straight into the room.
	if OS.has_feature("web"):
		var frag := str(JavaScriptBridge.eval("window.location.hash || ''"))
		if frag.begins_with("#room=") and frag.length() >= 12:
			_open_online()
			_online_join_edit.text = frag.substr(6, 6).to_upper()
			_online_join()

	# Dev screenshot hook (env-gated): run with BC_SHOT=1 to capture a frame to
	# /tmp/bc_shot.png then quit. BC_SHOT_SETTINGS=1 additionally opens the
	# settings screen first. No-op in normal play. Used for visual QA.
	if OS.has_environment("BC_SHOT_SETTINGS"):
		_settings_panel.open()
	if OS.has_environment("BC_SHOT") or OS.has_environment("BC_SHOT_SETTINGS"):
		await get_tree().create_timer(0.7).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("/tmp/bc_shot.png")
		get_tree().quit()


# ----------------------------------------------------------------------------
# Scene construction
# ----------------------------------------------------------------------------

## Window.theme does not reliably propagate across CanvasLayer boundaries
## (type variations and theme defaults were falling back to the engine theme),
## so the theme is pinned directly onto every top-level Control of every UI
## layer. New layers built later (none today) would need the same treatment.
func _force_theme() -> void:
	var ui_theme := UiTheme.build()
	for child in get_children():
		if child is CanvasLayer:
			for c in child.get_children():
				if c is Control:
					(c as Control).theme = ui_theme


func _build_environment() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	# A real night: indigo-to-magenta dusk gradient with a field of faintly
	# twinkling stars, authored as a tiny sky shader (drives ambient light too).
	var sky_shader := Shader.new()
	sky_shader.code = """
shader_type sky;
uniform vec3 top_color = vec3(0.06, 0.05, 0.16);
uniform vec3 horizon_color = vec3(0.46, 0.20, 0.52);
uniform vec3 ground_color = vec3(0.04, 0.03, 0.09);
uniform float star_intensity = 1.0;
uniform vec3 aurora_color = vec3(0.3, 1.0, 0.6);
uniform float aurora_amount = 0.0;
float hash3(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}
void sky() {
	float h = EYEDIR.y;
	vec3 col;
	if (h >= 0.0) {
		col = mix(horizon_color, top_color, pow(clamp(h, 0.0, 1.0), 0.45));
	} else {
		col = mix(horizon_color * 0.7, ground_color, pow(clamp(-h, 0.0, 1.0), 0.5));
	}
	vec3 cell = floor(EYEDIR * 240.0);
	float star = hash3(cell);
	if (star > 0.9991 && h > 0.03) {
		float tw = 0.55 + 0.45 * sin(TIME * 2.2 + star * 900.0);
		col += vec3(0.75, 0.80, 0.95) * tw * smoothstep(0.03, 0.22, h) * star_intensity;
	}
	if (aurora_amount > 0.001 && h > 0.08) {
		float band = sin(EYEDIR.x * 3.1 + EYEDIR.z * 2.3 + TIME * 0.12)
			* sin(h * 9.0 + TIME * 0.07);
		float veil = smoothstep(0.08, 0.3, h) * smoothstep(0.9, 0.45, h);
		col += aurora_color * max(band, 0.0) * veil * aurora_amount;
	}
	COLOR = col;
}
"""
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = sky_shader
	_sky_mat = sky_mat
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	# Bloom: every emissive marker, spark and impact flash now actually glows.
	# Cheap on the mobile renderer; threshold keeps the board itself clean.
	env.glow_enabled = true
	env.glow_intensity = 0.65
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 1.1
	# Fog/SSAO/SSR/volumetric/DOF are governed by the Graphics settings — see
	# _apply_graphics(), called from _on_settings_changed() at boot and live.
	env.fog_light_color = Color(0.28, 0.15, 0.38)
	env.fog_density = 0.014
	env.fog_sky_affect = 0.1
	env.ssao_radius = 1.2
	env.ssao_intensity = 2.2
	env.ssr_max_steps = 48
	env.ssr_fade_in = 0.15
	env.ssr_fade_out = 1.5
	env.volumetric_fog_density = 0.022
	env.volumetric_fog_albedo = Color(0.55, 0.42, 0.65)
	env.volumetric_fog_emission = Color(0.05, 0.03, 0.08)
	env.volumetric_fog_length = 42.0
	# A touch of filmic contrast + saturation.
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.04
	env.adjustment_saturation = 1.06
	_cam_attrs = CameraAttributesPractical.new()
	_cam_attrs.dof_blur_far_distance = 15.0
	_cam_attrs.dof_blur_far_transition = 10.0
	_cam_attrs.dof_blur_amount = 0.05
	we.camera_attributes = _cam_attrs
	we.environment = env
	add_child(we)
	_env = env
	_we = we

	_arena = Arena.new()
	add_child(_arena)

	# Neutral white key so the black/white armies stay truly black and white.
	var sun := DirectionalLight3D.new()
	_sun = sun
	sun.rotation = Vector3(deg_to_rad(-55), deg_to_rad(-40), 0)
	sun.light_energy = 1.25
	sun.light_color = Color(1.0, 0.99, 0.96)
	sun.shadow_enabled = true
	sun.light_angular_distance = 1.2 # soft penumbra shadows on Forward+
	add_child(sun)

	# Cool cyan fill lifts the dark army's far faces off the dark tiles.
	var fill := DirectionalLight3D.new()
	_fill = fill
	fill.rotation = Vector3(deg_to_rad(-24), deg_to_rad(140), 0)
	fill.light_energy = 0.5
	fill.light_color = Color(0.55, 0.75, 1.0)
	add_child(fill)

	# Low magenta rim from behind: a colored edge on every silhouette.
	var rim := DirectionalLight3D.new()
	_rim = rim
	rim.rotation = Vector3(deg_to_rad(-12), deg_to_rad(180), 0)
	rim.light_energy = 0.3
	rim.light_color = Color(1.0, 0.45, 0.85)
	add_child(rim)

	_camera = Camera3D.new()
	_camera.fov = 48
	add_child(_camera)
	_update_camera_framing()
	get_viewport().size_changed.connect(_update_camera_framing)

	_fx = BattleFX.new()
	_fx.name = "BattleFX"
	add_child(_fx)
	_fx.setup(_camera)


## Frame the whole board for the CURRENT window shape (called at boot and on
## every resize, so desktop/web windows can go landscape freely):
##   portrait  -> KEEP_WIDTH (fixed horizontal FOV; the classic phone framing)
##   landscape -> KEEP_HEIGHT and a higher, farther camera, otherwise the fixed
##                horizontal FOV crushes the vertical view and crops the near
##                rank off the bottom of the screen.
func _update_camera_framing() -> void:
	if _camera == null:
		return
	var vp := get_viewport().get_visible_rect().size
	var landscape := vp.x > vp.y
	_camera.keep_aspect = Camera3D.KEEP_HEIGHT if landscape else Camera3D.KEEP_WIDTH
	_base_dist = 15.6 if landscape else 14.2
	_base_pitch = deg_to_rad(49.0) if landscape else deg_to_rad(50.7)
	_apply_camera()


## Place the camera on its orbit (yaw/tilt/zoom over the aspect-tuned base)
## and refresh the home position the battle dolly returns to.
func _apply_camera() -> void:
	var pitch := clampf(_base_pitch + _pitch_off, deg_to_rad(20.0), deg_to_rad(74.0))
	var dist := _base_dist * clampf(_zoom, 0.16, 1.4)
	_cam_home = _pan + Vector3(
		dist * cos(pitch) * sin(_orbit_yaw),
		dist * sin(pitch),
		dist * cos(pitch) * cos(_orbit_yaw))
	if not _cam_dollied:
		_camera.position = _cam_home
		_camera.look_at(_pan, Vector3.UP)


## Slide the orbit centre across the board (free-look). Screen-space drag maps
## to the camera's ground-plane axes; speed scales with zoom so a fully zoomed
## view pans by inches.
func _pan_by(delta: Vector2) -> void:
	var speed := 0.0035 * _base_dist * clampf(_zoom, 0.16, 1.4)
	var right := Vector3(cos(_orbit_yaw), 0, -sin(_orbit_yaw))
	var fwd := Vector3(-sin(_orbit_yaw), 0, -cos(_orbit_yaw))
	_pan += (-right * delta.x + fwd * -delta.y) * speed
	_pan.x = clampf(_pan.x, -4.8, 4.8)
	_pan.z = clampf(_pan.z, -4.8, 4.8)
	_pan.y = 0.0
	_apply_camera()


func _orbit_by(delta: Vector2) -> void:
	_orbit_yaw = wrapf(_orbit_yaw - delta.x * 0.005, -PI, PI)
	_pitch_off = clampf(_pitch_off - delta.y * 0.003, deg_to_rad(-22.0), deg_to_rad(20.0))
	_apply_camera()


func _nudge_zoom(dz: float) -> void:
	# Finer steps the closer you are, so max zoom is controllable.
	_zoom = clampf(_zoom + dz * maxf(_zoom, 0.25), 0.16, 1.4)
	_apply_camera()


func _reset_view() -> void:
	_orbit_yaw = 0.0
	_pitch_off = 0.0
	_zoom = 1.0
	_pan = Vector3.ZERO
	_apply_camera()


func _build_board() -> void:
	_board = Board3D.new()
	_board.name = "Board3D"
	add_child(_board)

	_battle = BattleAnimator.new()
	_battle.name = "BattleAnimator"
	add_child(_battle)
	_battle.battle_focus.connect(_on_battle_focus)
	_battle.battle_impact.connect(_on_battle_impact)
	_battle.counter_blow.connect(_on_counter_blow)

	_net = NetPlay.new()
	_net.name = "NetPlay"
	add_child(_net)
	_net.opponent_joined.connect(_on_net_opponent_joined)
	_net.remote_move.connect(_on_remote_move)
	_net.net_error.connect(_on_net_error)
	_net.rematch_started.connect(_on_net_rematch)
	# Board3D._ready() already ran during add_child() above (with its
	# show_coordinates default), so syncing to the persisted Settings value
	# happens via _on_settings_changed() -> set_show_coordinates(), called once
	# from _ready() below and again on every live Settings change.


func _build_ui_overlays() -> void:
	_picker = PromotionPicker.new()
	add_child(_picker)
	_overlay = GameOverlay.new()
	add_child(_overlay)
	_coach_panel = CoachPanel.new()
	add_child(_coach_panel)
	_coach = CoachService.new()
	_settings_panel = SettingsPanel.new()
	add_child(_settings_panel)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	# Soft vertical scrims behind the top status line and bottom controls, so
	# the HUD stays readable over the bright horizon and the glossy floor.
	layer.add_child(_make_scrim(Control.PRESET_TOP_WIDE, 200, false))

	# Top: whose-turn / status.
	var top := MarginContainer.new()
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(top)
	# Without this the turn indicator sits under the Dynamic Island on a modern
	# iPhone. No-op on desktop.
	_track_safe_area(top, Vector4(0, 48, 0, 0))

	_status_label = Label.new()
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# Styled directly (not via theme variation): royal serif with a soft drop
	# shadow so the line stays readable over the bright horizon.
	var ls := LabelSettings.new()
	ls.font = UiTheme.serif()
	ls.font_size = 46
	ls.font_color = Color(0.97, 0.94, 0.86)
	ls.shadow_color = Color(0, 0, 0, 0.65)
	ls.shadow_size = 6
	ls.shadow_offset = Vector2(0, 3)
	_status_label.label_settings = ls
	_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(_status_label)

	# During play the battlefield stays clear: just the status line and one
	# small Menu button. Every action lives in the pause-style sheet it opens
	# (opponent/difficulty/speed already live in Settings).
	var corner := MarginContainer.new()
	corner.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	corner.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_track_safe_area(corner, Vector4(0, 36, 28, 0))
	layer.add_child(corner)

	var menu_btn := Button.new()
	menu_btn.text = "Menu"
	menu_btn.custom_minimum_size = Vector2(170, 84)
	menu_btn.pressed.connect(_open_menu)
	corner.add_child(menu_btn)

	_build_points_panel(layer)
	_build_clock_panel(layer)
	_build_confirm_bar(layer)
	_build_menu_sheet(layer)
	_build_online_panel(layer)


## Left-edge chess clocks (Bullet/Blitz/Rapid), Black above White. Hidden in
## casual games; the active side's time glows gold and reddens under 10s.
func _build_clock_panel(layer: CanvasLayer) -> void:
	var edge := MarginContainer.new()
	edge.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	edge.grow_horizontal = Control.GROW_DIRECTION_END
	edge.grow_vertical = Control.GROW_DIRECTION_BOTH
	edge.add_theme_constant_override("margin_left", 18)
	edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(edge)

	var card := PanelContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.self_modulate = Color(1, 1, 1, 0.88)
	edge.add_child(card)
	_clock_panel = card

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(col)

	var bt := Label.new()
	bt.text = "BLACK"
	bt.theme_type_variation = "SectionLabel"
	bt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(bt)
	_clock_black = Label.new()
	_clock_black.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_clock_black.add_theme_font_size_override("font_size", 40)
	col.add_child(_clock_black)
	col.add_child(HSeparator.new())
	var wt := Label.new()
	wt.text = "WHITE"
	wt.theme_type_variation = "SectionLabel"
	wt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(wt)
	_clock_white = Label.new()
	_clock_white.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_clock_white.add_theme_font_size_override("font_size", 40)
	col.add_child(_clock_white)


func _fmt_clock(ms: int) -> String:
	var sec := int(ceil(ms / 1000.0))
	return "%d:%02d" % [sec / 60, sec % 60]


## Tick the active side's clock in real time. Clocks run from the first move,
## pause for nothing (that is what bullet IS), and a fallen flag ends the game.
func _process(delta: float) -> void:
	if Game.time_control <= 0 or _game_over or Game.net_mode:
		if _clock_panel != null:
			_clock_panel.visible = Game.time_control > 0 and not Game.net_mode
		return
	_clock_panel.visible = true
	if Game.move_history.size() > 0:
		var side: int = Game.side_to_move()
		Game.clock_ms[side] = maxi(Game.clock_ms[side] - int(delta * 1000.0), 0)
		if Game.clock_ms[side] == 0:
			Game.flag_fell(side)
	var gold := Color(1.0, 0.85, 0.42)
	var plain := Color(0.94, 0.91, 0.83)
	var danger := Color(1.0, 0.4, 0.35)
	var stm: int = Game.side_to_move()
	for pair in [[_clock_white, ChessTypes.PieceColor.WHITE], [_clock_black, ChessTypes.PieceColor.BLACK]]:
		var lbl: Label = pair[0]
		var c: int = pair[1]
		var ms: int = Game.clock_ms[c]
		lbl.text = _fmt_clock(ms)
		var col := gold if stm == c else plain
		if ms < 10000 and stm == c:
			col = danger
		lbl.add_theme_color_override("font_color", col)


## Right-edge points counter: captured material per army — running totals,
## a compact list of what fell, and the leader's total lit gold.
func _build_points_panel(layer: CanvasLayer) -> void:
	var edge := MarginContainer.new()
	edge.set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	edge.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	edge.grow_vertical = Control.GROW_DIRECTION_BOTH
	edge.add_theme_constant_override("margin_right", 18)
	edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(edge)

	var card := PanelContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.self_modulate = Color(1, 1, 1, 0.88)
	edge.add_child(card)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(col)

	var make_side := func(title: String) -> Array:
		var t := Label.new()
		t.text = title
		t.theme_type_variation = "SectionLabel"
		t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		col.add_child(t)
		var total := Label.new()
		total.text = "0"
		total.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		total.add_theme_font_size_override("font_size", 44)
		col.add_child(total)
		var list := Label.new()
		list.text = ""
		list.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		list.add_theme_font_size_override("font_size", 20)
		list.add_theme_color_override("font_color", Color(0.68, 0.66, 0.74))
		col.add_child(list)
		return [total, list]

	var w: Array = make_side.call("WHITE")
	_pts_white_total = w[0]
	_pts_white_list = w[1]
	col.add_child(HSeparator.new())
	var b: Array = make_side.call("BLACK")
	_pts_black_total = b[0]
	_pts_black_list = b[1]


## The pause sheet: dim scrim (tap outside to resume) + a glass card with the
## actions that used to crowd the HUD. Existing refresh logic keeps working
## because _undo_btn/_hint_btn/_coach_btn now point at these buttons.
func _build_menu_sheet(layer: CanvasLayer) -> void:
	_menu_sheet = Control.new()
	_menu_sheet.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu_sheet.visible = false
	layer.add_child(_menu_sheet)

	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.008, 0.03, 0.62)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed:
			_close_menu())
	_menu_sheet.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_sheet.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(620, 0)
	center.add_child(card)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 16)
	card.add_child(col)

	var title := Label.new()
	title.text = "Menu"
	title.theme_type_variation = "TitleLabel"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)

	var new_btn := _make_hud_button("New Game")
	new_btn.theme_type_variation = "PrimaryButton"
	new_btn.pressed.connect(func() -> void:
		_close_menu()
		_new_game())
	col.add_child(new_btn)

	_undo_btn = _make_hud_button("Undo")
	_undo_btn.pressed.connect(func() -> void:
		_close_menu()
		_on_undo_pressed())
	col.add_child(_undo_btn)

	_hint_btn = _make_hud_button("Hint")
	_hint_btn.pressed.connect(func() -> void:
		_close_menu()
		_on_hint_pressed())
	col.add_child(_hint_btn)

	var view_btn := _make_hud_button("Reset View")
	view_btn.pressed.connect(func() -> void:
		_reset_view()
		_close_menu())
	col.add_child(view_btn)

	var online_btn := _make_hud_button("Online Duel")
	online_btn.pressed.connect(func() -> void:
		_close_menu()
		_open_online())
	col.add_child(online_btn)

	_coach_btn = _make_hud_button("Coach: Off")
	_coach_btn.pressed.connect(func() -> void:
		_on_coach_pressed()
		_refresh_option_buttons())
	col.add_child(_coach_btn)

	_settings_btn = _make_hud_button("Settings")
	_settings_btn.pressed.connect(func() -> void:
		_close_menu()
		_on_settings_pressed())
	col.add_child(_settings_btn)

	var resume := _make_hud_button("Resume")
	resume.pressed.connect(_close_menu)
	col.add_child(resume)


## The Online Duel panel: create a room (share the code/link) or join one.
func _build_online_panel(layer: CanvasLayer) -> void:
	_online_panel = Control.new()
	_online_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_online_panel.visible = false
	layer.add_child(_online_panel)

	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.008, 0.03, 0.62)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_online_panel.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_online_panel.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(660, 0)
	center.add_child(card)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 16)
	card.add_child(col)

	var title := Label.new()
	title.text = "Online Duel"
	title.theme_type_variation = "TitleLabel"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(title)

	_online_error = Label.new()
	_online_error.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_online_error.add_theme_color_override("font_color", Color(1.0, 0.55, 0.45))
	_online_error.visible = false
	col.add_child(_online_error)

	# State 1: choose to host or join.
	_online_setup_box = VBoxContainer.new()
	_online_setup_box.add_theme_constant_override("separation", 16)
	col.add_child(_online_setup_box)

	var create_btn := _make_hud_button("Create Game")
	create_btn.theme_type_variation = "PrimaryButton"
	create_btn.pressed.connect(_online_create)
	_online_setup_box.add_child(create_btn)

	_online_setup_box.add_child(HSeparator.new())

	var join_row := HBoxContainer.new()
	join_row.add_theme_constant_override("separation", 12)
	_online_join_edit = LineEdit.new()
	_online_join_edit.placeholder_text = "ROOM CODE"
	_online_join_edit.max_length = 6
	_online_join_edit.custom_minimum_size = Vector2(0, 88)
	_online_join_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_online_join_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	join_row.add_child(_online_join_edit)
	var join_btn := _make_hud_button("Join")
	join_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	join_btn.custom_minimum_size = Vector2(180, 88)
	join_btn.pressed.connect(_online_join)
	join_row.add_child(join_btn)
	_online_setup_box.add_child(join_row)

	# State 2: hosting — show the code and the share link while we wait.
	_online_wait_box = VBoxContainer.new()
	_online_wait_box.add_theme_constant_override("separation", 12)
	_online_wait_box.visible = false
	col.add_child(_online_wait_box)

	var share := Label.new()
	share.text = "Share this code with your opponent:"
	share.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_online_wait_box.add_child(share)

	_online_code_label = Label.new()
	_online_code_label.theme_type_variation = "TitleLabel"
	_online_code_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_online_wait_box.add_child(_online_code_label)

	_online_link_label = Label.new()
	_online_link_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_online_link_label.add_theme_font_size_override("font_size", 22)
	_online_link_label.add_theme_color_override("font_color", Color(0.68, 0.66, 0.74))
	_online_wait_box.add_child(_online_link_label)

	var copy_btn := _make_hud_button("Copy Link")
	copy_btn.pressed.connect(func() -> void:
		DisplayServer.clipboard_set("https://www.omeeganatra.com/bnb/#room=" + _net.room_code))
	_online_wait_box.add_child(copy_btn)

	var hide_btn := _make_hud_button("Hide — I'll wait at the board")
	hide_btn.pressed.connect(func() -> void: _online_panel.visible = false)
	_online_wait_box.add_child(hide_btn)

	var back := _make_hud_button("Back")
	back.pressed.connect(_online_back)
	col.add_child(back)


func _open_online() -> void:
	Audio.play_ui()
	_online_error.visible = false
	_online_setup_box.visible = not (Game.net_mode and _net_waiting)
	_online_wait_box.visible = Game.net_mode and _net_waiting
	_online_panel.visible = true


func _online_back() -> void:
	# Leaving while hosting abandons the empty room; mid-game it forfeits sync.
	if Game.net_mode and _net_waiting:
		_end_net_game()
	_online_panel.visible = false


func _online_create() -> void:
	Audio.play_ui()
	var code := _net.host_game()
	_start_net_game(true)
	_online_code_label.text = code
	_online_link_label.text = "www.omeeganatra.com/bnb/#room=" + code
	_online_setup_box.visible = false
	_online_error.visible = false
	_online_wait_box.visible = true


func _online_join() -> void:
	Audio.play_ui()
	var code := _online_join_edit.text.strip_edges().to_upper()
	if code.length() != 6:
		_online_error.text = "Codes are 6 characters."
		_online_error.visible = true
		return
	_online_error.text = "Joining %s…" % code
	_online_error.visible = true
	_net.join_game(code)


func _on_net_opponent_joined() -> void:
	if _net.is_host:
		_net_waiting = false
		Audio.play_select()
		Haptics.pulse("select")
	else:
		_start_net_game(false)
	_online_panel.visible = false
	_update_turn_label()
	_refresh_option_buttons()


func _on_net_error(message: String) -> void:
	if _online_panel.visible:
		_online_error.text = message
		_online_error.visible = true
	else:
		_status_label.text = message


func _start_net_game(as_host: bool) -> void:
	Game.net_mode = true
	Game.vs_ai = false
	Game.coach_mode = false
	_net_color = ChessTypes.PieceColor.WHITE if _net.my_side_is_white() \
		else ChessTypes.PieceColor.BLACK
	_net_waiting = as_host
	_remote_queue.clear()
	_new_game(true)


## The overlay's Rematch button: online it VOTES (the room persists until you
## leave — Menu > New Game exits it); offline it simply starts a new game.
func _on_rematch_pressed() -> void:
	if Game.net_mode and _net.active:
		_net.request_rematch()
		Audio.play_ui()
		_overlay.show_result("Rematch", "Waiting for your opponent to accept…")
	else:
		_new_game()


## Both players voted: same room, fresh board, colors swapped.
func _on_net_rematch() -> void:
	_overlay.hide_result()
	_game_over = false
	_busy = false
	_remote_queue.clear()
	_net_color = ChessTypes.PieceColor.WHITE if _net.my_side_is_white() \
		else ChessTypes.PieceColor.BLACK
	_net_waiting = false
	_clear_selection()
	_cancel_staged()
	_board.clear_last_move()
	Game.start_new_game()
	_spawn_all_pieces()
	_update_turn_label()
	_refresh_option_buttons()
	Audio.play_select()
	Haptics.pulse("select")
	var side := "White" if _net_color == ChessTypes.PieceColor.WHITE else "Black"
	_status_label.text = "Rematch! You are %s" % side


func _end_net_game() -> void:
	_net.leave()
	Game.net_mode = false
	_net_waiting = false
	_remote_queue.clear()


## Remote moves are queued and drained through the exact same battle pipeline
## as local ones, so an online capture is every bit as loud as a local one.
func _on_remote_move(uci: String) -> void:
	_remote_queue.append(uci)
	_drain_remote()


func _drain_remote() -> void:
	if _busy or _remote_queue.is_empty():
		return
	_busy = true
	while not _remote_queue.is_empty():
		var uci: String = _remote_queue.pop_front()
		var mv: ChessMove = Game._match_uci(uci)
		if mv == null:
			_status_label.text = "Sync error — restart the duel."
			break
		await _perform_move(mv)
	_busy = false
	_update_turn_label()
	_refresh_option_buttons()


func _open_menu() -> void:
	Audio.play_ui()
	Haptics.pulse("ui")
	_refresh_option_buttons()
	_menu_sheet.visible = true


func _close_menu() -> void:
	_menu_sheet.visible = false


## A vertical gradient strip (night -> transparent) parked behind HUD text.
func _make_scrim(preset: int, height: int, from_bottom: bool) -> TextureRect:
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 1.0])
	var night := Color(0.02, 0.015, 0.05, 0.55)
	var clear := Color(0.02, 0.015, 0.05, 0.0)
	grad.colors = PackedColorArray([clear, night] if from_bottom else [night, clear])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill_from = Vector2(0, 0)
	tex.fill_to = Vector2(0, 1)
	var rect := TextureRect.new()
	rect.texture = tex
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.set_anchors_and_offsets_preset(preset)
	rect.custom_minimum_size = Vector2(0, height)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect


func _make_hud_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", 26)
	b.custom_minimum_size = Vector2(0, 88)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.clip_text = true
	return b


# ----------------------------------------------------------------------------
# Piece spawning / bookkeeping
# ----------------------------------------------------------------------------

func _spawn_all_pieces() -> void:
	for c in _pieces.values():
		if is_instance_valid(c):
			c.queue_free()
	_pieces.clear()

	for file in range(8):
		for rank in range(8):
			var sq := Vector2i(file, rank)
			var col := Game.board.piece_color_at(sq)
			if col == -1:
				continue
			_spawn_piece(col, Game.board.piece_type_at(sq), sq)


func _spawn_piece(color: int, type: int, sq: Vector2i) -> void:
	var p := Piece3D.new()
	_board.add_child(p)
	p.setup(color, type, sq)
	p.set_badge_visible(Settings.show_piece_values)
	var elem := randi() % 6
	p.set_element(elem, BattleFX.ELEMENT_COLORS[elem])
	p.position = _board.board_to_world(sq)
	_pieces[sq] = p


# ----------------------------------------------------------------------------
# Input -> logical square
# ----------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if _game_over:
		return
	if _picker.is_showing() or _overlay.is_result_shown() or _coach_panel.is_open() \
			or _settings_panel.is_open():
		return
	if _busy:
		# During an animation/AI turn, a tap fast-forwards the current battle.
		if _is_press_event(event):
			_battle.skip_current()
		return

	# macOS trackpads speak in gestures, not wheel clicks: two-finger scroll
	# and pinch both zoom (this was the "zoom does nothing on my Mac" bug).
	if event is InputEventMagnifyGesture:
		_nudge_zoom((1.0 - event.factor) * 1.4)
		return
	if event is InputEventPanGesture:
		_nudge_zoom(event.delta.y * 0.025)
		return
	if event is InputEventMouseButton:
		if event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_nudge_zoom(-0.07)
			return
		if event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_nudge_zoom(0.07)
			return
		if event.button_index == MOUSE_BUTTON_RIGHT or event.button_index == MOUSE_BUTTON_MIDDLE:
			_orbiting = event.pressed
			_orbit_is_pan = event.button_index == MOUSE_BUTTON_MIDDLE
			_orbit_last = event.position
			return
	if event is InputEventMouseMotion \
			and (event.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE)):
		if _orbiting:
			if _orbit_is_pan:
				_pan_by(event.position - _orbit_last)
			else:
				_orbit_by(event.position - _orbit_last)
			_orbit_last = event.position
		return

	if event is InputEventScreenTouch:
		if event.pressed:
			_touches[event.index] = event.position
			if _touches.size() >= 2:
				# Second finger down: cancel any piece/orbit gesture, go pinch.
				_press_active = false
				_orbiting = false
				_pinch_dist = -1.0
				return
			_on_press(event.position)
		else:
			_touches.erase(event.index)
			_pinch_dist = -1.0
			if _touches.size() >= 1:
				return
			_on_release(event.position)
	elif event is InputEventScreenDrag:
		_touches[event.index] = event.position
		if _touches.size() >= 2:
			var pts := _touches.values()
			var a: Vector2 = pts[0]
			var b: Vector2 = pts[1]
			var dist := a.distance_to(b)
			var mid := (a + b) * 0.5
			if _pinch_dist > 0.0:
				_nudge_zoom((_pinch_dist - dist) * 0.0035)
				_pan_by(mid - _pinch_mid)
			_pinch_dist = dist
			_pinch_mid = mid
			return
		_on_motion(event.position)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_on_press(event.position)
		else:
			_on_release(event.position)
	elif event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
		_on_motion(event.position)


func _on_press(pos: Vector2) -> void:
	_press_active = true
	_press_pos = pos
	_orbit_last = pos
	_orbit_candidate = true
	_maybe_drag = null
	_press_sq = INVALID
	# A press that can't start a piece interaction (not our turn, empty square,
	# enemy piece) is an orbit candidate instead: dragging it spins the table.
	if not Game.is_human_turn():
		return
	_press_sq = _pick_square(pos)
	if _press_sq != INVALID and Game.board.piece_color_at(_press_sq) == Game.side_to_move():
		_maybe_drag = _pieces.get(_press_sq)
		_orbit_candidate = false


func _on_motion(pos: Vector2) -> void:
	if not _press_active:
		return
	if _orbiting:
		if _orbit_is_pan:
			_pan_by(pos - _orbit_last)
		else:
			_orbit_by(pos - _orbit_last)
		_orbit_last = pos
	elif _dragging:
		_update_drag(pos)
	elif _maybe_drag != null and pos.distance_to(_press_pos) > DRAG_THRESHOLD:
		_begin_drag()
		_update_drag(pos)
	elif _orbit_candidate and pos.distance_to(_press_pos) > DRAG_THRESHOLD:
		_orbiting = true
		# Zoomed right in, an empty-space drag means "look around", not "spin".
		_orbit_is_pan = _zoom < 0.55
		_orbit_last = pos


func _on_release(pos: Vector2) -> void:
	if not _press_active:
		return
	_press_active = false
	if _orbiting:
		_orbiting = false
		return
	if _dragging:
		await _end_drag(pos)
	else:
		await _handle_tap(_pick_square(pos))


## Intersect the camera ray with the board plane (y = 0); return the world hit.
func _pick_world(pos: Vector2) -> Vector3:
	var origin := _camera.project_ray_origin(pos)
	var dir := _camera.project_ray_normal(pos)
	if absf(dir.y) < 0.0001:
		return Vector3.INF
	var t := -origin.y / dir.y
	if t < 0:
		return Vector3.INF
	return origin + dir * t


func _pick_square(pos: Vector2) -> Vector2i:
	var w := _pick_world(pos)
	if w == Vector3.INF:
		return INVALID
	return _board.world_to_board(w)


# ----------------------------------------------------------------------------
# Tap flow
# ----------------------------------------------------------------------------

func _handle_tap(sq: Vector2i) -> void:
	if not Game.is_human_turn():
		return
	# A staged move is waiting on the Confirm bar: any other board tap
	# cancels it first, then the tap proceeds normally (fast re-aim).
	if _pending_move != null:
		_cancel_staged()
	if _selected == INVALID:
		_try_select(sq)
		return
	if sq == _selected:
		_clear_selection()
		return

	var move := await _resolve_move(sq)
	if move != null:
		_board.clear_highlights()
		_selected = INVALID
		_legal_targets = []
		if Settings.confirm_moves:
			_stage_move(move)
		else:
			await _run_turn(move)
	elif Game.board.piece_color_at(sq) == Game.side_to_move():
		_try_select(sq)
	else:
		_clear_selection()


func _try_select(sq: Vector2i) -> void:
	if Game.net_mode and (_net_waiting or Game.side_to_move() != _net_color):
		return
	if Game.board.piece_color_at(sq) != Game.side_to_move():
		return
	_selected = sq
	_legal_targets = Game.legal_moves_from(sq)
	if _legal_targets.is_empty():
		_selected = INVALID
		return
	_board.show_moves(sq, _legal_targets)
	var sp: Piece3D = _pieces.get(sq)
	if sp:
		sp.play_anim("select")
		_select_bounce(sp)
	Audio.play_select()
	Haptics.pulse("select")


## Quick "at your command" hop so selection is felt, not just shown.
## Tracked so a glide/drag starting mid-bounce can cancel it cleanly.
var _bounce_tween: Tween = null

func _select_bounce(piece: Piece3D) -> void:
	_kill_bounce()
	var base_y := piece.position.y
	_bounce_tween = piece.create_tween()
	_bounce_tween.tween_property(piece, "position:y", base_y + 0.16, 0.09) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	_bounce_tween.tween_property(piece, "position:y", base_y, 0.22) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BOUNCE)


func _kill_bounce() -> void:
	if _bounce_tween != null and _bounce_tween.is_valid():
		_bounce_tween.kill()
	_bounce_tween = null


func _clear_selection() -> void:
	_selected = INVALID
	_legal_targets = []
	_board.clear_highlights()


# ----------------------------------------------------------------------------
# Drag flow
# ----------------------------------------------------------------------------

func _begin_drag() -> void:
	if Game.net_mode and (_net_waiting or Game.side_to_move() != _net_color):
		return
	_clear_selection()
	_kill_bounce()
	_dragging = true
	_drag_from = _press_sq
	_drag_piece = _maybe_drag
	_legal_targets = Game.legal_moves_from(_drag_from)
	_board.show_moves(_drag_from, _legal_targets)


func _update_drag(pos: Vector2) -> void:
	if _drag_piece == null or not is_instance_valid(_drag_piece):
		return
	var w := _pick_world(pos)
	if w != Vector3.INF:
		_drag_piece.position = Vector3(w.x, DRAG_LIFT, w.z)


func _end_drag(pos: Vector2) -> void:
	_dragging = false
	_board.clear_highlights()
	var target := _pick_square(pos)
	var move: ChessMove = null
	if target != INVALID:
		move = await _resolve_move(target)

	if move != null:
		# Snap to the origin so the move animates cleanly from the source square.
		if is_instance_valid(_drag_piece):
			_drag_piece.position = _board.board_to_world(_drag_from)
		_drag_piece = null
		_legal_targets = []
		if Settings.confirm_moves:
			_stage_move(move)
		else:
			await _run_turn(move)
	else:
		if is_instance_valid(_drag_piece):
			await _glide(_drag_piece, _board.board_to_world(_drag_from))
		_drag_piece = null
		_legal_targets = []


## Pick the concrete move to a target square, prompting for a promotion piece
## when the destination offers promotion choices.
func _resolve_move(target_sq: Vector2i) -> ChessMove:
	var matches: Array[ChessMove] = []
	for m in _legal_targets:
		if m.to == target_sq:
			matches.append(m)
	if matches.is_empty():
		return null
	if matches.size() == 1:
		return matches[0]

	var has_promo := false
	for m in matches:
		if m.promotion != -1:
			has_promo = true
			break
	if not has_promo:
		return matches[0]

	var choice: int = await _picker.pick(Game.side_to_move())
	for m in matches:
		if m.promotion == choice:
			return m
	return matches[0]


# ----------------------------------------------------------------------------
# Confirm-move staging
# ----------------------------------------------------------------------------

var _pending_move: ChessMove = null
var _confirm_bar: Control = null


## Hold the chosen move and ask for confirmation: the from/to squares glow
## (the coach-suggestion layer doubles as the preview) and a Confirm/Cancel
## bar rises at the bottom.
func _stage_move(move: ChessMove) -> void:
	_pending_move = move
	_board.show_best_move(move.from, move.to)
	_confirm_bar.visible = true
	Audio.play_ui()


func _cancel_staged() -> void:
	_pending_move = null
	_board.clear_best_move()
	_confirm_bar.visible = false


func _confirm_staged() -> void:
	if _pending_move == null or _busy:
		return
	var mv := _pending_move
	_pending_move = null
	_board.clear_best_move()
	_confirm_bar.visible = false
	await _run_turn(mv)


func _build_confirm_bar(layer: CanvasLayer) -> void:
	_confirm_bar = MarginContainer.new()
	_confirm_bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_confirm_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	# Clears the home indicator; without it the confirm buttons sit under it.
	_track_safe_area(_confirm_bar, Vector4(0, 0, 0, 40))
	_confirm_bar.visible = false
	layer.add_child(_confirm_bar)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	_confirm_bar.add_child(row)

	var ok := _make_hud_button("Confirm Move")
	ok.theme_type_variation = "PrimaryButton"
	ok.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	ok.custom_minimum_size = Vector2(320, 92)
	ok.pressed.connect(_confirm_staged)
	row.add_child(ok)

	var no := _make_hud_button("Cancel")
	no.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	no.custom_minimum_size = Vector2(200, 92)
	no.pressed.connect(func() -> void:
		_cancel_staged()
		Audio.play_ui())
	row.add_child(no)


# ----------------------------------------------------------------------------
# Turn sequencing
# ----------------------------------------------------------------------------

func _run_turn(move: ChessMove) -> void:
	_busy = true
	var fen_before := Game.board.to_fen()
	await _perform_move(move)
	if Game.net_mode and _net.active:
		_net.send_move(move.to_uci())
	if Game.coach_mode:
		await _run_coach_review(fen_before, move)
	await _maybe_ai_turn()
	_busy = false


## Let the AI reply while it is its turn (normally once; a while-loop also covers
## resume/undo edge cases where the AI is on move).
func _maybe_ai_turn() -> void:
	while not _game_over and Game.vs_ai and Game.side_to_move() == Game.ai_color:
		await get_tree().create_timer(0.2).timeout
		if _game_over:
			break
		var ai_move := await _ai_choose()
		if ai_move == null:
			break
		await _perform_move(ai_move)


## Animate + commit one move, keeping the square -> piece map in sync with logic.
func _perform_move(move: ChessMove) -> void:
	var mover: Piece3D = _pieces.get(move.from)
	var captured: Piece3D = null
	if move.is_capture:
		captured = _pieces.get(move.captured_square)

	var battled := false
	if captured != null and mover != null:
		battled = true
		var victim_white := captured.piece_color == ChessTypes.PieceColor.WHITE
		_impact_debris_color = Color(0.90, 0.87, 0.80) if victim_white else Color(0.16, 0.16, 0.20)
		_impact_element = mover.element
		_impact_victim = captured
		# Special powers, act I: the doom-mark burns under the victim in the
		# attacker's ELEMENT color as it sets out (cavalry also kicks a wake).
		var mark_pos := _board.board_to_world(move.captured_square)
		if Settings.powers_enabled:
			_fx.power_mark(mark_pos, BattleFX.ELEMENT_COLORS[mover.element])
			if mover.piece_type == ChessTypes.Piece.KNIGHT:
				_fx.charge_wake(mover.position, mark_pos)
		Audio.start_drums()
		if _arena != null:
			_arena.set_battle_mode(true)
		await _battle.play_capture(mover, captured, mover.piece_type, captured.piece_type)
		Audio.stop_drums()
		if _arena != null:
			_arena.set_battle_mode(false)
		_pieces.erase(move.captured_square)
		captured.queue_free()
		_fx.dust_puff(_board.board_to_world(move.to))
		Audio.play_land()
		_victory_flourish(mover)
		await _restore_camera()
	elif mover != null:
		# Quiet (non-capture) move: the capture case gets its own sound/haptic
		# timed to the battle's impact frame instead (see _on_battle_impact).
		Audio.play_move()
		Haptics.pulse("move")

	# After a battle the victor has already settled onto the victim's square, so
	# a second glide would double-land. Only en passant still needs the glide:
	# there the settle square (the victim's) is not the destination square.
	if mover != null and (not battled or move.captured_square != move.to):
		await _glide(mover, _board.board_to_world(move.to))

	_pieces.erase(move.from)
	if move.captured_square != move.to:
		_pieces.erase(move.captured_square)
	_pieces[move.to] = mover
	if mover != null:
		mover.board_square = move.to

	if move.is_castle:
		await _relocate_castled_rook(move)

	if move.promotion != -1 and mover != null:
		_fx.promote_beam(_board.board_to_world(move.to))
		mover.promote_to(move.promotion)

	Game.apply(move)
	_board.set_last_move(move.from, move.to)


## Ambient saber-rattling: one random piece with an enemy in reach squares up
## and flourishes. Pure theatre — never during battles, menus, or endgames.
func _war_ambience() -> void:
	if _busy or _game_over or _menu_sheet.visible or _settings_panel.is_open():
		return
	var candidates: Array = _pieces.values().filter(func(x): return is_instance_valid(x))
	if candidates.size() < 3:
		return
	var piece: Piece3D = candidates[randi() % candidates.size()]
	var nearest: Piece3D = null
	var best := 99.0
	for other in candidates:
		if other == piece or (other as Piece3D).piece_color == piece.piece_color:
			continue
		var d: float = piece.global_position.distance_to((other as Node3D).global_position)
		if d < best:
			best = d
			nearest = other
	if nearest == null or best > 2.4:
		return # no enemy close enough to menace
	piece.face_toward(nearest.global_position)
	piece.play_anim("select")
	var t := piece.create_tween()
	t.tween_interval(0.9)
	t.tween_callback(func() -> void:
		if is_instance_valid(piece) and not _busy:
			piece.play_anim("idle")
			piece.face_home())


## Brief victory pose after a won battle (reuses the salute-style select clip),
## dropping back to idle on its own. Fire-and-forget.
func _victory_flourish(piece: Piece3D) -> void:
	if not is_instance_valid(piece):
		return
	piece.play_anim("select")
	var t := piece.create_tween()
	t.tween_interval(0.55)
	t.tween_callback(func() -> void: piece.play_anim("idle"))


func _relocate_castled_rook(move: ChessMove) -> void:
	var rank := move.to.y
	var rook_from: Vector2i
	var rook_to: Vector2i
	if move.to.x == 6: # king side
		rook_from = Vector2i(7, rank)
		rook_to = Vector2i(5, rank)
	else: # queen side (king to file 2)
		rook_from = Vector2i(0, rank)
		rook_to = Vector2i(3, rank)

	var rook: Piece3D = _pieces.get(rook_from)
	if rook == null:
		return
	_pieces.erase(rook_from)
	_pieces[rook_to] = rook
	rook.board_square = rook_to
	await _glide(rook, _board.board_to_world(rook_to))


## Move a piece with real weight: every piece travels a shallow arc and lands
## with a micro squash-and-stretch; knights leap high (they jump over pieces,
## the arc says so) with an anticipation crouch and a dust puff on touchdown.
func _glide(piece: Piece3D, to_pos: Vector3) -> void:
	if not is_instance_valid(piece):
		return
	_kill_bounce() # a selection hop must not fight the travel arc
	piece.face_toward(to_pos)
	piece.play_anim("move")
	var from := piece.position
	var base_scale := piece.scale
	var is_knight := piece.piece_type == ChessTypes.Piece.KNIGHT
	# Movement is character too: the knight vaults, the rook grinds forward
	# flat and heavy, the bishop skims, royalty travels with lift and time.
	var arc_h := 0.4
	var dur := GLIDE_TIME
	var heavy := false
	match piece.piece_type:
		ChessTypes.Piece.KNIGHT:
			arc_h = 1.2; dur = 0.44
		ChessTypes.Piece.ROOK:
			arc_h = 0.05; dur = 0.42; heavy = true
		ChessTypes.Piece.BISHOP:
			arc_h = 0.16; dur = 0.26
		ChessTypes.Piece.QUEEN:
			arc_h = 0.5; dur = 0.34
		ChessTypes.Piece.KING:
			arc_h = 0.22; dur = 0.4

	var tween := create_tween()
	if is_knight:
		# Anticipation: quick crouch before the leap.
		tween.tween_property(piece, "scale", base_scale * Vector3(1.08, 0.84, 1.08), 0.08) \
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	# Parabolic arc from -> to.
	var fly := func(f: float) -> void:
		if is_instance_valid(piece):
			var p := from.lerp(to_pos, f)
			p.y += arc_h * 4.0 * f * (1.0 - f)
			piece.position = p
	tween.tween_method(fly, 0.0, 1.0, dur) \
		.set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_SINE)
	if is_knight:
		# Un-crouch in the air, alongside the arc.
		tween.parallel().tween_property(piece, "scale", base_scale, dur * 0.4) \
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	# Touchdown FX exactly when the arc ends, then a firm micro-squash.
	var land := func() -> void:
		if is_knight:
			_fx.dust_puff(to_pos)
			_fx.shake(0.12)
			Audio.play_land()
		elif heavy:
			_fx.dust_puff(to_pos, 1.3)
			_fx.shake(0.18)
			Audio.play_land()
	tween.tween_callback(land)
	tween.tween_property(piece, "scale", base_scale * Vector3(1.07, 0.86, 1.07), 0.05) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tween.tween_property(piece, "scale", base_scale, 0.12) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	await tween.finished
	if is_instance_valid(piece):
		piece.scale = base_scale
		piece.position = to_pos
		piece.play_anim("idle")
		piece.face_home()


# ----------------------------------------------------------------------------
# AI (threaded so the UI never freezes)
# ----------------------------------------------------------------------------

func _ai_choose() -> ChessMove:
	var holder: Array = [null]
	var thread := Thread.new()
	thread.start(_ai_worker.bind(Game.board, Game.ai, ChessAI.caps_for(Game.difficulty), holder))
	while thread.is_alive():
		await get_tree().process_frame
	thread.wait_to_finish()
	return holder[0]


## `caps` is [max_millis, max_depth] straight from ChessAI.caps_for(). Both are
## passed through: dropping the depth cap here is what previously let every
## level search to choose_move_timed()'s default depth.
func _ai_worker(brd: ChessBoard, ai: ChessAI, caps: Array, holder: Array) -> void:
	holder[0] = ai.choose_move_timed(brd, caps[0], caps[1])


# ----------------------------------------------------------------------------
# HUD actions
# ----------------------------------------------------------------------------

func _new_game(keep_net: bool = false) -> void:
	if not keep_net and Game.net_mode:
		_end_net_game()
	Audio.play_ui()
	Haptics.pulse("ui")
	_busy = false
	_game_over = false
	_overlay.hide_result()
	_clear_selection()
	_board.clear_last_move()
	Game.start_new_game()
	_spawn_all_pieces()
	_update_turn_label()
	_refresh_option_buttons()
	_busy = true
	await _maybe_ai_turn()
	_busy = false


func _on_undo_pressed() -> void:
	if _busy or _dragging:
		return
	Audio.play_ui()
	Haptics.pulse("ui")
	_game_over = false
	_overlay.hide_result()
	_clear_selection()
	if Game.undo():
		_spawn_all_pieces()
		_update_last_move_highlight()
		_update_turn_label()
		_refresh_option_buttons()
		_busy = true
		await _maybe_ai_turn()
		_busy = false


func _on_settings_pressed() -> void:
	Audio.play_ui()
	Haptics.pulse("ui")
	_settings_panel.open()


## Single source of truth for reacting to Settings changes: called once from
## _ready() to sync initial state, and again every time the settings screen
## (or any future writer) calls Settings.save(), which emits `changed`.
func _on_settings_changed() -> void:
	_board.set_show_coordinates(Settings.show_coordinates)
	_board.colorblind = Settings.colorblind
	_fx.reduced_motion = Settings.reduced_motion
	_fx.shake_enabled = Settings.screen_shake
	for pc in _pieces.values():
		if is_instance_valid(pc):
			(pc as Piece3D).set_badge_visible(Settings.show_piece_values)
	_apply_graphics()


## Apply the Graphics settings to the live environment. Quality tiers gate the
## expensive desktop features; the mobile renderer ignores what it can't do.
func _apply_graphics() -> void:
	if _env == null:
		return
	var q: int = Settings.graphics_quality
	var desktop := not OS.has_feature("mobile")
	_env.glow_enabled = Settings.bloom_enabled
	_env.fog_enabled = Settings.fog_enabled
	_env.ssao_enabled = q >= 1
	_env.ssr_enabled = q >= 2
	_env.volumetric_fog_enabled = Settings.fog_enabled and q >= 2
	_cam_attrs.dof_blur_far_enabled = q >= 2
	# Ultra: real-time global illumination — torchlight and the magenta sky
	# genuinely bounce off the marble and armor (Forward+ only; ignored on
	# phones/web, like the rest of the high-tier flags).
	_env.sdfgi_enabled = q >= 3
	_env.ssil_enabled = q >= 3
	RenderingServer.directional_shadow_atlas_set_size(
		[2048, 4096, 4096, 8192][clampi(q, 0, 3)], true)
	RenderingServer.directional_soft_shadow_filter_set_quality(
		[RenderingServer.SHADOW_QUALITY_HARD, RenderingServer.SHADOW_QUALITY_SOFT_LOW,
		RenderingServer.SHADOW_QUALITY_SOFT_HIGH, RenderingServer.SHADOW_QUALITY_SOFT_ULTRA][clampi(q, 0, 3)])
	if _arena != null:
		_arena.visible = Settings.arena_enabled
		_arena.set_torch_shadows(desktop and q >= 2)
	_apply_mood()


## Ten hand-tuned atmospheres, each soothing in its own register. A mood is a
## complete relight: sky gradient + stars/aurora, fog, sun/fill/rim colors,
## torch fire, moon, cloud tint and the sea's palette.
const MOODS := [
	{"name": "Midnight", "top": Color(0.06, 0.05, 0.16), "hor": Color(0.46, 0.20, 0.52),
		"gnd": Color(0.04, 0.03, 0.09), "fog": Color(0.28, 0.15, 0.38), "fogd": 0.014,
		"sun": Color(1.0, 0.99, 0.96), "fill": Color(0.55, 0.75, 1.0), "rim": Color(1.0, 0.45, 0.85),
		"torch": Color(1.0, 0.55, 0.18), "moon": Color(0.95, 0.88, 0.78),
		"wdeep": Color(0.03, 0.04, 0.10), "wshal": Color(0.25, 0.15, 0.40),
		"cloud": Color(0.75, 0.70, 0.85), "stars": 1.0, "aurora": 0.0, "amb": 0.55},
	{"name": "Rose Dawn", "top": Color(0.25, 0.18, 0.32), "hor": Color(0.95, 0.55, 0.45),
		"gnd": Color(0.18, 0.10, 0.14), "fog": Color(0.52, 0.32, 0.34), "fogd": 0.012,
		"sun": Color(1.0, 0.9, 0.8), "fill": Color(0.8, 0.7, 0.9), "rim": Color(1.0, 0.62, 0.5),
		"torch": Color(1.0, 0.6, 0.3), "moon": Color(1.0, 0.92, 0.85),
		"wdeep": Color(0.10, 0.06, 0.10), "wshal": Color(0.85, 0.48, 0.40),
		"cloud": Color(1.0, 0.78, 0.72), "stars": 0.1, "aurora": 0.0, "amb": 0.7},
	{"name": "Ember Dusk", "top": Color(0.12, 0.06, 0.10), "hor": Color(0.85, 0.35, 0.12),
		"gnd": Color(0.08, 0.04, 0.04), "fog": Color(0.40, 0.18, 0.10), "fogd": 0.014,
		"sun": Color(1.0, 0.75, 0.5), "fill": Color(0.6, 0.5, 0.7), "rim": Color(1.0, 0.5, 0.2),
		"torch": Color(1.0, 0.5, 0.15), "moon": Color(1.0, 0.75, 0.55),
		"wdeep": Color(0.06, 0.03, 0.04), "wshal": Color(0.80, 0.30, 0.10),
		"cloud": Color(0.9, 0.55, 0.35), "stars": 0.3, "aurora": 0.0, "amb": 0.6},
	{"name": "Deep Ocean", "top": Color(0.02, 0.06, 0.14), "hor": Color(0.10, 0.35, 0.50),
		"gnd": Color(0.02, 0.05, 0.08), "fog": Color(0.08, 0.22, 0.32), "fogd": 0.016,
		"sun": Color(0.85, 0.95, 1.0), "fill": Color(0.4, 0.8, 1.0), "rim": Color(0.3, 0.9, 0.9),
		"torch": Color(0.35, 0.85, 1.0), "moon": Color(0.8, 0.92, 1.0),
		"wdeep": Color(0.02, 0.08, 0.14), "wshal": Color(0.15, 0.50, 0.60),
		"cloud": Color(0.5, 0.7, 0.85), "stars": 0.6, "aurora": 0.0, "amb": 0.5},
	{"name": "Forest Twilight", "top": Color(0.04, 0.10, 0.08), "hor": Color(0.25, 0.45, 0.30),
		"gnd": Color(0.03, 0.06, 0.04), "fog": Color(0.15, 0.28, 0.20), "fogd": 0.016,
		"sun": Color(0.95, 1.0, 0.9), "fill": Color(0.5, 0.85, 0.6), "rim": Color(0.7, 1.0, 0.6),
		"torch": Color(1.0, 0.62, 0.25), "moon": Color(0.9, 0.95, 0.85),
		"wdeep": Color(0.03, 0.07, 0.05), "wshal": Color(0.30, 0.50, 0.35),
		"cloud": Color(0.6, 0.75, 0.65), "stars": 0.5, "aurora": 0.0, "amb": 0.55},
	{"name": "Aurora", "top": Color(0.03, 0.05, 0.12), "hor": Color(0.15, 0.45, 0.40),
		"gnd": Color(0.02, 0.04, 0.08), "fog": Color(0.10, 0.28, 0.26), "fogd": 0.013,
		"sun": Color(0.9, 1.0, 0.95), "fill": Color(0.4, 0.9, 0.8), "rim": Color(0.4, 1.0, 0.7),
		"torch": Color(0.5, 0.95, 0.75), "moon": Color(0.85, 1.0, 0.92),
		"wdeep": Color(0.02, 0.06, 0.08), "wshal": Color(0.20, 0.60, 0.50),
		"cloud": Color(0.5, 0.8, 0.7), "stars": 0.8, "aurora": 0.35, "amb": 0.5},
	{"name": "Sakura", "top": Color(0.30, 0.22, 0.34), "hor": Color(0.98, 0.75, 0.80),
		"gnd": Color(0.22, 0.14, 0.18), "fog": Color(0.60, 0.45, 0.50), "fogd": 0.012,
		"sun": Color(1.0, 0.95, 0.92), "fill": Color(0.95, 0.8, 0.9), "rim": Color(1.0, 0.7, 0.8),
		"torch": Color(1.0, 0.7, 0.6), "moon": Color(1.0, 0.95, 0.95),
		"wdeep": Color(0.10, 0.07, 0.10), "wshal": Color(0.95, 0.70, 0.75),
		"cloud": Color(1.0, 0.85, 0.88), "stars": 0.05, "aurora": 0.0, "amb": 0.75},
	{"name": "Desert Night", "top": Color(0.05, 0.05, 0.12), "hor": Color(0.55, 0.40, 0.28),
		"gnd": Color(0.06, 0.05, 0.04), "fog": Color(0.30, 0.24, 0.18), "fogd": 0.012,
		"sun": Color(1.0, 0.95, 0.85), "fill": Color(0.7, 0.65, 0.8), "rim": Color(1.0, 0.75, 0.5),
		"torch": Color(1.0, 0.58, 0.2), "moon": Color(1.0, 0.85, 0.6),
		"wdeep": Color(0.30, 0.24, 0.15), "wshal": Color(0.60, 0.50, 0.32),
		"cloud": Color(0.7, 0.6, 0.5), "stars": 0.9, "aurora": 0.0, "amb": 0.5},
	{"name": "Misty Morn", "top": Color(0.55, 0.60, 0.68), "hor": Color(0.85, 0.88, 0.90),
		"gnd": Color(0.45, 0.48, 0.52), "fog": Color(0.75, 0.78, 0.82), "fogd": 0.028,
		"sun": Color(1.0, 1.0, 0.98), "fill": Color(0.85, 0.88, 0.95), "rim": Color(0.95, 0.95, 1.0),
		"torch": Color(1.0, 0.68, 0.35), "moon": Color(1.0, 1.0, 0.98),
		"wdeep": Color(0.40, 0.45, 0.50), "wshal": Color(0.80, 0.85, 0.88),
		"cloud": Color(0.95, 0.96, 1.0), "stars": 0.0, "aurora": 0.0, "amb": 0.95},
	{"name": "Starlit Void", "top": Color(0.01, 0.01, 0.03), "hor": Color(0.06, 0.04, 0.10),
		"gnd": Color(0.01, 0.01, 0.02), "fog": Color(0.03, 0.03, 0.06), "fogd": 0.010,
		"sun": Color(0.85, 0.88, 1.0), "fill": Color(0.4, 0.5, 0.8), "rim": Color(0.6, 0.6, 1.0),
		"torch": Color(0.55, 0.65, 1.0), "moon": Color(0.9, 0.92, 1.0),
		"wdeep": Color(0.01, 0.01, 0.02), "wshal": Color(0.10, 0.08, 0.20),
		"cloud": Color(0.3, 0.3, 0.45), "stars": 1.7, "aurora": 0.0, "amb": 0.35},
]


func _apply_mood() -> void:
	if _sky_mat == null:
		return
	var m: Dictionary = MOODS[clampi(Settings.arena_mood, 0, MOODS.size() - 1)]
	_sky_mat.set_shader_parameter("top_color", Vector3(m.top.r, m.top.g, m.top.b))
	_sky_mat.set_shader_parameter("horizon_color", Vector3(m.hor.r, m.hor.g, m.hor.b))
	_sky_mat.set_shader_parameter("ground_color", Vector3(m.gnd.r, m.gnd.g, m.gnd.b))
	_sky_mat.set_shader_parameter("star_intensity", m.stars)
	_sky_mat.set_shader_parameter("aurora_amount", m.aurora)
	_env.fog_light_color = m.fog
	_env.fog_density = m.fogd
	_env.ambient_light_energy = m.amb
	_sun.light_color = m.sun
	_fill.light_color = m.fill
	_rim.light_color = m.rim
	if _arena != null:
		_arena.apply_mood(m.torch, m.moon, m.wdeep, m.wshal, m.cloud,
			0.25 if Settings.arena_mood == 7 else 1.0)


func _apply_battle_speed() -> void:
	match Game.battle_speed:
		1: # Fast
			_battle.speed_scale = 2.2
			_battle.instant = false
		2: # Instant
			_battle.speed_scale = 1.0
			_battle.instant = true
		_: # Full
			_battle.speed_scale = 1.0
			_battle.instant = false


# ----------------------------------------------------------------------------
# Battle feedback: camera framing, haptics + SFX, tap-to-skip
# ----------------------------------------------------------------------------

func _is_press_event(event: InputEvent) -> bool:
	if event is InputEventScreenTouch:
		return event.pressed
	if event is InputEventMouseButton:
		return event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	return false


func _on_battle_focus(midpoint: Vector3) -> void:
	Audio.play_whoosh() # the swing being wound up — audio is not motion
	if Settings.reduced_motion:
		return # accessibility: no camera movement; _cam_dollied stays false
	# THE BATTLE CAM: swoop in low and close over the duel and look straight
	# at it, ringside. Approaches from the player's current orbit so the swing
	# is always short; _restore_camera() glides home afterwards.
	_cam_dollied = true
	var target: Vector3 = midpoint + Basis(Vector3.UP, _orbit_yaw) * Vector3(0.9, 2.35, 2.6)
	var start_pos: Vector3 = _camera.position
	var start_look: Vector3 = start_pos - _camera.basis.z * 14.0
	var end_look: Vector3 = midpoint + Vector3(0, 0.45, 0)
	var fly := func(f: float) -> void:
		_camera.position = start_pos.lerp(target, f)
		_camera.look_at(start_look.lerp(end_look, f), Vector3.UP)
	var tw := create_tween()
	tw.tween_method(fly, 0.0, 1.0, 0.55) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)


func _restore_camera() -> void:
	if not _cam_dollied:
		return
	_cam_dollied = false
	var start_pos: Vector3 = _camera.position
	var start_look: Vector3 = start_pos - _camera.basis.z * 14.0
	var home: Vector3 = _cam_home
	var glide := func(f: float) -> void:
		_camera.position = start_pos.lerp(home, f)
		_camera.look_at(start_look.lerp(Vector3.ZERO, f), Vector3.UP)
	var tw := create_tween()
	tw.tween_method(glide, 0.0, 1.0, 0.5) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	await tw.finished
	_apply_camera()


# Impact accent per attacker, matching the animator's signature flash colors.
const IMPACT_COLORS := {
	ChessTypes.Piece.PAWN: Color(1.0, 0.55, 0.30),
	ChessTypes.Piece.KNIGHT: Color(1.0, 0.45, 0.25),
	ChessTypes.Piece.BISHOP: Color(0.60, 0.80, 1.0),
	ChessTypes.Piece.ROOK: Color(0.90, 0.65, 0.40),
	ChessTypes.Piece.QUEEN: Color(0.80, 0.50, 1.0),
	ChessTypes.Piece.KING: Color(1.0, 0.90, 0.50),
}


## A parried counter-blow mid-exchange: steel ring, sparks, a shove of shake.
func _on_counter_blow(impact_position: Vector3) -> void:
	Audio.play_clash()
	Haptics.pulse("select")
	_fx.clash_spark(impact_position)


func _on_battle_impact(impact_position: Vector3, attacker_type: int) -> void:
	Haptics.pulse("impact")
	Audio.play_impact(attacker_type)
	# Kill-blow FOV punch: the lens itself flinches (motion-gated).
	if not Settings.reduced_motion:
		var punch := create_tween()
		punch.tween_property(_camera, "fov", 42.5, 0.07) \
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
		punch.tween_property(_camera, "fov", 48.0, 0.30) \
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	# The hit frame: each attacker detonates its own signature (sparks, rings,
	# dust, debris, flash, shake, hitstop tuned per piece) so no two matchups
	# feel alike. This is the moment the whole battle sells.
	var col: Color = IMPACT_COLORS.get(attacker_type, Color(1.0, 0.75, 0.35))
	_fx.signature_impact(attacker_type, impact_position, col, _impact_debris_color)
	# Physical crowd reaction: bystanders within reach of the blast flinch —
	# a tiny startled hop that sells the impact's weight through the ranks.
	if not Settings.reduced_motion:
		for bys in _pieces.values():
			if not is_instance_valid(bys):
				continue
			var d: float = bys.global_position.distance_to(impact_position)
			if d < 0.45 or d > 1.9:
				continue # the duelists themselves, or too far to care
			var delay := (d - 0.45) * 0.05
			var t := (bys as Node3D).create_tween()
			t.tween_interval(maxf(delay, 0.001))
			t.tween_property(bys, "position:y", 0.06 * (1.9 - d), 0.07) \
				.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
			t.tween_property(bys, "position:y", 0.0, 0.16) \
				.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BOUNCE)
	# Special powers, act II: the attacker's ELEMENT detonates on the kill —
	# fire pillars, frost rings, forked lightning, torn earth, gales, arcana —
	# and royalty keeps its signature flourish on top.
	if Settings.powers_enabled:
		_fx.elemental_impact(_impact_element, impact_position)
		if attacker_type == ChessTypes.Piece.KING:
			_fx.slash_cross(impact_position, Color(1.0, 0.85, 0.40))
	# Elemental death: the victim dissolves along a glowing edge in the
	# killer's element while its death animation plays.
	if _impact_victim != null and is_instance_valid(_impact_victim):
		_fx.dissolve(_impact_victim, _impact_debris_color.lightened(0.15),
			BattleFX.ELEMENT_COLORS[_impact_element], 1.25)
		_impact_victim = null


# ----------------------------------------------------------------------------
# Coach mode — review each move, or hint the best move on demand.
# The analysis runs on a background Thread (like the AI) so the UI never freezes.
# ----------------------------------------------------------------------------

func _on_coach_pressed() -> void:
	Audio.play_ui()
	Haptics.pulse("ui")
	Game.coach_mode = not Game.coach_mode
	Game.save_now()
	_refresh_option_buttons()


func _on_hint_pressed() -> void:
	if _busy or _game_over or not Game.is_human_turn():
		return
	Audio.play_ui()
	Haptics.pulse("ui")
	_busy = true
	_clear_selection()
	var report: CoachReport = await _coach_hint_threaded(Game.board.to_fen())
	await _present_coaching(report)
	_busy = false


func _run_coach_review(fen_before: String, played: ChessMove) -> void:
	var report: CoachReport = await _coach_review_threaded(fen_before, played)
	await _present_coaching(report)


func _present_coaching(report: CoachReport) -> void:
	if report == null:
		return
	if report.best_move != null:
		_board.show_best_move(report.best_move.from, report.best_move.to)
	await _coach_panel.present(report)
	_board.clear_best_move()


func _coach_review_threaded(fen_before: String, played: ChessMove) -> CoachReport:
	var holder: Array = [null]
	var thread := Thread.new()
	thread.start(_coach_review_worker.bind(fen_before, played, holder))
	while thread.is_alive():
		await get_tree().process_frame
	thread.wait_to_finish()
	return holder[0]


func _coach_review_worker(fen_before: String, played: ChessMove, holder: Array) -> void:
	holder[0] = _coach.review_move(ChessBoard.from_fen(fen_before), played)


func _coach_hint_threaded(fen: String) -> CoachReport:
	var holder: Array = [null]
	var thread := Thread.new()
	thread.start(_coach_hint_worker.bind(fen, holder))
	while thread.is_alive():
		await get_tree().process_frame
	thread.wait_to_finish()
	return holder[0]


func _coach_hint_worker(fen: String, holder: Array) -> void:
	holder[0] = _coach.hint(ChessBoard.from_fen(fen))


func _refresh_option_buttons() -> void:
	if _undo_btn:
		_undo_btn.disabled = not Game.can_undo()
	if _coach_btn:
		_coach_btn.text = "Coach: On" if Game.coach_mode else "Coach: Off"
	if _hint_btn:
		_hint_btn.disabled = not Game.is_human_turn() \
			or (Game.net_mode and Game.side_to_move() != _net_color)


func _update_last_move_highlight() -> void:
	if Game.move_history.is_empty():
		_board.clear_last_move()
	else:
		var last: ChessMove = Game.move_history[-1]
		_board.set_last_move(last.from, last.to)


# ----------------------------------------------------------------------------
# Signal reactions
# ----------------------------------------------------------------------------

func _on_turn_changed(_side: int) -> void:
	_update_turn_label()
	_refresh_option_buttons()


const PIECE_POINTS := {
	ChessTypes.Piece.PAWN: 1, ChessTypes.Piece.KNIGHT: 3, ChessTypes.Piece.BISHOP: 3,
	ChessTypes.Piece.ROOK: 5, ChessTypes.Piece.QUEEN: 9,
}


const _START_COUNTS := {
	ChessTypes.Piece.PAWN: 8, ChessTypes.Piece.KNIGHT: 2, ChessTypes.Piece.BISHOP: 2,
	ChessTypes.Piece.ROOK: 2, ChessTypes.Piece.QUEEN: 1,
}
const _PT_LETTERS := {
	ChessTypes.Piece.PAWN: "P", ChessTypes.Piece.KNIGHT: "N", ChessTypes.Piece.BISHOP: "B",
	ChessTypes.Piece.ROOK: "R", ChessTypes.Piece.QUEEN: "Q",
}


## Refresh the right-edge points counter. A side's score is the value of enemy
## material no longer on the board (promotion-safe: computed from live totals);
## the leader's number lights up gold.
func _update_score_label() -> void:
	if _pts_white_total == null:
		return
	var on_board := {ChessTypes.PieceColor.WHITE: {}, ChessTypes.PieceColor.BLACK: {}}
	var material := {ChessTypes.PieceColor.WHITE: 0, ChessTypes.PieceColor.BLACK: 0}
	for f in 8:
		for r in 8:
			var sq := Vector2i(f, r)
			var t: int = Game.board.piece_type_at(sq)
			if not PIECE_POINTS.has(t):
				continue
			var c: int = Game.board.piece_color_at(sq)
			on_board[c][t] = int(on_board[c].get(t, 0)) + 1
			material[c] += PIECE_POINTS[t]

	var lists := {}
	for c in [ChessTypes.PieceColor.WHITE, ChessTypes.PieceColor.BLACK]:
		var parts: Array[String] = []
		for t in _START_COUNTS:
			var fallen: int = maxi(_START_COUNTS[t] - int(on_board[c].get(t, 0)), 0)
			if fallen > 0:
				parts.append(_PT_LETTERS[t] + (str(fallen) if fallen > 1 else ""))
		lists[c] = " ".join(parts)

	var white_pts: int = 39 - material[ChessTypes.PieceColor.BLACK]
	var black_pts: int = 39 - material[ChessTypes.PieceColor.WHITE]
	_pts_white_total.text = str(maxi(white_pts, 0))
	_pts_black_total.text = str(maxi(black_pts, 0))
	# What WHITE has captured is BLACK's fallen material, and vice versa.
	_pts_white_list.text = str(lists[ChessTypes.PieceColor.BLACK])
	_pts_black_list.text = str(lists[ChessTypes.PieceColor.WHITE])
	var gold := Color(1.0, 0.85, 0.42)
	var plain := Color(0.94, 0.91, 0.83)
	_pts_white_total.add_theme_color_override("font_color", gold if white_pts > black_pts else plain)
	_pts_black_total.add_theme_color_override("font_color", gold if black_pts > white_pts else plain)


func _update_turn_label() -> void:
	_update_score_label()
	if _game_over:
		return
	if Game.net_mode:
		if _net_waiting:
			_status_label.text = "Code %s — waiting for opponent…" % _net.room_code
		elif Game.side_to_move() == _net_color:
			_status_label.text = "Your move"
		else:
			_status_label.text = "Opponent is thinking…"
		return
	var who := "White" if Game.side_to_move() == ChessTypes.PieceColor.WHITE else "Black"
	_status_label.text = "%s to move" % who


func _on_check(side_in_check: int) -> void:
	_overlay.pulse_check()
	Audio.play_check()
	Haptics.pulse("error")
	_fx.shake(0.30)
	for sq in _pieces:
		var p: Piece3D = _pieces[sq]
		if p != null and is_instance_valid(p) and p.piece_type == ChessTypes.Piece.KING \
				and p.piece_color == side_in_check:
			_fx.check_ring(p.position)
			break
	var who := "White" if side_in_check == ChessTypes.PieceColor.WHITE else "Black"
	_status_label.text = "%s — Check!" % who


## True when the LOCAL player won (vs AI and online know your side); null
## perspective (local 2P) counts as a win — someone at this screen did it.
func _local_player_won(winner_color: int) -> bool:
	if Game.net_mode:
		return winner_color == _net_color
	if Game.vs_ai:
		return winner_color != Game.ai_color
	return true


## The full curtain call: fanfare or lament, fireworks and confetti for a win,
## the victors' wave, the beaten army kneeling, and a slow celebratory orbit.
func _celebrate(winner_color: int) -> void:
	var won := _local_player_won(winner_color)
	var snd := get_tree().create_timer(0.55)
	snd.timeout.connect(func() -> void:
		if won:
			Audio.play_victory()
		else:
			Audio.play_defeat())
	# The armies take their bows either way.
	var wave_i := 0
	for pc in _pieces.values():
		if not is_instance_valid(pc):
			continue
		var piece := pc as Piece3D
		var t := piece.create_tween()
		t.tween_interval(0.4 + 0.12 * wave_i)
		if piece.piece_color == winner_color:
			t.tween_callback(func() -> void:
				if is_instance_valid(piece):
					piece.play_anim("select")
					var hop := piece.create_tween()
					hop.tween_property(piece, "position:y", 0.22, 0.16) \
						.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
					hop.tween_property(piece, "position:y", 0.0, 0.3) \
						.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BOUNCE))
		else:
			t.tween_callback(func() -> void:
				if is_instance_valid(piece):
					piece.play_anim("brace"))
		wave_i += 1
	if not won:
		return
	# Fireworks + confetti for the local victory (and hot-seat wins).
	for i in 6:
		var ft := get_tree().create_timer(0.5 + 0.55 * i)
		ft.timeout.connect(func() -> void:
			var elem_col: Color = BattleFX.ELEMENT_COLORS.values()[randi() % 6]
			_fx.firework(Vector3(randf_range(-3.2, 3.2), 0.4, randf_range(-3.2, 3.2)), elem_col))
	var ct := get_tree().create_timer(1.2)
	ct.timeout.connect(func() -> void: _fx.confetti(Vector3.ZERO))
	# A slow proud orbit around the field.
	if not Settings.reduced_motion:
		var orb := create_tween()
		orb.tween_method(func(v: float) -> void:
			_orbit_yaw = v
			_apply_camera(),
			_orbit_yaw, _orbit_yaw + TAU * 0.2, 5.0) \
			.set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_SINE)


## Decisive endings celebrate first; the result panel joins once the
## fireworks have had their moment. A rematch/new game cancels the reveal.
func _show_result_later(title: String, msg: String, delay: float = 4.6) -> void:
	get_tree().create_timer(delay).timeout.connect(func() -> void:
		if _game_over:
			_overlay.show_result(title, msg))


func _on_game_over(result: String) -> void:
	_game_over = true
	_clear_selection()
	match result:
		"white":
			_status_label.text = "Checkmate — White wins!"
			_show_result_later("Checkmate", "White wins")
			Audio.play_checkmate()
			_topple_king(ChessTypes.PieceColor.BLACK)
			_celebrate(ChessTypes.PieceColor.WHITE)
		"black":
			_status_label.text = "Checkmate — Black wins!"
			_show_result_later("Checkmate", "Black wins")
			Audio.play_checkmate()
			_topple_king(ChessTypes.PieceColor.WHITE)
			_celebrate(ChessTypes.PieceColor.BLACK)
		"white_time":
			_status_label.text = "Flag falls — White wins on time!"
			_show_result_later("Time!", "White wins on time")
			Audio.play_checkmate()
			_topple_king(ChessTypes.PieceColor.BLACK)
			_celebrate(ChessTypes.PieceColor.WHITE)
		"black_time":
			_status_label.text = "Flag falls — Black wins on time!"
			_show_result_later("Time!", "Black wins on time")
			Audio.play_checkmate()
			_topple_king(ChessTypes.PieceColor.WHITE)
			_celebrate(ChessTypes.PieceColor.BLACK)
		_:
			_status_label.text = "Draw"
			_overlay.show_result("Draw", "It's a stalemate")
			Audio.play_ui()


## Checkmate finisher: the beaten king wobbles, then keels over with a bounce,
## a dust burst and a board shudder. Pure theatre, pure win.
func _topple_king(loser_color: int) -> void:
	if Settings.reduced_motion:
		return
	for sq in _pieces:
		var p: Piece3D = _pieces[sq]
		if p == null or not is_instance_valid(p):
			continue
		if p.piece_type != ChessTypes.Piece.KING or p.piece_color != loser_color:
			continue
		var start_basis := p.basis
		var axis := Vector3(1, 0, 0.35).normalized()
		var t := p.create_tween()
		var tip := func(a: float) -> void:
			if is_instance_valid(p):
				p.basis = Basis(axis, a) * start_basis
		t.tween_method(tip, 0.0, deg_to_rad(96.0), 0.9) \
			.set_delay(0.3).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BOUNCE)
		var thud := func() -> void:
			if is_instance_valid(p):
				_fx.dust_puff(p.position, 1.5)
				_fx.soul_wisp(p.position)
			_fx.shake(0.45)
			Haptics.pulse("impact")
		t.parallel().tween_callback(thud).set_delay(0.62)
		return


func _check_initial_over() -> void:
	var st := Game.status()
	if st == "checkmate":
		var stm := Game.side_to_move()
		_on_game_over("black" if stm == ChessTypes.PieceColor.WHITE else "white")
	elif st == "stalemate" or st == "draw":
		_on_game_over("draw")
