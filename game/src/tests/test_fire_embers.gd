extends TestCase
## Fire embers (09 §8) with made-up numbers: count per heat level and path,
## level changes keep the system (share only), off at 0, wind push, burst.

const CFG := {
	"embers_by_level": [0, 0, 30, 60, 90],
	"embers_phone": 0.5,
	"ember_life_s": 1.5,
	"ember_rise_ms": 1.0,
	"ember_size_m": 0.04,
	"ember_radius_m": 0.2,
	"ember_wind": 0.5,
	"ember_burst": 20,
}

var _nodes: Array[Node] = []


func after_each() -> void:
	for n in _nodes:
		n.free()
	_nodes.clear()


func _embers(phone := false) -> FireEmbers:
	var e := FireEmbers.new()
	_nodes.append(e)
	check(e.setup(CFG, phone), "setup")
	return e


func test_count_follows_level_and_path() -> void:
	var e := _embers()
	check_eq(e.amount, 90, "sized for the largest count")
	check(not e.emitting, "level 0: none")
	e.show_level(2)
	check_eq(e.count, 30, "level 2")
	check_near(e.amount_ratio, 1.0 / 3.0, 1e-6, "a share of the system")
	check(e.emitting, "emitting")
	e.show_level(4)
	check_eq(e.amount, 90, "the size never changes with the level")
	check_near(e.amount_ratio, 1.0, 1e-6, "all at the top level")
	e.show_level(1)
	check(not e.emitting, "count 0: none")
	var p := _embers(true)
	check_eq(p.amount, 45, "phone: half the system")
	p.show_level(2)
	check_eq(p.count, 15, "phone: half the count")
	check(not FireEmbers.new().setup({}, false), "missing keys refused")


func test_wind_burst_and_shared_draw() -> void:
	var e := _embers()
	var pm := e.process_material as ParticleProcessMaterial
	check(pm.turbulence_enabled, "turbulence")
	e.set_wind(Vector3(3.0, 1.0, 4.0), 6.0)
	check(pm.gravity.is_equal_approx(Vector3(1.8, 0.0, 2.4)), "pushed downwind: %s" % pm.gravity)
	e.set_wind(Vector3.UP, 6.0)
	check(pm.gravity.is_equal_approx(Vector3.ZERO), "no horizontal wind: no push")
	check_eq(e.burst_fx.amount, 20, "burst size")
	check(e.burst_fx.one_shot and not e.burst_fx.emitting, "the burst waits")
	e.burst()
	check(e.burst_fx.emitting, "the burst fires")
	check(e.draw_pass_1 == _embers(true).draw_pass_1, "one draw mesh for every fire")
	check(e.process_material != _embers().process_material, "wind is per fire")
