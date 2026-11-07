class_name CoachPanel
extends CanvasLayer

## In-code coaching card that reviews a single move via a CoachReport.
##
## Built entirely in code (no .tscn). Instantiate via CoachPanel.new(), add it to
## the tree, and drive it with the awaitable present() coroutine:
##
##     var panel := CoachPanel.new()
##     add_child(panel)
##     await panel.present(report)   # shows the card, waits for "Continue", hides
##
## The card sits toward the BOTTOM of the screen so the 3D board stays visible
## above it, but its background swallows taps so the board can't be poked while a
## coaching card is open. A "Show best move" button (shown only when there is a
## distinct better move) emits `show_best_requested` so the integrator can draw
## the suggestion indicator on Board3D.
##
## Public API:
##   func present(report: CoachReport) -> void   # awaitable; resolves on Continue
##   signal show_best_requested                   # tap "Show best move"
##   func is_open() -> bool

## Emitted when the player taps "Show best move".
signal show_best_requested

## Internal: emitted by the Continue button to resolve present().
signal _continue_pressed

# The bottom-anchored container, kept so the safe-area inset can be re-applied.
var _safe_anchor: MarginContainer = null

# Draw above the 3D board and normal HUD, but the integrator's game-over overlay
# (layer 128) should still win, so stay just below that.
const _LAYER: int = 110

# Design margins (left, top, right, bottom) before the safe-area inset.
const _ANCHOR_MARGINS := Vector4(24, 24, 24, 40)

# Phone-friendly sizing.
const _BADGE_FONT: int = 40
const _BODY_FONT: int = 28
const _EVAL_FONT: int = 34
const _BTN_MIN_HEIGHT: float = 96.0
const _BTN_FONT: int = 30

# Card palette.
const _SCRIM_COLOR: Color = Color(0.0, 0.0, 0.0, 0.35)
const _CARD_COLOR: Color = Color(0.09, 0.11, 0.16, 0.98)
const _CARD_BORDER: Color = Color(0.30, 0.36, 0.52, 0.9)
const _BODY_COLOR: Color = Color(0.90, 0.93, 0.99, 1.0)
const _MUTED_COLOR: Color = Color(0.72, 0.77, 0.88, 1.0)
const _BADGE_TEXT_COLOR: Color = Color(0.05, 0.06, 0.09, 1.0)

# Continue button palette.
const _BTN_COLOR: Color = Color(0.20, 0.44, 0.86, 1.0)
const _BTN_HOVER: Color = Color(0.28, 0.53, 0.95, 1.0)
const _BTN_PRESSED: Color = Color(0.15, 0.34, 0.70, 1.0)
const _BTN_TEXT: Color = Color(0.98, 0.99, 1.0, 1.0)

# Secondary ("Show best move") button palette.
const _BTN2_COLOR: Color = Color(0.18, 0.20, 0.28, 1.0)
const _BTN2_HOVER: Color = Color(0.24, 0.27, 0.37, 1.0)
const _BTN2_PRESSED: Color = Color(0.13, 0.15, 0.21, 1.0)
const _BTN2_TEXT: Color = Color(0.90, 0.93, 0.99, 1.0)

# Classification -> badge color.
const _COLOR_GREEN: Color = Color(0.24, 0.72, 0.38, 1.0)
const _COLOR_YELLOW: Color = Color(0.92, 0.78, 0.22, 1.0)
const _COLOR_ORANGE: Color = Color(0.95, 0.55, 0.18, 1.0)
const _COLOR_RED: Color = Color(0.88, 0.26, 0.24, 1.0)
const _COLOR_BLUE: Color = Color(0.24, 0.55, 0.92, 1.0)

# Nodes.
var _scrim: Control
var _card: PanelContainer
var _badge: Label
var _eval_label: Label
var _best_label: Label
var _explanation_label: Label
var _show_best_button: Button
var _continue_button: Button

var _is_open: bool = false


func _ready() -> void:
	layer = _LAYER
	_build_ui()
	hide()


func _build_ui() -> void:
	# Full-rect scrim: kept toward transparent so the board reads through, but it
	# STILL swallows taps so nothing reaches the board behind the coaching card.
	_scrim = Control.new()
	_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_scrim)

	var scrim_bg: ColorRect = ColorRect.new()
	scrim_bg.color = _SCRIM_COLOR
	scrim_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scrim.add_child(scrim_bg)

	# Anchor the card to the BOTTOM so the board stays visible above it.
	var anchor: MarginContainer = MarginContainer.new()
	anchor.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	anchor.grow_vertical = Control.GROW_DIRECTION_BEGIN
	anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Design margins plus the device safe area, so the Continue button clears the
	# home indicator on iPhone. No-op on desktop. Re-applied on resize/rotation.
	_safe_anchor = anchor
	SafeArea.apply(anchor, _ANCHOR_MARGINS)
	_scrim.add_child(anchor)
	get_viewport().size_changed.connect(_refresh_safe_area)

	_card = PanelContainer.new()
	_card.mouse_filter = Control.MOUSE_FILTER_STOP
	var card_style: StyleBoxFlat = StyleBoxFlat.new()
	card_style.bg_color = _CARD_COLOR
	card_style.set_corner_radius_all(28)
	card_style.set_border_width_all(3)
	card_style.border_color = _CARD_BORDER
	card_style.set_content_margin_all(32)
	card_style.shadow_color = Color(0, 0, 0, 0.5)
	card_style.shadow_size = 22
	_card.add_theme_stylebox_override("panel", card_style)
	anchor.add_child(_card)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 22)
	_card.add_child(vbox)

	# --- Classification badge (color-coded pill). ---
	_badge = Label.new()
	_badge.add_theme_font_size_override("font_size", _BADGE_FONT)
	_badge.add_theme_color_override("font_color", _BADGE_TEXT_COLOR)
	_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_badge.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var badge_style: StyleBoxFlat = StyleBoxFlat.new()
	badge_style.bg_color = _COLOR_BLUE
	badge_style.set_corner_radius_all(18)
	badge_style.set_content_margin_all(14)
	badge_style.content_margin_left = 28
	badge_style.content_margin_right = 28
	_badge.add_theme_stylebox_override("normal", badge_style)
	# Left-align the pill (don't stretch full width).
	var badge_row: HBoxContainer = HBoxContainer.new()
	badge_row.add_child(_badge)
	vbox.add_child(badge_row)

	# --- Eval swing. ---
	_eval_label = Label.new()
	_eval_label.add_theme_font_size_override("font_size", _EVAL_FONT)
	_eval_label.add_theme_color_override("font_color", _BODY_COLOR)
	vbox.add_child(_eval_label)

	# --- Best move line. ---
	_best_label = Label.new()
	_best_label.add_theme_font_size_override("font_size", _BODY_FONT)
	_best_label.add_theme_color_override("font_color", _MUTED_COLOR)
	vbox.add_child(_best_label)

	# --- Explanation (wrapped). ---
	_explanation_label = Label.new()
	_explanation_label.add_theme_font_size_override("font_size", _BODY_FONT)
	_explanation_label.add_theme_color_override("font_color", _BODY_COLOR)
	_explanation_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_explanation_label.custom_minimum_size = Vector2(0, 0)
	vbox.add_child(_explanation_label)

	# --- Buttons row. ---
	var btn_row: VBoxContainer = VBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 16)
	vbox.add_child(btn_row)

	_show_best_button = Button.new()
	_show_best_button.text = "Show best move"
	_show_best_button.custom_minimum_size = Vector2(0, _BTN_MIN_HEIGHT)
	_show_best_button.add_theme_font_size_override("font_size", _BTN_FONT)
	_style_button(_show_best_button, _BTN2_COLOR, _BTN2_HOVER, _BTN2_PRESSED, _BTN2_TEXT)
	_show_best_button.pressed.connect(_on_show_best_pressed)
	btn_row.add_child(_show_best_button)

	_continue_button = Button.new()
	_continue_button.text = "Continue"
	_continue_button.custom_minimum_size = Vector2(0, _BTN_MIN_HEIGHT)
	_continue_button.add_theme_font_size_override("font_size", _BTN_FONT)
	_style_button(_continue_button, _BTN_COLOR, _BTN_HOVER, _BTN_PRESSED, _BTN_TEXT)
	_continue_button.pressed.connect(_on_continue_pressed)
	btn_row.add_child(_continue_button)


func _style_button(btn: Button, base: Color, hover: Color, pressed: Color, text: Color) -> void:
	for state in ["normal", "hover", "pressed", "focus"]:
		var sb: StyleBoxFlat = StyleBoxFlat.new()
		match state:
			"hover":
				sb.bg_color = hover
			"pressed":
				sb.bg_color = pressed
			_:
				sb.bg_color = base
		sb.set_corner_radius_all(20)
		sb.set_content_margin_all(18)
		btn.add_theme_stylebox_override(state, sb)
	btn.add_theme_color_override("font_color", text)
	btn.add_theme_color_override("font_hover_color", text)
	btn.add_theme_color_override("font_pressed_color", text)
	btn.add_theme_color_override("font_focus_color", text)


# --- Public API ------------------------------------------------------------

## Show the coaching card for `report`, wait for the player to tap Continue,
## then hide and return. Awaitable coroutine.
func present(report: CoachReport) -> void:
	_populate(report)
	_is_open = true
	show()
	await _continue_pressed
	_is_open = false
	hide()


func is_open() -> bool:
	return _is_open


# --- Rendering -------------------------------------------------------------

func _populate(report: CoachReport) -> void:
	# Badge text + color from classification.
	var headline: String = report.headline
	if headline.is_empty():
		headline = _default_headline(report.classification)
	_badge.text = headline
	var badge_style: StyleBox = _badge.get_theme_stylebox("normal")
	if badge_style is StyleBoxFlat:
		(badge_style as StyleBoxFlat).bg_color = _classification_color(report.classification)

	# Eval swing, expressed from the mover's perspective.
	_eval_label.text = _format_eval(report)

	# Best move line. If a played move exists and it wasn't the best, coach it
	# as "Better was <best>"; otherwise just name the engine's best move.
	var best_uci: String = report.best_move_uci
	if best_uci.is_empty() and report.best_move != null:
		best_uci = report.best_move.to_uci()

	var played_is_best: bool = _played_is_best(report)
	if best_uci.is_empty():
		_best_label.visible = false
	else:
		_best_label.visible = true
		if report.played_move != null and not played_is_best:
			_best_label.text = "Better was %s" % best_uci
		else:
			_best_label.text = "Best move: %s" % best_uci

	# Explanation.
	if report.explanation.is_empty():
		_explanation_label.visible = false
	else:
		_explanation_label.visible = true
		_explanation_label.text = report.explanation

	# "Show best move" only makes sense when there's a distinct better move to
	# point at on the board (a played move that wasn't already the best one).
	var offer_show_best: bool = (
		report.best_move != null
		and report.played_move != null
		and not played_is_best
	)
	_show_best_button.visible = offer_show_best


## Format the eval swing as pawns from the mover's perspective.
## A best/no-loss move shows "Best move"; otherwise the loss is shown negative,
## e.g. loss 230 -> "-2.3".
func _format_eval(report: CoachReport) -> String:
	if report.classification == "hint":
		# Pre-move hint: no played move, so no swing to report.
		return "Coach hint"
	if report.loss <= 0:
		return "Best move  (no loss)"
	var pawns: float = float(report.loss) / 100.0
	return "Eval swing: -%0.1f" % pawns


func _played_is_best(report: CoachReport) -> bool:
	if report.played_move == null or report.best_move == null:
		return false
	return (
		report.played_move.from == report.best_move.from
		and report.played_move.to == report.best_move.to
		and report.played_move.promotion == report.best_move.promotion
	)


func _classification_color(classification: String) -> Color:
	match classification:
		"best", "good":
			return _COLOR_GREEN
		"inaccuracy":
			return _COLOR_YELLOW
		"mistake":
			return _COLOR_ORANGE
		"blunder":
			return _COLOR_RED
		"hint":
			return _COLOR_BLUE
		_:
			return _COLOR_BLUE


func _default_headline(classification: String) -> String:
	match classification:
		"best":
			return "Best move!"
		"good":
			return "Good move"
		"inaccuracy":
			return "Inaccuracy"
		"mistake":
			return "Mistake"
		"blunder":
			return "Blunder"
		"hint":
			return "Hint"
		_:
			return "Review"


# --- Signal handlers -------------------------------------------------------

func _on_show_best_pressed() -> void:
	show_best_requested.emit()


func _on_continue_pressed() -> void:
	_continue_pressed.emit()


## Re-inset the card when the viewport changes (rotation, split view).
func _refresh_safe_area() -> void:
	if is_instance_valid(_safe_anchor):
		SafeArea.apply(_safe_anchor, _ANCHOR_MARGINS)
