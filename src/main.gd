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
var _camera: Camera3D
var _picker: PromotionPicker
var _overlay: GameOverlay

# HUD.
var _status_label: Label
var _undo_btn: Button
var _mode_btn: Button
var _diff_btn: Button
var _speed_btn: Button
var _settings_btn: Button
var _cam_home: Vector3
var _cam_dollied: bool = false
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


func _ready() -> void:
	get_window().theme = UiTheme.build()

	_build_environment()
	_build_board()
	_build_ui_overlays()
	_build_hud()

	Game.turn_changed.connect(_on_turn_changed)
	Game.check.connect(_on_check)
	Game.game_over.connect(_on_game_over)
	_overlay.rematch_requested.connect(_new_game)
	Settings.changed.connect(_on_settings_changed)

	_spawn_all_pieces()
	_update_last_move_highlight()
	_update_turn_label()
	_refresh_option_buttons()
	_apply_battle_speed()
	_on_settings_changed()
	Audio.start_music()

	# The Game autoload may have resumed a finished or AI-to-move game.
	await get_tree().process_frame
	_check_initial_over()
	if not _game_over:
		_busy = true
		await _maybe_ai_turn()
		_busy = false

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

func _build_environment() -> void:
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.4
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-55), deg_to_rad(-40), 0)
	sun.light_energy = 1.1
	sun.light_color = Color(1.0, 0.97, 0.90) # warm key
	sun.shadow_enabled = true
	add_child(sun)

	# Cool fill from the opposite side so the far face of pieces isn't crushed.
	var fill := DirectionalLight3D.new()
	fill.rotation = Vector3(deg_to_rad(-24), deg_to_rad(140), 0)
	fill.light_energy = 0.35
	fill.light_color = Color(0.82, 0.88, 1.0)
	add_child(fill)

	_camera = Camera3D.new()
	_camera.fov = 48
	# KEEP_WIDTH so the full 8-wide board fits horizontally on tall phone screens
	# (portrait viewports clip width under the default KEEP_HEIGHT).
	_camera.keep_aspect = Camera3D.KEEP_WIDTH
	add_child(_camera)
	_camera.position = Vector3(0, 11.0, 9.0)
	_camera.look_at(Vector3.ZERO, Vector3.UP)
	_cam_home = _camera.position


func _build_board() -> void:
	_board = Board3D.new()
	_board.name = "Board3D"
	add_child(_board)

	_battle = BattleAnimator.new()
	_battle.name = "BattleAnimator"
	add_child(_battle)
	_battle.battle_focus.connect(_on_battle_focus)
	_battle.battle_impact.connect(_on_battle_impact)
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

	# Top: whose-turn / status.
	var top := MarginContainer.new()
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top.add_theme_constant_override("margin_top", 48)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(top)

	_status_label = Label.new()
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.add_theme_font_size_override("font_size", 44)
	_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(_status_label)

	# Bottom: controls (thumb-friendly), two rows.
	var bottom := MarginContainer.new()
	bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	# Grow UPWARD from the bottom anchor, otherwise the rows expand off-screen.
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bottom.add_theme_constant_override("margin_bottom", 44)
	bottom.add_theme_constant_override("margin_left", 20)
	bottom.add_theme_constant_override("margin_right", 20)
	layer.add_child(bottom)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	bottom.add_child(col)

	# Row 1: actions + coaching.
	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 12)
	row1.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(row1)

	var new_btn := _make_hud_button("New")
	new_btn.pressed.connect(_new_game)
	row1.add_child(new_btn)

	_undo_btn = _make_hud_button("Undo")
	_undo_btn.pressed.connect(_on_undo_pressed)
	row1.add_child(_undo_btn)

	_hint_btn = _make_hud_button("Hint")
	_hint_btn.pressed.connect(_on_hint_pressed)
	row1.add_child(_hint_btn)

	_coach_btn = _make_hud_button("Coach")
	_coach_btn.pressed.connect(_on_coach_pressed)
	row1.add_child(_coach_btn)

	_settings_btn = _make_hud_button("Settings")
	_settings_btn.pressed.connect(_on_settings_pressed)
	row1.add_child(_settings_btn)

	# Row 2: opponent settings.
	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 12)
	row2.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(row2)

	_mode_btn = _make_hud_button("vs AI")
	_mode_btn.pressed.connect(_on_mode_pressed)
	row2.add_child(_mode_btn)

	_diff_btn = _make_hud_button("Lvl")
	_diff_btn.pressed.connect(_on_difficulty_pressed)
	row2.add_child(_diff_btn)

	_speed_btn = _make_hud_button("Speed: Full")
	_speed_btn.pressed.connect(_on_speed_pressed)
	row2.add_child(_speed_btn)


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

	if event is InputEventScreenTouch:
		if event.pressed:
			_on_press(event.position)
		else:
			_on_release(event.position)
	elif event is InputEventScreenDrag:
		_on_motion(event.position)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_on_press(event.position)
		else:
			_on_release(event.position)
	elif event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_LEFT):
		_on_motion(event.position)


func _on_press(pos: Vector2) -> void:
	if not Game.is_human_turn():
		_press_active = false
		return
	_press_active = true
	_press_pos = pos
	_press_sq = _pick_square(pos)
	_maybe_drag = null
	if _press_sq != INVALID and Game.board.piece_color_at(_press_sq) == Game.side_to_move():
		_maybe_drag = _pieces.get(_press_sq)


func _on_motion(pos: Vector2) -> void:
	if not _press_active:
		return
	if _dragging:
		_update_drag(pos)
	elif _maybe_drag != null and pos.distance_to(_press_pos) > DRAG_THRESHOLD:
		_begin_drag()
		_update_drag(pos)


func _on_release(pos: Vector2) -> void:
	if not _press_active:
		return
	_press_active = false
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
		await _run_turn(move)
	elif Game.board.piece_color_at(sq) == Game.side_to_move():
		_try_select(sq)
	else:
		_clear_selection()


func _try_select(sq: Vector2i) -> void:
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
	Audio.play_select()
	Haptics.pulse("select")


func _clear_selection() -> void:
	_selected = INVALID
	_legal_targets = []
	_board.clear_highlights()


# ----------------------------------------------------------------------------
# Drag flow
# ----------------------------------------------------------------------------

func _begin_drag() -> void:
	_clear_selection()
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
# Turn sequencing
# ----------------------------------------------------------------------------

func _run_turn(move: ChessMove) -> void:
	_busy = true
	var fen_before := Game.board.to_fen()
	await _perform_move(move)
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

	if captured != null and mover != null:
		await _battle.play_capture(mover, captured, mover.piece_type, captured.piece_type)
		_pieces.erase(move.captured_square)
		captured.queue_free()
		await _restore_camera()
	elif mover != null:
		# Quiet (non-capture) move: the capture case gets its own sound/haptic
		# timed to the battle's impact frame instead (see _on_battle_impact).
		Audio.play_move()
		Haptics.pulse("move")

	if mover != null:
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
		mover.promote_to(move.promotion)

	Game.apply(move)
	_board.set_last_move(move.from, move.to)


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


func _glide(piece: Piece3D, to_pos: Vector3) -> void:
	if not is_instance_valid(piece):
		return
	piece.play_anim("move")
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(piece, "position", to_pos + Vector3(0, 0.35, 0), GLIDE_TIME * 0.5)
	tween.tween_property(piece, "position", to_pos, GLIDE_TIME * 0.5)
	await tween.finished
	if is_instance_valid(piece):
		piece.play_anim("idle")


# ----------------------------------------------------------------------------
# AI (threaded so the UI never freezes)
# ----------------------------------------------------------------------------

func _ai_choose() -> ChessMove:
	var holder: Array = [null]
	var thread := Thread.new()
	thread.start(_ai_worker.bind(Game.board, Game.ai, _ai_budget(), holder))
	while thread.is_alive():
		await get_tree().process_frame
	thread.wait_to_finish()
	return holder[0]


func _ai_worker(brd: ChessBoard, ai: ChessAI, budget: int, holder: Array) -> void:
	holder[0] = ai.choose_move_timed(brd, budget)


func _ai_budget() -> int:
	match Game.difficulty:
		0: return 150
		1: return 400
		2: return 900
		3: return 1800
	return 900


# ----------------------------------------------------------------------------
# HUD actions
# ----------------------------------------------------------------------------

func _new_game() -> void:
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


func _on_mode_pressed() -> void:
	if _busy:
		return
	Audio.play_ui()
	Haptics.pulse("ui")
	Game.vs_ai = not Game.vs_ai
	Game.save_now()
	_refresh_option_buttons()
	if not _game_over:
		_busy = true
		await _maybe_ai_turn()
		_busy = false


func _on_difficulty_pressed() -> void:
	Audio.play_ui()
	Haptics.pulse("ui")
	Game.difficulty = (Game.difficulty + 1) % 4
	Game.save_now()
	_refresh_option_buttons()


func _on_speed_pressed() -> void:
	Audio.play_ui()
	Haptics.pulse("ui")
	Game.battle_speed = (Game.battle_speed + 1) % 3
	Game.save_now()
	_apply_battle_speed()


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
	if _speed_btn:
		_speed_btn.text = ["Speed: Full", "Speed: Fast", "Speed: Inst"][clampi(Game.battle_speed, 0, 2)]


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
	if Settings.reduced_motion:
		return # accessibility: no camera movement; _cam_dollied stays false
	# Gentle, bounded dolly toward the duel so captures feel cinematic without
	# ever risking a broken frame. Restored by _restore_camera() afterwards.
	_cam_dollied = true
	var framed: Vector3 = midpoint + Vector3(0, 4.6, 4.2)
	var target: Vector3 = _cam_home.lerp(framed, 0.33)
	var tw := create_tween()
	tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(_camera, "position", target, 0.35)


func _restore_camera() -> void:
	if not _cam_dollied:
		return
	_cam_dollied = false
	var tw := create_tween()
	tw.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tw.tween_property(_camera, "position", _cam_home, 0.35)
	await tw.finished


func _on_battle_impact(_impact_position: Vector3, _attacker_type: int) -> void:
	Haptics.pulse("impact")
	Audio.play_capture()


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
	if _mode_btn:
		_mode_btn.text = "vs AI" if Game.vs_ai else "2P"
	if _diff_btn:
		_diff_btn.text = "Lvl %d" % (Game.difficulty + 1)
		_diff_btn.disabled = not Game.vs_ai
	if _undo_btn:
		_undo_btn.disabled = not Game.can_undo()
	if _coach_btn:
		_coach_btn.text = "Coach: On" if Game.coach_mode else "Coach: Off"
	if _hint_btn:
		_hint_btn.disabled = not Game.is_human_turn()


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


func _update_turn_label() -> void:
	if _game_over:
		return
	var who := "White" if Game.side_to_move() == ChessTypes.PieceColor.WHITE else "Black"
	_status_label.text = "%s to move" % who


func _on_check(side_in_check: int) -> void:
	_overlay.pulse_check()
	Audio.play_check()
	Haptics.pulse("error")
	var who := "White" if side_in_check == ChessTypes.PieceColor.WHITE else "Black"
	_status_label.text = "%s — Check!" % who


func _on_game_over(result: String) -> void:
	_game_over = true
	_clear_selection()
	match result:
		"white":
			_status_label.text = "Checkmate — White wins!"
			_overlay.show_result("Checkmate", "White wins")
			Audio.play_checkmate()
		"black":
			_status_label.text = "Checkmate — Black wins!"
			_overlay.show_result("Checkmate", "Black wins")
			Audio.play_checkmate()
		_:
			_status_label.text = "Draw"
			_overlay.show_result("Draw", "It's a stalemate")
			Audio.play_ui()


func _check_initial_over() -> void:
	var st := Game.status()
	if st == "checkmate":
		var stm := Game.side_to_move()
		_on_game_over("black" if stm == ChessTypes.PieceColor.WHITE else "white")
	elif st == "stalemate" or st == "draw":
		_on_game_over("draw")
