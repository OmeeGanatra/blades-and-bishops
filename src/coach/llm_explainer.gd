class_name LlmExplainer
extends RefCounted

## STUB / SEAM for an LLM-backed coaching explainer.
##
## This is the future sibling of HeuristicExplainer. Both satisfy the same
## duck-typed "ExplainerProvider" contract that CoachService depends on:
##
##     explain(board_before: ChessBoard,
##             played: ChessMove,
##             best: ChessMove,
##             opp_reply: ChessMove,
##             eval_before: int,
##             eval_after: int,
##             classification: String) -> String
##
## Because CoachService talks to `var explainer` purely through explain(),
## swapping HeuristicExplainer for LlmExplainer is a single assignment.
##
## THIS STUB MAKES NO NETWORK CALLS. It simply delegates to a HeuristicExplainer
## so the app still produces grounded text if wired in prematurely, and documents
## exactly what a real implementation would send.
##
## ---------------------------------------------------------------------------
## INTENDED DESIGN
## ---------------------------------------------------------------------------
## A real LlmExplainer would:
##   1. Build a STRUCTURED, GROUNDED context (never letting the model invent
##      board facts) via build_context() below — FEN, the played/best/reply moves
##      in UCI, the eval swing, and detected motifs from the heuristic layer.
##   2. Send that context to an LLM coach (HTTPRequest to a backend, or a local
##      model bridge) with a system prompt like "You are a friendly chess coach;
##      explain ONLY using the provided facts; 1-3 sentences."
##   3. Return the model's prose, falling back to the heuristic text on any error
##      or timeout so the coach never blocks or fabricates.
##
## Keeping the heuristic explainer as the ground-truth motif source means the LLM
## is constrained to verified facts rather than hallucinating tactics.

# Grounding fallback + reusable motif/context source.
var _heuristic := HeuristicExplainer.new()


## Duck-typed ExplainerProvider entry point. For now, delegates to the heuristic
## explainer (no network). A real version would call an LLM with build_context().
func explain(
	board_before: ChessBoard,
	played: ChessMove,
	best: ChessMove,
	opp_reply: ChessMove,
	eval_before: int,
	eval_after: int,
	classification: String,
) -> String:
	# var ctx := build_context(board_before, played, best, opp_reply,
	#     eval_before, eval_after, classification)
	# var text := _call_llm(ctx)          # HTTPRequest / local bridge; async
	# if text != "": return text
	# Fall back to grounded heuristic text (also what we return today):
	return _heuristic.explain(
		board_before, played, best, opp_reply,
		eval_before, eval_after, classification
	)


## Assemble the exact JSON-serializable context an LLM coach would receive.
## Everything here is computed/verified; the model must not add board facts.
func build_context(
	board_before: ChessBoard,
	played: ChessMove,
	best: ChessMove,
	opp_reply: ChessMove,
	eval_before: int,
	eval_after: int,
	classification: String,
) -> Dictionary:
	return {
		"fen_before": board_before.to_fen(),
		"played_uci": played.to_uci() if played != null else "",
		"best_uci": best.to_uci() if best != null else "",
		"best_line_uci": [],  # a real analyzer's PV would be threaded through here
		"opp_reply_uci": opp_reply.to_uci() if opp_reply != null else "",
		"eval_before_cp": eval_before,
		"eval_after_cp": eval_after,
		"eval_swing_cp": max(0, eval_before - eval_after),
		"classification": classification,
		# The heuristic layer's grounded sentence doubles as a motif summary the
		# LLM can paraphrase but must not contradict.
		"grounded_summary": _heuristic.explain(
			board_before, played, best, opp_reply,
			eval_before, eval_after, classification
		),
	}
