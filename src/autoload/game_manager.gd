extends Node
## GameManager — the single source of truth for game logic.
##
## Registered as the autoload singleton "Game" (see project.godot). It owns the
## ChessBoard, drives the AI, and emits informational signals that the view layer
## (src/main.gd) and any HUD listen to. It deliberately knows NOTHING about 3D,
## meshes or animation — that separation keeps the rules engine testable and lets
## us swap the presentation later without touching game logic.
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
var difficulty: int = 2 # 0..3 -> search depth in ChessAI

# --- State ---
var board: ChessBoard
var ai: ChessAI = ChessAI.new()
var move_history: Array[ChessMove] = []


func _ready() -> void:
	# Start a game immediately so the scene has something to render on launch.
	start_new_game()


func start_new_game() -> void:
	board = ChessBoard.new_standard()
	move_history.clear()
	turn_changed.emit(board.side_to_move())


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


## Ask the engine for the AI's choice in the current position (may be null).
func request_ai_move() -> ChessMove:
	return ai.choose_move(board, difficulty)


## Commit a move to the game state and broadcast what happened.
## The view layer is expected to have already validated the move came from
## legal_moves_* and to have played any capture animation before calling this.
func apply(move: ChessMove) -> void:
	# Read the captured piece BEFORE mutating the board.
	if move.is_capture:
		var csq: Vector2i = move.captured_square
		piece_captured.emit(csq, board.piece_color_at(csq), board.piece_type_at(csq))

	board.make_move(move)
	move_history.append(move)
	move_made.emit(move)

	var stm: int = board.side_to_move()
	turn_changed.emit(stm)

	var status: String = board.status()
	match status:
		"checkmate":
			# The side to move has been mated; the other side wins.
			var winner: String = "black" if stm == ChessTypes.PieceColor.WHITE else "white"
			game_over.emit(winner)
		"stalemate", "draw":
			game_over.emit("draw")
		_:
			if board.is_in_check(stm):
				check.emit(stm)
