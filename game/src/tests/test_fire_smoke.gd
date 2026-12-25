extends TestCase
## Fire smoke (09 §8) with made-up numbers: count per heat level, path and
## lay wetness, changes keep the system (share only), off at 0, wind bend.

const CFG := {
	"smoke_by_level": [0, 10, 20, 40],
	"smoke_phone": 0.5,
	"smoke_wet": 0.5,
	"smoke_life_s": 3.0,
	"smoke_rise_ms": 1.5,
	"smoke_size_m": 0.6,
	"smoke_wind": 0.3,
	"smoke_colour": "#808080",
}

var _nodes: Array[Node] = []


func after_each() -> void:
	for n in _nodes:
		n.free()
	_nodes.clear()


func _smoke(phone := false) -> FireSmoke:
	var s := FireSmoke.new()
	_nodes.append(s)
	check(s.setup(CFG, phone), "setup")
	return s


func test_count_follows_level_wetness_and_path() -> void:
	var s := _smoke()
	check_eq(s.amount, 60, "sized for the largest count when damp")
	check(not s.emitting, "level 0: none")
	s.show_level(2)
	check_eq(s.count, 20, "level 2, dry")
	check_near(s.amount_ratio, 20.0 / 60.0, 1e-6, "a share of the system")
	s.show_level(2, 1.0)
	check_eq(s.count, 30, "a wet lay: half again")
	s.show_level(3, 0.5)
	check_eq(s.count, 50, "level 3, half wet")
	s.show_level(3, 4.0)
	check_eq(s.count, 60, "wetness clamped to 1")
	check_eq(s.amount, 60, "the size never changes")
	var p := _smoke(true)
	check_eq(p.amount, 30, "phone: half the system")
	p.show_level(1)
	check_eq(p.count, 5, "phone: half the count")
	check(not FireSmoke.new().setup({}, false), "missing keys refused")


func test_rises_and_bends_with_the_wind() -> void:
	var s := _smoke()
	var pm := s.process_material as ParticleProcessMaterial
	check_near(pm.initial_velocity_min, 1.5, 1e-6, "rises at its speed")
	check(pm.direction.is_equal_approx(Vector3.UP), "upward")
	s.set_wind(Vector3(0.0, 2.0, -5.0), 10.0)
	check(pm.gravity.is_equal_approx(Vector3(0.0, 0.0, -3.0)), "bent downwind: %s" % pm.gravity)
	check(s.draw_pass_1 == _smoke(true).draw_pass_1, "one draw mesh for every fire")


func test_ends_at_a_ceiling_as_dense_as_before() -> void:
	var s := _smoke()
	s.show_level(2)
	s.set_ceiling(2.25)
	check_near(s.lifetime * 1.5, 2.25, 1e-5, "it rises to the ceiling")
	check_near(s.amount_ratio / s.lifetime, 20.0 / 60.0 / 3.0, 1e-5, "as many a second")
	s.show_level(3)
	check_near(s.amount_ratio, 40.0 / 60.0 / 2.0, 1e-5, "kept for the next level")
	s.set_ceiling(0.1)
	check_near(s.lifetime, FireSmoke.LEAST_LIFE_S, 1e-6)
	s.set_ceiling(INF)
	check_near(s.lifetime, 3.0, 1e-6, "open sky")


func test_a_puff_is_torn_and_clear_at_its_rim() -> void:
	var img := FireSmoke.wisp()
	var last := img.get_width() - 1
	for i in img.get_width():
		for at: Vector2i in [Vector2i(i, 0), Vector2i(i, last), Vector2i(0, i), Vector2i(last, i)]:
			check(img.get_pixelv(at).a < 0.01, "clear at the rim: %s" % at)
	var ring := []
	for k in 24:
		var p := Vector2(0.5, 0.5) + Vector2.from_angle(TAU * k / 24.0) * 0.27
		ring.append(img.get_pixelv(Vector2i(p * last)).a)
	check(ring.max() - ring.min() > 0.2, "uneven, not a round spot: %s" % [ring])
