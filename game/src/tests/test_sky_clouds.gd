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


func test_fair_weather_clouds_melt_away_at_night() -> void:
	check_near(SkyDome.night_cover(0.5, 0.0, 30.0), 0.5, 1e-6, "by day as the weather says")
	check_near(SkyDome.night_cover(0.5, 0.0, 0.0), 0.5, 1e-6, "at sunset too")
	var night := SkyDome.night_cover(0.5, 0.0, -20.0)
	check_near(night, 0.5 * SkyDome.NIGHT_CLOUD_SHARE, 1e-6, "few at night")
	check_near(SkyDome.night_cover(1.0, 0.85, -20.0), 1.0, 1e-6, "a storm stays closed")
	check_near(SkyDome.night_cover(0.5, 0.0, -20.0, 0.6), 0.3, 1e-6, "more where they are lit")


## The formulas of cloud_shape.gdshaderinc, measured on the real noise.
func test_cover_is_about_the_share_of_sky_hidden() -> void:
	var tex := SkyDome.noise_texture(SkyDome.CUMULUS_NOISE)
	var image := tex.noise.get_seamless_image(
		tex.width, tex.height, false, false, tex.seamless_blend_skirt
	)
	var values: Array[float] = []
	for i in 6000:
		var uv := Vector2(fposmod(i * 0.7548777, 1.0), fposmod(i * 0.5698403, 1.0)) * 40.0
		values.append(_at(image, uv) + (_at(image, uv * 0.19 + Vector2(0.31, 0.31)) - 0.5) * 0.55)
	for cover: float in [0.15, 0.35, 0.6, 0.9]:
		var edge := 0.73 - 0.54 * cover + 0.3 * (1.0 - smoothstep(0.0, 0.12, cover))
		edge -= 0.25 * smoothstep(0.85, 1.0, cover)
		var hidden := 0.0
		for n in values:
			hidden += smoothstep(edge - 0.08, edge + 0.12, n)
		check_near(hidden / values.size(), cover, 0.12, "cover %.2f" % cover)


func _at(image: Image, uv: Vector2) -> float:
	var side := image.get_width()
	return image.get_pixel(posmod(int(uv.x * side), side), posmod(int(uv.y * side), side)).r


func test_pale_leaves_darken_with_the_dusk() -> void:
	check_eq(SkyDome.night_at(20.0), 0.0, "day")
	check_eq(SkyDome.night_at(-20.0), 1.0, "night")
	check_eq(SkyDome.night_at(-7.0), 1.0, "dark soon after sunset")
	var dusk := SkyDome.night_at(-2.5)
	check(dusk > 0.2 and dusk < 0.8, "dusk %.2f" % dusk)


func test_far_air_turns_grey_under_dark_clouds() -> void:
	var blue := Color(0.3, 0.5, 0.9)
	check(SkyDome.rain_grey(blue, 0.0).is_equal_approx(blue), "fair weather leaves it")
	var grey := SkyDome.rain_grey(blue, 0.85)
	check(grey.s < 0.25, "little colour is left: %.2f" % grey.s)
	var change := grey.srgb_to_linear().get_luminance() / blue.srgb_to_linear().get_luminance()
	check_near(change, 1.0, 0.12, "about as bright as before")


func test_fog_is_thick_only_when_one_sees_little() -> void:
	check_eq(SkyDome.thick_fog(0.0), 0.0, "0 stands for no fog")
	check_eq(SkyDome.thick_fog(14000.0), 0.0, "a clear day")
	check_eq(SkyDome.thick_fog(150.0), 1.0, "fog")
	check(SkyDome.thick_fog(600.0) > SkyDome.thick_fog(900.0), "between: more or less")
