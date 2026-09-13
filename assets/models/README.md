# Blades & Bishops — Character Model Drop-In Convention

**Engine:** Godot 4.7 stable · **Format:** glTF Binary (`.glb`) · **This directory:** `res://assets/models/`

This is the **drop-in contract** for real 3D character models. If you export a `.glb` that
satisfies everything below and name it correctly, `Piece3D` (`src/board3d/piece_3d.gd`) picks it
up **automatically** — no code change, no scene edit. Until a matching file exists, the piece falls
back to its procedural primitive combatant. Drop one file in and that one piece becomes a real
character; drop all twelve and the whole army is real.

Read this together with `docs/CHARACTER_ART_BRIEF.md` (per-piece character direction, animation
clip lists, sourcing plan) and `docs/ASSET_PIPELINE.md` (project-wide pipeline).

---

## 1. File naming — 12 files, exact

```
res://assets/models/{color}_{type}.glb
    color ∈ { white, black }
    type  ∈ { pawn, knight, bishop, rook, queen, king }
```

All twelve, lowercase, underscore-separated, no spaces:

```
white_pawn.glb    black_pawn.glb
white_knight.glb  black_knight.glb
white_bishop.glb  black_bishop.glb
white_rook.glb    black_rook.glb
white_queen.glb   black_queen.glb
white_king.glb    black_king.glb
```

The loader maps engine enums to these strings:

- `ChessTypes.PieceColor.WHITE (0) → "white"`, `BLACK (1) → "black"`.
- `ChessTypes.Piece.PAWN → "pawn"`, `KNIGHT → "knight"`, `BISHOP → "bishop"`,
  `ROOK → "rook"`, `QUEEN → "queen"`, `KING → "king"`.

Any filename typo means the file is silently ignored and the primitive placeholder is used instead.
Colour is **not** a material swap for real characters — ship a distinct `white_*` and `black_*`
model each (they may share geometry re-exported with the two team materials baked in; see §5).

---

## 2. Required scene structure

Each imported `.glb` is a `PackedScene`. Its **root must be a `Node3D`** containing:

- the mesh(es) — one or more `MeshInstance3D` (skinned via a `Skeleton3D` if rigged), and
- an **`AnimationPlayer` named exactly `anim`** holding the fight clips (§6 + brief).

```
{color}_{type}.glb  (PackedScene)
└── Node3D                (root — origin at base centre, on y=0)
    ├── Skeleton3D        (if rigged)
    │   └── MeshInstance3D(s)
    └── AnimationPlayer "anim"   ← MUST be named "anim"; holds all clips
```

- **Root type:** `Node3D` (not `Node`, not the mesh itself). Godot's glTF importer yields a
  `Node3D` root by default — keep it.
- **AnimationPlayer name:** literally `anim`. `BattleAnimator` and `Piece3D` look it up by this name.
  If the exporter emits `AnimationPlayer` or a track-name-derived name, rename it in the import dock
  (or in Blender before export).
- **Single `AnimationPlayer`.** Multiple players and blend-shape animation don't survive the glTF
  round-trip cleanly — keep one player, one skeleton.

---

## 3. Scale & target heights

1 board tile = **1.0 world unit** (`Board3D.TILE = 1.0`). Author at real board scale so **no
per-piece scaling happens in-engine**. A piece must fit within **~0.9 units wide** (stay clear of
tile edges) and stand within the height band below.

| Piece  | Target height (units) | Max height | Footprint (max width) |
|--------|----------------------:|-----------:|----------------------:|
| Pawn   |                  1.00 |       1.10 |                  0.80 |
| Bishop |                  1.20 |       1.30 |                  0.80 |
| Rook   |                  1.10 |       1.25 |                  0.85 |
| Knight |                  1.15 |       1.30 |                  0.85 |
| Queen  |                  1.30 |       1.40 |                  0.85 |
| King   |                  1.35 |       1.45 |                  0.85 |

Keep pawns clearly shortest and king/queen tallest — the height ladder is the primary read on a phone.

---

## 4. Origin & orientation

- **Origin at the base centre**, resting on `y = 0`. The whole model sits in `+y`; nothing dips
  below `y = 0`. The integrator positions the piece by its parent transform at the tile centre — a
  mis-placed origin makes the character float or sink or stand off-centre.
- **Facing:** neutral pose faces roughly **+Z**, toward the near (White) side / down-board. Since
  `board_to_world` maps increasing rank to **-Z**, +Z already faces White's home: BLACK ships
  correct as authored and the integrator rotates **WHITE** ~180° (`Piece3D._face_enemy`). Author
  one pose; do not pre-rotate per colour. "-ish" is fine; combat clips reorient as needed.
- **Apply all transforms before export** (Blender: Ctrl+A → All Transforms) so scale is 1,1,1 and
  rotation is zeroed at the root.
- **No root motion.** Clips animate in place; the board moves the piece's parent transform. Do not
  bake travel translation into `move` — see the import note in §8.

---

## 5. Materials — PBR-lite, mobile budget

Self-contained PBR (textures embedded in the `.glb`). **1–2 materials per piece** (mobile budget).
Use Principled BSDF in Blender; the glTF exporter maps base color / metallic / roughness / normal /
emission cleanly.

- **White = warm ivory:** albedo ≈ `(0.90, 0.87, 0.80)`, metallic ≈ `0.1`, roughness ≈ `0.45`,
  subtle rim / clearcoat sheen.
- **Black = polished obsidian:** albedo ≈ `(0.10, 0.10, 0.13)`, metallic ≈ `0.25`, roughness ≈ `0.35`.

Texture budget: a **512²–1024² albedo** per character is ample at phone size; add a normal only on
hero pieces (king/queen) if engraving detail is wanted — bake it, don't hand-author. Reserve
emissive for the **select** state pop. Compress as **ASTC** (primary, modern iOS + most Android)
with **ETC2** fallback (older Android/GLES) — set VRAM-compressed on import.

---

## 6. Poly budget (32 on board, 60 fps mobile)

Steady-state target: full board (32 pieces) at **60 fps on mid-range phones**. Per-piece triangle
budgets (LOD0):

| Piece  | Target tris | Hard cap |
|--------|------------:|---------:|
| Pawn   |     700–1,200 |   1,600 |
| Bishop |   1,200–2,000 |   2,500 |
| Rook   |   1,200–2,000 |   2,500 |
| Knight |   2,000–3,500 |   4,000 |
| Queen  |   2,500–4,000 |   4,500 |
| King   |   2,500–4,000 |   4,500 |

Full-board worst case ≈ **~65–75k tris** for characters, inside the project's **≤120k tri
full-scene budget** (board + VFX + UI headroom). Enable Godot's **automatic mesh LOD** on import
(`Mesh > Generate LODs`) for knight/queen/king; pawns/bishops/rooks are cheap enough to skip.

---

## 7. Animation clips (must live in `AnimationPlayer` "anim")

`BattleAnimator` (`src/board3d/battle_animator.gd`) plays these **by exact name**. Ship the shared
six on every piece plus the piece's attack/death clips. Missing clips fall back to the tween
placeholder, so a partially-animated model still works.

**Shared (all 12):** `idle` (loop), `select` (loop), `move`, `hit`, `death`, `victory`.

**Attack / death, per attacker type:**

| Piece  | Attacker clip   | Defender death clip it inflicts |
|--------|-----------------|---------------------------------|
| Pawn   | `attack_jab`    | `die`                           |
| Knight | `attack_charge` | `die` (`die_squash` vs pawn)    |
| Bishop | `cast_bolt`     | `die_burn`                      |
| Rook   | `attack_slam`   | `die_squash`                    |
| Queen  | `cast_vortex`   | `die_dissolve`                  |
| King   | `attack_duel`   | `die`                           |

Every piece should **also carry the generic defender death `die`**, plus any special death it can
suffer (`die_burn`, `die_squash`, `die_dissolve`) so it dies correctly to a bishop/rook/queen.
Set loop mode in the import dock: `idle`/`select` = Loop, everything else = None.

---

## 8. Godot 4.7 glTF import notes

- Drop `.glb` into `res://assets/models/`; Godot auto-generates a `.import`. Open **Advanced Import**.
- **Root:** confirm the scene root is a `Node3D` and there is exactly one `AnimationPlayer` renamed
  to **`anim`**. Rename here if the exporter named it otherwise.
- **Meshes:** enable *Compress* (vertex compression) for mobile; enable *Ensure Tangents* only if the
  model ships a normal map. Enable *Generate LODs* on knight/queen/king.
- **Skins/Skeleton:** one `Skeleton3D` per piece; default skin import.
- **Animation:** per-clip loop mode (§7). Confirm no unwanted **root translation** was baked into
  `move` (root motion is not used — clips play in place).
- **Materials:** keep embedded (self-contained PBR). Set textures to **VRAM Compressed** (ASTC + ETC2).
- **Blender export flags:** glTF Binary `.glb`, +Y Up, Apply Modifiers, Punctual Lights OFF, Cameras
  OFF, Animation → all actions / group by NLA track / sample / optimize keyframes.

---

## 9. How the drop-in works (no code change)

`Piece3D._rebuild()` first probes `res://assets/models/{color}_{type}.glb`. If a valid `.glb` exists,
it instances that `PackedScene`, finds the `AnimationPlayer` named `anim`, and plays `idle` — the
piece is now a real character and `BattleAnimator` drives its fight clips. If the file is absent or
malformed, `Piece3D` builds its procedural primitive combatant instead. So the entire art hand-off is:
**export → name correctly → drop here.** That is the whole point of M2.
