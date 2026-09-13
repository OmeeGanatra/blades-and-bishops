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

## Mirrors Settings.reduced_motion; the integrator keeps this in sync.
var reduced_motion: bool = false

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
	if reduced_motion:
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


## Chunks of the dying piece blasting away as it is destroyed.
func debris_burst(pos: Vector3, color: Color) -> void:
	_spawn_burst(pos + Vector3(0, 0.5, 0), _debris_mesh, color, 14, 0.85,
		Vector3.UP, 65.0, 2.4, 4.6, Vector3(0, -14.0, 0), 0.55, 1.15, 0.6)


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
func _spawn_shockwave(pos: Vector3, color: Color) -> void:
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
	t.tween_property(mi, "scale", Vector3(1.7, 0.25, 1.7), 0.38) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	t.tween_property(mat, "albedo_color:a", 0.0, 0.38)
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
