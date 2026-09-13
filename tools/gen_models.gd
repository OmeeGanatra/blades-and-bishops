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
var _body: StandardMaterial3D
var _accent: StandardMaterial3D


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
	# Reuse the game's own palette so the rigs match the established look.
	_body = PieceMeshFactory._body_material(is_white)
	_accent = PieceMeshFactory._accent_material(is_white)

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

func _j(parent: Node, nm: String, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.name = nm
	n.position = pos
	parent.add_child(n)
	return n


## Attach a mesh. glTF reads surface materials, not material_override.
func _m(parent: Node3D, mesh: Mesh, pos: Vector3, rot: Vector3 = Vector3.ZERO,
		accent: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mesh.surface_set_material(0, _accent if accent else _body)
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
		# A gown hides the legs; it still sways and buckles as one piece.
		_m(hips, _cyl(0.17, 0.30, leg_len), Vector3(0, -leg_len * 0.5, 0))
	else:
		for side in [-1.0, 1.0]:
			var leg := _j(hips, "Leg%s" % ("L" if side < 0 else "R"),
				Vector3(0.085 * side, 0, 0))
			_m(leg, _box(0.11, leg_len, 0.13), Vector3(0, -leg_len * 0.5, 0))
			_m(leg, _box(0.12, 0.06, 0.19), Vector3(0, -leg_len + 0.03, 0.03), Vector3.ZERO, true)
			legs.append(leg)

	var torso := _j(hips, "Torso", Vector3(0, 0.02, 0))
	_m(torso, _box(0.30, 0.30, 0.20), Vector3(0, 0.15, 0))
	_m(torso, _box(0.32, 0.07, 0.22), Vector3(0, 0.02, 0), Vector3.ZERO, true)

	var head := _j(torso, "Head", Vector3(0, shoulder_y + 0.10, 0))
	_m(head, _cyl(0.06, 0.08, 0.06), Vector3(0, -0.05, 0))
	_m(head, _sph(0.115), Vector3(0, 0.08, 0))

	var arms: Dictionary = {}
	for side in [-1.0, 1.0]:
		var nm: String = "L" if side < 0 else "R"
		var arm := _j(torso, "Arm%s" % nm, Vector3(0.175 * side, shoulder_y, 0))
		_m(arm, _box(0.085, arm_len, 0.095), Vector3(0, -arm_len * 0.5, 0))
		var hand := _j(arm, "Hand%s" % nm, Vector3(0, -arm_len, 0))
		_m(hand, _sph(0.055), Vector3.ZERO, Vector3.ZERO, true)
		arms["Arm%s" % nm] = arm
		arms["Hand%s" % nm] = hand

	var out := {"Body": hips, "Chest": torso, "Head": head, "Legs": legs}
	out.merge(arms)
	return out


# ---------------------------------------------------------------------------
# The six combatants
# ---------------------------------------------------------------------------

func _build_pawn(rig: Node3D) -> Dictionary:
	var j := _humanoid(rig, 0.34, 0.34, 0.26, 0.24, false)
	_m(j["Head"], _sph(0.132), Vector3(0, 0.10, 0), Vector3.ZERO, true)          # helmet
	_m(j["Head"], _box(0.035, 0.10, 0.17), Vector3(0, 0.20, 0), Vector3.ZERO, true)  # crest
	_m(j["HandL"], _box(0.04, 0.26, 0.21), Vector3(-0.02, -0.02, 0.02), Vector3.ZERO, true)
	_m(j["HandR"], _cyl(0.018, 0.018, 0.80), Vector3(0, 0.18, 0), Vector3.ZERO, true)
	_m(j["HandR"], _cone(0.045, 0.16), Vector3(0, 0.64, 0), Vector3.ZERO, true)
	return j


func _build_knight(rig: Node3D) -> Dictionary:
	var horse := _j(rig, "Horse", Vector3(0, 0.42, 0))
	_m(horse, _box(0.30, 0.26, 0.52), Vector3(0, 0.06, 0))
	_m(horse, _box(0.26, 0.10, 0.30), Vector3(0, 0.20, -0.02), Vector3.ZERO, true)
	var legs: Array = []
	for spec in [[-0.10, 0.17, "FL"], [0.10, 0.17, "FR"], [-0.10, -0.17, "BL"], [0.10, -0.17, "BR"]]:
		var leg := _j(horse, "Leg%s" % spec[2], Vector3(spec[0], -0.06, spec[1]))
		_m(leg, _box(0.085, 0.36, 0.095), Vector3(0, -0.18, 0))
		_m(leg, _box(0.095, 0.05, 0.14), Vector3(0, -0.355, 0.02), Vector3.ZERO, true)
		legs.append(leg)
	var neck := _j(horse, "Neck", Vector3(0, 0.16, 0.20))
	_m(neck, _box(0.17, 0.36, 0.18), Vector3(0, 0.14, 0.04), Vector3(deg_to_rad(18), 0, 0))
	_m(neck, _box(0.05, 0.34, 0.09), Vector3(0, 0.16, -0.06), Vector3(deg_to_rad(18), 0, 0), true)
	var hhead := _j(neck, "Head", Vector3(0, 0.32, 0.14))
	_m(hhead, _box(0.15, 0.15, 0.30), Vector3(0, 0, 0.08), Vector3(deg_to_rad(16), 0, 0))
	_m(hhead, _cone(0.035, 0.09), Vector3(-0.05, 0.10, -0.02))
	_m(hhead, _cone(0.035, 0.09), Vector3(0.05, 0.10, -0.02))
	var rider := _j(horse, "Torso", Vector3(0, 0.26, -0.04))
	_m(rider, _box(0.24, 0.26, 0.18), Vector3(0, 0.13, 0))
	_m(rider, _box(0.26, 0.06, 0.20), Vector3(0, 0.02, 0), Vector3.ZERO, true)
	var rhead := _j(rider, "RiderHead", Vector3(0, 0.34, 0))
	_m(rhead, _sph(0.10), Vector3.ZERO)
	_m(rhead, _sph(0.115), Vector3(0, 0.035, 0), Vector3.ZERO, true)
	var arm := _j(rider, "ArmR", Vector3(0.15, 0.22, 0))
	_m(arm, _box(0.08, 0.20, 0.09), Vector3(0, -0.10, 0))
	var hand := _j(arm, "HandR", Vector3(0, -0.20, 0))
	# Lance, couched and already pointing forward (+Z).
	_m(hand, _cyl(0.022, 0.030, 0.86), Vector3(0, 0, 0.30), Vector3(deg_to_rad(90), 0, 0), true)
	_m(hand, _cone(0.055, 0.16), Vector3(0, 0, 0.76), Vector3(deg_to_rad(90), 0, 0), true)
	return {"Body": horse, "Chest": rider, "Head": hhead, "RiderHead": rhead,
		"Legs": legs, "ArmR": arm, "HandR": hand, "Neck": neck}


func _build_bishop(rig: Node3D) -> Dictionary:
	var j := _humanoid(rig, 0.46, 0.46, 0.26, 0.24, true)
	_m(j["Head"], _cone(0.115, 0.30), Vector3(0, 0.21, 0), Vector3.ZERO, true)   # mitre
	_m(j["HandR"], _cyl(0.020, 0.022, 0.92), Vector3(0, 0.22, 0), Vector3.ZERO, true)
	_m(j["HandR"], _torus(0.075, 0.028), Vector3(0, 0.70, 0), Vector3(deg_to_rad(90), 0, 0), true)
	# Bolt: parked at scale ~0 (glTF has no visibility track), flung by the cast.
	var bolt := _j(j["Chest"], "Bolt", Vector3(0.24, 0.40, 0.18))
	bolt.scale = Vector3(0.001, 0.001, 0.001)
	_m(bolt, _sph(0.13), Vector3.ZERO, Vector3.ZERO, true)
	j["Bolt"] = bolt
	return j


func _build_rook(rig: Node3D) -> Dictionary:
	var hips := _j(rig, "Hips", Vector3(0, 0.30, 0))
	var legs: Array = []
	for side in [-1.0, 1.0]:
		var leg := _j(hips, "Leg%s" % ("L" if side < 0 else "R"), Vector3(0.13 * side, 0, 0))
		_m(leg, _box(0.17, 0.30, 0.19), Vector3(0, -0.15, 0))
		_m(leg, _box(0.19, 0.07, 0.26), Vector3(0, -0.295, 0.03), Vector3.ZERO, true)
		legs.append(leg)
	var torso := _j(hips, "Torso", Vector3(0, 0.02, 0))
	_m(torso, _box(0.44, 0.42, 0.36), Vector3(0, 0.21, 0))
	_m(torso, _box(0.47, 0.07, 0.39), Vector3(0, 0.06, 0), Vector3.ZERO, true)
	var head := _j(torso, "Head", Vector3(0, 0.47, 0))
	_m(head, _box(0.40, 0.14, 0.34), Vector3.ZERO, Vector3.ZERO, true)
	for xz in [[-0.14, -0.12], [0.14, -0.12], [-0.14, 0.12], [0.14, 0.12]]:
		_m(head, _box(0.11, 0.13, 0.11), Vector3(xz[0], 0.13, xz[1]), Vector3.ZERO, true)
	var out := {"Body": hips, "Chest": torso, "Head": head, "Legs": legs}
	for side in [-1.0, 1.0]:
		var nm: String = "L" if side < 0 else "R"
		var arm := _j(torso, "Arm%s" % nm, Vector3(0.27 * side, 0.34, 0))
		_m(arm, _box(0.14, 0.34, 0.15), Vector3(0, -0.17, 0))
		var hand := _j(arm, "Hand%s" % nm, Vector3(0, -0.36, 0))
		_m(hand, _box(0.19, 0.17, 0.19), Vector3.ZERO, Vector3.ZERO, true)
		out["Arm%s" % nm] = arm
		out["Hand%s" % nm] = hand
	return out


func _build_queen(rig: Node3D) -> Dictionary:
	var j := _humanoid(rig, 0.48, 0.48, 0.28, 0.26, true)
	_m(j["Head"], _cyl(0.13, 0.105, 0.10), Vector3(0, 0.16, 0), Vector3.ZERO, true)
	for i in 5:
		var a: float = TAU * float(i) / 5.0
		_m(j["Head"], _cone(0.026, 0.10), Vector3(cos(a) * 0.10, 0.25, sin(a) * 0.10),
			Vector3.ZERO, true)
	var vx := _j(j["Chest"], "Vortex", Vector3(0, 0.32, 0.30))
	vx.scale = Vector3(0.001, 0.001, 0.001)
	_m(vx, _torus(0.22, 0.035), Vector3.ZERO, Vector3(deg_to_rad(90), 0, 0), true)
	_m(vx, _torus(0.145, 0.030), Vector3.ZERO, Vector3(deg_to_rad(66), 0, 0), true)
	j["Vortex"] = vx
	return j


func _build_king(rig: Node3D) -> Dictionary:
	var j := _humanoid(rig, 0.38, 0.38, 0.28, 0.26, false)
	_m(j["Head"], _cyl(0.14, 0.115, 0.11), Vector3(0, 0.16, 0), Vector3.ZERO, true)
	for i in 4:
		var a: float = TAU * float(i) / 4.0
		_m(j["Head"], _cone(0.030, 0.11), Vector3(cos(a) * 0.105, 0.26, sin(a) * 0.105),
			Vector3.ZERO, true)
	_m(j["Chest"], _box(0.30, 0.44, 0.05), Vector3(0, 0.06, -0.135),
		Vector3(deg_to_rad(-6), 0, 0), true)                                  # cape
	_m(j["HandR"], _box(0.05, 0.66, 0.016), Vector3(0, 0.31, 0), Vector3.ZERO, true)
	_m(j["HandR"], _box(0.20, 0.045, 0.05), Vector3(0, 0.02, 0), Vector3.ZERO, true)
	_m(j["HandL"], _box(0.045, 0.30, 0.25), Vector3(-0.03, -0.02, 0.02), Vector3.ZERO, true)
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
