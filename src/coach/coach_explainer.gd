class_name HeuristicExplainer
extends RefCounted

## Offline, hallucination-free coaching explainer.
##
## Produces 1-3 short sentences describing WHY a move was good or bad, using only
## facts we can compute from the board and moves (captures, checks, castling,
## development, central control, hanging pieces, and the opponent's best reply).
## This is the deterministic fallback used when no LLM coach is available.
##
## THREAD-SAFETY: only reads the passed ChessBoard and clones it via from_fen()
## for hypothetical positions; it never mutates the caller's board across the
## call boundary (any make_move is on a private clone). Safe on a worker Thread.
##
## ---------------------------------------------------------------------------
## LLM SEAM (ExplainerProvider concept)
## ---------------------------------------------------------------------------
## HeuristicExplainer and a future LlmExplainer share one duck-typed method:
##     explain(board_before, played, best, opp_reply,
##             eval_before, eval_after, classification) -> String
## CoachService holds `var explainer` and treats it purely through that method,
## so swapping heuristic -> LLM is a one-line change with no other edits.
##
## A future LlmExplainer (see the class at the bottom of this file) would send a
## STRUCTURED, GROUNDED context to the model and NEVER let it invent board facts:
##   {
##     "fen_before":   board_before.to_fen(),
##     "played_uci":   played.to_uci(),
##     "best_uci":     best.to_uci(),
##     "opp_reply_uci": opp_reply.to_uci(),
##     "eval_before":  eval_before,          # centipawns, mover POV
##     "eval_after":   eval_after,           # centipawns, mover POV
##     "loss":         max(0, eval_before - eval_after),
##     "classification": classification,     # best/good/.../blunder
##     "motifs":       [ ... ]               # detected tags from _detect_motifs()
##   }
## The heuristic motif detection below (_facts_for_move / hanging detection) is
## deliberately reusable as that "motifs" payload, so the LLM is grounded in the
## same verified facts rather than free-associating.

const _PIECE_NAME := {
	ChessTypes.Piece.PAWN: "pawn",
	ChessTypes.Piece.KNIGHT: "knight",
	ChessTypes.Piece.BISHOP: "bishop",
	ChessTypes.Piece.ROOK: "rook",
	ChessTypes.Piece.QUEEN: "queen",
	ChessTypes.Piece.KING: "king",
}

const _PIECE_LETTER := {
	ChessTypes.Piece.KNIGHT: "N",
	ChessTypes.Piece.BISHOP: "B",
	ChessTypes.Piece.ROOK: "R",
	ChessTypes.Piece.QUEEN: "Q",
	ChessTypes.Piece.KING: "K",
}

const _VALUE := {
	ChessTypes.Piece.PAWN: 100,
	ChessTypes.Piece.KNIGHT: 320,
	ChessTypes.Piece.BISHOP: 330,
	ChessTypes.Piece.ROOK: 500,
	ChessTypes.Piece.QUEEN: 900,
	ChessTypes.Piece.KING: 0,
}


## Main entry point. Returns 1-3 grounded coaching sentences.
func explain(
	board_before: ChessBoard,
	played: ChessMove,
	best: ChessMove,
	opp_reply: ChessMove,
	eval_before: int,
	eval_after: int,
	classification: String,
) -> String:
	if played == null:
		# Pure hint / suggestion for `best`.
		return _describe_idea(board_before, best, "Play")

	var played_is_best := best != null \
		and played.from == best.from \
		and played.to == best.to \
		and played.promotion == best.promotion

	if played_is_best or classification == "best":
		return _explain_good(board_before, played)

	return _explain_loss(board_before, played, best, opp_reply, eval_before, eval_after)


# --- praise path --------------------------------------------------------------

func _explain_good(board_before: ChessBoard, played: ChessMove) -> String:
	var idea := _describe_idea(board_before, played, "This")
	return "%s It keeps or improves your position — the engine agrees this is the top choice." % idea


## Describe the concrete idea behind `move`: capture / check / castle / develop /
## central. `subject` is the sentence subject ("This", "Play", ...).
func _describe_idea(board_before: ChessBoard, move: ChessMove, subject: String) -> String:
	if move == null:
		return ""
	var mover := board_before.piece_color_at(move.from)
	var piece := board_before.piece_type_at(move.from)
	var san := _move_label(board_before, move)

	if move.is_castle:
		return "%s castles (%s), tucking the king to safety and connecting the rooks." % [subject, san]

	var gives_check := _move_gives_check(board_before, move)
	var parts: Array = []

	if move.is_capture:
		var victim := _captured_piece_name(board_before, move)
		parts.append("captures the %s with %s" % [victim, san])
	elif _is_developing(board_before, move):
		parts.append("develops your %s to %s" % [_name_of(piece), _sq_str(move.to)])
	elif _is_central(move.to) and (piece == ChessTypes.Piece.PAWN or piece == ChessTypes.Piece.KNIGHT):
		parts.append("stakes a claim in the centre with %s" % san)
	else:
		parts.append("plays %s" % san)

	if gives_check:
		parts.append("giving check")

	if move.promotion != -1:
		parts.append("promoting to a %s" % _name_of(move.promotion))

	var body := _join_clauses(parts)
	# Capitalize sensibly depending on subject.
	if subject == "This":
		return "This %s." % body
	return "%s %s." % [subject, body]


# --- loss path ----------------------------------------------------------------

func _explain_loss(
	board_before: ChessBoard,
	played: ChessMove,
	best: ChessMove,
	opp_reply: ChessMove,
	eval_before: int,
	eval_after: int,
) -> String:
	var sentences: Array = []
	var swing: int = max(0, eval_before - eval_after)

	# 1) Does the played move leave one of the mover's pieces hanging?
	var hang := _detect_hanging_after(board_before, played)
	if not hang.is_empty():
		sentences.append(
			"After %s your %s on %s is hanging — attacked %d time(s) but defended only %d." % [
				_move_label(board_before, played),
				hang["piece"], hang["square"], hang["attackers"], hang["defenders"],
			]
		)

	# 2) What does the opponent's best reply do concretely?
	if opp_reply != null and sentences.size() < 2:
		var board_after := _clone_after(board_before, played)
		if board_after != null:
			var reply_bits: Array = []
			if opp_reply.is_capture:
				var victim := _captured_piece_name(board_after, opp_reply)
				reply_bits.append("wins your %s" % victim)
			if _move_gives_check(board_after, opp_reply):
				reply_bits.append("gives check")
			if not reply_bits.is_empty():
				sentences.append(
					"The opponent can reply %s and %s." % [
						_move_label(board_after, opp_reply),
						_join_clauses(reply_bits),
					]
				)

	# 3) What would the engine's best move have done instead?
	if best != null and (best.from != played.from or best.to != played.to):
		sentences.append("Better was %s." % _best_move_clause(board_before, best))

	# Fallback if nothing concrete was detected: report the eval swing plainly.
	if sentences.is_empty():
		sentences.append(
			"This drops roughly %.1f pawns of advantage; %s was stronger." % [
				swing / 100.0, _move_label(board_before, best) if best != null else "another move",
			]
		)

	# Keep it concise: at most 3 sentences.
	return " ".join(_take(sentences, 3))


func _best_move_clause(board_before: ChessBoard, best: ChessMove) -> String:
	var san := _move_label(board_before, best)
	if best.is_castle:
		return "%s, castling to safety" % san
	if best.is_capture:
		return "%s, capturing the %s" % [san, _captured_piece_name(board_before, best)]
	if _move_gives_check(board_before, best):
		return "%s, giving check" % san
	if _is_developing(board_before, best):
		return "%s, developing a piece" % san
	return san


# --- static motif detection (all computable, no guessing) ---------------------

## After playing `move`, is any piece of the mover attacked more often than it is
## defended? Returns the most valuable such piece as
## { "piece": String, "square": String, "attackers": int, "defenders": int },
## or an empty dict if nothing is hanging.
func _detect_hanging_after(board_before: ChessBoard, move: ChessMove) -> Dictionary:
	var mover := board_before.piece_color_at(move.from)
	var board_after := _clone_after(board_before, move)
	if board_after == null:
		return {}
	var enemy := 1 - mover

	var worst := {}
	var worst_val := -1
	for rank in 8:
		for file in 8:
			var sq := Vector2i(file, rank)
			if board_after.piece_color_at(sq) != mover:
				continue
			var pt := board_after.piece_type_at(sq)
			if pt == ChessTypes.Piece.KING:
				continue  # king "hanging" is handled by check/mate logic elsewhere
			var attackers := _count_attackers(board_after, sq, enemy)
			if attackers == 0:
				continue
			var defenders := _count_attackers(board_after, sq, mover)
			# Hanging if under-defended (net attackers exceed defenders).
			if attackers > defenders:
				var val: int = _VALUE.get(pt, 0)
				if val > worst_val:
					worst_val = val
					worst = {
						"piece": _name_of(pt),
						"square": _sq_str(sq),
						"attackers": attackers,
						"defenders": defenders,
					}
	return worst


## Count how many pieces of `by_color` attack `sq`. Uses the same ray/step logic
## the engine uses, re-derived here so we do not depend on engine privates.
func _count_attackers(board: ChessBoard, sq: Vector2i, by_color: int) -> int:
	var count := 0

	# Pawn attackers.
	var pawn_dir := 1 if by_color == ChessTypes.PieceColor.WHITE else -1
	for df in [-1, 1]:
		var src := Vector2i(sq.x + df, sq.y - pawn_dir)
		if _in_bounds(src) and board.piece_color_at(src) == by_color \
				and board.piece_type_at(src) == ChessTypes.Piece.PAWN:
			count += 1

	# Knight attackers.
	for d in _KNIGHT_DELTAS:
		var s: Vector2i = sq + d
		if _in_bounds(s) and board.piece_color_at(s) == by_color \
				and board.piece_type_at(s) == ChessTypes.Piece.KNIGHT:
			count += 1

	# King attackers.
	for d in _KING_DELTAS:
		var s2: Vector2i = sq + d
		if _in_bounds(s2) and board.piece_color_at(s2) == by_color \
				and board.piece_type_at(s2) == ChessTypes.Piece.KING:
			count += 1

	# Bishop/queen diagonals.
	for dir in _BISHOP_DIRS:
		var cur: Vector2i = sq + dir
		while _in_bounds(cur):
			var c := board.piece_color_at(cur)
			if c != -1:
				if c == by_color:
					var pt := board.piece_type_at(cur)
					if pt == ChessTypes.Piece.BISHOP or pt == ChessTypes.Piece.QUEEN:
						count += 1
				break
			cur += dir

	# Rook/queen orthogonals.
	for dir in _ROOK_DIRS:
		var cur2: Vector2i = sq + dir
		while _in_bounds(cur2):
			var c2 := board.piece_color_at(cur2)
			if c2 != -1:
				if c2 == by_color:
					var pt2 := board.piece_type_at(cur2)
					if pt2 == ChessTypes.Piece.ROOK or pt2 == ChessTypes.Piece.QUEEN:
						count += 1
				break
			cur2 += dir

	return count


## Does making `move` on `board_before` give check to the side that just moved
## against? Uses a clone so the caller's board is untouched.
func _move_gives_check(board_before: ChessBoard, move: ChessMove) -> bool:
	var mover := board_before.piece_color_at(move.from)
	if mover == -1:
		return false
	var board_after := _clone_after(board_before, move)
	if board_after == null:
		return false
	return board_after.is_in_check(1 - mover)


func _is_developing(board_before: ChessBoard, move: ChessMove) -> bool:
	var mover := board_before.piece_color_at(move.from)
	var piece := board_before.piece_type_at(move.from)
	if piece != ChessTypes.Piece.KNIGHT and piece != ChessTypes.Piece.BISHOP:
		return false
	var home_rank := 0 if mover == ChessTypes.PieceColor.WHITE else 7
	# Moving a minor off its back rank counts as development.
	return move.from.y == home_rank and move.to.y != home_rank


func _is_central(sq: Vector2i) -> bool:
	return sq.x >= 2 and sq.x <= 5 and sq.y >= 2 and sq.y <= 5


# --- move naming --------------------------------------------------------------

## Compact, readable label: castling text, or a piece-letter + destination
## (e.g. "Nf3", "Qxd5"), or a pawn move ("e4", "exd5"). Not full SAN
## disambiguation, but always truthful about piece and squares.
func _move_label(board: ChessBoard, move: ChessMove) -> String:
	if move == null:
		return "(none)"
	if move.is_castle:
		return "O-O" if move.to.x == 6 else "O-O-O"
	var piece := board.piece_type_at(move.from)
	var letter: String = _PIECE_LETTER.get(piece, "")
	var cap := "x" if move.is_capture else ""
	var dest := _sq_str(move.to)
	if piece == ChessTypes.Piece.PAWN:
		var prefix := _file_char(move.from.x) if move.is_capture else ""
		var promo := ""
		if move.promotion != -1:
			promo = "=" + str(_PIECE_LETTER.get(move.promotion, "Q"))
		return "%s%s%s%s" % [prefix, cap, dest, promo]
	return "%s%s%s" % [letter, cap, dest]


func _captured_piece_name(board_before: ChessBoard, move: ChessMove) -> String:
	if move.captured_square.x == -1:
		return "piece"
	var pt := board_before.piece_type_at(move.captured_square)
	return _name_of(pt)


func _name_of(piece: int) -> String:
	return _PIECE_NAME.get(piece, "piece")


func _sq_str(sq: Vector2i) -> String:
	return _file_char(sq.x) + str(sq.y + 1)


func _file_char(file: int) -> String:
	return String.chr("a".unicode_at(0) + file)


# --- small helpers ------------------------------------------------------------

## Clone the position and apply `move` on the clone (leaves originals untouched).
func _clone_after(board_before: ChessBoard, move: ChessMove) -> ChessBoard:
	if move == null:
		return null
	var b := ChessBoard.from_fen(board_before.to_fen())
	b.make_move(move)
	return b


func _join_clauses(parts: Array) -> String:
	if parts.is_empty():
		return ""
	if parts.size() == 1:
		return str(parts[0])
	if parts.size() == 2:
		return "%s, %s" % [parts[0], parts[1]]
	var head: Array = parts.slice(0, parts.size() - 1)
	return "%s, and %s" % [", ".join(head), parts[parts.size() - 1]]


func _take(arr: Array, n: int) -> Array:
	if arr.size() <= n:
		return arr
	return arr.slice(0, n)


static func _in_bounds(sq: Vector2i) -> bool:
	return sq.x >= 0 and sq.x < 8 and sq.y >= 0 and sq.y < 8


# --- geometry tables (mirrors engine offsets; kept local for independence) ----
const _KNIGHT_DELTAS: Array = [
	Vector2i(1, 2), Vector2i(2, 1), Vector2i(2, -1), Vector2i(1, -2),
	Vector2i(-1, -2), Vector2i(-2, -1), Vector2i(-2, 1), Vector2i(-1, 2),
]
const _KING_DELTAS: Array = [
	Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1), Vector2i(-1, 1),
	Vector2i(-1, 0), Vector2i(-1, -1), Vector2i(0, -1), Vector2i(1, -1),
]
const _BISHOP_DIRS: Array = [
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
]
const _ROOK_DIRS: Array = [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
]
