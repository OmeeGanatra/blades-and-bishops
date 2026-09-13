# Blades & Bishops — 3D Asset Pipeline

Godot 4.3 stable · iOS + Android · GDScript (static typing) · Project root: `/Users/og/Battle Chess`

Owner: Technical Artist / 3D Pipeline Lead. This is a planning document. No code, scenes, or assets are authored here — only the pipeline, budgets, and MVP plan the rest of the team builds against.

**Scope boundary (shared contract):** the integrator authors `project.godot`, all `.tscn` scenes, the `Game` (GameManager) autoload, and the main UI scene. This pipeline defines what art the integrator's `PieceView` / board scenes will instance, and how animations map to the `Game` signals (`move_made`, `piece_captured`, `turn_changed`, `check`, `game_over`). Piece models are addressed by `ChessTypes.Color` (WHITE=0, BLACK=1) and `ChessTypes.Piece` (PAWN, KNIGHT, BISHOP, ROOK, QUEEN, KING). Board squares are `Vector2i(file, rank)`, file/rank 0..7.

---

## 1. Art direction

### Recommended style: **Stylized low-poly with PBR-lite**

- Chunky, readable silhouettes; slightly exaggerated proportions (big heads/crowns) so pieces read at ~40–60 px tall on a phone.
- **PBR-lite:** albedo + a combined ORM-ish approach, but in practice we use flat-ish roughness/metallic *constants per material* rather than full texture sets. Most pieces need only an albedo (often a tiny gradient/palette texture) + one shared roughness value. This keeps texture memory and draw cost tiny and looks great under a single baked/soft directional light.
- Why not photoreal PBR: costs 3–5× the art time, needs normal maps + full ORM sets per piece, and the detail is invisible at phone size. Why not flat-shaded/faceted only: reads as "programmer art" at premium price point. Stylized low-poly + soft specular hits the premium-but-cheap sweet spot.

Rejected alternatives (kept on file): (a) **Painterly / hand-painted texture** (à la mobile RPGs) — beautiful but expensive per-piece texel work; revisit post-MVP for a premium skin. (b) **Realistic marble/wood chess** — heavy normal/roughness maps, poor silhouette read at phone size.

### Two board + set themes

1. **"Royal Court" (classic fantasy).** Warm ivory vs. deep obsidian sets. Pawns = footsoldiers, knights = mounted horses, bishops = mages, rooks = tower-golems, queen = sorceress, king = crowned monarch. Board: polished stone squares with a subtle beveled gold rim. Broad appeal, easy to commission, strong store thumbnail.
2. **"Clockwork vs. Nature" (stylized asymmetric).** WHITE = brass/clockwork automatons; BLACK = living wood/stone elementals. Same silhouettes, different material identity — lets us reuse one skeleton per piece and swap materials/albedo. Great for a distinctive art hook and future cosmetic monetization (theme packs).

**Palette discipline:** each theme ships as a small master palette (8–16 swatches) sampled by a shared gradient/palette texture, so all 12 piece meshes can share one atlas. Team colour is driven by material/albedo swap, **not** by duplicating geometry.

---

## 2. Piece models — 6 types × 2 colours

We author **6 meshes** (one per piece type). The two colours are **material variants**, not separate meshes — instance the same mesh with a WHITE or BLACK material. This halves modelling/rigging cost.

### Poly budgets (triangles, mobile)

| Piece  | Target tris | Hard cap | Notes |
|--------|------------:|---------:|-------|
| Pawn   |     600–900 |    1,200 | 8 on board per side — keep cheapest |
| Bishop |   1,000–1,500 |  2,000 | |
| Rook   |   1,000–1,500 |  2,000 | crenellations can be normal-mapped or baked-in |
| Knight |   1,500–2,500 |  3,000 | horse = most complex silhouette |
| Queen  |   1,800–2,800 |  3,500 | crown/gown detail |
| King   |   1,800–3,000 |  3,500 | hero piece, most screen time on win |

**Full-board worst case** (start position: 16 pawns, 4 each of knight/bishop/rook, 2 queens+kings' worth):
16×900 + 8×2,500 + 8×1,500 + 8×1,500 + 2×2,800 + 2×3,000 ≈ **14.4k + 40k tris ≈ ~55k tris peak.** Comfortably inside our **≤120k tri full-scene budget** (§6), leaving headroom for board, VFX, and UI.

### Texture / material strategy

- **One shared texture atlas per theme** (albedo, 1024² is plenty; 2048² only if we go hand-painted later). All 6 meshes UV-unwrap into that single atlas → **one material, one draw-call family** for a whole army when combined with instancing.
- Roughness/metallic as **material constants** (or a tiny 2-channel mask if a piece mixes metal + cloth). Optional shared normal map only for hero pieces (king/queen) if we want engraving detail — bake from a hi-poz sculpt, don't hand-author.
- Team colour: two `StandardMaterial3D` (or one `ShaderMaterial` with a `team_color` uniform) instances pointing at the same atlas. Emissive rim/glow reserved for the **select** state.

### Rigging: shared skeleton family, not one universal rig

- **Do not** force all pieces onto one skeleton (a horse and a tower deform nothing alike).
- Use a **small shared bone-naming convention** and a common root/origin so the integrator can treat every piece uniformly: `root` at the mesh base (board-square center, y=0), `Skeleton3D` present on every piece even if it's just `root` + 1–3 bones.
- Practical rigs:
  - **Pawn / Bishop / Rook / Queen / King:** simple 3–8 bone rig (base, mid, head/crown, optional arms). Enough for idle sway, select bob, hit recoil, topple-on-death.
  - **Knight (horse):** proper legged rig (~15–25 bones) so gallop/glide reads.
- All pieces face **+rank (toward the enemy home rank)** in their neutral pose; the integrator rotates 180° for BLACK. Author at real board scale (square ≈ 1.0 unit) so no per-piece scaling in engine.

---

## 3. Animation list (per piece)

Every piece ships these clips. Keep names **identical across all pieces** so the integrator drives them generically from one `AnimationPlayer` API.

| Clip name    | Loop | Trigger (Game signal / state) | Notes |
|--------------|:----:|-------------------------------|-------|
| `idle`       | yes  | resting on board | subtle bremath/sway; cheap |
| `select`     | yes  | player taps piece (pre-`move_made`) | highlight bob + emissive rim |
| `move_glide` | no   | `move_made` (non-capture) | travel pose; integrator lerps position, clip plays in place |
| `attack_a`   | no   | `move_made` where `is_capture` | primary strike |
| `attack_b`   | no   | capture variety / crit | optional; falls back to `attack_a` |
| `get_hit`    | no   | this piece is the `captured_square` target, pre-death | recoil |
| `death`      | no   | `piece_captured` (this piece) | topple / shatter / dissolve; ends off-board |
| `victory`    | no   | `game_over` on winning side; also post-capture flourish | king/queen get the richest version |

**Timing contract:** capture is a two-actor choreography. The attacker plays `attack_a`, the defender plays `get_hit` → `death`, then the board resolves. The integrator's capture sequencer expects each clip's length exposed via `AnimationPlayer.get_animation(name).length`. Keep `attack_a` and `get_hit` roughly co-timed (impact frame near the midpoint) — document the impact frame per piece in a sidecar note if it drifts from 50%.

### Special capture choreographies (battle system)

Blades & Bishops' signature is per-matchup capture animations. We **do not** author N×N unique fights for MVP. Layered plan:

- **Tier 0 (MVP):** generic `attack_a` + `get_hit`/`death`. Every capture works, looks fine.
- **Tier 1 (post-MVP):** per-**attacker** signature attacks (`attack_a` already gives this) + per-**defender** signature deaths. Combinatorially that's 6 attacks × 6 deaths = 36 readable pairings from only 12 clips. This is the sweet spot.
- **Tier 2 (stretch):** a handful of hand-authored "hero" matchups (e.g. knight-vs-king, queen-vs-pawn) as dedicated paired clips, gated behind a lookup table `(attacker_type, defender_type) -> clip_pair`. Additive, never blocks shipping.

En passant note: the captured pawn sits on a different square than the mover's `to` (`captured_square`); the death animation plays at `captured_square`, so death clips must be position-agnostic (play at the piece's own transform, not the destination).

---

## 4. Blender → glTF (.glb) → Godot 4.3 workflow

### Authoring rules (Blender)

- **Units:** 1 Blender unit = 1 Godot unit = 1 board square. Apply all transforms (Ctrl+A → All Transforms) before export. `-Z` forward / `+Y` up in Blender maps to Godot's convention via the glTF exporter's default axis handling — verify orientation once and lock it.
- **Origin:** mesh origin at the base center (piece stands on `y=0`).
- One **Armature** per piece named `Armature`; the exported node becomes `Skeleton3D`. Bone names follow §2 convention.
- All animation clips on **one Action per clip**, pushed to the NLA as separate strips (or use the glTF exporter "Group by NLA Track" so each becomes a named clip in Godot's single `AnimationPlayer`).
- Materials: use **Principled BSDF**; the glTF exporter maps base color, metallic, roughness, normal, emission cleanly. Bake nothing procedural — glTF only carries image textures.

### Export

- Export **glTF Binary (`.glb`)** — single file, embedded textures. One `.glb` per piece: `pawn.glb`, `knight.glb`, `bishop.glb`, `rook.glb`, `queen.glb`, `king.glb`. (Colour is a material swap in-engine, so no `_white`/`_black` files.)
- Enable: Selected Objects, +Y Up, Apply Modifiers, Include → Punctual Lights off, Data → Mesh (UVs, Normals, Tangents if we ship normal maps), Animation (all actions, group by NLA track, sample animations, optimize keyframes).

### Godot import

- Drop `.glb` into `res://assets/pieces/`. Godot auto-generates a `.import`. Use the **Advanced Import** dialog:
  - **Meshes:** enable *Ensure Tangents* only if normal-mapped; enable *Compress* (mesh vertex compression) for mobile.
  - **Skins / Skeleton:** default; verify one `Skeleton3D` per piece.
  - **Animation:** import as a single scene whose root has an `AnimationPlayer` holding all named clips. Set loop mode per clip in the import dock (idle/select = Loop, everything else = None). Trim/rename clips here if the exporter prefixed them.
  - **Materials:** import as **external** `.tres` for the shared atlas so all pieces reference one material resource (dedupe → fewer draw calls, single point to tweak). Extract textures to `res://assets/textures/` and reuse across pieces.
- The integrator instances the imported scene under a `PieceView` node and calls `AnimationPlayer.play("idle")` etc. Because clip names are uniform (§3), one script drives all pieces.
- **glTF → Godot animation caveats:** blend shapes and multiple AnimationPlayers don't survive well; keep **one** AnimationPlayer per piece. Root-motion is *not* used — the integrator moves the piece's parent transform; clips animate in place. Confirm import doesn't bake unwanted root translation into `move_glide`.

### Placeholder primitives (until real art lands)

- Placeholders live in `res://assets/pieces/placeholder/` as **CSG or primitive-mesh scenes** (`.tscn` authored by integrator, but the *primitive spec* is ours):
  - Pawn = short cylinder + sphere; Bishop = cone + sphere tip; Rook = box tower; Knight = box + tilted box (or an "L"); Queen = tall cylinder + spiky crown (torus + cones); King = tall cylinder + cross-topped box.
  - Same base origin, same ~1-unit footprint, same neutral facing as the real assets, so swapping in real `.glb`s is a drop-in.
  - Placeholders expose a **stub AnimationPlayer** with the same 8 clip names (mostly a tiny scale/position tween) so gameplay/capture-sequencer code is exercised before real animations exist.

Directory layout the pipeline owns:
```
res://assets/
  pieces/            pawn.glb knight.glb bishop.glb rook.glb queen.glb king.glb
    placeholder/     primitive stand-ins (same names, same clips)
  textures/          shared atlas(es), palette gradients, optional normals
  materials/         team_white.tres team_black.tres (shared atlas)
  board/             board mesh + square material
```

---

## 5. Sourcing strategy (tradeoffs + rough cost)

| Route | Good for | Bad for | Rough cost | License caveat for a **paid** app |
|-------|----------|---------|-----------|-----------------------------------|
| **Commission a freelance artist** | Cohesive style, exact spec, proper rigs + clips, ownership | Slowest; needs art-direction | ~$150–600 per rigged+animated piece; **~$1.5k–5k** for a full 6-piece set with the §3 clip list | Best case — negotiate **full IP assignment / work-for-hire**. Cleanest for resale. |
| **Kenney** (kenney.nl) | Free base props, prototyping, board tiles | Limited chess-specific rigged pieces; generic look | **Free (CC0)** | CC0 public domain — commercial resale OK, no attribution required. Safest baseline. |
| **Synty** (POLYGON packs) | Fast cohesive stylized armies; consistent style | Recognizable "Synty look"; not chess-shaped out of the box | Packs ~$20–80; **SyntyPass** subscription for the library | Standard EULA: use **in** your game OK, but **no reselling assets as assets** and custom/agency/resale uses need Synty's custom licence. Fine for shipping inside our app; confirm the specific EULA before launch. |
| **Sketchfab / Fab** | One-off specific models, quick fills | Wildly mixed licenses & quality; Sketchfab store moved to Epic's **Fab** | $0–50 per model | **Per-model license — check every one.** Many are CC-BY (attribution) or non-commercial (unusable). Only ship models explicitly cleared for commercial use; keep a license receipt log. |
| **AI-assisted 3D** (Meshy, Tripo, Rodin, Luma) | Rapid concepting, base meshes, placeholder-plus, single hero props | Topology/rigging often messy; needs cleanup/retopo; animation still manual | Meshy Pro ~$20/mo; Tripo Pro ~$12/mo (annual); Rodin per-download credits | **Free tiers are typically NON-commercial.** You must be on a **paid/commercial tier** to ship output in a paid app. Even then, do a retopo pass and confirm the plan's commercial-use clause in writing before launch. |

**Recommended blend:** Kenney/primitives for MVP placeholders → **commission one artist** for the canonical 6-piece "Royal Court" set (owned IP, our exact clip list) → use **AI tools (paid tier) for concepting + base sculpts** to speed the artist and for future cosmetic theme variants → Sketchfab/Fab only for incidental props with cleared licenses. Keep a `LICENSES.md` logging source, license, tier, and receipt for every third-party asset — required diligence for a paid commercial store listing.

---

## 6. Mobile performance

**Target:** full board (32 pieces) at **60 fps on mid-range phones** (~2020-era: Snapdragon 730 / A12 class). Budgets below are steady-state on-device.

- **Triangle budget:** peak scene **≤120k tris** (pieces ~55k per §2 + board + UI + VFX headroom). This is conservative for the target class.
- **Draw calls:** the enemy of mobile perf. Mitigations:
  - **One shared atlas + one material per team** → pieces batch. Aim for **< 60–80 draw calls** for the whole board scene.
  - Use `MultiMeshInstance3D` for the 16 pawns per board isn't trivial (they animate independently), so instead rely on **material sharing + Godot 4 automatic batching**; static board squares can be a **single merged mesh** (or MultiMesh) — one draw call for all 64 tiles.
  - Merge board frame/rim into the board mesh.
- **LODs:** pieces are small on screen; author **2 LODs** for the heavier pieces (knight/queen/king) — LOD0 full, LOD1 ~40% tris for when zoomed out / many on screen. Godot 4.3 supports automatic mesh LOD (set `Mesh > Generate LODs` on import); enable it and cap with the import LOD settings rather than hand-authoring unless a piece needs art control. Pawns/bishops/rooks are cheap enough to skip LODs.
- **Texture compression:** ship **ASTC** (Godot 4.3 default for mobile on capable GPUs; best quality/size, universal on modern iOS + most Android) with **ETC2** fallback for older Android/GLES. Set in Project Settings → import as **VRAM Compressed**. 1024² albedo atlas compressed is tiny (~hundreds of KB per theme).
- **Lighting / baking:** **bake the environment.** One soft **baked directional light** + baked ambient (LightmapGI on the static board, or a simpler baked/constant ambient) — pieces use the baked environment + a cheap real-time key for the select/attack emissive pops. **No real-time shadows from every piece** (expensive on mobile); use a **baked or blob/decal shadow** under each piece (a simple dark radial decal) — cheap and reads well. Reserve one dynamic light only for VFX flashes on capture.
- **Post / MSAA:** MSAA 2× at most; prefer FXAA or none on low-end. Disable heavy post (SSAO, SSR) on mobile — invisible at this scale, costly.
- **Overdraw:** keep death/VFX particles modest; dissolve shaders are cheaper than large alpha-blended smoke.

---

## 7. MVP art plan (shippable v1)

**Goal:** a polished, shippable first version with the *smallest* real-art footprint. Everything gameplay-critical works; visual richness is layered in after.

**Character direction chosen: "Royal Court" combatants.** Ivory (White) vs. obsidian (Black) armies of
actual *characters* — footsoldier pawn, mounted knight, robed wizard bishop, stone-golem rook,
sorceress queen, armoured king. Per-character design, height ladder, silhouette notes, poly/texture
budgets, and the exact per-piece animation clip list live in **`docs/CHARACTER_ART_BRIEF.md`** (the
production-ready brief for an artist or an AI-3D tool). This supersedes the earlier "6 abstract meshes
+ material-swap colour" plan for the shipping look: real characters ship as **12 files**
(`white_*`/`black_*`), because a footsoldier and a robed wizard are distinct silhouettes, not a
recolour. (Material-swap remains the fallback strategy for cheap cosmetic variants and the abstract
placeholder art.)

**Interim art shipping now — procedural combatant placeholders.** `src/board3d/piece_3d.gd` builds a
distinct, readable primitive combatant for every piece type from CSG/primitive meshes with the correct
ivory/obsidian materials, origin, scale, and ~1-unit footprint. Paired with `BattleAnimator`'s
tween-based "clash" (`src/board3d/battle_animator.gd`), **every move and every capture already reads
and plays** with zero art dependency — the full turn + capture pipeline is testable today and the
interim build is presentable.

**Drop-in pipeline now in place.** Real character models slot in with **no code change**: export a
`.glb` per `assets/models/README.md`, name it `res://assets/models/{color}_{type}.glb`, and `Piece3D`
picks it up automatically (falls back to the procedural placeholder when a file is absent). See
`assets/models/README.md` for the full drop-in contract (naming, `Node3D` root + `AnimationPlayer`
named `anim`, scale/origin/facing, materials, poly/texture budgets, Godot 4.7 import notes).

**Must-have for v1:**
- **12 real character models** ("Royal Court") dropped into `res://assets/models/` per the brief +
  README, replacing the procedural placeholders one file at a time.
- **Board mesh** (64 tiles merged + rim) with one square material.
- **Core animation clips per piece:** the shared `idle`, `select`, `move`, `hit`, `death`, `victory`
  plus each piece's attack/death clips (see `docs/CHARACTER_ART_BRIEF.md`), driven by name from the
  `AnimationPlayer` named `anim`. These satisfy the `BattleAnimator` descriptors and the Game signals.
- **Blob/decal shadow** under pieces; one baked directional light.
- ASTC + ETC2 compression configured; automatic LODs on knight/queen/king.

**Can be placeholder / deferred past v1:**
- Procedural combatant placeholders themselves remain shippable if a given real model slips — the
  build never blocks on art.
- `victory` flourishes → start simple (king raise-sword); enrich later.
- Tier 1/2 **special capture choreographies** → ship the per-attacker/per-defender clips first (§3);
  the exact `(attacker,defender)` matchup table is populated over time.
- **Second theme** ("Clockwork vs. Nature") → post-launch cosmetic pack (monetization).
- Hand-painted / normal-mapped hero detail → later premium skin.
- Full LOD set on cheap pieces → not needed.

**Order of operations:** (1) **done** — procedural combatant placeholders + tween clash in-engine so
the capture sequencer and Game-signal wiring are testable today; (2) **done** — drop-in pipeline
(`assets/models/README.md` + `Piece3D` auto-load) so real `.glb`s slot in with no code change;
(3) drop in the 12 real character `.glb`s as they arrive, one at a time — drop-in compatible by the
origin/scale/clip-name contract; (4) real clips supersede the tween placeholder per piece; (5) add
VFX + richer `victory`; (6) special-capture matchup table + second theme.

---

## Manifest

- **File written:** `/Users/og/Battle Chess/docs/ASSET_PIPELINE.md`
- **Recommended style:** stylized low-poly + PBR-lite; two themes ("Royal Court", "Clockwork vs. Nature").
- **Models:** 6 meshes (colour = material swap), per-piece rigs on a shared naming convention; poly budgets ~600–3,000 tris/piece, full board ~55k / scene cap ≤120k tris.
- **Animations:** 8 uniform clips per piece (`idle`, `select`, `move_glide`, `attack_a`, `attack_b`, `get_hit`, `death`, `victory`); tiered special-capture plan (generic → per-attacker/defender → hero pairs).
- **Pipeline:** Blender → single-`AnimationPlayer` `.glb` per piece → Godot 4.3 Advanced Import (shared external material, per-clip loop mode, mesh compression, auto-LOD); primitive/CSG placeholders with matching clip names until real art lands.
- **Sourcing:** commission for owned canonical set + Kenney (CC0) for placeholders + paid-tier AI (Meshy/Tripo/Rodin) for concepting/variants + Sketchfab/Fab per-model-cleared only; maintain `LICENSES.md`.
- **Perf:** ≤120k tris, <~80 draw calls, ASTC (+ETC2 fallback), baked directional light + blob-decal shadows, auto-LOD on heavy pieces; 60 fps mid-range target.
- **MVP:** "Royal Court" characters (12 real models via the drop-in pipeline) + board + core clips + one theme; procedural combatant placeholders ship as interim (nothing blocks on art); defer richer `victory`, special-capture matchup table, and second theme.

**Character art & drop-in:** shipping direction and the production-ready per-piece brief live in `docs/CHARACTER_ART_BRIEF.md`; the exact model drop-in convention (naming `res://assets/models/{color}_{type}.glb`, `Node3D` root + `AnimationPlayer` named `anim`, scale/origin/facing, materials, poly/texture budgets, Godot 4.7 import) lives in `assets/models/README.md`. Real models slot in with **no code change** (`Piece3D` auto-loads them, falling back to procedural placeholders).

**Contract dependencies:** relies on `ChessTypes` enums for indexing colour/type; animation triggers align to `Game` signals (`move_made`, `piece_captured`, `check`, `game_over`); does not author `project.godot`, `.tscn`, `GameManager`, or main UI (integrator-owned).

**Sources:** [Meshy pricing](https://www.meshy.ai/pricing) · [AI 3D generators 2026 comparison](https://medium.com/ideas-with-wings/best-ai-3d-model-generators-in-2026-tripo-ai-vs-meshy-rodin-kaedim-and-more-7eea7b05eb11) · [AI 3D pricing guide 2026](https://www.3daistudio.com/3d-generator-ai-comparison-alternatives-guide/how-much-does-ai-3d-model-generation-cost) · [Synty one-time licence & EULA](https://syntystore.com/pages/one-time-purchase-licence) · [Synty custom licensing](https://www.syntystudios.com/licencing-plans) · [Kenney support/licensing](https://kenney.nl/support) · [Game asset licenses explained](https://app.cinevva.com/guides/game-asset-licenses.html)
