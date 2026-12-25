extends TestCase
## Hunting tools (Q-260): what flies falls, slows and points ahead, sticks or
## drops on, hurts what can be hurt; the parts of a drawn bow and sling.


class Prey:
	extends StaticBody3D
	var damage := 0.0
	var by: WorldItem

	func take_impact(amount: float, item: WorldItem) -> void:
		damage += amount
		by = item


var _placed: Array[WorldItem] = []
var _made: Array[Node] = []


func after_each() -> void:
	for n: Variant in _placed + _made:
		if is_instance_valid(n):
			(n as Node).free()
	_placed.clear()
	_made.clear()


func _def(flight: Dictionary) -> ItemDef:
	var d := ItemDef.new()
	d.id = &"dart"
	d.name_key = "item.dart"
	d.stack = 1
	d.weight_kg = 0.1
	d.flight = flight
	return d


func _wall(at: Vector3, prey := false) -> StaticBody3D:
	var b: StaticBody3D = Prey.new() if prey else StaticBody3D.new()
	var c := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(4, 4, 1)
	c.shape = box
	b.add_child(c)
	b.position = at
	tree.root.add_child(b)
	_made.append(b)
	return b


func _shoot(flight: Dictionary, velocity: Vector3) -> Projectile:
	var p := Projectile.new()
	p.place_item = func(w: WorldItem, at: Transform3D) -> void:
		w.transform = at
		tree.root.add_child(w)
		_placed.append(w)
	p.setup(ItemStack.of(_def(flight), 1), Vector3(0, 100, 0), velocity, 20.0, 30.0, 0.0)
	tree.root.add_child(p)
	_made.append(p)
	return p


func _fly_on(p: Projectile, ticks: int) -> void:
	for i in ticks:
		if is_instance_valid(p) and not p.is_queued_for_deletion():
			await tree.physics_frame


func test_flight_falls_and_slows() -> void:
	var v := Vector3(0, 0, -30)
	for i in 60:
		v = Projectile.fly(v, 0.0, 1.0 / 60.0)
	check(absf(v.y + 9.81) < 0.01 and v.z == -30.0, "a second of falling: %s" % v)
	check(Projectile.fly(Vector3(0, 0, -30), 0.01, 0.1).length() < 30.0, "the air slows it")
	var ahead := Projectile.heading(Vector3(3, 2, -5)) * Vector3.UP
	check(ahead.is_equal_approx(Vector3(3, 2, -5).normalized()), "the point is ahead")


func test_a_point_sticks_with_its_shaft_outside() -> void:
	_wall(Vector3(0, 100, -10))
	await tree.physics_frame
	var p := _shoot({"sticks": true, "point_m": 0.4, "depth_m": 0.1}, Vector3(0, 0, -30))
	await _fly_on(p, 40)
	check_eq(_placed.size(), 1, "one item left there")
	check(_placed[0].freeze, "it holds")
	var z := _placed[0].global_position.z
	check(absf(z + 9.5 - 0.3) < 0.05, "0.1 m deep: middle at %.2f" % z)


func test_a_blunt_thing_drops_on() -> void:
	_wall(Vector3(0, 100, -10))
	await tree.physics_frame
	var p := _shoot({}, Vector3(0, 0, -30))
	await _fly_on(p, 40)
	check(_placed.size() == 1 and not _placed[0].freeze, "loose")
	check(_placed[0].linear_velocity.z > 0.0, "thrown back")


func test_it_hurts_by_its_speed() -> void:
	var prey := _wall(Vector3(0, 100, -10), true) as Prey
	await tree.physics_frame
	var p := _shoot({"sticks": true}, Vector3(0, 0, -15))
	await _fly_on(p, 60)
	check(absf(prey.damage - 10.0) < 1.5, "half the speed, half the damage: %s" % prey.damage)
	check(prey.by == _placed[0] and not _placed[0].freeze, "it falls beside the prey")


func test_break_chance_leaves_nothing() -> void:
	_wall(Vector3(0, 100, -10))
	await tree.physics_frame
	var p := _shoot({"sticks": true, "break_chance": 1.0}, Vector3(0, 0, -30))
	await _fly_on(p, 40)
	check_eq(_placed.size(), 0, "broken")


func test_the_string_follows_the_hand() -> void:
	var held := Node3D.new()
	tree.root.add_child(held)
	_made.append(held)
	var look := WeaponLook.new()
	var cfg := {"tip": [-0.1, 0.6], "pull_m": [0.1, 0.4], "string_r": 0.001}
	cfg.string_colour = "#a08060"
	look.setup(held, cfg, null)
	check_eq(look.pull_m, 0.1, "at rest")
	look.show_draw(1.0, false, 0.1)
	check_eq(look.pull_m, 0.4, "drawn")
	var s := look.get_child(0) as MeshInstance3D
	var ends := [s.transform * Vector3(0, -0.5, 0), s.transform * Vector3(0, 0.5, 0)]
	check((ends[0] as Vector3).is_equal_approx(Vector3(-0.1, 0.6, 0)), "from the tip")
	check((ends[1] as Vector3).is_equal_approx(Vector3(-0.4, 0, 0)), "to the hand")


func test_a_sling_turns_while_drawn() -> void:
	var held := Node3D.new()
	var part := Node3D.new()
	part.position = Vector3(0, -0.4, 0)
	held.add_child(part)
	tree.root.add_child(held)
	_made.append(held)
	var look := WeaponLook.new()
	look.setup(held, {"turn_hz": 1.0, "pouch_m": 0.4}, null)
	look.show_draw(1.0, false, 0.5)
	check(part.position.is_equal_approx(Vector3(0, 0.4, 0)), "half a turn: %s" % part.position)
	for i in 60:
		look.show_draw(0.0, false, 0.1)
	check(part.position.distance_to(Vector3(0, -0.4, 0)) < 0.01, "hangs again")


func test_the_best_arrow_carried_is_shot() -> void:
	var carried := {&"plain": 3, &"iron": 1}
	var count := func(id: StringName) -> int: return carried.get(id, 0)
	var w := {"ammo": "plain", "better_ammo": ["steel", "iron"]}
	check_eq(PlayerWeapons.choose_ammo(w, count), &"iron", "the better one")
	carried.erase(&"iron")
	check_eq(PlayerWeapons.choose_ammo(w, count), &"plain", "else the plain one")
	carried.clear()
	check_eq(PlayerWeapons.choose_ammo(w, count), &"plain", "named when there is none")
	check_eq(PlayerWeapons.choose_ammo({}, count), &"", "not a bow")


func test_the_limbs_bend_with_the_string() -> void:
	var held := MeshInstance3D.new()
	tree.root.add_child(held)
	_made.append(held)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(
		[Vector3.ZERO, Vector3(-0.1, 0.6, 0), Vector3(0, -0.6, 0)]
	)
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK])
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	held.mesh = mesh
	var look := WeaponLook.new()
	var cfg := {"tip": [-0.1, 0.6], "pull_m": [0.1, 0.4], "string_r": 0.001, "bend_m": 0.1}
	cfg.string_colour = "#a08060"
	look.setup(held, cfg, null)
	check_eq(mesh.get_blend_shape_count(), 0, "the shared mesh stays")
	check_eq(held.mesh.get_blend_shape_count(), 1, "its own has the drawn shape")
	var rest: PackedVector3Array = held.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	check(rest[1].distance_to(Vector3(-0.1, 0.6, 0)) < 1e-3, "straight at rest: %s" % rest[1])
	var shape: Array = (held.mesh as ArrayMesh).surface_get_blend_shape_arrays(0)[0]
	var points: PackedVector3Array = shape[Mesh.ARRAY_VERTEX]
	check(points[0].is_equal_approx(Vector3.ZERO), "the handle stays")
	check(
		points[1].distance_to(Vector3(-0.2, 0.555, 0)) < 1e-3, "the tip comes back: %s" % points[1]
	)
	look.show_draw(1.0, false, 0.1)
	check_near(held.get_blend_shape_value(0), 1.0, 1e-5, "drawn")
	var s := look.get_child(0) as MeshInstance3D
	var end := s.transform * Vector3(0, -0.5, 0)
	check(end.distance_to(Vector3(-0.2, 0.555, 0)) < 1e-4, "the string stays on it: %s" % end)


func test_a_thrown_axe_turns_over_and_sticks_with_its_edge() -> void:
	var up := Projectile.rolling(Vector3(0, 0, -9), 0.0)
	check((up * Vector3.RIGHT).is_equal_approx(Vector3.FORWARD), "its edge ahead")
	check((up * Vector3.UP).is_equal_approx(Vector3.UP), "upright")
	var over := Projectile.rolling(Vector3(0, 0, -9), PI * 0.5) * Vector3.UP
	check(over.is_equal_approx(Vector3.FORWARD), "the top goes first: %s" % over)
	_wall(Vector3(0, 100, -5))
	var flight := {"sticks": true, "turns_hz": 2.0, "edge": [0.1, 0.14, 0], "depth_m": 0.03}
	var p := _shoot(flight, Vector3(0, 0, -20))
	await _fly_on(p, 40)
	check_eq(_placed.size(), 1, "it stays there")
	if _placed.is_empty():
		return
	var edge := _placed[0].transform * Vector3(0.1, 0.14, 0)
	check(absf(edge.z + 4.53) < 0.02, "the edge is 3 cm deep: %.3f" % edge.z)
	check(_placed[0].freeze, "stuck")
