extends SceneTree
## Art-seam test: with real .glb models in assets/models/, a capture must drive
## the models' OWN AnimationPlayer clips (attacker signature + matchup death
## clip), not the Tween placeholder clash. Guards the drop-in contract so a
## rename or a bad export is caught before it silently downgrades battles.
## Run: godot --headless --script src/board3d/tests/real_model_battle_test.gd

var _passed := 0
var _failed := 0
var _impacts := 0
var _finished := false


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
	await process_frame
	anim.battle_impact.connect(func(_p: Vector3, _t: int) -> void: _impacts += 1)
	anim.capture_finished.connect(func(_d: Node3D) -> void: _finished = true)

	# Knight takes pawn — the marquee "cavalry tramples pawn" matchup, which asks
	# for attack_charge on the attacker and die_squash on the defender.
	var atk := Piece3D.new()
	atk.setup(ChessTypes.PieceColor.WHITE, ChessTypes.Piece.KNIGHT, Vector2i(3, 2))
	atk.position = Vector3(0, 0, 1.0)
	root.add_child(atk)
	var def := Piece3D.new()
	def.setup(ChessTypes.PieceColor.BLACK, ChessTypes.Piece.PAWN, Vector2i(3, 3))
	def.position = Vector3(0, 0, 0.0)
	root.add_child(def)
	await process_frame

	var atk_player := atk.get_animation_player()
	var def_player := def.get_animation_player()
	_check(atk_player != null, "attacker model exposes an AnimationPlayer")
	_check(def_player != null, "defender model exposes an AnimationPlayer")

	# Run the capture and sample what each model actually plays while it runs.
	var seen_atk := ""
	var seen_def := ""
	anim.speed_scale = 2.0
	anim.play_capture(atk, def, ChessTypes.Piece.KNIGHT, ChessTypes.Piece.PAWN)
	var guard := 0
	while not _finished and guard < 3000:
		if atk_player != null and atk_player.is_playing() and atk_player.current_animation != "idle":
			seen_atk = atk_player.current_animation
		if def_player != null and def_player.is_playing() and def_player.current_animation != "idle":
			seen_def = def_player.current_animation
		await process_frame
		guard += 1

	_check(_finished, "capture completed")
	_check(seen_atk == "attack_charge",
		"attacker drove its real clip (expected attack_charge, saw '%s')" % seen_atk)
	_check(seen_def == "die_squash",
		"defender drove its real death clip (expected die_squash, saw '%s')" % seen_def)
	_check(_impacts == 1, "battle_impact still fires exactly once on the real path")

	atk.free()
	def.free()
	anim.free()
	print("=== %d passed, %d failed ===" % [_passed, _failed])
	if _failed == 0:
		print("ALL REAL-MODEL BATTLE TESTS PASSED")
	quit(1 if _failed > 0 else 0)
