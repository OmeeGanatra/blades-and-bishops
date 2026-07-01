extends Node3D
## Piece3D — one chess piece in the world.
##
## For now the mesh is built from primitives so every piece type has a distinct,
## readable silhouette with zero art assets. When real 3D models land (see
## docs/ASSET_PIPELINE.md), _rebuild() is the ONE place that swaps a primitive
## for an imported .glb + AnimationPlayer — nothing else needs to change.
class_name Piece3D

var piece_color: int
var piece_type: int
var board_square: Vector2i


func setup(color: int, type: int, square: Vector2i) -> void:
	piece_color = color
	piece_type = type
	board_square = square
	_rebuild()


## Rebuild the visual. Called on setup and after a pawn promotion.
func promote_to(type: int) -> void:
	piece_type = type
	_rebuild()


func _rebuild() -> void:
	for c in get_children():
		c.queue_free()

	var mat := StandardMaterial3D.new()
	if piece_color == ChessTypes.PieceColor.WHITE:
		mat.albedo_color = Color(0.90, 0.89, 0.85)
		mat.metallic = 0.15
		mat.roughness = 0.45
	else:
		mat.albedo_color = Color(0.11, 0.11, 0.14)
		mat.metallic = 0.25
		mat.roughness = 0.40

	for part in _mesh_parts(piece_type):
		var mi := MeshInstance3D.new()
		mi.mesh = part["mesh"]
		mi.position = part["pos"]
		if part.has("rot"):
			mi.rotation = part["rot"]
		mi.material_override = mat
		add_child(mi)


## Returns an array of {mesh, pos, rot?} primitive parts forming a silhouette.
func _mesh_parts(type: int) -> Array:
	var parts: Array = []
	# Shared base for every piece.
	parts.append({"mesh": _cyl(0.30, 0.30, 0.12), "pos": Vector3(0, 0.06, 0)})

	match type:
		ChessTypes.Piece.PAWN:
			parts.append({"mesh": _cyl(0.20, 0.24, 0.12), "pos": Vector3(0, 0.18, 0)})
			parts.append({"mesh": _sphere(0.16), "pos": Vector3(0, 0.36, 0)})

		ChessTypes.Piece.KNIGHT:
			parts.append({"mesh": _cyl(0.18, 0.22, 0.20), "pos": Vector3(0, 0.22, 0)})
			# A leaning "head" block to suggest a horse.
			parts.append({"mesh": _box(0.20, 0.34, 0.16), "pos": Vector3(0.02, 0.48, 0.04),
				"rot": Vector3(deg_to_rad(-28), 0, 0)})
			parts.append({"mesh": _box(0.16, 0.12, 0.22), "pos": Vector3(0.02, 0.60, 0.14)})

		ChessTypes.Piece.BISHOP:
			parts.append({"mesh": _cyl(0.02, 0.22, 0.52), "pos": Vector3(0, 0.42, 0)})
			parts.append({"mesh": _sphere(0.09), "pos": Vector3(0, 0.72, 0)})

		ChessTypes.Piece.ROOK:
			parts.append({"mesh": _box(0.40, 0.42, 0.40), "pos": Vector3(0, 0.34, 0)})
			# Four crenellations on top.
			for off in [Vector3(0.12, 0, 0.12), Vector3(-0.12, 0, 0.12),
					Vector3(0.12, 0, -0.12), Vector3(-0.12, 0, -0.12)]:
				parts.append({"mesh": _box(0.10, 0.12, 0.10), "pos": Vector3(off.x, 0.60, off.z)})

		ChessTypes.Piece.QUEEN:
			parts.append({"mesh": _cyl(0.10, 0.26, 0.62), "pos": Vector3(0, 0.44, 0)})
			parts.append({"mesh": _sphere(0.15), "pos": Vector3(0, 0.82, 0)})
			parts.append({"mesh": _sphere(0.07), "pos": Vector3(0, 0.96, 0)})

		ChessTypes.Piece.KING:
			parts.append({"mesh": _cyl(0.12, 0.26, 0.66), "pos": Vector3(0, 0.46, 0)})
			parts.append({"mesh": _cyl(0.18, 0.20, 0.10), "pos": Vector3(0, 0.82, 0)})
			# A cross crown.
			parts.append({"mesh": _box(0.08, 0.28, 0.08), "pos": Vector3(0, 1.00, 0)})
			parts.append({"mesh": _box(0.20, 0.08, 0.08), "pos": Vector3(0, 1.02, 0)})

	return parts


func _cyl(top_r: float, bottom_r: float, height: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top_r
	m.bottom_radius = bottom_r
	m.height = height
	m.radial_segments = 16
	return m


func _box(x: float, y: float, z: float) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = Vector3(x, y, z)
	return m


func _sphere(r: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 16
	m.rings = 8
	return m
