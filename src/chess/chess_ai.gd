class_name ChessAI
extends RefCounted

## Negamax + alpha-beta search with iterative deepening, a wall-clock time
## budget, capture-first move ordering and a quiescence search, plus material
## and simple piece-square evaluation.
##
## The engine never returns an illegal move: it selects only from
## board.generate_legal_moves(). If there are no legal moves it returns null.
##
## THREAD-SAFETY: the search only touches the passed-in board (via balanced
## make_move / _unmake_move) and function-local state. It writes NO instance,
## global or SceneTree state and touches no nodes, so it is safe to run on a
## background Thread. Every recursive frame guarantees that each make_move is
## matched by exactly one _unmake_move before it returns -- including on the
## time-budget early-out -- so the board is always left exactly as received.

const _INF: int = 1_000_000
const _MATE: int = 900_000

# Hard ceiling for the quiescence (capture-only) search so a long capture
# sequence cannot recurse without bound.
const _MAX_QUIESCENCE_PLY: int = 8

# Per-difficulty caps — the SINGLE source of truth for how hard each level
# thinks. Every caller (the blocking choose_move() and the view layer's threaded
# search alike) resolves its parameters through caps_for(); do not restate these
# numbers anywhere else. These are UPPER bounds: iterative deepening exits as
# soon as either the millisecond budget or the depth cap is hit, so easy levels
# stay snappy and hard levels think longer.
# [max_millis, max_depth]
const _DIFFICULTY_CAPS: Array = [
	[150, 3],    # 0: easiest
	[400, 4],    # 1
	[900, 5],    # 2
	[1800, 6],   # 3: hardest
]

# Material values in centipawns, indexed by ChessTypes.Piece.
const _VALUES: Array = [100, 320, 330, 500, 900, 20000]

# Piece-square tables (from White's point of view, index = rank * 8 + file with
# rank 0 == White's home rank). Values in centipawns. For Black we mirror the
# rank. These are intentionally simple.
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


func _pst_for(piece: int) -> Array:
	match piece:
		ChessTypes.Piece.PAWN: return _PST_PAWN
		ChessTypes.Piece.KNIGHT: return _PST_KNIGHT
		ChessTypes.Piece.BISHOP: return _PST_BISHOP
		ChessTypes.Piece.ROOK: return _PST_ROOK
		ChessTypes.Piece.QUEEN: return _PST_QUEEN
		ChessTypes.Piece.KING: return _PST_KING
	return _PST_PAWN


## Public entry point (back-compat). difficulty 0..3 maps to a per-difficulty
## time budget and depth cap; the move is chosen by the timed iterative
## deepening search. Returns null if there are no legal moves.
func choose_move(board: ChessBoard, difficulty: int) -> ChessMove:
	var cap: Array = caps_for(difficulty)
	return choose_move_timed(board, cap[0], cap[1])


## [max_millis, max_depth] for a difficulty level, clamped to the valid range.
## Callers that drive choose_move_timed() themselves — the view layer runs it on
## a background thread — MUST take both numbers from here, or a level silently
## searches to the wrong depth.
static func caps_for(difficulty: int) -> Array:
	var d := clampi(difficulty, 0, _DIFFICULTY_CAPS.size() - 1)
	return _DIFFICULTY_CAPS[d]


## Iterative-deepening search under a wall-clock budget.
##
## Searches depth 1, 2, 3 ... up to max_depth, keeping the best move from the
## last FULLY completed depth. Stops when the elapsed time exceeds max_millis or
## max_depth is reached. The best move of the previous depth is searched first
## at the next depth to strengthen alpha-beta pruning.
##
## Returns the best legal move, or null if there are no legal moves. Never
## returns an illegal move. Leaves the board exactly as it was received.
func choose_move_timed(board: ChessBoard, max_millis: int, max_depth: int = 6) -> ChessMove:
	var moves := board.generate_legal_moves()
	if moves.is_empty():
		return null

	_order_moves(moves)

	# Deadline is absolute wall-clock time in msec.
	var deadline: int = Time.get_ticks_msec() + maxi(0, max_millis)
	var depth_cap: int = maxi(1, max_depth)

	# Best move from the last fully completed depth. Seeded with a legal move so
	# we always have something valid to return even if depth 1 is interrupted.
	var best_move: ChessMove = moves[0]

	for depth in range(1, depth_cap + 1):
		var alpha := -_INF
		var beta := _INF
		# Best move / score for THIS depth. Committed to best_move only if the
		# depth completes without running out of time.
		var iter_best_move: ChessMove = moves[0]
		var iter_best_score := -_INF
		var aborted := false

		for m in moves:
			board.make_move(m)
			var score := -_negamax(board, depth - 1, -beta, -alpha, deadline)
			board._unmake_move()

			# If time ran out mid-search, this depth's results are unreliable;
			# discard them and keep the previous (completed) depth's best move.
			if _time_up(deadline):
				aborted = true
				break

			if score > iter_best_score:
				iter_best_score = score
				iter_best_move = m
			if score > alpha:
				alpha = score

		if aborted:
			break

		# Depth completed: commit its best move and search it first next depth.
		best_move = iter_best_move
		var idx := moves.find(iter_best_move)
		if idx > 0:
			moves.remove_at(idx)
			moves.insert(0, iter_best_move)

		# No point searching deeper once we've spent the budget.
		if _time_up(deadline):
			break

	return best_move


static func _time_up(deadline: int) -> bool:
	return Time.get_ticks_msec() >= deadline


func _negamax(board: ChessBoard, depth: int, alpha: int, beta: int, deadline: int) -> int:
	if depth == 0:
		# Resolve pending captures before the static eval to avoid horizon
		# blunders (e.g. standing pat right after hanging a queen).
		return _quiescence(board, alpha, beta, deadline, 0)

	var moves := board.generate_legal_moves()
	if moves.is_empty():
		# Checkmate (side to move loses) or stalemate.
		if board.is_in_check(board.side_to_move()):
			return -_MATE - depth   # prefer faster mates
		return 0

	_order_moves(moves)

	var best := -_INF
	for m in moves:
		board.make_move(m)
		var score := -_negamax(board, depth - 1, -beta, -alpha, deadline)
		board._unmake_move()

		# Time cutoff: the caller discards this depth's result, so returning
		# here is safe. The board is already unmade, so it stays balanced.
		if _time_up(deadline):
			return best if best > -_INF else score

		if score > best:
			best = score
		if best > alpha:
			alpha = best
		if alpha >= beta:
			break   # beta cutoff
	return best


## Quiescence search: from a leaf, keep resolving captures (and promotions) so
## the static evaluation is only applied to a "quiet" position. Uses the
## stand-pat score as a lower bound. Bounded by _MAX_QUIESCENCE_PLY and the
## time deadline. Always leaves the board balanced.
func _quiescence(board: ChessBoard, alpha: int, beta: int, deadline: int, ply: int) -> int:
	var stand_pat := _evaluate(board)
	if ply >= _MAX_QUIESCENCE_PLY:
		return stand_pat
	if stand_pat >= beta:
		return beta
	if stand_pat > alpha:
		alpha = stand_pat

	var moves := board.generate_legal_moves()
	# Only consider captures and promotions in quiescence.
	var tactical: Array = []
	for m in moves:
		if m.is_capture or m.promotion != -1:
			tactical.append(m)
	if tactical.is_empty():
		return alpha
	_order_moves(tactical)

	for m in tactical:
		board.make_move(m)
		var score := -_quiescence(board, -beta, -alpha, deadline, ply + 1)
		board._unmake_move()

		# Time cutoff: board already unmade, so returning is balanced.
		if _time_up(deadline):
			return alpha

		if score >= beta:
			return beta
		if score > alpha:
			alpha = score
	return alpha


## Tiny move ordering: captures (and promotions) first.
func _order_moves(moves: Array) -> void:
	moves.sort_custom(func(a, b):
		var ka := (2 if a.is_capture else 0) + (1 if a.promotion != -1 else 0)
		var kb := (2 if b.is_capture else 0) + (1 if b.promotion != -1 else 0)
		return ka > kb
	)


## Static evaluation from the perspective of the side to move (negamax convention).
func _evaluate(board: ChessBoard) -> int:
	var white_score := 0
	for file in 8:
		for rank in 8:
			var sq := Vector2i(file, rank)
			var color := board.piece_color_at(sq)
			if color == -1:
				continue
			var piece := board.piece_type_at(sq)
			var val: int = _VALUES[piece]
			var pst := _pst_for(piece)
			var pst_val: int
			if color == ChessTypes.PieceColor.WHITE:
				pst_val = pst[rank * 8 + file]
				white_score += val + pst_val
			else:
				# Mirror the rank for Black.
				pst_val = pst[(7 - rank) * 8 + file]
				white_score -= val + pst_val

	# Negamax: return score relative to the side to move.
	if board.side_to_move() == ChessTypes.PieceColor.WHITE:
		return white_score
	return -white_score
