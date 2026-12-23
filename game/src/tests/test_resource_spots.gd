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
