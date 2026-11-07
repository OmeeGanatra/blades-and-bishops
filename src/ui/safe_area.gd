class_name SafeArea
extends Object
## Screen-edge insets for notches, the Dynamic Island, and the home indicator.
##
## DisplayServer.get_display_safe_area() reports SCREEN pixels, but Controls live
## in the stretched canvas space (the project's 1080x1920 reference), so the two
## differ by the stretch factor. Converting through the viewport's visible rect
## keeps this correct at any device size, stretch mode or orientation.
##
## Mobile only, deliberately: on macOS the "safe area" excludes the menu bar, so
## applying it on desktop would shove the HUD down for no reason.

## Insets in canvas units as (left, top, right, bottom). Zero off-mobile.
static func insets(node: Node) -> Vector4:
	var os_name := OS.get_name()
	if os_name != "iOS" and os_name != "Android":
		return Vector4.ZERO
	var vp := node.get_viewport()
	var win := node.get_window()
	if vp == null or win == null:
		return Vector4.ZERO
	var wsize := Vector2(win.size)
	if wsize.x <= 0.0 or wsize.y <= 0.0:
		return Vector4.ZERO
	var screen := DisplayServer.screen_get_size()
	if screen.x <= 0 or screen.y <= 0:
		return Vector4.ZERO
	var safe := DisplayServer.get_display_safe_area()
	var vis := vp.get_visible_rect().size
	var sx := vis.x / wsize.x
	var sy := vis.y / wsize.y
	return Vector4(
		maxf(0.0, float(safe.position.x)) * sx,
		maxf(0.0, float(safe.position.y)) * sy,
		maxf(0.0, float(screen.x - safe.end.x)) * sx,
		maxf(0.0, float(screen.y - safe.end.y)) * sy)


## Set a MarginContainer's margins to its design values plus the safe-area inset.
## `base` is (left, top, right, bottom) in canvas units. Idempotent — call again
## on rotation or resize.
static func apply(mc: MarginContainer, base: Vector4) -> void:
	if mc == null:
		return
	var i := insets(mc)
	mc.add_theme_constant_override("margin_left", int(round(base.x + i.x)))
	mc.add_theme_constant_override("margin_top", int(round(base.y + i.y)))
	mc.add_theme_constant_override("margin_right", int(round(base.z + i.z)))
	mc.add_theme_constant_override("margin_bottom", int(round(base.w + i.w)))
