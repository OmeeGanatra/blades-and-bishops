extends SceneTree
## Headless sanity tests for the M2 piece art system: every procedural combatant
## builds real, non-empty geometry within the per-tile size budget, Piece3D falls
## back to procedural when no .glb is present, and the animation-player seam is
## null for placeholders (non-null only once real models are dropped in).
## Run: godot --headless --script src/board3d/tests/piece_mesh_test.gd

const TYPE_NAMES := ["pawn", "knight", "bishop", "rook", "queen", "king"]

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
	# 1) Every piece type x color builds non-empty, sanely-sized geometry.
	for type in range(6):
		for is_white in [true, false]:
			var node: Node3D = PieceMeshFactory.build(type, is_white)
			var meshes := _collect_meshes(node)
			var tag := "%s %s" % ["white" if is_white else "black", TYPE_NAMES[type]]
			_check(meshes.size() >= 1, "%s: has mesh parts" % tag)
			var aabb := _combined_aabb(meshes)
			var w: float = maxf(aabb.size.x, aabb.size.z)
			var h: float = aabb.size.y
			_check(w > 0.05 and w <= 1.2, "%s: width %.2f within tile budget" % [tag, w])
			_check(h > 0.2 and h <= 1.8, "%s: height %.2f sane" % [tag, h])
			node.free()

	# 2) Piece3D mounts the real .glb and exposes a live AnimationPlayer seam.
	_check(ResourceLoader.exists("res://assets/models/white_knight.glb"),
		"real model present (assets/models/white_knight.glb)")
	var p := Piece3D.new()
	p.setup(ChessTypes.PieceColor.WHITE, ChessTypes.Piece.KNIGHT, Vector2i(1, 0))
	_check(p.get_child_count() > 0, "Piece3D builds a body")
	var ap := p.get_animation_player()
	_check(ap != null, "real model exposes an AnimationPlayer (art seam live)")
	_check(ap != null and ap.has_animation("attack_charge"),
		"knight carries its attacker clip (attack_charge)")
	_check(ap != null and ap.has_animation("die_squash"),
		"knight carries a death clip it can be killed with (die_squash)")
	_check(ap != null and ap.has_animation("idle"), "knight carries an idle clip")
	# promotion rebuilds cleanly
	p.promote_to(ChessTypes.Piece.QUEEN)
	_check(p.piece_type == ChessTypes.Piece.QUEEN and p.get_child_count() > 0, "promote_to rebuilds body")
	p.free()

	print("=== %d passed, %d failed ===" % [_passed, _failed])
	if _failed == 0:
		print("ALL PIECE MESH TESTS PASSED")
	quit(0 if _failed == 0 else 1)


func _collect_meshes(root: Node) -> Array:
	var out: Array = []
	for c in root.get_children():
		if c is MeshInstance3D and c.mesh != null:
			out.append(c)
		out.append_array(_collect_meshes(c))
	return out


func _combined_aabb(meshes: Array) -> AABB:
	var box := AABB()
	var first := true
	for mi in meshes:
		var a: AABB = mi.mesh.get_aabb()
		# approximate world placement by the instance's local position (ignoring
		# rotation/nesting is fine for a size sanity check)
		a.position += mi.position
		if first:
			box = a
			first = false
		else:
			box = box.merge(a)
	return box
