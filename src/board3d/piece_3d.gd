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
			_anim_player = _find_animation_player(model)
			play_anim("idle")
			return
		# Fall through to procedural if the resource wasn't a scene.
		push_warning("Piece3D: %s is not a PackedScene; using procedural fallback." % path)

	# Procedural combatant placeholder.
	var is_white: bool = piece_color == ChessTypes.PieceColor.WHITE
	add_child(PieceMeshFactory.build(piece_type, is_white))


## Find the model's AnimationPlayer: prefer one named "anim", else the first one.
func _find_animation_player(node: Node) -> AnimationPlayer:
	var named: Node = node.find_child("anim", true, false)
	if named is AnimationPlayer:
		return named as AnimationPlayer
	for child in node.find_children("*", "AnimationPlayer", true, false):
		return child as AnimationPlayer
	return null
