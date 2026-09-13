# Blades & Bishops — 3D Character Artist Work Order

**Commission-ready spec** to hand a freelance 3D character artist. Engine: **Godot 4.7 stable**.
Deliverable: **12 rigged, animated `.glb` character models** that drop into `res://assets/models/`
and animate in-engine with no code change.

**Source of truth for the artist:** `docs/CHARACTER_ART_BRIEF.md` (character direction) and
`assets/models/README.md` (the technical drop-in contract). This work order summarizes and must not
contradict them — where any conflict exists, those two files win.

---

## 1. Scope

Theme **"Royal Court":** a warm **ivory** army (White) vs. a polished **obsidian** army (Black).
**Same silhouette per piece type**; only material identity (and optional small crest) differs by colour.

**Two acceptable delivery scopes — quote both:**

- **Scope A — 6 heroes + white/black material variants (recommended, cheaper).** Sculpt, retopo, rig,
  and animate **6 hero characters** (pawn, knight, bishop, rook, queen, king) **once**; deliver two
  colour variants each = **12 `.glb`** sharing geometry with ivory vs. obsidian materials baked in.
- **Scope B — 12 fully bespoke.** As above but each colour is its own sculpt/detail pass (crest,
  ornament). Higher cost; reserve for making the two armies visually distinct.

Either way the final deliverable is **12 named `.glb` files**.

---

## 2. Deliverable spec (exact — from README + brief)

| Item | Requirement |
|------|-------------|
| **Format** | glTF Binary `.glb`, self-contained (textures embedded) |
| **Files** | `{color}_{type}.glb`, `color ∈ {white,black}`, `type ∈ {pawn,knight,bishop,rook,queen,king}` — 12 total, lowercase, underscore, no spaces |
| **Root** | Scene root is a **`Node3D`** (not Node, not the mesh) |
| **Anim player** | Exactly **one `AnimationPlayer` named `anim`** holding all clips; single `Skeleton3D` |
| **Scale** | 1 board tile = **1.0 world unit**; author at real scale (no in-engine scaling) |
| **Origin** | Base centre, resting on **`y = 0`**; nothing below y=0; model sits in +y |
| **Facing** | Neutral pose faces **+Z** (down-board / toward White); transforms applied (scale 1,1,1, rot 0) |
| **Root motion** | **None** — animate in place; engine moves the parent transform |
| **Materials** | PBR-lite, **1–2 materials/piece**, Principled BSDF; embedded textures |
| **Ivory (white)** | albedo `(0.90,0.87,0.80)`, metallic ~0.1, roughness ~0.45, subtle rim |
| **Obsidian (black)** | albedo `(0.10,0.10,0.13)`, metallic ~0.25, roughness ~0.35 |
| **Textures** | 512²–1024² albedo; normal only on king/queen (baked) if wanted; emissive reserved for `select` |
| **LODs** | Enable-able mesh LODs for knight/queen/king (Godot auto-LOD on import) |
| **Export flags** | +Y Up, Apply Modifiers, Lights OFF, Cameras OFF, animations sampled + keyframe-optimized |

### 2a. Per-piece height, footprint, poly budget

| Piece  | Character | Height (max) | Footprint | Tris (cap) |
|--------|-----------|-------------:|----------:|-----------:|
| Pawn   | footsoldier: helm, tabard, round shield, short sword/spear | 1.00 (1.10) | ≤0.80 | 700–1,200 (1,600) |
| Knight | mounted rider on barded warhorse; bold horse-head silhouette | 1.15 (1.30) | ≤0.85 | 2,000–3,500 (4,000) |
| Bishop | robed wizard: pointed mitre hat, staff/spellbook | 1.20 (1.30) | ≤0.80 | 1,200–2,000 (2,500) |
| Rook   | walking stone-golem tower, crenellated crown, glowing seams | 1.10 (1.25) | ≤0.85 | 1,200–2,000 (2,500) |
| Queen  | regal sorceress: tall crown, sweeping gown, arcane energy | 1.30 (1.40) | ≤0.85 | 2,500–4,000 (4,500) |
| King   | armoured warrior-king: great crown, cape, longsword + shield | 1.35 (1.45) | ≤0.85 | 2,500–4,000 (4,500) |

Height ladder is load-bearing: **pawn shortest → king/queen tallest**. Full-board target 32 pieces at
60 fps on mid-range phones (~65–75k tris characters, inside ≤120k full-scene budget).

---

## 3. Animation clip list (exact names — the contract)

`BattleAnimator` plays clips **by exact name** from the `AnimationPlayer` named `anim`. Misnamed =
ignored → tween placeholder. Loop `idle` and `select`; all others play once.

**Shared — every piece (12/12):**

| Clip | Loop | Trigger |
|------|:----:|---------|
| `idle` | yes | resting (subtle breath/sway) |
| `select` | yes | tapped (bob + emissive rim) |
| `move` | no | non-capture move (in place, no root motion) |
| `hit` | no | struck, pre-death recoil |
| `death` | no | generic defeat fallback |
| `victory` | no | win / post-capture flourish (king/queen richest) |

**Attack clip — one per piece:**

| Piece | Attack clip | Approach |
|-------|-------------|----------|
| Pawn | `attack_jab` | walk (melee) |
| Knight | `attack_charge` | walk (melee) |
| Bishop | `cast_bolt` | none (ranged) |
| Rook | `attack_slam` | walk (melee) |
| Queen | `cast_vortex` | none (ranged) |
| King | `attack_duel` | walk (melee) |

**Death clips — ship all four on every piece where practical; always include `die`:**

| Clip | Inflicted by | Feel |
|------|--------------|------|
| `die` | pawn, knight, king (generic) | topple / collapse |
| `die_burn` | bishop (`cast_bolt`) | scorched / incinerate |
| `die_squash` | rook (`attack_slam`), knight-vs-pawn | crushed / flattened |
| `die_dissolve` | queen (`cast_vortex`) | dissolve / disintegrate |

If time-boxed: ship `die` universally first; special deaths degrade gracefully to `die`.

**Rig expectations:** one `Skeleton3D` per piece from a single Blender Armature. pawn/bishop/rook/queen/king
= **4–8 bones**; **knight = legged horse rig ~15–25 bones**. No universal rig, no root motion.

---

## 4. Milestones & acceptance

| # | Milestone | Deliverable | Sign-off |
|---|-----------|-------------|----------|
| M1 | **Blockout** | 6 grey-box silhouettes at target heights, on-scale | Silhouettes read by type at ~50px; height ladder correct |
| M2 | **Hero models** | 6 sculpted + retopo'd meshes within poly budget, UV'd, textured (ivory + obsidian) | On-budget tris; materials match ivory/obsidian spec |
| M3 | **Rig** | 6 rigged skeletons, weight-painted | Clean deformation; horse gallop-capable; bone counts sane |
| M4 | **Animation** | Full named clip set per piece (shared 6 + attack + deaths) | All clips present, exact names, correct loop flags, no root motion |
| M5 | **Export & QA** | 12 named `.glb` in the drop-in convention + a `LICENSES`/source note | **Drops into `res://assets/models/` and animates in-engine** (see §5) |

### 5. Acceptance criteria (definition of done)
- [ ] All **12 files** present, exactly named `{color}_{type}.glb`, lowercase.
- [ ] Each: **Node3D root**, single **`Skeleton3D`**, single **`AnimationPlayer` named `anim`**.
- [ ] Origin at base centre on `y=0`; faces +Z; transforms applied (scale 1,1,1).
- [ ] Within height/footprint/poly budgets (§2a); 1–2 materials matching ivory/obsidian.
- [ ] **All required clips** present with exact names and correct loop modes; **no root motion**.
- [ ] Dropped into `res://assets/models/`, each piece loads its model, plays `idle`, and
      `BattleAnimator` drives its fight clips **with no code change** (per README §9).

---

## 6. Per-piece delivery checklist (artist fills in)

| Piece | Mesh/retopo | Ivory mat | Obsidian mat | Rig | idle | select | move | hit | death | victory | attack clip | die | die_burn | die_squash | die_dissolve | white_glb | black_glb |
|-------|:-:|:-:|:-:|:-:|:-:|:-:|:-:|:-:|:-:|:-:|:-:|:-:|:-:|:-:|:-:|:-:|:-:|
| Pawn   | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | `attack_jab` ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ |
| Knight | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | `attack_charge` ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ |
| Bishop | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | `cast_bolt` ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ |
| Rook   | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | `attack_slam` ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ |
| Queen  | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | `cast_vortex` ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ |
| King   | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | `attack_duel` ☐ | ☐ | ☐ | ☐ | ☐ | ☐ | ☐ |

---

## 7. Budget & timeline (planning guide)

| Scope | Per character (rigged + full clip set) | 6 heroes | 12 (variants) | Timeline |
|-------|----------------------------------------|----------|---------------|----------|
| **Scope A** (6 heroes + material variants) | ~$300–900 | ~$2k–5.5k | + light variant export | **4–7 weeks** |
| **Scope B** (12 bespoke) | ~$300–900 | — | **~$4k–10k** | **7–11 weeks** |

Rates vary by artist seniority and region; the heavy cost is the **rig + full animation clip set**, not
the sculpt. **Scope A is the recommended pragmatic path.** Interim, the game ships on the procedural
primitive combatants already in `Piece3D` — no art dependency to test the turn/capture pipeline.

---

## 8. IP / work-for-hire clause (plain-language summary — get a lawyer to finalize)

- **Work made for hire.** All models, textures, rigs, animations, and source files (`.blend`, bakes,
  project files) are created for and owned by the commissioner.
- **Full IP assignment.** Artist assigns all right, title, and interest — copyright and any related
  rights — in the deliverables to the commissioner, worldwide, in perpetuity, for **use in a paid
  commercial app** and any future media, with the right to modify and sublicense.
- **Originality & third-party assets.** Artist warrants the work is original; any third-party or
  AI-generated inputs must be on a **commercial-use tier**, disclosed, and cleared for resale — logged
  in `LICENSES.md` with source/tier/receipt.
- **Source files delivered** alongside the `.glb` exports.
- **Moral rights** waived to the extent permitted by law; credit optional at commissioner's discretion.
- **Payment** tied to milestone sign-off (§4); final payment on §5 acceptance.

> This is a plain-language summary, **not legal advice.** Have a lawyer draft/finalize the actual
> contract before signing.
