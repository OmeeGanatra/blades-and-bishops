class_name GameOverlay
extends CanvasLayer

## End-of-game result overlay + brief "check" vignette pulse.
## Built entirely in code (no .tscn). Instantiate via GameOverlay.new().
## The integrator connects `rematch_requested` to start a new game.

signal rematch_requested

# Layering: sit above the 3D scene / board UI.
const _LAYER: int = 128

# Colors.
const _DIM_COLOR: Color = Color(0.015, 0.01, 0.04, 0.74)
const _PANEL_COLOR: Color = Color(0.065, 0.06, 0.115, 0.96)
const _PANEL_BORDER: Color = Color(0.56, 0.43, 0.20, 0.9)
const _TITLE_COLOR: Color = Color(0.97, 0.94, 0.86, 1.0)
const _SUBTITLE_COLOR: Color = Color(0.78, 0.74, 0.68, 1.0)
const _BTN_COLOR: Color = Color(0.42, 0.31, 0.13, 1.0)
const _BTN_HOVER: Color = Color(0.52, 0.39, 0.16, 1.0)
const _BTN_PRESSED: Color = Color(0.55, 0.28, 0.14, 1.0)
const _BTN_TEXT: Color = Color(1.0, 0.94, 0.80, 1.0)
const _VIGNETTE_COLOR: Color = Color(0.85, 0.08, 0.10, 1.0)

const _VIGNETTE_PEAK_ALPHA: float = 0.42

# Nodes.
var _dim: ColorRect
var _panel_wrap: Control
var _panel: PanelContainer
var _title_label: Label
var _subtitle_label: Label
var _rematch_button: Button
var _vignette: ColorRect

var _result_shown: bool = false
var _check_tween: Tween


func _ready() -> void:
	layer = _LAYER

	# --- Background dim (blocks taps to the board when result is up). ---
	_dim = ColorRect.new()
	_dim.color = _DIM_COLOR
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_dim.visible = false
	add_child(_dim)

	# --- Centered result panel wrapper (fills screen, centers panel). ---
	_panel_wrap = Control.new()
	_panel_wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	_panel_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel_wrap.visible = false
	add_child(_panel_wrap)

	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel_wrap.add_child(center)

	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.custom_minimum_size = Vector2(560, 0)
	var panel_style: StyleBoxFlat = StyleBoxFlat.new()
	panel_style.bg_color = _PANEL_COLOR
	panel_style.set_corner_radius_all(28)
	panel_style.set_border_width_all(3)
	panel_style.border_color = _PANEL_BORDER
	panel_style.set_content_margin_all(44)
	panel_style.shadow_color = Color(0, 0, 0, 0.5)
	panel_style.shadow_size = 24
	_panel.add_theme_stylebox_override("panel", panel_style)
	center.add_child(_panel)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 28)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	_panel.add_child(vbox)

	# Title.
	_title_label = Label.new()
	_title_label.text = ""
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_title_label.theme_type_variation = "TitleLabel"
	_title_label.add_theme_font_size_override("font_size", 64)
	_title_label.add_theme_color_override("font_color", _TITLE_COLOR)
	vbox.add_child(_title_label)

	# Subtitle.
	_subtitle_label = Label.new()
	_subtitle_label.text = ""
	_subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_subtitle_label.add_theme_font_size_override("font_size", 30)
	_subtitle_label.add_theme_color_override("font_color", _SUBTITLE_COLOR)
	vbox.add_child(_subtitle_label)

	# Spacer.
	var spacer: Control = Control.new()
	spacer.custom_minimum_size = Vector2(0, 12)
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(spacer)

	# Rematch button.
	_rematch_button = Button.new()
	_rematch_button.text = "Rematch"
	_rematch_button.custom_minimum_size = Vector2(320, 96)
	_rematch_button.focus_mode = Control.FOCUS_ALL
	_rematch_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_rematch_button.add_theme_font_size_override("font_size", 48)
	_rematch_button.add_theme_color_override("font_color", _BTN_TEXT)
	_rematch_button.add_theme_color_override("font_hover_color", _BTN_TEXT)
	_rematch_button.add_theme_color_override("font_pressed_color", _BTN_TEXT)
	_rematch_button.add_theme_color_override("font_focus_color", _BTN_TEXT)
	_style_button(_rematch_button)
	_rematch_button.pressed.connect(_on_rematch_pressed)
	vbox.add_child(_rematch_button)

	# --- Check vignette (full-screen red flash, never blocks input). ---
	_vignette = ColorRect.new()
	_vignette.color = Color(_VIGNETTE_COLOR.r, _VIGNETTE_COLOR.g, _VIGNETTE_COLOR.b, 0.0)
	_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vignette.visible = true
	add_child(_vignette)


func _style_button(btn: Button) -> void:
	var normal: StyleBoxFlat = StyleBoxFlat.new()
	normal.bg_color = _BTN_COLOR
	normal.set_corner_radius_all(20)
	normal.set_content_margin_all(18)
	btn.add_theme_stylebox_override("normal", normal)

	var hover: StyleBoxFlat = normal.duplicate() as StyleBoxFlat
	hover.bg_color = _BTN_HOVER
	btn.add_theme_stylebox_override("hover", hover)

	var pressed: StyleBoxFlat = normal.duplicate() as StyleBoxFlat
	pressed.bg_color = _BTN_PRESSED
	btn.add_theme_stylebox_override("pressed", pressed)

	var focus: StyleBoxFlat = normal.duplicate() as StyleBoxFlat
	focus.set_border_width_all(3)
	focus.border_color = _BTN_TEXT
	btn.add_theme_stylebox_override("focus", focus)


func _on_rematch_pressed() -> void:
	rematch_requested.emit()


## Fade/pop in the result panel with the given text; dim the background.
func show_result(title: String, subtitle: String) -> void:
	_title_label.text = title
	_subtitle_label.text = subtitle
	_result_shown = true

	_dim.visible = true
	_panel_wrap.visible = true

	# Reset animated state.
	_dim.modulate = Color(1, 1, 1, 0)
	_panel.pivot_offset = _panel.size * 0.5
	_panel.scale = Vector2(0.8, 0.8)
	_panel.modulate = Color(1, 1, 1, 0)

	var tween: Tween = create_tween()
	tween.set_parallel(true)
	tween.tween_property(_dim, "modulate:a", 1.0, 0.22).set_ease(Tween.EASE_OUT)
	tween.tween_property(_panel, "modulate:a", 1.0, 0.26).set_ease(Tween.EASE_OUT)
	tween.tween_property(_panel, "scale", Vector2.ONE, 0.30) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)

	# Recompute pivot after layout settles so the pop is centered.
	tween.chain().tween_callback(_recenter_panel_pivot)

	_rematch_button.grab_focus.call_deferred()


func _recenter_panel_pivot() -> void:
	_panel.pivot_offset = _panel.size * 0.5


## Hide the panel + undim.
func hide_result() -> void:
	_result_shown = false
	_dim.visible = false
	_panel_wrap.visible = false


## Briefly flash the red vignette. Non-blocking; safe to call repeatedly.
func pulse_check() -> void:
	if _vignette == null:
		return
	if _check_tween != null and _check_tween.is_valid():
		_check_tween.kill()

	# Snap to transparent, then pulse up and back down (~0.5s total).
	_vignette.color.a = 0.0
	_check_tween = create_tween()
	_check_tween.tween_property(_vignette, "color:a", _VIGNETTE_PEAK_ALPHA, 0.16) \
		.set_ease(Tween.EASE_OUT)
	_check_tween.tween_property(_vignette, "color:a", 0.0, 0.34) \
		.set_ease(Tween.EASE_IN)


## Whether the result panel is currently displayed.
func is_result_shown() -> bool:
	return _result_shown
