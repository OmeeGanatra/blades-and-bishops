class_name NetPlay
extends Node
## Online 1v1 over Firebase Realtime Database (plain REST — works identically
## in the desktop build and the web export, no SDK, no game server).
##
## A room is an append-only UCI move list at /rooms/<CODE> plus two markers
## (created, guest). Host plays White, guest plays Black. Both clients run the
## same rules engine and validate every incoming move; the database rules make
## moves write-once and shape-checked, so the worst a hostile client can do is
## play chess badly.
##
## The integrator (main.gd) owns the board: it calls send_move() after its own
## committed moves and applies `remote_move` UCIs through the normal battle
## pipeline. Polling: one GET of the room JSON every POLL_S — a few KB/min,
## comfortably inside the free tier.

signal opponent_joined
signal remote_move(uci: String)
signal net_error(message: String)
## Both players voted rematch: a fresh game begins in the SAME room, colors
## swapped. The integrator resets its board when this fires.
signal rematch_started

const DB := "https://omeeganatra-5bf1c-default-rtdb.firebaseio.com"
const POLL_S := 1.2
## No 0/O or 1/I — codes get read aloud between friends.
const CODE_CHARS := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"

var room_code := ""
var is_host := false
var active := false

var _applied := 0          # plies already accounted for (ours and theirs)
var _guest_seen := false
var game_idx := 0          # which game of the room's series we are in
var _rematch_voted := false
var _poll_timer: Timer
var _poll_req: HTTPRequest
var _poll_in_flight := false


func _ready() -> void:
	_poll_timer = Timer.new()
	_poll_timer.wait_time = POLL_S
	_poll_timer.timeout.connect(_poll)
	add_child(_poll_timer)
	_poll_req = HTTPRequest.new()
	add_child(_poll_req)
	_poll_req.request_completed.connect(_on_poll_done)


## Create a room and start waiting. Returns the shareable 6-char code.
func host_game() -> String:
	room_code = ""
	for i in 6:
		room_code += CODE_CHARS[randi() % CODE_CHARS.length()]
	is_host = true
	active = true
	_applied = 0
	_guest_seen = false
	game_idx = 0
	_rematch_voted = false
	_put("/rooms/%s/created.json" % room_code, str(int(Time.get_unix_time_from_system())))
	_put("/rooms/%s/game.json" % room_code, "0", true)
	_poll_timer.start()
	return room_code


## Join an existing room by code. Emits opponent_joined on success (the host
## is by definition present) or net_error if the room does not exist.
func join_game(code: String) -> void:
	room_code = code.strip_edges().to_upper()
	is_host = false
	active = true
	_applied = 0
	var http := HTTPRequest.new()
	add_child(http)
	http.request_completed.connect(func(_r: int, rcode: int, _h: PackedStringArray, body: PackedByteArray) -> void:
		http.queue_free()
		var data: Variant = JSON.parse_string(body.get_string_from_utf8())
		if rcode == 200 and typeof(data) == TYPE_DICTIONARY:
			game_idx = int((data as Dictionary).get("game", 0))
			_rematch_voted = false
			_put("/rooms/%s/guest.json" % room_code, "true")
			_poll_timer.start()
			opponent_joined.emit()
		else:
			active = false
			net_error.emit("Room %s not found." % room_code))
	var err := http.request(DB + "/rooms/%s.json" % room_code)
	if err != OK:
		active = false
		net_error.emit("Could not reach the server.")


## Publish our own committed move. Counts it as applied so the poll never
## echoes it back to us.
func send_move(uci: String) -> void:
	if not active:
		return
	var ply := _applied
	_applied += 1
	_put("/rooms/%s/games/%d/moves/%d.json" % [room_code, game_idx, ply], "\"%s\"" % uci)


func leave() -> void:
	active = false
	is_host = false
	room_code = ""
	_applied = 0
	game_idx = 0
	_rematch_voted = false
	_poll_in_flight = false
	_poll_timer.stop()


## White alternates by game: the host opens the series, the guest opens the
## rematch, and so on.
func my_side_is_white() -> bool:
	return is_host == (game_idx % 2 == 0)


## Vote for a rematch (write-once per game per side). When the opponent's vote
## lands too, the poll fires rematch_started on both clients.
func request_rematch() -> void:
	if not active or _rematch_voted:
		return
	_rematch_voted = true
	var flag := "w" if my_side_is_white() else "b"
	_put("/rooms/%s/games/%d/rematch/%s.json" % [room_code, game_idx, flag], "true")


func _put(path: String, body: String, silent: bool = false) -> void:
	var http := HTTPRequest.new()
	add_child(http)
	http.request_completed.connect(func(_r: int, rcode: int, _h: PackedStringArray, _b: PackedByteArray) -> void:
		http.queue_free()
		if rcode != 200 and active and not silent:
			net_error.emit("Network write failed (%d)." % rcode))
	var err := http.request(DB + path, ["Content-Type: application/json"],
		HTTPClient.METHOD_PUT, body)
	if err != OK and active:
		net_error.emit("Could not reach the server.")


func _poll() -> void:
	if not active or _poll_in_flight:
		return
	# (Tracked with our own flag: HTTPRequest keeps its connection alive
	# between requests, so its client status never returns to DISCONNECTED.)
	if _poll_req.request(DB + "/rooms/%s.json" % room_code) == OK:
		_poll_in_flight = true


func _on_poll_done(_r: int, rcode: int, _h: PackedStringArray, body: PackedByteArray) -> void:
	_poll_in_flight = false
	if not active or rcode != 200:
		return
	var data: Variant = JSON.parse_string(body.get_string_from_utf8())
	if typeof(data) != TYPE_DICTIONARY:
		return
	if is_host and not _guest_seen and bool((data as Dictionary).get("guest", false)):
		_guest_seen = true
		opponent_joined.emit()
	# Locate the CURRENT game's node (RTDB may serve `games` as an array).
	var games: Variant = (data as Dictionary).get("games", null)
	var gnode: Variant = null
	if typeof(games) == TYPE_ARRAY and game_idx < (games as Array).size():
		gnode = (games as Array)[game_idx]
	elif typeof(games) == TYPE_DICTIONARY:
		gnode = (games as Dictionary).get(str(game_idx), null)
	# Rematch handshake: both votes in -> next game of the series, colors swap.
	if typeof(gnode) == TYPE_DICTIONARY:
		var rem: Variant = (gnode as Dictionary).get("rematch", null)
		if typeof(rem) == TYPE_DICTIONARY and (rem as Dictionary).get("w", false) \
				and (rem as Dictionary).get("b", false):
			game_idx += 1
			_applied = 0
			_rematch_voted = false
			_put("/rooms/%s/game.json" % room_code, str(game_idx), true)
			rematch_started.emit()
			return
	# Deliver any plies beyond what we have, in order. Our own writes were
	# pre-counted in send_move, so only the opponent's moves surface here.
	# NOTE: RTDB serves dense integer-keyed objects back as JSON ARRAYS
	# ({"0":"e2e4"} comes back as ["e2e4"]), so both shapes must be handled.
	var moves: Variant = null
	if typeof(gnode) == TYPE_DICTIONARY:
		moves = (gnode as Dictionary).get("moves", null)
	if typeof(moves) == TYPE_ARRAY:
		var arr := moves as Array
		while _applied < arr.size() and arr[_applied] != null:
			var uci_a := str(arr[_applied])
			_applied += 1
			remote_move.emit(uci_a)
	elif typeof(moves) == TYPE_DICTIONARY:
		while (moves as Dictionary).has(str(_applied)):
			var uci_d := str((moves as Dictionary)[str(_applied)])
			_applied += 1
			remote_move.emit(uci_d)
