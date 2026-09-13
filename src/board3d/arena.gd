class_name Arena
extends Node3D
## Arena — the world around the board, so the duel happens in a PLACE:
## a moonlit ruin. Stone floor, a stepped dais under the board, four corner
## braziers with live flickering firelight, a broken colonnade fading into the
## fog, a low moon, and warm ember motes drifting over the battlefield.
##
## Fully procedural, built once at boot. Torch flicker is node-bound looping
## tweens; the only per-frame cost is four shadowless omni lights and one
## small ambient particle system — fine on the mobile renderer.

const STONE := Color(0.11, 0.11, 0.145)

# The four brazier lights; desktop quality tiers can turn their shadows on.
var _torch_lights: Array[OmniLight3D] = []
# Per-torch flicker parameters so battle mode can restart them hotter.
var _torch_flickers: Array[Dictionary] = []
const DARK_STONE := Color(0.085, 0.085, 0.115)
const FLAME := Color(1.0, 0.55, 0.18)


func _ready() -> void:
	_build_floor_and_dais()
	_build_braziers()
	_build_colonnade()
	_build_moon()
	_build_motes()
	_build_probe()


func _mat(albedo: Color, metallic: float, roughness: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = albedo
	m.metallic = metallic
	m.roughness = roughness
	return m


## Worn stone with procedural grain + normal map, mapped in world space so the
## pattern flows continuously across floor, steps and columns.
func _stone_mat(base: Color, lite: Color, metallic: float, roughness: float,
		seed_val: int, uv_scale: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color.WHITE
	var n := FastNoiseLite.new()
	n.seed = seed_val
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX
	n.fractal_octaves = 4
	n.frequency = 0.008
	var tex := NoiseTexture2D.new()
	tex.noise = n
	tex.seamless = true
	tex.width = 512
	tex.height = 512
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	g.colors = PackedColorArray([base, base.lerp(lite, 0.4), lite])
	tex.color_ramp = g
	m.albedo_texture = tex
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE * uv_scale
	m.metallic = metallic
	m.roughness = roughness
	var nn := FastNoiseLite.new()
	nn.seed = seed_val + 11
	nn.frequency = 0.03
	var ntex := NoiseTexture2D.new()
	ntex.noise = nn
	ntex.seamless = true
	ntex.as_normal_map = true
	ntex.bump_strength = 4.0
	ntex.width = 256
	ntex.height = 256
	m.normal_enabled = true
	m.normal_texture = ntex
	m.normal_scale = 0.5
	return m


func _mesh(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3,
		rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	add_child(mi)
	return mi


func _box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


func _cyl(top: float, bottom: float, h: float, segs: int = 12) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = h
	c.radial_segments = segs
	c.rings = 1
	return c


# --- ground -----------------------------------------------------------------

func _build_floor_and_dais() -> void:
	# A vast worn-stone floor, slightly reflective so the sky and torchlight
	# live in it; the distance fog dissolves its edges into the night.
	var floor_mat := _stone_mat(Color(0.085, 0.085, 0.115), Color(0.135, 0.135, 0.17),
		0.25, 0.38, 21, 0.05)
	_mesh(self, _box(Vector3(90, 0.4, 90)), floor_mat, Vector3(0, -1.3, 0))

	# Two stepped slabs lift the board into a shrine dais.
	var slab := _stone_mat(STONE, Color(0.16, 0.16, 0.20), 0.2, 0.45, 22, 0.12)
	_mesh(self, _box(Vector3(11.4, 0.35, 11.4)), slab, Vector3(0, -0.575, 0))
	_mesh(self, _box(Vector3(13.4, 0.35, 13.4)),
		_stone_mat(DARK_STONE, Color(0.13, 0.13, 0.17), 0.2, 0.5, 23, 0.12),
		Vector3(0, -0.925, 0))
	# A thin gold inlay ringing the top step — the arena's ceremonial line.
	var inlay := _mat(Color(0.8, 0.6, 0.25), 1.0, 0.35)
	for side in 4:
		var along := side % 2 == 0
		var off := 5.55
		var pos := Vector3(0, -0.395, off if side == 0 else -off) if along \
			else Vector3(off if side == 1 else -off, -0.395, 0)
		_mesh(self, _box(Vector3(11.2, 0.02, 0.08) if along
			else Vector3(0.08, 0.02, 11.2)), inlay, pos)


# --- braziers ----------------------------------------------------------------

func _build_braziers() -> void:
	for corner in [Vector3(-5.9, 0, -5.9), Vector3(5.9, 0, -5.9),
			Vector3(-5.9, 0, 5.9), Vector3(5.9, 0, 5.9)]:
		_build_brazier(corner)


func _build_brazier(base: Vector3) -> void:
	var stone := _mat(STONE, 0.2, 0.5)
	var col_y := -0.75  # standing on the lower dais step
	_mesh(self, _cyl(0.22, 0.3, 1.9, 10), stone, base + Vector3(0, col_y + 0.95, 0))
	_mesh(self, _box(Vector3(0.72, 0.12, 0.72)), stone, base + Vector3(0, col_y + 1.95, 0))
	_mesh(self, _cyl(0.34, 0.2, 0.24, 10), _mat(DARK_STONE, 0.4, 0.4),
		base + Vector3(0, col_y + 2.1, 0))

	# The fire: an emissive cone + core that breathe, and a flickering light.
	var flame_mat := StandardMaterial3D.new()
	flame_mat.albedo_color = Color(FLAME.r, FLAME.g, FLAME.b, 0.9)
	flame_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flame_mat.emission_enabled = true
	flame_mat.emission = FLAME
	flame_mat.emission_energy_multiplier = 2.6
	flame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var flame := _mesh(self, _cyl(0.02, 0.16, 0.42, 8), flame_mat,
		base + Vector3(0, col_y + 2.4, 0))
	var core := _mesh(self, _cyl(0.01, 0.09, 0.24, 8), flame_mat,
		base + Vector3(0, col_y + 2.35, 0))

	var light := OmniLight3D.new()
	light.light_color = FLAME
	light.omni_range = 5.5
	light.light_energy = 2.4
	light.shadow_enabled = false
	light.position = base + Vector3(0, col_y + 2.6, 0)
	add_child(light)
	_torch_lights.append(light)

	# Randomized, phase-offset flicker per torch so the four never sync up.
	var lo := randf_range(1.9, 2.2)
	var hi := randf_range(2.7, 3.1)
	var period := randf_range(0.14, 0.22)
	var entry := {"light": light, "lo": lo, "hi": hi, "period": period, "tween": null}
	_torch_flickers.append(entry)
	_start_flicker(entry, 1.0)
	var ft := flame.create_tween()
	ft.set_loops()
	ft.tween_property(flame, "scale", Vector3(1.15, 1.25, 1.15), period * 1.4) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	ft.tween_property(flame, "scale", Vector3(0.9, 0.85, 0.9), period * 1.7) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	var ct := core.create_tween()
	ct.set_loops()
	ct.tween_property(core, "scale", Vector3(0.85, 1.3, 0.85), period * 1.1)
	ct.tween_property(core, "scale", Vector3(1.1, 0.9, 1.1), period * 1.5)


# --- distant ruin -------------------------------------------------------------

func _build_colonnade() -> void:
	# A broken ring of columns around the arena, dissolving into the fog.
	# Deterministic layout (seeded) so every boot shows the same ruin.
	var rng := RandomNumberGenerator.new()
	rng.seed = 88
	var stone := _stone_mat(DARK_STONE, Color(0.14, 0.14, 0.18), 0.15, 0.8, 24, 0.15)
	var radius := 15.0
	var count := 14
	var heights: Array[float] = []
	for i in count:
		var a := TAU * float(i) / float(count) + 0.11
		var h := 4.2 if rng.randf() > 0.35 else rng.randf_range(1.2, 2.6)
		heights.append(h)
		var pos := Vector3(cos(a) * radius, 0, sin(a) * radius)
		_mesh(self, _box(Vector3(1.0, 0.5, 1.0)), stone, pos + Vector3(0, -0.9, 0))
		_mesh(self, _cyl(0.34, 0.42, h, 10), stone, pos + Vector3(0, -0.65 + h * 0.5, 0))
		if h > 4.0:
			_mesh(self, _box(Vector3(1.1, 0.35, 1.1)), stone, pos + Vector3(0, -0.65 + h + 0.17, 0))
	# Lintels bridging adjacent intact columns.
	for i in count:
		var j := (i + 1) % count
		if heights[i] > 4.0 and heights[j] > 4.0:
			var a1 := TAU * float(i) / float(count) + 0.11
			var a2 := TAU * float(j) / float(count) + 0.11
			var p1 := Vector3(cos(a1) * radius, -0.65 + 4.2 + 0.45, sin(a1) * radius)
			var p2 := Vector3(cos(a2) * radius, -0.65 + 4.2 + 0.45, sin(a2) * radius)
			var mid := (p1 + p2) * 0.5
			var lintel := _mesh(self, _box(Vector3(0.7, 0.4, p1.distance_to(p2) + 0.6)),
				stone, mid)
			lintel.look_at(p2, Vector3.UP)


func _build_moon() -> void:
	# A low blood-tinged moon hanging over the far colonnade; bloom gives the halo.
	var moon_mat := StandardMaterial3D.new()
	moon_mat.albedo_color = Color(0.95, 0.88, 0.78)
	moon_mat.emission_enabled = true
	moon_mat.emission = Color(0.95, 0.82, 0.65)
	moon_mat.emission_energy_multiplier = 1.7
	moon_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var sph := SphereMesh.new()
	sph.radius = 2.8
	sph.height = 5.6
	sph.radial_segments = 24
	sph.rings = 12
	_mesh(self, sph, moon_mat, Vector3(-8.0, 11.0, -46.0))


func _build_motes() -> void:
	# Warm ember motes drifting over the battlefield — the air feels alive.
	var p := GPUParticles3D.new()
	p.amount = 26
	p.lifetime = 7.0
	p.preprocess = 7.0  # already drifting on the first frame
	p.local_coords = false
	var sph := SphereMesh.new()
	sph.radius = 0.018
	sph.height = 0.036
	sph.radial_segments = 6
	sph.rings = 3
	p.draw_pass_1 = sph
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(5.5, 1.2, 5.5)
	pm.direction = Vector3.UP
	pm.spread = 30.0
	pm.initial_velocity_min = 0.08
	pm.initial_velocity_max = 0.25
	pm.gravity = Vector3(0.03, 0.02, 0.02)
	pm.scale_min = 0.5
	pm.scale_max = 1.4
	pm.color = Color(1.0, 0.75, 0.4, 0.5)
	p.process_material = pm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.8, 0.5, 0.55)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.7, 0.35)
	mat.emission_energy_multiplier = 1.6
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	p.material_override = mat
	p.position = Vector3(0, 1.6, 0)
	add_child(p)


## (Re)start one torch's energy flicker; `heat` > 1 burns hotter and faster.
func _start_flicker(entry: Dictionary, heat: float) -> void:
	var old_t: Tween = entry.get("tween")
	if old_t != null and old_t.is_valid():
		old_t.kill()
	var light: OmniLight3D = entry["light"]
	var lo: float = entry["lo"] * heat
	var hi: float = entry["hi"] * heat * (1.15 if heat > 1.0 else 1.0)
	var period: float = entry["period"] / (1.6 if heat > 1.0 else 1.0)
	var lt := light.create_tween()
	lt.set_loops()
	lt.tween_property(light, "light_energy", hi, period)
	lt.tween_property(light, "light_energy", lo, period * 1.3)
	lt.tween_property(light, "light_energy", (lo + hi) * 0.55, period * 0.8)
	entry["tween"] = lt


## During battles the whole arena leans in: torches blaze hotter and faster.
func set_battle_mode(active: bool) -> void:
	for entry in _torch_flickers:
		_start_flicker(entry, 1.55 if active else 1.0)


## Flickering torch shadows — the single biggest "the fire is real" cue.
## Desktop-only (four shadowed omnis are too dear for phones).
func set_torch_shadows(enabled: bool) -> void:
	for l in _torch_lights:
		l.shadow_enabled = enabled


func _build_probe() -> void:
	# One static reflection probe over the arena: armor, crowns and the glossy
	# tiles pick up the torches, moonlight and sky instead of a flat void.
	var probe := ReflectionProbe.new()
	probe.update_mode = ReflectionProbe.UPDATE_ONCE
	probe.size = Vector3(18, 9, 18)
	probe.origin_offset = Vector3.ZERO
	probe.intensity = 1.0
	probe.position = Vector3(0, 2.5, 0)
	add_child(probe)
