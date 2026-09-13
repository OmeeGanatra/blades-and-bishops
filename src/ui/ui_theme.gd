class_name UiTheme
## Cohesive premium dark theme for the whole app, built entirely in code (no
## external font/image assets). Applied once, globally, via get_window().theme
## in main.gd so every Control (HUD, settings, coach panel, overlays, picker)
## inherits consistent styling without each screen re-implementing StyleBoxes.
##
## Palette: warm charcoal surfaces, a warm gold accent (echoes the ivory/obsidian
## board), desaturated status tints for the coach badges live in coach_panel.gd.

const BG := Color(0.11, 0.10, 0.12)
const SURFACE := Color(0.20, 0.185, 0.21, 0.97)
const SURFACE_RAISED := Color(0.27, 0.25, 0.28)
const BORDER := Color(0.46, 0.42, 0.36)
const ACCENT := Color(0.85, 0.68, 0.30)      # warm gold
const ACCENT_DIM := Color(0.58, 0.47, 0.24)
const TEXT := Color(0.96, 0.95, 0.92)
const TEXT_DIM := Color(0.72, 0.70, 0.68)
const DISABLED := Color(0.45, 0.43, 0.43)

static var _cached: Theme = null


static func build() -> Theme:
	if _cached != null:
		return _cached
	var t := Theme.new()

	t.set_default_font_size(28)
	t.set_type_variation("TitleLabel", "Label")
	t.set_font_size("font_size", "TitleLabel", 44)
	t.set_color("font_color", "TitleLabel", TEXT)

	t.set_type_variation("SectionLabel", "Label")
	t.set_font_size("font_size", "SectionLabel", 24)
	t.set_color("font_color", "SectionLabel", ACCENT)

	_style_label(t)
	_style_button(t)
	_style_check_button(t)
	_style_slider(t)
	_style_option_button(t)
	_style_panel(t)

	_cached = t
	return t


static func _sb(color: Color, radius: int = 14, border: int = 0, border_color: Color = BORDER) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	sb.set_corner_radius_all(radius)
	sb.set_border_width_all(border)
	sb.border_color = border_color
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	sb.content_margin_top = 16
	sb.content_margin_bottom = 16
	return sb


static func _style_label(t: Theme) -> void:
	t.set_color("font_color", "Label", TEXT)


static func _style_button(t: Theme) -> void:
	var normal := _sb(SURFACE_RAISED, 16, 2, BORDER)
	var hover := _sb(SURFACE_RAISED.lightened(0.08), 16, 2, ACCENT_DIM)
	var pressed := _sb(ACCENT_DIM, 16, 2, ACCENT)
	var disabled := _sb(SURFACE, 16, 1, BORDER.darkened(0.3))
	var focus := _sb(SURFACE_RAISED, 16, 3, ACCENT)

	t.set_stylebox("normal", "Button", normal)
	t.set_stylebox("hover", "Button", hover)
	t.set_stylebox("pressed", "Button", pressed)
	t.set_stylebox("disabled", "Button", disabled)
	t.set_stylebox("focus", "Button", focus)

	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", TEXT)
	t.set_color("font_pressed_color", "Button", Color(1, 1, 1))
	t.set_color("font_disabled_color", "Button", DISABLED)
	t.set_font_size("font_size", "Button", 26)

	t.set_constant("outline_size", "Button", 0)


static func _style_check_button(t: Theme) -> void:
	t.set_color("font_color", "CheckButton", TEXT)
	t.set_font_size("font_size", "CheckButton", 26)
	# Godot's default on/off pill icon is quite small at phone scale; this
	# constant (inherited from Button) lets it render larger and easier to see.
	t.set_constant("icon_max_width", "CheckButton", 64)


static func _style_slider(t: Theme) -> void:
	var groove := _sb(SURFACE, 10)
	groove.content_margin_left = 0
	groove.content_margin_right = 0
	groove.content_margin_top = 0
	groove.content_margin_bottom = 0
	var fill := _sb(ACCENT, 10)
	fill.content_margin_left = 0
	fill.content_margin_right = 0
	fill.content_margin_top = 0
	fill.content_margin_bottom = 0
	t.set_stylebox("slider", "HSlider", groove)
	t.set_stylebox("grabber_area", "HSlider", fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", fill)


static func _style_option_button(t: Theme) -> void:
	var normal := _sb(SURFACE_RAISED, 14, 2, BORDER)
	var hover := _sb(SURFACE_RAISED.lightened(0.08), 14, 2, ACCENT_DIM)
	var pressed := _sb(ACCENT_DIM, 14, 2, ACCENT)
	var disabled := _sb(SURFACE, 14, 1, BORDER.darkened(0.3))
	t.set_stylebox("normal", "OptionButton", normal)
	t.set_stylebox("hover", "OptionButton", hover)
	t.set_stylebox("pressed", "OptionButton", pressed)
	t.set_stylebox("disabled", "OptionButton", disabled)
	t.set_color("font_color", "OptionButton", TEXT)
	t.set_font_size("font_size", "OptionButton", 26)


static func _style_panel(t: Theme) -> void:
	var card := _sb(SURFACE, 24, 3, ACCENT_DIM)
	card.shadow_color = Color(0, 0, 0, 0.55)
	card.shadow_size = 18
	card.content_margin_left = 30
	card.content_margin_right = 30
	card.content_margin_top = 26
	card.content_margin_bottom = 26
	t.set_stylebox("panel", "PanelContainer", card)
	t.set_stylebox("panel", "Panel", card)
