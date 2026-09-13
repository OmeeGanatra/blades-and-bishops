extends SceneTree
## Guards the single source of truth for AI difficulty.
##
## ChessAI._DIFFICULTY_CAPS pairs each level with BOTH a time budget and a depth
## cap. main.gd used to keep its own budget-only table and call
## choose_move_timed() without the depth argument, so every level silently
## searched to the function's default depth and the caps were dead code. These
## checks cover the contract, the depth argument actually being honoured, and
## the view layer resolving through caps_for() rather than restating the numbers.
## Run: godot --headless --script src/chess/tests/ai_difficulty_test.gd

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
	# 1) The published table.
	var want := [[150, 3], [400, 4], [900, 5], [1800, 6]]
	for d in 4:
		var got: Array = ChessAI.caps_for(d)
		_check(got.size() == 2 and got[0] == want[d][0] and got[1] == want[d][1],
			"caps_for(%d) == [%d ms, depth %d]" % [d, want[d][0], want[d][1]])

	# 2) Out-of-range difficulty clamps instead of crashing or returning null.
	_check(ChessAI.caps_for(-5) == want[0], "caps_for(-5) clamps to easiest")
	_check(ChessAI.caps_for(99) == want[3], "caps_for(99) clamps to hardest")

	# 3) Harder must mean more of both, or the levels are not ordered.
	var ordered := true
	for d in 3:
		var a: Array = ChessAI.caps_for(d)
		var b: Array = ChessAI.caps_for(d + 1)
		if b[0] <= a[0] or b[1] <= a[1]:
			ordered = false
	_check(ordered, "budget and depth both increase with difficulty")

	# 4) The depth argument is actually honoured. A one-ply search under a five
	# second budget must return almost immediately; if max_depth were ignored it
	# would burn the whole budget. Deliberately loose so it can't go flaky.
	var ai := ChessAI.new()
	var board := ChessBoard.from_fen("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1")
	var t0 := Time.get_ticks_msec()
	var mv: ChessMove = ai.choose_move_timed(board, 5000, 1)
	var elapsed := Time.get_ticks_msec() - t0
	_check(mv != null, "depth-1 search still returns a move")
	_check(elapsed < 1000, "depth cap bounds the search (%d ms of a 5000 ms budget)" % elapsed)

	# 5) The view layer must not keep a second copy of the numbers.
	var f := FileAccess.open("res://src/main.gd", FileAccess.READ)
	if f == null:
		_check(false, "main.gd is readable")
	else:
		var src := f.get_as_text()
		f.close()
		_check(src.contains("ChessAI.caps_for("),
			"main.gd resolves difficulty through ChessAI.caps_for()")
		_check(not src.contains("func _ai_budget("),
			"main.gd no longer keeps its own budget table")
		_check(not src.contains("choose_move_timed(brd, caps[0])"),
			"main.gd passes the depth cap, not just the budget")

	print("=== %d passed, %d failed ===" % [_passed, _failed])
	if _failed == 0:
		print("ALL AI DIFFICULTY TESTS PASSED")
	quit(1 if _failed > 0 else 0)
