class_name CoachService
extends RefCounted

## Orchestrating coaching "brain".
##
## Ties together an analyzer (position evaluation + best move), a move classifier
## (loss -> badge), and an explainer (plain-language coaching) into two public
## operations:
##
##   review_move(board_before, played) -> CoachReport
##       Grade a move that was just played and explain it.
##   hint(board) -> CoachReport
##       Suggest the best move in the current position (pre-move help).
##
## Both the analyzer and explainer are swappable seams:
##   * `analyzer`  defaults to LocalEngineAnalyzer (fully offline). Assign a
##     StockfishAnalyzer once its native bridge is wired for stronger analysis.
##   * `explainer` defaults to HeuristicExplainer (offline, grounded). Assign an
##     LlmExplainer later for richer prose.
##
## THREAD-SAFETY: review_move/hint only touch the boards passed in (and private
## clones made via ChessBoard.from_fen()). They keep no cross-call board state,
## so the integrator can safely run them on a background Thread.

# Swappable collaborators (duck-typed; see analyzer.gd / coach_explainer.gd).
var analyzer = LocalEngineAnalyzer.new()
var explainer = HeuristicExplainer.new()

# Per-analysis thinking budget in milliseconds.
var think_ms: int = 500


## Review a played move using the EXACT eval-sign convention from the contract.
##
##   mover        = board_before.side_to_move()
##   a0           = analyzer.analyze(board_before)   # mover POV
##   eval_before  = a0.score,  best_move = a0.best_move
##   board_after  = clone(board_before); board_after.make_move(played)
##   a1           = analyzer.analyze(board_after)     # OPPONENT POV
##   eval_after   = -a1.score                         # convert to mover POV
##   loss         = max(0, eval_before - eval_after)
##   played_is_best = same from/to/promotion as best_move
func review_move(board_before: ChessBoard, played: ChessMove) -> CoachReport:
	var report := CoachReport.new()
	report.played_move = played

	var mover := board_before.side_to_move()

	# Analysis 0: the position before the move, from the mover's perspective.
	var a0: Dictionary = analyzer.analyze(board_before, think_ms)
	var best_move: ChessMove = a0.get("best_move", null)
	var eval_before: int = int(a0.get("score", 0))

	# Apply the played move on a private clone (never touch board_before).
	var board_after := ChessBoard.from_fen(board_before.to_fen())
	board_after.make_move(played)

	# Analysis 1: the resulting position, now from the OPPONENT's perspective.
	var a1: Dictionary = analyzer.analyze(board_after, think_ms)
	var opp_best: ChessMove = a1.get("best_move", null)
	var opp_score: int = int(a1.get("score", 0))

	# Convert opponent-POV score back to the mover's perspective.
	var eval_after: int = -opp_score
	var loss: int = max(0, eval_before - eval_after)

	var played_is_best := best_move != null \
		and played.from == best_move.from \
		and played.to == best_move.to \
		and played.promotion == best_move.promotion

	# Classify into a badge.
	var verdict := MoveClassifier.classify(loss, played_is_best)

	# Fill the report.
	report.best_move = best_move
	report.eval_before = eval_before
	report.eval_after = eval_after
	report.loss = loss
	report.classification = verdict["label"]
	report.headline = verdict["headline"]
	report.best_move_uci = best_move.to_uci() if best_move != null else ""

	report.explanation = explainer.explain(
		board_before, played, best_move, opp_best,
		eval_before, eval_after, report.classification
	)

	return report


## Suggest the best move in `board` as a pre-move hint. `played_move` is null.
func hint(board: ChessBoard) -> CoachReport:
	var report := CoachReport.new()
	report.played_move = null
	report.classification = "hint"
	report.headline = "Suggested move"

	var a: Dictionary = analyzer.analyze(board, think_ms)
	var best_move: ChessMove = a.get("best_move", null)
	var score: int = int(a.get("score", 0))

	report.best_move = best_move
	report.best_move_uci = best_move.to_uci() if best_move != null else ""
	report.eval_before = score
	report.eval_after = score
	report.loss = 0

	if best_move != null:
		# The explainer's "idea for best" path (played == null) describes the plan.
		report.explanation = explainer.explain(
			board, null, best_move, null, score, score, "hint"
		)
	else:
		report.explanation = "No legal moves are available in this position."

	return report
