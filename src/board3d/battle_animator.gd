class_name BattleAnimator
extends Node
## Orchestrates the capture "battle" choreography that is the soul of Blades & Bishops.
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

## Emitted on each non-lethal counter-blow of the EXCHANGE phase (the defender
## fighting back before the kill). Separate from battle_impact so the
## exactly-once kill-hit contract stays intact for haptics and scoring.
signal counter_blow(impact_position: Vector3)

## Multiplies playback speed. Every tween duration is divided by this.
## 0.5 = cinematic, 1.0 = normal, 2.0 = quick, 3.0 = very fast.
@export var speed_scale: float = 1.0

## Skip / instant mode: no tweening. Attacker teleports to the target square and
## capture_finished fires immediately (one deferred frame so callers can await).
@export var instant: bool = false

# --- Baseline phase durations (seconds, before speed_scale) ---
const APPROACH_TIME: float = 0.70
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
# True once the defender has been hit-flashed this capture (the clash flashes on
# the hit frame; the defeat only flashes if no placeholder clash ran, e.g. when
# a real attacker clip played but the defender has no death clip yet).
var _flashed_defender: bool = false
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
	_flashed_defender = false
	_active_anim = null
	_active_anim_clip = ""

	if instant:
		attacker.global_position = target_pos
		_emit_finished_deferred(defender)
		# One deferred frame so callers awaiting still yield exactly once.
		await get_tree().process_frame
		return

	# --- APPROACH ---
	# Square up: the attacker turns toward its victim before closing in, so the
	# strike plays in the true direction of the fight (duck-typed: bare Node3Ds
	# in tests have no facing API and simply skip this).
	if defender != null and attacker.has_method("face_toward"):
		attacker.face_toward(defender.global_position)
	var approach_mode: String = String(descriptor.get("approach", "walk"))
	if defender != null and approach_mode == "walk":
		# ART SEAM: walk the attacker in on its own locomotion clip when the model
		# carries one, so closing the distance reads as steps and not a slide.
		# Guarded exactly like the clash seam, so art-free pieces are unaffected.
		var walk_clip: String = String(descriptor.get("approach_clip", "move"))
		var walker: AnimationPlayer = _clip_player(attacker, walk_clip)
		if walker != null:
			walker.play(walk_clip, -1.0, maxf(speed_scale, 0.01))
		var standoff: Vector3 = _standoff_point(attacker.global_position, defender.global_position)
		await _tween_to(attacker, standoff, _override(descriptor, "approach_time", APPROACH_TIME),
			Tween.EASE_OUT, Tween.TRANS_CUBIC)
		if walker != null and walker.current_animation == walk_clip:
			if walker.has_animation("idle"):
				walker.play("idle")
			else:
				walker.stop()
	# Ranged attackers (approach == "none") stay put.

	# --- WINDUP ---
	# The face-off beat: the defender spins to meet its attacker. Its death clip
	# topples "backward" in body space, so this one turn makes every death fall
	# away from the blow no matter where it came from.
	if defender != null:
		if defender.has_method("face_toward"):
			defender.face_toward(attacker.global_position, 0.14)
		# The victim raises its guard while the blow winds up (real models only;
		# the pose holds until the death clip takes over on the hit frame).
		var brace_anim: AnimationPlayer = _clip_player(defender, "brace")
		if brace_anim != null:
			brace_anim.play("brace", -1.0, maxf(speed_scale, 0.01))
		battle_focus.emit((attacker.global_position + defender.global_position) * 0.5)
	await _wait(_dur(_override(descriptor, "windup", WINDUP_TIME)))

	# --- EXCHANGE ---
	# This is a WAR, not an execution: the defender counterattacks 0-2 times
	# with its own signature strike; the attacker guards and staggers. Skipped
	# at fast battle speeds (and by tap-to-skip) so quick play stays quick.
	if defender != null and not _skip_requested and speed_scale < 1.8:
		var swings := randi_range(0, 2)
		for i in swings:
			if _skip_requested:
				break
			await _play_counter(attacker, defender, defender_type)
			await _wait(_dur(0.10))

	# --- CLASH ---
	# ART SEAM: prefer the descriptor's real attacker_clip when the attacker model
	# exposes an AnimationPlayer carrying it; otherwise fall back to the Tween
	# placeholder lunge. Either path emits battle_impact once on the hit frame.
	var clash_time: float = _dur(_override(descriptor, "clash", CLASH_TIME))
	var impact_frac: float = clampf(_override(descriptor, "impact_at", 0.55), 0.0, 1.0)
	var flash: Color = descriptor.get("flash_color", Color(1.0, 0.3, 0.2))
	var attacker_clip: String = String(descriptor.get("attacker_clip", ""))
	var defender_clip: String = String(descriptor.get("defender_clip", ""))
	var clash_anim: AnimationPlayer = _clip_player(attacker, attacker_clip)
	# The 1988 rule: action is SIMULTANEOUS. When both sides have real clips,
	# the defender's death starts on the hit frame, not after the attacker has
	# politely finished. Armed via a one-shot on our own impact signal.
	var death_started_early: Array = [false]
	if clash_anim != null and bool(descriptor.get("sync_defeat", true)):
		var death_anim: AnimationPlayer = _clip_player(defender, defender_clip)
		if death_anim != null:
			var start_death := func(_pos: Vector3, _t: int) -> void:
				if is_instance_valid(death_anim) and death_anim.has_animation(defender_clip):
					death_anim.play(defender_clip, -1.0, maxf(speed_scale, 0.01))
					death_started_early[0] = true
			battle_impact.connect(start_death, CONNECT_ONE_SHOT)
	if clash_anim != null:
		# Real clip: drive the AnimationPlayer, honoring speed_scale, and await it.
		# The defender ref rides along so the hit frame still lands a flash + a
		# root-space knock even when the strike itself is authored art.
		var impact_pos: Vector3 = attacker.global_position
		if defender != null:
			impact_pos = (attacker.global_position + defender.global_position) * 0.5
		await _play_real_clip(clash_anim, attacker_clip, impact_frac, impact_pos, attacker_type,
			defender, flash)
	elif defender != null:
		await _placeholder_clash(attacker, defender, clash_time, impact_frac, attacker_type, flash)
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
		var defeat_anim: AnimationPlayer = _clip_player(defender, defender_clip)
		if defeat_anim != null and death_started_early[0]:
			# Death has been running since the hit frame — just ride out its tail.
			if defeat_anim.is_playing() and defeat_anim.current_animation == defender_clip:
				_active_anim = defeat_anim
				_active_anim_clip = defender_clip
				if _skip_requested:
					defeat_anim.seek(defeat_anim.get_animation(defender_clip).length, true)
				else:
					await defeat_anim.animation_finished
				_clear_active_anim(defeat_anim)
		elif defeat_anim != null:
			await _play_real_clip(defeat_anim, defender_clip, -1.0, Vector3.ZERO, attacker_type)
		else:
			# Knock the loser back along the blow's direction as it tumbles.
			var away: Vector3 = defender.global_position - attacker.global_position
			away.y = 0.0
			away = away.normalized() if away.length() > 0.001 else Vector3.FORWARD
			await _placeholder_defeat(defender, _dur(_override(descriptor, "defeat", DEFEAT_TIME)), flash, away)

	# --- CLEANUP ---
	_emit_finished_deferred(defender)

	# --- SETTLE ---
	# The victor claims the square with a small triumphant hop, not a flat slide,
	# then turns back to its resting stance.
	await _settle_hop(attacker, target_pos, _dur(SETTLE_TIME))
	if attacker.has_method("face_home"):
		attacker.face_home()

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
	# Tempo IS character: with real clips the strike length is authored, so the
	# approach_time/windup knobs below are what separate a scrappy pawn shank
	# from a rook's slow dreadful stomp or a king's ceremonial duel.
	register_signature(ChessTypes.Piece.PAWN, {
		"id": "pawn_jab", "attacker_clip": "attack_jab", "defender_clip": "die",
		"approach": "walk", "approach_time": 0.5, "windup": 0.12,
		"impact_at": 0.64, "flash_color": Color(1.0, 0.4, 0.3),
	})
	register_signature(ChessTypes.Piece.KNIGHT, {
		"id": "knight_charge", "attacker_clip": "attack_charge", "defender_clip": "die",
		"approach": "walk", "approach_time": 0.38, "windup": 0.05,
		"impact_at": 0.62, "clash": 0.5, "flash_color": Color(1.0, 0.35, 0.25),
	})
	# Bishop and queen now STRIDE to their victim and unload point-blank —
	# the 1988 way. (A ranged "none" cast across five squares read as nothing.)
	register_signature(ChessTypes.Piece.BISHOP, {
		"id": "bishop_zap", "attacker_clip": "cast_bolt", "defender_clip": "die_burn",
		"approach": "walk", "approach_time": 0.65, "windup": 0.22,
		"impact_at": 0.5, "flash_color": Color(0.6, 0.8, 1.0),
	})
	register_signature(ChessTypes.Piece.ROOK, {
		"id": "rook_golem", "attacker_clip": "attack_slam", "defender_clip": "die_squash",
		"approach": "walk", "approach_time": 1.05, "windup": 0.42,
		"impact_at": 0.62, "clash": 0.75, "defeat": 0.5,
		"flash_color": Color(0.8, 0.6, 0.4),
	})
	register_signature(ChessTypes.Piece.QUEEN, {
		"id": "queen_cast", "attacker_clip": "cast_vortex", "defender_clip": "die_dissolve",
		"approach": "walk", "approach_time": 0.75, "windup": 0.30,
		"impact_at": 0.55, "flash_color": Color(0.8, 0.5, 1.0),
	})
	register_signature(ChessTypes.Piece.KING, {
		"id": "king_duel", "attacker_clip": "attack_duel", "defender_clip": "die",
		"approach": "walk", "approach_time": 0.9, "windup": 0.5,
		"impact_at": 0.65, "clash": 0.8, "flash_color": Color(1.0, 0.9, 0.5),
	})

	# Marquee bespoke pairs — the 1988 gags.
	# Cavalry tramples the pawn flat.
	register_matchup(ChessTypes.Piece.KNIGHT, ChessTypes.Piece.PAWN, {
		"id": "knight_tramples_pawn", "attacker_clip": "attack_charge",
		"defender_clip": "die_squash", "approach": "walk", "approach_time": 0.38,
		"windup": 0.05, "impact_at": 0.62, "flash_color": Color(1.0, 0.4, 0.3),
	})
	# The golem EATS the queen (the most famous capture in the 1988 original).
	# Her dissolve starts on the grab thanks to sync_defeat, so she is sucked
	# into the maw as it gulps.
	register_matchup(ChessTypes.Piece.ROOK, ChessTypes.Piece.QUEEN, {
		"id": "rook_devours_queen", "attacker_clip": "attack_devour",
		"defender_clip": "die_dissolve", "approach": "walk", "approach_time": 1.05,
		"windup": 0.5, "impact_at": 0.5, "flash_color": Color(0.85, 0.55, 1.0),
	})


# ---------------------------------------------------------------------------
# Real-clip (art) driving — used when a model exposes an AnimationPlayer
# ---------------------------------------------------------------------------

## One counter-blow: the defender lashes out with ITS signature attack (sped
## up — desperation), the attacker takes it on the guard and staggers back.
## Emits counter_blow at the swing's hit frame; never battle_impact.
func _play_counter(attacker: Node3D, defender: Node3D, defender_type: int) -> void:
	var mid: Vector3 = (attacker.global_position + defender.global_position) * 0.5
	var sig: Dictionary = _signatures.get(defender_type, {})
	var clip := String(sig.get("attacker_clip", ""))
	var anim: AnimationPlayer = _clip_player(defender, clip)

	var guard: AnimationPlayer = _clip_player(attacker, "brace")
	if guard != null:
		guard.play("brace", -1.0, maxf(speed_scale, 0.01) * 1.2)

	if anim != null:
		var spd := maxf(speed_scale, 0.01) * 1.35
		_active_anim = anim
		_active_anim_clip = clip
		anim.play(clip, -1.0, spd)
		var frac := clampf(float(sig.get("impact_at", 0.6)), 0.0, 1.0)
		await _wait(anim.get_animation(clip).length * frac / spd)
		counter_blow.emit(mid)
		_knock_root(attacker, defender.global_position)
		if _skip_requested:
			anim.seek(anim.get_animation(clip).length, true)
		elif anim.is_playing() and anim.current_animation == clip:
			await anim.animation_finished
		_clear_active_anim(anim)
	else:
		# Art-free fallback: a quick feint lunge (used by bare-node tests).
		var origin: Vector3 = defender.global_position
		var toward: Vector3 = (attacker.global_position - origin) * 0.35
		var t: Tween = _new_tween()
		t.tween_property(defender, "global_position", origin + toward, 0.12) \
			.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
		t.tween_callback(func() -> void: counter_blow.emit(mid))
		t.tween_property(defender, "global_position", origin, 0.16) \
			.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
		await _await_tween(t)

	# The attacker shrugs off the guard stance before its own killing sequence.
	if attacker.has_method("play_anim"):
		attacker.play_anim("idle")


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
## When `defender` is given, the hit frame also flashes it and knocks its root
## back a touch — clips animate joints, so root-space juice layers cleanly.
func _play_real_clip(anim: AnimationPlayer, clip: String, impact_frac: float, impact_pos: Vector3, attacker_type: int, defender: Node3D = null, flash: Color = Color(1.0, 0.3, 0.2)) -> void:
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
		if defender != null:
			_flash_defender(defender, flash)
			_knock_root(defender, impact_pos)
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

## The "clash", with real animation principles: anticipation (crouch + pull
## back), an explosive lunge with stretch, the hit, then a recoil that
## overshoots home and settles. Emits battle_impact once at the lunge apex —
## the natural hit frame for the placeholder regardless of impact_frac.
func _placeholder_clash(attacker: Node3D, defender: Node3D, duration: float, _impact_frac: float, attacker_type: int, flash: Color) -> void:
	var origin: Vector3 = attacker.global_position
	var base_scale: Vector3 = attacker.scale
	var dirn: Vector3 = (defender.global_position - origin)
	var toward: Vector3 = Vector3.ZERO
	if dirn.length() > 0.001:
		toward = dirn.normalized() * (dirn.length() * 0.65)
		dirn = dirn.normalized()
	var lunge_point: Vector3 = origin + toward

	var t: Tween = _new_tween()
	# ANTICIPATION: crouch low and coil back, telegraphing the strike.
	t.tween_property(attacker, "global_position", origin - dirn * 0.16, duration * 0.3) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	t.parallel().tween_property(attacker, "scale",
		base_scale * Vector3(1.10, 0.82, 1.10), duration * 0.3) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	# LUNGE: explode forward, stretching along the leap.
	t.tween_property(attacker, "global_position", lunge_point, duration * 0.22) \
		.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_CUBIC)
	t.parallel().tween_property(attacker, "scale",
		base_scale * Vector3(0.90, 1.18, 0.90), duration * 0.22) \
		.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	# IMPACT: fire the hook and flash the defender white-hot on the hit frame.
	var on_hit := func() -> void:
		_flash_defender(defender, flash)
		battle_impact.emit(lunge_point, attacker_type)
	t.tween_callback(on_hit)
	# RECOIL: spring back past home and settle, squash releasing on the way.
	t.tween_property(attacker, "global_position", origin, duration * 0.48) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	t.parallel().tween_property(attacker, "scale", base_scale, duration * 0.48) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	await _await_tween(t)
	attacker.scale = base_scale


## The "death": the loser is knocked back along the blow, topples over, and
## sinks away — far more physical than the old shake-and-shrink.
func _placeholder_defeat(defender: Node3D, duration: float, flash: Color, away: Vector3) -> void:
	var base_scale: Vector3 = defender.scale
	var base_pos: Vector3 = defender.global_position
	var start_basis: Basis = defender.basis
	# Topple axis: horizontal, perpendicular to the knockback direction.
	var axis: Vector3 = away.cross(Vector3.UP)
	axis = axis.normalized() if axis.length() > 0.001 else Vector3.RIGHT

	if not _flashed_defender:
		_flash_defender(defender, flash)

	var t: Tween = _new_tween()
	t.set_parallel(true)
	# Knocked back and slightly airborne...
	t.tween_property(defender, "global_position",
		base_pos + away * 0.55 + Vector3(0, 0.10, 0), duration * 0.5) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	# ...while tipping over backwards (axis-angle over the start basis, so any
	# authored facing is preserved under the fall)...
	var tip := func(a: float) -> void:
		if is_instance_valid(defender):
			defender.basis = Basis(axis, -a) * start_basis
	t.tween_method(tip, 0.0, deg_to_rad(102.0), duration * 0.55) \
		.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	# ...then collapsing to nothing as it hits the ground.
	t.tween_property(defender, "scale", Vector3.ONE * 0.001, duration * 0.6) \
		.set_delay(duration * 0.4).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)

	await _await_tween(t)
	# Hide before restoring transforms so the corpse never pops back into view
	# while the victor settles (the integrator frees it after play_capture).
	defender.visible = false
	defender.scale = base_scale
	defender.basis = start_basis


## Victory hop onto the claimed square: a small arc with a firm landing.
func _settle_hop(attacker: Node3D, target: Vector3, duration: float) -> void:
	var from: Vector3 = attacker.global_position
	var t: Tween = _new_tween()
	var hop := func(f: float) -> void:
		if is_instance_valid(attacker):
			var p: Vector3 = from.lerp(target, f)
			p.y += 0.45 * 4.0 * f * (1.0 - f)
			attacker.global_position = p
	t.tween_method(hop, 0.0, 1.0, duration) \
		.set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_SINE)
	await _await_tween(t)
	if is_instance_valid(attacker):
		attacker.global_position = target


## White-hot hit flicker on every visual surface of the defender. The old
## version checked only the root node — which is a bare Node3D for Piece3D, so
## it never fired; this walks the mesh children. The override clears itself
## after a beat so the death animation plays in the piece's own materials.
func _flash_defender(node: Node3D, flash: Color) -> void:
	if node == null or not is_instance_valid(node):
		return
	_flashed_defender = true
	var hot := Color(minf(flash.r + 0.6, 1.0), minf(flash.g + 0.6, 1.0), minf(flash.b + 0.6, 1.0))
	var mat := StandardMaterial3D.new()
	mat.albedo_color = hot
	mat.emission_enabled = true
	mat.emission = flash
	mat.emission_energy_multiplier = 2.6
	var targets: Array[Node] = node.find_children("*", "GeometryInstance3D", true, false)
	if node is GeometryInstance3D:
		targets.append(node)
	for g in targets:
		if g is Label3D:
			continue # value badges keep their ink
		(g as GeometryInstance3D).material_override = mat
	var unflash := func() -> void:
		for g in targets:
			if is_instance_valid(g) and (g as GeometryInstance3D).material_override == mat:
				(g as GeometryInstance3D).material_override = null
	get_tree().create_timer(0.16).timeout.connect(unflash)


## Small root-space knockback punch at the hit frame, layered over whatever the
## death clip does with the joints. Untracked tween: never steals the skip.
func _knock_root(defender: Node3D, from_pos: Vector3) -> void:
	if defender == null or not is_instance_valid(defender):
		return
	var home: Vector3 = defender.global_position
	var away: Vector3 = home - from_pos
	away.y = 0.0
	away = away.normalized() if away.length() > 0.001 else Vector3.FORWARD
	var t: Tween = create_tween()
	t.tween_property(defender, "global_position", home + away * 0.2 + Vector3(0, 0.06, 0), 0.08) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	t.tween_property(defender, "global_position", home, 0.24) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BOUNCE)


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
