extends Node3D
## Board3D — the physical 8x8 board in world space.
##
## Built procedurally so it works with zero art assets. Owns the mapping between
## logical chess squares (Vector2i(file, rank)) and 3D world positions, and draws
## the selection / legal-move highlight markers.
##
## Coordinate convention (matches the engine contract):
##   file 0..7 == a..h  -> world X
##   rank 0..7 == 1..8   -> world -Z  (so White's back rank sits toward +Z / the camera)
class_name Board3D

const TILE: float = 1.0
const LIGHT_SQUARE := Color(0.92, 0.86, 0.72)
const DARK_SQUARE := Color(0.36, 0.24, 0.16)

const SELECT_COLOR := Color(0.20, 0.60, 1.00, 0.55)
const MOVE_COLOR := Color(0.25, 1.00, 0.45, 0.80)
const CAPTURE_COLOR := Color(1.00, 0.32, 0.24, 0.85)
const CASTLE_COLOR := Color(0.85, 0.65, 1.00, 0.85)
const ENPASSANT_COLOR := Color(1.00, 0.80, 0.20, 0.85)
const LASTMOVE_COLOR := Color(1.00, 0.85, 0.35, 0.30)

## Transient layer: selection + legal-move markers. Wiped by clear_highlights().
var _highlights: Node3D
## Persistent layer: last-move from/to highlight. NOT wiped by clear_highlights().
var _last_move: Node3D


func _ready() -> void:
	_build_tiles()
	_build_frame()
	_highlights = Node3D.new()
	_highlights.name = "Highlights"
	add_child(_highlights)
	_last_move = Node3D.new()
	_last_move.name = "LastMove"
	add_child(_last_move)


func _build_tiles() -> void:
	var light := StandardMaterial3D.new()
	light.albedo_color = LIGHT_SQUARE
	light.roughness = 0.7
	var dark := StandardMaterial3D.new()
	dark.albedo_color = DARK_SQUARE
	dark.roughness = 0.7

	for file in range(8):
		for rank in range(8):
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(TILE, 0.1, TILE)
			mi.mesh = bm
			# a1 (file 0, rank 0) is a dark square in standard chess.
			mi.material_override = light if (file + rank) % 2 == 1 else dark
			mi.position = board_to_world(Vector2i(file, rank)) - Vector3(0, 0.05, 0)
			add_child(mi)


func _build_frame() -> void:
	# A simple raised border so the board reads as an object, not a floating grid.
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.18, 0.12, 0.08)
	mat.roughness = 0.6
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(TILE * 8 + 0.6, 0.18, TILE * 8 + 0.6)
	mi.mesh = bm
	mi.material_override = mat
	mi.position = Vector3(0, -0.11, 0)
	add_child(mi)


## Logical square -> world position (centre of the tile, at board surface y=0).
func board_to_world(sq: Vector2i) -> Vector3:
	return Vector3((sq.x - 3.5) * TILE, 0.0, -(sq.y - 3.5) * TILE)


## World position -> logical square, or Vector2i(-1, -1) if off the board.
func world_to_board(p: Vector3) -> Vector2i:
	var file := int(round(p.x / TILE + 3.5))
	var rank := int(round(3.5 - p.z / TILE))
	if file < 0 or file > 7 or rank < 0 or rank > 7:
		return Vector2i(-1, -1)
	return Vector2i(file, rank)


## Highlight the selected square plus its legal target squares.
func show_selection(selected: Vector2i, targets: Array) -> void:
	clear_highlights()
	_spawn_marker(selected, Color(0.20, 0.60, 1.00, 0.85), 0.46, 0.03)
	for t in targets:
		_spawn_marker(t, Color(0.25, 1.00, 0.45, 0.75), 0.18, 0.04)


func clear_highlights() -> void:
	if _highlights:
		for c in _highlights.get_children():
			c.queue_free()


func _spawn_marker(sq: Vector2i, col: Color, radius: float, height: float) -> void:
	var mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius
	cyl.height = height
	mi.mesh = cyl
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.emission_enabled = true
	mat.emission = Color(col.r, col.g, col.b)
	mat.emission_energy_multiplier = 0.7
	mi.material_override = mat
	mi.position = board_to_world(sq) + Vector3(0, 0.06, 0)
	_highlights.add_child(mi)
