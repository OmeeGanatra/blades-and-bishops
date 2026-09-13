extends SceneTree
## Verifies each exported .glb round-trips with the clips BattleAnimator needs.
func _initialize() -> void:
	var want_attack := {"pawn": "attack_jab", "knight": "attack_charge", "bishop": "cast_bolt",
		"rook": "attack_slam", "queen": "cast_vortex", "king": "attack_duel"}
	var deaths := ["die", "die_burn", "die_squash", "die_dissolve"]
	var bad := 0
	for color in ["white", "black"]:
		for t in want_attack:
			var path := "res://assets/models/%s_%s.glb" % [color, t]
			if not ResourceLoader.exists(path):
				print("MISSING %s" % path); bad += 1; continue
			var scene: PackedScene = load(path)
			var inst: Node = scene.instantiate()
			var ap: AnimationPlayer = null
			var named: Node = inst.find_child("anim", true, false)
			if named is AnimationPlayer:
				ap = named
			else:
				for c in inst.find_children("*", "AnimationPlayer", true, false):
					ap = c; break
			if ap == null:
				print("NO ANIMATIONPLAYER %s_%s" % [color, t]); bad += 1; inst.free(); continue
			var have: PackedStringArray = ap.get_animation_list()
			var missing: Array = []
			for need in ([want_attack[t]] + deaths):
				if not ap.has_animation(need):
					missing.append(need)
			var tris := 0
			for mi in inst.find_children("*", "MeshInstance3D", true, false):
				var m: Mesh = (mi as MeshInstance3D).mesh
				if m != null:
					for s in m.get_surface_count():
						tris += m.surface_get_arrays(s)[Mesh.ARRAY_VERTEX].size() / 3
			if missing.is_empty():
				print("OK   %s_%s  clips=%d %s  tris~%d" % [color, t, have.size(), have, tris])
			else:
				print("FAIL %s_%s missing %s (has %s)" % [color, t, missing, have]); bad += 1
			inst.free()
	print("=== %s ===" % ("ALL 12 MODELS VALID" if bad == 0 else "%d PROBLEMS" % bad))
	quit()
