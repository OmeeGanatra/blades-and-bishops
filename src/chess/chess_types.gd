class_name ChessTypes
extends RefCounted

## Shared enums for the chess engine.
## Coordinates are Vector2i(file, rank): file 0..7 == a..h, rank 0..7 == 1..8.
## White home rank is 0 (pawns on rank 1); Black home rank is 7 (pawns on rank 6).

# NOTE: named PieceColor, not Color — "Color" collides with Godot's built-in type.
enum PieceColor {
	WHITE = 0,
	BLACK = 1,
}

enum Piece {
	PAWN,
	KNIGHT,
	BISHOP,
	ROOK,
	QUEEN,
	KING,
}
