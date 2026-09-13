extends SceneTree

## Headless test runner for the chess engine.
## Run with:  godot --headless --script src/chess/tests/run_tests.gd
##
## Asserts perft node counts from the start position, checkmate / stalemate
## detection, and correct generation of en passant, promotion and castling
## (including the rule that castling is forbidden through/into/out of check and
## when squares are occupied). Prints PASS/FAIL per check and exits with code 0
## on all-pass, 1 otherwise.

var _failures: int = 0
var _checks: int = 0


func _check(name: String, ok: bool) -> void:
	_checks += 1
	if ok:
		print("PASS: %s" % name)
	else:
		_failures += 1
		print("FAIL: %s" % name)


func _check_eq(name: String, got, expected) -> void:
	_check("%s (got %s, expected %s)" % [name, str(got), str(expected)], got == expected)


## Standard perft: counts leaf nodes at the given depth.
func _perft(board: ChessBoard, depth: int) -> int:
	if depth == 0:
		return 1
	var nodes := 0
	for m in board.generate_legal_moves():
		board.make_move(m)
		nodes += _perft(board, depth - 1)
		board._unmake_move()
	return nodes


## Does the move list contain a move from->to (optionally with a promotion)?
func _has_move(moves: Array, uci: String) -> bool:
	for m in moves:
		if m.to_uci() == uci:
			return true
	return false


func _initialize() -> void:
	print("=== Chess engine tests ===")

	_test_fen_roundtrip()
	_test_perft()
	_test_fools_mate()
	_test_stalemate()
	_test_en_passant()
	_test_promotion()
	_test_castling()

	print("=== %d/%d checks passed ===" % [_checks - _failures, _checks])
	if _failures == 0:
		print("ALL TESTS PASSED")
		quit(0)
	else:
		print("%d CHECK(S) FAILED" % _failures)
		quit(1)


func _test_fen_roundtrip() -> void:
	var start := "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1"
	var board := ChessBoard.from_fen(start)
	_check_eq("FEN round-trip (start)", board.to_fen(), start)

	var mid := "r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1"
	_check_eq("FEN round-trip (castling pos)", ChessBoard.from_fen(mid).to_fen(), mid)


func _test_perft() -> void:
	var board := ChessBoard.new_standard()
	_check_eq("perft(1)", _perft(board, 1), 20)
	_check_eq("perft(2)", _perft(board, 2), 400)
	_check_eq("perft(3)", _perft(board, 3), 8902)
	_check_eq("perft(4)", _perft(board, 4), 197281)


func _test_fools_mate() -> void:
	# 1. f3 e5 2. g4 Qh4#
	var board := ChessBoard.new_standard()
	_apply_uci(board, "f2f3")
	_apply_uci(board, "e7e5")
	_apply_uci(board, "g2g4")
	_apply_uci(board, "d8h4")
	_check_eq("fool's mate -> checkmate", board.status(), "checkmate")


func _test_stalemate() -> void:
	# Classic stalemate: Black king on a8, White king c6, White queen b6, Black to move.
	var board := ChessBoard.from_fen("k7/8/1QK5/8/8/8/8/8 b - - 0 1")
	_check_eq("stalemate FEN -> stalemate", board.status(), "stalemate")


func _test_en_passant() -> void:
	# White pawn e5, Black plays d7-d5, giving White exd6 e.p.
	var board := ChessBoard.from_fen("rnbqkbnr/ppp1pppp/8/3pP3/8/8/PPPP1PPP/RNBQKBNR w KQkq d6 0 3")
	var moves := board.generate_legal_moves()
	_check("en passant e5xd6 generated", _has_move(moves, "e5d6"))
	# Confirm the ep move is flagged and removes the correct pawn.
	var ep_move: ChessMove = null
	for m in moves:
		if m.to_uci() == "e5d6":
			ep_move = m
	_check("en passant move flagged is_en_passant", ep_move != null and ep_move.is_en_passant)
	if ep_move != null:
		board.make_move(ep_move)
		_check("en passant removes captured pawn on d5", board.piece_type_at(Vector2i(3, 4)) == -1)
		_check("en passant pawn arrives on d6", board.piece_type_at(Vector2i(3, 5)) == ChessTypes.Piece.PAWN)


func _test_promotion() -> void:
	# White pawn on a7 promotes.
	var board := ChessBoard.from_fen("8/P6k/8/8/8/8/8/7K w - - 0 1")
	var moves := board.generate_legal_moves()
	_check("promotion to queen (a7a8q)", _has_move(moves, "a7a8q"))
	_check("promotion to rook (a7a8r)", _has_move(moves, "a7a8r"))
	_check("promotion to bishop (a7a8b)", _has_move(moves, "a7a8b"))
	_check("promotion to knight (a7a8n)", _has_move(moves, "a7a8n"))


func _test_castling() -> void:
	# Both sides available: white to move, empty between king and both rooks.
	var board := ChessBoard.from_fen("r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1")
	var moves := board.generate_legal_moves()
	_check("white king-side castle (e1g1)", _has_move(moves, "e1g1"))
	_check("white queen-side castle (e1c1)", _has_move(moves, "e1c1"))

	# Black to move variant.
	var board_b := ChessBoard.from_fen("r3k2r/8/8/8/8/8/8/R3K2R b KQkq - 0 1")
	var moves_b := board_b.generate_legal_moves()
	_check("black king-side castle (e8g8)", _has_move(moves_b, "e8g8"))
	_check("black queen-side castle (e8c8)", _has_move(moves_b, "e8c8"))

	# Occupied square blocks castling: knight on g1 blocks king-side.
	var occ := ChessBoard.from_fen("r3k2r/8/8/8/8/8/8/R3K1NR w KQkq - 0 1")
	_check("king-side blocked by occupied square", not _has_move(occ.generate_legal_moves(), "e1g1"))

	# Castling INTO check: enemy rook attacks g1 -> king-side forbidden.
	var into := ChessBoard.from_fen("4k1r1/8/8/8/8/8/8/R3K2R w KQ - 0 1")
	_check("castling into check forbidden (g1 attacked)", not _has_move(into.generate_legal_moves(), "e1g1"))

	# Castling THROUGH check: enemy rook attacks f1 -> king-side forbidden.
	var through := ChessBoard.from_fen("5rk1/8/8/8/8/8/8/R3K2R w KQ - 0 1")
	_check("castling through check forbidden (f1 attacked)", not _has_move(through.generate_legal_moves(), "e1g1"))

	# Castling OUT of check: king in check -> no castling at all.
	var out_of := ChessBoard.from_fen("4r1k1/8/8/8/8/8/8/R3K2R w KQ - 0 1")
	var out_moves := out_of.generate_legal_moves()
	_check("castling out of check forbidden (king-side)", not _has_move(out_moves, "e1g1"))
	_check("castling out of check forbidden (queen-side)", not _has_move(out_moves, "e1c1"))


func _apply_uci(board: ChessBoard, uci: String) -> void:
	for m in board.generate_legal_moves():
		if m.to_uci() == uci:
			board.make_move(m)
			return
	push_error("No legal move matching %s" % uci)
