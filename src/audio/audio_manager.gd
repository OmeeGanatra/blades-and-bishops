extends Node
## Audio — the Audio autoload singleton. Plays UI/gameplay SFX and looped music.
##
## Drop-in convention (see assets/audio/README.md): a correctly-named file under
## res://assets/audio/ is used automatically; a missing file is a silent no-op
## (logged once) so the game is fully playable before any audio asset exists.
##
## Respects the Settings autoload: SFX/music calls are no-ops when disabled, and
## volume tracks sfx_volume/music_volume live via Settings.changed.

const SFX_NAMES := ["ui", "select", "move", "capture", "check", "checkmate",
	"land", "whoosh", "impact_metal", "impact_stone", "impact_trample",
	"impact_magic", "impact_arcane", "clash", "battle_drums", "victory", "defeat"]

# Per-attacker impact foley; anything unmapped (or missing on disk) falls back
# to the generic "capture" clang, so the battle is never silent.
const IMPACT_BY_ATTACKER := {
	ChessTypes.Piece.PAWN: "impact_metal",
	ChessTypes.Piece.KNIGHT: "impact_trample",
	ChessTypes.Piece.BISHOP: "impact_magic",
	ChessTypes.Piece.ROOK: "impact_stone",
	ChessTypes.Piece.QUEEN: "impact_arcane",
	ChessTypes.Piece.KING: "impact_metal",
}
const SFX_POOL_SIZE := 4

var _sfx_streams: Dictionary = {}       # name -> AudioStream (or null if missing)
var _warned_missing: Dictionary = {}    # name -> true, so we only log once each
var _sfx_pool: Array[AudioStreamPlayer] = []
var _next_pool_index: int = 0
var _music_player: AudioStreamPlayer
var _drums_player: AudioStreamPlayer
var _drums_tween: Tween


func _ready() -> void:
	for i in SFX_POOL_SIZE:
		var p := AudioStreamPlayer.new()
		p.bus = _bus_or_master("SFX")
		add_child(p)
		_sfx_pool.append(p)

	_music_player = AudioStreamPlayer.new()
	_music_player.bus = _bus_or_master("Music")
	add_child(_music_player)

	_drums_player = AudioStreamPlayer.new()
	_drums_player.bus = _bus_or_master("SFX")
	add_child(_drums_player)

	_preload_sfx()
	_load_music()

	if Settings:
		Settings.changed.connect(_apply_volumes)
	_apply_volumes()


func _bus_or_master(bus_name: String) -> String:
	if AudioServer.get_bus_index(bus_name) >= 0:
		return bus_name
	return "Master"


func _preload_sfx() -> void:
	for n in SFX_NAMES:
		var path := "res://assets/audio/%s.wav" % n
		_sfx_streams[n] = load(path) if ResourceLoader.exists(path) else null


func _load_music() -> void:
	for ext in ["ogg", "wav"]:
		var path := "res://assets/audio/music.%s" % ext
		if ResourceLoader.exists(path):
			var stream: AudioStream = load(path)
			# Force looping regardless of how the source file's loop points were
			# authored, so a plain non-looping export still loops seamlessly.
			if stream is AudioStreamWAV:
				(stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
			elif stream is AudioStreamOggVorbis:
				(stream as AudioStreamOggVorbis).loop = true
			_music_player.stream = stream
			return
	_music_player.stream = null


# ----------------------------------------------------------------------------
# Public API
# ----------------------------------------------------------------------------

func play_ui() -> void: play_sfx("ui")
func play_select() -> void: play_sfx("select")
func play_move() -> void: play_sfx("move")
func play_capture() -> void: play_sfx("capture")
func play_check() -> void: play_sfx("check")
func play_checkmate() -> void: play_sfx("checkmate")
func play_land() -> void: play_sfx("land")
func play_whoosh() -> void: play_sfx("whoosh")
func play_clash() -> void: play_sfx("clash")
func play_victory() -> void: play_sfx("victory")
func play_defeat() -> void: play_sfx("defeat")


## War drums under a battle: fade the loop in on start, out on stop.
func start_drums() -> void:
	if Settings and not Settings.sfx_enabled:
		return
	var stream: AudioStream = _sfx_streams.get("battle_drums", null)
	if stream == null:
		return
	if stream is AudioStreamWAV:
		(stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_FORWARD
	if _drums_tween != null and _drums_tween.is_valid():
		_drums_tween.kill()
	_drums_player.stream = stream
	_drums_player.volume_db = -30.0
	if not _drums_player.playing:
		_drums_player.play()
	_drums_tween = create_tween()
	_drums_tween.tween_property(_drums_player, "volume_db",
		_sfx_volume_db() - 7.0, 0.5)


func stop_drums() -> void:
	if not _drums_player.playing:
		return
	if _drums_tween != null and _drums_tween.is_valid():
		_drums_tween.kill()
	_drums_tween = create_tween()
	_drums_tween.tween_property(_drums_player, "volume_db", -34.0, 0.7)
	_drums_tween.tween_callback(_drums_player.stop)


## The attacker-appropriate impact voice for the battle's hit frame.
func play_impact(attacker_type: int) -> void:
	var name: String = IMPACT_BY_ATTACKER.get(attacker_type, "capture")
	if _sfx_streams.get(name, null) == null:
		name = "capture"
	play_sfx(name)


func play_sfx(name: String) -> void:
	if Settings and not Settings.sfx_enabled:
		return
	var stream: AudioStream = _sfx_streams.get(name, null)
	if stream == null:
		if not _warned_missing.has(name):
			_warned_missing[name] = true
			print("Audio: no SFX asset for '%s' yet (assets/audio/%s.wav) — skipping." % [name, name])
		return
	var player := _next_free_player()
	player.stream = stream
	player.volume_db = _sfx_volume_db()
	player.play()


func start_music() -> void:
	if _music_player.stream == null:
		return
	if Settings and not Settings.music_enabled:
		return
	_music_player.volume_db = _music_volume_db()
	if not _music_player.playing:
		_music_player.play()


func stop_music() -> void:
	_music_player.stop()


# ----------------------------------------------------------------------------
# Internals
# ----------------------------------------------------------------------------

func _next_free_player() -> AudioStreamPlayer:
	# Simple round-robin pool: rapid SFX (multiple captures in a row) don't cut
	# each other off, without needing per-sound polyphony bookkeeping.
	var p := _sfx_pool[_next_pool_index]
	_next_pool_index = (_next_pool_index + 1) % _sfx_pool.size()
	return p


func _sfx_volume_db() -> float:
	var v: float = Settings.sfx_volume if Settings else 0.8
	return linear_to_db(clampf(v, 0.0, 1.0)) if v > 0.0 else -80.0


func _music_volume_db() -> float:
	var v: float = Settings.music_volume if Settings else 0.5
	return linear_to_db(clampf(v, 0.0, 1.0)) if v > 0.0 else -80.0


func _apply_volumes() -> void:
	for p in _sfx_pool:
		p.volume_db = _sfx_volume_db()
	if Settings and not Settings.music_enabled:
		stop_music()
	_music_player.volume_db = _music_volume_db()
