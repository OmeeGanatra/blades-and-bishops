# Blades & Bishops — Capture "Battle" Animation System

The soul of Blades & Bishops: a capture is never a silent disappearance. The
attacking piece walks up, a short choreographed duel plays out, the loser is
destroyed, and the winner claims the square. This document specifies the design
of that system, its timing/state machine, its Godot mapping, and the
data-driven registry that lets new matchups be added without touching core code.

Everything here is **original** — we evoke the spirit of the 1988 Interplay gags
(the rock-golem Rook, the comically clobbered Pawn, the Knight's cavalry charge)
without reusing any of their assets, models, or exact choreography.

---

## 1. Matchup Matrix Concept

A *matchup* is the pair `(attacker_type, defender_type)`. Each pair maps to a
signature choreography. The registry is keyed by that pair, with graceful
fallback to attacker-only "signature" animations and finally a generic clash, so
we never need all 36 pairs authored up front.

Resolution order for a capture `(A, D)`:

1. Exact pair `[A, D]` if registered.
2. Attacker signature `[A, ANY]` — the attacker's default "how I kill things".
3. Global default — the placeholder clash (always present).

### 1.1 Signature by attacker (the "how I kill" identity)

| Attacker | Signature identity | 1-2 line description |
|----------|--------------------|----------------------|
| Pawn     | Scrappy underdog   | Lunges with a short spear/dagger; a desperate, close, graceless jab. Against big pieces it's a heroic-but-doomed poke that occasionally lands. |
| Knight   | Cavalry charge     | Rears the horse, gallops in an arc, and delivers a single sweeping lance/sword slash on the pass. Fast, kinetic, always the crowd-pleaser. |
| Bishop   | Arcane zapper      | Plants staff, channels, and fires a lancing bolt of light. No physical contact — the defender is blasted apart at range. |
| Rook     | Stone golem        | The tower cracks open into a lumbering rock golem, strides over, and body-slams / stomps the defender flat, then re-forms as a tower on the square. |
| Queen    | Spellcaster        | Raises arms, weaves a spell; a vortex/rune circle engulfs the defender who is disintegrated. Regal, unhurried, overwhelming. |
| King     | Reluctant duelist   | Draws sword for a brief, dignified duel — a couple of parries then a decisive thrust. Slower, weightier, "the boss fights personally." |

### 1.2 Full matrix (attacker rows × notable defenders)

Cells describe the *signature* choreography for that pair. "—" means no bespoke
pair; it falls back to the attacker signature above. Notable defenders chosen to
show off gags; unlisted defenders use the attacker signature.

| Attacker \ Defender | Pawn | Knight | Bishop | Rook | Queen | King |
|---------------------|------|--------|--------|------|-------|------|
| **Pawn**   | Two pawns scuffle; shoves and a final jab. | Pawn ducks the lance, trips the horse, stabs the fallen rider (giant-killer gag). | Pawn rushes the caster before the spell lands. | Pawn hammers the golem's ankle; golem topples with a comic dust-cloud. | Pawn's doomed charge; a heroic poke that somehow connects. | Peasant vs. sovereign; a scrappy upset thrust. |
| **Knight** | Charge tramples the pawn (classic clobber). | Jousting pass; lances lock, one rider unhorsed. | Gallops through the spell, slashes the Bishop mid-cast. | Charge glances off the golem; second pass finds the seam and shatters it. | Charge disrupts the Queen's cast; slash before the vortex forms. | Mounted vs. king; a single decisive cavalry strike. |
| **Bishop** | Bolt vaporizes the pawn instantly (overkill gag). | Bolt punches the knight off the horse. | Wizard's duel: two beams collide, attacker overloads defender. | Sustained beam cracks and crumbles the golem. | Counter-spell exchange; attacker's bolt breaks through. | Beam staggers the king; a second lances through the guard. |
| **Rook**   | Golem stomps the pawn flat (puff of dust). | Golem swats the horse and rider aside. | Golem shrugs off the spell, body-slams the Bishop. | Two golems grapple; attacker slams defender into rubble. | Golem endures the vortex, crushes the Queen. | Golem duels the king; overhead smash. |
| **Queen**  | Rune circle erases the pawn. | Vortex snatches the knight off the horse. | Spell overwhelms the caster's shield. | Vortex tears the golem apart stone by stone. | Rival queens' spell-storm; attacker's magic prevails. | Spell engulfs the king; regicide by sorcery. |
| **King**   | Brief duel; the pawn is dispatched with a flick. | King parries the lance, ripostes. | King closes distance and cuts through the cast. | King's blessed blade chips the golem apart. | Royal duel of blades and magic. | Two kings clash — the defining, slowest, most cinematic duel. |

Special (non-standard captures):

- **En passant**: attacker (Pawn) moves diagonally to an *empty* square while the
  captured Pawn sits on the square behind. The animator must target the
  `captured_square` (the defender's actual node), not the destination, so the
  pawn "cuts down the runner" beside it before sliding onto the empty square.
- **Promotion capture**: run the capture as the *pre-promotion* type (Pawn), then
  the integrator swaps the mesh. The animator finishing before the swap keeps the
  seam clean.

---

## 2. Animation State Machine & Timing

A capture temporarily seizes control of the board so no other piece moves. The
orchestrator drives a linear sequence with clearly named phases.

```
IDLE ──capture requested──▶ FREEZE_BOARD
FREEZE_BOARD ──▶ APPROACH   (attacker moves adjacent to defender)
APPROACH     ──▶ WINDUP     (camera settles, brief anticipation beat)
WINDUP       ──▶ CLASH      (the signature fight plays; hits register)
CLASH        ──▶ DEFEAT     (defender death anim: shake/flash/dissolve)
DEFEAT       ──▶ CLEANUP    (emit capture_finished → integrator frees defender)
CLEANUP      ──▶ SETTLE     (attacker snaps to the target square, faces forward)
SETTLE       ──▶ RESUME     (unfreeze; hand control back)
RESUME       ──▶ IDLE
```

### 2.1 Phase timing (baseline, before `speed_scale`)

| Phase        | Baseline sec | Notes |
|--------------|--------------|-------|
| APPROACH     | 0.45         | Ease-out slide to a stand-off offset ~0.7 square from defender. |
| WINDUP       | 0.20         | Anticipation; camera framing lands here. |
| CLASH        | 0.60         | The bespoke fight. Placeholder = lunge + impact. |
| DEFEAT       | 0.40         | Shake + flash + scale-to-zero (dissolve later). |
| CLEANUP      | 0.05         | One frame beat; defender freed. |
| SETTLE       | 0.25         | Attacker slides onto the exact square center. |
| **Total**    | **~1.95s**   | At `speed_scale = 1.0`. |

All durations are divided by `speed_scale`. `speed_scale = 2.0` → ~1s fights.

### 2.2 Speed / skip settings (player-facing)

- `speed_scale: float` — 0.5 (cinematic) … 1.0 (normal) … 3.0 (fast). Multiplies
  playback rate; every tween duration is divided by it.
- `instant: bool` — skip mode. No tweening: attacker teleports to the square,
  `capture_finished` is emitted immediately (one deferred frame so callers can
  `await`). Ideal for blitz / AI-vs-AI / "just play chess" mode.
- `skip_current()` — lets a player press a key mid-fight to fast-forward the
  *current* capture only: kills active tweens and jumps to CLEANUP→SETTLE.

Recommended presets exposed by the integrator's settings UI:
"Cinematic" (0.6), "Normal" (1.0), "Quick" (2.0), "Instant" (`instant = true`).

### 2.3 Camera framing notes (integrator-owned, animator-signaled)

The animator does **not** own the camera, but emits hooks the integrator can use:

- On WINDUP begin: suggested framing = midpoint of attacker/defender, tightened
  ~30%, so the duel fills frame. A signal `battle_focus(midpoint: Vector3)` can be
  wired later (left as a TODO seam).
- On RESUME: release back to the default board camera.
- Shake: a small positional camera shake on CLASH impact is recommended (integrator
  applies it on the impact beat; the animator exposes the impact timing).

---

## 3. Godot 4.3 Mapping

### 3.1 Node & responsibility split

- **Per-piece `Node3D`** (authored in scenes by the integrator): the piece root.
  Optionally holds an **`AnimationPlayer`** child named `"anim"` with clips like
  `attack_slash`, `cast`, `die`, `idle`. When present and a clip exists for the
  matchup, the animator plays it; otherwise it falls back to the tween placeholder.
- **`BattleAnimator` (this module, `Node`)**: the central orchestrator. Owns no
  pieces; it is handed attacker/defender nodes per capture. Runs the state machine,
  drives tweens / triggers AnimationPlayers, and emits `capture_finished`.
- **Integrator/GameManager**: decides *when* a capture happens (from
  `piece_captured`), calls `await animator.play_capture(...)`, frees the defender
  when `capture_finished` fires, and only then advances the turn.

### 3.2 Sequencing with `await`

`play_capture(...)` is a coroutine. Internally each phase creates a `Tween` and
does `await tween.finished`, or (for AnimationPlayer clips)
`await anim.animation_finished`. Callers write:

```gdscript
await battle_animator.play_capture(attacker, defender, atk_type, def_type)
# defender already signaled via capture_finished; now advance turn
```

### 3.3 Graceful degradation (no art yet)

Before any 3D models/clips exist, every matchup resolves to the **placeholder
clash**, driven purely by `Tween` on whatever `Node3D` exists (even a `MeshInstance3D`
cube): attacker lunges toward the defender, defender shakes + flashes (albedo /
modulate) + scales to zero, brief pause, `capture_finished`. This makes the whole
turn pipeline testable long before art lands.

Detection of "real art available" is per-piece: the animator checks for an
`AnimationPlayer` and the named clip; missing → placeholder. This means art can be
added one piece at a time with no code changes.

---

## 4. Data-Driven Registry Design

The registry maps a matchup to an **animation descriptor** — a small dictionary
describing *what* to play, not *how* (the "how" lives in the animator's phase
handlers). Adding a matchup = adding a row; no core edits.

Descriptor fields (all optional; sensible defaults applied):

| Field | Type | Meaning |
|-------|------|---------|
| `id` | String | Human label for debugging/logging. |
| `attacker_clip` | String | AnimationPlayer clip on the attacker (e.g. `"attack_lance"`). Empty → placeholder lunge. |
| `defender_clip` | String | Clip on the defender for its death (e.g. `"die_shatter"`). Empty → placeholder dissolve. |
| `approach` | String | `"walk"` (adjacent stand-off) or `"none"` (ranged: Bishop/Queen stay put). |
| `impact_at` | float | 0..1 point within CLASH where the hit lands (drives defender death start & camera shake). |
| `windup` / `clash` / `defeat` | float | Per-matchup phase-duration overrides (seconds, pre-`speed_scale`). |
| `flash_color` | Color | Placeholder hit-flash tint. |

Registration API (see `battle_animator.gd`):

```gdscript
animator.register_matchup(ChessTypes.Piece.KNIGHT, ChessTypes.Piece.PAWN, {
    "id": "knight_tramples_pawn",
    "attacker_clip": "attack_charge",
    "defender_clip": "die_squash",
    "approach": "walk",
    "impact_at": 0.6,
})

# Attacker-wide signature (any defender):
animator.register_signature(ChessTypes.Piece.BISHOP, {
    "id": "bishop_zap",
    "attacker_clip": "cast_bolt",
    "approach": "none",       # ranged; no walk-up
    "impact_at": 0.5,
})
```

Lookup precedence (implemented in `_resolve_descriptor`): exact pair →
attacker signature → global default. A designer can therefore ship the default,
then layer in signatures, then hand-tune marquee pairs (Knight-vs-Pawn,
King-vs-King) — each layer strictly optional.

### 4.1 Future: external data file

The registry can be populated from a `.tres`/JSON table at startup so
non-programmers tune matchups. Left as a TODO seam (`load_registry_from_data`) —
the in-code `register_*` calls are the stable API it would feed.

---

## 5. Integration Checklist (for the integrator)

1. Add `BattleAnimator` as a child node (or autoload helper) with access to piece nodes.
2. On `piece_captured`, resolve attacker node (mover) and defender node (piece at
   `captured_square`), then `await animator.play_capture(...)`.
3. Connect `capture_finished(defender)` → `defender.queue_free()`.
4. Advance turn only after the await returns.
5. Wire `speed_scale` / `instant` to the settings UI; bind a key to `skip_current()`.
6. As art lands, drop an `AnimationPlayer` named `"anim"` on pieces and
   `register_matchup(...)` the clips — no changes to core turn code.
