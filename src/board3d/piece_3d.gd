extends Node3D
## Piece3D — one chess piece in the world.
##
## Art comes in two flavours and _rebuild() is the ONE seam that chooses between
## them, so real art slots in with NO code change elsewhere:
##
##   1. Real character model — if res://assets/models/{color}_{type}.glb exists it
##      is instantiated as a child. That imported PackedScene carries its own
##      meshes, materials and an AnimationPlayer named "anim" holding the fight
##      clips the BattleAnimator drives.
##   2. Procedural combatant — otherwise PieceMeshFactory.build() supplies a
##      stylized low-poly fighter blockout (distinct silhouette, ivory/obsidian
##      materials) so the whole game is playable and testable before art lands.
##
## The public API (setup / promote_to / vars) is stable; the integrator and the
## BattleAnimator depend on it. get_animation_player() is the seam the animator
## uses to find real fight clips (null for procedural placeholders).
class_name Piece3D

var piece_color: int
var piece_type: int
var board_square: Vector2i

# Classic material values, shown as a small floating badge (king: none).
const _VALUES := {
	ChessTypes.Piece.PAWN: 1, ChessTypes.Piece.KNIGHT: 3,
	ChessTypes.Piece.BISHOP: 3, ChessTypes.Piece.ROOK: 5,
	ChessTypes.Piece.QUEEN: 9,
}
var _value_badge: Label3D = null
var _badge_visible: bool = true

## This piece's battle element (BattleFX.Element), assigned at spawn. Pure
## spectacle: it colors doom-marks, impact magic and the death dissolve.
## The value badge's outline is tinted as the subtle tell.
var element: int = 0

func set_element(e: int, tint: Color) -> void:
	element = e
	if _value_badge != null and is_instance_valid(_value_badge):
		_value_badge.outline_modulate = Color(tint.r * 0.5, tint.g * 0.5, tint.b * 0.5, 0.9)

# Cached AnimationPlayer of the loaded real model (null for procedural pieces).
var _anim_player: AnimationPlayer = null

const _TYPE_NAMES: Dictionary = {
	ChessTypes.Piece.PAWN: "pawn",
	ChessTypes.Piece.KNIGHT: "knight",
	ChessTypes.Piece.BISHOP: "bishop",
	ChessTypes.Piece.ROOK: "rook",
	ChessTypes.Piece.QUEEN: "queen",
	ChessTypes.Piece.KING: "king",
}


func setup(color: int, type: int, square: Vector2i) -> void:
	piece_color = color
	piece_type = type
	board_square = square
	_rebuild()


## Rebuild the visual. Called on setup and after a pawn promotion.
func promote_to(type: int) -> void:
	piece_type = type
	_rebuild()


## The loaded model's AnimationPlayer (a node named "anim", or the first
## AnimationPlayer found), or null for procedural placeholders. This is the seam
## the BattleAnimator uses to drive real fight clips.
func get_animation_player() -> AnimationPlayer:
	return _anim_player


## Play a named state clip (idle/select/move/…) on a loaded real model, if it has
## that clip. No-op for procedural placeholders, so callers never need to check.
func play_anim(anim_name: String) -> void:
	if _anim_player != null and _anim_player.has_animation(anim_name):
		_anim_player.play(anim_name)


func _rebuild() -> void:
	_anim_player = null
	for c in get_children():
		c.queue_free()

	var color_name: String = "white" if piece_color == ChessTypes.PieceColor.WHITE else "black"
	var type_name: String = String(_TYPE_NAMES.get(piece_type, "pawn"))
	var path: String = "res://assets/models/%s_%s.glb" % [color_name, type_name]

	if ResourceLoader.exists(path):
		# Real character model: carries its own meshes/materials + "anim" player.
		var packed: Resource = load(path)
		if packed is PackedScene:
			var model: Node = (packed as PackedScene).instantiate()
			add_child(model)
			_face_enemy(model)
			_upgrade_materials(model)
			_anim_player = _find_animation_player(model)
			play_anim("idle")
			_make_value_badge()
			return
		# Fall through to procedural if the resource wasn't a scene.
		push_warning("Piece3D: %s is not a PackedScene; using procedural fallback." % path)

	# Procedural combatant placeholder.
	var is_white: bool = piece_color == ChessTypes.PieceColor.WHITE
	var body: Node3D = PieceMeshFactory.build(piece_type, is_white)
	add_child(body)
	_face_enemy(body)
	_make_value_badge()


## Swap every named wardrobe surface ("bb_*", see gen_models) for its
## baked-PBR twin from MaterialLibrary — instance-level overrides, so the
## shared imported meshes stay untouched.
func _upgrade_materials(root: Node) -> void:
	for child in root.find_children("*", "MeshInstance3D", true, false):
		var mi := child as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		for surf in mi.mesh.get_surface_count():
			var m: Material = mi.mesh.surface_get_material(surf)
			if m is StandardMaterial3D and (m as StandardMaterial3D).resource_name.begins_with("bb_"):
				mi.set_surface_override_material(surf,
					MaterialLibrary.piece_detail(m as StandardMaterial3D))


## Turn the body to face the enemy home rank. Art authors one neutral pose facing
## +Z (see assets/models/README.md §4) and board_to_world maps rank -> -Z, so +Z
## already points at White's home: BLACK is correct as authored and WHITE turns
## 180°. Applied to the body, never to this node, so position tweens are unaffected.
func _face_enemy(body: Node) -> void:
	if body is Node3D:
		(body as Node3D).rotation.y = PI if piece_color == ChessTypes.PieceColor.WHITE else 0.0


# Facing tween, killed and replaced on every new turn request.
var _facing_tween: Tween = null


## Turn (yaw only) so the body's authored forward points at `world_pos`.
## The body child carries the home-facing flip (see _face_enemy), so the root
## carries the delta — animation clips authored "toward the enemy" then play
## toward whatever this piece is actually fighting. This is what makes duels
## read correctly in EVERY direction, not just straight ahead.
func face_toward(world_pos: Vector3, duration: float = 0.18) -> void:
	var dir := world_pos - global_position
	dir.y = 0.0
	if dir.length() < 0.001:
		return
	var body_yaw := PI if piece_color == ChessTypes.PieceColor.WHITE else 0.0
	_turn_to(atan2(dir.x, dir.z) - body_yaw, duration)


## Return to the resting pose: facing the enemy's home rank.
func face_home(duration: float = 0.25) -> void:
	_turn_to(0.0, duration)


func _turn_to(target_yaw: float, duration: float) -> void:
	if _facing_tween != null and _facing_tween.is_valid():
		_facing_tween.kill()
	var delta := wrapf(target_yaw - rotation.y, -PI, PI)
	if absf(delta) < 0.01:
		return
	_facing_tween = create_tween()
	_facing_tween.tween_property(self, "rotation:y", rotation.y + delta, duration) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)


## Small floating gold numeral over the piece: its classic material value.
## Billboarded, so it reads from any camera orbit; toggled via Settings.
func _make_value_badge() -> void:
	_value_badge = null
	if not _VALUES.has(piece_type):
		return # the king is beyond price
	var l := Label3D.new()
	l.name = "ValueBadge"
	l.text = str(_VALUES[piece_type])
	l.font_size = 64
	l.pixel_size = 0.0042
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.modulate = Color(1.0, 0.85, 0.42, 0.85)
	l.outline_size = 14
	l.outline_modulate = Color(0, 0, 0, 0.75)
	l.position = Vector3(0, 1.42, 0)
	l.visible = _badge_visible
	add_child(l)
	_value_badge = l


func set_badge_visible(v: bool) -> void:
	_badge_visible = v
	if _value_badge != null and is_instance_valid(_value_badge):
		_value_badge.visible = v


## Find the model's AnimationPlayer: prefer one named "anim", else the first one.
func _find_animation_player(node: Node) -> AnimationPlayer:
	var named: Node = node.find_child("anim", true, false)
	if named is AnimationPlayer:
		return named as AnimationPlayer
	for child in node.find_children("*", "AnimationPlayer", true, false):
		return child as AnimationPlayer
	return null
