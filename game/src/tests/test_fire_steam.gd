extends TestCase
## Steam from rain on a fire (09 §8) with made-up numbers: count from the
## rain load, none unlit or dry, changes keep the system (share only).

const CFG := {
	"steam_max": 20,
	"steam_life_s": 1.0,
	"steam_rise_ms": 1.0,
	"steam_size_m": 0.3,
	"steam_colour": "#F0F0F080",
}

var _nodes: Array[Node] = []


func after_each() -> void:
	for n in _nodes:
		n.free()
	_nodes.clear()


func _steam() -> FireSteam:
	var s := FireSteam.new()
	_nodes.append(s)
	check(s.setup(CFG), "setup")
	return s


func test_count_follows_rain_on_a_lit_fire() -> void:
	var s := _steam()
	check_eq(s.amount, 20, "sized for the most puffs")
	check(not s.emitting, "dry: none")
	s.show_rain(0.5, true)
	check_eq(s.count, 10, "half rain load: half the puffs")
	check_near(s.amount_ratio, 0.5, 1e-6, "a share of the system")
	check(s.emitting, "steaming")
	s.show_rain(3.0, true)
	check_eq(s.count, 20, "load clamped to 1")
	check_eq(s.amount, 20, "the size never changes")
	s.show_rain(0.8, false)
	check(not s.emitting, "an unlit fire does not steam")
	check_eq(s.count, 0, "none unlit")
	check(s.draw_pass_1 == _steam().draw_pass_1, "one draw mesh for every fire")
	check(not FireSteam.new().setup({}), "missing keys refused")
