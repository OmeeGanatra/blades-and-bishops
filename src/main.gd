extends Node3D
## Main — the view/controller that turns Game logic into a playable 3D scene.
##
## Responsibilities:
##   * Build the camera, lighting, environment, board and a minimal HUD in code.
##   * Spawn a Piece3D for every piece and keep a square -> Piece3D map in sync.
##   * Translate taps/clicks into logical squares and drive selection + moves.
##   * Sequence a move: play the capture "battle" animation, glide the piece,
##     then commit to Game. Ask the AI for its reply when it's the AI's turn.
##
## All game rules live in the Game autoload; all fight choreography lives in
## BattleAnimator. This file is the glue between them.

const INVALID := Vector2i(-1, -1)
const GLIDE_TIME := 0.28

var _board: Board3D
var _battle: BattleAnimator
var _camera: Camera3D
var _status_label: Label

# Logical square -> Piece3D node.
var _pieces: Dictionary = {}

# Selection / input state.
var _selected: Vector2i = INVALID
var _legal_targets: Array[ChessMove] = []
var _busy: bool = false      # true while an animation/AI turn is running
var _game_over: bool = false


func _ready() -> void:
	_build_environment()
	_build_board()
	_build_hud()

	# React to logic events for the HUD.
	Game.turn_changed.connect(_on_turn_changed)
	Game.check.connect(_on_check)
	Game.game_over.connect(_on_game_over)

	_spawn_all_pieces()
	_on_turn_changed(Game.side_to_move())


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
	sun.shadow_enabled = true
	add_child(sun)

	_camera = Camera3D.new()
	_camera.fov = 48
	# KEEP_WIDTH so the full 8-wide board fits horizontally on tall phone screens
	# (portrait viewports clip width under the default KEEP_HEIGHT). Framing
	# verified to fit all board corners + tall pieces at 1080x1920.
	_camera.keep_aspect = Camera3D.KEEP_WIDTH
	add_child(_camera)
	# Position + look_at AFTER entering the tree so global_transform is valid.
	_camera.position = Vector3(0, 11.0, 9.0)
	_camera.look_at(Vector3.ZERO, Vector3.UP)


func _build_board() -> void:
	_board = Board3D.new()
	_board.name = "Board3D"
	add_child(_board)

	_battle = BattleAnimator.new()
	_battle.name = "BattleAnimator"
	add_child(_battle)


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)

	var panel := MarginContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	panel.add_theme_constant_override("margin_left", 24)
	panel.add_theme_constant_override("margin_right", 24)
	panel.add_theme_constant_override("margin_top", 48)
	# Let taps fall through empty HUD area to the board; only the Button captures.
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(panel)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(row)

	_status_label = Label.new()
	_status_label.add_theme_font_size_override("font_size", 40)
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_status_label)

	var new_game := Button.new()
	new_game.text = "New Game"
	new_game.add_theme_font_size_override("font_size", 32)
	new_game.pressed.connect(_on_new_game_pressed)
	row.add_child(new_game)


# ----------------------------------------------------------------------------
# Piece spawning / bookkeeping
# ----------------------------------------------------------------------------

func _spawn_all_pieces() -> void:
	for c in _pieces.values():
		c.queue_free()
	_pieces.clear()

	for file in range(8):
		for rank in range(8):
			var sq := Vector2i(file, rank)
			var col := Game.board.piece_color_at(sq)
			if col == -1:
				continue
			var type := Game.board.piece_type_at(sq)
			_spawn_piece(col, type, sq)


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
	if _busy or _game_over:
		return

	var screen_pos := Vector2.INF
	if event is InputEventScreenTouch and event.pressed:
		screen_pos = event.position
	elif event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		screen_pos = event.position
	if screen_pos == Vector2.INF:
		return

	var sq := _pick_square(screen_pos)
	if sq != INVALID:
		_handle_tap(sq)


## Intersect the camera ray with the board plane (y = 0) and map to a square.
func _pick_square(screen_pos: Vector2) -> Vector2i:
	var origin := _camera.project_ray_origin(screen_pos)
	var dir := _camera.project_ray_normal(screen_pos)
	if absf(dir.y) < 0.0001:
		return INVALID
	var t := -origin.y / dir.y
	if t < 0:
		return INVALID
	var hit := origin + dir * t
	return _board.world_to_board(hit)


# ----------------------------------------------------------------------------
# Selection + move flow
# ----------------------------------------------------------------------------

func _handle_tap(sq: Vector2i) -> void:
	if not Game.is_human_turn():
		return

	if _selected == INVALID:
		_try_select(sq)
		return

	# A piece is already selected.
	var move := _find_move_to(sq)
	if move != null:
		_board.clear_highlights()
		_selected = INVALID
		_legal_targets = []
		await _run_turn(move)
	elif sq == _selected:
		_clear_selection()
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
	var target_squares: Array[Vector2i] = []
	for m in _legal_targets:
		if not target_squares.has(m.to):
			target_squares.append(m.to)
	_board.show_selection(sq, target_squares)


func _clear_selection() -> void:
	_selected = INVALID
	_legal_targets = []
	_board.clear_highlights()


## Find a legal move from the current selection to `sq`. Defaults promotions to
## a queen (a promotion picker UI comes later — see docs/ROADMAP.md).
func _find_move_to(sq: Vector2i) -> ChessMove:
	var fallback: ChessMove = null
	for m in _legal_targets:
		if m.to == sq:
			if m.promotion == ChessTypes.Piece.QUEEN:
				return m
			if m.promotion == -1:
				return m
			fallback = m
	return fallback


## Run a full turn: the given move, then (if applicable) the AI's reply.
func _run_turn(move: ChessMove) -> void:
	_busy = true
	await _perform_move(move)

	if not _game_over and Game.vs_ai and Game.side_to_move() == Game.ai_color:
		await get_tree().create_timer(0.25).timeout
		var ai_move := Game.request_ai_move()
		if ai_move != null:
			await _perform_move(ai_move)

	_busy = false


## Animate + commit a single move, keeping the 3D piece map in sync with logic.
func _perform_move(move: ChessMove) -> void:
	var mover: Piece3D = _pieces.get(move.from)
	var captured: Piece3D = null
	if move.is_capture:
		captured = _pieces.get(move.captured_square)

	# Capture => play the battle, then remove the loser.
	if captured != null and mover != null:
		await _battle.play_capture(mover, captured, mover.piece_type, captured.piece_type)
		_pieces.erase(move.captured_square)
		captured.queue_free()

	if mover != null:
		await _glide(mover, _board.board_to_world(move.to))

	# Update the square -> piece map.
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

	# Commit to the authoritative game state (emits turn_changed / check / game_over).
	Game.apply(move)


## Slide the two involved rooks when the king castles.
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
	var tween := create_tween()
	tween.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	# A little hop so pieces feel weighty rather than sliding on ice.
	tween.tween_property(piece, "position", to_pos + Vector3(0, 0.35, 0), GLIDE_TIME * 0.5)
	tween.tween_property(piece, "position", to_pos, GLIDE_TIME * 0.5)
	await tween.finished


# ----------------------------------------------------------------------------
# HUD / signal reactions
# ----------------------------------------------------------------------------

func _on_turn_changed(side_to_move: int) -> void:
	if _game_over:
		return
	var who := "White" if side_to_move == ChessTypes.PieceColor.WHITE else "Black"
	_status_label.text = "%s to move" % who


func _on_check(side_in_check: int) -> void:
	var who := "White" if side_in_check == ChessTypes.PieceColor.WHITE else "Black"
	_status_label.text = "%s to move — Check!" % who


func _on_game_over(result: String) -> void:
	_game_over = true
	_clear_selection()
	match result:
		"white":
			_status_label.text = "Checkmate — White wins!"
		"black":
			_status_label.text = "Checkmate — Black wins!"
		_:
			_status_label.text = "Draw"


func _on_new_game_pressed() -> void:
	_busy = false
	_game_over = false
	_clear_selection()
	Game.start_new_game()
	_spawn_all_pieces()
	_on_turn_changed(Game.side_to_move())
