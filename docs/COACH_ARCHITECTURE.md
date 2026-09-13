# Coach Mode — Integration Architecture (the two "brains")

**Anchor date:** 2026-07-02 · **Engine:** Godot 4.7 · **Model:** premium paid, offline-first.
Docs only. Decision-oriented. Covers the two external brains behind Coach mode:
a **strong engine** (evaluation) and an **LLM coaching voice** (explanation), plus the
seams that let us ship offline today and upgrade for subscribers later.

Coach mode reviews the human's move: it says *how good it was*, *what the best move was*,
and *why* — as a badge + a plain-language sentence + a best-move arrow on the board.

---

## 1. Data flow

```
                         user makes a move
                                │
                                ▼
                   CoachService.review_move(board_before, played)
                                │
        ┌───────────────────────┼───────────────────────────────┐
        ▼                       ▼                                 │
  Analyzer (socket)      Analyzer (socket)                        │
  analyze(board_before)  analyze(board_after)                     │
  → best_move,           → opp_best, opp_score                    │
    eval_before            eval_after = -opp_score                │
        └───────────┬───────────┘                                 │
                    ▼                                              │
             MoveClassifier                                        │
             loss = max(0, eval_before - eval_after)               │
             → classification + headline                           │
                    ▼                                              │
              Explainer (socket)  ◄───── structured context ───────┘
              explain(context) → explanation string
                    ▼
                CoachReport  (shared type, src/coach/coach_types.gd)
                    │
        ┌───────────┴────────────┐
        ▼                        ▼
    CoachPanel              Board best-move viz
   (badge + text)         (arrow best_move.from→to)
```

### Stage table

| Stage | Responsibility | Swappable? | Now | Later |
|---|---|---|---|---|
| **CoachService** | Orchestrates the review; owns the eval-sign convention; builds `CoachReport` | no (glue) | ships | — |
| **Analyzer** | Position → best move + centipawn score (side-to-move perspective) | **yes (socket)** | `LocalEngineAnalyzer` (our `ChessBoard` + search) | `StockfishAnalyzer` (server/native) |
| **MoveClassifier** | `loss` → `best/good/inaccuracy/mistake/blunder`; badge text | no (pure heuristic) | ships | tunable thresholds |
| **Explainer** | Structured context → 1–3 sentence coaching prose | **yes (socket)** | `HeuristicExplainer` (templated, offline) | `LlmExplainer` (Claude via backend) |
| **CoachReport** | Data carrier to UI | no (shared type) | ships | — |
| **CoachPanel / board viz** | Render badge, text, best-move arrow | no (UI) | ships | — |

**Two sockets, duck-typed.** The Analyzer and Explainer are the only pieces that talk to
the outside world, and both are behind interfaces so we can swap implementations with zero
churn in `CoachService` or the UI:

- **Analyzer** — `analyze(board: ChessBoard, budget_ms: int) -> Dictionary` returning
  `{ "best_move": ChessMove|null, "score": int, "line": Array }`, `score` in centipawns
  **from the side-to-move perspective** (positive = good for whoever is to move); plus
  `is_available() -> bool`.
- **Explainer** — `explain(context: Dictionary) -> String` (+ `is_available()`), where
  `context` is the structured motif/eval bundle described in §3.

### Eval-sign convention (implement EXACTLY)

`CoachService.review_move(board_before, played)`:

```
mover        = board_before.side_to_move()
a0           = analyzer.analyze(board_before, budget)
best_move    = a0.best_move
eval_before  = a0.score                       # mover's perspective

board_after  = ChessBoard.from_fen(board_before.to_fen())
board_after.make_move(played)
a1           = analyzer.analyze(board_after, budget)
opp_best     = a1.best_move
opp_score    = a1.score                        # OPPONENT's perspective
eval_after   = -opp_score                      # convert to mover's perspective

loss         = max(0, eval_before - eval_after)
played_is_best = (played.from == best_move.from
              and played.to   == best_move.to
              and played.promotion == best_move.promotion)
```

All `CoachReport` evals are **from the mover's perspective**. This is the one invariant every
Analyzer implementation must honor: the client always calls `analyze` on the position to move,
and `CoachService` does the sign flip — Stockfish and the local engine plug in identically.

---

## 2. STOCKFISH integration plan

Stockfish is the reference strong engine. It is a **UCI C++ engine**: you drive it by writing
`position fen <fen>` / `go movetime <ms>` to stdin and reading `info ... score cp <n>` +
`bestmove <uci>` from stdout. Two problems to solve: **how to run native C++ from Godot**, and
**the license**.

### 2.1 How to run it (Godot has no persistent subprocess stdio pipe)

Godot core `OS.execute()` is fire-and-forget (no live stdin/stdout streaming), and
`OS.create_process()` gives you no pipe. So the standard "spawn the SF binary and talk UCI over
pipes" desktop trick is **not** available portably. Practical paths, best-first:

- **GDExtension wrapping Stockfish as a native lib (recommended for on-device).**
  Link Stockfish's source into a small GDExtension that exposes
  `analyze(fen: String, movetime_ms: int) -> Dictionary` (`{best_move, score_cp, line}`).
  Run the search on a worker thread; marshal the result back. This is the same `analyze` shape
  as our socket — it drops straight into `StockfishAnalyzer`. One C++ surface, per-platform builds.
- **Platform plugin** (iOS `.framework` / Android `.aar`) if we'd rather keep the engine outside
  the GDExtension boundary. More packaging overhead; same `analyze` contract.
- **Server-side (recommended overall — see licensing).** No native code in the client at all:
  the client POSTs a FEN to our backend, the backend runs Stockfish and returns best move + eval.
  Same `StockfishAnalyzer` socket, just an HTTP body instead of an FFI call; `is_available()`
  tracks connectivity.

**Per-platform notes**

| Platform | Approach | Notes |
|---|---|---|
| Desktop (dev) | GDExtension, or spawn SF binary via a dev-only helper | Fine for authoring/tuning; not the shipping path. |
| Android | GDExtension built with the **NDK** (arm64-v8a + armeabi-v7a) | Native subprocess spawning is unreliable/blocked on modern Android — link the lib, don't fork a process. |
| iOS | Static lib linked into the app | iOS **forbids spawning subprocesses** entirely — a linked static lib is the only on-device option. |
| Web | Stockfish **WASM** (`stockfish.js`), driven via JS bridge | Mature, well-known build; good option for a web build. Ship the `.wasm` as an asset. |

### 2.2 GPLv3 compliance — **critical for a PAID app**

**Stockfish is licensed GPLv3.** GPLv3 is copyleft: if you **distribute** a program that
links/embeds Stockfish (a "derivative work"), you must license *the whole distributed work*
under GPL-compatible terms **and** provide the complete corresponding source to your users.
Charging money is fine under the GPL — but you cannot keep the app's source closed **and** ship
Stockfish inside it. For a closed-source paid app, embedding SF on-device is a license violation.

Real options:

- **(a) Ship it, comply with the GPL.** Release the app (the distributed work) under a
  GPL-compatible license and provide complete corresponding source to purchasers. Cleanest
  legally, but it means open-sourcing the client — usually a non-starter for a premium closed app.
- **(b) Run Stockfish SERVER-SIDE behind an API.** The client sends a FEN and receives best
  move + eval over HTTP. The GPL is triggered by *distribution*; running SF on your own server
  and offering it as a network service is **not** distributing the binary, so the client stays
  closed and is **not** a derivative work you distribute. (This is the standard SaaS pattern;
  note AGPLv3 would change this — Stockfish is GPLv3, not AGPL, so the server use is fine.)
  Bonus: same socket as the LLM backend, and it naturally gates behind subscription.
- **(c) Use a permissively-licensed engine instead** and embed it freely. Candidates: an
  engine under MIT/BSD/Apache, or **our own `LocalEngineAnalyzer`** (already GPL-free, ours).
  Weaker than Stockfish but embeddable in a closed app with zero license burden — ideal for the
  offline tier.

**Recommendation.**
- **Offline / free-with-purchase tier:** our own `LocalEngineAnalyzer` (permissive, embeddable,
  no license risk). Option (c).
- **Subscriber / "deep analysis" tier:** **Stockfish server-side, option (b).** Strongest play,
  keeps the client closed and license-clean, shares infra with the LLM backend, and is the
  natural thing to put behind the paywall. **Do not embed Stockfish in the shipping closed app.**

---

## 3. LLM coaching plan (the coaching voice)

The LLM turns the structured analysis into a short, human, level-appropriate explanation — the
`LlmExplainer` behind the Explainer socket. It **evaluates nothing**; the engine already produced
best move + eval. The LLM only *narrates*.

### 3.1 Never ship an API key in the client

An API key embedded in a mobile app is extractable and would let anyone bill our account. So:
**the app never calls the Claude API directly.** It calls a small backend we control
(Cloud Function / tiny server) that holds the key and calls Claude. This is the same backend
that fronts server-side Stockfish (§2.2b).

```
app ──(structured context JSON)──► our backend ──► Claude API
app ◄──(short explanation string)── our backend ◄──
```

### 3.2 What the app sends / gets back

The client sends structured context (FEN, side to move, best line, eval swing, played move,
detected motifs, player level). The backend returns a short natural-language string that becomes
`CoachReport.explanation`.

**Request shape**

```json
{
  "fen": "r1bqkbnr/pppp1ppp/2n5/4p3/2B1P3/5N2/PPPP1PPP/RNBQK2R b KQkq - 3 3",
  "side_to_move": "black",
  "played_move": "f8c5",
  "best_move": "g8f6",
  "best_line": ["g8f6", "d2d3", "f8c5"],
  "eval_before_cp": 20,
  "eval_after_cp": -110,
  "loss_cp": 130,
  "classification": "inaccuracy",
  "motifs": ["develops_into_pin_risk", "ignores_center", "misses_knight_development"],
  "player_level": "beginner"
}
```

**Response shape**

```json
{
  "explanation": "Developing the bishop is fine, but Nf6 first is stronger — it fights for the center and gets your kingside ready to castle. As played, White can gain a tempo hitting your bishop.",
  "cached": false,
  "tokens": { "input": 380, "output": 44 }
}
```

**Example LLM prompt (backend → Claude)**

```
System: You are a friendly chess coach. Explain in 1–2 short sentences, in plain
language for a {player_level} player, why the engine prefers its move. Never invent
evaluations — use only the numbers provided. No notation dumps; describe ideas
(center, development, king safety, tactics). Encouraging, never condescending.

User:
Position (FEN): {fen}. {side_to_move} to move.
The player played {played_move} (classified: {classification}, lost {loss_cp} centipawns).
Engine's best move: {best_move}; main line: {best_line}.
Detected themes: {motifs}.
Write the coaching explanation.
```

### 3.3 Caching, rate-limits, cost, and what it does to the business model

- **Caching.** Key = hash(FEN + played_move + player_level). Positions repeat massively
  (openings, common blunders), so a cache hit costs ~nothing and returns instantly. Cache at the
  backend (shared across users) and opportunistically on-device.
- **Rate-limits.** Per-user throttle (e.g. N reviews/min) + a monthly cap per subscription tier;
  protects cost and abuse. Full-game analysis batches many positions — dedupe via cache first.
- **Cost per review.** ~400 in / ~50 out tokens on a small model → fractions of a cent per
  *uncached* review; near-zero once cache warms. Real cost driver is uncached volume, which the
  cache + throttle keep bounded.
- **Business-model pressure.** A per-request marginal cost (LLM tokens + server Stockfish CPU)
  **breaks the one-time-purchase model** — you can't sell a one-time app that incurs perpetual
  per-use server cost. This pushes Coach's cloud brains toward a **subscription** (recurring
  revenue covers recurring cost), while the **offline heuristic tier stays part of the one-time
  premium**. Clean split: *buy the app → offline coach; subscribe → Stockfish + LLM coach.*
- **Offline fallback.** When the backend is unreachable or the user isn't subscribed,
  `LlmExplainer.is_available()` is false and `CoachService` falls back to the local
  **`HeuristicExplainer`** (templated sentences keyed off `classification` + `motifs`). Coach mode
  therefore **always works offline** — it just gets more articulate when subscribed and online.

---

## 4. Pragmatic phased rollout

- **Phase 1 — ship now (this pass): local brain + heuristic voice.**
  `LocalEngineAnalyzer` (our `ChessBoard` search) + `HeuristicExplainer` + `MoveClassifier` +
  `CoachPanel` + best-move arrow. Fully **offline, zero marginal cost, no license risk, no
  backend.** Part of the one-time premium purchase. This is the whole Coach socket set wired
  against local implementations — the sockets are the product seam.

- **Phase 2 — subscriber upgrade: cloud brains.**
  Stand up the backend; add **`StockfishAnalyzer`** (server-side, §2.2b) and **`LlmExplainer`**
  (Claude via backend, §3). No client refactor — both drop into the existing sockets;
  `is_available()` + subscription entitlement pick which implementation runs. Gate behind
  subscription; keep Phase 1 as the offline fallback.

The socket boundary means Phase 2 is additive: nothing in `CoachService`, `MoveClassifier`, or the
UI changes when the cloud brains arrive.

---

## 5. Files & ownership

| File | Owner | Status |
|---|---|---|
| `src/coach/coach_types.gd` (`CoachReport`, shared) | coach-core agent | authored elsewhere |
| `src/coach/coach_service.gd`, analyzers, explainers, classifier | coach-core agent | implementation pass |
| `src/main.gd`, `src/autoload/game_manager.gd` | integrator | wiring (out of scope here) |
| `docs/COACH_ARCHITECTURE.md` | this doc | **new** |
| `docs/ROADMAP.md` — Coach workstream | this pass | **updated** |

**Contracts to hold:** the two duck-typed sockets (`analyze` / `explain` + `is_available`), the
eval-sign convention (§1), and "no engine embed / no API key in the closed client" (§2.2, §3.1).
