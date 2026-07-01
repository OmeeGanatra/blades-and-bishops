class_name BattleAnimator
extends Node
## Orchestrates the capture "battle" choreography that is the soul of Battle Chess.
##
## A capture is never a silent vanish: the attacker approaches the defender, a
## short signature fight plays, the defender is destroyed, and the attacker
## claims the square. This class runs that state machine.
##
## It owns no pieces — the integrator hands it attacker/defender Node3Ds per
## capture. It resolves a matchup descriptor from a data-driven registry and
## either drives a real AnimationPlayer clip (when art exists) or a Tween-based
## placeholder "clash" (so the whole turn pipeline is testable before art lands).
##
## Usage (from the integrator / GameManager):
##     await battle_animator.play_capture(attacker, defender, atk_type, def_type)
##     # capture_finished(defender) has fired; free the defender, then advance turn.

## Emitted when the defender should be freed by the caller (queue_free()).
## Fired during the CLEANUP phase, before the attacker settles onto the square.
signal capture_finished(defender: Node3D)

## Optional camera hook: emitted at WINDUP so the integrator can frame the duel.
## The animator does not own the camera; wiring this is optional.
signal battle_focus(midpoint: Vector3)

## Emitted exactly once per capture, on the hit frame of the CLASH, so the
## integrator can fire haptics + impact SFX in sync with the strike.
## `impact_position` is the world-space point where the blow lands (the lunge
## apex for the placeholder, the attacker/defender midpoint for real clips).
## `attacker_type` is the ChessTypes.Piece of the attacker so callers can pick a
## piece-appropriate cue. Timed via the descriptor's "impact_at" fraction.
signal battle_impact(impact_position: Vector3, attacker_type: int)

## Multiplies playback speed. Every tween duration is divided by this.
## 0.5 = cinematic, 1.0 = normal, 2.0 = quick, 3.0 = very fast.
@export var speed_scale: float = 1.0

## Skip / instant mode: no tweening. Attacker teleports to the target square and
## capture_finished fires immediately (one deferred frame so callers can await).
@export var instant: bool = false

# --- Baseline phase durations (seconds, before speed_scale) ---
const APPROACH_TIME: float = 0.45
const WINDUP_TIME: float = 0.20
const CLASH_TIME: float = 0.60
const DEFEAT_TIME: float = 0.40
const SETTLE_TIME: float = 0.25

## Stand-off distance (in world units) the attacker stops short of the defender
## for melee approaches, so pieces do not overlap.
const STANDOFF_DISTANCE: float = 0.6

# --- Registry ---
# Exact pairs keyed by "atk,def"; signatures keyed by attacker type int.
var _matchups: Dictionary = {}
var _signatures: Dictionary = {}
var _default_descriptor: Dictionary = _make_default_descriptor()

# --- Skip support for the currently-playing capture ---
var _active_tween: Tween = null
var _skip_requested: bool = false
# The AnimationPlayer + clip currently being awaited (real-clip path), if any.
# skip_current() seeks these to their end so the awaited animation_finished
# resolves immediately. Cleared whenever no real clip is in flight.
var _active_anim: AnimationPlayer = null
var _active_anim_clip: String = ""


func _ready() -> void:
	_register_builtin_matchups()


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Play a capture. Awaitable: returns after the attacker has settled on the
## square. Emits capture_finished(defender) during CLEANUP so the caller can
## free the defender node. defender may be at a different square than the
## attacker's destination (en passant) — pass the actual defender node.
func play_capture(attacker: Node3D, defender: Node3D, attacker_type: int, defender_type: int) -> void:
	if attacker == null:
		push_warning("BattleAnimator.play_capture: attacker is null; nothing to do.")
		return

	var target_pos: Vector3 = attacker.global_position
	if defender != null:
		# Attacker ends up where the *destination* is. For normal captures that
		# is the defender's square; the integrator moves the attacker's logical
		# square, but visually we settle on the defender's world position for
		# standard captures. En-passant destinations differ, but settling on the
		# defender still reads correctly for the placeholder.
		target_pos = defender.global_position

	var descriptor: Dictionary = _resolve_descriptor(attacker_type, defender_type)
	_skip_requested = false
	_active_anim = null
	_active_anim_clip = ""

	if instant:
		attacker.global_position = target_pos
		_emit_finished_deferred(defender)
		# One deferred frame so callers awaiting still yield exactly once.
		await get_tree().process_frame
		return

	# --- APPROACH ---
	var approach_mode: String = String(descriptor.get("approach", "walk"))
	if defender != null and approach_mode == "walk":
		var standoff: Vector3 = _standoff_point(attacker.global_position, defender.global_position)
		await _tween_to(attacker, standoff, APPROACH_TIME, Tween.EASE_OUT, Tween.TRANS_CUBIC)
	# Ranged attackers (approach == "none") stay put.

	# --- WINDUP ---
	if defender != null:
		battle_focus.emit((attacker.global_position + defender.global_position) * 0.5)
	await _wait(_dur(_override(descriptor, "windup", WINDUP_TIME)))

	# --- CLASH ---
	# ART SEAM: prefer the descriptor's real attacker_clip when the attacker model
	# exposes an AnimationPlayer carrying it; otherwise fall back to the Tween
	# placeholder lunge. Either path emits battle_impact once on the hit frame.
	var clash_time: float = _dur(_override(descriptor, "clash", CLASH_TIME))
	var impact_frac: float = clampf(_override(descriptor, "impact_at", 0.55), 0.0, 1.0)
	var attacker_clip: String = String(descriptor.get("attacker_clip", ""))
	var clash_anim: AnimationPlayer = _clip_player(attacker, attacker_clip)
	if clash_anim != null:
		# Real clip: drive the AnimationPlayer, honoring speed_scale, and await it.
		var impact_pos: Vector3 = attacker.global_position
		if defender != null:
			impact_pos = (attacker.global_position + defender.global_position) * 0.5
		await _play_real_clip(clash_anim, attacker_clip, impact_frac, impact_pos, attacker_type)
	elif defender != null:
		await _placeholder_clash(attacker, defender, clash_time, impact_frac, attacker_type)
	else:
		# Ranged attacker with no defender node and no clip: still fire the impact
		# at the descriptor fraction so haptics/SFX stay wired, then hold the beat.
		await _wait(clash_time * impact_frac)
		battle_impact.emit(attacker.global_position, attacker_type)
		await _wait(clash_time * (1.0 - impact_frac))

	# --- DEFEAT ---
	# ART SEAM: prefer the descriptor's real defender_clip (its death animation)
	# when the defender model exposes an AnimationPlayer carrying it; otherwise
	# fall back to the Tween placeholder dissolve.
	if defender != null:
		var flash: Color = descriptor.get("flash_color", Color(1.0, 0.3, 0.2))
		var defender_clip: String = String(descriptor.get("defender_clip", ""))
		var defeat_anim: AnimationPlayer = _clip_player(defender, defender_clip)
		if defeat_anim != null:
			await _play_real_clip(defeat_anim, defender_clip, -1.0, Vector3.ZERO, attacker_type)
		else:
			await _placeholder_defeat(defender, _dur(_override(descriptor, "defeat", DEFEAT_TIME)), flash)

	# --- CLEANUP ---
	_emit_finished_deferred(defender)

	# --- SETTLE ---
	await _tween_to(attacker, target_pos, SETTLE_TIME, Tween.EASE_IN_OUT, Tween.TRANS_SINE)

	# --- RESUME --- (control returns to caller when this coroutine returns)


## Register a bespoke choreography for an exact (attacker, defender) pair.
func register_matchup(attacker_type: int, defender_type: int, descriptor: Dictionary) -> void:
	_matchups[_pair_key(attacker_type, defender_type)] = descriptor


## Register an attacker-wide signature used for any defender lacking an exact pair.
func register_signature(attacker_type: int, descriptor: Dictionary) -> void:
	_signatures[attacker_type] = descriptor


## Replace the global fallback descriptor (used when nothing else matches).
func set_default_descriptor(descriptor: Dictionary) -> void:
	_default_descriptor = descriptor


## Fast-forward the currently-playing capture only. Safe to call from an input
## handler while a fight is in progress; no-op if nothing is playing.
func skip_current() -> void:
	_skip_requested = true
	if _active_tween != null and _active_tween.is_valid():
		# Jump the active tween to its end so the awaiting phase resolves now.
		_active_tween.custom_step(3600.0)
	# Real-clip path: seek the active animation to its end so the awaited
	# animation_finished fires now. seek(..., true) applies + emits the signal.
	if _active_anim != null and is_instance_valid(_active_anim):
		if _active_anim_clip != "" and _active_anim.has_animation(_active_anim_clip):
			var length: float = _active_anim.get_animation(_active_anim_clip).length
			_active_anim.seek(length, true)


## TODO(data): populate the registry from an external .tres/JSON table so
## designers can tune matchups without code. Feeds the register_* API above.
func load_registry_from_data(_path: String) -> void:
	push_warning("BattleAnimator.load_registry_from_data: not implemented yet.")


# ---------------------------------------------------------------------------
# Registry resolution
# ---------------------------------------------------------------------------

func _resolve_descriptor(attacker_type: int, defender_type: int) -> Dictionary:
	var key: String = _pair_key(attacker_type, defender_type)
	if _matchups.has(key):
		return _matchups[key]
	if _signatures.has(attacker_type):
		return _signatures[attacker_type]
	return _default_descriptor


func _pair_key(attacker_type: int, defender_type: int) -> String:
	return "%d,%d" % [attacker_type, defender_type]


static func _make_default_descriptor() -> Dictionary:
	return {
		"id": "default_clash",
		"attacker_clip": "",
		"defender_clip": "",
		"approach": "walk",
		"impact_at": 0.55,
		"flash_color": Color(1.0, 0.3, 0.2),
	}


## Built-in signatures + a few marquee pairs. All optional to override; these
## exist so the placeholder already feels differentiated per piece.
func _register_builtin_matchups() -> void:
	register_signature(ChessTypes.Piece.PAWN, {
		"id": "pawn_jab", "attacker_clip": "attack_jab", "defender_clip": "die",
		"approach": "walk", "impact_at": 0.6, "flash_color": Color(1.0, 0.4, 0.3),
	})
	register_signature(ChessTypes.Piece.KNIGHT, {
		"id": "knight_charge", "attacker_clip": "attack_charge", "defender_clip": "die",
		"approach": "walk", "impact_at": 0.7, "clash": 0.5, "flash_color": Color(1.0, 0.35, 0.25),
	})
	register_signature(ChessTypes.Piece.BISHOP, {
		"id": "bishop_zap", "attacker_clip": "cast_bolt", "defender_clip": "die_burn",
		"approach": "none", "impact_at": 0.5, "flash_color": Color(0.6, 0.8, 1.0),
	})
	register_signature(ChessTypes.Piece.ROOK, {
		"id": "rook_golem", "attacker_clip": "attack_slam", "defender_clip": "die_squash",
		"approach": "walk", "impact_at": 0.65, "clash": 0.75, "defeat": 0.5,
		"flash_color": Color(0.8, 0.6, 0.4),
	})
	register_signature(ChessTypes.Piece.QUEEN, {
		"id": "queen_cast", "attacker_clip": "cast_vortex", "defender_clip": "die_dissolve",
		"approach": "none", "impact_at": 0.55, "flash_color": Color(0.8, 0.5, 1.0),
	})
	register_signature(ChessTypes.Piece.KING, {
		"id": "king_duel", "attacker_clip": "attack_duel", "defender_clip": "die",
		"approach": "walk", "impact_at": 0.7, "windup": 0.35, "clash": 0.8,
		"flash_color": Color(1.0, 0.9, 0.5),
	})

	# Marquee bespoke pair: the classic cavalry-tramples-pawn gag.
	register_matchup(ChessTypes.Piece.KNIGHT, ChessTypes.Piece.PAWN, {
		"id": "knight_tramples_pawn", "attacker_clip": "attack_charge",
		"defender_clip": "die_squash", "approach": "walk", "impact_at": 0.65,
		"flash_color": Color(1.0, 0.4, 0.3),
	})


# ---------------------------------------------------------------------------
# Real-clip (art) driving — used when a model exposes an AnimationPlayer
# ---------------------------------------------------------------------------

## Resolve the AnimationPlayer that can play `clip` on `node`, or null.
## Guards every step so a plain Node3D (no get_animation_player method), a node
## whose get_animation_player() returns null, or a missing clip all fall through
## to the placeholder path. `clip` == "" also yields null (no real clip named).
func _clip_player(node: Node3D, clip: String) -> AnimationPlayer:
	if node == null or clip == "":
		return null
	if not node.has_method("get_animation_player"):
		return null
	var anim: AnimationPlayer = node.get_animation_player()
	if anim == null:
		return null
	if not anim.has_animation(clip):
		return null
	return anim


## Play a real clip and await its completion, honoring speed_scale and skip.
## If `impact_frac` >= 0, emits battle_impact once after impact_frac * length of
## playback (scaled by speed_scale); pass a negative frac to skip the impact
## emit (used by the DEFEAT/death clip, which fires no new impact).
func _play_real_clip(anim: AnimationPlayer, clip: String, impact_frac: float, impact_pos: Vector3, attacker_type: int) -> void:
	# Register as the active clip so skip_current() can seek it to the end.
	_active_anim = anim
	_active_anim_clip = clip

	# speed_scale drives playback rate directly (play(name, custom_blend, speed)).
	var speed: float = maxf(speed_scale, 0.01)
	anim.play(clip, -1.0, speed)

	# If a skip landed before/at play time, jump straight to the end.
	if _skip_requested:
		var len_now: float = anim.get_animation(clip).length
		anim.seek(len_now, true)
		if impact_frac >= 0.0:
			battle_impact.emit(impact_pos, attacker_type)
		_clear_active_anim(anim)
		return

	# ART SEAM: schedule the impact emit at impact_frac through the clip. Clip
	# length is in clip-seconds; wall time is length / speed. _wait honors skips.
	if impact_frac >= 0.0:
		var length: float = anim.get_animation(clip).length
		var impact_wall_time: float = (length * impact_frac) / speed
		await _wait(impact_wall_time)
		battle_impact.emit(impact_pos, attacker_type)

	# Await the rest of the animation (or resolve immediately if skipped meanwhile).
	if _skip_requested:
		var len2: float = anim.get_animation(clip).length
		anim.seek(len2, true)
	elif anim.is_playing() and anim.current_animation == clip:
		await anim.animation_finished

	_clear_active_anim(anim)


## Stop tracking `anim` as the active clip once it has finished/been skipped.
func _clear_active_anim(anim: AnimationPlayer) -> void:
	if _active_anim == anim:
		_active_anim = null
		_active_anim_clip = ""


# ---------------------------------------------------------------------------
# Placeholder (art-free) choreography — driven purely by Tween
# ---------------------------------------------------------------------------

## Attacker lunges toward the defender and recoils — the "clash".
## Emits battle_impact once at the lunge apex (the moment the tween reaches the
## lunge point), using `impact_frac` only to keep the API symmetric — the apex is
## the natural hit frame for the placeholder regardless of the descriptor value.
func _placeholder_clash(attacker: Node3D, defender: Node3D, duration: float, _impact_frac: float, attacker_type: int) -> void:
	var origin: Vector3 = attacker.global_position
	var toward: Vector3 = (defender.global_position - origin)
	if toward.length() > 0.001:
		toward = toward.normalized() * (toward.length() * 0.65)
	var lunge_point: Vector3 = origin + toward

	var t: Tween = _new_tween()
	# Lunge in (fast), then recoil back to origin (slightly slower).
	t.tween_property(attacker, "global_position", lunge_point, duration * 0.4) \
		.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	# ART SEAM: fire the impact at the apex, between the lunge-in and the recoil.
	t.tween_callback(func() -> void: battle_impact.emit(lunge_point, attacker_type))
	t.tween_property(attacker, "global_position", origin, duration * 0.6) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	await _await_tween(t)


## Defender shakes, flashes, and scales to zero — the "death".
func _placeholder_defeat(defender: Node3D, duration: float, flash: Color) -> void:
	var base_scale: Vector3 = defender.scale
	var base_pos: Vector3 = defender.global_position

	# Flash: modulate any GeoInstance3D-derived visual if present; falls back to
	# a harmless no-op when the node has no such property.
	_apply_flash(defender, flash)

	var t: Tween = _new_tween()
	t.set_parallel(true)
	# Quick positional shake via a few chained offsets on a nested (non-parallel) sub-tween.
	var shake: Tween = _new_tween()
	shake.set_parallel(false)
	var steps: int = 5
	var amp: float = 0.08
	for i in steps:
		var jitter: Vector3 = Vector3(randf_range(-amp, amp), 0.0, randf_range(-amp, amp))
		shake.tween_property(defender, "global_position", base_pos + jitter, duration / float(steps + 1))
	shake.tween_property(defender, "global_position", base_pos, duration / float(steps + 1))
	# Scale to zero in parallel with the shake.
	t.tween_property(defender, "scale", Vector3.ZERO, duration) \
		.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_BACK)

	await _await_tween(t)
	# Restore scale in case the integrator reuses the node (it normally frees it).
	defender.scale = base_scale


## Best-effort hit flash. Sets modulate/albedo where such a property exists,
## otherwise does nothing — safe for a bare Node3D or a MeshInstance3D.
func _apply_flash(node: Node3D, flash: Color) -> void:
	if node is GeometryInstance3D:
		var geo: GeometryInstance3D = node
		# Instance-level override so we do not mutate a shared material.
		var mat := StandardMaterial3D.new()
		mat.albedo_color = flash
		mat.emission_enabled = true
		mat.emission = flash
		geo.material_override = mat
	# TODO(art): route flash to the real material/shader parameter of the model.


# ---------------------------------------------------------------------------
# Tween / timing helpers
# ---------------------------------------------------------------------------

func _tween_to(node: Node3D, target: Vector3, base_time: float, ease: Tween.EaseType, trans: Tween.TransitionType) -> void:
	var t: Tween = _new_tween()
	t.tween_property(node, "global_position", target, _dur(base_time)).set_ease(ease).set_trans(trans)
	await _await_tween(t)


func _wait(duration: float) -> void:
	if duration <= 0.0:
		return
	await get_tree().create_timer(duration).timeout


## A point STANDOFF_DISTANCE short of `to`, along the from->to direction, so a
## melee attacker stops just short of overlapping the defender.
func _standoff_point(from: Vector3, to: Vector3) -> Vector3:
	var dir: Vector3 = to - from
	var dist: float = dir.length()
	if dist <= STANDOFF_DISTANCE:
		return from
	return to - dir.normalized() * STANDOFF_DISTANCE


func _new_tween() -> Tween:
	var t: Tween = create_tween()
	_active_tween = t
	return t


## Await a tween, honoring a mid-fight skip request.
func _await_tween(t: Tween) -> void:
	if _skip_requested and t.is_valid():
		t.custom_step(3600.0)
		return
	await t.finished


## Convert a baseline (pre-speed) duration into an actual playback duration.
func _dur(base_time: float) -> float:
	var s: float = maxf(speed_scale, 0.01)
	return base_time / s


func _override(descriptor: Dictionary, key: String, fallback: float) -> float:
	return float(descriptor.get(key, fallback))


func _emit_finished_deferred(defender: Node3D) -> void:
	# Defer so the signal fires outside any tween callback stack frame.
	capture_finished.emit.call_deferred(defender)
