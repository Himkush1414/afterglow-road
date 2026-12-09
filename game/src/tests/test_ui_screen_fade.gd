extends TestCase
## The screen fade (13 §6): opacity moves linearly to its target over the
## given real seconds; hidden at zero.


func test_fades_in_and_out() -> void:
	var f := ScreenFade.new()
	check(not f.visible and f.modulate.a == 0.0, "starts clear")
	f.fade_to(1.0, 1.5)
	f.advance(0.75)
	check_near(f.modulate.a, 0.5, 1e-6, "half way")
	check(f.visible, "shown")
	f.advance(1.0)
	check_near(f.modulate.a, 1.0, 1e-6, "black")
	f.fade_to(0.0, 1.5)
	f.advance(1.5)
	check_near(f.modulate.a, 0.0, 1e-6, "clear again")
	check(not f.visible, "hidden")
	f.fade_to(1.0, 0.0)
	check_near(f.modulate.a, 1.0, 1e-6, "at once")
	f.free()
