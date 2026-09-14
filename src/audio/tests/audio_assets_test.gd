extends SceneTree
## Guards the audio drop-in contract: every cue the Audio autoload looks for must
## resolve to a real, audible stream, and the committed source .wav must match the
## format assets/audio/README.md asks for (mono, 16-bit PCM, 44.1 kHz, short).
##
## Checks the source file as well as the imported resource, because Godot's WAV
## importer re-encodes to QOA by default — so the imported stream's format says
## nothing about what was actually committed.
## Run: godot --headless --script src/audio/tests/audio_assets_test.gd

var _passed := 0
var _failed := 0


func _check(cond: bool, name: String) -> void:
	if cond:
		_passed += 1
		print("PASS: ", name)
	else:
		_failed += 1
		print("FAIL: ", name)


## Walk the RIFF chunks so a differently-laid-out file from a real sound designer
## still parses, rather than assuming the canonical 44-byte header.
func _wav_info(os_path: String) -> Dictionary:
	var f := FileAccess.open(os_path, FileAccess.READ)
	if f == null:
		return {}
	if f.get_buffer(4).get_string_from_ascii() != "RIFF":
		return {}
	f.get_32()
	if f.get_buffer(4).get_string_from_ascii() != "WAVE":
		return {}
	var info: Dictionary = {}
	while f.get_position() + 8 <= f.get_length():
		var cid := f.get_buffer(4).get_string_from_ascii()
		var csize := f.get_32()
		var next: int = f.get_position() + csize + (csize % 2)
		if cid == "fmt ":
			f.get_16()
			info["channels"] = f.get_16()
			info["rate"] = f.get_32()
			f.get_32()
			f.get_16()
			info["bits"] = f.get_16()
		elif cid == "data":
			var buf := f.get_buffer(mini(csize, 2000000))
			var peak := 0
			var i := 0
			while i + 1 < buf.size():
				peak = maxi(peak, absi(buf.decode_s16(i)))
				i += 2
			info["peak"] = peak
		f.seek(next)
	f.close()
	return info


func _initialize() -> void:
	# Mirrors AudioManager.SFX_NAMES — the cues main.gd actually fires.
	for n in ["ui", "select", "move", "capture", "check", "checkmate",
			"land", "whoosh", "impact_metal", "impact_stone", "impact_trample",
			"impact_magic", "impact_arcane", "clash", "battle_drums",
			"victory", "defeat"]:
		var path := "res://assets/audio/%s.wav" % n
		if not ResourceLoader.exists(path):
			_check(false, "%s.wav exists" % n)
			continue
		var w := load(path) as AudioStreamWAV
		if w == null:
			_check(false, "%s.wav loads as an audio stream" % n)
			continue
		var dur: float = w.get_length()
		_check(dur > 0.02 and dur <= 2.0, "%s: %.2fs — short and non-empty" % [n, dur])
		_check(not w.stereo, "%s: mono" % n)
		_check(w.mix_rate == 44100, "%s: 44.1 kHz" % n)

		var src := _wav_info(ProjectSettings.globalize_path(path))
		if src.is_empty():
			_check(false, "%s: source .wav parses as RIFF/WAVE" % n)
			continue
		_check(int(src.get("channels", 0)) == 1, "%s: source is mono" % n)
		_check(int(src.get("bits", 0)) == 16, "%s: source is 16-bit PCM" % n)
		_check(int(src.get("rate", 0)) == 44100, "%s: source is 44.1 kHz" % n)
		# Silence would load and import fine but play nothing at all.
		var peak: int = int(src.get("peak", 0))
		_check(peak > 3000, "%s: carries signal (peak %d/32767)" % [n, peak])
		# Authored at a consistent moderate level, per the README.
		_check(peak <= 31000, "%s: leaves headroom (peak %d/32767)" % [n, peak])

	# Music is optional in the contract but, once present, must be a long,
	# quiet, loopable bed rather than another one-shot cue.
	var mpath := ""
	for ext in ["ogg", "wav"]:
		var cand := "res://assets/audio/music.%s" % ext
		if ResourceLoader.exists(cand):
			mpath = cand
			break
	_check(mpath != "", "music asset present (music.ogg or music.wav)")
	if mpath != "":
		var m: Resource = load(mpath)
		var len_s: float = 0.0
		if m is AudioStream:
			len_s = (m as AudioStream).get_length()
		_check(len_s >= 8.0, "music is a long bed, not a cue (%.1fs)" % len_s)
		# AudioManager._load_music forces looping on whichever type it gets, so
		# both branches must actually be loopable.
		if m is AudioStreamWAV:
			var w := m as AudioStreamWAV
			_check(not w.stereo, "music: mono")
			_check(w.mix_rate == 44100, "music: 44.1 kHz")
			w.loop_mode = AudioStreamWAV.LOOP_FORWARD
			_check(w.loop_mode == AudioStreamWAV.LOOP_FORWARD, "music: WAV accepts LOOP_FORWARD")
		elif m is AudioStreamOggVorbis:
			var o := m as AudioStreamOggVorbis
			o.loop = true
			_check(o.loop, "music: Ogg accepts loop")
			# Vorbis frames can't be peak-checked the way PCM can, so verify the
			# container is real and the payload is a bed rather than a stub.
			var f := FileAccess.open(ProjectSettings.globalize_path(mpath), FileAccess.READ)
			if f == null:
				_check(false, "music: Ogg file is readable")
			else:
				var magic := f.get_buffer(4).get_string_from_ascii()
				var size := f.get_length()
				f.close()
				_check(magic == "OggS", "music: valid Ogg container")
				_check(size > 50000 and size < 5000000,
					"music: %d KB — encoded, not a stub or an unencoded dump" % (size / 1024))
		else:
			_check(false, "music: is a type AudioManager knows how to loop")
		# Only a PCM source can be peak-checked here; the Ogg branch above covers
		# the encoded case instead.
		var src := _wav_info(ProjectSettings.globalize_path(mpath))
		if not src.is_empty():
			var peak: int = int(src.get("peak", 0))
			_check(peak > 3000, "music: carries signal (peak %d/32767)" % peak)
			# It has to sit under the SFX, which peak up to ~0.90 full scale.
			_check(peak <= 23000, "music: mixed below the SFX (peak %d/32767)" % peak)

	print("=== %d passed, %d failed ===" % [_passed, _failed])
	if _failed == 0:
		print("ALL AUDIO ASSET TESTS PASSED")
	quit(1 if _failed > 0 else 0)
