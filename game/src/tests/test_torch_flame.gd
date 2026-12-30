extends TestCase
## The burning head of a torch: where it sits, that it stands upright and
## trails behind, and the numbers it takes.

const FX := {
	"flame_m": [0.0, 0.1, 0.35],
	"cards": 2,
	"cards_phone": 1,
	"width_ratio": 0.7,
	"intensity": 6.0,
	"lean_ms": 4.0,
	"lean_max_deg": 60.0,
	"light_colour": "#FF7A2A",
	"light_range_m": [0.0, 2.0, 5.0],
	"light_energy": [0.0, 0.5, 1.5],
	"flicker_fast": 0.0,
	"flicker_fast_hz": 10.0,
	"flicker_slow": 0.0,
	"flicker_slow_hz": 1.0,
	"light_lift": 0.5,
	"light_lift_min_m": 0.2,
	"embers_by_level": [0, 10, 40],
	"embers_phone": 0.5,
	"ember_life_s": 2.0,
	"ember_rise_ms": 1.0,
	"ember_size_m": 0.02,
	"ember_radius_m": 0.1,
	"ember_wind": 0.5,
	"ember_burst": 5,
}

var _made: Array[Node] = []


func after_each() -> void:
	for n in _made:
		n.free()
	_made.clear()


func _keep(n: Node) -> Node:
	_made.append(n)
	return n


func test_without_own_numbers_it_shows_its_heat_level() -> void:
	var t := _keep(TorchFlame.create({"level": 2}, FX, false)) as TorchFlame
	check_near(t.flame.height_m, 0.35, 1e-6)
	check_near(t.light.omni_range, 5.0, 1e-6)
	check_near(t.light.base_energy, 1.5, 1e-6)
	check(t.embers == null, "no embers asked for")


func test_its_own_numbers_come_first() -> void:
	var own := {"level": 2, "flame_m": 0.2, "light_range_m": 9.0, "light_energy": 3.0, "embers": 12}
	var t := _keep(TorchFlame.create(own, FX, true)) as TorchFlame
	check_near(t.flame.height_m, 0.2, 1e-6)
	check_near(t.light.omni_range, 9.0, 1e-6)
	check_near(t.light.base_energy, 3.0, 1e-6)
	check_eq(t.embers.count, 6, "half of them on a phone")


func test_the_light_can_sit_over_the_head() -> void:
	var low := _keep(TorchFlame.create({"level": 1, "flame_m": 0.1}, FX, false)) as TorchFlame
	check_near(low.light.position.y, 0.05, 1e-5, "in the flame")
	var high := (
		_keep(TorchFlame.create({"level": 1, "flame_m": 0.1, "light_up_m": 0.4}, FX, false))
		as TorchFlame
	)
	check_near(high.light.position.y, 0.4, 1e-5, "over it")


func test_none_without_the_numbers() -> void:
	check(TorchFlame.create({}, FX, false) == null, "no heat level")
	check(TorchFlame.create({"level": 1}, {}, false) == null, "no flame numbers")


func test_the_head_is_the_top_of_the_look() -> void:
	var look := _keep(Node3D.new()) as Node3D
	var grip := Node3D.new()
	grip.position = Vector3(0.1, 0.0, 0.0)
	look.add_child(grip)
	var stick := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.04, 0.6, 0.04)
	stick.mesh = box
	stick.position.y = 0.2
	grip.add_child(stick)
	var head := TorchFlame.head_of(look)
	check(head.is_equal_approx(Vector3(0.1, 0.5, 0.0)), "%s" % head)


func test_it_stands_upright_and_trails_behind() -> void:
	var hand := Node3D.new()
	hand.rotation_degrees = Vector3(70.0, 20.0, 0.0)
	tree.root.add_child(hand)
	_keep(hand)
	var t := TorchFlame.create({"level": 2}, FX, false)
	hand.add_child(t)
	t.set_process(false)
	for i in 60:
		hand.position.x += 0.05  # 3 m/s
		t._process(1.0 / 60.0)
	check(t.global_basis.y.is_equal_approx(Vector3.UP), "upright in a tilted hand")
	check(t.flame.lean_rad > 0.3, "it trails: %.2f" % t.flame.lean_rad)
	var dir: Vector3 = t.flame.cards[0].get_instance_shader_parameter("wind_dir")
	check(dir.x < -0.99, "away from where it goes: %s" % dir)
