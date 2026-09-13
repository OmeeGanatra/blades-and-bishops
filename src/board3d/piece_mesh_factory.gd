class_name PieceMeshFactory
extends RefCounted
## PieceMeshFactory — procedural COMBATANT placeholders for Blades & Bishops pieces.
##
## Until real character .glb models land (res://assets/models/{color}_{type}.glb),
## every piece is a stylized low-poly BLOCKOUT that reads as a little fighter, not
## an abstract Staunton chessman. Each build() returns a Node3D whose children are
## MeshInstance3D parts, already materialed with the ivory/obsidian PBR-lite look.
##
## Design contract (see M2 spec):
##   * origin at the base centre, resting on y = 0, pieces face +Z (toward White).
##   * fits within ~0.9 units wide, stands ~1.0-1.35 tall.
##   * <= ~12 mesh parts per piece; 1-2 materials (accent shares the body material,
##     tinted, so we stay inside the mobile budget).
##
## Silhouettes:
##   pawn   - helmeted footsoldier with a spear + shield nub.
##   knight - mounted-warrior: horse head/neck on a barding base.
##   bishop - tall robed figure with a pointed wizard mitre + arms.
##   rook   - stocky stone-golem tower: blocky torso, crenellations, stubby arms.
##   queen  - slender gowned figure with a spiked crown.
##   king   - broad armored figure with a crown + cross.

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Build a ready combatant subtree for (piece_type, is_white). Children are
## MeshInstance3D parts with materials assigned. Caller re-parents the result.
static func build(piece_type: int, is_white: bool) -> Node3D:
	var root := Node3D.new()
	root.name = "ProceduralPiece"

	var body_mat: StandardMaterial3D = _body_material(is_white)
	var accent_mat: StandardMaterial3D = _accent_material(is_white)

	var parts: Array = _parts_for(piece_type)
	for part in parts:
		var mi := MeshInstance3D.new()
		mi.mesh = part["mesh"]
		mi.position = part["pos"]
		if part.has("rot"):
			mi.rotation = part["rot"]
		mi.material_override = accent_mat if part.get("accent", false) else body_mat
		root.add_child(mi)

	return root


# ---------------------------------------------------------------------------
# Materials (contract: warm ivory / polished obsidian; accent is a tinted sibling)
# ---------------------------------------------------------------------------

static func _body_material(is_white: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	if is_white:
		m.albedo_color = Color(0.90, 0.87, 0.80)
		m.metallic = 0.10
		m.roughness = 0.45
	else:
		m.albedo_color = Color(0.10, 0.10, 0.13)
		m.metallic = 0.25
		m.roughness = 0.35
	# Subtle rim so silhouettes pop against the board at phone size.
	m.rim_enabled = true
	m.rim = 0.35
	m.rim_tint = 0.4
	return m


## Accent = the body look, nudged so armour/crowns/spears catch a metallic glint.
static func _accent_material(is_white: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	if is_white:
		m.albedo_color = Color(0.80, 0.74, 0.58)
		m.metallic = 0.45
		m.roughness = 0.35
	else:
		m.albedo_color = Color(0.16, 0.16, 0.20)
		m.metallic = 0.55
		m.roughness = 0.28
	m.rim_enabled = true
	m.rim = 0.4
	m.rim_tint = 0.5
	return m


# ---------------------------------------------------------------------------
# Part descriptors — each entry: {mesh, pos, rot?, accent?}
# ---------------------------------------------------------------------------

static func _parts_for(piece_type: int) -> Array:
	match piece_type:
		ChessTypes.Piece.PAWN:
			return _pawn_parts()
		ChessTypes.Piece.KNIGHT:
			return _knight_parts()
		ChessTypes.Piece.BISHOP:
			return _bishop_parts()
		ChessTypes.Piece.ROOK:
			return _rook_parts()
		ChessTypes.Piece.QUEEN:
			return _queen_parts()
		ChessTypes.Piece.KING:
			return _king_parts()
	# Fallback: a plain footsoldier so an unknown type never renders empty.
	return _pawn_parts()


## Shared low plinth so every combatant stands cleanly on the tile (y=0..0.10).
static func _base(radius: float) -> Dictionary:
	return {"mesh": _cyl(radius, radius * 1.06, 0.10), "pos": Vector3(0, 0.05, 0), "accent": true}


# --- PAWN: helmeted footsoldier -------------------------------------------
# Height ~1.02. A rounded body, a helmeted head, a shield nub and a raised spear.
static func _pawn_parts() -> Array:
	var p: Array = []
	p.append(_base(0.26))
	# Stubby legs / skirt.
	p.append({"mesh": _cyl(0.15, 0.20, 0.20), "pos": Vector3(0, 0.20, 0)})
	# Rounded torso.
	p.append({"mesh": _cyl(0.17, 0.15, 0.24), "pos": Vector3(0, 0.42, 0)})
	# Neck.
	p.append({"mesh": _cyl(0.07, 0.09, 0.06), "pos": Vector3(0, 0.57, 0)})
	# Head.
	p.append({"mesh": _sphere(0.13), "pos": Vector3(0, 0.70, 0)})
	# Helmet cap (accent) sitting over the head.
	p.append({"mesh": _sphere(0.145, true), "pos": Vector3(0, 0.74, 0)})
	# Shield on the left arm (accent).
	p.append({"mesh": _box(0.05, 0.20, 0.16), "pos": Vector3(-0.21, 0.42, 0.04), "accent": true})
	# Spear shaft angled forward over the right shoulder.
	p.append({"mesh": _cyl(0.02, 0.02, 0.74), "pos": Vector3(0.20, 0.60, 0.02),
		"rot": Vector3(deg_to_rad(10), 0, deg_to_rad(-8)), "accent": true})
	# Spear tip.
	p.append({"mesh": _cone(0.05, 0.14), "pos": Vector3(0.24, 0.99, 0.05),
		"rot": Vector3(deg_to_rad(10), 0, deg_to_rad(-8)), "accent": true})
	return p


# --- KNIGHT: mounted warrior (horse head/neck on barding) ------------------
# Height ~1.18. A beefy barding base, an arched neck and a horse head with a mane.
static func _knight_parts() -> Array:
	var p: Array = []
	p.append(_base(0.30))
	# Barding / body block — the "mount".
	p.append({"mesh": _box(0.34, 0.30, 0.44), "pos": Vector3(0, 0.28, 0)})
	# Chest plate accent at the front of the barding.
	p.append({"mesh": _box(0.30, 0.22, 0.06), "pos": Vector3(0, 0.30, 0.24), "accent": true})
	# Arched neck rising and leaning forward (+Z).
	p.append({"mesh": _box(0.20, 0.42, 0.20), "pos": Vector3(0, 0.60, 0.10),
		"rot": Vector3(deg_to_rad(24), 0, 0)})
	# Head, tilted so the muzzle points forward and down.
	p.append({"mesh": _box(0.18, 0.16, 0.34), "pos": Vector3(0, 0.86, 0.26),
		"rot": Vector3(deg_to_rad(20), 0, 0)})
	# Muzzle tip.
	p.append({"mesh": _box(0.14, 0.12, 0.14), "pos": Vector3(0, 0.80, 0.44),
		"rot": Vector3(deg_to_rad(20), 0, 0)})
	# Ears.
	p.append({"mesh": _cone(0.04, 0.10), "pos": Vector3(-0.06, 1.00, 0.18)})
	p.append({"mesh": _cone(0.04, 0.10), "pos": Vector3(0.06, 1.00, 0.18)})
	# Mane crest (accent) running down the back of the neck.
	p.append({"mesh": _box(0.06, 0.40, 0.10), "pos": Vector3(0, 0.66, -0.02),
		"rot": Vector3(deg_to_rad(24), 0, 0), "accent": true})
	return p


# --- BISHOP: robed wizard --------------------------------------------------
# Height ~1.30. A wide robe frustum, hinted arms, a head and a pointed mitre/hat.
static func _bishop_parts() -> Array:
	var p: Array = []
	p.append(_base(0.28))
	# Long robe: wide hem tapering up to the shoulders.
	p.append({"mesh": _cyl(0.14, 0.30, 0.72), "pos": Vector3(0, 0.46, 0)})
	# Shoulders / cowl.
	p.append({"mesh": _cyl(0.16, 0.14, 0.10), "pos": Vector3(0, 0.86, 0)})
	# Sleeved arms hinted as angled bars meeting in front (holding a staff).
	p.append({"mesh": _box(0.08, 0.34, 0.09), "pos": Vector3(-0.15, 0.66, 0.06),
		"rot": Vector3(deg_to_rad(-18), 0, deg_to_rad(14))})
	p.append({"mesh": _box(0.08, 0.34, 0.09), "pos": Vector3(0.15, 0.66, 0.06),
		"rot": Vector3(deg_to_rad(-18), 0, deg_to_rad(-14))})
	# Head.
	p.append({"mesh": _sphere(0.11), "pos": Vector3(0, 0.98, 0)})
	# Pointed wizard mitre / hat (accent) — the signature.
	p.append({"mesh": _cone(0.16, 0.32, true), "pos": Vector3(0, 1.15, 0), "accent": true})
	# Staff / crozier held at the front (accent).
	p.append({"mesh": _cyl(0.02, 0.02, 0.80), "pos": Vector3(0.0, 0.60, 0.20)})
	p.append({"mesh": _torus(0.05, 0.02, true), "pos": Vector3(0.0, 1.02, 0.20),
		"rot": Vector3(deg_to_rad(90), 0, 0), "accent": true})
	return p


# --- ROOK: stone golem / animated tower ------------------------------------
# Height ~1.14. A blocky torso with crenellations and stubby arms; a slit "face".
static func _rook_parts() -> Array:
	var p: Array = []
	p.append(_base(0.32))
	# Massive lower torso.
	p.append({"mesh": _box(0.48, 0.42, 0.42), "pos": Vector3(0, 0.32, 0)})
	# Upper torso / head-block, slightly narrower.
	p.append({"mesh": _box(0.42, 0.34, 0.38), "pos": Vector3(0, 0.70, 0)})
	# Glowing "eye" slit accent on the face.
	p.append({"mesh": _box(0.30, 0.05, 0.04), "pos": Vector3(0, 0.74, 0.20), "accent": true})
	# Stubby golem arms.
	p.append({"mesh": _box(0.12, 0.28, 0.16), "pos": Vector3(-0.30, 0.36, 0)})
	p.append({"mesh": _box(0.12, 0.28, 0.16), "pos": Vector3(0.30, 0.36, 0)})
	# Four crenellations crowning the tower (accent).
	for off in [Vector3(0.15, 0, 0.13), Vector3(-0.15, 0, 0.13),
			Vector3(0.15, 0, -0.13), Vector3(-0.15, 0, -0.13)]:
		p.append({"mesh": _box(0.12, 0.18, 0.12), "pos": Vector3(off.x, 0.99, off.z), "accent": true})
	return p


# --- QUEEN: gowned sorceress with a spiked crown ---------------------------
# Height ~1.32. A slender flowing gown, slim torso, head and a ring of spikes.
static func _queen_parts() -> Array:
	var p: Array = []
	p.append(_base(0.28))
	# Flowing gown — tall, gently flared.
	p.append({"mesh": _cyl(0.11, 0.28, 0.74), "pos": Vector3(0, 0.47, 0)})
	# Slim waist / bodice.
	p.append({"mesh": _cyl(0.11, 0.12, 0.16), "pos": Vector3(0, 0.92, 0)})
	# Shoulders.
	p.append({"mesh": _cyl(0.09, 0.13, 0.06), "pos": Vector3(0, 1.02, 0)})
	# Head.
	p.append({"mesh": _sphere(0.10), "pos": Vector3(0, 1.14, 0)})
	# Crown band (accent).
	p.append({"mesh": _cyl(0.115, 0.115, 0.06, true), "pos": Vector3(0, 1.24, 0), "accent": true})
	# Ring of crown spikes (accent) — the queen's signature.
	var spikes := 6
	for i in range(spikes):
		var a: float = TAU * float(i) / float(spikes)
		var r := 0.10
		p.append({"mesh": _cone(0.03, 0.10), "pos": Vector3(cos(a) * r, 1.29, sin(a) * r),
			"accent": true})
	return p


# --- KING: broad armored monarch with crown + cross ------------------------
# Height ~1.34. A broad armored body, pauldrons, a crowned head and a cross.
static func _king_parts() -> Array:
	var p: Array = []
	p.append(_base(0.30))
	# Armored robe / lower body.
	p.append({"mesh": _cyl(0.15, 0.30, 0.66), "pos": Vector3(0, 0.43, 0)})
	# Broad chest plate (accent).
	p.append({"mesh": _cyl(0.20, 0.17, 0.20, true), "pos": Vector3(0, 0.84, 0), "accent": true})
	# Pauldrons — broad armored shoulders.
	p.append({"mesh": _box(0.12, 0.12, 0.20), "pos": Vector3(-0.22, 0.90, 0), "accent": true})
	p.append({"mesh": _box(0.12, 0.12, 0.20), "pos": Vector3(0.22, 0.90, 0), "accent": true})
	# Neck + head.
	p.append({"mesh": _cyl(0.08, 0.09, 0.06), "pos": Vector3(0, 0.99, 0)})
	p.append({"mesh": _sphere(0.12), "pos": Vector3(0, 1.10, 0)})
	# Crown band (accent).
	p.append({"mesh": _cyl(0.135, 0.135, 0.08, true), "pos": Vector3(0, 1.19, 0), "accent": true})
	# Cross atop the crown (accent) — vertical + horizontal bars.
	p.append({"mesh": _box(0.05, 0.18, 0.05), "pos": Vector3(0, 1.25, 0), "accent": true})
	p.append({"mesh": _box(0.15, 0.05, 0.05), "pos": Vector3(0, 1.24, 0), "accent": true})
	return p


# ---------------------------------------------------------------------------
# Primitive helpers (all sizes > 0; mobile-friendly segment counts)
# ---------------------------------------------------------------------------

static func _cyl(top_r: float, bottom_r: float, height: float, low: bool = false) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top_r
	m.bottom_radius = bottom_r
	m.height = height
	m.radial_segments = 12 if low else 16
	m.rings = 1
	return m


static func _box(x: float, y: float, z: float) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = Vector3(x, y, z)
	return m


static func _sphere(r: float, low: bool = false) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 12 if low else 16
	m.rings = 6 if low else 8
	return m


## Cone via CylinderMesh with a zero-ish top radius (top must stay > 0).
static func _cone(base_r: float, height: float, low: bool = false) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = 0.001
	m.bottom_radius = base_r
	m.height = height
	m.radial_segments = 10 if low else 14
	m.rings = 1
	return m


static func _torus(outer_r: float, tube_r: float, low: bool = false) -> TorusMesh:
	var m := TorusMesh.new()
	# TorusMesh uses inner/outer radius; derive inner from tube thickness.
	m.outer_radius = outer_r
	m.inner_radius = max(0.001, outer_r - tube_r)
	m.rings = 6 if low else 12
	m.ring_segments = 8 if low else 12
	return m
