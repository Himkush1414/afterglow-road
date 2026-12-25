extends TestCase
## CrownGaps: the texture of the gaps through which the sun shines.


func _share(im: Image) -> float:
	var n := 0
	for v in im.get_data():
		n += int(v == 255)
	return float(n) / im.get_data().size()


func test_gaps_grow_with_their_share() -> void:
	check_eq(_share(CrownGaps.image(Vector2.ZERO)), 0.0, "closed crowns")
	check_eq(_share(CrownGaps.image(Vector2(0.75, 0.0))), 0.0, "no square has one")
	var some := _share(CrownGaps.image(Vector2(0.75, 0.5)))
	var all := _share(CrownGaps.image(Vector2(0.75, 1.0)))
	check(some > 0.02 and all > some and all < 0.4, "%.3f and %.3f" % [some, all])


func test_no_gap_reaches_the_side_of_its_square() -> void:
	# so the texture tiles without cut flecks
	var im := CrownGaps.image(Vector2(0.75, 1.0))
	var cut := 0
	for i in CrownGaps.SIDE:
		cut += int(im.get_pixel(i, 0).r > 0.5 and im.get_pixel(i, CrownGaps.SIDE - 1).r > 0.5)
	check(cut < CrownGaps.SIDE / 20, "%d of the pixels at the seam" % cut)


func test_it_is_drawn_once() -> void:
	var a := CrownGaps.texture(Vector2(0.75, 0.5))
	check(a == CrownGaps.texture(Vector2(0.75, 0.5)), "kept")
	check(a != CrownGaps.texture(Vector2(0.75, 0.6)), "drawn anew for other numbers")
