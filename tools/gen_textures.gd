extends SceneTree
## Bakes the game's PBR texture sets (albedo / normal / roughness PNGs) into
## assets/textures/ — sim-grade surface detail with zero external assets.
##
## Run:  godot --headless --script tools/gen_textures.gd
## Every map is seamless (FastNoiseLite torus sampling / integer-period math)
## because the materials tile them via triplanar or scaled UVs.
##
## Sets baked:
##   marble_white, marble_black  (albedo+normal+rough, 1024) — board squares
##   wood                        (albedo+normal+rough,  512) — board frame
##   stone                       (albedo+normal+rough,  512) — dais / ruins
##   steel, gold, cloth, leather (normal+rough,         512) — piece wardrobe
##     (wardrobe albedo colors stay authored in gen_models; only micro-surface
##      maps are baked so one set serves both armies)

const OUT := "res://assets/textures/"


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var t0 := Time.get_ticks_msec()
	_bake_marble("marble_white", 1024,
		Color(0.93, 0.925, 0.905), Color(0.44, 0.47, 0.53), 0.11, false)
	_bake_marble("marble_black", 1024,
		Color(0.055, 0.058, 0.075), Color(0.72, 0.74, 0.80), 0.09, true, 0.76, 0.62)
	_bake_wood("wood", 512)
	_bake_stone("stone", 512)
	_bake_steel("steel", 512)
	_bake_gold("gold", 512)
	_bake_cloth("cloth", 512)
	_bake_leather("leather", 512)
	print("gen_textures: done in %.1fs" % ((Time.get_ticks_msec() - t0) / 1000.0))
	quit(0)


# ---------------------------------------------------------------------------
# Noise helpers
# ---------------------------------------------------------------------------

func _noise(seed_v: int, freq: float, octaves: int = 4, ridged: bool = false,
		warp: float = 0.0) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX
	n.seed = seed_v
	n.frequency = freq
	n.fractal_type = FastNoiseLite.FRACTAL_RIDGED if ridged else FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = octaves
	if warp > 0.0:
		n.domain_warp_enabled = true
		n.domain_warp_amplitude = warp
		n.domain_warp_frequency = freq * 0.6
	return n


func _cellular(seed_v: int, freq: float, ret: int, jitter: float = 1.0) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_CELLULAR
	n.seed = seed_v
	n.frequency = freq
	n.cellular_return_type = ret
	n.cellular_jitter = jitter
	return n


func _img(n: FastNoiseLite, size: int) -> Image:
	return n.get_seamless_image(size, size)


## A wrap-smoothed 1D random profile (for brushed rows / grain streaks).
func _row_profile(size: int, seed_v: int, passes: int = 3) -> PackedFloat32Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_v
	var a := PackedFloat32Array()
	a.resize(size)
	for i in size:
		a[i] = rng.randf()
	for p in passes:
		var b := PackedFloat32Array()
		b.resize(size)
		for i in size:
			b[i] = (a[(i - 1 + size) % size] + a[i] * 2.0 + a[(i + 1) % size]) * 0.25
		a = b
	return a


## Tangent-space normal map from a grayscale height image (wrapped Sobel).
func _height_to_normal(h: Image, strength: float) -> Image:
	var w := h.get_width()
	var ht := h.get_height()
	var n := Image.create_empty(w, ht, false, Image.FORMAT_RGB8)
	for y in ht:
		for x in w:
			var l := h.get_pixel((x - 1 + w) % w, y).r
			var r := h.get_pixel((x + 1) % w, y).r
			var u := h.get_pixel(x, (y - 1 + ht) % ht).r
			var d := h.get_pixel(x, (y + 1) % ht).r
			var v := Vector3((l - r) * strength, (u - d) * strength, 1.0).normalized()
			n.set_pixel(x, y, Color(v.x * 0.5 + 0.5, v.y * 0.5 + 0.5, v.z * 0.5 + 0.5))
	return n


func _gray(size: int) -> Image:
	return Image.create_empty(size, size, false, Image.FORMAT_RGB8)


func _save(img: Image, name: String) -> void:
	img.save_png(ProjectSettings.globalize_path(OUT + name + ".png"))
	print("  baked ", name, ".png (", img.get_width(), ")")


# ---------------------------------------------------------------------------
# Material bakes
# ---------------------------------------------------------------------------

## Polished marble: domain-warped vein web, secondary hairline veins, tonal
## clouds, and a wear/roughness map that puts the gloss between the veins.
func _bake_marble(name: String, size: int, base: Color, vein_col: Color,
		rough_base: float, gold_flecks: bool,
		vein_thresh: float = 0.62, vein_w: float = 0.9) -> void:
	var v1 := _img(_noise(11, 0.005, 4, false, 70.0), size)
	var v2 := _img(_noise(23, 0.012, 4, false, 40.0), size)
	var tone := _img(_noise(31, 0.002, 3), size)
	var micro := _img(_noise(47, 0.03, 5), size)
	var fleck := _img(_cellular(53, 0.02, FastNoiseLite.RETURN_DISTANCE), size) \
		if gold_flecks else null

	var alb := _gray(size)
	var hgt := _gray(size)
	var rgh := _gray(size)
	var gold := Color(0.84, 0.64, 0.26)
	for y in size:
		for x in size:
			var a := 1.0 - absf(v1.get_pixel(x, y).r * 2.0 - 1.0)
			var b := 1.0 - absf(v2.get_pixel(x, y).r * 2.0 - 1.0)
			var vein := pow(clampf((a - vein_thresh) / (1.0 - vein_thresh), 0.0, 1.0), 2.6)
			var hair := pow(clampf((b - 0.80) / 0.20, 0.0, 1.0), 2.0) * 0.5 * vein_w
			var t := tone.get_pixel(x, y).r
			var m := micro.get_pixel(x, y).r
			var col := base.lerp(vein_col, clampf(vein * vein_w + hair, 0.0, 1.0))
			col = col.lerp(col * (0.92 + 0.16 * t), 0.6)
			if fleck != null:
				var fd := fleck.get_pixel(x, y).r
				if fd < 0.07:
					col = col.lerp(gold, clampf((0.07 - fd) / 0.05, 0.0, 0.85))
			alb.set_pixel(x, y, col)
			var h := 0.5 - vein * 0.20 - hair * 0.10 + (m - 0.5) * 0.05
			hgt.set_pixel(x, y, Color(h, h, h))
			var r := rough_base + vein * 0.24 + hair * 0.10 \
				+ (m - 0.5) * 0.07 + t * 0.05
			rgh.set_pixel(x, y, Color(r, r, r))
	_save(alb, name + "_a")
	_save(_height_to_normal(hgt, 1.4), name + "_n")
	_save(rgh, name + "_r")


## Dark varnished walnut: integer-period rings warped per pixel + grain streaks.
func _bake_wood(name: String, size: int) -> void:
	var warp := _img(_noise(61, 0.004, 4, false, 30.0), size)
	var grain := _img(_noise(67, 0.06, 4), size)
	var rows := _row_profile(size, 71, 4)
	var dark := Color(0.15, 0.095, 0.055)
	var light := Color(0.33, 0.21, 0.115)

	var alb := _gray(size)
	var hgt := _gray(size)
	var rgh := _gray(size)
	for y in size:
		for x in size:
			var wv := warp.get_pixel(x, y).r
			var ring := 0.5 + 0.5 * sin(TAU * (7.0 * float(x) / size + (wv - 0.5) * 2.4))
			ring = pow(ring, 1.6)
			var g := grain.get_pixel(x, y).r
			var st := rows[y]
			var mix := clampf(ring * 0.55 + g * 0.28 + st * 0.22, 0.0, 1.0)
			alb.set_pixel(x, y, dark.lerp(light, mix))
			var h := 0.42 + ring * 0.18 + (g - 0.5) * 0.16
			hgt.set_pixel(x, y, Color(h, h, h))
			var r := 0.52 - ring * 0.10 + (g - 0.5) * 0.10
			rgh.set_pixel(x, y, Color(r, r, r))
	_save(alb, name + "_a")
	_save(_height_to_normal(hgt, 2.2), name + "_n")
	_save(rgh, name + "_r")


## Weathered granite: fBM grain, cellular pitting, crack web along cell edges.
func _bake_stone(name: String, size: int) -> void:
	var base := _img(_noise(83, 0.012, 5), size)
	var pit := _img(_cellular(89, 0.05, FastNoiseLite.RETURN_DISTANCE), size)
	var crack := _img(_cellular(97, 0.012, FastNoiseLite.RETURN_DISTANCE2_SUB), size)
	var grey := Color(0.50, 0.50, 0.53)

	var alb := _gray(size)
	var hgt := _gray(size)
	var rgh := _gray(size)
	for y in size:
		for x in size:
			var b := base.get_pixel(x, y).r
			var p := clampf((0.14 - pit.get_pixel(x, y).r) / 0.14, 0.0, 1.0)
			var c := clampf((0.05 - crack.get_pixel(x, y).r) / 0.05, 0.0, 1.0)
			var col := grey * (0.82 + 0.36 * b)
			col = col.darkened(p * 0.18 + c * 0.38)
			alb.set_pixel(x, y, col)
			var h := 0.5 + (b - 0.5) * 0.26 - p * 0.22 - c * 0.5
			hgt.set_pixel(x, y, Color(h, h, h))
			var r := 0.72 + (b - 0.5) * 0.2 + p * 0.1
			rgh.set_pixel(x, y, Color(r, r, r))
	_save(alb, name + "_a")
	_save(_height_to_normal(hgt, 3.0), name + "_n")
	_save(rgh, name + "_r")


## Brushed steel: horizontal wrap-smoothed brush rows + sparse bright scratches.
## (Normal + rough only — armor/blade albedo stays authored per side.)
func _bake_steel(name: String, size: int) -> void:
	var rows := _row_profile(size, 101, 2)
	var low := _img(_noise(103, 0.006, 3), size)
	var rng := RandomNumberGenerator.new()
	rng.seed = 107

	var scratch := PackedFloat32Array()
	scratch.resize(size * size)
	for k in 46:
		var sy := rng.randi_range(0, size - 1)
		var sx := rng.randi_range(0, size - 1)
		var ln := rng.randi_range(60, 340)
		var amp := rng.randf_range(-0.5, 0.5)
		for i in ln:
			scratch[sy * size + ((sx + i) % size)] = amp

	var hgt := _gray(size)
	var rgh := _gray(size)
	for y in size:
		for x in size:
			var br := rows[y]
			var l := low.get_pixel(x, y).r
			var sc := scratch[y * size + x]
			var h := 0.5 + (br - 0.5) * 0.14 + sc * 0.22
			hgt.set_pixel(x, y, Color(h, h, h))
			var r := 0.24 + (br - 0.5) * 0.16 + absf(sc) * 0.5 + (l - 0.5) * 0.08
			rgh.set_pixel(x, y, Color(r, r, r))
	_save(_height_to_normal(hgt, 1.1), name + "_n")
	_save(rgh, name + "_r")


## Hammered gold: soft cellular dents + micro grain. Normal + rough only.
func _bake_gold(name: String, size: int) -> void:
	var dent := _img(_cellular(113, 0.02, FastNoiseLite.RETURN_DISTANCE), size)
	var micro := _img(_noise(127, 0.08, 4), size)

	var hgt := _gray(size)
	var rgh := _gray(size)
	for y in size:
		for x in size:
			var d := dent.get_pixel(x, y).r
			var m := micro.get_pixel(x, y).r
			var h := 0.5 + (0.5 - d) * 0.42 + (m - 0.5) * 0.06
			hgt.set_pixel(x, y, Color(h, h, h))
			var r := 0.16 + d * 0.18 + (m - 0.5) * 0.05
			rgh.set_pixel(x, y, Color(r, r, r))
	_save(_height_to_normal(hgt, 2.4), name + "_n")
	_save(rgh, name + "_r")


## Woven cloth: integer-period over/under thread lattice + fuzz.
func _bake_cloth(name: String, size: int) -> void:
	var fuzz := _img(_noise(131, 0.05, 4), size)
	var threads := 42.0

	var hgt := _gray(size)
	var rgh := _gray(size)
	for y in size:
		for x in size:
			var su := absf(sin(TAU * threads * float(x) / size))
			var sv := absf(sin(TAU * threads * float(y) / size))
			var cell := int(threads * float(x) / size) + int(threads * float(y) / size)
			var h := 0.3 + 0.4 * (su if cell % 2 == 0 else sv)
			var f := fuzz.get_pixel(x, y).r
			h += (f - 0.5) * 0.1
			hgt.set_pixel(x, y, Color(h, h, h))
			var r := 0.88 + (f - 0.5) * 0.1
			rgh.set_pixel(x, y, Color(r, r, r))
	_save(_height_to_normal(hgt, 2.6), name + "_n")
	_save(rgh, name + "_r")


## Grained leather: cellular crease web + fine pore dips.
func _bake_leather(name: String, size: int) -> void:
	var crease := _img(_cellular(137, 0.045, FastNoiseLite.RETURN_DISTANCE2_SUB), size)
	var pore := _img(_cellular(139, 0.16, FastNoiseLite.RETURN_DISTANCE), size)

	var hgt := _gray(size)
	var rgh := _gray(size)
	for y in size:
		for x in size:
			var c := crease.get_pixel(x, y).r
			var p := clampf((0.2 - pore.get_pixel(x, y).r) / 0.2, 0.0, 1.0)
			var h := 0.35 + clampf(c, 0.0, 1.0) * 0.5 - p * 0.12
			hgt.set_pixel(x, y, Color(h, h, h))
			var r := 0.58 + (0.5 - h) * 0.3 + p * 0.08
			rgh.set_pixel(x, y, Color(r, r, r))
	_save(_height_to_normal(hgt, 2.4), name + "_n")
	_save(rgh, name + "_r")
