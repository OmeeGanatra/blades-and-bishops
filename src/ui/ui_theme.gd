class_name UiTheme
## Cohesive theme for the whole app, built entirely in code (no bundled font
## or image assets). Applied once, globally, via get_window().theme in main.gd
## so every Control (HUD, settings, coach panel, overlays, picker) inherits
## consistent styling without each screen re-implementing StyleBoxes.
##
## Look: matches the moonlit arena — deep indigo glass surfaces, thin gold
## trim (echoing the dais inlay), parchment text, ember pressed states, and a
## royal serif display face (via SystemFont, falling back gracefully when the
## OS lacks one) for titles, section headers and the status line.

const BG := Color(0.05, 0.045, 0.09)
const SURFACE := Color(0.075, 0.07, 0.135, 0.90)
const SURFACE_RAISED := Color(0.125, 0.115, 0.21, 0.94)
const BORDER := Color(0.33, 0.30, 0.46)
const ACCENT := Color(0.87, 0.67, 0.28)          # dais gold
const ACCENT_DIM := Color(0.56, 0.43, 0.20)
const EMBER := Color(0.55, 0.28, 0.14, 0.95)     # pressed-state fire
const TEXT := Color(0.94, 0.91, 0.83)            # parchment
const TEXT_DIM := Color(0.68, 0.66, 0.74)
const DISABLED := Color(0.45, 0.44, 0.50)

static var _cached: Theme = null


static func build() -> Theme:
	if _cached != null:
		return _cached
	var t := Theme.new()

	t.set_default_font_size(28)
	var serif_font := serif()

	# Display faces: royal serif for anything ceremonial.
	t.set_type_variation("TitleLabel", "Label")
	t.set_font("font", "TitleLabel", serif_font)
	t.set_font_size("font_size", "TitleLabel", 46)
	t.set_color("font_color", "TitleLabel", TEXT)

	t.set_type_variation("SectionLabel", "Label")
	t.set_font("font", "SectionLabel", serif_font)
	t.set_font_size("font_size", "SectionLabel", 25)
	t.set_color("font_color", "SectionLabel", ACCENT)

	# The whose-turn line floating over the sky: serif, with a soft drop
	# shadow so it stays readable against the bright horizon.
	t.set_type_variation("StatusLabel", "Label")
	t.set_font("font", "StatusLabel", serif_font)
	t.set_font_size("font_size", "StatusLabel", 46)
	t.set_color("font_color", "StatusLabel", Color(0.97, 0.94, 0.86))
	t.set_color("font_shadow_color", "StatusLabel", Color(0, 0, 0, 0.65))
	t.set_constant("shadow_offset_x", "StatusLabel", 0)
	t.set_constant("shadow_offset_y", "StatusLabel", 3)
	t.set_constant("shadow_outline_size", "StatusLabel", 6)

	_style_label(t)
	_style_button(t)
	_style_check_button(t)
	_style_slider(t)
	_style_option_button(t)
	_style_popup_menu(t)
	_style_panel(t)
	_style_separator(t)

	_cached = t
	return t


## Drop the cached Theme so its styleboxes and font atlases are released while
## the rendering server is still alive. See MaterialLibrary.clear_cache().
static func clear_cache() -> void:
	_cached = null


## A serif display font from the OS (Georgia on Apple platforms, a serif
## alias elsewhere). SystemFont falls back to the default font when nothing
## matches, so this is always safe. Public: screens that style via
## LabelSettings (e.g. the HUD status line) reuse the same face.
static func serif() -> SystemFont:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Georgia", "Palatino", "Times New Roman", "serif"])
	return f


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
	# Indigo glass with a hairline gold-dim border; hover brightens the trim,
	# pressed glows ember like the braziers, focus rings in full gold.
	var normal := _sb(SURFACE, 16, 1, ACCENT_DIM.darkened(0.15))
	normal.shadow_color = Color(0, 0, 0, 0.35)
	normal.shadow_size = 6
	var hover := _sb(SURFACE_RAISED, 16, 1, ACCENT)
	hover.shadow_color = Color(0, 0, 0, 0.45)
	hover.shadow_size = 8
	var pressed := _sb(EMBER, 16, 1, ACCENT)
	var disabled := _sb(Color(SURFACE.r, SURFACE.g, SURFACE.b, 0.6), 16, 1, BORDER.darkened(0.35))
	var focus := _sb(SURFACE_RAISED, 16, 2, ACCENT)

	t.set_stylebox("normal", "Button", normal)
	t.set_stylebox("hover", "Button", hover)
	t.set_stylebox("pressed", "Button", pressed)
	t.set_stylebox("disabled", "Button", disabled)
	t.set_stylebox("focus", "Button", focus)

	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color(1.0, 0.97, 0.88))
	t.set_color("font_pressed_color", "Button", Color(1.0, 0.92, 0.78))
	t.set_color("font_disabled_color", "Button", DISABLED)
	t.set_font_size("font_size", "Button", 26)
	t.set_constant("outline_size", "Button", 0)

	# The one gold call-to-action (New game / Rematch).
	t.set_type_variation("PrimaryButton", "Button")
	var p_normal := _sb(Color(0.42, 0.31, 0.13, 0.96), 16, 1, ACCENT)
	p_normal.shadow_color = Color(0.9, 0.6, 0.2, 0.25)
	p_normal.shadow_size = 8
	t.set_stylebox("normal", "PrimaryButton", p_normal)
	t.set_stylebox("hover", "PrimaryButton", _sb(Color(0.52, 0.39, 0.16, 0.98), 16, 1, Color(1.0, 0.85, 0.45)))
	t.set_stylebox("pressed", "PrimaryButton", _sb(EMBER, 16, 1, ACCENT))
	t.set_color("font_color", "PrimaryButton", Color(1.0, 0.94, 0.80))


static func _style_check_button(t: Theme) -> void:
	t.set_color("font_color", "CheckButton", TEXT)
	t.set_font_size("font_size", "CheckButton", 26)
	# Godot's default on/off pill icon is quite small at phone scale; this
	# constant (inherited from Button) lets it render larger and easier to see.
	t.set_constant("icon_max_width", "CheckButton", 64)


static func _style_slider(t: Theme) -> void:
	var groove := _sb(Color(0.10, 0.09, 0.17, 0.9), 10, 1, BORDER.darkened(0.2))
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
	var normal := _sb(SURFACE, 14, 1, ACCENT_DIM.darkened(0.15))
	var hover := _sb(SURFACE_RAISED, 14, 1, ACCENT)
	var pressed := _sb(EMBER, 14, 1, ACCENT)
	var disabled := _sb(Color(SURFACE.r, SURFACE.g, SURFACE.b, 0.6), 14, 1, BORDER.darkened(0.35))
	t.set_stylebox("normal", "OptionButton", normal)
	t.set_stylebox("hover", "OptionButton", hover)
	t.set_stylebox("pressed", "OptionButton", pressed)
	t.set_stylebox("disabled", "OptionButton", disabled)
	t.set_color("font_color", "OptionButton", TEXT)
	t.set_font_size("font_size", "OptionButton", 26)


static func _style_popup_menu(t: Theme) -> void:
	# The dropdown the OptionButtons open: same indigo glass card.
	var panel := _sb(Color(0.08, 0.075, 0.14, 0.98), 14, 1, ACCENT_DIM)
	panel.shadow_color = Color(0, 0, 0, 0.5)
	panel.shadow_size = 12
	t.set_stylebox("panel", "PopupMenu", panel)
	var hover := _sb(Color(0.42, 0.31, 0.13, 0.85), 10)
	hover.content_margin_top = 10
	hover.content_margin_bottom = 10
	t.set_stylebox("hover", "PopupMenu", hover)
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", Color(1.0, 0.95, 0.85))
	t.set_font_size("font_size", "PopupMenu", 26)


static func _style_panel(t: Theme) -> void:
	# Cards (settings, coach, overlays): deep glass, gold trim, big soft shadow.
	var card := _sb(Color(0.065, 0.06, 0.115, 0.96), 26, 2, ACCENT_DIM)
	card.shadow_color = Color(0, 0, 0, 0.6)
	card.shadow_size = 22
	card.content_margin_left = 30
	card.content_margin_right = 30
	card.content_margin_top = 26
	card.content_margin_bottom = 26
	t.set_stylebox("panel", "PanelContainer", card)
	t.set_stylebox("panel", "Panel", card)


static func _style_separator(t: Theme) -> void:
	# Section dividers as a faint gold rule — the dais inlay, miniaturized.
	var line := StyleBoxLine.new()
	line.color = Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.35)
	line.thickness = 1
	t.set_stylebox("separator", "HSeparator", line)
