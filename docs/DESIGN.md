# Blades & Bishops — Game Design Document

**Platform:** iOS + Android (mobile-first) · **Engine:** Godot 4.3 stable · **Language:** GDScript (statically typed) · **Business model:** Premium, paid upfront (no ads, no IAP, no live-service dependency)

---

## 1. Vision & Pillars

Blades & Bishops is a premium, tactile reimagining of the classic where every capture erupts into a short, characterful 3D combat animation. It plays like real chess — full FIDE-legal rules under the hood — but *feels* like commanding a tiny war on your phone. The target player is the nostalgic adult who remembers Battle Chess (or Archon-style combat chess) and wants a beautiful, no-nonsense, offline-friendly version they can dip into on a commute.

**Design pillars (every feature is judged against these):**

1. **Nostalgia, honored not copied.** Evoke the joy of animated-combat chess without leaning on any protected IP. Original creature/soldier designs, our own animation language.
2. **Spectacle of the battle.** Captures are the emotional payoff. Animations are readable, satisfying, distinct per matchup, and never in the way of the game.
3. **Premium polish.** It must *feel* paid: cohesive art direction, buttery 60fps, considered audio/haptics, zero clutter, zero dark patterns. Every screen looks intentional.
4. **Quick-to-play on mobile.** One thumb, portrait-friendly, resume-anywhere, sub-3-second time-to-first-move from cold launch. Respect the player's time and battery.

**Non-goals (v1):** online ranked ladder, accounts/login, monetized cosmetics, chess-engine-grade Elo. We are a beautiful *experience*, not a competitive platform.

---

## 2. Core Loop & Modes

### Core loop
Launch → pick mode → make a move (tap or drag) → opponent responds → **capture triggers a battle animation** → board resolves → repeat → game-over screen (win/lose/draw) → rematch / return to menu. The battle animation is the dopamine beat inside the standard chess loop; everything else is frictionless scaffolding around it.

### Modes

- **Local pass-and-play (MVP).** Two humans, one device. Board auto-orients / offers a flip between turns. The default "it just works" mode with zero setup.
- **Vs AI (MVP).** Single player against `ChessAI.choose_move(board, difficulty)`. Difficulty is exposed as **four tiers mapped to `difficulty` 0..3** (search depth):
  - **0 — Casual / "Squire":** shallow search, intentionally beatable, fast responses.
  - **1 — Steady / "Knight":** modest depth, punishes blunders.
  - **2 — Sharp / "Captain":** deeper search, solid tactics.
  - **3 — Ruthless / "General":** max depth, slowest but strongest.
  - AI "thinking" is capped by a UX time budget (see §3) so higher tiers never feel laggy; if a tier would exceed the budget on a given device it iteratively deepens and returns its best move so far.
- **Puzzles / Daily (MVP-lite → v1.1).** Hand-authored or curated mate-in-N / tactic positions loaded via `ChessBoard.from_fen(...)`. A single **Daily Puzzle** (deterministic by calendar date) ships in MVP for the retention hook; a larger puzzle pack with categories lands in v1.1.
- **Online multiplayer — LATER (clearly out of scope for launch).** Async or real-time PvP requires accounts, matchmaking, a server, anti-cheat, and store-review overhead that conflict with the offline-premium promise. Explicitly deferred; the engine's `to_fen()` / `from_fen()` and `ChessMove.to_uci()` are the forward-compatible seams we'll build on when we do it.

---

## 3. Mobile UX

**Orientation & board.** Portrait-primary. The 8×8 board fills the width; captured-piece trays and the move indicator sit above/below. In pass-and-play the board rotates (or offers a one-tap flip) so the active player always faces their pieces from rank 1. Coordinates (a–h, 1–8) are shown as a toggle. Board squares map to `Vector2i(file, rank)`, file 0..7 = a..h, rank 0..7 = 1..8, matching the engine contract.

**Input — both schemes, always available:**
- **Tap-to-select / tap-to-move.** Tap a piece → legal destinations light up (from `generate_legal_moves()` filtered by `from`). Tap a highlighted square to move; tap the same piece again or empty space to deselect.
- **Drag.** Press-and-drag a piece; legal squares highlight live; release on a legal square commits, release elsewhere snaps back. Both schemes are interchangeable within a single game — no mode switch.

**Feedback & affordances:**
- **Legal-move highlights:** quiet dots for moves, ringed/tinted squares for captures, distinct marker for castling target and en-passant target square (`captured_square` differs from `to`).
- **Check indication:** the checked king's square pulses; syncs with the `check(side_in_check)` signal.
- **Promotion:** on reaching the last rank, a compact chooser (Q/R/B/N) appears; selection sets `ChessMove.promotion`.
- **Undo:** single-level undo in pass-and-play and vs-AI casual tiers (undoes back through the AI reply as one step). Confirmed, not accidental. Higher AI tiers may disable undo for integrity (setting).
- **Animation speed / skip:** global setting — *Full*, *Fast*, *Instant*. A per-capture **tap-to-skip** always works. Animations never block input queueing; the next move can be selected while a battle plays out at Instant.

**Accessibility:**
- Colorblind-safe highlight palette (shape + color, not color alone).
- Scalable UI text; large-tap-target mode.
- Reduced-motion mode (respects OS setting) that shortens/cross-fades battles instead of full choreography.
- Full audio cues decoupled from visuals; optional move-announcement.
- No reliance on haptics or sound to convey required information.

---

## 4. Feature List — MVP vs v1.1+ vs Later

### MVP (must-ship for a credible paid launch)
- Full legal chess (all rules incl. castling, en passant, promotion, check/checkmate/stalemate, threefold/50-move/insufficient-material draws) via the engine contract.
- Local pass-and-play.
- Vs AI, 4 difficulty tiers.
- Tap **and** drag input, legal-move highlights, promotion chooser, check indication.
- Battle animations for **every** capture matchup (placeholder-quality acceptable during dev; final art required to ship).
- Animation speed setting + tap-to-skip.
- Single-level undo.
- Daily puzzle (single).
- Save/resume a game in progress (survives app kill).
- Settings, sound, haptics, basic accessibility (colorblind palette, reduced motion, text scaling).
- Main menu, game-over screen, rematch.

### v1.1+
- Full puzzle library with categories + progress tracking.
- Additional board/piece skins (themes), unlocked by play (no purchase).
- Move list / notation view and takeback of multiple plies.
- Opening/endgame practice, hint system (uses `ChessAI` at high tier).
- Stats (games, win rate vs each tier), streaks.
- Cloud save via platform (iCloud / Google Play) — local-first, no accounts.
- Expanded battle-animation variants (crits, environmental flourishes).

### Later
- **Online multiplayer** (async first, then real-time).
- Spectate / share replays (built on UCI move logs).
- Tournaments / community puzzle submissions.
- Additional armies/factions with unique battle sets.

### Settings, save/resume, haptics, sound (notes)
- **Settings:** animation speed, sound volume (music / SFX separate), haptics on/off, board theme, coordinates on/off, undo enabled, reduced motion, colorblind mode, left-handed tray layout.
- **Save/resume:** serialize game state via `to_fen()` + move history + mode/tier to a single local save slot; auto-save after every `make_move`. "Continue" on the menu when a game is in progress.
- **Haptics:** light tick on select, medium on move commit, heavier thud on capture-impact frame, error buzz on illegal drag. All routed through one wrapper so they can be globally muted and respect the OS setting.
- **Sound design:** subtle wood/stone piece placement; per-piece-class battle SFX (clash, whoosh, impact) timed to animation beats; distinct check and checkmate stingers; understated ambient menu music that ducks during battles. Everything mixable to zero.

---

## 5. Quality / "Done" Metrics (premium paid bar)

A build is launch-ready only when it meets these:

- **Performance:** locked 60fps on mid-tier reference devices (e.g., iPhone SE 2nd-gen class, ~2020 mid-range Android) during battle animations; cold-launch to interactive < 3s; no frame hitch > 100ms on capture.
- **Correctness:** chess engine passes a legal-move/perft test suite and a full rules regression; zero known illegal-move or false-checkmate bugs. AI never returns an illegal move.
- **Stability:** crash-free sessions ≥ 99.5%; a killed app always resumes the exact in-progress position.
- **Coverage:** a distinct, readable battle animation exists for **every** attacker×defender capture case (no missing/placeholder art in a shipping build).
- **Polish:** every screen art-directed and consistent; no default Godot theming; all text localized-ready; no debug artifacts.
- **Accessibility:** passes an internal checklist (colorblind, reduced motion, text scale, tap targets ≥ 44pt).
- **Battery/thermals:** a 15-minute session does not trigger thermal throttling on reference devices; Instant/reduced-motion modes measurably lower power draw.
- **First-session feel:** a new user reaches their first move without a tutorial and triggers a satisfying capture within the first game (playtest-validated).

---

*This document defines intent. Interfaces and file ownership are fixed by the shared contract; the engine, AI, board/render, and integration modules implement against it.*
