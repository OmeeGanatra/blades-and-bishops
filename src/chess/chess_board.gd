class_name ChessBoard
extends RefCounted

## Full board model + legal move generator + rules engine.
##
## Board representation:
##   Internally the board is stored as a flat Array[int] of 64 entries indexed by
##   idx = rank * 8 + file. Each entry encodes an occupied square as
##   (color << 3) | piece  (piece in 0..5, color in {0,1}), or EMPTY (-1) when
##   the square is empty. This keeps state compact and cheap to copy-make.
##
## Coordinates exposed through the public API are Vector2i(file, rank),
## file 0..7 == a..h, rank 0..7 == 1..8.

const EMPTY: int = -1

# --- packed piece helpers -----------------------------------------------------

static func _pack(color: int, piece: int) -> int:
	return (color << 3) | piece


static func _color_of(code: int) -> int:
	return (code >> 3) & 1


static func _piece_of(code: int) -> int:
	return code & 7

# --- internal state -----------------------------------------------------------

# 64-entry board, index = rank * 8 + file.
var _sq: Array[int] = []
var _side: int = ChessTypes.PieceColor.WHITE

# Castling rights.
var _wk_castle: bool = false   # White king-side (H-rook)
var _wq_castle: bool = false   # White queen-side (A-rook)
var _bk_castle: bool = false   # Black king-side
var _bq_castle: bool = false   # Black queen-side

# En-passant target square (the square a pawn would move TO to capture),
# or Vector2i(-1, -1) if none.
var _ep_target: Vector2i = Vector2i(-1, -1)

var _halfmove_clock: int = 0   # for the 50-move rule / FEN
var _fullmove_number: int = 1

# Undo stack, so make_move can be reverted internally during legality checks.
var _history: Array = []

# Knight and king offset tables (file, rank deltas).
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

# --- construction -------------------------------------------------------------

func _init() -> void:
	_sq.resize(64)
	for i in 64:
		_sq[i] = EMPTY


static func new_standard() -> ChessBoard:
	return ChessBoard.from_fen("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1")


# --- index helpers ------------------------------------------------------------

static func _in_bounds(sq: Vector2i) -> bool:
	return sq.x >= 0 and sq.x < 8 and sq.y >= 0 and sq.y < 8


func _idx(sq: Vector2i) -> int:
	return sq.y * 8 + sq.x


func _code_at(sq: Vector2i) -> int:
	return _sq[sq.y * 8 + sq.x]


func _set_code(sq: Vector2i, code: int) -> void:
	_sq[sq.y * 8 + sq.x] = code

# --- FEN ----------------------------------------------------------------------

static func _char_to_piece(c: String) -> int:
	match c.to_lower():
		"p": return ChessTypes.Piece.PAWN
		"n": return ChessTypes.Piece.KNIGHT
		"b": return ChessTypes.Piece.BISHOP
		"r": return ChessTypes.Piece.ROOK
		"q": return ChessTypes.Piece.QUEEN
		"k": return ChessTypes.Piece.KING
	return -1


static func _piece_to_char(color: int, piece: int) -> String:
	var c := ""
	match piece:
		ChessTypes.Piece.PAWN: c = "p"
		ChessTypes.Piece.KNIGHT: c = "n"
		ChessTypes.Piece.BISHOP: c = "b"
		ChessTypes.Piece.ROOK: c = "r"
		ChessTypes.Piece.QUEEN: c = "q"
		ChessTypes.Piece.KING: c = "k"
	if color == ChessTypes.PieceColor.WHITE:
		return c.to_upper()
	return c


static func from_fen(fen: String) -> ChessBoard:
	var board := ChessBoard.new()
	var parts := fen.strip_edges().split(" ", false)
	assert(parts.size() >= 4, "FEN must have at least 4 fields")

	# 1) piece placement — FEN lists rank 8 first, rank 1 last.
	var rows := parts[0].split("/")
	assert(rows.size() == 8, "FEN placement must have 8 ranks")
	for row_i in 8:
		var rank := 7 - row_i   # first row is rank 7 (rank 8 in human terms)
		var file := 0
		for ch in rows[row_i]:
			if ch >= "1" and ch <= "8":
				file += int(ch)
			else:
				var piece := ChessBoard._char_to_piece(ch)
				var color := ChessTypes.PieceColor.WHITE if ch == ch.to_upper() else ChessTypes.PieceColor.BLACK
				board._set_code(Vector2i(file, rank), ChessBoard._pack(color, piece))
				file += 1

	# 2) side to move
	board._side = ChessTypes.PieceColor.WHITE if parts[1] == "w" else ChessTypes.PieceColor.BLACK

	# 3) castling rights
	var castle := parts[2]
	board._wk_castle = castle.contains("K")
	board._wq_castle = castle.contains("Q")
	board._bk_castle = castle.contains("k")
	board._bq_castle = castle.contains("q")

	# 4) en-passant target
	if parts[3] == "-":
		board._ep_target = Vector2i(-1, -1)
	else:
		var f := parts[3].unicode_at(0) - "a".unicode_at(0)
		var r := int(parts[3].substr(1, 1)) - 1
		board._ep_target = Vector2i(f, r)

	# 5,6) clocks (optional)
	if parts.size() >= 5:
		board._halfmove_clock = int(parts[4])
	if parts.size() >= 6:
		board._fullmove_number = int(parts[5])

	return board


func to_fen() -> String:
	var placement := ""
	for row_i in 8:
		var rank := 7 - row_i
		var empty_run := 0
		for file in 8:
			var code := _code_at(Vector2i(file, rank))
			if code == EMPTY:
				empty_run += 1
			else:
				if empty_run > 0:
					placement += str(empty_run)
					empty_run = 0
				placement += ChessBoard._piece_to_char(_color_of(code), _piece_of(code))
		if empty_run > 0:
			placement += str(empty_run)
		if row_i < 7:
			placement += "/"

	var side_str := "w" if _side == ChessTypes.PieceColor.WHITE else "b"

	var castle := ""
	if _wk_castle: castle += "K"
	if _wq_castle: castle += "Q"
	if _bk_castle: castle += "k"
	if _bq_castle: castle += "q"
	if castle == "":
		castle = "-"

	var ep := "-"
	if _ep_target.x != -1:
		ep = ChessMove._file_to_char(_ep_target.x) + str(_ep_target.y + 1)

	return "%s %s %s %s %d %d" % [placement, side_str, castle, ep, _halfmove_clock, _fullmove_number]

# --- public queries -----------------------------------------------------------

func side_to_move() -> int:
	return _side


func piece_color_at(sq: Vector2i) -> int:
	if not _in_bounds(sq):
		return -1
	var code := _code_at(sq)
	if code == EMPTY:
		return -1
	return _color_of(code)


func piece_type_at(sq: Vector2i) -> int:
	if not _in_bounds(sq):
		return -1
	var code := _code_at(sq)
	if code == EMPTY:
		return -1
	return _piece_of(code)


func _find_king(color: int) -> Vector2i:
	var target := ChessBoard._pack(color, ChessTypes.Piece.KING)
	for i in 64:
		if _sq[i] == target:
			return Vector2i(i % 8, i / 8)
	return Vector2i(-1, -1)

# --- attack detection ---------------------------------------------------------

## Is `sq` attacked by any piece of `by_color`?
func _is_square_attacked(sq: Vector2i, by_color: int) -> bool:
	# Pawn attacks: a pawn of `by_color` attacks diagonally forward. So `sq` is
	# attacked if an enemy pawn sits on the square that would capture onto it.
	var pawn_dir := 1 if by_color == ChessTypes.PieceColor.WHITE else -1
	for df in [-1, 1]:
		var src := Vector2i(sq.x + df, sq.y - pawn_dir)
		if _in_bounds(src):
			var code := _code_at(src)
			if code != EMPTY and _color_of(code) == by_color and _piece_of(code) == ChessTypes.Piece.PAWN:
				return true

	# Knight attacks.
	for d in _KNIGHT_DELTAS:
		var src2: Vector2i = sq + d
		if _in_bounds(src2):
			var code2 := _code_at(src2)
			if code2 != EMPTY and _color_of(code2) == by_color and _piece_of(code2) == ChessTypes.Piece.KNIGHT:
				return true

	# King attacks (adjacent).
	for d in _KING_DELTAS:
		var src3: Vector2i = sq + d
		if _in_bounds(src3):
			var code3 := _code_at(src3)
			if code3 != EMPTY and _color_of(code3) == by_color and _piece_of(code3) == ChessTypes.Piece.KING:
				return true

	# Bishop / queen diagonal rays.
	for dir in _BISHOP_DIRS:
		var cur: Vector2i = sq + dir
		while _in_bounds(cur):
			var c := _code_at(cur)
			if c != EMPTY:
				if _color_of(c) == by_color:
					var pt := _piece_of(c)
					if pt == ChessTypes.Piece.BISHOP or pt == ChessTypes.Piece.QUEEN:
						return true
				break
			cur += dir

	# Rook / queen orthogonal rays.
	for dir in _ROOK_DIRS:
		var cur2: Vector2i = sq + dir
		while _in_bounds(cur2):
			var c2 := _code_at(cur2)
			if c2 != EMPTY:
				if _color_of(c2) == by_color:
					var pt2 := _piece_of(c2)
					if pt2 == ChessTypes.Piece.ROOK or pt2 == ChessTypes.Piece.QUEEN:
						return true
				break
			cur2 += dir

	return false


func is_in_check(color: int) -> bool:
	var king := _find_king(color)
	if king.x == -1:
		return false
	return _is_square_attacked(king, 1 - color)

# --- pseudo-legal move generation ---------------------------------------------

func _add_pawn_moves(from: Vector2i, color: int, out: Array) -> void:
	var dir := 1 if color == ChessTypes.PieceColor.WHITE else -1
	var start_rank := 1 if color == ChessTypes.PieceColor.WHITE else 6
	var promo_rank := 7 if color == ChessTypes.PieceColor.WHITE else 0

	# Single push.
	var one := Vector2i(from.x, from.y + dir)
	if _in_bounds(one) and _code_at(one) == EMPTY:
		if one.y == promo_rank:
			_add_promotions(from, one, false, Vector2i(-1, -1), out)
		else:
			var m := ChessMove.new()
			m.from = from
			m.to = one
			out.append(m)
		# Double push.
		if from.y == start_rank:
			var two := Vector2i(from.x, from.y + 2 * dir)
			if _code_at(two) == EMPTY:
				var m2 := ChessMove.new()
				m2.from = from
				m2.to = two
				out.append(m2)

	# Diagonal captures (incl. en passant).
	for df in [-1, 1]:
		var cap := Vector2i(from.x + df, from.y + dir)
		if not _in_bounds(cap):
			continue
		var code := _code_at(cap)
		if code != EMPTY and _color_of(code) != color:
			if cap.y == promo_rank:
				_add_promotions(from, cap, true, cap, out)
			else:
				var mc := ChessMove.new()
				mc.from = from
				mc.to = cap
				mc.is_capture = true
				mc.captured_square = cap
				out.append(mc)
		elif code == EMPTY and cap == _ep_target:
			# En passant: the captured pawn sits behind the target square.
			var me := ChessMove.new()
			me.from = from
			me.to = cap
			me.is_capture = true
			me.is_en_passant = true
			me.captured_square = Vector2i(cap.x, from.y)
			out.append(me)


func _add_promotions(from: Vector2i, to: Vector2i, is_capture: bool, captured_square: Vector2i, out: Array) -> void:
	for promo in [ChessTypes.Piece.QUEEN, ChessTypes.Piece.ROOK, ChessTypes.Piece.BISHOP, ChessTypes.Piece.KNIGHT]:
		var m := ChessMove.new()
		m.from = from
		m.to = to
		m.promotion = promo
		m.is_capture = is_capture
		m.captured_square = captured_square
		out.append(m)


func _add_step_moves(from: Vector2i, color: int, deltas: Array, out: Array) -> void:
	for d in deltas:
		var to: Vector2i = from + d
		if not _in_bounds(to):
			continue
		var code := _code_at(to)
		if code == EMPTY:
			var m := ChessMove.new()
			m.from = from
			m.to = to
			out.append(m)
		elif _color_of(code) != color:
			var mc := ChessMove.new()
			mc.from = from
			mc.to = to
			mc.is_capture = true
			mc.captured_square = to
			out.append(mc)


func _add_slide_moves(from: Vector2i, color: int, dirs: Array, out: Array) -> void:
	for dir in dirs:
		var cur: Vector2i = from + dir
		while _in_bounds(cur):
			var code := _code_at(cur)
			if code == EMPTY:
				var m := ChessMove.new()
				m.from = from
				m.to = cur
				out.append(m)
			else:
				if _color_of(code) != color:
					var mc := ChessMove.new()
					mc.from = from
					mc.to = cur
					mc.is_capture = true
					mc.captured_square = cur
					out.append(mc)
				break
			cur += dir


func _add_castle_moves(color: int, out: Array) -> void:
	var enemy := 1 - color
	if color == ChessTypes.PieceColor.WHITE:
		var king_sq := Vector2i(4, 0)
		# King must actually be on its home square and not in check.
		if _code_at(king_sq) != ChessBoard._pack(color, ChessTypes.Piece.KING):
			return
		if _is_square_attacked(king_sq, enemy):
			return
		# King-side: f1,g1 empty; king passes e1->f1->g1 all unattacked.
		if _wk_castle:
			if _code_at(Vector2i(5, 0)) == EMPTY and _code_at(Vector2i(6, 0)) == EMPTY:
				if _code_at(Vector2i(7, 0)) == ChessBoard._pack(color, ChessTypes.Piece.ROOK):
					if not _is_square_attacked(Vector2i(5, 0), enemy) and not _is_square_attacked(Vector2i(6, 0), enemy):
						_append_castle(king_sq, Vector2i(6, 0), out)
		# Queen-side: b1,c1,d1 empty; king passes e1->d1->c1 unattacked.
		if _wq_castle:
			if _code_at(Vector2i(1, 0)) == EMPTY and _code_at(Vector2i(2, 0)) == EMPTY and _code_at(Vector2i(3, 0)) == EMPTY:
				if _code_at(Vector2i(0, 0)) == ChessBoard._pack(color, ChessTypes.Piece.ROOK):
					if not _is_square_attacked(Vector2i(3, 0), enemy) and not _is_square_attacked(Vector2i(2, 0), enemy):
						_append_castle(king_sq, Vector2i(2, 0), out)
	else:
		var king_sq_b := Vector2i(4, 7)
		if _code_at(king_sq_b) != ChessBoard._pack(color, ChessTypes.Piece.KING):
			return
		if _is_square_attacked(king_sq_b, enemy):
			return
		if _bk_castle:
			if _code_at(Vector2i(5, 7)) == EMPTY and _code_at(Vector2i(6, 7)) == EMPTY:
				if _code_at(Vector2i(7, 7)) == ChessBoard._pack(color, ChessTypes.Piece.ROOK):
					if not _is_square_attacked(Vector2i(5, 7), enemy) and not _is_square_attacked(Vector2i(6, 7), enemy):
						_append_castle(king_sq_b, Vector2i(6, 7), out)
		if _bq_castle:
			if _code_at(Vector2i(1, 7)) == EMPTY and _code_at(Vector2i(2, 7)) == EMPTY and _code_at(Vector2i(3, 7)) == EMPTY:
				if _code_at(Vector2i(0, 7)) == ChessBoard._pack(color, ChessTypes.Piece.ROOK):
					if not _is_square_attacked(Vector2i(3, 7), enemy) and not _is_square_attacked(Vector2i(2, 7), enemy):
						_append_castle(king_sq_b, Vector2i(2, 7), out)


func _append_castle(from: Vector2i, to: Vector2i, out: Array) -> void:
	var m := ChessMove.new()
	m.from = from
	m.to = to
	m.is_castle = true
	out.append(m)


## All pseudo-legal moves for the side to move (may leave own king in check).
func _generate_pseudo_moves() -> Array:
	var out: Array = []
	var color := _side
	for i in 64:
		var code := _sq[i]
		if code == EMPTY or _color_of(code) != color:
			continue
		var from := Vector2i(i % 8, i / 8)
		match _piece_of(code):
			ChessTypes.Piece.PAWN:
				_add_pawn_moves(from, color, out)
			ChessTypes.Piece.KNIGHT:
				_add_step_moves(from, color, _KNIGHT_DELTAS, out)
			ChessTypes.Piece.KING:
				_add_step_moves(from, color, _KING_DELTAS, out)
			ChessTypes.Piece.BISHOP:
				_add_slide_moves(from, color, _BISHOP_DIRS, out)
			ChessTypes.Piece.ROOK:
				_add_slide_moves(from, color, _ROOK_DIRS, out)
			ChessTypes.Piece.QUEEN:
				_add_slide_moves(from, color, _BISHOP_DIRS, out)
				_add_slide_moves(from, color, _ROOK_DIRS, out)
	_add_castle_moves(color, out)
	return out

# --- legal move generation ----------------------------------------------------

func generate_legal_moves() -> Array[ChessMove]:
	var legal: Array[ChessMove] = []
	var mover := _side
	for m in _generate_pseudo_moves():
		make_move(m)
		# After make_move, _side has flipped; the mover's king must be safe.
		if not is_in_check(mover):
			legal.append(m)
		_unmake_move()
	return legal

# --- make / unmake ------------------------------------------------------------

func make_move(move: ChessMove) -> void:
	# Snapshot the state needed to unmake.
	var undo := {
		"from": move.from,
		"to": move.to,
		"moved_code": _code_at(move.from),
		"captured_code": EMPTY,
		"captured_square": move.captured_square,
		"ep_target": _ep_target,
		"wk": _wk_castle, "wq": _wq_castle, "bk": _bk_castle, "bq": _bq_castle,
		"halfmove": _halfmove_clock,
		"fullmove": _fullmove_number,
		"promotion": move.promotion,
		"is_castle": move.is_castle,
		"is_en_passant": move.is_en_passant,
		"rook_from": Vector2i(-1, -1),
		"rook_to": Vector2i(-1, -1),
	}

	var color := _color_of(undo["moved_code"])
	var piece := _piece_of(undo["moved_code"])

	# Record any captured piece (normal or en passant).
	if move.captured_square.x != -1:
		undo["captured_code"] = _code_at(move.captured_square)

	# Halfmove clock: reset on pawn move or capture.
	if piece == ChessTypes.Piece.PAWN or move.is_capture:
		_halfmove_clock = 0
	else:
		_halfmove_clock += 1

	# Remove captured piece (do this before writing to `to`, since for en
	# passant the captured square differs from `to`).
	if move.captured_square.x != -1:
		_set_code(move.captured_square, EMPTY)

	# Move the piece.
	_set_code(move.from, EMPTY)
	if move.promotion != -1:
		_set_code(move.to, ChessBoard._pack(color, move.promotion))
	else:
		_set_code(move.to, undo["moved_code"])

	# Castling: move the rook too.
	if move.is_castle:
		var rank := move.from.y
		if move.to.x == 6:   # king-side
			var rf := Vector2i(7, rank)
			var rt := Vector2i(5, rank)
			_set_code(rt, _code_at(rf))
			_set_code(rf, EMPTY)
			undo["rook_from"] = rf
			undo["rook_to"] = rt
		else:                # queen-side (to.x == 2)
			var rf2 := Vector2i(0, rank)
			var rt2 := Vector2i(3, rank)
			_set_code(rt2, _code_at(rf2))
			_set_code(rf2, EMPTY)
			undo["rook_from"] = rf2
			undo["rook_to"] = rt2

	# Update en-passant target: only set on a double pawn push.
	_ep_target = Vector2i(-1, -1)
	if piece == ChessTypes.Piece.PAWN and abs(move.to.y - move.from.y) == 2:
		_ep_target = Vector2i(move.from.x, (move.from.y + move.to.y) / 2)

	# Update castling rights.
	_update_castling_rights(move, color, piece)

	# Fullmove number increments after Black moves.
	if color == ChessTypes.PieceColor.BLACK:
		_fullmove_number += 1

	# Flip side.
	_side = 1 - _side

	_history.append(undo)


func _update_castling_rights(move: ChessMove, color: int, piece: int) -> void:
	# Lose rights if king moves.
	if piece == ChessTypes.Piece.KING:
		if color == ChessTypes.PieceColor.WHITE:
			_wk_castle = false
			_wq_castle = false
		else:
			_bk_castle = false
			_bq_castle = false

	# Lose rights if a rook leaves its home square.
	if move.from == Vector2i(0, 0):
		_wq_castle = false
	elif move.from == Vector2i(7, 0):
		_wk_castle = false
	elif move.from == Vector2i(0, 7):
		_bq_castle = false
	elif move.from == Vector2i(7, 7):
		_bk_castle = false

	# Lose rights if a rook is captured on its home square.
	if move.captured_square == Vector2i(0, 0):
		_wq_castle = false
	elif move.captured_square == Vector2i(7, 0):
		_wk_castle = false
	elif move.captured_square == Vector2i(0, 7):
		_bq_castle = false
	elif move.captured_square == Vector2i(7, 7):
		_bk_castle = false


func _unmake_move() -> void:
	var undo = _history.pop_back()

	# Flip side back.
	_side = 1 - _side

	# Restore clocks and rights.
	_ep_target = undo["ep_target"]
	_wk_castle = undo["wk"]
	_wq_castle = undo["wq"]
	_bk_castle = undo["bk"]
	_bq_castle = undo["bq"]
	_halfmove_clock = undo["halfmove"]
	_fullmove_number = undo["fullmove"]

	# Restore the moved piece to its origin (undo promotion automatically since
	# we stored the original moved_code).
	_set_code(undo["from"], undo["moved_code"])
	_set_code(undo["to"], EMPTY)

	# Undo rook move for castling.
	if undo["is_castle"]:
		var rf = undo["rook_from"]
		var rt = undo["rook_to"]
		_set_code(rf, _code_at(rt))
		_set_code(rt, EMPTY)

	# Restore any captured piece to its square.
	var cap_sq = undo["captured_square"]
	if cap_sq.x != -1:
		_set_code(cap_sq, undo["captured_code"])

# --- status -------------------------------------------------------------------

func status() -> String:
	if _is_insufficient_material():
		return "draw"
	var has_moves := generate_legal_moves().size() > 0
	if has_moves:
		return "ongoing"
	if is_in_check(_side):
		return "checkmate"
	return "stalemate"


func _is_insufficient_material() -> bool:
	# Detect K vs K, and K+single minor (bishop or knight) vs K.
	var minors := 0
	for i in 64:
		var code := _sq[i]
		if code == EMPTY:
			continue
		match _piece_of(code):
			ChessTypes.Piece.KING:
				pass
			ChessTypes.Piece.KNIGHT, ChessTypes.Piece.BISHOP:
				minors += 1
			_:
				# Any pawn, rook or queen means material is sufficient.
				return false
	return minors <= 1
