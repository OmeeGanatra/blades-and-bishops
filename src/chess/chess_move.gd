class_name ChessMove
extends RefCounted

## A single chess move. Coordinates are Vector2i(file, rank).
## `promotion` holds a ChessTypes.Piece value (QUEEN/ROOK/BISHOP/KNIGHT) or -1.
## `captured_square` is the square the captured piece occupies. For a normal
## capture this equals `to`; for en passant it is the square of the pawn being
## captured (differs from `to`). It is Vector2i(-1, -1) when nothing is captured.

var from: Vector2i
var to: Vector2i
var promotion: int = -1        # ChessTypes.Piece or -1
var is_capture: bool = false
var is_castle: bool = false
var is_en_passant: bool = false
var captured_square: Vector2i = Vector2i(-1, -1)


static func _file_to_char(file: int) -> String:
	return String.chr("a".unicode_at(0) + file)


static func _square_to_uci(sq: Vector2i) -> String:
	# rank stored 0..7 maps to '1'..'8'
	return _file_to_char(sq.x) + str(sq.y + 1)


## Long-algebraic UCI string, e.g. "e2e4", "e7e8q", "e1g1" (castle).
func to_uci() -> String:
	var s := _square_to_uci(from) + _square_to_uci(to)
	if promotion != -1:
		match promotion:
			ChessTypes.Piece.QUEEN:
				s += "q"
			ChessTypes.Piece.ROOK:
				s += "r"
			ChessTypes.Piece.BISHOP:
				s += "b"
			ChessTypes.Piece.KNIGHT:
				s += "n"
	return s
