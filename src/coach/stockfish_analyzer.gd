class_name StockfishAnalyzer
extends RefCounted

## SOCKET / SEAM for a native Stockfish (UCI) engine.
##
## This class implements the same duck-typed ANALYZER INTERFACE as
## LocalEngineAnalyzer:
##   analyze(board: ChessBoard, budget_ms: int) -> Dictionary
##       { "best_move": ChessMove|null, "score": int, "line": Array }
##   is_available() -> bool
##
## Right now there is NO native engine wired in, so this is an inert stub:
##   * is_available() returns false
##   * analyze() returns a neutral { best_move=null, score=0, line=[] }
##
## The CoachService can therefore safely prefer this analyzer when available and
## transparently fall back to LocalEngineAnalyzer when it is not — no other code
## needs to change once a real bridge lands.
##
## ---------------------------------------------------------------------------
## INTENDED DESIGN (UCI over a native bridge / GDExtension)
## ---------------------------------------------------------------------------
## A future implementation would talk UCI to a Stockfish binary. The cleanest
## options in Godot 4.x:
##
##   1. GDExtension wrapping the Stockfish source (or libstockfish), exposing a
##      tiny API: start(), send(cmd:String), poll_lines() -> Array[String].
##   2. An OS-level child process via a small GDExtension around popen/pipes
##      (Godot's OS.execute is blocking and one-shot, so it is unsuitable for a
##      persistent UCI session; a piped GDExtension or a TCP sidecar is better).
##   3. A TCP socket (StreamPeerTCP) to a co-process that owns the engine — this
##      keeps everything in pure GDScript on the Godot side.
##
## HANDSHAKE (once, on start):
##     -> "uci"
##     <- ... "uciok"
##     -> "isready"
##     <- "readyok"
##     -> "setoption name Threads value N"     (optional tuning)
##     -> "setoption name Hash value 128"       (optional tuning)
##
## PER-ANALYSIS (inside analyze()):
##     -> "ucinewgame"                          (optional; clears TT between games)
##     -> "position fen " + board.to_fen()
##     -> "go movetime " + str(budget_ms)
##     ... engine streams "info ..." lines ...
##     <- "bestmove e2e4 ponder e7e5"
##
## PARSING:
##   * From "info" lines capture the last "score cp <N>" or "score mate <N>":
##       - "score cp N"    -> N centipawns from side-to-move POV (already the
##                            convention this interface wants; no sign flip).
##       - "score mate N"  -> convert to a large ± centipawn value, e.g.
##                            sign(N) * (MATE_BASE - abs(N)), so the classifier
##                            and eval-swing math still work.
##     Also capture "pv <uci> <uci> ..." for the principal variation / line.
##   * From the terminating "bestmove <uci>" line, parse the UCI move and map it
##     back to a ChessMove by matching against board.generate_legal_moves()
##     (compare to_uci()); this fills in is_capture/is_castle/etc. correctly and
##     avoids re-implementing move semantics here.
##
## THREADING: keep the UCI I/O confined to the thread that owns the socket. The
## surrounding CoachService already runs analyze() on a background Thread, so a
## blocking read-until-"bestmove" loop with a movetime bound is acceptable; just
## enforce a wall-clock safety timeout slightly larger than budget_ms.

# When a real bridge is wired, set this true (e.g. after a successful handshake).
var _engine_ready: bool = false

# Placeholder for the transport once implemented (StreamPeerTCP, a GDExtension
# object, etc.). Left untyped/null in the stub.
var _transport = null


func is_available() -> bool:
	# Until a native UCI bridge is connected and handshaked, we are unavailable.
	return _engine_ready


## Stub analyze(). Returns a neutral result so callers can detect unavailability
## via is_available() and fall back without special-casing exceptions.
func analyze(_board: ChessBoard, _budget_ms: int) -> Dictionary:
	# Real implementation outline (see class header for full protocol):
	#   _send("position fen " + _board.to_fen())
	#   _send("go movetime " + str(_budget_ms))
	#   var reply := _read_until_bestmove()      # collects info + bestmove lines
	#   var score := _parse_last_score(reply)    # cp/mate -> centipawns
	#   var pv := _parse_pv(reply)               # Array[String] of UCI moves
	#   var best := _uci_to_move(_board, _parse_bestmove(reply))
	#   return {"best_move": best, "score": score, "line": pv}
	return {"best_move": null, "score": 0, "line": []}


# ---------------------------------------------------------------------------
# The following private helpers are intentionally left unimplemented; they mark
# the exact seams a native integration would fill in.
# ---------------------------------------------------------------------------

## Send one UCI command line (transport must append the newline).
func _send(_cmd: String) -> void:
	pass


## Read/aggregate engine output until a "bestmove" line arrives; return lines.
func _read_until_bestmove() -> Array:
	return []


## Map a UCI string (e.g. "e2e4", "e7e8q") to a concrete ChessMove by matching
## against the position's legal moves, so all move flags are set correctly.
func _uci_to_move(board: ChessBoard, uci: String) -> ChessMove:
	for m in board.generate_legal_moves():
		if m.to_uci() == uci:
			return m
	return null
