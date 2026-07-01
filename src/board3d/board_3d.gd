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
## Kept for backwards compatibility; main.gd now prefers show_moves().
func show_selection(selected: Vector2i, targets: Array) -> void:
	clear_highlights()
	_spawn_tile_glow(selected, SELECT_COLOR)
	for t in targets:
		_spawn_dot(t, MOVE_COLOR)


## Rich legal-move display for a selected piece.
## `moves` is an Array[ChessMove]. Draws a glowing tile under the selected
## square, then one marker per distinct target square:
##   - quiet move  -> small flat dot
##   - capture     -> hollow ring (torus)
##   - castle      -> ring + inner bar marker
##   - en passant  -> ring + dot marker
## De-duplicates by target square; if ANY move to a square is a capture, the
## capture ring wins so the player always sees the threat.
func show_moves(selected: Vector2i, moves: Array) -> void:
	clear_highlights()
	_spawn_tile_glow(selected, SELECT_COLOR)

	# Aggregate move kinds per target square (promotions share a square).
	var kinds := {}  # Vector2i -> {"capture": bool, "castle": bool, "en_passant": bool}
	for m in moves:
		var to: Vector2i = m.to
		var entry: Dictionary = kinds.get(to, {"capture": false, "castle": false, "en_passant": false})
		if m.is_capture:
			entry["capture"] = true
		if m.is_castle:
			entry["castle"] = true
		if m.is_en_passant:
			entry["en_passant"] = true
		kinds[to] = entry

	for sq in kinds:
		var e: Dictionary = kinds[sq]
		if e["en_passant"]:
			# En passant is a capture with an empty target square: ring + accent dot.
			_spawn_ring(sq, ENPASSANT_COLOR)
			_spawn_dot(sq, ENPASSANT_COLOR)
		elif e["capture"]:
			_spawn_ring(sq, CAPTURE_COLOR)
		elif e["castle"]:
			# Castle destination: ring plus a small bar to distinguish it.
			_spawn_ring(sq, CASTLE_COLOR)
			_spawn_bar(sq, CASTLE_COLOR)
		else:
			_spawn_dot(sq, MOVE_COLOR)


## Persistent subtle highlight of the last move's from/to squares.
## Lives in a separate layer that clear_highlights() does not touch, so it
## stays visible across turns. Replaces any previous last-move highlight.
func set_last_move(from: Vector2i, to: Vector2i) -> void:
	clear_last_move()
	_spawn_tile_glow(from, LASTMOVE_COLOR, _last_move)
	_spawn_tile_glow(to, LASTMOVE_COLOR, _last_move)


func clear_last_move() -> void:
	if _last_move:
		for c in _last_move.get_children():
			c.queue_free()


func clear_highlights() -> void:
	if _highlights:
		for c in _highlights.get_children():
			c.queue_free()


# --- Marker builders -------------------------------------------------------

func _emissive_material(col: Color, energy: float = 0.8) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.emission_enabled = true
	mat.emission = Color(col.r, col.g, col.b)
	mat.emission_energy_multiplier = energy
	# Read on both light and dark tiles regardless of scene lighting.
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	return mat


## Soft glowing overlay covering (most of) a whole tile.
func _spawn_tile_glow(sq: Vector2i, col: Color, layer: Node3D = _highlights) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(TILE * 0.94, 0.02, TILE * 0.94)
	mi.mesh = bm
	mi.material_override = _emissive_material(col, 0.6)
	mi.position = board_to_world(sq) + Vector3(0, 0.055, 0)
	layer.add_child(mi)


## Small flat dot marking a quiet move.
func _spawn_dot(sq: Vector2i, col: Color) -> void:
	var mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.16
	cyl.bottom_radius = 0.16
	cyl.height = 0.04
	mi.mesh = cyl
	mi.material_override = _emissive_material(col, 0.9)
	mi.position = board_to_world(sq) + Vector3(0, 0.07, 0)
	_highlights.add_child(mi)


## Hollow ring marking a capture.
func _spawn_ring(sq: Vector2i, col: Color) -> void:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.34
	tm.outer_radius = 0.46
	tm.rings = 24
	tm.ring_segments = 12
	mi.mesh = tm
	mi.material_override = _emissive_material(col, 0.9)
	mi.position = board_to_world(sq) + Vector3(0, 0.07, 0)
	_highlights.add_child(mi)


## Small flat bar used as a distinguishing accent (castle marker).
func _spawn_bar(sq: Vector2i, col: Color) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.42, 0.04, 0.12)
	mi.mesh = bm
	mi.material_override = _emissive_material(col, 1.0)
	mi.position = board_to_world(sq) + Vector3(0, 0.08, 0)
	_highlights.add_child(mi)
