extends TestCase
## What the clouds one looks into need, and what dark ones do to the sky.


func test_billows_tile_in_all_three_directions() -> void:
	var puff := SkyDome.puff_texture(SkyDome.PUFF_NOISE)
	check(puff.seamless and puff.invert, "tiling, bright in the middle")
	check_eq([puff.width, puff.height, puff.depth], [64, 64, 64])


func test_the_sky_turns_grey_under_dark_clouds() -> void:
	var blue := Color("#2F74D0")
	check_eq(SkyDome.overcast(blue, 0.0), blue, "white clouds change nothing")
	var grey := SkyDome.overcast(blue, 1.0)
	check(grey.s < 0.3 and grey.v < blue.v, "greyer and dimmer: %s" % grey)
