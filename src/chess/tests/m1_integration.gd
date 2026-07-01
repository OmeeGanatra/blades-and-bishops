extends SceneTree
## Headless integration tests for M1 logic that the scene-boot smoke test can't
## reach: threaded AI (correctness + board integrity), save/resume round-trip,
## GameManager apply/undo, and promotion UCI matching.
## Run: godot --headless --script src/chess/tests/m1_integration.gd

var _passed := 0
var _failed := 0


func _check(cond: bool, name: String) -> void:
	if cond:
		_passed += 1
		print("PASS: ", name)
	else:
		_failed += 1
		print("FAIL: ", name)


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame

	# 1) Threaded AI: returns a legal move and leaves the board exactly as given.
	var board := ChessBoard.new_standard()
	var fen_before := board.to_fen()
	var ai := ChessAI.new()
	var holder: Array = [null]
	var t := Thread.new()
	t.start(func() -> void: holder[0] = ai.choose_move_timed(board, 300))
	while t.is_alive():
		await process_frame
	t.wait_to_finish()
	var mv: ChessMove = holder[0]
	_check(mv != null, "threaded AI returns a move")
	_check(board.to_fen() == fen_before, "AI search leaves the board unchanged")
	_check(mv != null and _is_legal(board, mv), "threaded AI move is legal")

	# 2) SaveGame round-trip.
	SaveGame.clear()
	_check(not SaveGame.has_save(), "no save after clear()")
	var hist := PackedStringArray(["e2e4", "e7e5", "g1f3"])
	SaveGame.save(hist, {"vs_ai": true, "difficulty": 1, "ai_color": 1})
	_check(SaveGame.has_save(), "has_save() after save()")
	var st := SaveGame.load_state()
	_check(st.get("history", PackedStringArray()) == hist, "save history round-trips")
	_check(int(st.get("meta", {}).get("difficulty", -1)) == 1, "save meta round-trips")

	# 3) GameManager apply / undo / resume (instantiate directly, no autoload).
	var gm := GameManager.new()
	gm.start_new_game()
	for uci in ["e2e4", "e7e5", "g1f3"]:
		gm.apply(_match_on(gm.board, uci))
	var fen_3 := gm.board.to_fen()
	_check(gm.move_history.size() == 3, "history has 3 plies after 3 applies")
	gm.vs_ai = false
	gm.undo()
	_check(gm.move_history.size() == 2, "undo() removes one ply in 2-player mode")

	var gm2 := GameManager.new()
	gm2.load_from_uci(PackedStringArray(["e2e4", "e7e5", "g1f3"]), {"vs_ai": true})
	_check(gm2.board.to_fen() == fen_3, "load_from_uci reconstructs the position")
	_check(gm2.move_history.size() == 3, "load_from_uci restores full history")

	# 4) Promotion UCI matching recovers the flagged move.
	var pb := ChessBoard.from_fen("8/P7/8/8/8/8/8/k6K w - - 0 1")
	var pm := _match_on(pb, "a7a8q")
	_check(pm != null and pm.promotion == ChessTypes.Piece.QUEEN, "promotion uci a7a8q matched")

	# Cleanup so the test never pollutes the player's real save slot.
	SaveGame.clear()
	gm.free()
	gm2.free()

	print("=== %d passed, %d failed ===" % [_passed, _failed])
	if _failed == 0:
		print("ALL M1 INTEGRATION TESTS PASSED")
	quit(0 if _failed == 0 else 1)


func _is_legal(board: ChessBoard, mv: ChessMove) -> bool:
	for m in board.generate_legal_moves():
		if m.from == mv.from and m.to == mv.to and m.promotion == mv.promotion:
			return true
	return false


func _match_on(board: ChessBoard, uci: String) -> ChessMove:
	var from := Vector2i(uci.unicode_at(0) - 97, uci.unicode_at(1) - 49)
	var to := Vector2i(uci.unicode_at(2) - 97, uci.unicode_at(3) - 49)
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
