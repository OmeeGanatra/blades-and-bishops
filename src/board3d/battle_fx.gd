class_name BattleFX
extends Node3D
## BattleFX — the "juice" toolkit: hitstop, camera shake, and one-shot particle
## bursts (sparks, debris, dust, shockwave rings, promotion beam).
##
## Everything is procedural (zero textures/assets) and mobile-cheap: bursts are
## small one_shot GPUParticles3D that free themselves, lights are brief, and the
## camera shake writes only h_offset/v_offset so it never fights position tweens.
##
## All motion effects respect `reduced_motion` (hitstop + shake become no-ops;
## particle bursts still play — they are informative, not disorienting).

## The six battle elements. Every piece is born to one (assigned at spawn);
## its doom-marks, impact magic and death dissolve all speak that element.
enum Element { FIRE, ICE, LIGHTNING, EARTH, WIND, ARCANE }
const ELEMENT_COLORS := {
	Element.FIRE: Color(1.0, 0.45, 0.15),
	Element.ICE: Color(0.55, 0.85, 1.0),
	Element.LIGHTNING: Color(0.85, 0.75, 1.0),
	Element.EARTH: Color(0.75, 0.55, 0.3),
	Element.WIND: Color(0.65, 0.95, 0.75),
	Element.ARCANE: Color(0.8, 0.45, 1.0),
}

## Mirrors Settings.reduced_motion; the integrator keeps this in sync.
var reduced_motion: bool = false
## Mirrors Settings.screen_shake — lets players keep effects but calm the camera.
var shake_enabled: bool = true

var _camera: Camera3D = null
var _trauma: float = 0.0
var _hitstop_depth: int = 0

const TRAUMA_DECAY: float = 2.6
const MAX_SHAKE_OFFSET: float = 0.38

# Shared meshes/materials for bursts, built once (never per-capture).
var _spark_mesh: BoxMesh
var _debris_mesh: BoxMesh
var _dust_mesh: SphereMesh
var _fade_ramp: GradientTexture1D
var _shard_phys: PhysicsMaterial


func _ready() -> void:
	_spark_mesh = BoxMesh.new()
	_spark_mesh.size = Vector3.ONE * 0.06
	_debris_mesh = BoxMesh.new()
	_debris_mesh.size = Vector3.ONE * 0.11
	_dust_mesh = SphereMesh.new()
	_dust_mesh.radius = 0.09
	_dust_mesh.height = 0.18
	_dust_mesh.radial_segments = 8
	_dust_mesh.rings = 4
	# White -> transparent ramp shared by every burst so particles fade, not pop.
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, 1))
	grad.set_color(1, Color(1, 1, 1, 0))
	_fade_ramp = GradientTexture1D.new()
	_fade_ramp.gradient = grad
	# Debris is REAL physics: shards need a floor to clatter onto. An infinite
	# plane at the board's play surface, on its own collision layer.
	_shard_phys = PhysicsMaterial.new()
	_shard_phys.bounce = 0.34
	_shard_phys.friction = 0.75
	var ground := StaticBody3D.new()
	ground.collision_layer = 1 << 19
	ground.collision_mask = 0
	var gshape := CollisionShape3D.new()
	gshape.shape = WorldBoundaryShape3D.new()
	ground.add_child(gshape)
	add_child(ground)


func setup(camera: Camera3D) -> void:
	_camera = camera


# ---------------------------------------------------------------------------
# Hitstop + camera shake
# ---------------------------------------------------------------------------

## Freeze the world for `duration` real seconds on the hit frame. Nest-safe.
func hitstop(duration: float = 0.07, scale: float = 0.05) -> void:
	if reduced_motion or duration <= 0.0:
		return
	_hitstop_depth += 1
	Engine.time_scale = scale
	# Wall-clock wait: process frames keep firing under any time_scale, so this
	# always ends on time (SceneTreeTimer's ignore_time_scale proved unreliable).
	var t0 := Time.get_ticks_msec()
	var end_ms := int(duration * 1000.0)
	while Time.get_ticks_msec() - t0 < end_ms:
		await get_tree().process_frame
	_hitstop_depth -= 1
	if _hitstop_depth <= 0:
		_hitstop_depth = 0
		Engine.time_scale = 1.0


## Add shake trauma in [0,1]; intensity falls off as trauma^2 so small bumps
## stay subtle and big hits feel violent.
func shake(amount: float) -> void:
	if reduced_motion or not shake_enabled:
		return
	_trauma = clampf(_trauma + amount, 0.0, 1.0)


func _process(delta: float) -> void:
	if _camera == null:
		return
	if _trauma <= 0.0:
		return
	_trauma = maxf(_trauma - TRAUMA_DECAY * delta, 0.0)
	var s := _trauma * _trauma * MAX_SHAKE_OFFSET
	_camera.h_offset = randf_range(-s, s)
	_camera.v_offset = randf_range(-s, s)
	if _trauma == 0.0:
		_camera.h_offset = 0.0
		_camera.v_offset = 0.0


# ---------------------------------------------------------------------------
# One-shot bursts
# ---------------------------------------------------------------------------

## The full impact package on a landed blow: sparks + shockwave ring + a brief
## point-light flash. `color` tints the sparks/flash (attacker's signature).
func impact_burst(pos: Vector3, color: Color = Color(1.0, 0.75, 0.35)) -> void:
	_spawn_burst(pos + Vector3(0, 0.45, 0), _spark_mesh, color, 20, 0.45,
		Vector3.UP, 130.0, 3.2, 5.6, Vector3(0, -9.0, 0), 0.5, 1.0, 3.0)
	_spawn_shockwave(pos + Vector3(0, 0.1, 0), color)
	_spawn_flash(pos + Vector3(0, 0.8, 0), color)


## The attacker's element detonating on the hit frame, layered over the
## per-piece signature. Each element has its own physics and shape.
func elemental_impact(element: int, pos: Vector3) -> void:
	var col: Color = ELEMENT_COLORS.get(element, Color.WHITE)
	match element:
		Element.FIRE:
			# A flame pillar roaring up, embers raining after.
			var pillar := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.06
			cyl.bottom_radius = 0.34
			cyl.height = 1.8
			cyl.radial_segments = 10
			pillar.mesh = cyl
			var pm := _emissive(col, 3.2)
			pm.albedo_color.a = 0.75
			pillar.material_override = pm
			pillar.position = pos + Vector3(0, 0.9, 0)
			pillar.scale = Vector3(0.2, 0.1, 0.2)
			add_child(pillar)
			var t := pillar.create_tween()
			t.tween_property(pillar, "scale", Vector3.ONE, 0.16) \
				.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
			t.parallel().tween_property(pm, "albedo_color:a", 0.0, 0.55)
			t.tween_callback(pillar.queue_free)
			_spawn_burst(pos + Vector3(0, 0.6, 0), _spark_mesh, col, 22, 0.8,
				Vector3.UP, 40.0, 1.8, 3.4, Vector3(0, 2.2, 0), 0.4, 0.9, 4.0)
		Element.ICE:
			# Frost: a slow crystalline ring and glittering shards drifting down.
			_spawn_shockwave(pos + Vector3(0, 0.08, 0), col, 2.0, 0.6)
			_spawn_burst(pos + Vector3(0, 0.8, 0), _spark_mesh, col, 24, 1.1,
				Vector3.UP, 70.0, 0.8, 2.0, Vector3(0, -2.2, 0), 0.4, 0.85, 3.5)
			_spawn_flash(pos + Vector3(0, 0.9, 0), col, 5.0, 0.35)
		Element.LIGHTNING:
			lightning(pos)
		Element.EARTH:
			ground_cracks(pos, col)
			_spawn_burst(pos + Vector3(0, 0.4, 0), _debris_mesh, col, 10, 0.7,
				Vector3.UP, 80.0, 2.0, 3.6, Vector3(0, -12.0, 0), 0.5, 1.0, 0.0)
		Element.WIND:
			# A gale: two racing rings and a rising spiral of pale leaves.
			_spawn_shockwave(pos + Vector3(0, 0.1, 0), col, 2.6, 0.45)
			_spawn_shockwave(pos + Vector3(0, 0.35, 0), col.lightened(0.2), 2.0, 0.55)
			_spawn_burst(pos + Vector3(0, 0.5, 0), _spark_mesh, col, 26, 0.9,
				Vector3.UP, 170.0, 2.4, 4.2, Vector3(0, 3.0, 0), 0.35, 0.75, 2.5)
		Element.ARCANE:
			_spawn_burst(pos + Vector3(0, 0.7, 0), _spark_mesh, col, 26, 0.85,
				Vector3.UP, 60.0, 1.4, 2.8, Vector3(0, 1.6, 0), 0.4, 0.9, 4.0)
			_spawn_shockwave(pos + Vector3(0, 0.55, 0), col, 1.6, 0.5)
			_spawn_flash(pos + Vector3(0, 1.0, 0), col, 7.0, 0.3)


# Cached dissolve shader (built once): world-space noise eats the mesh from
# a glowing element-colored edge — no UVs needed, works on every renderer.
static var _dissolve_shader: Shader = null

static func _get_dissolve_shader() -> Shader:
	if _dissolve_shader == null:
		_dissolve_shader = Shader.new()
		_dissolve_shader.code = """
shader_type spatial;
render_mode cull_disabled;
uniform vec4 base_color : source_color = vec4(0.8, 0.8, 0.8, 1.0);
uniform vec4 edge_color : source_color = vec4(1.0, 0.5, 0.2, 1.0);
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform float noise_scale = 9.0;
varying vec3 wpos;
float hash3(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}
float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = mix(hash3(i), hash3(i + vec3(1, 0, 0)), f.x);
	float b = mix(hash3(i + vec3(0, 1, 0)), hash3(i + vec3(1, 1, 0)), f.x);
	float c = mix(hash3(i + vec3(0, 0, 1)), hash3(i + vec3(1, 0, 1)), f.x);
	float d = mix(hash3(i + vec3(0, 1, 1)), hash3(i + vec3(1, 1, 1)), f.x);
	return mix(mix(a, b, f.y), mix(c, d, f.y), f.z);
}
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
void fragment() {
	float n = vnoise(wpos * noise_scale);
	float cut = progress * 1.25;
	if (n < cut - 0.14) {
		discard;
	}
	float edge = smoothstep(cut - 0.14, cut, n);
	ALBEDO = base_color.rgb;
	ROUGHNESS = 0.6;
	EMISSION = edge_color.rgb * (1.0 - edge) * 4.0;
}
"""
	return _dissolve_shader


## Elemental death: the victim's body is eaten away along a glowing noise
## edge in the killer's element color, synchronized with its death animation.
func dissolve(victim: Node3D, base: Color, edge: Color, duration: float = 1.3) -> void:
	if victim == null or not is_instance_valid(victim):
		return
	var mat := ShaderMaterial.new()
	mat.shader = _get_dissolve_shader()
	mat.set_shader_parameter("base_color", base)
	mat.set_shader_parameter("edge_color", edge)
	mat.set_shader_parameter("progress", 0.0)
	var targets: Array[Node] = victim.find_children("*", "GeometryInstance3D", true, false)
	for g in targets:
		if g is Label3D:
			continue
		(g as GeometryInstance3D).material_override = mat
	var t := create_tween()
	t.tween_method(func(v: float) -> void:
		mat.set_shader_parameter("progress", v),
		0.0, 1.0, duration).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)


## One celebration firework: a streak climbs from `base`, pops into a
## spherical burst of colored stars with a flash. Used by the victory show.
func firework(base: Vector3, color: Color) -> void:
	var streak := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.05, 0.5, 0.05)
	streak.mesh = bm
	streak.material_override = _emissive(color, 3.0)
	streak.position = base
	add_child(streak)
	var apex := base + Vector3(randf_range(-0.6, 0.6), randf_range(2.6, 4.0), randf_range(-0.6, 0.6))
	var t := streak.create_tween()
	t.tween_property(streak, "position", apex, randf_range(0.5, 0.7)) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	t.tween_callback(func() -> void:
		streak.queue_free()
		_spawn_burst(apex, _spark_mesh, color, 52, 1.25,
			Vector3.UP, 180.0, 2.8, 4.6, Vector3(0, -3.0, 0), 0.45, 1.0, 5.0)
		_spawn_burst(apex, _spark_mesh, Color(1.0, 0.95, 0.8), 20, 0.9,
			Vector3.UP, 180.0, 1.2, 2.2, Vector3(0, -2.4, 0), 0.3, 0.6, 6.0)
		_spawn_flash(apex, color, 9.0, 0.5)
		var lamp := OmniLight3D.new()
		lamp.light_color = color
		lamp.light_energy = 5.0
		lamp.omni_range = 9.0
		lamp.position = apex
		add_child(lamp)
		var lt := lamp.create_tween()
		lt.tween_property(lamp, "light_energy", 0.0, 0.55)
		lt.tween_callback(lamp.queue_free))


## Confetti rain over the battlefield: slow, fluttering, multicolored.
func confetti(pos: Vector3) -> void:
	for col in [Color(1.0, 0.75, 0.3), Color(0.5, 0.85, 1.0), Color(1.0, 0.5, 0.7)]:
		_spawn_burst(pos + Vector3(randf_range(-1.5, 1.5), 4.2, randf_range(-1.5, 1.5)),
			_spark_mesh, col, 16, 2.4,
			Vector3.DOWN, 60.0, 0.3, 0.9, Vector3(0.4, -1.1, 0.2), 0.5, 1.0, 1.6)


## Light steel-on-steel spray for a parried counter-blow — loud enough to
## feel, clearly smaller than a kill.
func clash_spark(pos: Vector3) -> void:
	_spawn_burst(pos + Vector3(0, 0.55, 0), _spark_mesh, Color(0.92, 0.94, 1.0), 10, 0.3,
		Vector3.UP, 150.0, 2.2, 3.8, Vector3(0, -8.0, 0), 0.35, 0.7, 3.2)
	_spawn_flash(pos + Vector3(0, 0.7, 0), Color(0.9, 0.92, 1.0), 3.0, 0.14)
	shake(0.16)


## Per-attacker impact signature — the whole hit package (sparks, rings, dust,
## debris, flash, shake, hitstop) tuned so a rook slam, a queen vortex and a
## pawn shank are unmistakably different events. `debris_color` tints chunks of
## the victim; casters vaporize instead of chipping, so they skip debris.
func signature_impact(attacker_type: int, pos: Vector3, color: Color, debris_color: Color) -> void:
	var up := pos + Vector3(0, 0.45, 0)
	match attacker_type:
		ChessTypes.Piece.PAWN:  # scrappy shank: quick, small, personal
			_spawn_burst(up, _spark_mesh, color, 14, 0.4,
				Vector3.UP, 120.0, 2.6, 4.2, Vector3(0, -9.0, 0), 0.45, 0.9, 3.0)
			debris_burst(pos, debris_color)
			_spawn_shockwave(pos + Vector3(0, 0.1, 0), color)
			_spawn_flash(pos + Vector3(0, 0.8, 0), color, 4.5)
			shake(0.35)
			hitstop(0.05)
		ChessTypes.Piece.KNIGHT:  # cavalry trample: dirt and splinters everywhere
			_spawn_burst(up, _spark_mesh, color, 18, 0.5,
				Vector3.UP, 140.0, 3.4, 5.8, Vector3(0, -10.0, 0), 0.5, 1.0, 3.0)
			debris_burst(pos, debris_color)
			dust_puff(pos, 1.6)
			_spawn_shockwave(pos + Vector3(0, 0.1, 0), color)
			_spawn_flash(pos + Vector3(0, 0.8, 0), color)
			shake(0.6)
			hitstop(0.08)
		ChessTypes.Piece.BISHOP:  # arcane burn: slow rising embers, no rubble
			_spawn_burst(up, _spark_mesh, color, 26, 0.9,
				Vector3.UP, 60.0, 1.2, 2.6, Vector3(0, 1.8, 0), 0.4, 0.9, 4.0)
			_spawn_shockwave(pos + Vector3(0, 0.1, 0), color)
			_spawn_shockwave(pos + Vector3(0, 0.55, 0), color)
			_spawn_flash(pos + Vector3(0, 0.9, 0), color, 7.0, 0.3)
			shake(0.4)
			hitstop(0.06)
		ChessTypes.Piece.ROOK:  # golem slam: the board itself should hurt
			_spawn_burst(up, _spark_mesh, color, 16, 0.55,
				Vector3.UP, 150.0, 3.0, 5.0, Vector3(0, -12.0, 0), 0.6, 1.2, 2.0)
			debris_burst(pos, debris_color)
			dust_puff(pos, 2.2)
			_spawn_shockwave(pos + Vector3(0, 0.1, 0), color)
			_spawn_shockwave(pos + Vector3(0, 0.12, 0), color.lightened(0.3))
			_spawn_flash(pos + Vector3(0, 0.7, 0), color, 5.0)
			shake(0.95)
			hitstop(0.13, 0.03)
		ChessTypes.Piece.QUEEN:  # vortex: a violent violet implosion
			_spawn_burst(up, _spark_mesh, color, 30, 0.8,
				Vector3.UP, 170.0, 2.2, 4.4, Vector3(0, 2.6, 0), 0.45, 1.0, 4.0)
			debris_burst(pos, debris_color)
			_spawn_shockwave(pos + Vector3(0, 0.1, 0), color)
			_spawn_flash(pos + Vector3(0, 1.0, 0), color, 8.0, 0.35)
			shake(0.7)
			hitstop(0.1)
		ChessTypes.Piece.KING:  # royal execution: golden, absolute
			_spawn_burst(up, _spark_mesh, color, 22, 0.6,
				Vector3.UP, 130.0, 3.2, 5.4, Vector3(0, -8.0, 0), 0.5, 1.1, 3.5)
			debris_burst(pos, debris_color)
			_spawn_shockwave(pos + Vector3(0, 0.1, 0), color)
			_spawn_flash(pos + Vector3(0, 0.9, 0), color, 9.0, 0.4)
			shake(0.75)
			hitstop(0.1)
		_:
			impact_burst(pos, color)
			shake(0.55)
			hitstop(0.07)


## Chunks of the dying piece blasting away — REAL RigidBody3D shards that
## bounce and tumble on the marble before fading out, plus one flung
## weapon-length sliver of steel. Mobile-safe: eight short-lived bodies.
func debris_burst(pos: Vector3, color: Color) -> void:
	for i in 8:
		var long := i == 0 # the flung blade
		var shard := RigidBody3D.new()
		shard.collision_layer = 1 << 19
		shard.collision_mask = 1 << 19
		shard.physics_material_override = _shard_phys
		shard.gravity_scale = 1.6
		var size := Vector3(0.05, 0.05, 0.46) if long 			else Vector3.ONE * randf_range(0.06, 0.13)
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		cs.shape = box
		shard.add_child(cs)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		mi.mesh = bm
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.72, 0.75, 0.80) if long else color
		mat.metallic = 0.9 if long else 0.1
		mat.roughness = 0.3 if long else 0.7
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mi.material_override = mat
		shard.add_child(mi)
		shard.position = pos + Vector3(randf_range(-0.12, 0.12), 0.5 + randf() * 0.3,
			randf_range(-0.12, 0.12))
		add_child(shard)
		var dir := Vector3(randf_range(-1, 1), randf_range(0.9, 1.9), randf_range(-1, 1))
		shard.linear_velocity = dir.normalized() * randf_range(2.2, 4.4)
		shard.angular_velocity = Vector3(randf_range(-14, 14), randf_range(-14, 14),
			randf_range(-14, 14))
		# Rest a beat where it fell, then fade and vanish.
		var t := shard.create_tween()
		t.tween_property(mat, "albedo_color:a", 0.0, 0.6).set_delay(randf_range(1.5, 2.1))
		t.tween_callback(shard.queue_free)


## Soft dust puff for landings (piece hops, knight jumps, toppled kings).
func dust_puff(pos: Vector3, strength: float = 1.0) -> void:
	_spawn_burst(pos + Vector3(0, 0.06, 0), _dust_mesh,
		Color(0.82, 0.76, 0.66, 0.55), int(8.0 * strength), 0.55,
		Vector3.UP, 85.0, 0.7 * strength, 1.6 * strength,
		Vector3(0, -1.2, 0), 0.7, 1.6, 0.0)


## Golden pillar + rising sparkles when a pawn is promoted.
func promote_beam(pos: Vector3) -> void:
	var gold := Color(1.0, 0.85, 0.35)
	# Rising sparkles.
	_spawn_burst(pos + Vector3(0, 0.2, 0), _spark_mesh, gold, 18, 0.9,
		Vector3.UP, 18.0, 1.6, 3.0, Vector3(0, 1.5, 0), 0.4, 0.9, 3.0)
	# The beam: a thin emissive cylinder that stretches up and fades out.
	var beam := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.30
	cyl.bottom_radius = 0.42
	cyl.height = 3.2
	cyl.radial_segments = 12
	beam.mesh = cyl
	var mat := _emissive(gold, 2.2)
	mat.albedo_color.a = 0.5
	beam.material_override = mat
	beam.position = pos + Vector3(0, 1.6, 0)
	beam.scale = Vector3(0.1, 0.05, 0.1)
	add_child(beam)
	var t := beam.create_tween()
	t.tween_property(beam, "scale", Vector3.ONE, 0.22) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	t.parallel().tween_property(mat, "albedo_color:a", 0.55, 0.22)
	t.tween_property(mat, "albedo_color:a", 0.0, 0.5).set_delay(0.25)
	t.parallel().tween_property(beam, "scale", Vector3(0.3, 1.15, 0.3), 0.5).set_delay(0.25)
	t.tween_callback(beam.queue_free)
	_spawn_flash(pos + Vector3(0, 1.0, 0), gold, 4.0, 0.5)


# ---------------------------------------------------------------------------
# Special powers — each piece's signature sorcery, layered over the duels
# ---------------------------------------------------------------------------

## A spinning doom-rune branded under the victim the moment its fate is sealed.
## Fades in as the attacker approaches, spins through the fight, burns out.
func power_mark(pos: Vector3, color: Color) -> void:
	var root := Node3D.new()
	root.position = pos + Vector3(0, 0.035, 0)
	add_child(root)
	var mat := _emissive(color, 1.8)
	mat.albedo_color.a = 0.0
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.5
	tm.outer_radius = 0.56
	tm.rings = 28
	tm.ring_segments = 4
	ring.mesh = tm
	ring.material_override = mat
	ring.scale = Vector3(1, 0.25, 1)
	root.add_child(ring)
	var inner := MeshInstance3D.new()
	var tm2 := TorusMesh.new()
	tm2.inner_radius = 0.26
	tm2.outer_radius = 0.31
	tm2.rings = 20
	tm2.ring_segments = 4
	inner.mesh = tm2
	inner.material_override = mat
	inner.scale = Vector3(1, 0.25, 1)
	root.add_child(inner)
	for i in 3:
		var spoke := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(1.02, 0.012, 0.05)
		spoke.mesh = bm
		spoke.material_override = mat
		spoke.rotation.y = TAU * float(i) / 6.0
		root.add_child(spoke)

	var spin := root.create_tween()
	spin.set_loops()
	spin.tween_property(root, "rotation:y", TAU, 2.2).as_relative()
	var life := root.create_tween()
	life.tween_property(mat, "albedo_color:a", 0.85, 0.4)
	life.tween_property(mat, "albedo_color:a", 0.0, 0.6).set_delay(2.6)
	life.tween_callback(root.queue_free)


## The queen's judgement: a forked lightning strike out of the night sky.
func lightning(pos: Vector3) -> void:
	_bolt(pos, 0.0)
	_bolt(pos, 0.07)
	_spawn_flash(pos + Vector3(0, 1.4, 0), Color(0.85, 0.7, 1.0), 11.0, 0.3)


func _bolt(pos: Vector3, delay: float) -> void:
	var root := Node3D.new()
	root.visible = false
	add_child(root)
	var mat := _emissive(Color(0.92, 0.85, 1.0), 5.0)
	var top := pos + Vector3(randf_range(-0.9, 0.9), 5.8, randf_range(-0.9, 0.9))
	var points: Array[Vector3] = [top]
	var steps := 6
	for i in range(1, steps):
		var f := float(i) / float(steps)
		var p := top.lerp(pos, f)
		p += Vector3(randf_range(-0.4, 0.4), 0, randf_range(-0.4, 0.4)) * (1.0 - f)
		points.append(p)
	points.append(pos)
	for i in points.size() - 1:
		var a := points[i]
		var b := points[i + 1]
		var seg := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.045, 0.045, a.distance_to(b))
		seg.mesh = bm
		seg.material_override = mat
		root.add_child(seg)
		seg.global_position = (a + b) * 0.5
		seg.look_at(b, Vector3.RIGHT if absf(a.x - b.x) < 0.01 and absf(a.z - b.z) < 0.01 else Vector3.UP)
	var t := root.create_tween()
	t.tween_interval(maxf(delay, 0.001))
	t.tween_callback(func() -> void: root.visible = true)
	t.tween_interval(0.06)
	t.tween_callback(func() -> void: root.visible = false)
	t.tween_interval(0.04)
	t.tween_callback(func() -> void: root.visible = true)
	t.tween_property(mat, "albedo_color:a", 0.0, 0.12)
	t.tween_callback(root.queue_free)


## The golem's earthquake: glowing fissures torn radially through the stone.
func ground_cracks(pos: Vector3, color: Color) -> void:
	for i in 7:
		var yaw := randf() * TAU
		var length := randf_range(0.55, 1.35)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(length, 0.014, 0.05)
		mi.mesh = bm
		var mat := _emissive(color, 2.2)
		mi.material_override = mat
		mi.position = pos + Vector3(cos(yaw) * length * 0.55, 0.03, sin(yaw) * length * 0.55)
		mi.rotation.y = -yaw
		mi.scale = Vector3(0.2, 1, 1)
		add_child(mi)
		var t := mi.create_tween()
		t.tween_property(mi, "scale:x", 1.0, 0.12) \
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
		t.tween_property(mat, "albedo_color:a", 0.0, 1.1).set_delay(0.25)
		t.tween_callback(mi.queue_free)


## The king's executioner flourish: a golden cross-slash flaring at the hit.
func slash_cross(pos: Vector3, color: Color) -> void:
	for yaw in [PI * 0.25, -PI * 0.25]:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(1.7, 0.05, 0.11)
		mi.mesh = bm
		var mat := _emissive(color, 3.0)
		mi.material_override = mat
		mi.position = pos + Vector3(0, 0.65, 0)
		mi.rotation.y = yaw
		mi.scale = Vector3(0.15, 1, 1)
		add_child(mi)
		var t := mi.create_tween()
		t.tween_property(mi, "scale:x", 1.0, 0.09) \
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
		t.tween_property(mat, "albedo_color:a", 0.0, 0.30)
		t.tween_callback(mi.queue_free)


## Dust kicked up along the cavalry's charge lane.
func charge_wake(from: Vector3, to: Vector3) -> void:
	for i in 4:
		var f := float(i) / 4.0
		var at := from.lerp(to, f)
		get_tree().create_timer(0.55 + f * 0.35).timeout.connect(func() -> void:
			dust_puff(at, 0.7))


## Warning ring around a checked king: wide, red, unmistakable.
func check_ring(pos: Vector3) -> void:
	_spawn_shockwave(pos + Vector3(0, 0.08, 0), Color(1.0, 0.25, 0.2), 2.4, 0.75)


## The fallen king's spirit leaving the field.
func soul_wisp(pos: Vector3) -> void:
	_spawn_burst(pos + Vector3(0, 0.5, 0), _spark_mesh, Color(0.8, 0.9, 1.0), 14, 1.6,
		Vector3.UP, 14.0, 0.35, 0.9, Vector3(0, 0.9, 0), 0.35, 0.7, 2.6)


# ---------------------------------------------------------------------------
# Internals
# ---------------------------------------------------------------------------

func _spawn_burst(pos: Vector3, mesh: Mesh, color: Color, amount: int,
		lifetime: float, direction: Vector3, spread: float,
		vel_min: float, vel_max: float, gravity: Vector3,
		scale_min: float, scale_max: float, emission_energy: float) -> void:
	var p := GPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 1.0
	p.amount = amount
	p.lifetime = lifetime
	p.local_coords = false
	p.draw_pass_1 = mesh

	var pm := ParticleProcessMaterial.new()
	pm.direction = direction
	pm.spread = spread
	pm.initial_velocity_min = vel_min
	pm.initial_velocity_max = vel_max
	pm.gravity = gravity
	pm.angular_velocity_min = -360.0
	pm.angular_velocity_max = 360.0
	pm.scale_min = scale_min
	pm.scale_max = scale_max
	pm.color = color
	pm.color_ramp = _fade_ramp
	p.process_material = pm

	p.material_override = _emissive(color, emission_energy) if emission_energy > 0.0 else _matte(color)

	p.position = pos
	add_child(p)
	p.emitting = true
	p.finished.connect(p.queue_free)
	# Safety net in case `finished` never fires (e.g. paused subtree).
	get_tree().create_timer(lifetime + 1.5).timeout.connect(func() -> void:
		if is_instance_valid(p):
			p.queue_free())


## Expanding, fading ring on the ground — sells the impact's force.
func _spawn_shockwave(pos: Vector3, color: Color, scale_to: float = 1.7, time: float = 0.38) -> void:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.42
	tm.outer_radius = 0.5
	tm.rings = 24
	tm.ring_segments = 6
	mi.mesh = tm
	var mat := _emissive(color, 2.0)
	mi.material_override = mat
	mi.position = pos
	mi.scale = Vector3(0.25, 0.6, 0.25)
	add_child(mi)
	var t := mi.create_tween()
	t.set_parallel(true)
	t.tween_property(mi, "scale", Vector3(scale_to, 0.25, scale_to), time) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	t.tween_property(mat, "albedo_color:a", 0.0, time)
	t.chain().tween_callback(mi.queue_free)


## Brief point-light pop so the hit reads on the surrounding pieces/board.
func _spawn_flash(pos: Vector3, color: Color, energy: float = 6.0, fade: float = 0.22) -> void:
	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = energy
	light.omni_range = 3.6
	light.shadow_enabled = false
	light.position = pos
	add_child(light)
	var t := light.create_tween()
	t.tween_property(light, "light_energy", 0.0, fade).set_ease(Tween.EASE_OUT)
	t.tween_callback(light.queue_free)


func _emissive(color: Color, energy: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.emission_enabled = true
	mat.emission = Color(color.r, color.g, color.b)
	mat.emission_energy_multiplier = energy
	mat.vertex_color_use_as_albedo = true
	return mat


func _matte(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.8
	mat.vertex_color_use_as_albedo = true
	return mat
