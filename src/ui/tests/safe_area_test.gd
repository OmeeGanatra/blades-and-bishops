extends SceneTree
## SafeArea must be a no-op off-mobile (macOS reports the menu bar as unsafe, so
## applying it on desktop would shove the HUD down), and must add the inset to
## the design margins rather than replacing them.
## Run: godot --headless --script src/ui/tests/safe_area_test.gd

var _passed := 0
var _failed := 0


func _check(cond: bool, name: String) -> void:
	if cond:
		_passed += 1
		print("PASS: ", name)
	else:
		_failed += 1
		print("FAIL: ", name)


func _m(mc: MarginContainer, side: String) -> int:
	return mc.get_theme_constant("margin_" + side)


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	var mc := MarginContainer.new()
	get_root().add_child(mc)
	await process_frame

	var on_mobile := OS.get_name() == "iOS" or OS.get_name() == "Android"
	var i := SafeArea.insets(mc)
	if not on_mobile:
		_check(i == Vector4.ZERO, "desktop: insets are zero (%s)" % i)

	var base := Vector4(10, 48, 28, 40)
	SafeArea.apply(mc, base)
	_check(_m(mc, "left") >= int(base.x), "left margin >= design value")
	_check(_m(mc, "top") >= int(base.y), "top margin >= design value")
	_check(_m(mc, "right") >= int(base.z), "right margin >= design value")
	_check(_m(mc, "bottom") >= int(base.w), "bottom margin >= design value")
	if not on_mobile:
		_check(_m(mc, "top") == int(base.y), "desktop: top margin unchanged at %d" % int(base.y))
		_check(_m(mc, "bottom") == int(base.w), "desktop: bottom margin unchanged")

	# Re-applying must not accumulate — it runs on every resize.
	var before := _m(mc, "top")
	SafeArea.apply(mc, base)
	SafeArea.apply(mc, base)
	_check(_m(mc, "top") == before, "idempotent across repeated applies")

	# A null target must not crash the resize handler.
	SafeArea.apply(null, base)
	_check(true, "apply(null) is safe")

	mc.free()
	print("=== %d passed, %d failed ===" % [_passed, _failed])
	if _failed == 0:
		print("ALL SAFE AREA TESTS PASSED")
	quit(1 if _failed > 0 else 0)
