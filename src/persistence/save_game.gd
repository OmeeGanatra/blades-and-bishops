class_name SaveGame
extends RefCounted
##
## Save / resume persistence layer for Blades & Bishops.
##
## Dependency-free: uses only FileAccess + JSON. No engine imports, so this
## file is safe to load in isolation and never couples the save format to the
## in-memory board representation. A game is persisted purely as the list of
## moves (UCI, from the standard start position) plus a small meta Dictionary.
##
## ON-DISK FORMAT (user://blades_bishops_save.json)
## ----------------------------------------------
## A single JSON object:
##   {
##     "schema":  1,                       # int, format/version tag for migration
##     "history": ["e2e4", "e7e5", ...],   # array[String] of UCI moves, in order,
##                                         #   applied against a fresh standard board
##     "meta": {                           # opaque-ish caller Dictionary, e.g.:
##        "vs_ai":      true,              #   bool  — is this a vs-AI game?
##        "difficulty": 2,                 #   int   — AI difficulty level
##        "ai_color":   1,                 #   int   — ChessTypes.PieceColor the AI plays
##        "fen":        "rnbq..."          #   String — resulting position FEN (redundant
##     }                                   #            convenience mirror of the replayed
##   }                                     #            board; NOT trusted for reconstruction)
##
## RETURNED SHAPE (load_state)
## ---------------------------
## On success:
##   {
##     "history": PackedStringArray,   # UCI moves in order (may be empty)
##     "meta":    Dictionary           # whatever was saved (may be empty; keys optional)
##   }
## On no-save / any parse or IO error:
##   {}   (empty Dictionary — check with .is_empty())
##
## The integrator should treat `meta` keys as OPTIONAL and supply defaults.
##
## RECONSTRUCTION (integrator responsibility)
## ------------------------------------------
## `history` is a list of UCI strings only; it carries no capture / castle /
## en-passant / promotion-flag detail. To recover fully-populated ChessMove
## objects, replay each UCI against a fresh board and match it to a generated
## legal move:
##
##   var state := SaveGame.load_state()
##   if not state.is_empty():
##       var board := ChessBoard.new_standard()
##       for uci in state["history"]:
##           var chosen: ChessMove = null
##           for m in board.generate_legal_moves():
##               if m.to_uci() == uci:
##                   chosen = m
##                   break
##           if chosen == null:
##               break                    # corrupt / illegal save — abort replay
##           board.make_move(chosen)      # now a fully-flagged move was applied
##       # board is the resumed position; state["meta"] carries vs_ai/difficulty/etc.
##
## Matching on to_uci() naturally handles promotions (UCI includes the suffix,
## e.g. "e7e8q") and disambiguates every legal move, so the recovered ChessMove
## carries correct is_capture / is_castle / is_en_passant / captured_square /
## promotion fields straight from the generator.
##

const SAVE_PATH: String = "user://blades_bishops_save.json"
const SCHEMA_VERSION: int = 1


## Persist the full move list (UCI, from the start position) plus a meta Dictionary.
## Never throws: on any failure it pushes a warning and returns.
static func save(history_uci: PackedStringArray, meta: Dictionary) -> void:
	# Normalise history into a plain Array[String] for JSON.
	var history_out: Array = []
	for uci in history_uci:
		history_out.append(String(uci))

	var payload: Dictionary = {
		"schema": SCHEMA_VERSION,
		"history": history_out,
		"meta": meta if meta != null else {},
	}

	var text: String = JSON.stringify(payload)

	var f: FileAccess = FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		push_warning("SaveGame.save: could not open '%s' for writing (err %d)"
			% [SAVE_PATH, FileAccess.get_open_error()])
		return

	f.store_string(text)
	f.close()  # close() flushes to disk


## Load the persisted state.
## Returns {} if there is no save or on any parse / IO error, otherwise
## { "history": PackedStringArray, "meta": Dictionary }.
static func load_state() -> Dictionary:
	if not FileAccess.file_exists(SAVE_PATH):
		return {}

	var f: FileAccess = FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		push_warning("SaveGame.load_state: could not open '%s' (err %d)"
			% [SAVE_PATH, FileAccess.get_open_error()])
		return {}

	var text: String = f.get_as_text()
	f.close()

	if text.strip_edges().is_empty():
		return {}

	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		push_warning("SaveGame.load_state: save is not a JSON object; ignoring.")
		return {}

	var root: Dictionary = parsed

	# --- history: tolerate missing / wrong-typed, coerce entries to String ---
	var history_out: PackedStringArray = PackedStringArray()
	var raw_history: Variant = root.get("history", [])
	if raw_history is Array:
		for entry in raw_history:
			# Only accept string-ish, non-empty tokens; skip anything odd.
			if entry is String:
				var s: String = entry
				if not s.is_empty():
					history_out.append(s)

	# --- meta: tolerate missing / wrong-typed ---
	var meta_out: Dictionary = {}
	var raw_meta: Variant = root.get("meta", {})
	if raw_meta is Dictionary:
		meta_out = raw_meta

	return {
		"history": history_out,
		"meta": meta_out,
	}


## True iff a readable, non-empty save exists (does not fully validate contents).
static func has_save() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		return false

	var f: FileAccess = FileAccess.open(SAVE_PATH, FileAccess.READ)
	if f == null:
		return false

	var length: int = f.get_length()
	f.close()
	return length > 0


## Delete the save file if present. Safe to call when no save exists.
static func clear() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return

	# DirAccess.remove_absolute understands the user:// prefix directly in Godot 4.
	var err: int = DirAccess.remove_absolute(SAVE_PATH)
	if err != OK:
		push_warning("SaveGame.clear: could not delete '%s' (err %d)" % [SAVE_PATH, err])
