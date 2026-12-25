extends TestCase
## Places to gather at (14 §5): the same every time, on the right ground, near
## water when asked, taken, empty, and back after their days.

var _world := WorldData.new()
var _spots: ResourceSpots
var _now := 1000.0
var _got: Array[ItemStack] = []


static func _cfg() -> Dictionary:
	var item: String = ContentDB.ids("items")[0]
	return {
		"cell_m": 20,
		"range_m": 40,
		"gap_m": 1.0,
		"slope_max_deg": 89,
		"kinds":
		{
			"loose": {"item": item, "regrow_gdays": 2, "per_ha": {"ground": 200}},
			"shore": {"item": item, "regrow_gdays": 2, "per_ha": {"ground": 400}, "shore_m": 4},
		}
	}


func before_each() -> void:
	check(_world.is_loaded() or _world.load_dir(ContentDB.SAMPLE_ROOT + "/world"))
	_spots = ResourceSpots.new()
	_spots.layer_at = func(p: Vector3) -> StringName: return &"ground" if p.x < 60.0 else &"other"
	_spots.depth_of = func(p: Vector3) -> float: return 1.0 if p.z > 30.0 else 0.0
	_spots.minute_now = func() -> float: return _now
	_got.clear()
	_spots.yielded.connect(func(s: Array[ItemStack], _at: Vector3) -> void: _got.append_array(s))
	check(_spots.setup(_world, _cfg()), ", ".join(_spots.errors))
	tree.root.add_child(_spots)


func after_each() -> void:
	_spots.free()


func test_a_cell_always_has_the_same_places() -> void:
	var a := _spots.places(Vector2i(0, 0))
	check(a.size() > 3, "%d places" % a.size())
	check_eq(_spots.places(Vector2i(0, 0)), a, "again")
	check(_spots.places(Vector2i(1, 0)) != a, "another cell has others")
	var ids := a.map(func(p: Dictionary) -> String: return p.id)
	for id: String in ids:
		check_eq(ids.count(id), 1, "one of each id")


func test_places_keep_to_their_ground_water_and_gap() -> void:
	check_eq(_spots.places(Vector2i(4, 0)).size(), 0, "nothing on other ground")
	check_eq(_spots.places(Vector2i(0, 2)).size(), 0, "nothing in deep water")
	var near := 0
	for z in 2:
		var all := _spots.places(Vector2i(0, z))
		for p in all:
			if p.kind == "shore":
				near += 1
				check((p.at as Vector3).z > 25.9, "by the water: %s" % p.at)
			for q in all:
				check(p == q or (p.at as Vector3).distance_to(q.at) >= 1.0, "apart")
	check(near > 0, "some by the shore")


func _walk(to: Vector3) -> void:
	for i in 60:
		_spots.follow(to)


func test_cells_come_and_go_with_the_player() -> void:
	_walk(Vector3(10, 0, 10))
	var n := _spots.spots().size()
	check(n > 5, "%d bodies" % n)
	_walk(Vector3(2000, 0, 10))
	check_eq(_spots.spots().size(), 0, "all behind are gone")


func test_a_taken_place_is_empty_until_its_days_are_over() -> void:
	_walk(Vector3(10, 0, 10))
	var s := _spots.spots()[0]
	s.gather()
	check_eq(_got.size(), 1, "one item")
	check(not s.interactable.enabled and not s.full.visible, "empty")
	s.gather()
	check_eq(_got.size(), 1, "nothing more")
	_now += 1.9 * 1440.0
	_spots.refresh()
	check(not s.interactable.enabled, "not yet")
	_now += 0.2 * 1440.0
	_spots.refresh()
	check(s.interactable.enabled and s.full.visible, "back")
	check(_spots.to_save().is_empty(), "nothing to remember")


func test_what_was_taken_is_saved() -> void:
	_walk(Vector3(10, 0, 10))
	var id := _spots.spots()[0].id
	_spots.spots()[0].gather()
	var data: Variant = JSON.parse_string(JSON.stringify(_spots.to_save()))
	check_eq((data as Dictionary).keys(), [id], "only what was touched")
	check(_spots.load_save({}), "a fresh game")
	check(_spots.spots()[0].interactable.enabled, "full there")
	check(_spots.load_save(data), "loaded")
	check(not _spots.spots()[0].interactable.enabled, "taken again")


func test_wrong_numbers_are_named() -> void:
	var s := ResourceSpots.new()
	check(not s.setup(_world, {"cell_m": 10}))
	var bad := _cfg()
	bad.kinds = {"x": {"per_ha": {}}}
	check(not s.setup(_world, bad), "a kind without item or node")
	s.free()


func test_mushrooms_face_outward() -> void:
	var cfg := {
		"count": 5,
		"height_m": [0.05, 0.1],
		"cap_m": [0.03, 0.05],
		"spread_m": 0.2,
		"cap": "#805030",
		"stem": "#d0c0a0"
	}
	var mesh := SpotLook.mushrooms(cfg, 1)
	var a := mesh.surface_get_arrays(0)
	var up := 0
	var top := mesh.get_aabb().end.y
	for i in (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size():
		if (a[Mesh.ARRAY_VERTEX] as PackedVector3Array)[i].y > top - 0.001:
			up += 1
			check((a[Mesh.ARRAY_NORMAL] as PackedVector3Array)[i].y > 0.0, "the cap looks up")
	check(up > 0)


func test_a_twig_carries_broad_leaves_and_berries() -> void:
	var cfg := {
		"count": 4,
		"height_m": [0.5, 1.0],
		"width_m": 0.01,
		"spread_m": 0.1,
		"bend": 0.5,
		"leaflets": 5,
		"leaflet_m": 0.1,
	}
	var frond := GrassBlades.mesh(cfg, 1).get_faces().size()
	cfg.leaf_width = 0.6
	var bare := GrassBlades.mesh(cfg, 1).get_faces().size()
	check(bare > frond, "broad leaves have more to them than leaflets")
	cfg.berries = 2
	cfg.berry_m = 0.01
	check_eq(GrassBlades.mesh(cfg, 1).get_faces().size() - bare, 4 * 2 * 8 * 3, "two a twig")


func test_a_plant_looks_brighter_while_focused() -> void:
	var m := MeshInstance3D.new()
	var own := StandardMaterial3D.new()
	m.set_meta(Interactable.OWN_LOOK, own)
	var body := StaticBody3D.new()
	body.add_child(m)
	var it := Interactable.new()
	body.add_child(it)
	tree.root.add_child(body)
	it.set_focused(true)
	check(m.material_override == own and m.material_overlay == null, "its own look")
	it.set_focused(false)
	check(m.material_override == null, "and back")
	body.free()


func test_placed_kinds_come_from_outside() -> void:
	var cfg := _cfg()
	cfg.kinds = {"laid": {"item": ContentDB.ids("items")[0], "regrow_gdays": 0}}
	check(_spots.setup(_world, cfg), ", ".join(_spots.errors))
	var known := [false]
	_spots.placed_in = func(cell: Vector2i) -> Variant:
		if not known[0]:
			return null
		if cell != Vector2i.ZERO:
			return []
		var at := Vector3(5, _world.height_at(5, 5), 5)
		var one := {"id": "laid:5:5", "kind": "laid", "at": at, "yaw": 0.0, "size": 0.5}
		var odd := one.duplicate()
		odd.kind = "unheard_of"
		return [one, odd]
	for i in 60:
		_spots.follow(Vector3(5, 0, 5))
	check_eq(_spots.spots().size(), 0, "nothing while its region is unknown")
	known[0] = true
	for i in 60:
		_spots.follow(Vector3(5, 0, 5))
	check_eq(_spots.spots().size(), 1, "the one of a known kind")
	_spots.spots()[0].gather()
	check_eq(_got.size(), 1, "taken")
	_now += 100.0 * 1440.0
	check_eq(_spots.left_of("laid:5:5", _spots.spots()[0].kind), 0.0, "0 days: never again")


func test_dry_kinds_go_ashore() -> void:
	var wet := Vector3(10, _world.height_at(10, 33), 33)
	var land := _spots.ashore(wet)
	check(land.z <= 30.0 and land.distance_to(wet) < 8.0, "the near shore: %s" % land)
	check_eq(_spots.ashore(Vector3(10, 0, 5)), Vector3(10, 0, 5), "dry stays")


func test_stone_looks_have_a_hull_and_a_hollow() -> void:
	var cfg := {"radius_m": 1.0, "height_m": 0.3}
	var box := SpotLook.heap(cfg, 0).get_aabb()
	check(box.end.y > 0.2 and box.position.y < -0.1, "a heap, its edge in the ground: %s" % box)
	var up: PackedVector3Array = SpotLook.heap(cfg, 0).surface_get_arrays(0)[Mesh.ARRAY_NORMAL]
	check(up[0].y > 0.5, "it faces up: %s" % up[0])
	var at: PackedVector3Array = SpotLook.heap(cfg, 0).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var outer := ceili(SpotLook.HEAP_RINGS * 0.78)
	for i in range(outer * SpotLook.HEAP_SIDES, at.size()):
		check(at[i].y < 0.14, "it runs out low, without a wall: %s" % at[i])
	cfg.height_m = -0.3
	check(SpotLook.heap(cfg, 0).get_aabb().end.y < box.end.y, "dug out it is lower")
	var k := {"look": {"rock": {"models": ["boulder_1"]}, "scale": [2, 2]}, "solid": true}
	var look := SpotLook.build(k, 0, 0.5, false)
	var hull := SpotLook.hull(look) as ConvexPolygonShape3D
	check(hull != null and hull.points.size() >= 8, "a hull to bump into")
	look.free()


func test_nothing_floats_on_a_slope() -> void:
	var steep := Vector3.ZERO
	var most := 0.0
	for x in range(10, 200, 7):
		for z in range(10, 200, 7):
			var rise := absf(_world.height_at(x + 1.0, z) - _world.height_at(x - 1.0, z))
			if rise > most:
				most = rise
				steep = Vector3(x, _world.height_at(x, z), z)
	check(most > 0.1, "the sample world has a slope")
	var box := AABB(Vector3(-1.0, 0.0, -1.0), Vector3(2.0, 1.5, 2.0))
	var rock := _spots.seat(steep, 0.4, box, {"solid": true, "look": {"rock": {}}})
	check(rock.basis.y.is_equal_approx(Vector3.UP), "a rock stands upright")
	for i in 8:
		var way := Vector3(0.8, 0.0, 0.0).rotated(Vector3.UP, TAU * i / 8)
		var rim := _world.height_at(steep.x + way.x, steep.z + way.z)
		check(rock.origin.y <= rim + 0.01, "ground at its rim in every direction")
	var heap := _spots.seat(steep, 0.4, box, {"solid": false, "look": {"heap": {}}})
	check(heap.basis.y.y < 0.9999, "a heap lies along the slope")
	check_eq(heap.origin, steep, "on the ground")
	var plant := _spots.seat(steep, 0.4, box, {"solid": false, "look": {"blades": {}}})
	check(plant.basis.y.is_equal_approx(Vector3.UP), "a plant grows upright")


func test_what_is_looked_at_gets_brighter_but_does_not_glow() -> void:
	var leaf := SpotLook.brighter(Color(0.2, 0.4, 0.1), 1.5)
	check(leaf.is_equal_approx(Color(0.3, 0.6, 0.15)), "a dark colour in full")
	var white := SpotLook.brighter(Color(0.9, 0.9, 0.8), 1.5)
	check_near(white.r, 1.0, 1e-5, "a pale one up to white")
	check_near(white.b / white.r, 0.8 / 0.9, 1e-5, "in its own colour")
