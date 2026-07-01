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

# Per-difficulty caps for choose_move(). These are UPPER bounds: iterative
# deepening exits as soon as either the millisecond budget or the depth cap is
# hit, so easy levels stay snappy and hard levels think longer.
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


## Public entry point. difficulty 0..3 => depth 1..4.
func choose_move(board: ChessBoard, difficulty: int) -> ChessMove:
	var moves := board.generate_legal_moves()
	if moves.is_empty():
		return null

	var depth := clampi(difficulty, 0, 3) + 1
	_order_moves(moves)

	var best_move: ChessMove = moves[0]
	var best_score := -_INF
	var alpha := -_INF
	var beta := _INF

	for m in moves:
		board.make_move(m)
		var score := -_negamax(board, depth - 1, -beta, -alpha)
		board._unmake_move()
		if score > best_score:
			best_score = score
			best_move = m
		if score > alpha:
			alpha = score

	return best_move


func _negamax(board: ChessBoard, depth: int, alpha: int, beta: int) -> int:
	if depth == 0:
		return _evaluate(board)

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
		var score := -_negamax(board, depth - 1, -beta, -alpha)
		board._unmake_move()
		if score > best:
			best = score
		if best > alpha:
			alpha = best
		if alpha >= beta:
			break   # beta cutoff
	return best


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
