extends TestCase
## Streamer: load within 384 m of a region's box, unload beyond 448 m,
## load steps within the frame budget, and deltas kept across unloads.

var _world: WorldData
var _streamer: Streamer
var _body: Node3D


func before_each() -> void:
	_world = WorldData.new()
	_streamer = Streamer.new()
	_body = Node3D.new()
	tree.root.add_child(_streamer)
	tree.root.add_child(_body)


func after_each() -> void:
	_body.free()
	_streamer.free()
	_world.free()


func _load(dir: String) -> bool:
	if not check(_world.load_dir(dir), "load %s: %s" % [dir, ", ".join(_world.errors)]):
		return false
	_streamer.setup(_world)
	_streamer.track(_body)
	return true


## The region in the middle of the loaded map (the only one on a one-region map).
func _middle() -> Vector2i:
	var k := (ceili(_world.size_m / WorldData.REGION_M) - 1) / 2
	return Vector2i(k, k)


## The middle region and its neighbours that lie on the map.
func _middle_and_neighbours() -> Array:
	var per_side := ceili(_world.size_m / WorldData.REGION_M)
	var m := _middle()
	var out := []
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var r := m + Vector2i(dx, dz)
			if r.x >= 0 and r.y >= 0 and r.x < per_side and r.y < per_side:
				out.append(r)
	out.sort()
	return out


## Puts the body in the middle of the box of `region` (metres from the corner).
func _inside(region: Vector2i) -> void:
	var m := (Vector3(region.x, 0.0, region.y) + Vector3(0.5, 0.0, 0.5)) * WorldData.REGION_M
	_body.global_position = _world.grid_to_world(m)


## Puts the body `d` metres west of the box of `region` (metres from the corner),
## level with the box's middle.
func _west_of(region: Vector2i, d: float) -> void:
	var m := Vector3(region.x * WorldData.REGION_M - d, 0.0, (region.y + 0.5) * WorldData.REGION_M)
	_body.global_position = _world.grid_to_world(m)


func test_load_and_unload_thresholds() -> void:
	if not _load(WorldData.default_dir()):
		return
	var r := _middle()
	_west_of(r, 390.0)
	_streamer.update()
	check_eq(_streamer.state_of(r), Region.State.UNLOADED, "390 m: not loaded")
	_west_of(r, 380.0)
	_streamer.update()
	check(_streamer.state_of(r) != Region.State.UNLOADED, "380 m: loading or loaded")
	for i in 200:  # as many frames as the machine needs for its load steps
		_streamer.update()
		if _streamer.state_of(r) == Region.State.ACTIVE:
			break
	_west_of(r, 440.0)
	_streamer.update()
	check_eq(_streamer.state_of(r), Region.State.ACTIVE, "440 m: still loaded (hysteresis)")
	_west_of(r, 450.0)
	_streamer.update()
	check_eq(_streamer.state_of(r), Region.State.UNLOADED, "450 m: unloaded")
	_west_of(r, 420.0)
	_streamer.update()
	check_eq(_streamer.state_of(r), Region.State.UNLOADED, "420 m from unloaded: stays unloaded")
	await tree.process_frame
	for n in _streamer.get_children():
		check(n is Region and _streamer.loaded_regions().has((n as Region).coord), "no stale nodes")


func test_inside_a_region_loads_its_neighbours_within_range() -> void:
	if not _load(WorldData.default_dir()):
		return
	_inside(_middle())
	_streamer.update()
	var loaded := _streamer.loaded_regions()
	loaded.sort()
	check_eq(
		loaded,
		_middle_and_neighbours(),
		"the region and its neighbours on the map (256 m from the box edges)"
	)


func test_load_steps_stay_within_the_budget() -> void:
	if not _load(WorldData.default_dir()):
		return
	_streamer.budget_ms = 0.0
	_inside(_middle())
	var ticks := 0
	while ticks < 50:
		_streamer.update()
		ticks += 1
		var all_active := true
		for r: Vector2i in _streamer.loaded_regions():
			all_active = all_active and _streamer.state_of(r) == Region.State.ACTIVE
		if all_active:
			break
	# a zero budget runs one load step per tick: 4 steps (read, delta, cliffs, rocks) per region
	check_eq(ticks, 4 * _middle_and_neighbours().size(), "one load step per tick")


func test_deltas_survive_unload_and_return_on_load() -> void:
	if not _load(WorldData.default_dir()):
		return
	var r := _middle()
	_west_of(r, 100.0)
	_streamer.update()
	var region := _streamer.region_node(r)
	region.begin_load({"changed": 1})
	region.load_step()
	check_eq(_streamer.deltas().get(r), {"changed": 1}, "loaded region's delta is saved")
	_west_of(r, 500.0)
	_streamer.update()
	check_eq(_streamer.deltas().get(r), {"changed": 1}, "kept after unload")
	_west_of(r, 100.0)
	_streamer.update()
	_streamer.update()
	var again := _streamer.region_node(r).delta()
	check_eq(again.get("changed"), 1, "applied again on load")
	check_eq(again.size(), 3, "with the ground and the file it belongs to")


func test_the_sample_world_has_one_region() -> void:
	if not _load(ContentDB.SAMPLE_ROOT + "/world"):
		return
	_body.global_position = Vector3.ZERO
	_streamer.update()
	check_eq(_streamer.loaded_regions(), [Vector2i(0, 0)])


func test_the_game_saves_streamer_deltas() -> void:
	check_eq(await App.start_game("slot_1", true), OK)
	await tree.process_frame
	var game := Game.current
	if check(game != null, "game running"):
		check_eq(SaveGame.region_source.call(), game.streamer.deltas(), "region source")


func test_place_item_into_loaded_or_kept_region() -> void:
	if not _load(WorldData.default_dir()):
		return
	var m := _middle()
	_inside(m)
	_streamer.update()
	for i in 500:
		if _streamer.state_of(m) == Region.State.ACTIVE:
			break
		_streamer.update()
	var stone: ItemDef = null
	for id: String in ContentDB.ids("items"):
		stone = ContentDB.item(StringName(id))
		break
	var w := WorldItem.new()
	w.setup(ItemStack.of(stone, 1))
	var at := Transform3D(Basis.IDENTITY, _body.global_position + Vector3(1, 0, 1))
	_streamer.place_item(w, at)
	check(w.get_parent() == _streamer.region_node(m).items_root, "loaded region holds it")
	check(w.global_position.is_equal_approx(at.origin), "placed where asked")
	var far := Vector2i(0, 0) if m != Vector2i(0, 0) else Vector2i(1, 1)
	if _streamer.state_of(far) == Region.State.UNLOADED:
		var mp := (Vector3(far.x, 0.0, far.y) + Vector3(0.5, 0.0, 0.5)) * WorldData.REGION_M
		mp += Vector3(_world.corner_m, 0.0, _world.corner_m)
		var w2 := WorldItem.new()
		w2.setup(ItemStack.of(stone, 1), 909)
		_streamer.place_item(w2, Transform3D(Basis.IDENTITY, _world.map_to_world(mp)))
		var kept: Array = (_streamer.deltas().get(far, {}) as Dictionary).get("items", [])
		check(kept.size() == 1 and kept[0].uid == 909, "unloaded region keeps the entry")
		check((kept[0].xform as Transform3D).origin.is_equal_approx(mp), "entry in map coordinates")


func test_scorch_marks_go_to_the_loaded_or_kept_region() -> void:
	if not _load(WorldData.default_dir()):
		return
	var m := _middle()
	_inside(m)
	_streamer.update()
	for i in 500:
		if _streamer.state_of(m) == Region.State.ACTIVE:
			break
		_streamer.update()
	var at := _body.global_position + Vector3(1, 0, 1)
	_streamer.add_scorch(at, 0.4)
	var marks := _streamer.region_node(m).scorches()
	check_eq(marks.size(), 1, "the loaded region holds it")
	if marks.size() == 1:
		check((marks[0].pos as Vector3).is_equal_approx(_world.world_to_map(at)), "map coordinates")
		check_near(float(marks[0].r), 0.4, 1e-6, "radius")
	var saved: Array = (_streamer.deltas().get(m, {}) as Dictionary).get("burnt", [])
	check_eq(saved.size(), 1, "saved with the region")
	var far := Vector2i(0, 0) if m != Vector2i(0, 0) else Vector2i(1, 1)
	if _streamer.state_of(far) == Region.State.UNLOADED:
		var mp := (Vector3(far.x, 0.0, far.y) + Vector3(0.5, 0.0, 0.5)) * WorldData.REGION_M
		mp += Vector3(_world.corner_m, 0.0, _world.corner_m)
		_streamer.add_scorch(_world.map_to_world(mp), 0.6)
		var kept: Array = (_streamer.deltas().get(far, {}) as Dictionary).get("burnt", [])
		check(kept.size() == 1 and float(kept[0].r) == 0.6, "unloaded region keeps the mark")
		if kept.size() == 1:
			check((kept[0].pos as Vector3).is_equal_approx(mp), "kept in map coordinates")
