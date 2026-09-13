# Blades & Bishops — AI Text-to-3D Generation Kit

**Purpose:** ready-to-paste prompts for Meshy / Tripo / Rodin / Luma to generate the 12 "Royal Court"
character models. Pair every generation with the **post-generation checklist** (§4) — AI output is a
*base sculpt*, not a shippable game asset.

**Read first:** `docs/CHARACTER_ART_BRIEF.md` (per-piece direction) and `assets/models/README.md`
(the drop-in contract). This file must not contradict them. The only integration step is
**export → name `{color}_{type}.glb` → drop into `res://assets/models/`**.

> **Reality check.** Text-to-3D nails a hero *look* fast. It does **not** deliver clean topology,
> a usable rig, or the named clip set our engine plays. Budget a **retopo + manual rig + hand-authored
> animation** pass for every model. Treat §1–§3 as concept/base-mesh generation and §4 as the real work.

---

## 0. Colour strategy — generate 6 heroes, not 12

The brief's "Royal Court" theme uses **the same silhouette per type**; only material identity differs
(warm **ivory** vs. polished **obsidian**). So:

- **Generate ONE hero per piece type** (6 generations: pawn, knight, bishop, rook, queen, king).
- Retopo + rig + animate that hero **once**.
- Produce **two material variants** from the single rigged mesh and export twice:
  `white_{type}.glb` (ivory) and `black_{type}.glb` (obsidian).

**Two ways to make the variants (README §1 requires a distinct file per colour — geometry may be shared):**

- **Option A — material swap on shared geometry (recommended, cheapest).** One rigged Blender file,
  two Principled BSDF material sets, export twice with the correct base color / metallic / roughness.
  12 files, 6 rigs. *Colour is a material variant, not a code-side swap — you still ship 12 `.glb`.*
- **Option B — bespoke per colour (only if art-directed).** Add a small crest/detail difference
  between armies (e.g. ivory laurel vs. obsidian spike). Costs a second sculpt/bake per type; reserve
  for hero pieces (king/queen) if you want the armies to feel distinct.

Do **not** burn 12 separate text-to-3D generations unless you deliberately want 12 bespoke sculpts.

---

## 1. SHARED STYLE PREAMBLE (prepend to every prompt)

Paste this block ahead of each per-piece prompt so the 6 heroes stay a cohesive army.

```
Stylized low-poly fantasy chess piece character, part of a single cohesive chess army.
Clean chunky readable forms, gently exaggerated signature features, minimal fiddly geometry.
Premium mobile-game art style, not photoreal. PBR materials (base color, metallic, roughness),
neutral even studio lighting, no baked shadows, no scene lighting. Full-body single character,
symmetrical A-pose / T-pose, arms slightly away from body, feet flat and together on the ground,
standing upright, facing forward (+Z / camera). Grounded flat at the feet, origin at the base.
Solid stone/porcelain-like plinth-free base. Game-ready, quad-friendly, even proportions,
compact footprint that fits on a single chess square.
```

## 1a. SHARED NEGATIVE PROMPT (append to every prompt)

```
no large decorative pedestal or ornate base that overhangs the tile, no attached ground plane,
no scenery, no text, no letters, no numbers, no logos, no watermark, no chess board,
no thin fragile protrusions, no wispy tendrils, no loose ropes or chains, no detached floating parts,
no motion blur, no dramatic rim lighting, not photoreal, no extra characters, single figure only.
```

---

## 2. PER-PIECE PROMPTS (paste STYLE preamble + piece prompt + NEGATIVE)

Each piece lists a **positive prompt**, **piece-specific negative hints** (add to §1a), and the
**target height** (informs scale in §4). Heights/footprints/budgets come straight from the brief/README.

### Pawn — the footsoldier · target 1.00 tile (max 1.10), footprint ≤0.80
```
A stout determined infantry footsoldier grunt. Simple rounded helm with a dome top, short tabard
over light plate, a small round shield on one arm, a short stubby sword or spear in the other hand.
Broad-shouldered, low to the ground, the clearly smallest and simplest figure of the army.
Silhouette broken up by the helmet dome and shield edge so it never reads as a bare cylinder.
Cohesive with a stylized fantasy chess army.
```
Negative (add): `no horse, no mount, no tall hat, no crown, no cape, no long weapon polearm past head height, no oversized shield.`

### Knight — the mounted knight · target 1.15 tile (max 1.30), footprint ≤0.85
```
An armored knight rider mounted on a barded warhorse, mid-stride or lightly rearing, a lance or sword
raised. The bold unmistakable HORSE HEAD is the defining silhouette — keep it strong and readable.
Rider compact and low so the horse profile reads first. Chunky stylized plate barding on the horse.
The striding/rearing horse profile is the signature shape. Cohesive with a stylized fantasy chess army.
```
Negative (add): `no separate standing human, no wings, no thin lance tip splinters, no reins as loose strings, no ground base slab, keep width narrow front-to-back longer than side-to-side.`

### Bishop — the robed wizard · target 1.20 tile (max 1.30), footprint ≤0.80
```
A hooded mage wizard in long flowing floor-length robes, a tall tapering mitre-like pointed hat,
holding a gnarled staff or an open spellbook, faint arcane glow gathered at the fingertips. Tall and
tapering, instantly reads as a spellcaster. Serene, poised, ranged — no melee stance.
Cohesive with a stylized fantasy chess army.
```
Negative (add): `no sword, no shield, no armor plates, no floating spell orbs detached from body, no fire, keep glow subtle at fingertips only, no wide-brim hat, robe hem flat on the ground.`

### Rook — the stone-golem tower · target 1.10 tile (max 1.25), footprint ≤0.85 (broadest piece)
```
An animated fortress golem: a walking crenellated stone tower with a blocky battlement crown, rough
chunky stone arms and stubby legs, glowing molten seams between the blocks. Heavy, wide, massive,
unstoppable — the broadest piece. Not a static castle: a living tower that can stride and slam.
The blocky battlement crown on a wide body reads as "tower" from any angle. Cohesive with a stylized
fantasy chess army.
```
Negative (add): `no flag, no pointed roof cone, no windows as deep holes, no thin turrets, no doorway detail, no smoke, keep seams as thin emissive lines not gaps, base as wide flat stone feet.`

### Queen — the sorceress · target 1.30 tile (max 1.40), footprint ≤0.85
```
A regal sorceress in a tall ornate crown and a long sweeping gown, one hand outstretched commanding
swirling arcane energy, hovering very slightly. The most ornate and powerful non-king figure, hero
silhouette. Tall crown plus a flaring gown base — clearly outranks everything but the king.
Cohesive with a stylized fantasy chess army.
```
Negative (add): `no throne, no wings, no floating detached crystals far from the hand, no long trailing veil strands, keep swirling energy compact near the hand, gown hem flat on the ground, not taller than the king.`

### King — the armoured king · target 1.35 tile (max 1.45), footprint ≤0.85 (tallest piece)
```
A heavily armored warrior monarch: a great tall crown, broad pauldrons, a cape falling from the
shoulders, a longsword held point-down before him and a shield. Imposing, commanding, a warrior-king
not a frail figurehead. The tallest and most imposing figure of the army. Crown plus cape plus broad
shoulders is the signature. Cohesive with a stylized fantasy chess army.
```
Negative (add): `no throne, no orb-and-scepter as loose floating props, no long trailing cape puddling on the floor as a slab, no thin crown spikes that snap, cape ends above the ground, single figure.`

---

## 3. Tool-specific tips

| Tool | How to drive it | Notes for this army |
|------|-----------------|---------------------|
| **Meshy** | Text-to-3D *and* Image-to-3D. For consistency, generate/pick one 2D concept per piece, then use **Image + text** so all 6 share a look. Use "T/A-pose" and enable PBR + quad remesh. | Its auto-rig/auto-animate is generic humanoid — will **not** produce our named clips and will not rig a horse or a tower. Use it for the mesh; rig/animate yourself (§4). |
| **Tripo** | Strong text-to-3D base meshes; good "stylized" mode. Request PBR + low-poly + symmetric pose. | Retopo before rig; horse/tower need manual rigs. |
| **Rodin (Hyper3D)** | High-detail sculpts, per-credit. Good for the hero king/queen where ornamentation matters. Ask for PBR, closed watertight mesh, A-pose. | Expect heavy topology — retopo down to budget is mandatory. |
| **Luma / Genie** | Fast concepting and silhouette exploration. | Treat as concept only; regenerate final in Meshy/Tripo/Rodin. |

**General:** always request an **A-pose or T-pose** (deformable), **PBR** output, **symmetry on**, and the
**lowest** poly / "quad remesh" option available. Reference the **§1a negatives** to kill the pedestal,
text, and thin-protrusion failure modes these tools love.

### Commercial / licensing caveat (this is a PAID app)
- **Free tiers are typically NON-commercial.** You must be on a **paid/commercial tier** (Meshy Pro,
  Tripo Pro, Rodin paid credits) to ship generated meshes in a paid app. Get the commercial-use
  clause **in writing** for the tier you use, and keep the receipt.
- Log every generated asset in **`LICENSES.md`** (source tool, tier, date, receipt) — required
  diligence for a commercial store listing (see brief §Sourcing).
- Auto-generated *animation* from these tools is generic; the clips you hand-author are your own IP.

---

## 4. POST-GENERATION CHECKLIST — make each output drop-in ready

Do this for **each of the 6 heroes**, then export the two colour variants. This is the contract in
`assets/models/README.md`; hit every box or `Piece3D` falls back to the primitive placeholder.

**Mesh & topology**
- [ ] **Retopo to the poly budget (LOD0 tris):** Pawn 700–1,200 (cap 1,600) · Bishop 1,200–2,000 (cap 2,500)
      · Rook 1,200–2,000 (cap 2,500) · Knight 2,000–3,500 (cap 4,000) · Queen 2,500–4,000 (cap 4,500)
      · King 2,500–4,000 (cap 4,500).
- [ ] Clean quad-friendly topology with deformation loops at joints (elbows/knees; horse legs; tower "waist").
- [ ] **Scale:** 1 tile = 1 world unit. Set the standing height to the target above (e.g. king ≈1.35u).
      Keep footprint within the max width (≤0.80–0.85); must fit inside ~0.9u, clear of tile edges.
- [ ] **Origin at the base centre, resting on `y = 0`.** Nothing dips below `y=0`; model sits in +y.
- [ ] **Facing +Z** (neutral pose faces down-board / toward White).
- [ ] **Apply all transforms** (Blender: Ctrl+A → All Transforms) → scale 1,1,1, rotation zeroed.

**Materials & bake**
- [ ] UV unwrap; **bake** albedo (+ normal only on king/queen if wanted — bake it, don't hand-author).
- [ ] **1–2 materials** per piece, Principled BSDF. Texture 512²–1024² albedo.
- [ ] **White = warm ivory** albedo `(0.90,0.87,0.80)`, metallic ~0.1, roughness ~0.45, subtle rim.
      **Black = obsidian** albedo `(0.10,0.10,0.13)`, metallic ~0.25, roughness ~0.35.
- [ ] Reserve **emissive** for the `select` pop only.

**Rig (AI auto-rig is limited — plan a manual rig)**
- [ ] One **Skeleton3D per piece** from a single Blender Armature. No universal rig.
- [ ] Practical bone counts: pawn/bishop/rook/queen/king = **4–8 bones** (base, torso, head/crown, arms);
      **knight = legged horse rig ~15–25 bones** so the gallop reads.
- [ ] Weight-paint; verify clean deformation.

**Animate — author these clips (exact names, single AnimationPlayer)**
- [ ] **Shared six (all pieces):** `idle` (loop), `select` (loop), `move`, `hit`, `death`, `victory`.
- [ ] **Attack clip (one per type):** Pawn `attack_jab` · Knight `attack_charge` · Bishop `cast_bolt`
      · Rook `attack_slam` · Queen `cast_vortex` · King `attack_duel`.
- [ ] **Death clips (ship all four where practical; always include `die`):** `die`, `die_burn`,
      `die_squash`, `die_dissolve`.
- [ ] **No root motion** — animate in place; the engine moves the parent transform. Do **not** bake
      travel translation into `move`.
- [ ] Loop mode: `idle`/`select` = Loop; everything else = None (set in Blender and/or Godot import dock).

**Export — Godot-friendly `.glb`**
- [ ] glTF **Binary `.glb`**, +Y Up, Apply Modifiers, Punctual Lights OFF, Cameras OFF.
- [ ] Animation → all actions, group by NLA track, sample, optimize keyframes.
- [ ] **Root is a `Node3D`**; exactly **one AnimationPlayer named `anim`** (rename if the exporter differs —
      in Blender or Godot's Advanced Import dock).
- [ ] Textures embedded (self-contained PBR).

**Name & drop**
- [ ] Export twice per hero: `white_{type}.glb` and `black_{type}.glb` (12 files total).
- [ ] Lowercase, underscore, no spaces. Any typo → silently ignored, placeholder used.
- [ ] Drop into `res://assets/models/`. In Godot: confirm Node3D root + `anim`, set per-clip loop,
      enable **Generate LODs** on knight/queen/king, set textures **VRAM Compressed** (ASTC + ETC2).

**Done = drop-in works:** `Piece3D._rebuild()` finds the `.glb`, gets `anim`, plays `idle`;
`BattleAnimator` drives the fight clips. No code change.
