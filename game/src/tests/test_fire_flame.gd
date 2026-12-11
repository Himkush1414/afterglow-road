extends TestCase
## Flame cards (09 §8, 08 §5.3) with made-up numbers: card count per path,
## one shared mesh, height per heat level, no flame at height 0, the lean
## from the wind and its cap.

const CFG := {
	"flame_m": [0.0, 0.0, 0.4, 0.8],
	"cards": 3,
	"cards_phone": 2,
	"width_ratio": 0.5,
	"intensity": 4.0,
	"lean_ms": 5.0,
	"lean_max_deg": 40.0,
}

var _nodes: Array[Node] = []


func after_each() -> void:
	for n in _nodes:
		n.free()
	_nodes.clear()


func _flame(phone := false) -> FireFlame:
	var f := FireFlame.new()
	_nodes.append(f)
	check(f.setup(CFG, phone, 1.0), "setup")
	return f


func test_cards_per_path_share_one_mesh() -> void:
	var desk := _flame()
	var phone := _flame(true)
	check_eq(desk.cards.size(), 3, "three cards on desktop")
	check_eq(phone.cards.size(), 2, "two on the phone path")
	check(desk.cards[0].mesh == phone.cards[1].mesh, "one mesh for every fire")
	check(desk.cards[0].mesh.material is ShaderMaterial, "the flame material")
	check_near(desk.cards[1].rotation.y, PI / 3.0, 1e-5, "crossed evenly")
	check(not FireFlame.new().setup({}, false), "missing keys refused")


func test_height_follows_the_heat_level() -> void:
	var f := _flame()
	check(not f.visible, "level 0: no flame")
	f.show_level(1)
	check(not f.visible, "height 0: glow only")
	f.show_level(2)
	check(f.visible, "level 2 shows")
	check_near(f.height_m, 0.4, 1e-6, "level 2 height")
	check_near(
		float(f.cards[2].get_instance_shader_parameter("flame_height")), 0.4, 1e-6, "on every card"
	)
	f.show_level(9)
	check_near(f.height_m, 0.8, 1e-6, "above the table: the last height")
	check(f.cards[0].custom_aabb.size.y >= 0.8, "the bounds hold the tallest flame")


func test_lean_follows_the_wind_with_a_cap() -> void:
	var f := _flame()
	f.set_wind(Vector3(0.0, 0.5, 2.0), 2.5)
	check_near(f.lean_rad, atan(0.5), 1e-6, "atan(2.5 / 5)")
	var dir: Vector3 = f.cards[0].get_instance_shader_parameter("wind_dir")
	check(dir.is_equal_approx(Vector3(0.0, 0.0, 1.0)), "horizontal unit direction: %s" % dir)
	f.set_wind(Vector3.RIGHT, 100.0)
	check_near(f.lean_rad, deg_to_rad(40.0), 1e-6, "capped")
	f.set_wind(Vector3.UP, 0.0)
	check_near(f.lean_rad, 0.0, 1e-6, "calm: upright")
	var calm_dir: Vector3 = f.cards[1].get_instance_shader_parameter("wind_dir")
	check(calm_dir.is_equal_approx(Vector3.RIGHT), "no horizontal wind: a fixed direction")
