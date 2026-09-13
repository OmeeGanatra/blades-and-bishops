class_name CoachReport
extends RefCounted

## Shared coaching data type produced by CoachService and rendered by CoachPanel.
##
## eval_* are centipawns from the MOVER's perspective (positive = good for the
## player who made, or is about to make, the move). loss = max(0, eval_before -
## eval_after) — how much the played move gave up versus the best move.

var played_move: ChessMove          # the move being reviewed; null for a hint
var best_move: ChessMove            # engine best move; may be null (no legal moves)
var eval_before: int = 0            # cp, mover POV, before the move
var eval_after: int = 0             # cp, mover POV, after the move
var loss: int = 0                   # centipawn loss (>= 0)
var classification: String = ""     # best|good|inaccuracy|mistake|blunder|hint
var headline: String = ""           # short badge text, e.g. "Blunder"
var explanation: String = ""        # plain-language coaching (1-3 sentences)
var best_move_uci: String = ""      # convenience, e.g. "e2e4" / "e7e8q"


## Centipawns formatted as a signed pawn value, e.g. 230 -> "+2.3", -150 -> "-1.5".
static func format_pawns(cp: int) -> String:
	var sign := "+" if cp >= 0 else "-"
	return "%s%.1f" % [sign, absf(cp) / 100.0]


## One-line summary for logs / debugging.
func summary() -> String:
	var mv := best_move_uci if best_move_uci != "" else "—"
	return "[%s] loss=%d best=%s" % [classification, loss, mv]
