class_name MoveClassifier
extends RefCounted

## Pure, stateless mapping from an evaluation loss (in centipawns) to a
## human-facing move classification, badge headline, and badge color.
##
## Thresholds (centipawns of eval lost by the played move):
##   played_is_best OR loss <= 10  => "best"        "Best move!"
##   loss <= 40                     => "good"        "Good move"
##   loss <= 90                     => "inaccuracy"  "Inaccuracy"
##   loss <= 200                    => "mistake"     "Mistake"
##   else                           => "blunder"     "Blunder"

const BEST_MAX: int = 10
const GOOD_MAX: int = 40
const INACCURACY_MAX: int = 90
const MISTAKE_MAX: int = 200

# Badge colors (chess.com-ish palette).
const COLOR_BEST := Color(0.36, 0.72, 0.36)        # green
const COLOR_GOOD := Color(0.55, 0.75, 0.45)        # light green
const COLOR_INACCURACY := Color(0.90, 0.75, 0.25)  # amber
const COLOR_MISTAKE := Color(0.90, 0.52, 0.20)     # orange
const COLOR_BLUNDER := Color(0.82, 0.28, 0.24)     # red


## Classify a move by how much evaluation it lost.
## Returns { "label": String, "headline": String, "color": Color }.
static func classify(loss_cp: int, played_is_best: bool) -> Dictionary:
	var loss: int = max(0, loss_cp)
	if played_is_best or loss <= BEST_MAX:
		return {"label": "best", "headline": "Best move!", "color": COLOR_BEST}
	if loss <= GOOD_MAX:
		return {"label": "good", "headline": "Good move", "color": COLOR_GOOD}
	if loss <= INACCURACY_MAX:
		return {"label": "inaccuracy", "headline": "Inaccuracy", "color": COLOR_INACCURACY}
	if loss <= MISTAKE_MAX:
		return {"label": "mistake", "headline": "Mistake", "color": COLOR_MISTAKE}
	return {"label": "blunder", "headline": "Blunder", "color": COLOR_BLUNDER}
