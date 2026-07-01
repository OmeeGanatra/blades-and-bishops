class_name PromotionPicker
extends CanvasLayer

## In-code pawn-promotion chooser UI.
##
## Usage from the integrator (awaitable coroutine):
##     var picker := PromotionPicker.new()
##     add_child(picker)
##     var piece_type: int = await picker.pick(ChessTypes.PieceColor.WHITE)
##     # piece_type is one of ChessTypes.Piece.{QUEEN, ROOK, BISHOP, KNIGHT}
##
## The whole UI is built in _ready() (no .tscn). It starts hidden, dims and
## blocks input to the board behind it while shown, and resolves via an internal
## '_picked' signal emitted from each button's pressed handler.

## Emitted when the player taps a piece. Carries the chosen ChessTypes.Piece.
signal _picked(piece_type: int)

const _BTN_MIN_SIZE: float = 96.0
const _BTN_SPACING: float = 16.0

# The four promotable pieces, in a natural strength order.
# Each entry: [ChessTypes.Piece value, white glyph, black glyph, label].
const _OPTIONS: Array = [
	[ChessTypes.Piece.QUEEN, "♕", "♛", "Queen"],
	[ChessTypes.Piece.ROOK, "♖", "♜", "Rook"],
	[ChessTypes.Piece.BISHOP, "♗", "♝", "Bishop"],
	[ChessTypes.Piece.KNIGHT, "♘", "♞", "Knight"],
]

var _dimmer: ColorRect
var _row: HBoxContainer
var _buttons: Array[Button] = []
var _is_showing: bool = false


func _ready() -> void:
	# Draw above the 3D board / normal UI.
	layer = 100
	_build_ui()
	hide_picker()


func _build_ui() -> void:
	# Full-rect background that dims the scene and swallows all mouse input so
	# clicks never reach the board behind it.
	_dimmer = ColorRect.new()
	_dimmer.color = Color(0.0, 0.0, 0.0, 0.6)
	_dimmer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dimmer.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_dimmer)

	# Center the whole content block.
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dimmer.add_child(center)

	# Vertical stack: title + button row.
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 20)
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(col)

	var title := Label.new()
	title.text = "Promote pawn to:"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", Color(1, 1, 1))
	col.add_child(title)

	_row = HBoxContainer.new()
	_row.add_theme_constant_override("separation", int(_BTN_SPACING))
	_row.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(_row)

	for opt in _OPTIONS:
		var piece_type: int = opt[0]
		var btn := _make_button(opt)
		btn.pressed.connect(_on_option_pressed.bind(piece_type))
		_row.add_child(btn)
		_buttons.append(btn)


func _make_button(opt: Array) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(_BTN_MIN_SIZE + 24.0, _BTN_MIN_SIZE + 40.0)
	btn.focus_mode = Control.FOCUS_ALL
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.clip_text = false

	# Compose glyph + text label stacked vertically inside the button so we get a
	# large chess glyph plus a readable text fallback.
	var inner := VBoxContainer.new()
	inner.name = "Inner"
	inner.alignment = BoxContainer.ALIGNMENT_CENTER
	inner.add_theme_constant_override("separation", 4)
	inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(inner)

	var glyph := Label.new()
	glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	glyph.add_theme_font_size_override("font_size", 56)
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glyph.name = "Glyph"
	inner.add_child(glyph)

	var label := Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 18)
	label.text = String(opt[3])
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.name = "Label"
	inner.add_child(label)

	return btn


## Awaitable: show the picker styled for `color`, wait for a tap, hide, and
## return the chosen ChessTypes.Piece value. Returns QUEEN as a safe default if
## called while already showing (robustness guard).
func pick(color: int) -> int:
	if _is_showing:
		# Already showing — ignore the re-entrant call and return a safe default
		# rather than hanging forever awaiting a second signal.
		return ChessTypes.Piece.QUEEN

	_is_showing = true
	_style_for_color(color)
	_show_picker()

	var chosen: int = await _picked

	hide_picker()
	_is_showing = false
	return chosen


func _style_for_color(color: int) -> void:
	var is_white: bool = color == ChessTypes.PieceColor.WHITE
	var glyph_col: Color = Color(0.97, 0.97, 0.97) if is_white else Color(0.10, 0.10, 0.12)
	var btn_bg: Color = Color(0.20, 0.22, 0.26) if is_white else Color(0.78, 0.78, 0.82)
	var text_col: Color = Color(0.9, 0.9, 0.92) if is_white else Color(0.12, 0.12, 0.14)

	for i in _OPTIONS.size():
		var opt: Array = _OPTIONS[i]
		var btn: Button = _buttons[i]
		var glyph: Label = btn.get_node("Inner/Glyph") as Label
		var label: Label = btn.get_node("Inner/Label") as Label
		glyph.text = String(opt[1]) if is_white else String(opt[2])
		glyph.add_theme_color_override("font_color", glyph_col)
		label.add_theme_color_override("font_color", text_col)
		_apply_button_bg(btn, btn_bg)


func _apply_button_bg(btn: Button, bg: Color) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = bg
	normal.set_corner_radius_all(12)
	normal.set_content_margin_all(8)

	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = bg.lightened(0.12)

	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = bg.darkened(0.12)

	var focus := StyleBoxFlat.new()
	focus.bg_color = Color(0, 0, 0, 0)
	focus.set_corner_radius_all(12)
	focus.set_border_width_all(3)
	focus.border_color = Color(0.98, 0.82, 0.25)

	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("focus", focus)


func _on_option_pressed(piece_type: int) -> void:
	_picked.emit(piece_type)


func _show_picker() -> void:
	visible = true
	# Give the first button keyboard/controller focus for accessibility.
	if not _buttons.is_empty():
		_buttons[0].grab_focus()


func hide_picker() -> void:
	visible = false


func is_showing() -> bool:
	return _is_showing
