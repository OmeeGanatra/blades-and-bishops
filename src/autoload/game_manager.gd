extends Node
## GameManager — the single source of truth for game logic.
##
## Registered as the autoload singleton "Game" (see project.godot). It owns the
## ChessBoard, drives the AI, persists/restores the game, and emits informational
## signals that the view layer (src/main.gd) and HUD listen to. It knows NOTHING
## about 3D, meshes or animation — that separation keeps the rules engine testable
## and lets us swap the presentation later without touching game logic.
class_name GameManager

# --- Signals (contract shared with the whole codebase) ---
signal move_made(move: ChessMove)
signal piece_captured(at_square: Vector2i, piece_color: int, piece_type: int)
signal turn_changed(side_to_move: int)
signal check(side_in_check: int)
signal game_over(result: String) # "white" | "black" | "draw"

# --- Configuration ---
var vs_ai: bool = true
var ai_color: int = ChessTypes.PieceColor.BLACK
var difficulty: int = 3 # 0..3 -> time/depth caps in ChessAI; 3 == hardest
var battle_speed: int = 0 # 0 = Full, 1 = Fast, 2 = Instant (capture animations)
var coach_mode: bool = false # when on, the AI reviews each of your moves
var net_mode: bool = false # online duel in progress: no autosave, no AI, no undo
## Minutes per side: 0 = casual (no clocks), else 1 (bullet), 3 (blitz), 10 (rapid).
## Applied to the clocks on the next new game; main.gd owns the ticking.
var time_control: int = 0
var clock_ms: Dictionary = {ChessTypes.PieceColor.WHITE: 0, ChessTypes.PieceColor.BLACK: 0}

# --- State ---
var board: ChessBoard
var ai: ChessAI = ChessAI.new()
var move_history: Array[ChessMove] = []


func _ready() -> void:
	# Resume the last game if one was saved; otherwise start fresh.
	var state: Dictionary = SaveGame.load_state()
	var history: PackedStringArray = state.get("history", PackedStringArray())
	if not state.is_empty() and history.size() > 0:
		load_from_uci(history, state.get("meta", {}))
	else:
		start_new_game()


func start_new_game() -> void:
	board = ChessBoard.new_standard()
	move_history.clear()
	reset_clocks()
	_autosave()
	turn_changed.emit(board.side_to_move())


func reset_clocks() -> void:
	var ms := time_control * 60 * 1000
	clock_ms[ChessTypes.PieceColor.WHITE] = ms
	clock_ms[ChessTypes.PieceColor.BLACK] = ms


## A flag fell: `loser` ran out of time; the opponent wins on time.
func flag_fell(loser: int) -> void:
	var winner_white := loser == ChessTypes.PieceColor.BLACK
	game_over.emit("white_time" if winner_white else "black_time")


func side_to_move() -> int:
	return board.side_to_move()


## Every currently-legal move for whichever side is to move.
func legal_moves() -> Array[ChessMove]:
	return board.generate_legal_moves()


## Legal moves originating from a specific square (for highlighting).
func legal_moves_from(sq: Vector2i) -> Array[ChessMove]:
	var out: Array[ChessMove] = []
	for m in board.generate_legal_moves():
		if m.from == sq:
			out.append(m)
	return out


## True if it is currently a human player's turn to move.
func is_human_turn() -> bool:
	if not vs_ai:
		return true
	return board.side_to_move() != ai_color


## Blocking AI pick (kept for tests/back-compat). Prefer the threaded path in the
## view layer, which calls ai.choose_move_timed off the main thread.
func request_ai_move() -> ChessMove:
	return ai.choose_move(board, difficulty)


## Commit a move to the game state and broadcast what happened. The view layer is
## expected to have validated the move (from legal_moves_*) and played any capture
## animation before calling this.
func apply(move: ChessMove) -> void:
	# Read the captured piece BEFORE mutating the board.
	if move.is_capture:
		var csq: Vector2i = move.captured_square
		piece_captured.emit(csq, board.piece_color_at(csq), board.piece_type_at(csq))

	board.make_move(move)
	move_history.append(move)
	_autosave()
	move_made.emit(move)

	var stm: int = board.side_to_move()
	turn_changed.emit(stm)

	var status: String = board.status()
	match status:
		"checkmate":
			var winner: String = "black" if stm == ChessTypes.PieceColor.WHITE else "white"
			game_over.emit(winner)
		"stalemate", "draw":
			game_over.emit("draw")
		_:
			if board.is_in_check(stm):
				check.emit(stm)


## Current game status string ("ongoing"/"checkmate"/"stalemate"/"draw").
func status() -> String:
	return board.status()


# ----------------------------------------------------------------------------
# Undo
# ----------------------------------------------------------------------------

func can_undo() -> bool:
	return not move_history.is_empty() and not net_mode


## Undo the last move. Against the AI this reverts a full round (the AI's reply
## and the player's move) so control returns to the human at their prior choice.
func undo() -> bool:
	if move_history.is_empty():
		return false
	_undo_ply()
	if vs_ai and not move_history.is_empty() and board.side_to_move() == ai_color:
		_undo_ply()
	_autosave()
	turn_changed.emit(board.side_to_move())
	return true


func _undo_ply() -> void:
	if move_history.is_empty():
		return
	board._unmake_move()
	move_history.pop_back()


# ----------------------------------------------------------------------------
# Persistence (save / resume)
# ----------------------------------------------------------------------------

func history_uci() -> PackedStringArray:
	var out := PackedStringArray()
	for m in move_history:
		out.append(m.to_uci())
	return out


## Force a save of the current game (call after changing options).
func save_now() -> void:
	_autosave()


func _autosave() -> void:
	# Online games are never persisted locally — the room is the truth, and a
	# half-synced snapshot must not clobber the player's offline save.
	if board == null or net_mode:
		return
	SaveGame.save(history_uci(), _meta())


func _meta() -> Dictionary:
	return {
		"vs_ai": vs_ai,
		"difficulty": difficulty,
		"ai_color": ai_color,
		"battle_speed": battle_speed,
		"coach_mode": coach_mode,
		"time_control": time_control,
		"clock_w": clock_ms[ChessTypes.PieceColor.WHITE],
		"clock_b": clock_ms[ChessTypes.PieceColor.BLACK],
		"fen": board.to_fen() if board else "",
	}


## Rebuild a game by replaying a UCI move list from the standard start position.
## Each UCI string is matched to a legal move so full flags (capture/castle/
## en passant/promotion) are recovered, which also repopulates the undo stack.
func load_from_uci(history: PackedStringArray, meta: Dictionary) -> void:
	board = ChessBoard.new_standard()
	move_history.clear()
	for uci in history:
		var mv: ChessMove = _match_uci(uci)
		if mv == null:
			break # corrupt/illegal entry — stop and keep what replayed cleanly
		board.make_move(mv)
		move_history.append(mv)

	vs_ai = bool(meta.get("vs_ai", vs_ai))
	difficulty = int(meta.get("difficulty", difficulty))
	ai_color = int(meta.get("ai_color", ai_color))
	battle_speed = int(meta.get("battle_speed", battle_speed))
	coach_mode = bool(meta.get("coach_mode", coach_mode))
	time_control = int(meta.get("time_control", time_control))
	clock_ms[ChessTypes.PieceColor.WHITE] = int(meta.get("clock_w", time_control * 60000))
	clock_ms[ChessTypes.PieceColor.BLACK] = int(meta.get("clock_b", time_control * 60000))
	turn_changed.emit(board.side_to_move())


func _match_uci(uci: String) -> ChessMove:
	if uci.length() < 4:
		return null
	var from := _sq_from_str(uci.substr(0, 2))
	var to := _sq_from_str(uci.substr(2, 2))
	var promo := -1
	if uci.length() >= 5:
		match uci.substr(4, 1):
			"q": promo = ChessTypes.Piece.QUEEN
			"r": promo = ChessTypes.Piece.ROOK
			"b": promo = ChessTypes.Piece.BISHOP
			"n": promo = ChessTypes.Piece.KNIGHT
	for m in board.generate_legal_moves():
		if m.from == from and m.to == to and m.promotion == promo:
			return m
	return null


func _sq_from_str(s: String) -> Vector2i:
	var f := s.unicode_at(0) - "a".unicode_at(0)
	var r := s.unicode_at(1) - "1".unicode_at(0)
	return Vector2i(f, r)
