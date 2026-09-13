extends SceneTree
## Headless functional test for the M3 battle system: a capture drives the
## animator to completion, emitting battle_impact exactly once (haptic/SFX hook)
## and capture_finished exactly once (free-the-defender hook), on both the
## placeholder path and instant mode — all without any real model present.
## Run: godot --headless --script src/board3d/tests/battle_animator_test.gd

var _passed := 0
var _failed := 0
var _impacts := 0
var _finishes := 0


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
	var root := get_root()

	var anim := BattleAnimator.new()
	root.add_child(anim)
	await process_frame # let _ready() register the matchups
	anim.battle_impact.connect(func(_pos: Vector3, _t: int) -> void: _impacts += 1)
	anim.capture_finished.connect(func(_d: Node3D) -> void: _finishes += 1)

	# --- Placeholder path (no real AnimationPlayers), sped up for the test. ---
	anim.speed_scale = 3.0
	anim.instant = false
	var atk := Node3D.new(); atk.position = Vector3(0, 0, 3.0); root.add_child(atk)
	var def := Node3D.new(); def.position = Vector3(0, 0, 2.0); root.add_child(def)
	await anim.play_capture(atk, def, ChessTypes.Piece.KNIGHT, ChessTypes.Piece.PAWN)
	await process_frame # flush deferred capture_finished
	_check(_finishes == 1, "placeholder: capture_finished emitted once")
	_check(_impacts == 1, "placeholder: battle_impact emitted once")
	atk.free(); def.free()

	# --- Instant mode completes and still signals the caller to free the loser. ---
	_impacts = 0
	_finishes = 0
	anim.instant = true
	var a2 := Node3D.new(); a2.position = Vector3(0, 0, 3.0); root.add_child(a2)
	var d2 := Node3D.new(); d2.position = Vector3(0, 0, 2.0); root.add_child(d2)
	await anim.play_capture(a2, d2, ChessTypes.Piece.QUEEN, ChessTypes.Piece.ROOK)
	await process_frame
	_check(_finishes == 1, "instant: capture_finished emitted once")
	a2.free(); d2.free()

	anim.free()
	print("=== %d passed, %d failed ===" % [_passed, _failed])
	if _failed == 0:
		print("ALL BATTLE ANIMATOR TESTS PASSED")
	quit(0 if _failed == 0 else 1)
