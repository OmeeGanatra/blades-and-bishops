# Blades & Bishops

A premium **3D battle-chess** for **iOS & Android**, built in **Godot 4.7**. Play
normal chess — but when a piece captures another, the two fight it out in a
choreographed 3D animation, in the spirit of Interplay's 1988 classic.

> ⚠️ Renamed from the working title "Battle Chess", which is strongly associated
> with Interplay's 1988 game and may be a protected mark. A Steam and web check
> found nothing shipping as "Blades & Bishops" — but that is **not** a trademark
> clearance search. Run USPTO/EUIPO before spending on art or store setup.
> See [docs/PUBLISHING.md](docs/PUBLISHING.md).

## Status

**Milestones M2 + M3 wired — 3D art system & battle animations.** On top of M1's
playable game: a **drop-in `.glb` model pipeline** (`Piece3D` auto-loads
`assets/models/white_knight.glb` etc., animation player included), **procedural
combatant placeholders** (mounted knight, golem rook, wizard bishop…), a **premium
board**, and the **battle-animation system** — on a capture the animator plays the
matchup's real fight clips when a model provides them (else a placeholder clash),
with a cinematic camera dolly, **impact haptics/SFX hook**, tap-to-skip, and a
Full/Fast/Instant speed setting.

**Milestone M4 — polish, settings & audio.** A cohesive premium dark theme
(applied globally via `get_window().theme`), a full **Settings** screen (game
options, sound, haptics, board coordinates, colorblind-friendly highlights,
reduced motion — all persisted), and **Audio**/**Haptics** manager autoloads with
a drop-in convention for real sound files (silent no-op until you add them; see
[assets/audio/README.md](assets/audio/README.md)). Reduced-motion disables the
battle camera dolly; colorblind mode swaps the move/capture highlight palette.

**Coach mode.** Toggle **Coach** and the app reviews each of your moves — a
color-coded verdict (Best / Inaccuracy / Mistake / Blunder), the eval swing, the
best move drawn on the board, and a plain-language *why* — plus a **Hint** button
for on-demand best-move help. It runs fully **offline** today (a self-contained
analyzer + a grounded heuristic explainer, on a background thread so nothing
freezes), with clean **sockets** to swap in **Stockfish** (stronger analysis) and
an **LLM** (richer coaching prose) — see [docs/COACH_ARCHITECTURE.md](docs/COACH_ARCHITECTURE.md).

**Remaining before it fully sings: the actual character models.** The art direction
is **character combatants**; production is external. Ready-to-use kit:
- [docs/AI_3D_PROMPTS.md](docs/AI_3D_PROMPTS.md) — paste-ready Meshy/Tripo/Rodin prompts
- [docs/ARTIST_WORK_ORDER.md](docs/ARTIST_WORK_ORDER.md) — commission-ready spec + IP terms
- [docs/CHARACTER_ART_BRIEF.md](docs/CHARACTER_ART_BRIEF.md) — per-piece briefs + clip list

Drop correctly-named `.glb` files into `assets/models/` and they light up
automatically — models, materials, and fight clips — with zero code changes.

> After adding new `class_name` scripts, run `godot --headless --editor --quit-after 40`
> once so Godot registers them before headless runs/tests.

Run the engine + integration tests headless:

```sh
godot --headless --script src/chess/tests/run_tests.gd        # 25/25 rules/perft
godot --headless --script src/chess/tests/m1_integration.gd   # 12/12 M1 logic
```

## Getting started

1. **Install Godot 4.7** (standard build) — https://godotengine.org/download
2. Open this folder as a project in the Godot editor (`Import` → select
   `project.godot`).
3. Press **Play** (F5). You get a full board; tap/click a piece to select it,
   tap a highlighted square to move. You play White; the AI plays Black.

Run the engine test suite headless (once Godot is installed):

```sh
godot --headless --script src/chess/tests/run_tests.gd
```

## Project layout

| Path | What it is |
|------|-----------|
| `src/chess/` | Pure GDScript rules engine (board, moves, legality, AI) + tests. No 3D deps — fully unit-testable. |
| `src/board3d/` | The 3D board, procedural placeholder pieces, and the battle-animation system. |
| `src/autoload/game_manager.gd` | The `Game` singleton — single source of truth for game state; emits signals. |
| `src/main.gd` / `src/main.tscn` | The view/controller: builds the scene, handles input, sequences moves. |
| `docs/` | Design doc, architecture, 3D asset pipeline, publishing plan, and the roadmap. |

## Architecture in one breath

`Game` (logic, no 3D) ↔ `main.gd` (controller) ↔ `Board3D` / `Piece3D` /
`BattleAnimator` (presentation). The engine never touches meshes, so it stays
correct and testable; the view never implements rules, so art can change freely.

## Where to read next

- [docs/DESIGN.md](docs/DESIGN.md) — the game design document
- [docs/ROADMAP.md](docs/ROADMAP.md) — milestones from here to launch
- [docs/ASSET_PIPELINE.md](docs/ASSET_PIPELINE.md) — how the 3D art gets made
- [docs/BATTLE_ANIMATIONS.md](docs/BATTLE_ANIMATIONS.md) — the fight system
- [docs/PUBLISHING.md](docs/PUBLISHING.md) — premium launch on the App Store & Play
