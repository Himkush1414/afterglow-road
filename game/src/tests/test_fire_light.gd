extends TestCase
## Fire light (09 §8, §3.5) with made-up numbers: colour, range and energy
## per heat level, off at energy 0, height from the flame height with a
## floor, flicker inside its band and not constant, different between fires.

const CFG := {
	"light_colour": "#FF8040",
	"light_range_m": [0.0, 2.0, 6.0],
	"light_energy": [0.0, 0.5, 2.0],
	"flicker_fast": 0.2,
	"flicker_fast_hz": 8.0,
	"flicker_slow": 0.1,
	"flicker_slow_hz": 1.0,
	"flame_m": [0.0, 0.0, 1.0],
	"light_lift": 0.4,
	"light_lift_min_m": 0.25,
}

var _nodes: Array[Node] = []


func after_each() -> void:
	for n in _nodes:
		n.free()
	_nodes.clear()


func _light(seed := 0) -> FireLight:
	var l := FireLight.new()
	_nodes.append(l)
	check(l.setup(CFG, seed), "setup")
	return l


func test_level_sets_range_and_energy() -> void:
	var l := _light()
	check(l.light_color.is_equal_approx(Color("#FF8040")), "colour")
	check(not l.visible, "level 0: off")
	l.show_level(2)
	check(l.visible, "on")
	check_near(l.omni_range, 6.0, 1e-6, "range")
	check_near(l.base_energy, 2.0, 1e-6, "energy")
	l.show_level(7)
	check_near(l.omni_range, 6.0, 1e-6, "above the table: the last row")
	check(not FireLight.new().setup({}), "missing keys refused")


func test_height_follows_the_flame() -> void:
	var l := _light()
	l.show_level(2)
	check_near(l.position.y, 0.4, 1e-6, "lit: lift x flame height")
	l.show_level(1)
	check_near(l.position.y, 0.25, 1e-6, "embers, no flame: the floor")
	l.show_level(7)
	check_near(l.position.y, 0.4, 1e-6, "above the table: the last row")


func test_flicker_stays_in_its_band() -> void:
	var l := _light(3)
	l.show_level(2)
	var lo := INF
	var hi := -INF
	for i in 600:
		var e := l.flicker(i / 60.0)
		lo = minf(lo, e)
		hi = maxf(hi, e)
	check(lo >= 2.0 * 0.7 - 1e-6 and hi <= 2.0 * 1.3 + 1e-6, "within ±30 %%: %.3f..%.3f" % [lo, hi])
	check(hi - lo > 2.0 * 0.1, "it flickers: %.3f..%.3f" % [lo, hi])
	var other := _light(4)
	other.show_level(2)
	check(not is_equal_approx(other.flicker(1.0), l.flicker(1.0)), "fires flicker apart")
