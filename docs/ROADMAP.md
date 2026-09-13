# Blades & Bishops — Roadmap (Today → Launch)

**Anchor date:** 2026-07-01 · **Engine:** Godot 4.3 stable · **Model:** premium paid, offline-first.
Effort is **relative** (S / M / L / XL story-point-ish sizes), not calendar promises. Milestones are checklist-driven so progress is trackable at a glance.

## Current blockers (resolve before/at M0)
- [ ] **Godot 4.3 stable not yet installed** — blocks running/testing anything. (M0 prerequisite.)
- [ ] **Blender not yet installed** — blocks the art & animation pipeline (M2/M3). Not needed for M0–M1 (placeholders only).
- [ ] Export templates + Apple/Google developer accounts not yet provisioned — blocks device builds (M4) and store setup (M6).

## Dependency map (high level)
```
M0 scaffold ──► M1 playable vs AI (placeholders)
                        │
   art pipeline ────────┼──► M2 real 3D art ──► M3 battle-animation system (real clips)
   (needs Blender)      │                              ▲
                        └──────────────────────────────┘ (art pipeline feeds animations)
M3 ──► M4 polish/settings/audio ──► M5 device hardening ──► M6 store + soft launch ──► M7 launch
```
Key dependency: **the art pipeline (rigs + export conventions) must be stood up during M2 or M3 is blocked** — real battle clips cannot exist without rigged, exported models.

---

## M0 — Scaffold *(building now)* · Effort: **M**
**Goal:** a running Godot project with the chess engine, a 3D board skeleton, placeholder pieces, and a working turn loop. No AI intelligence, no real art.
- [ ] Install Godot 4.3 stable; create `project.godot` (integrator).
- [ ] Author shared enums `src/chess/chess_types.gd` (`ChessTypes`).
- [ ] Implement `ChessBoard` engine to the contract: `new_standard`, `from_fen`, `to_fen`, `side_to_move`, `piece_color_at`, `piece_type_at`, `make_move`, `is_in_check`, `status`, plus `ChessMove` + `to_uci()`.
- [ ] `generate_legal_moves()` returning fully legal moves (stub-quality OK if flagged, but aim correct).
- [ ] 3D board scene skeleton (8×8), camera, lighting placeholder.
- [ ] Placeholder pieces (primitives) mapped to `Vector2i(file,rank)` coordinates.
- [ ] `GameManager` autoload (`Game`) wiring the signals: `move_made`, `piece_captured`, `turn_changed`, `check`, `game_over`.
- [ ] Turn loop: select → move → flip side → detect check/mate.
- [ ] Smoke test: play a full legal game by tapping, reach a checkmate.

## M1 — Playable chess vs AI (placeholders) · Effort: **M**
**Goal:** a genuinely playable game end-to-end with placeholder art. This is the first "fun-testable" build.
- [ ] Implement `ChessAI.choose_move(board, difficulty)` with depth mapped to tiers 0..3 + UX time budget / iterative deepening.
- [ ] Tap-to-select/tap-to-move + drag input, both interchangeable.
- [ ] Legal-move highlights (moves vs captures vs castle/en-passant markers).
- [ ] Promotion chooser; check pulse; game-over screen + rematch.
- [ ] Local pass-and-play with board flip.
- [ ] Single-level undo.
- [ ] Save/resume via `to_fen()` + history; auto-save each move.
- [ ] Engine test suite: legal-move/perft + rules regression green.
- **Depends on:** M0.

## M2 — Real 3D art integration · Effort: **L**
**Goal:** stand up the drop-in art pipeline M3 depends on, ship procedural combatant placeholders as interim, then feed in final-quality character models.

*Done this pass (drop-in pipeline + procedural combatants):*
- [x] **Model drop-in convention** documented and wired: `res://assets/models/{color}_{type}.glb` (12 files), `Node3D` root + `AnimationPlayer` named `anim`, scale/origin/facing, materials, poly/texture budgets, Godot 4.7 import — `assets/models/README.md`. `Piece3D` auto-loads a matching `.glb` with **no code change**, falling back to placeholders.
- [x] **Procedural combatant placeholders** for all 6 types × 2 colours (ivory/obsidian) shipping as interim — distinct readable silhouettes, correct origin/scale/footprint (`src/board3d/piece_3d.gd`); the full turn + capture pipeline is testable today via `BattleAnimator`'s tween clash.
- [x] **Character art brief** authored for artist/AI-3D execution: per-piece character direction, height ladder, silhouettes, budgets, and the exact animation clip list (`docs/CHARACTER_ART_BRIEF.md`).

*Remaining M2 art-production work (feeds M3):*
- [ ] Install Blender; author the 12 final "Royal Court" character models to the brief (PBR-lite materials, mobile texture budgets).
- [ ] Rig all pieces + author the required clip list (shared `idle`/`select`/`move`/`hit`/`death`/`victory` + per-piece attack/death clips) in the `AnimationPlayer` named `anim`.
- [ ] Export + drop the `.glb`s into `res://assets/models/` (drop-in, no engine changes); board mesh + trays.
- [ ] Performance pass: draw calls, texture memory, 60fps on reference devices with full board (32 real models).
- **Depends on:** M1; **the drop-in pipeline (done) is what M3 requires; real rigged/animated models are the remaining feed into M3.**

## M3 — Battle-animation system + real clips · Effort: **XL**
**Goal:** the spectacle pillar — every capture matchup plays a distinct, readable battle animation, driven by the `piece_captured` signal.
- [ ] Animation controller: on capture, pause board resolution, play attacker×defender clip, then resolve; queue-safe with input.
- [ ] Speed setting (Full/Fast/Instant) + tap-to-skip + reduced-motion variant.
- [ ] Author real battle clips for **every** attacker×defender case (matrix tracked to 100%).
- [ ] Camera framing / staging per battle; impact-frame haptic + SFX sync hooks.
- [ ] Fallback/interrupt handling (skip mid-battle, rapid captures, undo during animation).
- [ ] Coverage audit: zero missing clips in build.
- **Depends on:** M2 art pipeline (rigged, exported models). **This is the critical-path, highest-effort milestone.**

## M4 — Polish, settings & audio · Effort: **L**
**Goal:** make it feel paid.
- [ ] Full settings screen (animation speed, sound music/SFX, haptics, theme, coordinates, undo, reduced motion, colorblind, handed layout).
- [ ] Sound design: piece placement, per-class battle SFX timed to beats, check/mate stingers, ducking ambient music.
- [ ] Haptics wrapper (select/move/impact/error), OS-respecting, globally mutable.
- [ ] Accessibility pass against the DESIGN checklist (colorblind, text scale, 44pt targets, reduced motion).
- [ ] Daily puzzle (single) via `from_fen`; puzzle-complete flow.
- [ ] Art-direction consistency pass on every screen; remove all debug/default theming.
- **Depends on:** M3. **Interleaves with the Coach workstream** (Coach panel/badges are part of the paid-feel polish; offline coach ships here).

## Coach — coaching workstream (interleaves with M4) · Effort: **L**
**Goal:** the "learn from your move" pillar — every user move gets a quality badge, a best-move arrow, and a plain-language *why*. Two external brains behind a pair of swappable sockets: a strong **engine** (evaluation) and an **LLM coaching voice** (explanation). Full architecture + licensing analysis: `docs/COACH_ARCHITECTURE.md`. **This workstream interleaves with M4 polish** — the Coach panel/badges are part of "make it feel paid," and the offline tier ships with the premium build.

*Done this pass (brain + UI against local sockets):*
- [x] **`CoachService.review_move`** orchestration + the exact eval-sign convention (mover's perspective; `eval_after = -opp_score`; `loss = max(0, eval_before - eval_after)`).
- [x] **Two duck-typed sockets** authored: **Analyzer** `analyze(board, budget_ms)` and **Explainer** `explain(context)` (+ `is_available()`), so cloud brains drop in later with no `CoachService`/UI churn.
- [x] **Local `LocalEngineAnalyzer`** (our `ChessBoard` search) + **`HeuristicExplainer`** (templated) + **`MoveClassifier`** (`loss`→best/good/inaccuracy/mistake/blunder) → **`CoachReport`**.
- [x] **`CoachPanel`** (badge + text) and **board best-move viz** (arrow `best_move.from`→`to`). Works fully **offline, zero marginal cost, no license risk, no backend** — part of the one-time premium.

*Remaining (subscriber upgrade — cloud brains, Phase 2):*
- [ ] **Backend** (Cloud Function / tiny server) holding secrets; fronts both cloud brains. **No API key ever ships in the client.**
- [ ] **Stockfish bridge — server-side** (GPLv3: do **not** embed in the closed paid client; run SF behind our API so the client isn't a distributed derivative). Same `analyze` contract → `StockfishAnalyzer`. On-device GDExtension/WASM paths documented but not the shipping path for the closed app.
- [ ] **LLM backend** (`LlmExplainer` → Claude via our proxy): app sends structured context (FEN, side, best line, eval swing, played move, motifs, player level), gets a short explanation; caching, per-tier rate-limits, cost control.
- [ ] **Subscription** entitlement gating the cloud brains (recurring server/LLM cost breaks one-time pricing); **offline heuristic tier is the fallback** when unsubscribed/offline.
- **Depends on:** M1 engine (`ChessBoard`, `generate_legal_moves`); `src/coach/coach_types.gd`. **Interleaves with M4.** Cloud brains additionally depend on dev accounts + backend infra (see M5/M6).

## M5 — Device hardening & QA · Effort: **M**
**Goal:** hit the DESIGN "done" quality bar on real hardware.
- [ ] Provision export templates + signing (iOS/Android).
- [ ] Device matrix testing (low/mid/high, iOS + Android); 60fps + <3s launch validated.
- [ ] Crash/stability soak; resume-after-kill verified repeatedly.
- [ ] Battery/thermal check (15-min session, no throttle).
- [ ] Full rules + AI regression re-run; AI never returns illegal move.
- [ ] Bug triage to zero P0/P1.
- **Depends on:** M4.

## M6 — Store setup & soft launch · Effort: **M**
**Goal:** stores ready; validate with a limited audience.
- [ ] Apple App Store Connect + Google Play Console listings, pricing (paid tier), age rating, privacy nutrition labels (offline, no data collection).
- [ ] Store art: icon, screenshots (battle beats!), preview video, copy.
- [ ] TestFlight + Play internal/closed testing builds.
- [ ] Soft-launch in a limited region/cohort; gather feedback + crash/analytics (privacy-respecting/local where possible).
- [ ] Address soft-launch findings.
- **Depends on:** M5; dev accounts provisioned.

## M7 — Launch · Effort: **S**
**Goal:** global release.
- [ ] Final release candidate signed + notarized/uploaded.
- [ ] Store review submissions (both platforms) + approvals.
- [ ] Marketing beat / launch assets live.
- [ ] Day-1 monitoring plan (crashes, reviews, ratings).
- [ ] Post-launch patch triage lane open; v1.1 backlog (puzzle library, themes, cloud save) staged.
- **Depends on:** M6.

---

### Progress tracking convention
Each `[ ]` is a trackable unit; a milestone is "done" only when all its boxes are checked **and** it meets the relevant §5 DESIGN quality metrics. Online multiplayer is intentionally absent from M0–M7 (post-launch; the FEN/UCI seams keep the door open).
