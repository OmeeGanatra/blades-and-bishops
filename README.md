# Battle Chess (working title)

A premium **3D battle-chess** for **iOS & Android**, built in **Godot 4.7**. Play
normal chess — but when a piece captures another, the two fight it out in a
choreographed 3D animation, in the spirit of Interplay's 1988 classic.

> ⚠️ "Battle Chess" is likely a protected trademark. This is our internal working
> title — we ship under an original name. See [docs/PUBLISHING.md](docs/PUBLISHING.md).

## Status

**Milestone M1 — playable vs AI (placeholders).** On top of the M0 foundation:
drag-and-drop **and** tap-to-move, a background-threaded iterative-deepening AI
(no UI freeze) with 4 difficulty levels, a promotion picker, richer move
highlights (dots/rings/castle/en-passant + last-move), game-over/rematch overlay,
check pulse, undo, 2-player pass-and-play, and autosave/resume. Real 3D models and
fight choreography (M2/M3) come next — pieces are still procedural placeholders.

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
