class_name LocalEngineAnalyzer
extends RefCounted

## Self-contained, offline position analyzer.
##
## Implements the ANALYZER INTERFACE (duck-typed):
##   analyze(board: ChessBoard, budget_ms: int) -> Dictionary
##       { "best_move": ChessMove|null, "score": int, "line": Array }
##   is_available() -> bool
##
## The score is in centipawns from the SIDE-TO-MOVE perspective: positive means
## the position favours whoever is to move. Search is negamax with alpha-beta
## pruning and iterative deepening, time-bounded by `budget_ms` measured with
## Time.get_ticks_msec().
##
## THREAD-SAFETY: this class only mutates the ChessBoard passed into analyze()
## via balanced make_move()/_unmake_move() pairs, plus its own local variables.
## It keeps no board-derived state between calls, so an instance may be driven
## from a background Thread as long as no other thread touches the same board.

# Material values in centipawns (king omitted from material; handled via mate).
const _VALUE := {
	ChessTypes.Piece.PAWN: 100,
	ChessTypes.Piece.KNIGHT: 320,
	ChessTypes.Piece.BISHOP: 330,
	ChessTypes.Piece.ROOK: 500,
	ChessTypes.Piece.QUEEN: 900,
	ChessTypes.Piece.KING: 0,
}

# Mate score is large but finite; we offset by ply so shorter mates score higher.
const _MATE: int = 1_000_000
const _INF: int = 2_000_000

const _MAX_DEPTH: int = 64

# --- Light piece-square tables (from White's point of view, a1 = index 0). ---
# Values are small nudges (centipawns) encouraging central control / development.
# Indexed by rank*8 + file, rank 0 == White's first rank.
const _PST_PAWN: Array = [
	 0,  0,  0,  0,  0,  0,  0,  0,
	 5, 10, 10,-20,-20, 10, 10,  5,
	 5, -5,-10,  0,  0,-10, -5,  5,
	 0,  0,  0, 20, 20,  0,  0,  0,
	 5,  5, 10, 25, 25, 10,  5,  5,
	10, 10, 20, 30, 30, 20, 10, 10,
	50, 50, 50, 50, 50, 50, 50, 50,
	 0,  0,  0,  0,  0,  0,  0,  0,
]
const _PST_KNIGHT: Array = [
	-50,-40,-30,-30,-30,-30,-40,-50,
	-40,-20,  0,  5,  5,  0,-20,-40,
	-30,  5, 10, 15, 15, 10,  5,-30,
	-30,  0, 15, 20, 20, 15,  0,-30,
	-30,  5, 15, 20, 20, 15,  5,-30,
	-30,  0, 10, 15, 15, 10,  0,-30,
	-40,-20,  0,  0,  0,  0,-20,-40,
	-50,-40,-30,-30,-30,-30,-40,-50,
]
const _PST_BISHOP: Array = [
	-20,-10,-10,-10,-10,-10,-10,-20,
	-10,  5,  0,  0,  0,  0,  5,-10,
	-10, 10, 10, 10, 10, 10, 10,-10,
	-10,  0, 10, 10, 10, 10,  0,-10,
	-10,  5,  5, 10, 10,  5,  5,-10,
	-10,  0,  5, 10, 10,  5,  0,-10,
	-10,  0,  0,  0,  0,  0,  0,-10,
	-20,-10,-10,-10,-10,-10,-10,-20,
]
const _PST_ROOK: Array = [
	 0,  0,  0,  5,  5,  0,  0,  0,
	-5,  0,  0,  0,  0,  0,  0, -5,
	-5,  0,  0,  0,  0,  0,  0, -5,
	-5,  0,  0,  0,  0,  0,  0, -5,
	-5,  0,  0,  0,  0,  0,  0, -5,
	-5,  0,  0,  0,  0,  0,  0, -5,
	 5, 10, 10, 10, 10, 10, 10,  5,
	 0,  0,  0,  0,  0,  0,  0,  0,
]
const _PST_QUEEN: Array = [
	-20,-10,-10, -5, -5,-10,-10,-20,
	-10,  0,  5,  0,  0,  0,  0,-10,
	-10,  5,  5,  5,  5,  5,  0,-10,
	  0,  0,  5,  5,  5,  5,  0, -5,
	 -5,  0,  5,  5,  5,  5,  0, -5,
	-10,  0,  5,  5,  5,  5,  0,-10,
	-10,  0,  0,  0,  0,  0,  0,-10,
	-20,-10,-10, -5, -5,-10,-10,-20,
]
const _PST_KING: Array = [
	 20, 30, 10,  0,  0, 10, 30, 20,
	 20, 20,  0,  0,  0,  0, 20, 20,
	-10,-20,-20,-20,-20,-20,-20,-10,
	-20,-30,-30,-40,-40,-30,-30,-20,
	-30,-40,-40,-50,-50,-40,-40,-30,
	-30,-40,-40,-50,-50,-40,-40,-30,
	-30,-40,-40,-50,-50,-40,-40,-30,
	-30,-40,-40,-50,-50,-40,-40,-30,
]

# Deadline in ticks (msec); set per analyze() call. -1 means "not searching".
var _deadline_ms: int = -1
var _aborted: bool = false


func is_available() -> bool:
	return true


## Analyze `board` for up to `budget_ms` milliseconds.
## Returns { best_move, score, line } — score in centipawns, side-to-move POV.
func analyze(board: ChessBoard, budget_ms: int) -> Dictionary:
	var legal := board.generate_legal_moves()
	if legal.is_empty():
		# No legal moves: checkmate (bad for side to move) or stalemate (draw).
		var score := -_MATE if board.is_in_check(board.side_to_move()) else 0
		return {"best_move": null, "score": score, "line": []}

	var safe_budget: int = max(1, budget_ms)
	_deadline_ms = Time.get_ticks_msec() + safe_budget
	_aborted = false

	# Iterative deepening: keep the best result from the last fully-searched depth.
	var best_move: ChessMove = legal[0]
	var best_score: int = -_INF
	var best_line: Array = [best_move]

	var depth := 1
	while depth <= _MAX_DEPTH:
		var line: Array = []
		var score := _search_root(board, depth, legal, line)
		if _aborted:
			# This depth was incomplete; discard partial result, keep prior depth.
			break
		best_score = score
		if not line.is_empty():
			best_move = line[0]
			best_line = line
		# A forced mate was found: no need to search deeper.
		if absi(best_score) >= _MATE - _MAX_DEPTH:
			break
		if _time_up():
			break
		depth += 1

	return {"best_move": best_move, "score": best_score, "line": best_line}


# --- search -------------------------------------------------------------------

## Root search: orders `legal` (best-from-previous-iteration would go here in a
## fuller engine; we simply keep given order plus capture-first) and returns the
## best score, writing the principal variation into `out_line`.
func _search_root(board: ChessBoard, depth: int, legal: Array, out_line: Array) -> int:
	var alpha := -_INF
	var beta := _INF
	var best_move: ChessMove = null
	var best_child_line: Array = []

	var ordered := _order_moves(board, legal)
	for m in ordered:
		board.make_move(m)
		var child_line: Array = []
		var score := -_negamax(board, depth - 1, -beta, -alpha, child_line)
		board._unmake_move()

		if _aborted:
			return alpha

		if score > alpha:
			alpha = score
			best_move = m
			best_child_line = child_line

	if best_move != null:
		out_line.append(best_move)
		out_line.append_array(best_child_line)
	return alpha


func _negamax(board: ChessBoard, depth: int, alpha: int, beta: int, out_line: Array) -> int:
	# Cheap periodic time check.
	if _time_up():
		_aborted = true
		return 0

	if depth <= 0:
		return _quiescence(board, alpha, beta)

	var legal := board.generate_legal_moves()
	if legal.is_empty():
		if board.is_in_check(board.side_to_move()):
			# Prefer faster mates: subtract remaining depth so deeper = worse.
			return -_MATE + (_MAX_DEPTH - depth)
		return 0  # stalemate

	var ordered := _order_moves(board, legal)
	var best_child_line: Array = []
	var found := false
	for m in ordered:
		board.make_move(m)
		var child_line: Array = []
		var score := -_negamax(board, depth - 1, -beta, -alpha, child_line)
		board._unmake_move()

		if _aborted:
			return alpha

		if score >= beta:
			return beta  # fail-hard beta cutoff
		if score > alpha:
			alpha = score
			best_child_line = child_line
			found = true

	if found:
		out_line.clear()
		out_line.append_array(best_child_line)
	return alpha


## Quiescence search: extend along captures only to avoid the horizon effect on
## hanging material. Bounded implicitly by the finite number of captures.
func _quiescence(board: ChessBoard, alpha: int, beta: int) -> int:
	if _time_up():
		_aborted = true
		return 0

	var stand_pat := _evaluate(board)
	if stand_pat >= beta:
		return beta
	if stand_pat > alpha:
		alpha = stand_pat

	var legal := board.generate_legal_moves()
	for m in legal:
		if not m.is_capture:
			continue
		board.make_move(m)
		var score := -_quiescence(board, -beta, -alpha)
		board._unmake_move()
		if _aborted:
			return alpha
		if score >= beta:
			return beta
		if score > alpha:
			alpha = score
	return alpha


# --- move ordering ------------------------------------------------------------

## Order captures first (MVV-LVA-ish) to improve alpha-beta pruning. Returns a
## new array; does not mutate the input.
func _order_moves(board: ChessBoard, moves: Array) -> Array:
	var scored: Array = []
	for m in moves:
		var s := 0
		if m.is_capture:
			var victim := board.piece_type_at(m.captured_square)
			var attacker := board.piece_type_at(m.from)
			var victim_val: int = _VALUE.get(victim, 0) if victim != -1 else 0
			var attacker_val: int = _VALUE.get(attacker, 0) if attacker != -1 else 0
			s = 10_000 + victim_val * 10 - attacker_val
		if m.promotion != -1:
			s += 9_000 + int(_VALUE.get(m.promotion, 0))
		scored.append({"m": m, "s": s})
	scored.sort_custom(func(a, b): return a["s"] > b["s"])
	var out: Array = []
	for e in scored:
		out.append(e["m"])
	return out


# --- evaluation ---------------------------------------------------------------

## Static evaluation in centipawns from the side-to-move perspective.
func _evaluate(board: ChessBoard) -> int:
	var white_cp := 0
	for rank in 8:
		for file in 8:
			var sq := Vector2i(file, rank)
			var pt := board.piece_type_at(sq)
			if pt == -1:
				continue
			var color := board.piece_color_at(sq)
			var val: int = int(_VALUE.get(pt, 0)) + _pst_value(pt, sq, color)
			if color == ChessTypes.PieceColor.WHITE:
				white_cp += val
			else:
				white_cp -= val
	# Convert to side-to-move perspective.
	if board.side_to_move() == ChessTypes.PieceColor.WHITE:
		return white_cp
	return -white_cp


## Piece-square bonus for a piece of `color` on `sq`. Tables are authored from
## White's view; for Black we mirror the rank.
func _pst_value(piece: int, sq: Vector2i, color: int) -> int:
	var idx: int
	if color == ChessTypes.PieceColor.WHITE:
		idx = sq.y * 8 + sq.x
	else:
		idx = (7 - sq.y) * 8 + sq.x
	match piece:
		ChessTypes.Piece.PAWN: return _PST_PAWN[idx]
		ChessTypes.Piece.KNIGHT: return _PST_KNIGHT[idx]
		ChessTypes.Piece.BISHOP: return _PST_BISHOP[idx]
		ChessTypes.Piece.ROOK: return _PST_ROOK[idx]
		ChessTypes.Piece.QUEEN: return _PST_QUEEN[idx]
		ChessTypes.Piece.KING: return _PST_KING[idx]
	return 0


# --- time management ----------------------------------------------------------

func _time_up() -> bool:
	return Time.get_ticks_msec() >= _deadline_ms
