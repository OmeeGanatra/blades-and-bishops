# Battle Chess (working title)

A premium **3D battle-chess** for **iOS & Android**, built in **Godot 4.7**. Play
normal chess — but when a piece captures another, the two fight it out in a
choreographed 3D animation, in the spirit of Interplay's 1988 classic.

> ⚠️ "Battle Chess" is likely a protected trademark. This is our internal working
> title — we ship under an original name. See [docs/PUBLISHING.md](docs/PUBLISHING.md).

## Status

**Milestone M2 (in progress) — 3D art system.** On top of M1's playable game
(drag+tap input, threaded AI, promotion picker, undo, save/resume, overlays):
a **drop-in `.glb` model pipeline** (name a file `assets/models/white_knight.glb`
and `Piece3D` uses it automatically, animation player included), **stylized
procedural combatant placeholders** (mounted knight, golem rook, wizard bishop…),
and a **premium board** with ivory/obsidian materials + coordinate labels. The art
direction is **character combatants**; the remaining M2 work is producing the real
rigged/animated character models (see [docs/CHARACTER_ART_BRIEF.md](docs/CHARACTER_ART_BRIEF.md)),
which then feed the M3 battle-animation system.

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
