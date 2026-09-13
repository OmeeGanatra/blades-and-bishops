extends Node
## Haptics — the Haptics autoload singleton. Thin wrapper over
## Input.vibrate_handheld, gated by Settings.haptics_enabled.
##
## Input.vibrate_handheld is a no-op on desktop/unsupported platforms, so this
## is safe to call unconditionally from gameplay code on any platform.

const DURATIONS := {
	"select": 12,
	"move": 18,
	"impact": 35,
	"error": 45,
	"ui": 10,
}


func pulse(kind: String) -> void:
	if Settings and not Settings.haptics_enabled:
		return
	var ms: int = DURATIONS.get(kind, 15)
	Input.vibrate_handheld(ms)
