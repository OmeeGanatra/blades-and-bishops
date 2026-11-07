class_name MaterialLibrary
extends RefCounted
## Baked-PBR upgrade seam for the piece wardrobe (see tools/gen_textures.gd).
##
## gen_models names each wardrobe material ("bb_armor", "bb_cloth", "bb_leather",
## "bb_trim", "bb_steel"); at runtime Piece3D swaps every named surface for a
## duplicate of the SAME material with the baked micro-surface maps attached —
## brushed steel, hammered gold, thread weave, leather grain. Albedo/metallic/
## clearcoat stay exactly as authored per side, so the art direction is
## untouched; only the light response gains real texture. Upgrades are cached
## per (name, albedo) so all 32 pieces share a handful of materials.

const _DIR := "res://assets/textures/"

## family -> [normal png, rough png, normal_scale, uv_scale, anisotropy,
##            rough-map average] — the roughness TEXTURE multiplies the
## roughness FACTOR, so the factor is rescaled by the map's average to keep
## the authored satin/gloss intent instead of collapsing to chrome.
const _FAMILIES := {
	"bb_armor": ["steel_n", "steel_r", 0.35, 2.5, 0.0, 0.27],
	"bb_steel": ["steel_n", "steel_r", 0.55, 3.0, 0.6, 0.27],
	"bb_trim": ["gold_n", "gold_r", 0.5, 3.5, 0.0, 0.25],
	"bb_cloth": ["cloth_n", "cloth_r", 0.9, 2.2, 0.0, 0.88],
	"bb_leather": ["leather_n", "leather_r", 0.7, 2.8, 0.0, 0.62],
}

static var _cache: Dictionary = {}


static func _tex(name: String) -> Texture2D:
	var path := _DIR + name + ".png"
	return load(path) if ResourceLoader.exists(path) else null


## The baked-detail twin of a named wardrobe material (or the original,
## untouched, for unnamed families and when the bakes are absent).
static func piece_detail(orig: StandardMaterial3D) -> StandardMaterial3D:
	var family := ""
	for f in _FAMILIES:
		if orig.resource_name.begins_with(f):
			family = f
			break
	if family == "":
		return orig
	var key := family + "|" + orig.albedo_color.to_html()
	if _cache.has(key):
		return _cache[key]
	var spec: Array = _FAMILIES[family]
	var ntex := _tex(spec[0])
	var rtex := _tex(spec[1])
	if ntex == null or rtex == null:
		return orig
	var mat := orig.duplicate() as StandardMaterial3D
	mat.normal_enabled = true
	mat.normal_texture = ntex
	mat.normal_scale = spec[2]
	mat.roughness_texture = rtex
	mat.roughness = clampf(orig.roughness / spec[5], 0.05, 1.0)
	mat.uv1_scale = Vector3(spec[3], spec[3], spec[3])
	if spec[4] > 0.0:
		mat.anisotropy_enabled = true
		mat.anisotropy = spec[4]
	_cache[key] = mat
	return mat


## Drop the cached materials (and the texture references they hold).
##
## Static vars outlive the SceneTree and are torn down AFTER the rendering
## server finalizes, so anything cached here is reported as a leaked RID on
## quit. main.gd calls this from _exit_tree(), while the servers are still up.
static func clear_cache() -> void:
	_cache.clear()
