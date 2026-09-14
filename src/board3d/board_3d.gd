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
##
## VISUALS (M2 premium pass): tiles have real thickness and a slight top inset so
## the board reads as a solid carved object; a refined chamfered rim frames it;
## optional subtle coordinate labels (a..h / 1..8) ring the border. Everything
## reuses a tiny fixed set of shared materials/meshes so the draw-call and node
## budget stay mobile-friendly (64 tiles share 2 materials + 2 meshes).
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

# Colorblind-friendly alternates: red/green (move vs capture) is the classic
# problem pair for deuteranopia/protanopia, so swap to a blue/orange pair that
# stays distinguishable. Shapes already differ (dot vs ring) independent of this.
const MOVE_COLOR_CB := Color(0.30, 0.65, 1.00, 0.85)
const CAPTURE_COLOR_CB := Color(1.00, 0.60, 0.10, 0.90)

## Set via Settings.colorblind (see main.gd). Affects only future show_moves()
## calls; does not retroactively repaint an already-drawn highlight set.
var colorblind: bool = false

## Coaching "best move" suggestion accent: a bright cyan/gold that reads clearly
## against both the green legal-move dots and the warm last-move highlight.
const BESTMOVE_COLOR := Color(1.00, 0.82, 0.15, 0.95)
const BESTMOVE_BEAM_COLOR := Color(0.30, 0.95, 1.00, 0.80)

# --- Premium look tuning ---------------------------------------------------
## Tile slab thickness (world units). Top surface still sits at y=0.
const TILE_THICKNESS: float = 0.18
## Fraction of a tile the visible top inset covers (leaves a thin grout gutter).
const TILE_INSET: float = 0.96
## How far the frame rises above the board top surface.
const FRAME_HEIGHT: float = 0.22
## Radial width of the raised border around the 8x8 field.
const FRAME_WIDTH: float = 0.55

## Premium PBR-lite palette: true black & white. Cool porcelain vs glossy onyx
## (the onyx sheen mirrors the colorful sky, which is what keeps a B&W board
## from reading flat — and matte black pieces separate cleanly from shiny
## black tiles).
const LIGHT_ALBEDO := Color(0.84, 0.86, 0.90)
const DARK_ALBEDO := Color(0.05, 0.05, 0.08)
const FRAME_ALBEDO := Color(0.09, 0.10, 0.14)
const LABEL_COLOR := Color(0.72, 0.78, 0.95, 0.60)

## Toggle the border coordinate labels (a..h / 1..8). Default ON, cheap.
@export var show_coordinates: bool = true

## Transient layer: selection + legal-move markers. Wiped by clear_highlights().
var _highlights: Node3D
## Persistent layer: last-move from/to highlight. NOT wiped by clear_highlights().
var _last_move: Node3D
## Persistent layer: coaching best-move suggestion. NOT wiped by clear_highlights();
## cleared only by clear_best_move().
var _best_move: Node3D

# Shared resources (built once) so we never explode draw calls / material count.
var _mat_light: StandardMaterial3D
var _mat_dark: StandardMaterial3D
var _tile_mesh: BoxMesh


func _ready() -> void:
	_build_shared_resources()
	_build_tiles()
	_build_frame()
	if show_coordinates:
		_build_coordinates()
	_highlights = Node3D.new()
	_highlights.name = "Highlights"
	add_child(_highlights)
	_last_move = Node3D.new()
	_last_move.name = "LastMove"
	add_child(_last_move)
	_best_move = Node3D.new()
	_best_move.name = "BestMove"
	add_child(_best_move)


func _build_shared_resources() -> void:
	# Two REAL marble materials, shared across all 64 tiles: procedural ridged
	# noise becomes veining, a second noise becomes a subtle surface normal
	# map, and world-space triplanar mapping means every tile shows a unique
	# slice of the slab instead of 64 copies of one pattern.
	if ResourceLoader.exists("res://assets/textures/marble_white_a.png"):
		# Baked sim-grade slabs (tools/gen_textures.gd): real vein albedo,
		# height-derived normals, per-vein roughness. World triplanar, so the
		# vein web flows continuously across all 64 tiles.
		_mat_light = _baked_slab("marble_white", 0.5, 0.7, 0.08, 0.6)
		_mat_dark = _baked_slab("marble_black", 0.5, 0.7, 0.32, 0.6)
	else:
		_mat_light = _marble_material(Color(0.87, 0.89, 0.93), Color(0.55, 0.58, 0.66),
			0.22, 0.08, 3)
		_mat_dark = _marble_material(Color(0.045, 0.047, 0.07), Color(0.17, 0.17, 0.23),
			0.15, 0.32, 9)
	# One shared inset-top slab mesh for every tile.
	_tile_mesh = BoxMesh.new()
	_tile_mesh.size = Vector3(TILE * TILE_INSET, TILE_THICKNESS, TILE * TILE_INSET)


## Full baked PBR slab from tools/gen_textures.gd (albedo + normal + rough),
## world-triplanar so large surfaces never show tile repeats up close.
func _baked_slab(prefix: String, uv_scale: float, normal_scale: float,
		metallic: float, coat: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.WHITE
	mat.albedo_texture = load("res://assets/textures/%s_a.png" % prefix)
	mat.normal_enabled = true
	mat.normal_texture = load("res://assets/textures/%s_n.png" % prefix)
	mat.normal_scale = normal_scale
	mat.roughness = 1.0
	mat.roughness_texture = load("res://assets/textures/%s_r.png" % prefix)
	mat.metallic = metallic
	mat.metallic_specular = 0.6
	mat.clearcoat_enabled = coat > 0.0
	mat.clearcoat = coat
	mat.clearcoat_roughness = 0.18
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3.ONE * uv_scale
	return mat


## Veined marble: ridged-noise albedo (veins live only on the ridge peaks of
## the gradient), noise normal map, world triplanar so the pattern never
## repeats tile to tile. Textures generate once at boot; materials are shared.
func _marble_material(base: Color, vein: Color, roughness: float, metallic: float,
		seed_val: int, uv_scale: float = 0.18) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.WHITE
	var n := FastNoiseLite.new()
	n.seed = seed_val
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX
	n.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	n.fractal_octaves = 4
	n.frequency = 0.006
	var tex := NoiseTexture2D.new()
	tex.noise = n
	tex.seamless = true
	tex.width = 512
	tex.height = 512
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.72, 1.0])
	g.colors = PackedColorArray([base, base, vein])
	tex.color_ramp = g
	mat.albedo_texture = tex
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3.ONE * uv_scale
	mat.roughness = roughness
	mat.metallic = metallic
	mat.metallic_specular = 0.6
	mat.clearcoat_enabled = true
	mat.clearcoat = 0.5
	mat.clearcoat_roughness = 0.22
	var nn := FastNoiseLite.new()
	nn.seed = seed_val + 7
	nn.frequency = 0.02
	var ntex := NoiseTexture2D.new()
	ntex.noise = nn
	ntex.seamless = true
	ntex.as_normal_map = true
	ntex.bump_strength = 3.0
	ntex.width = 256
	ntex.height = 256
	mat.normal_enabled = true
	mat.normal_texture = ntex
	mat.normal_scale = 0.3
	return mat


## Premium PBR-lite StandardMaterial3D: albedo + roughness + light metallic,
## with a subtle rim/specular lift so the board catches light like real stone.
func _premium_material(albedo: Color, roughness: float, metallic: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = albedo
	mat.roughness = roughness
	mat.metallic = metallic
	mat.metallic_specular = 0.55
	mat.rim_enabled = true
	mat.rim = 0.25
	mat.rim_tint = 0.4
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	return mat


func _build_tiles() -> void:
	# Board field root keeps the hierarchy tidy; tiles share 2 mats + 1 mesh.
	var field := Node3D.new()
	field.name = "Tiles"
	add_child(field)

	for file in range(8):
		for rank in range(8):
			var mi := MeshInstance3D.new()
			mi.mesh = _tile_mesh
			# a1 (file 0, rank 0) is a dark square in standard chess.
			mi.material_override = _mat_light if (file + rank) % 2 == 1 else _mat_dark
			# Slab hangs below the y=0 play surface; top face flush at y=0.
			mi.position = board_to_world(Vector2i(file, rank)) - Vector3(0, TILE_THICKNESS * 0.5, 0)
			field.add_child(mi)


func _build_frame() -> void:
	# A refined raised rim in grained dark slate, with a chamfer catching the sky.
	# Built as four bars around the field so the centre stays open for tiles.
	var mat := _baked_slab("wood", 0.8, 1.0, 0.05, 0.5) \
		if ResourceLoader.exists("res://assets/textures/wood_a.png") \
		else _marble_material(FRAME_ALBEDO, Color(0.15, 0.16, 0.21), 0.30, 0.25, 5, 0.32)

	var half := TILE * 4.0            # half the 8x8 field extent
	var outer := half + FRAME_WIDTH   # outer edge of the rim
	var span := outer * 2.0           # full outer footprint on one axis
	# Frame slab spans from below the tiles up to just above the play surface.
	var frame_y := -TILE_THICKNESS * 0.5 + FRAME_HEIGHT * 0.5 - TILE_THICKNESS * 0.5
	var frame_h := TILE_THICKNESS + FRAME_HEIGHT

	var frame := Node3D.new()
	frame.name = "Frame"
	add_child(frame)

	# Long bars on +X / -X sides, then +Z / -Z sides (overlap at corners is fine).
	var offset := half + FRAME_WIDTH * 0.5
	_add_frame_bar(frame, mat, Vector3(FRAME_WIDTH, frame_h, span), Vector3(offset, frame_y, 0))
	_add_frame_bar(frame, mat, Vector3(FRAME_WIDTH, frame_h, span), Vector3(-offset, frame_y, 0))
	_add_frame_bar(frame, mat, Vector3(span, frame_h, FRAME_WIDTH), Vector3(0, frame_y, offset))
	_add_frame_bar(frame, mat, Vector3(span, frame_h, FRAME_WIDTH), Vector3(0, frame_y, -offset))

	# A thin chamfer lip that sits just inside the rim top, catching a highlight.
	var lip_mat := _premium_material(FRAME_ALBEDO.lightened(0.12), 0.30, 0.20)
	var lip_h := 0.04
	var lip_y := -TILE_THICKNESS * 0.5 + FRAME_HEIGHT + lip_h * 0.5 - TILE_THICKNESS * 0.5
	var lip_span := half * 2.0 + FRAME_WIDTH
	var lip_off := half + FRAME_WIDTH * 0.25
	var lw := FRAME_WIDTH * 0.5
	_add_frame_bar(frame, lip_mat, Vector3(lw, lip_h, lip_span), Vector3(lip_off, lip_y, 0))
	_add_frame_bar(frame, lip_mat, Vector3(lw, lip_h, lip_span), Vector3(-lip_off, lip_y, 0))
	_add_frame_bar(frame, lip_mat, Vector3(lip_span, lip_h, lw), Vector3(0, lip_y, lip_off))
	_add_frame_bar(frame, lip_mat, Vector3(lip_span, lip_h, lw), Vector3(0, lip_y, -lip_off))


func _add_frame_bar(parent: Node3D, mat: StandardMaterial3D, size: Vector3, pos: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	parent.add_child(mi)


## Live toggle for the a-h/1-8 rim labels (Settings.show_coordinates), safe to
## call after _ready(); builds the labels on first enable, hides/shows after.
func set_show_coordinates(enabled: bool) -> void:
	show_coordinates = enabled
	var root := find_child("Coordinates", false, false)
	if root == null:
		if enabled:
			_build_coordinates()
		return
	root.visible = enabled


func _build_coordinates() -> void:
	# Subtle rank/file labels around the border using Label3D (billboard-off so
	# they stay engraved-flat on the rim). One tiny root; 32 lightweight labels.
	var files := ["a", "b", "c", "d", "e", "f", "g", "h"]
	var root := Node3D.new()
	root.name = "Coordinates"
	add_child(root)

	var edge := TILE * 4.0 + FRAME_WIDTH * 0.5   # centre of the rim band
	var y := -TILE_THICKNESS * 0.5 + FRAME_HEIGHT - TILE_THICKNESS * 0.5 + 0.01

	# File letters along the near (-Z, White) and far (+Z) rim.
	for file in range(8):
		var x := (file - 3.5) * TILE
		_add_label(root, files[file], Vector3(x, y, edge))
		_add_label(root, files[file], Vector3(x, y, -edge))

	# Rank numbers along the left (-X) and right (+X) rim.
	for rank in range(8):
		var z := -(rank - 3.5) * TILE
		var num := str(rank + 1)
		_add_label(root, num, Vector3(-edge, y, z))
		_add_label(root, num, Vector3(edge, y, z))


func _add_label(parent: Node3D, text: String, pos: Vector3) -> void:
	var lbl := Label3D.new()
	lbl.text = text
	lbl.modulate = LABEL_COLOR
	lbl.font_size = 48
	lbl.pixel_size = 0.006
	lbl.billboard = BaseMaterial3D.BILLBOARD_DISABLED
	# Lay flat on the rim, reading from above.
	lbl.rotation_degrees = Vector3(-90, 0, 0)
	lbl.position = pos
	lbl.no_depth_test = false
	lbl.shaded = false
	lbl.double_sided = true
	parent.add_child(lbl)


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
		# Markers ripple outward from the selected piece (staggered pop-in).
		var delay := Vector2(sq - selected).length() * 0.016
		if e["en_passant"]:
			# En passant is a capture with an empty target square: ring + accent dot.
			_spawn_ring(sq, ENPASSANT_COLOR, delay)
			_spawn_dot(sq, ENPASSANT_COLOR, delay)
		elif e["capture"]:
			_spawn_ring(sq, CAPTURE_COLOR_CB if colorblind else CAPTURE_COLOR, delay)
		elif e["castle"]:
			# Castle destination: ring plus a small bar to distinguish it.
			_spawn_ring(sq, CASTLE_COLOR, delay)
			_spawn_bar(sq, CASTLE_COLOR)
		else:
			_spawn_dot(sq, MOVE_COLOR_CB if colorblind else MOVE_COLOR, delay)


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


## Draw the coaching best-move suggestion: distinct glowing markers on the `from`
## and `to` squares plus a thin connecting beam between them. Lives in its own
## persistent layer, so clear_highlights() (selection / legal-move dots) does NOT
## wipe it — only clear_best_move() does. Visually distinct from the green move
## dots and the warm last-move glow (gold rings + a cyan beam). Replaces any
## previous suggestion. Mobile-cheap: 4 small nodes total.
func show_best_move(from: Vector2i, to: Vector2i) -> void:
	clear_best_move()
	_spawn_best_marker(from)
	_spawn_best_marker(to)
	_spawn_best_beam(from, to)


func clear_best_move() -> void:
	if _best_move:
		for c in _best_move.get_children():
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


## Springy pop-in for a freshly spawned marker. The tween is bound to the node,
## so it dies with it — safe under rapid select/deselect. Optional stagger delay
## makes a set of markers ripple outward from the selected square.
func _pop_in(mi: MeshInstance3D, delay: float = 0.0) -> void:
	var target := mi.scale
	mi.scale = target * 0.01
	var t := mi.create_tween()
	t.tween_property(mi, "scale", target, 0.18) \
		.set_delay(delay).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)


## Small flat dot marking a quiet move.
func _spawn_dot(sq: Vector2i, col: Color, delay: float = 0.0) -> void:
	var mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.16
	cyl.bottom_radius = 0.16
	cyl.height = 0.04
	mi.mesh = cyl
	mi.material_override = _emissive_material(col, 0.9)
	mi.position = board_to_world(sq) + Vector3(0, 0.07, 0)
	_highlights.add_child(mi)
	_pop_in(mi, delay)


## Hollow ring marking a capture.
func _spawn_ring(sq: Vector2i, col: Color, delay: float = 0.0) -> void:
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
	_pop_in(mi, delay)


## Small flat bar used as a distinguishing accent (castle marker).
func _spawn_bar(sq: Vector2i, col: Color) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.42, 0.04, 0.12)
	mi.mesh = bm
	mi.material_override = _emissive_material(col, 1.0)
	mi.position = board_to_world(sq) + Vector3(0, 0.08, 0)
	_highlights.add_child(mi)


## Bright gold suggestion marker: a bold glowing ring standing a little taller
## than the legal-move rings, plus a soft tile glow underneath, so it clearly
## reads as the coach's recommended square. Lives in the _best_move layer.
func _spawn_best_marker(sq: Vector2i) -> void:
	# Soft gold under-glow across the tile.
	_spawn_tile_glow(sq, Color(BESTMOVE_COLOR.r, BESTMOVE_COLOR.g, BESTMOVE_COLOR.b, 0.35), _best_move)

	# Bold glowing ring on top, thicker/taller than the capture rings.
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.30
	tm.outer_radius = 0.48
	tm.rings = 24
	tm.ring_segments = 12
	mi.mesh = tm
	mi.material_override = _emissive_material(BESTMOVE_COLOR, 1.6)
	mi.position = board_to_world(sq) + Vector3(0, 0.10, 0)
	_best_move.add_child(mi)
	_pop_in(mi)
	# Gentle breathing pulse so the coach's suggestion keeps drawing the eye.
	# Node-bound looping tween: freed together with the marker.
	var pulse := mi.create_tween()
	pulse.set_loops()
	pulse.tween_property(mi, "scale", Vector3.ONE * 1.08, 0.6) \
		.set_delay(0.2).set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_SINE)
	pulse.tween_property(mi, "scale", Vector3.ONE, 0.6) \
		.set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_SINE)


## Thin cyan beam connecting the from/to squares, laid flat just above the board.
func _spawn_best_beam(from: Vector2i, to: Vector2i) -> void:
	var a := board_to_world(from)
	var b := board_to_world(to)
	var mid := (a + b) * 0.5 + Vector3(0, 0.09, 0)
	var length := a.distance_to(b)
	if length <= 0.001:
		return

	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	# Long thin bar along local X; we rotate it to point from a -> b.
	bm.size = Vector3(length, 0.03, 0.10)
	mi.mesh = bm
	mi.material_override = _emissive_material(BESTMOVE_BEAM_COLOR, 1.3)
	mi.position = mid
	# Yaw the bar in the XZ plane to align its local +X with (b - a).
	var dir := b - a
	mi.rotation = Vector3(0, atan2(-dir.z, dir.x), 0)
	_best_move.add_child(mi)
