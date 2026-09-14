extends SceneTree
## Generates assets/models/{color}_{type}.glb — ARTICULATED combatants.
##
## Each piece is built as a jointed figure (hips, torso, head, two arms with a
## held weapon, legs — a horse with four galloping legs and a rider for the
## knight) so fights can be choreographed limb by limb instead of shoving the
## whole body around. Joints are pure-translation Node3Ds with identity rest
## rotation; any angled part carries its tilt on the mesh child, so a rotation
## track never fights the rest pose.
##
## Clips are authored as node-TRS tracks, the only animation glTF can carry.
## Every model ships: idle, select, move (main.gd plays these), its signature
## attack (BattleAnimator's registry), and all four death clips — any attacker
## type may kill any piece.
##
## Run:  godot --headless --script tools/gen_models.gd

const OUT_DIR := "res://assets/models"

const ATTACK_CLIPS := {
	"pawn": "attack_jab", "knight": "attack_charge", "bishop": "cast_bolt",
	"rook": "attack_slam", "queen": "cast_vortex", "king": "attack_duel",
}
const DEATH_CLIPS := ["die", "die_burn", "die_squash", "die_dissolve"]

var _rest: Dictionary = {}   # joint key -> rest position, so pos keys read as offsets
# Layered material wardrobe, rebuilt per side. glTF exports metallic/roughness/
# emission from StandardMaterial3D, so armor gleams and embers glow in-game.
var _body: StandardMaterial3D     # kept as alias of _armor for legacy _m calls
var _accent: StandardMaterial3D   # kept as alias of _trim for legacy _m calls
var _armor: StandardMaterial3D
var _cloth: StandardMaterial3D
var _leather: StandardMaterial3D
var _trim: StandardMaterial3D
var _steel: StandardMaterial3D
var _ember: StandardMaterial3D
var _skin: StandardMaterial3D
var _hair: StandardMaterial3D
var _eye_white: StandardMaterial3D
var _iris: StandardMaterial3D
var _lips: StandardMaterial3D


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(OUT_DIR)
	var made := 0
	for color in ["white", "black"]:
		for tname in ATTACK_CLIPS:
			if _export_one(tname, color == "white"):
				made += 1
	print("=== generated %d/12 articulated models ===" % made)
	quit()


func _export_one(tname: String, is_white: bool) -> bool:
	_build_wardrobe(is_white)

	var root := Node3D.new()
	root.name = "%s_%s" % ["white" if is_white else "black", tname]
	# One neutral pose facing +Z for both colours; Piece3D turns WHITE to face the
	# enemy. Kept as a node so clip track paths stay stable.
	var facing := _j(root, "Facing", Vector3.ZERO)
	var rig := _j(facing, "Rig", Vector3.ZERO)

	var joints: Dictionary = {}
	_rest.clear()
	match tname:
		"pawn": joints = _build_pawn(rig)
		"knight": joints = _build_knight(rig)
		"bishop": joints = _build_bishop(rig)
		"rook": joints = _build_rook(rig)
		"queen": joints = _build_queen(rig)
		_: joints = _build_king(rig)
	joints["Rig"] = rig

	# Canonical key -> NodePath string, resolved from the exported root.
	var p: Dictionary = {}
	for k in joints:
		if k == "Legs":
			var legs: Array = []
			for n in joints[k]:
				legs.append(String(root.get_path_to(n)))
			p["Legs"] = legs
		else:
			p[k] = String(root.get_path_to(joints[k]))
			_rest[k] = (joints[k] as Node3D).position

	var anim := AnimationPlayer.new()
	anim.name = "anim"
	root.add_child(anim)
	var lib := AnimationLibrary.new()
	lib.add_animation("idle", _clip_idle(p))
	lib.add_animation("select", _clip_select(p))
	lib.add_animation("move", _clip_move(p))
	lib.add_animation("brace", _clip_brace(p))
	lib.add_animation(ATTACK_CLIPS[tname], _clip_attack(tname, p))
	if tname == "rook":
		# The 1988 marquee gag: the golem grabs its victim and EATS it.
		# BattleAnimator plays this for the rook-takes-queen matchup.
		lib.add_animation("attack_devour", _clip_attack_devour(p))
	for d in DEATH_CLIPS:
		lib.add_animation(d, _clip_death(d, p))
	anim.add_animation_library("", lib)

	get_root().add_child(root)
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_scene(root, state) != OK:
		push_error("append failed: %s" % root.name)
		root.free()
		return false
	var path := "%s/%s.glb" % [OUT_DIR, root.name]
	var err := doc.write_to_filesystem(state, path)
	root.free()
	if err != OK:
		push_error("write failed: %s" % path)
		return false
	print("wrote %s" % path)
	return true


# ---------------------------------------------------------------------------
# Scene helpers
# ---------------------------------------------------------------------------

## The per-side material wardrobe. Ivory army: warm polished silver-bone armor
## over cream cloth. Obsidian army: gunmetal plate over charcoal. Gold trim and
## bright weapon steel are shared — royalty is royalty on both sides.
func _build_wardrobe(is_white: bool) -> void:
	if is_white:
		_armor = _mat(Color(0.87, 0.86, 0.81), 0.72, 0.38)
		_cloth = _mat(Color(0.90, 0.87, 0.79), 0.0, 0.88)
		_add_weave(_cloth)
		_leather = _mat(Color(0.56, 0.49, 0.40), 0.05, 0.75)
	else:
		_armor = _mat(Color(0.14, 0.14, 0.18), 0.85, 0.42)
		_cloth = _mat(Color(0.11, 0.11, 0.14), 0.0, 0.9)
		_add_weave(_cloth)
		_leather = _mat(Color(0.23, 0.20, 0.18), 0.05, 0.78)
	_trim = _mat(Color(0.82, 0.60, 0.22), 1.0, 0.30)
	_steel = _mat(Color(0.72, 0.75, 0.80), 1.0, 0.22)
	_ember = _mat(Color(1.0, 0.45, 0.15), 0.0, 0.6)
	_ember.emission_enabled = true
	_ember.emission = Color(1.0, 0.35, 0.10)
	_ember.emission_energy_multiplier = 2.0
	# Names survive the GLB round-trip; Piece3D matches on them to attach the
	# baked micro-surface maps (see MaterialLibrary). Keep these stable.
	_armor.resource_name = "bb_armor"
	_cloth.resource_name = "bb_cloth"
	_leather.resource_name = "bb_leather"
	_trim.resource_name = "bb_trim"
	_steel.resource_name = "bb_steel"
	if is_white:
		_skin = _mat(Color(0.85, 0.70, 0.60), 0.0, 0.55)
		_skin.subsurf_scatter_enabled = true
		_skin.subsurf_scatter_strength = 0.3
		_hair = _mat(Color(0.30, 0.22, 0.15), 0.0, 0.8)
		_lips = _mat(Color(0.62, 0.38, 0.34), 0.0, 0.6)
	else:
		# The obsidian army: ashen violet-grey skin, near-black hair.
		_skin = _mat(Color(0.46, 0.44, 0.55), 0.0, 0.55)
		_skin.subsurf_scatter_enabled = true
		_skin.subsurf_scatter_strength = 0.22
		_hair = _mat(Color(0.09, 0.09, 0.12), 0.0, 0.8)
		_lips = _mat(Color(0.32, 0.26, 0.38), 0.0, 0.6)
	_eye_white = _mat(Color(0.93, 0.91, 0.87), 0.0, 0.35)
	_iris = _mat(Color(0.10, 0.13, 0.18), 0.0, 0.25)
	_body = _armor
	_accent = _trim


## Fine woven-fabric normal detail (embedded into the glTF on export).
static func _add_weave(m: StandardMaterial3D) -> void:
	var nn := FastNoiseLite.new()
	nn.seed = 42
	nn.frequency = 0.35
	var ntex := NoiseTexture2D.new()
	ntex.noise = nn
	ntex.seamless = true
	ntex.as_normal_map = true
	ntex.bump_strength = 2.0
	ntex.width = 128
	ntex.height = 128
	m.normal_enabled = true
	m.normal_texture = ntex
	m.normal_scale = 0.25


static func _mat(albedo: Color, metallic: float, roughness: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.metallic = metallic
	m.roughness = roughness
	m.metallic_specular = 0.6
	# Lacquer pass on anything metallic: armor and gold read as polished.
	if metallic > 0.5:
		m.clearcoat_enabled = true
		m.clearcoat = 0.55
		m.clearcoat_roughness = 0.28
	return m


func _j(parent: Node, nm: String, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.name = nm
	n.position = pos
	parent.add_child(n)
	return n


## Attach a mesh. glTF reads surface materials, not material_override.
func _m(parent: Node3D, mesh: Mesh, pos: Vector3, rot: Vector3 = Vector3.ZERO,
		accent: bool = false) -> MeshInstance3D:
	return _mm(parent, mesh, pos, rot, _accent if accent else _body)


## Attach a mesh with an explicit wardrobe material.
func _mm(parent: Node3D, mesh: Mesh, pos: Vector3, rot: Vector3, mat: StandardMaterial3D) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mesh.surface_set_material(0, mat)
	mi.position = pos
	mi.rotation = rot
	parent.add_child(mi)
	return mi


static func _box(x: float, y: float, z: float) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = Vector3(x, y, z)
	return m


static func _cyl(top_r: float, bot_r: float, h: float) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top_r
	m.bottom_radius = bot_r
	m.height = h
	m.radial_segments = 10
	m.rings = 1
	return m


static func _sph(r: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 12
	m.rings = 6
	return m


static func _cone(r: float, h: float) -> CylinderMesh:
	return _cyl(0.0, r, h)


## Smooth sphere for heads and facial features (worth the extra triangles).
static func _sph_hi(r: float) -> SphereMesh:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 18
	m.rings = 12
	return m


## Y-aligned capsule — the organic limb primitive (low-poly for mobile).
static func _cap(r: float, h: float) -> CapsuleMesh:
	var m := CapsuleMesh.new()
	m.radius = r
	m.height = maxf(h, r * 2.0)
	m.radial_segments = 10
	m.rings = 3
	return m


static func _torus(outer_r: float, tube_r: float) -> TorusMesh:
	var m := TorusMesh.new()
	m.outer_radius = outer_r
	m.inner_radius = maxf(outer_r - tube_r, 0.01)
	m.rings = 12
	m.ring_segments = 8
	return m


## Shared humanoid: legs, hips, torso, head, two arms with hands. Returns the
## canonical joint map every generic clip drives.
func _humanoid(rig: Node3D, hip_y: float, leg_len: float, shoulder_y: float,
		arm_len: float, robed: bool) -> Dictionary:
	var hips := _j(rig, "Hips", Vector3(0, hip_y, 0))
	var legs: Array = []
	if robed:
		# A flowing gown with a gold hem; it still sways and buckles as one piece.
		_mm(hips, _cyl(0.16, 0.33, leg_len), Vector3(0, -leg_len * 0.5, 0), Vector3.ZERO, _cloth)
		_mm(hips, _torus(0.335, 0.028), Vector3(0, -leg_len + 0.02, 0),
			Vector3(deg_to_rad(90), 0, 0), _trim)
	else:
		for side in [-1.0, 1.0]:
			var leg := _j(hips, "Leg%s" % ("L" if side < 0 else "R"),
				Vector3(0.085 * side, 0, 0))
			_mm(leg, _cap(0.056, leg_len), Vector3(0, -leg_len * 0.5, 0), Vector3.ZERO, _armor)
			_mm(leg, _sph(0.058), Vector3(0, -leg_len * 0.55, 0.012), Vector3.ZERO, _armor) # knee
			_mm(leg, _box(0.12, 0.055, 0.20), Vector3(0, -leg_len + 0.028, 0.035),
				Vector3.ZERO, _leather)
			legs.append(leg)

	var torso := _j(hips, "Torso", Vector3(0, 0.02, 0))
	# Layered: tailored cloth core (waist taper), breastplate, belt, buckle.
	var core := _mm(torso, _cap(0.15, 0.36), Vector3(0, 0.17, 0), Vector3.ZERO, _cloth)
	core.scale = Vector3(1.0, 1.0, 0.86)
	_mm(torso, _cyl(0.145, 0.125, 0.09), Vector3(0, 0.0, 0), Vector3.ZERO, _cloth)
	_mm(torso, _box(0.30, 0.23, 0.21), Vector3(0, 0.17, 0.005), Vector3.ZERO, _armor)
	_mm(torso, _box(0.31, 0.055, 0.22), Vector3(0, 0.02, 0), Vector3.ZERO, _leather)
	_mm(torso, _box(0.07, 0.055, 0.23), Vector3(0, 0.02, 0), Vector3.ZERO, _trim)

	var head := _j(torso, "Head", Vector3(0, shoulder_y + 0.10, 0))
	_mm(head, _cyl(0.05, 0.062, 0.07), Vector3(0, -0.045, 0), Vector3.ZERO, _skin)  # neck
	_mm(head, _sph_hi(0.115), Vector3(0, 0.08, 0), Vector3.ZERO, _skin)             # skull
	_mm(head, _sph_hi(0.055), Vector3(0, -0.005, 0.055), Vector3.ZERO, _skin)       # jaw/chin

	var arms: Dictionary = {}
	for side in [-1.0, 1.0]:
		var nm: String = "L" if side < 0 else "R"
		var arm := _j(torso, "Arm%s" % nm, Vector3(0.175 * side, shoulder_y, 0))
		_mm(arm, _sph(0.082), Vector3(0, 0.015, 0), Vector3.ZERO, _armor)  # pauldron
		_mm(arm, _cap(0.047, arm_len), Vector3(0, -arm_len * 0.5, 0), Vector3.ZERO, _armor)
		_mm(arm, _sph(0.052), Vector3(0, -arm_len * 0.52, 0.004), Vector3.ZERO, _armor) # elbow
		var hand := _j(arm, "Hand%s" % nm, Vector3(0, -arm_len, 0))
		_mm(hand, _sph(0.055), Vector3.ZERO, Vector3.ZERO, _leather)
		_mm(hand, _cap(0.015, 0.05), Vector3(-0.036 * side, 0.012, 0.024),
			Vector3(deg_to_rad(35), 0, deg_to_rad(-42.0 * side)), _leather)  # thumb
		arms["Arm%s" % nm] = arm
		arms["Hand%s" % nm] = hand

	var out := {"Body": hips, "Chest": torso, "Head": head, "Legs": legs}
	out.merge(arms)
	return out


## A real face on the Head joint: eyes with irises, brow, nose, mouth — and
## per-character options (beard, lips, hair, aged grey brows). All features
## sit on the +Z hemisphere, the authored "toward the enemy" side.
func _build_face(head: Node3D, opts: Dictionary = {}) -> void:
	var brow_mat: StandardMaterial3D = _hair
	if opts.get("aged", false):
		brow_mat = _mat(Color(0.75, 0.75, 0.73), 0.0, 0.85)
	var glint := _mat(Color(1, 1, 1), 0.0, 0.1)
	glint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for side in [-1.0, 1.0]:
		# Eye: white orb inset into the skull, iris riding its front, a pin of
		# catchlight so the gaze reads alive, and an upper lid of skin.
		_mm(head, _sph_hi(0.026), Vector3(0.043 * side, 0.095, 0.095), Vector3.ZERO, _eye_white)
		_mm(head, _sph_hi(0.0125), Vector3(0.045 * side, 0.095, 0.117), Vector3.ZERO, _iris)
		_mm(head, _sph_hi(0.0035), Vector3(0.045 * side + 0.006, 0.101, 0.127), Vector3.ZERO, glint)
		_mm(head, _box(0.052, 0.011, 0.024), Vector3(0.043 * side, 0.114, 0.098),
			Vector3(deg_to_rad(18), 0, 0), _skin)
		# Brow: a small angled ledge above each eye.
		_mm(head, _box(0.052, 0.012, 0.02), Vector3(0.045 * side, 0.128, 0.102),
			Vector3(deg_to_rad(12), 0, deg_to_rad(-8.0 * side)), brow_mat)
	# Nose: a slim wedge down the centreline.
	_mm(head, _box(0.024, 0.05, 0.026), Vector3(0, 0.075, 0.112),
		Vector3(deg_to_rad(8), 0, 0), _skin)
	_mm(head, _sph_hi(0.016), Vector3(0, 0.052, 0.121), Vector3.ZERO, _skin)
	# Mouth.
	if opts.get("lips", false):
		_mm(head, _box(0.05, 0.014, 0.014), Vector3(0, 0.022, 0.108), Vector3.ZERO, _lips)
	else:
		_mm(head, _box(0.044, 0.008, 0.012), Vector3(0, 0.024, 0.108), Vector3.ZERO,
			_mat(Color(0.25, 0.16, 0.14), 0.0, 0.8))
	# Ears.
	if not opts.get("no_ears", false):
		for side in [-1.0, 1.0]:
			_mm(head, _sph_hi(0.024), Vector3(0.108 * side, 0.075, 0.01), Vector3.ZERO, _skin)
	# Beard: a collar of short cones under the jaw.
	if opts.get("beard", false):
		var beard_mat: StandardMaterial3D = brow_mat if opts.get("aged", false) else _hair
		for i in 5:
			var a: float = (float(i) - 2.0) * 0.38
			_mm(head, _cone(0.021, 0.075), Vector3(sin(a) * 0.07, -0.028, cos(a) * 0.07 + 0.03),
				Vector3(deg_to_rad(172), 0, 0), beard_mat)
	# Hair: a swept cap hugging the back of the skull — clear of the face and
	# temples so portraits read from any camera orbit.
	if opts.get("hair", false):
		var cap := _sph_hi(0.121)
		var mi := _mm(head, cap, Vector3(0, 0.10, -0.048), Vector3.ZERO, _hair)
		mi.scale = Vector3(0.94, 0.9, 0.78)


# ---------------------------------------------------------------------------
# The six combatants
# ---------------------------------------------------------------------------

func _build_pawn(rig: Node3D) -> Dictionary:
	var j := _humanoid(rig, 0.34, 0.34, 0.26, 0.24, false)
	# Footman: a young soldier's face under an open steel helm with a nasal
	# guard, spear with a leaf blade, a strapped shield with a gold boss.
	_build_face(j["Head"], {"no_ears": true})
	var helm := _mm(j["Head"], _sph(0.132), Vector3(0, 0.10, -0.012), Vector3.ZERO, _armor)
	helm.scale = Vector3(1.0, 1.0, 0.82)
	_mm(j["Head"], _torus(0.14, 0.024), Vector3(0, 0.055, 0), Vector3(deg_to_rad(90), 0, 0), _armor)
	_mm(j["Head"], _box(0.028, 0.09, 0.02), Vector3(0, 0.05, 0.115), Vector3.ZERO, _armor)
	_mm(j["Head"], _box(0.03, 0.09, 0.15), Vector3(0, 0.215, 0), Vector3.ZERO, _trim)  # crest
	_mm(j["HandL"], _box(0.035, 0.30, 0.24), Vector3(-0.02, -0.02, 0.02), Vector3.ZERO, _armor)
	_mm(j["HandL"], _sph(0.045), Vector3(-0.04, -0.02, 0.02), Vector3.ZERO, _trim)     # boss
	_mm(j["HandR"], _cyl(0.017, 0.017, 0.82), Vector3(0, 0.18, 0), Vector3.ZERO, _leather)
	_mm(j["HandR"], _cyl(0.022, 0.022, 0.10), Vector3(0, 0.0, 0), Vector3.ZERO, _trim) # grip
	_mm(j["HandR"], _cone(0.05, 0.18), Vector3(0, 0.66, 0), Vector3.ZERO, _steel)      # blade
	_mm(j["HandR"], _cyl(0.028, 0.028, 0.03), Vector3(0, 0.565, 0), Vector3.ZERO, _trim)
	return j


func _build_knight(rig: Node3D) -> Dictionary:
	var horse := _j(rig, "Horse", Vector3(0, 0.42, 0))
	# Barrel body: a lying capsule under an armored barding plate + saddle.
	_mm(horse, _cap(0.155, 0.58), Vector3(0, 0.05, 0), Vector3(deg_to_rad(90), 0, 0), _cloth)
	_mm(horse, _box(0.27, 0.09, 0.34), Vector3(0, 0.185, -0.02), Vector3.ZERO, _armor)
	_mm(horse, _box(0.29, 0.035, 0.20), Vector3(0, 0.13, -0.03), Vector3.ZERO, _leather) # saddle
	_mm(horse, _box(0.30, 0.02, 0.30), Vector3(0, 0.115, -0.02), Vector3.ZERO, _trim)    # blanket
	# Tail: a small angled capsule off the rump.
	_mm(horse, _cap(0.035, 0.26), Vector3(0, 0.02, -0.34), Vector3(deg_to_rad(-35), 0, 0), _cloth)
	var legs: Array = []
	for spec in [[-0.10, 0.17, "FL"], [0.10, 0.17, "FR"], [-0.10, -0.17, "BL"], [0.10, -0.17, "BR"]]:
		var leg := _j(horse, "Leg%s" % spec[2], Vector3(spec[0], -0.06, spec[1]))
		_mm(leg, _cap(0.047, 0.36), Vector3(0, -0.18, 0), Vector3.ZERO, _cloth)
		_mm(leg, _cyl(0.05, 0.055, 0.06), Vector3(0, -0.345, 0.01), Vector3.ZERO, _armor) # hoof
		legs.append(leg)
	var neck := _j(horse, "Neck", Vector3(0, 0.16, 0.20))
	_mm(neck, _cap(0.085, 0.42), Vector3(0, 0.14, 0.04), Vector3(deg_to_rad(18), 0, 0), _cloth)
	_mm(neck, _box(0.04, 0.36, 0.08), Vector3(0, 0.16, -0.075), Vector3(deg_to_rad(18), 0, 0), _trim) # mane
	var hhead := _j(neck, "Head", Vector3(0, 0.32, 0.14))
	_mm(hhead, _box(0.13, 0.14, 0.30), Vector3(0, 0, 0.08), Vector3(deg_to_rad(16), 0, 0), _cloth)
	_mm(hhead, _box(0.135, 0.06, 0.14), Vector3(0, 0.055, 0.10), Vector3(deg_to_rad(16), 0, 0), _armor) # chanfron
	_mm(hhead, _cone(0.032, 0.09), Vector3(-0.05, 0.10, -0.02), Vector3.ZERO, _cloth)
	_mm(hhead, _cone(0.032, 0.09), Vector3(0.05, 0.10, -0.02), Vector3.ZERO, _cloth)
	# A living horse's face: dark wet eyes, flared nostrils, a mouth line.
	for hs in [-1.0, 1.0]:
		_mm(hhead, _sph_hi(0.014), Vector3(0.064 * hs, 0.048, 0.118), Vector3.ZERO, _eye_white)
		_mm(hhead, _sph_hi(0.008), Vector3(0.067 * hs, 0.048, 0.128), Vector3.ZERO, _iris)
		_mm(hhead, _sph_hi(0.009), Vector3(0.028 * hs, -0.005, 0.224), Vector3.ZERO, _iris)  # nostril
	_mm(hhead, _box(0.062, 0.006, 0.012), Vector3(0, -0.035, 0.215), Vector3(deg_to_rad(16), 0, 0), _hair)
	_mm(hhead, _cone(0.02, 0.07), Vector3(0, 0.085, 0.04), Vector3(deg_to_rad(-30), 0, 0), _hair) # forelock
	var rider := _j(horse, "Torso", Vector3(0, 0.26, -0.04))
	_mm(rider, _cap(0.115, 0.28), Vector3(0, 0.12, 0), Vector3.ZERO, _cloth)
	_mm(rider, _box(0.23, 0.20, 0.17), Vector3(0, 0.14, 0), Vector3.ZERO, _armor)
	_mm(rider, _box(0.25, 0.05, 0.19), Vector3(0, 0.02, 0), Vector3.ZERO, _leather)
	var rhead := _j(rider, "RiderHead", Vector3(0, 0.34, 0))
	_mm(rhead, _sph(0.10), Vector3.ZERO, Vector3.ZERO, _skin)
	_mm(rhead, _sph(0.115), Vector3(0, 0.035, 0), Vector3.ZERO, _armor)      # great helm
	_mm(rhead, _box(0.09, 0.018, 0.022), Vector3(0, 0.01, 0.105),
		Vector3.ZERO, _mat(Color(0.03, 0.03, 0.04), 0.0, 0.9))              # open visor slit
	for vs in [-1.0, 1.0]:
		_mm(rhead, _sph_hi(0.0085), Vector3(0.026 * vs, 0.01, 0.114), Vector3.ZERO, _eye_white)
	_mm(rhead, _cone(0.03, 0.14), Vector3(0, 0.16, -0.02), Vector3.ZERO, _trim)        # plume
	var arm := _j(rider, "ArmR", Vector3(0.15, 0.22, 0))
	_mm(arm, _sph(0.07), Vector3(0, 0.01, 0), Vector3.ZERO, _armor)
	_mm(arm, _cap(0.042, 0.20), Vector3(0, -0.10, 0), Vector3.ZERO, _armor)
	var hand := _j(arm, "HandR", Vector3(0, -0.20, 0))
	# Lance, couched and already pointing forward (+Z), steel tip + pennant.
	_mm(hand, _cyl(0.020, 0.028, 0.86), Vector3(0, 0, 0.30), Vector3(deg_to_rad(90), 0, 0), _leather)
	_mm(hand, _cone(0.05, 0.16), Vector3(0, 0, 0.76), Vector3(deg_to_rad(90), 0, 0), _steel)
	_mm(hand, _box(0.015, 0.07, 0.14), Vector3(0, 0.05, 0.60), Vector3.ZERO, _trim)     # pennant
	_mm(hand, _cyl(0.05, 0.05, 0.035), Vector3(0, 0, 0.12), Vector3(deg_to_rad(90), 0, 0), _trim) # guard
	return {"Body": horse, "Chest": rider, "Head": hhead, "RiderHead": rhead,
		"Legs": legs, "ArmR": arm, "HandR": hand, "Neck": neck}


func _build_bishop(rig: Node3D) -> Dictionary:
	var j := _humanoid(rig, 0.46, 0.46, 0.26, 0.24, true)
	# High cleric: an old bearded face under the banded mitre, stole, crozier.
	_build_face(j["Head"], {"aged": true, "beard": true})
	_mm(j["Head"], _cone(0.115, 0.30), Vector3(0, 0.21, 0), Vector3.ZERO, _cloth)
	_mm(j["Head"], _cyl(0.118, 0.118, 0.035), Vector3(0, 0.085, 0), Vector3.ZERO, _trim)
	_mm(j["Chest"], _box(0.055, 0.26, 0.02), Vector3(-0.07, 0.14, 0.105), Vector3.ZERO, _trim)
	_mm(j["Chest"], _box(0.055, 0.26, 0.02), Vector3(0.07, 0.14, 0.105), Vector3.ZERO, _trim)
	_mm(j["HandR"], _cyl(0.018, 0.021, 0.92), Vector3(0, 0.22, 0), Vector3.ZERO, _leather)
	_mm(j["HandR"], _torus(0.075, 0.026), Vector3(0, 0.70, 0), Vector3(deg_to_rad(90), 0, 0), _trim)
	_mm(j["HandR"], _sph(0.045), Vector3(0, 0.70, 0), Vector3.ZERO, _ember)  # caged orb
	# Bolt: parked at scale ~0 (glTF has no visibility track), flung by the cast.
	var bolt := _j(j["Chest"], "Bolt", Vector3(0.24, 0.40, 0.18))
	bolt.scale = Vector3(0.001, 0.001, 0.001)
	_mm(bolt, _sph(0.13), Vector3.ZERO, Vector3.ZERO, _ember)
	j["Bolt"] = bolt
	return j


func _build_rook(rig: Node3D) -> Dictionary:
	var hips := _j(rig, "Hips", Vector3(0, 0.30, 0))
	var legs: Array = []
	for side in [-1.0, 1.0]:
		var leg := _j(hips, "Leg%s" % ("L" if side < 0 else "R"), Vector3(0.13 * side, 0, 0))
		_mm(leg, _box(0.17, 0.30, 0.19), Vector3(0, -0.15, 0), Vector3.ZERO, _armor)
		_mm(leg, _box(0.19, 0.07, 0.26), Vector3(0, -0.295, 0.03), Vector3.ZERO, _leather)
		legs.append(leg)
	var torso := _j(hips, "Torso", Vector3(0, 0.02, 0))
	# Masonry golem: main block with mortar seams and corner studs.
	_mm(torso, _box(0.44, 0.42, 0.36), Vector3(0, 0.21, 0), Vector3.ZERO, _armor)
	_mm(torso, _box(0.455, 0.025, 0.375), Vector3(0, 0.16, 0), Vector3.ZERO, _leather)
	_mm(torso, _box(0.455, 0.025, 0.375), Vector3(0, 0.30, 0), Vector3.ZERO, _leather)
	_mm(torso, _box(0.47, 0.07, 0.39), Vector3(0, 0.06, 0), Vector3.ZERO, _trim)
	var head := _j(torso, "Head", Vector3(0, 0.47, 0))
	_mm(head, _box(0.40, 0.14, 0.34), Vector3.ZERO, Vector3.ZERO, _armor)
	for xz in [[-0.14, -0.12], [0.14, -0.12], [-0.14, 0.12], [0.14, 0.12]]:
		_mm(head, _box(0.11, 0.13, 0.11), Vector3(xz[0], 0.13, xz[1]), Vector3.ZERO, _armor)
	# The furnace face: heavy brow slab, ember eyes, a glowing cracked maw.
	_mm(head, _box(0.34, 0.05, 0.06), Vector3(0, 0.035, 0.165), Vector3(deg_to_rad(12), 0, 0), _armor)
	_mm(head, _box(0.06, 0.035, 0.02), Vector3(-0.09, -0.02, 0.175), Vector3.ZERO, _ember)
	_mm(head, _box(0.06, 0.035, 0.02), Vector3(0.09, -0.02, 0.175), Vector3.ZERO, _ember)
	_mm(torso, _box(0.16, 0.022, 0.02), Vector3(0, 0.40, 0.185), Vector3.ZERO, _ember)
	_mm(torso, _box(0.05, 0.018, 0.02), Vector3(-0.10, 0.385, 0.185), Vector3(0, 0, deg_to_rad(18)), _ember)
	_mm(torso, _box(0.05, 0.018, 0.02), Vector3(0.10, 0.385, 0.185), Vector3(0, 0, deg_to_rad(-18)), _ember)
	var out := {"Body": hips, "Chest": torso, "Head": head, "Legs": legs}
	for side in [-1.0, 1.0]:
		var nm: String = "L" if side < 0 else "R"
		var arm := _j(torso, "Arm%s" % nm, Vector3(0.27 * side, 0.34, 0))
		_mm(arm, _box(0.14, 0.34, 0.15), Vector3(0, -0.17, 0), Vector3.ZERO, _armor)
		_mm(arm, _box(0.155, 0.06, 0.165), Vector3(0, -0.02, 0), Vector3.ZERO, _trim)  # shoulder ring
		var hand := _j(arm, "Hand%s" % nm, Vector3(0, -0.36, 0))
		_mm(hand, _box(0.19, 0.17, 0.19), Vector3.ZERO, Vector3.ZERO, _armor)
		_mm(hand, _box(0.20, 0.05, 0.05), Vector3(0, 0.03, 0.08), Vector3.ZERO, _leather) # knuckles
		out["Arm%s" % nm] = arm
		out["Hand%s" % nm] = hand
	return out


func _build_queen(rig: Node3D) -> Dictionary:
	var j := _humanoid(rig, 0.48, 0.48, 0.28, 0.26, true)
	# Sorceress-queen: a poised face, swept hair, jeweled crown, scepter.
	_build_face(j["Head"], {"lips": true, "hair": true})
	_mm(j["Head"], _cyl(0.13, 0.105, 0.10), Vector3(0, 0.16, 0), Vector3.ZERO, _trim)
	for i in 5:
		var a: float = TAU * float(i) / 5.0
		_mm(j["Head"], _cone(0.026, 0.10), Vector3(cos(a) * 0.10, 0.25, sin(a) * 0.10),
			Vector3.ZERO, _trim)
		_mm(j["Head"], _sph(0.018), Vector3(cos(a) * 0.10, 0.31, sin(a) * 0.10),
			Vector3.ZERO, _ember)
	_mm(j["Chest"], _torus(0.10, 0.02), Vector3(0, 0.24, 0.06),
		Vector3(deg_to_rad(70), 0, 0), _trim)                                # necklace
	_mm(j["HandL"], _cyl(0.014, 0.014, 0.34), Vector3(0, 0.08, 0), Vector3.ZERO, _trim)
	_mm(j["HandL"], _sph(0.05), Vector3(0, 0.28, 0), Vector3.ZERO, _ember)   # scepter gem
	var vx := _j(j["Chest"], "Vortex", Vector3(0, 0.32, 0.30))
	vx.scale = Vector3(0.001, 0.001, 0.001)
	_mm(vx, _torus(0.22, 0.035), Vector3.ZERO, Vector3(deg_to_rad(90), 0, 0), _ember)
	_mm(vx, _torus(0.145, 0.030), Vector3.ZERO, Vector3(deg_to_rad(66), 0, 0), _ember)
	j["Vortex"] = vx
	return j


func _build_king(rig: Node3D) -> Dictionary:
	var j := _humanoid(rig, 0.38, 0.38, 0.28, 0.26, false)
	# The monarch: a stern bearded face beneath the jeweled crown; longsword,
	# heater shield with a gold chevron, and the cape.
	_build_face(j["Head"], {"beard": true, "hair": true})
	_mm(j["Head"], _cyl(0.14, 0.115, 0.11), Vector3(0, 0.16, 0), Vector3.ZERO, _trim)
	for i in 4:
		var a: float = TAU * float(i) / 4.0
		_mm(j["Head"], _cone(0.030, 0.11), Vector3(cos(a) * 0.105, 0.26, sin(a) * 0.105),
			Vector3.ZERO, _trim)
		_mm(j["Head"], _sph(0.02), Vector3(cos(a) * 0.105, 0.325, sin(a) * 0.105),
			Vector3.ZERO, _ember)
	_mm(j["Chest"], _box(0.30, 0.44, 0.045), Vector3(0, 0.06, -0.135),
		Vector3(deg_to_rad(-6), 0, 0), _cloth)                               # cape
	_mm(j["Chest"], _box(0.30, 0.05, 0.05), Vector3(0, 0.27, -0.12),
		Vector3(deg_to_rad(-6), 0, 0), _trim)                                # cape clasp
	_mm(j["HandR"], _box(0.05, 0.66, 0.015), Vector3(0, 0.31, 0), Vector3.ZERO, _steel)
	_mm(j["HandR"], _box(0.018, 0.52, 0.017), Vector3(0, 0.33, 0), Vector3.ZERO, _trim) # fuller
	_mm(j["HandR"], _box(0.20, 0.04, 0.05), Vector3(0, 0.02, 0), Vector3.ZERO, _trim)   # crossguard
	_mm(j["HandR"], _sph(0.035), Vector3(0, -0.055, 0), Vector3.ZERO, _trim)            # pommel
	_mm(j["HandL"], _box(0.04, 0.32, 0.26), Vector3(-0.03, -0.02, 0.02), Vector3.ZERO, _armor)
	_mm(j["HandL"], _box(0.045, 0.05, 0.27), Vector3(-0.03, 0.02, 0.02), Vector3.ZERO, _trim)
	return j


# ---------------------------------------------------------------------------
# Track helpers — joint-keyed, and a no-op when an archetype lacks that joint
# ---------------------------------------------------------------------------

func _rot_path(a: Animation, path: String, keys: Array) -> void:
	var t := a.add_track(Animation.TYPE_ROTATION_3D)
	a.track_set_path(t, NodePath(path))
	for k in keys:
		a.rotation_track_insert_key(t, k[0], Quaternion.from_euler(k[1]))


func _rot(a: Animation, p: Dictionary, key: String, keys: Array) -> void:
	if p.has(key):
		_rot_path(a, String(p[key]), keys)


func _pos(a: Animation, p: Dictionary, key: String, keys: Array) -> void:
	if not p.has(key):
		return
	var t := a.add_track(Animation.TYPE_POSITION_3D)
	a.track_set_path(t, NodePath(String(p[key])))
	# Position tracks REPLACE the local position, so add the rest pose back in and
	# let every caller express motion as a plain offset.
	var base: Vector3 = _rest.get(key, Vector3.ZERO)
	for k in keys:
		a.position_track_insert_key(t, k[0], base + (k[1] as Vector3))


func _scl(a: Animation, p: Dictionary, key: String, keys: Array) -> void:
	if not p.has(key):
		return
	var t := a.add_track(Animation.TYPE_SCALE_3D)
	a.track_set_path(t, NodePath(String(p[key])))
	for k in keys:
		a.scale_track_insert_key(t, k[0], k[1])


## Quaternion tracks always take the short path, so a multi-turn spin has to be
## spelled out a quarter-turn at a time.
func _spin(a: Animation, p: Dictionary, key: String, turns: float, length: float) -> void:
	if not p.has(key):
		return
	var steps := int(round(turns * 4.0))
	var keys: Array = []
	for i in steps + 1:
		keys.append([length * float(i) / float(steps), Vector3(0, PI * 0.5 * i, 0)])
	_rot_path(a, String(p[key]), keys)


## Alternating leg swing. Works for two legs and for a horse's diagonal pairs.
func _walk_legs(a: Animation, p: Dictionary, length: float, amp: float) -> void:
	var legs: Array = p.get("Legs", [])
	for idx in legs.size():
		var phase: float = 0.5 if (idx == 1 or idx == 2) else 0.0
		var keys: Array = []
		for i in 5:
			var f: float = float(i) / 4.0
			keys.append([length * f, Vector3(sin(TAU * (f + phase)) * amp, 0, 0)])
		_rot_path(a, String(legs[idx]), keys)


## Both arms at once, mirrored on Z so they splay outward rather than in.
func _arms(a: Animation, p: Dictionary, keys: Array) -> void:
	for nm in ["ArmL", "ArmR"]:
		var sign: float = -1.0 if nm == "ArmL" else 1.0
		var mirrored: Array = []
		for k in keys:
			var v: Vector3 = k[1]
			mirrored.append([k[0], Vector3(v.x, v.y * sign, v.z * sign)])
		_rot(a, p, nm, mirrored)


# ---------------------------------------------------------------------------
# Generic clips — driven by whichever joints the archetype has
# ---------------------------------------------------------------------------

func _clip_idle(p: Dictionary) -> Animation:
	var a := Animation.new()
	a.length = 2.8
	a.loop_mode = Animation.LOOP_LINEAR
	# Breathing plus a lazy weight shift — alive, never distracting.
	_rot(a, p, "Chest", [[0.0, Vector3.ZERO], [1.4, Vector3(0.035, 0.02, 0.01)], [2.8, Vector3.ZERO]])
	_rot(a, p, "Head", [[0.0, Vector3.ZERO], [0.9, Vector3(-0.04, 0.09, 0)],
		[1.9, Vector3(-0.02, -0.08, 0)], [2.8, Vector3.ZERO]])
	_arms(a, p, [[0.0, Vector3.ZERO], [1.4, Vector3(0.075, 0, 0.03)], [2.8, Vector3.ZERO]])
	_pos(a, p, "Body", [[0.0, Vector3.ZERO], [0.7, Vector3(0.008, 0.012, 0)],
		[1.4, Vector3(0, 0.018, 0)], [2.1, Vector3(-0.008, 0.010, 0)], [2.8, Vector3.ZERO]])
	return a


func _clip_select(p: Dictionary) -> Animation:
	# A proper salute: hop to attention, weapon-arm flourish, chin up.
	# main.gd also reuses this as the post-battle victory pose.
	var a := Animation.new()
	a.length = 0.9
	a.loop_mode = Animation.LOOP_LINEAR
	_rot(a, p, "ArmR", [[0.0, Vector3.ZERO], [0.22, Vector3(-1.05, 0, -0.20)],
		[0.5, Vector3(-0.85, 0, -0.10)], [0.9, Vector3.ZERO]])
	_rot(a, p, "ArmL", [[0.0, Vector3.ZERO], [0.22, Vector3(0.25, 0, -0.30)], [0.9, Vector3.ZERO]])
	_rot(a, p, "Head", [[0.0, Vector3.ZERO], [0.3, Vector3(-0.18, 0, 0)], [0.9, Vector3.ZERO]])
	_rot(a, p, "Chest", [[0.0, Vector3.ZERO], [0.3, Vector3(-0.08, 0, 0)], [0.9, Vector3.ZERO]])
	_pos(a, p, "Body", [[0.0, Vector3.ZERO], [0.16, Vector3(0, 0.09, 0)],
		[0.34, Vector3(0, 0.02, 0)], [0.5, Vector3(0, 0.05, 0)], [0.9, Vector3.ZERO]])
	return a


func _clip_move(p: Dictionary) -> Animation:
	var a := Animation.new()
	a.length = 0.62
	a.loop_mode = Animation.LOOP_LINEAR
	_walk_legs(a, p, 0.62, 0.5)
	# Arms counter-swing against the legs.
	_rot(a, p, "ArmR", [[0.0, Vector3(-0.35, 0, 0)], [0.31, Vector3(0.35, 0, 0)],
		[0.62, Vector3(-0.35, 0, 0)]])
	_rot(a, p, "ArmL", [[0.0, Vector3(0.35, 0, 0)], [0.31, Vector3(-0.35, 0, 0)],
		[0.62, Vector3(0.35, 0, 0)]])
	_rot(a, p, "Chest", [[0.0, Vector3(0.10, 0.09, 0)], [0.31, Vector3(0.10, -0.09, 0)],
		[0.62, Vector3(0.10, 0.09, 0)]])
	# Two bobs per stride; a gown-wearer has no legs, so this carries the walk.
	_pos(a, p, "Body", [[0.0, Vector3.ZERO], [0.155, Vector3(0, 0.032, 0)],
		[0.31, Vector3.ZERO], [0.465, Vector3(0, 0.032, 0)], [0.62, Vector3.ZERO]])
	return a


## The victim's guard: a flinch into a crouched block, held (non-looping) until
## the blow lands and the death clip takes over. Played by the animator at
## WINDUP — seeing the defender react is half of what makes a hit feel real.
func _clip_brace(p: Dictionary) -> Animation:
	var a := Animation.new()
	a.length = 0.35
	_arms(a, p, [[0.0, Vector3.ZERO], [0.16, Vector3(-1.40, 0, -0.60)],
		[0.35, Vector3(-1.32, 0, -0.55)]])
	_rot(a, p, "Head", [[0.0, Vector3.ZERO], [0.16, Vector3(0.32, 0, 0)],
		[0.35, Vector3(0.30, 0, 0)]])
	_rot(a, p, "Chest", [[0.0, Vector3.ZERO], [0.16, Vector3(0.24, 0, 0)],
		[0.35, Vector3(0.22, 0, 0)]])
	_pos(a, p, "Body", [[0.0, Vector3.ZERO], [0.16, Vector3(0, -0.07, -0.05)],
		[0.35, Vector3(0, -0.065, -0.05)]])
	return a


# ---------------------------------------------------------------------------
# Attacks — each strike lands on the impact fraction BattleAnimator declares
# ---------------------------------------------------------------------------

func _clip_attack(tname: String, p: Dictionary) -> Animation:
	# Every strike is a three-act vignette — anticipation, hit, follow-through —
	# with the hit landing on the impact_at fraction BattleAnimator declares.
	var a := Animation.new()
	match tname:
		"pawn":  # scrappy brawler: coil low, feint, skewer, yank it back out (hit 0.9/1.4 = 0.64)
			a.length = 1.4
			_walk_legs(a, p, 0.7, 0.30)
			_rot(a, p, "ArmR", [[0.0, Vector3.ZERO], [0.35, Vector3(-1.10, 0, 0.15)],
				[0.55, Vector3(-1.25, 0, 0.20)], [0.9, Vector3(1.75, 0, 0)],
				[1.05, Vector3(1.65, 0, 0)], [1.25, Vector3(0.6, 0, 0)], [1.4, Vector3.ZERO]])
			_rot(a, p, "ArmL", [[0.0, Vector3.ZERO], [0.35, Vector3(0.45, 0, -0.55)],
				[0.9, Vector3(-0.50, 0, -0.65)], [1.4, Vector3.ZERO]])
			_rot(a, p, "Chest", [[0.0, Vector3.ZERO], [0.35, Vector3(-0.22, 0.40, 0)],
				[0.55, Vector3(-0.26, 0.45, 0)], [0.9, Vector3(0.40, -0.30, 0)],
				[1.05, Vector3(0.34, -0.24, 0)], [1.4, Vector3.ZERO]])
			_rot(a, p, "Head", [[0.0, Vector3.ZERO], [0.35, Vector3(-0.15, 0.2, 0)],
				[0.9, Vector3(0.12, -0.1, 0)], [1.4, Vector3.ZERO]])
			_pos(a, p, "Body", [[0.0, Vector3.ZERO], [0.35, Vector3(0, -0.10, -0.12)],
				[0.55, Vector3(0, -0.11, -0.15)], [0.9, Vector3(0, 0.02, 0.42)],
				[1.05, Vector3(0, 0, 0.38)], [1.4, Vector3.ZERO]])
		"knight":  # war-horse: rear high, pawing the air, then a thunder charge (hit 0.93/1.5 = 0.62)
			a.length = 1.5
			_rot(a, p, "Body", [[0.0, Vector3.ZERO], [0.22, Vector3(-0.55, 0, 0)],
				[0.40, Vector3(-0.85, 0, 0)], [0.60, Vector3(-0.25, 0, 0)],
				[0.93, Vector3(0.18, 0, 0)], [1.10, Vector3(0.12, 0, 0)], [1.5, Vector3.ZERO]])
			_pos(a, p, "Body", [[0.0, Vector3.ZERO], [0.40, Vector3(0, 0.26, -0.10)],
				[0.60, Vector3(0, 0.06, 0.10)], [0.93, Vector3(0, 0.02, 0.55)],
				[1.10, Vector3(0, 0, 0.48)], [1.5, Vector3.ZERO]])
			# Legs by hand: forelegs paw during the rear, all four gallop the charge.
			var fore := [String((p["Legs"] as Array)[0]), String((p["Legs"] as Array)[1])]
			var hind := [String((p["Legs"] as Array)[2]), String((p["Legs"] as Array)[3])]
			for i in 2:
				var ph: float = 0.12 * float(i)
				_rot_path(a, fore[i], [[0.0, Vector3.ZERO], [0.22 + ph, Vector3(-1.15, 0, 0)],
					[0.34 + ph, Vector3(-0.65, 0, 0)], [0.46 + ph, Vector3(-1.05, 0, 0)],
					[0.62, Vector3(-0.3, 0, 0)], [0.75, Vector3(0.7, 0, 0)],
					[0.88, Vector3(-0.7, 0, 0)], [1.01, Vector3(0.5, 0, 0)], [1.5, Vector3.ZERO]])
				_rot_path(a, hind[i], [[0.0, Vector3.ZERO], [0.40, Vector3(0.45, 0, 0)],
					[0.62, Vector3(0.3, 0, 0)], [0.75, Vector3(-0.7, 0, 0)],
					[0.88, Vector3(0.7, 0, 0)], [1.01, Vector3(-0.5, 0, 0)], [1.5, Vector3.ZERO]])
			_rot(a, p, "Neck", [[0.0, Vector3.ZERO], [0.40, Vector3(-0.35, 0, 0)],
				[0.93, Vector3(0.15, 0, 0)], [1.10, Vector3(-0.30, 0, 0)], [1.5, Vector3.ZERO]])
			_rot(a, p, "Head", [[0.0, Vector3.ZERO], [0.40, Vector3(-0.30, 0, 0)],
				[1.10, Vector3(0.25, -0.2, 0)], [1.5, Vector3.ZERO]])
			_rot(a, p, "Chest", [[0.0, Vector3.ZERO], [0.40, Vector3(-0.40, 0, 0)],
				[0.93, Vector3(0.30, 0, 0)], [1.5, Vector3.ZERO]])
			_rot(a, p, "ArmR", [[0.0, Vector3.ZERO], [0.40, Vector3(0.40, 0, 0)],
				[0.70, Vector3(-0.20, 0, 0)], [0.93, Vector3(-0.42, 0, 0)], [1.5, Vector3.ZERO]])
		"bishop":  # dark ritual: bow, inscribe the sign, raise the comet, hurl it (hit 0.88/1.6 = 0.55)
			a.length = 1.6
			_rot(a, p, "ArmR", [[0.0, Vector3.ZERO], [0.30, Vector3(0.55, 0, 0.25)],
				[0.70, Vector3(-1.70, 0, 0.10)], [0.88, Vector3(0.85, 0, 0)],
				[1.10, Vector3(0.55, 0, 0)], [1.6, Vector3.ZERO]])
			_rot(a, p, "ArmL", [[0.0, Vector3.ZERO], [0.25, Vector3(-0.45, 0, -0.70)],
				[0.45, Vector3(-0.95, 0, -0.35)], [0.70, Vector3(-1.30, 0, -0.55)],
				[0.88, Vector3(0.30, 0, -0.25)], [1.6, Vector3.ZERO]])
			_rot(a, p, "Chest", [[0.0, Vector3.ZERO], [0.30, Vector3(0.30, 0, 0)],
				[0.70, Vector3(-0.30, 0, 0)], [0.88, Vector3(0.34, 0, 0)],
				[1.10, Vector3(0.20, 0, 0)], [1.6, Vector3.ZERO]])
			_rot(a, p, "Head", [[0.0, Vector3.ZERO], [0.30, Vector3(0.35, 0, 0)],
				[0.70, Vector3(-0.40, 0, 0)], [0.88, Vector3(0.15, 0, 0)], [1.6, Vector3.ZERO]])
			_pos(a, p, "Body", [[0.0, Vector3.ZERO], [0.30, Vector3(0, -0.08, -0.05)],
				[0.70, Vector3(0, 0.10, -0.02)], [0.88, Vector3(0, -0.02, 0.10)],
				[1.10, Vector3(0, 0, 0.04)], [1.6, Vector3.ZERO]])
			_scl(a, p, "Bolt", [[0.25, Vector3(0.001, 0.001, 0.001)], [0.55, Vector3(0.6, 0.6, 0.6)],
				[0.72, Vector3(1.45, 1.45, 1.45)], [0.88, Vector3(1.25, 1.25, 1.25)],
				[1.02, Vector3(0.5, 0.5, 0.5)], [1.12, Vector3(0.001, 0.001, 0.001)]])
			_pos(a, p, "Bolt", [[0.25, Vector3(-0.24, 0.15, -0.18)], [0.72, Vector3(-0.24, 0.42, -0.10)],
				[0.88, Vector3(-0.14, 0.10, 0.60)], [1.02, Vector3(-0.05, -0.10, 1.45)],
				[1.12, Vector3(0, -0.18, 1.95)]])
			_spin(a, p, "Bolt", 1.5, 1.12)
		"rook":  # earthquake golem: two dread stomps, arch back, bury both fists (hit 1.12/1.8 = 0.62)
			a.length = 1.8
			var legs: Array = p.get("Legs", [])
			if legs.size() == 2:
				_rot_path(a, String(legs[0]), [[0.0, Vector3.ZERO], [0.15, Vector3(-0.75, 0, 0)],
					[0.28, Vector3.ZERO], [1.8, Vector3.ZERO]])
				_rot_path(a, String(legs[1]), [[0.28, Vector3.ZERO], [0.42, Vector3(-0.75, 0, 0)],
					[0.55, Vector3.ZERO], [1.8, Vector3.ZERO]])
			_pos(a, p, "Body", [[0.0, Vector3.ZERO], [0.28, Vector3(0, -0.06, 0.08)],
				[0.55, Vector3(0, -0.06, 0.16)], [0.90, Vector3(0, 0.16, 0.12)],
				[1.12, Vector3(0, -0.16, 0.26)], [1.35, Vector3(0, -0.12, 0.24)],
				[1.8, Vector3.ZERO]])
			_arms(a, p, [[0.0, Vector3.ZERO], [0.55, Vector3(-0.6, 0, 0.15)],
				[0.90, Vector3(-2.75, 0, 0.30)], [1.12, Vector3(0.75, 0, 0.10)],
				[1.40, Vector3(0.65, 0, 0.08)], [1.8, Vector3.ZERO]])
			_rot(a, p, "Chest", [[0.0, Vector3.ZERO], [0.90, Vector3(-0.45, 0, 0)],
				[1.12, Vector3(0.55, 0, 0)], [1.40, Vector3(0.45, 0, 0)], [1.8, Vector3.ZERO]])
			_rot(a, p, "Head", [[0.0, Vector3.ZERO], [0.90, Vector3(-0.30, 0, 0)],
				[1.12, Vector3(0.25, 0, 0)], [1.8, Vector3.ZERO]])
			_scl(a, p, "Rig", [[0.0, Vector3.ONE], [0.90, Vector3(0.94, 1.10, 0.94)],
				[1.12, Vector3(1.16, 0.82, 1.16)], [1.40, Vector3(1.06, 0.94, 1.06)],
				[1.65, Vector3.ONE]])
		"queen":  # sorceress: rise, conjure a huge spinning vortex, cast it down, turn away (hit 0.94/1.7 = 0.55)
			a.length = 1.7
			_arms(a, p, [[0.0, Vector3.ZERO], [0.20, Vector3(-0.8, 0, 0.9)],
				[0.42, Vector3(-2.35, 0, 0.40)], [0.80, Vector3(-2.45, 0, 0.30)],
				[0.94, Vector3(0.55, 0, 0.15)], [1.20, Vector3(0.35, 0, 0.10)], [1.7, Vector3.ZERO]])
			_rot(a, p, "Chest", [[0.0, Vector3.ZERO], [0.42, Vector3(-0.24, 0, 0)],
				[0.94, Vector3(0.34, 0, 0)], [1.25, Vector3(0.05, 0.40, 0)], [1.7, Vector3.ZERO]])
			_rot(a, p, "Head", [[0.0, Vector3.ZERO], [0.42, Vector3(-0.28, 0, 0)],
				[0.94, Vector3(0.18, 0, 0)], [1.25, Vector3(-0.05, 0.45, 0)], [1.7, Vector3.ZERO]])
			_pos(a, p, "Body", [[0.0, Vector3.ZERO], [0.42, Vector3(0, 0.12, -0.04)],
				[0.94, Vector3(0, 0.02, 0.06)], [1.7, Vector3.ZERO]])
			_spin(a, p, "Vortex", 4.0, 1.7)
			_scl(a, p, "Vortex", [[0.25, Vector3(0.001, 0.001, 0.001)], [0.50, Vector3.ONE],
				[0.80, Vector3(1.7, 1.7, 1.7)], [0.94, Vector3(1.5, 1.5, 1.5)],
				[1.12, Vector3(0.6, 0.6, 0.6)], [1.25, Vector3(0.001, 0.001, 0.001)]])
			_pos(a, p, "Vortex", [[0.50, Vector3(0, 0.30, 0)], [0.80, Vector3(0, 0.45, 0.10)],
				[0.94, Vector3(0, 0.05, 0.70)], [1.12, Vector3(0, -0.18, 1.55)],
				[1.25, Vector3(0, -0.25, 1.95)]])
			_scl(a, p, "Rig", [[0.0, Vector3.ONE], [0.80, Vector3(1.04, 1.03, 1.04)],
				[0.94, Vector3(0.98, 1.0, 0.98)], [1.25, Vector3.ONE]])
		_:  # king: salute, full overhead flourish, one executioner's cleave (hit 1.3/2.0 = 0.65)
			a.length = 2.0
			_walk_legs(a, p, 1.0, 0.24)
			_rot(a, p, "ArmR", [[0.0, Vector3.ZERO], [0.35, Vector3(-1.50, 0, 0)],
				[0.60, Vector3(-1.45, 0, 0.10)], [0.85, Vector3(-2.30, 0, -0.75)],
				[1.05, Vector3(-2.70, 0, -0.35)], [1.30, Vector3(1.25, 0, 0.30)],
				[1.50, Vector3(1.15, 0, 0.25)], [1.72, Vector3(0.9, 0, -0.3)],
				[1.82, Vector3(1.0, 0, 0.1)], [2.0, Vector3.ZERO]])
			_rot(a, p, "ArmL", [[0.0, Vector3.ZERO], [0.60, Vector3(-0.30, 0, 0.55)],
				[1.30, Vector3(0.50, 0, 0.80)], [2.0, Vector3.ZERO]])
			_rot(a, p, "Chest", [[0.0, Vector3.ZERO], [0.35, Vector3(-0.10, 0, 0)],
				[1.05, Vector3(-0.35, -0.45, 0)], [1.30, Vector3(0.40, 0.38, 0)],
				[1.50, Vector3(0.34, 0.30, 0)], [2.0, Vector3.ZERO]])
			_rot(a, p, "Head", [[0.0, Vector3.ZERO], [0.35, Vector3(0.20, 0, 0)],
				[1.05, Vector3(-0.15, -0.25, 0)], [1.30, Vector3(0.25, 0.20, 0)], [2.0, Vector3.ZERO]])
			_pos(a, p, "Body", [[0.0, Vector3.ZERO], [0.85, Vector3(0, 0.05, -0.08)],
				[1.30, Vector3(0, -0.06, 0.35)], [1.50, Vector3(0, -0.04, 0.30)],
				[2.0, Vector3.ZERO]])
	return a


## The rook's bespoke finisher for royalty: seize the victim, hoist it to the
## battlement-maw, gulp it down, pat the belly. Pure 1988.
## Hit lands at the hoist-to-mouth beat: 1.1/2.2 = impact_at 0.5.
func _clip_attack_devour(p: Dictionary) -> Animation:
	var a := Animation.new()
	a.length = 2.2
	# Loom over the prey, arms spreading wide like a bear trap.
	_rot(a, p, "ArmL", [[0.0, Vector3.ZERO], [0.50, Vector3(-1.15, 0, -1.05)],
		[0.90, Vector3(-0.55, 0, -0.15)], [1.10, Vector3(-2.60, 0, -0.25)],
		[1.35, Vector3(-2.85, 0, -0.10)], [1.60, Vector3(-0.6, 0, -0.2)], [2.2, Vector3.ZERO]])
	_rot(a, p, "ArmR", [[0.0, Vector3.ZERO], [0.50, Vector3(-1.15, 0, 1.05)],
		[0.90, Vector3(-0.55, 0, 0.15)], [1.10, Vector3(-2.60, 0, 0.25)],
		[1.35, Vector3(-2.85, 0, 0.10)], [1.75, Vector3(0.85, 0, 0.55)],
		[1.95, Vector3(0.70, 0, 0.45)], [2.2, Vector3.ZERO]])
	_rot(a, p, "Chest", [[0.0, Vector3.ZERO], [0.50, Vector3(0.42, 0, 0)],
		[0.90, Vector3(0.30, 0, 0)], [1.10, Vector3(-0.50, 0, 0)],
		[1.50, Vector3(-0.35, 0, 0)], [1.75, Vector3(0.10, 0, 0)], [2.2, Vector3.ZERO]])
	_rot(a, p, "Head", [[0.0, Vector3.ZERO], [0.50, Vector3(0.30, 0, 0)],
		[1.10, Vector3(-0.55, 0, 0)], [1.35, Vector3(-0.30, 0.15, 0)],
		[1.60, Vector3(0.15, -0.10, 0)], [2.2, Vector3.ZERO]])
	_pos(a, p, "Body", [[0.0, Vector3.ZERO], [0.50, Vector3(0, -0.10, 0.16)],
		[0.90, Vector3(0, -0.14, 0.22)], [1.10, Vector3(0, 0.12, 0.10)],
		[1.50, Vector3(0, 0.06, 0.06)], [1.75, Vector3(0, -0.06, 0)], [2.2, Vector3.ZERO]])
	# The gulp travels down: chest bulges, then the whole rig settles heavier.
	_scl(a, p, "Chest", [[1.10, Vector3.ONE], [1.35, Vector3(1.18, 1.10, 1.18)],
		[1.60, Vector3(1.04, 1.0, 1.04)], [1.9, Vector3.ONE]])
	_scl(a, p, "Rig", [[0.0, Vector3.ONE], [1.60, Vector3(1.0, 1.0, 1.0)],
		[1.75, Vector3(1.08, 0.94, 1.08)], [1.95, Vector3(0.98, 1.03, 0.98)],
		[2.15, Vector3.ONE]])
	return a


# ---------------------------------------------------------------------------
# Deaths — the defender's half of the choreography
# ---------------------------------------------------------------------------

func _clip_death(kind: String, p: Dictionary) -> Animation:
	# Deaths are the show. Each one is a staged performance, not a fade-out,
	# and none of them return to rest — the corpse pose holds until cleanup.
	var a := Animation.new()
	match kind:
		"die_squash":  # flattened under the golem: terror, crush, struggle, pancake, twitch
			a.length = 1.1
			_arms(a, p, [[0.0, Vector3.ZERO], [0.10, Vector3(-2.30, 0, 0.55)],
				[0.30, Vector3(0.25, 0, 1.30)], [0.70, Vector3(0.20, 0, 1.45)],
				[1.1, Vector3(0.20, 0, 1.45)]])
			_rot(a, p, "Head", [[0.0, Vector3.ZERO], [0.10, Vector3(-0.55, 0, 0)],
				[0.30, Vector3(0.35, 0, 0)], [1.1, Vector3(0.45, 0, 0)]])
			_scl(a, p, "Rig", [[0.0, Vector3.ONE], [0.10, Vector3(0.96, 1.06, 0.96)],
				[0.30, Vector3(1.28, 0.52, 1.28)], [0.38, Vector3(1.24, 0.58, 1.24)],
				[0.46, Vector3(1.30, 0.50, 1.30)], [0.70, Vector3(1.62, 0.08, 1.62)],
				[0.88, Vector3(1.60, 0.06, 1.60)], [0.96, Vector3(1.58, 0.11, 1.58)],
				[1.1, Vector3(1.62, 0.06, 1.62)]])
			_rot(a, p, "Rig", [[0.30, Vector3.ZERO], [0.38, Vector3(0, 0.12, 0)],
				[0.46, Vector3(0, -0.12, 0)], [0.60, Vector3(0, 0.06, 0)], [0.70, Vector3.ZERO]])
		"die_burn":  # immolated: ignite, violent shudder, one last flare, spiral off upward
			a.length = 1.4
			_arms(a, p, [[0.0, Vector3.ZERO], [0.15, Vector3(-2.70, 0, 0.45)],
				[0.55, Vector3(-2.55, 0, 0.65)], [1.4, Vector3(-2.95, 0, 0.55)]])
			_rot(a, p, "Head", [[0.0, Vector3.ZERO], [0.15, Vector3(-0.55, 0, 0)],
				[0.55, Vector3(-0.40, 0.25, 0)], [1.4, Vector3(-0.65, 0, 0)]])
			# Shudder rides on the chest so the rig track is free for the spiral.
			_rot(a, p, "Chest", [[0.0, Vector3.ZERO], [0.22, Vector3(0, 0.22, 0.06)],
				[0.34, Vector3(0, -0.22, -0.06)], [0.46, Vector3(0, 0.18, 0.05)],
				[0.58, Vector3(0, -0.15, -0.04)], [0.70, Vector3(0, 0.10, 0)],
				[0.82, Vector3.ZERO]])
			_spin(a, p, "Rig", 1.5, 1.4)
			_scl(a, p, "Rig", [[0.0, Vector3.ONE], [0.55, Vector3(0.94, 1.05, 0.94)],
				[0.72, Vector3(1.10, 1.12, 1.10)], [0.85, Vector3(0.80, 0.95, 0.80)],
				[1.4, Vector3(0.02, 0.02, 0.02)]])
			_pos(a, p, "Rig", [[0.0, Vector3.ZERO], [0.72, Vector3(0, 0.10, 0)],
				[1.4, Vector3(0, 0.62, 0)]])
		"die_dissolve":  # seized by the vortex: yanked, taffy-stretched, spun apart
			a.length = 1.4
			_spin(a, p, "Rig", 3.5, 1.4)
			_arms(a, p, [[0.0, Vector3.ZERO], [0.25, Vector3(0.9, 0, 1.30)],
				[0.80, Vector3(-1.4, 0, 1.45)], [1.4, Vector3(-1.7, 0, 1.5)]])
			_rot(a, p, "Head", [[0.0, Vector3.ZERO], [0.25, Vector3(0.40, 0, 0)],
				[0.80, Vector3(-0.35, 0, 0)], [1.4, Vector3(-0.5, 0, 0)]])
			_pos(a, p, "Rig", [[0.0, Vector3.ZERO], [0.25, Vector3(0, 0.05, 0.14)],
				[0.80, Vector3(0, 0.35, 0.10)], [1.4, Vector3(0, 0.75, 0)]])
			_scl(a, p, "Rig", [[0.0, Vector3.ONE], [0.25, Vector3(0.88, 1.18, 0.88)],
				[0.60, Vector3(0.72, 1.35, 0.72)], [1.0, Vector3(0.40, 0.9, 0.40)],
				[1.4, Vector3(0.02, 0.02, 0.02)]])
		_:  # plain death: hit react, stagger, clutch, one last reach, full timber
			a.length = 1.5
			_rot(a, p, "Chest", [[0.0, Vector3.ZERO], [0.12, Vector3(-0.55, 0.15, 0)],
				[0.35, Vector3(-0.30, 0.08, 0)], [0.60, Vector3(0.35, 0, 0)],
				[0.95, Vector3(0.15, -0.10, 0)], [1.5, Vector3(0.28, 0, 0)]])
			_rot(a, p, "Head", [[0.0, Vector3.ZERO], [0.12, Vector3(-0.50, 0, 0)],
				[0.60, Vector3(0.30, 0, 0)], [0.95, Vector3(-0.10, 0.25, 0)],
				[1.25, Vector3(0.30, 0.30, 0)], [1.5, Vector3(0.42, 0.30, 0)]])
			_rot(a, p, "ArmR", [[0.0, Vector3.ZERO], [0.12, Vector3(-1.10, 0, 0.40)],
				[0.60, Vector3(1.15, 0, 0.20)], [0.95, Vector3(-1.55, 0, 0.15)],
				[1.25, Vector3(-0.5, 0, 0.55)], [1.5, Vector3(-0.25, 0, 0.70)]])
			_rot(a, p, "ArmL", [[0.0, Vector3.ZERO], [0.12, Vector3(-0.90, 0, -0.45)],
				[0.60, Vector3(1.05, 0, -0.25)], [1.25, Vector3(-0.35, 0, -0.60)],
				[1.5, Vector3(-0.20, 0, -0.75)]])
			var legs: Array = p.get("Legs", [])
			for idx in legs.size():
				var s: float = -1.0 if idx % 2 == 0 else 1.0
				_rot_path(a, String(legs[idx]), [[0.0, Vector3.ZERO],
					[0.35, Vector3(0.45 * s, 0, 0)], [0.60, Vector3(-0.30 * s, 0, 0)],
					[0.95, Vector3(0.55, 0, 0)], [1.5, Vector3(0.65, 0, 0)]])
			_pos(a, p, "Body", [[0.0, Vector3.ZERO], [0.12, Vector3(0, 0, -0.08)],
				[0.35, Vector3(0, -0.06, -0.16)], [0.60, Vector3(0, -0.20, -0.18)],
				[0.95, Vector3(0, -0.16, -0.14)], [1.5, Vector3(0, -0.14, -0.12)]])
			_rot(a, p, "Rig", [[0.0, Vector3.ZERO], [0.60, Vector3(-0.18, 0, 0)],
				[0.95, Vector3(-0.35, 0, 0)], [1.18, Vector3(-1.05, 0, 0)],
				[1.38, Vector3(-1.62, 0, 0)], [1.46, Vector3(-1.52, 0, 0)],
				[1.5, Vector3(-1.58, 0, 0)]])
			_pos(a, p, "Rig", [[0.0, Vector3.ZERO], [0.95, Vector3(0, 0.04, -0.10)],
				[1.5, Vector3(0, 0.03, -0.22)]])
	return a
