# Blades & Bishops — Character Art Production Brief

**Engine:** Godot 4.7 stable · **Target:** premium paid mobile (iOS + Android), 60 fps, offline.
**Deliverable:** 12 rigged, animated character `.glb` files that drop into `res://assets/models/`
per `assets/models/README.md`. This brief is executable by a **3D character artist** or an
**AI-3D tool** (Meshy / Tripo / Rodin / Luma).

**Theme:** "Royal Court" — warm **ivory** army (White) vs. polished **obsidian** army (Black). Same
character silhouettes per type; only material identity and small crest details differ between colours.
Read the shared contract in `assets/models/README.md` before starting: naming, scene structure,
scale, origin, materials, poly/texture budgets, and the `AnimationPlayer` named `anim`.

---

## Global direction

- **Silhouette-first, phone-readable.** Each piece is ~40–60 px tall on screen. The **type must be
  identifiable from silhouette alone** — footsoldier vs. mounted knight vs. robed wizard vs. stone
  tower vs. crowned sorceress vs. armoured king. Slightly exaggerate the signature feature
  (crown, horse head, tower crenellations, wizard hat).
- **Height ladder is load-bearing:** pawn shortest → king/queen tallest (see per-piece heights).
- **Stylized, clean forms.** Chunky, low-poly-friendly, minimal fiddly geometry that vanishes at
  phone size. Premium but not photoreal.
- **Origin** at base centre on `y = 0`; **facing +Z** (down-board toward White); real board scale
  (1 tile = 1 unit); apply transforms. See README §3–4.
- **Materials:** self-contained PBR-lite, 1–2 mats/piece. White = warm ivory `(0.90,0.87,0.80)`,
  metallic ~0.1, roughness ~0.45, subtle rim. Black = obsidian `(0.10,0.10,0.13)`, metallic ~0.25,
  roughness ~0.35. 512²–1024² albedo; normal only on king/queen if desired.

---

## Per-piece specs

### Pawn — the footsoldier
- **Character:** a stout infantry grunt in a simple helm, short tabard, small round shield and a
  short sword or spear. Determined, expendable, plentiful (8 per side). White = ivory-plated
  levy; Black = obsidian-armoured conscript.
- **Height:** 1.00 tile (max 1.10). **Footprint:** ≤0.80.
- **Silhouette:** compact, helmet dome + shield edge break up the outline so it doesn't read as a
  bare cylinder. Keep it the clear "smallest" piece.
- **Budget:** 700–1,200 tris (cap 1,600); 512² albedo, 1 material.
- **Clips:** `idle`, `select`, `move`, `hit`, `death`, `victory`, **`attack_jab`** (short shield-bash /
  sword jab), plus death set `die`, `die_burn`, `die_squash`, `die_dissolve`.

### Knight — the mounted knight
- **Character:** an armoured rider on a barded warhorse, lance or sword raised. The horse head is the
  franchise-defining silhouette — keep it bold and unmistakable.
- **Height:** 1.15 tile (max 1.30). **Footprint:** ≤0.85 (horse is longer front-to-back; keep width in check).
- **Silhouette:** rearing/striding horse profile; rider low and compact so the horse reads first.
- **Budget:** 2,000–3,500 tris (cap 4,000); 1,024² albedo, 1–2 materials (horse + rider). Enable LODs.
- **Clips:** shared six + **`attack_charge`** (a galloping trample/lance thrust). It inflicts
  `die_squash` on pawns; carry `die` + the other death clips for when it is the defender.

### Bishop — the robed wizard
- **Character:** a hooded mage in flowing robes, mitre-like pointed hat, holding a staff or open
  spellbook, faint arcane glow at the fingertips (reserve emissive for `select`/`cast`).
- **Height:** 1.20 tile (max 1.30). **Footprint:** ≤0.80.
- **Silhouette:** tall tapering robe + pointed hat = instantly "caster." Ranged: no melee lunge.
- **Budget:** 1,200–2,000 tris (cap 2,500); 512²–1,024² albedo, 1–2 materials.
- **Clips:** shared six + **`cast_bolt`** (raises staff, hurls a bolt — ranged, no approach). It
  inflicts **`die_burn`**; also carry `die`, `die_squash`, `die_dissolve` for its own deaths.

### Rook — the stone-golem tower
- **Character:** an animated fortress-golem: a walking crenellated tower of stone with rough arms and
  glowing seams. Heavy, slow, unstoppable. Not a static castle — it must move and slam.
- **Height:** 1.10 tile (max 1.25). **Footprint:** ≤0.85 (broadest, most massive piece).
- **Silhouette:** blocky battlement crown on a wide body — reads as "tower" from any angle.
- **Budget:** 1,200–2,000 tris (cap 2,500); 512²–1,024² albedo, 1–2 materials.
- **Clips:** shared six + **`attack_slam`** (ground-pound / body-check). It inflicts **`die_squash`**;
  carry `die`, `die_burn`, `die_dissolve` for its own deaths.

### Queen — the sorceress
- **Character:** a regal sorceress in a tall crown and sweeping gown, hovering slightly or
  commanding with an outstretched hand and swirling arcane energy. The most powerful, most ornate
  non-king piece. Hero-level silhouette.
- **Height:** 1.30 tile (max 1.40). **Footprint:** ≤0.85.
- **Silhouette:** tall crown + gown flare; second-tallest, clearly outranking everything but the king.
- **Budget:** 2,500–4,000 tris (cap 4,500); 1,024² albedo, 1–2 materials, optional normal. Enable LODs.
- **Clips:** shared six + **`cast_vortex`** (summons a swirling vortex — ranged, no approach). It
  inflicts **`die_dissolve`**; carry `die`, `die_burn`, `die_squash` for her own deaths.

### King — the armoured king
- **Character:** a heavily armoured monarch, great crown, cape, longsword and shield — a warrior-king,
  not a frail figurehead. The tallest piece; gets the richest `victory` (raise sword aloft).
- **Height:** 1.35 tile (max 1.45). **Footprint:** ≤0.85.
- **Silhouette:** crown + cape + broad shoulders; unmistakably the tallest, most imposing figure.
- **Budget:** 2,500–4,000 tris (cap 4,500); 1,024² albedo, 1–2 materials, optional normal. Enable LODs.
- **Clips:** shared six + **`attack_duel`** (a two-handed sword duel strike; longer wind-up). It
  inflicts `die`; carry `die`, `die_burn`, `die_squash`, `die_dissolve` for his own deaths.

---

## Required animation clip list (exact names)

`BattleAnimator` plays these **by name** from the `AnimationPlayer` named **`anim`**. Names are the
contract — misnamed clips are ignored and fall back to the tween placeholder. Loop `idle` and
`select`; all others play once.

**Shared — every piece (12/12):**

| Clip      | Loop | Trigger |
|-----------|:----:|---------|
| `idle`    | yes  | resting on board (subtle breath/sway) |
| `select`  | yes  | player taps the piece (bob + emissive rim) |
| `move`    | no   | non-capture move (travel pose; plays in place) |
| `hit`     | no   | this piece is struck, pre-death (recoil) |
| `death`   | no   | generic defeat fallback |
| `victory` | no   | on `game_over` win / post-capture flourish (king/queen richest) |

**Attack clip — one per piece (the strike it performs when capturing):**

| Piece  | Attack clip     | Approach |
|--------|-----------------|----------|
| Pawn   | `attack_jab`    | walk (melee) |
| Knight | `attack_charge` | walk (melee) |
| Bishop | `cast_bolt`     | none (ranged) |
| Rook   | `attack_slam`   | walk (melee) |
| Queen  | `cast_vortex`   | none (ranged) |
| King   | `attack_duel`   | walk (melee) |

**Death clips — the defeats a piece can suffer (author what applies; always include `die`):**

| Clip           | Inflicted by | Feel |
|----------------|--------------|------|
| `die`          | pawn, knight, king (generic) | topple / collapse |
| `die_burn`     | bishop (`cast_bolt`) | scorched / incinerate |
| `die_squash`   | rook (`attack_slam`), knight-vs-pawn | crushed / flattened |
| `die_dissolve` | queen (`cast_vortex`) | dissolve / disintegrate |

Ship **all four death clips on every piece** where practical, so any attacker can defeat any
defender correctly. If time-boxed, ship `die` universally first; special deaths degrade gracefully to
`die`.

**Rig / bone expectations:**
- One `Skeleton3D` per piece (glTF from a single Blender Armature). No universal rig — a horse and a
  tower deform nothing alike; each piece gets a rig suited to its form.
- Practical rigs: pawn/bishop/rook/queen/king = simple 4–8 bone rig (base, torso, head/crown, arms);
  knight = legged horse rig (~15–25 bones) so the gallop reads.
- **No root motion** — animate in place; the engine moves the parent transform.
- All clips in the **single** `AnimationPlayer` named **`anim`**. One skeleton, one player per file.

---

## Sourcing plan (tradeoffs + rough cost)

| Route | Good for | Weak for | Rough cost | License caveat for a **paid** app |
|-------|----------|----------|-----------|-----------------------------------|
| **Commission a 3D character artist** | Cohesive style, exact spec, proper rig + the full clip list, owned IP | Slowest; needs art direction & review | ~$300–900 per rigged+animated character; **~$4k–10k** for 12 with this clip set (or ~6 hero rigs + white/black material variants to halve it) | Best — negotiate **full IP assignment / work-for-hire**. Cleanest for resale. |
| **AI-3D generation** (Meshy, Tripo, Rodin, Luma) | Rapid concepts, base meshes, hero-prop sculpts, cosmetic variants | Topology often messy; **auto-rig/anim is limited** — expect a retopo + manual rig + hand-authored clips pass; consistency across 12 is hard | Meshy Pro ~$20/mo; Tripo Pro ~$12/mo (annual); Rodin per-credit | **Free tiers are typically NON-commercial.** Must be on a **paid/commercial tier** to ship in a paid app; get the commercial clause in writing and retopo before launch. Character animation still needs a human. |
| **Licensed character packs** (Synty POLYGON, Kenney, marketplaces) | Fast cohesive stylized armies; Kenney is CC0 | Recognizable "pack look"; not chess-shaped out of the box; rarely ship our exact clips | Kenney **free/CC0**; Synty packs ~$20–80 (or SyntyPass); marketplace $0–50/model | Kenney CC0 = resale OK, no attribution. **Synty:** use *in* your game OK, **no reselling assets as assets** — fine for shipping inside the app; confirm the specific EULA. Marketplace/Fab: **per-model license — check every one**, avoid CC-BY/non-commercial for a paid app; keep receipts. |

**Recommended pragmatic path:**
1. **Ship interim on the procedural primitive combatants** already in `Piece3D` (zero art dependency,
   the whole turn + capture pipeline is testable today).
2. **Commission one character artist** for the canonical 12 "Royal Court" characters to our exact
   clip list, with **full IP assignment**. To cut cost, author **6 base characters + white/black
   material variants** rather than 12 fully bespoke sculpts.
3. Use **paid-tier AI-3D (Meshy/Tripo/Rodin)** for concepting and base sculpts to speed the artist
   and to prototype future cosmetic themes — always followed by retopo + a human rig/animation pass.
4. Use **Kenney (CC0)** for incidental props / board dressing; use Synty/marketplace only for
   non-hero fills with the EULA confirmed.
5. Maintain **`LICENSES.md`** logging source, license, tier, and receipt for every third-party asset —
   required diligence for a paid commercial store listing.

**Drop-in reminder:** whichever route, the only integration step is **export → name
`{color}_{type}.glb` → drop into `res://assets/models/`** with the scene structure and clips above.
No code change. See `assets/models/README.md`.
