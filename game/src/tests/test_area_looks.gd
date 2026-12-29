extends TestCase
## The colours of stretches of land.

const DARK := {
	"boxes": [[0.0, 0.0, 1000.0, 1000.0], [1000.0, 0.0, 1500.0, 400.0]],
	"fade_m": 100.0,
	"greens": [0.4, 0.8],
	"rest": [0.9, 0.7],
	"air": {"zenith": "#204080", "tint": 0.5, "gain": 0.8, "visibility": 1.5}
}
const PALE := {"boxes": [[400.0, 400.0, 600.0, 600.0]], "fade_m": 10.0, "greens": [1.2, 1.0]}

var _a: AreaLooks


func before_each() -> void:
	_a = AreaLooks.new()
	_a.looks = [DARK, PALE]
	_a.offset_m = 500.0


func test_full_inside_half_on_the_edge_none_outside() -> void:
	check_near(AreaLooks.share(DARK, 500, 500), 1.0, 1e-6)
	check_near(AreaLooks.share(DARK, 500, 0), 0.5, 1e-6, "on the edge")
	check_near(AreaLooks.share(DARK, 500, -60), 0.0, 1e-6)
	check_near(AreaLooks.share(DARK, 1300, 200), 1.0, 1e-6, "the second box")


func test_later_looks_lie_over_earlier_ones() -> void:
	check(_a.colours_at(200, 200).is_equal_approx(Vector4(0.4, 0.8, 0.9, 0.7)), "the first")
	check(_a.colours_at(500, 500).is_equal_approx(Vector4(1.2, 1, 1, 1)), "the one on top")
	check(_a.colours_at(3000, 3000).is_equal_approx(Vector4.ONE), "land without a look")


func test_the_map_for_the_shaders() -> void:
	var img := _a.image(2048.0)
	check_eq(img.get_width(), 32)
	check_near(img.get_pixel(3, 3).r, 0.2, 0.004, "half of the light of greens")
	check_near(img.get_pixel(31, 31).r, 0.5, 0.004, "as painted")
	_a.corner_m = -1024.0
	img = _a.image(2048.0)
	check_near(img.get_pixel(19, 19).r, 0.2, 0.004, "the map begins at its corner")
	check_near(img.get_pixel(3, 3).r, 0.5, 0.004, "and this lies outside the box")


func test_the_air_follows_the_viewer_in_engine_metres() -> void:
	var here := _a.air_at(Vector3(-300, 0, -300))
	check_near(here.gain, 0.8, 1e-6)
	check_near(here.visibility, 1.5, 1e-6)
	check(here.zenith.is_equal_approx(Color("#204080")), "its zenith")
	var off := _a.air_at(Vector3(3000, 0, 3000))
	check_near(off.gain, 1.0, 1e-6)
	check(not off.has("zenith"), "plain air")


func test_a_tint_keeps_the_light_of_the_hour() -> void:
	var night := Color("#0A1020")
	var t := AreaLooks.tinted(night, Color("#A08040"), 1.0, 1.0)
	check_near(t.srgb_to_linear().get_luminance(), night.srgb_to_linear().get_luminance(), 0.0005)
	check(t.r > t.b, "but the hue of the look")
	check(AreaLooks.tinted(night, Color.RED, 0.0, 1.0).is_equal_approx(night), "no tint")
