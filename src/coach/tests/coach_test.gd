extends SceneTree
## Headless functional test for the coaching brain: the analyzer finds the free
## material win, the classifier grades the best move "best" and a move that throws
## the win away as a mistake/blunder, board_before is never mutated, and the whole
## thing is safe to run on a background thread.
## Run: godot --headless --script src/coach/tests/coach_test.gd
##
## Position: White Ke1, Qd1; Black Ke8, Nd5. White to move.
## Qd1xd5 wins the knight for free (undefended). Any passive queen move forfeits it.

const FEN := "4k3/8/8/3n4/8/8/8/3QK3 w - - 0 1"
const D5 := Vector2i(3, 4) # knight square (best move's destination)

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
	var coach := CoachService.new()
	coach.think_ms = 400

	var board := ChessBoard.from_fen(FEN)

	# --- hint ---
	var h: CoachReport = coach.hint(board)
	_check(h != null and h.best_move != null, "hint returns a best move")
	_check(h.best_move != null and h.best_move.to == D5, "hint suggests capturing the free knight on d5")
	_check(h.classification == "hint", "hint classification is 'hint'")
	_check(h.explanation != "", "hint includes an explanation")

	# --- review the best move -> "best" ---
	var best := _match_on(board, "d1d5")
	var fen_before := board.to_fen()
	var r_best: CoachReport = coach.review_move(board, best)
	_check(board.to_fen() == fen_before, "review_move does not mutate board_before")
	_check(r_best != null and r_best.classification == "best", "capturing the free knight grades 'best'")
	_check(r_best.loss <= 20, "best move has ~zero loss (got %d)" % r_best.loss)

	# --- review a passive move that throws away the free knight ---
	var bad := _match_on(board, "d1d2")
	var r_bad: CoachReport = coach.review_move(board, bad)
	_check(r_bad.loss >= 200, "passing up the free knight loses >=200cp (got %d)" % r_bad.loss)
	_check(r_bad.classification == "mistake" or r_bad.classification == "blunder",
		"passive move graded mistake/blunder (got %s)" % r_bad.classification)
	_check(r_bad.best_move != null and r_bad.best_move.to == D5, "coach still points to the knight capture")
	_check(r_bad.explanation != "", "graded move includes an explanation")

	# --- thread safety ---
	var holder: Array = [null]
	var t := Thread.new()
	t.start(_thread_review.bind(FEN, "d1d2", holder))
	while t.is_alive():
		await process_frame
	t.wait_to_finish()
	_check(holder[0] != null, "review_move runs on a background thread")

	print("=== %d passed, %d failed ===" % [_passed, _failed])
	if _failed == 0:
		print("ALL COACH TESTS PASSED")
	quit(0 if _failed == 0 else 1)


func _thread_review(fen: String, uci: String, holder: Array) -> void:
	var b := ChessBoard.from_fen(fen)
	holder[0] = CoachService.new().review_move(b, _match_on(ChessBoard.from_fen(fen), uci))


func _match_on(board: ChessBoard, uci: String) -> ChessMove:
	var from := Vector2i(uci.unicode_at(0) - 97, uci.unicode_at(1) - 49)
	var to := Vector2i(uci.unicode_at(2) - 97, uci.unicode_at(3) - 49)
	for m in board.generate_legal_moves():
		if m.from == from and m.to == to:
			return m
	return null
