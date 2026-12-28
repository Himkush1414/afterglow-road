extends TestCase
## TreeCutting on the sample world (06 §A5.2–3): tree records by id, chops
## adding up to a fall announced once, and the fall turned toward the wind.

const TIERS := [40.0, 120.0, 450.0, 2400.0]
## Map position of the first sample tree.
const TREE := Vector2(20.0, 30.0)
const CFG := {
	"fall_wind_deg": 20,
	"fall_wind_ref_ms": 20,
	"fall_delay_s": 0.4,
	"fall_min_s": 2.5,
	"fall_max_s": 4.0,
	"stump_h_m": 0.3,
	"young_drop_s": 1.5,
	"pole_item": "p",
	"stick_item": "s",
	"log_item": "l",
	"shake": {"move_m": 0.03, "ref_radius_m": 0.2, "hz": 5.0, "damping": 6.0},
}

var _world: WorldData
var _field: TreeField
var _cut: TreeCutting
var _wind := Vector3.ZERO
var _felled: Array = []
## The game minute the clock reads.
var _now := 100.0


func before_each() -> void:
	_world = WorldData.new()
	_field = TreeField.new()
	tree.root.add_child(_field)
	_cut = TreeCutting.new()
	tree.root.add_child(_cut)
	_wind = Vector3.ZERO
	_now = 100.0
	_felled.clear()


func after_each() -> void:
	_cut.free()
	_field.free()
	_world.free()


func _setup() -> bool:
	if not check(_world.load_dir(ContentDB.SAMPLE_ROOT + "/world"), ", ".join(_world.errors)):
		return false
	var defs: Array = (
		JSON
		. parse_string(FileAccess.get_file_as_string(ContentDB.SAMPLE_ROOT + "/data/trees.json"))
		. trees
	)
	if not check(_field.setup(_world, defs, {}, TIERS, ContentDB.SAMPLE_ROOT), "field"):
		return false
	var wind := func(_at: Vector3) -> Vector3: return _wind
	var now := func() -> float: return _now
	if not check(_cut.setup(_field, _world, defs, wind, now, CFG), ", ".join(_cut.errors)):
		return false
	_cut.tree_felled.connect(func(id: int, yaw: float) -> void: _felled.append([id, yaw]))
	return true


func _first_id() -> int:
	return _world.tree_chunk_index(Vector2i(0, 0)) << TreeField.RECORD_BITS


## Engine position at map (x, z), 1.6 m up.
func _eye(map: Vector2) -> Vector3:
	return _world.grid_to_world(Vector3(map.x, 1.6, map.y))


func test_a_tree_record_by_id() -> void:
	if not _setup():
		return
	var r := _cut.record_of(_first_id())
	var def: TreeDef = r.get("def")
	check(def != null and def.id == &"small_tree" and def.hp == 60, "its def")
	check((r.get("map", Vector2.INF) as Vector2).distance_to(TREE) < 0.01, "map position")
	check(_cut.record_of(_first_id() + 4000).is_empty(), "no such record")
	check(_cut.record_of(-1).is_empty(), "negative id")


func test_chops_add_up_to_one_fall() -> void:
	if not _setup():
		return
	var id := _first_id()
	var from := _eye(TREE - Vector2(2.0, 0.0))  # west of the tree
	for i in 5:
		_cut.chop(id, 10.0, from)
	check(_felled.is_empty(), "50 of 60")
	_cut.chop(id, 10.0, from)
	check_eq(_felled.size(), 1, "felled by the sixth")
	check_near(
		float(_felled[0][1]) if _felled.size() == 1 else 9.0, 0.0, 1e-3, "away from the hitter"
	)
	check_eq(_cut.felling.state(id), TreeFelling.FALLING)
	_cut.chop(id, 10.0, from)
	check_eq(_felled.size(), 1, "no second fall")
	_cut.chop(_first_id() + 4000, 10.0, from)
	check_eq(_felled.size(), 1, "an unknown tree does nothing")


func test_the_trunks_tell_what_tree_they_are() -> void:
	if not _setup():
		return
	var trunks := TrunkColliders.new()
	_cut.add_child(trunks)
	_cut.listen(trunks)
	var id := _first_id()
	_cut.chop(id, 15.0, _eye(TREE - Vector2(2.0, 0.0)))
	var got: Dictionary = trunks.about_tree.call(id)
	check_eq(got.get("name_key"), _entries()[0].name_key, "its name")
	check_near(float(got.get("left", 0.0)), 0.75, 1e-6, "45 of 60 left")
	check(trunks.about_tree.call(-1).is_empty(), "no tree")


func test_a_struck_tree_shakes() -> void:
	if not _setup():
		return
	_cut.chop(_first_id(), 0.0, _eye(TREE + Vector2(2.0, 0.0)))
	check(not _cut.shake.busy(), "a strike without power moves nothing")
	_cut.chop(_first_id(), 5.0, _eye(TREE + Vector2(2.0, 0.0)))
	check(_cut.shake.busy(), "the struck tree shakes")
	check(_cut.shake._dir.x < 0.0, "away from the hitter")


func test_the_fall_turns_toward_the_wind_at_the_tree() -> void:
	if not _setup():
		return
	_wind = Vector3(0.0, 0.0, 10.0)  # blowing toward +z at 10 m/s
	_cut.chop(_first_id(), 100.0, _eye(TREE - Vector2(2.0, 0.0)))
	check_eq(_felled.size(), 1, "felled")
	if _felled.size() == 1:
		check_near(rad_to_deg(float(_felled[0][1])), 10.0, 1e-2, "10 degrees toward +z")


## [model byte of the first record, billboards in the first tile].
func _counts() -> Array:
	var raw := _field.chunk_records(Vector2i(0, 0))
	return [raw[0], _field.tile_buffer(Vector2i(0, 0))[1]]


## T-06-3: a felled tree is absent from the far billboards (T3, from
## 1,000 m), and its record reads with model 255, which the mid-distance
## chunks (T2, from 300 m; the sample has no T2 models) and every other
## reader skip; the builds holding it are made again.
func test_t_06_3_a_felled_tree_leaves_the_far_tiers() -> void:
	if not _setup():
		return
	var before := _counts()
	check(int(before[0]) < 255 and int(before[1]) > 0, "the sample tile has trees: %s" % [before])
	_cut.chop(_first_id(), 1000.0, _eye(TREE - Vector2(2.0, 0.0)))
	check_eq(_counts(), [255, int(before[1]) - 1], "no model, one billboard fewer")
	check(_cut.record_of(_first_id()).is_empty(), "its record reads as no tree")
	check(_field._dirty_chunks.has(Vector2i(0, 0)), "its chunk is built again")
	check(_field._dirty_tiles.has(Vector2i(0, 0)), "its tile is built again")
	_field.removed = {}
	check_eq(_counts(), before, "back when no longer removed")


func _capsule_ids(body: Node3D) -> Array:
	return _field.trunks.colliders_of(body).map(
		func(b: StaticBody3D) -> int: return b.get_meta(&"tree_id")
	)


## A felled tree's trunk capsule goes at the pool's next selection; the
## other trees keep theirs.
func test_a_felled_tree_loses_its_trunk_capsule() -> void:
	if not _setup():
		return
	var body := Node3D.new()
	_field.add_child(body)
	body.global_position = _eye(TREE + Vector2(2.0, 0.0))
	_cut.listen(_field.trunks)
	_field.trunks.track(body)
	var before := _capsule_ids(body)
	check(before.has(_first_id()), "the tree has a capsule")
	_cut.chop(_first_id(), 1000.0, _eye(TREE - Vector2(2.0, 0.0)))
	_field.trunks.update(body)
	var after := _capsule_ids(body)
	check(not after.has(_first_id()), "gone after the fall")
	check_eq(after.size(), before.size() - 1, "the others stay")


## A flat ground under the first sample tree.
func _ground() -> StaticBody3D:
	var g := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	g.add_child(shape)
	var at := _world.grid_to_world(Vector3(TREE.x, 0.0, TREE.y))
	g.position = Vector3(at.x, _world.height_at(at.x, at.z), at.z)
	tree.root.add_child(g)
	return g


func test_setup_needs_the_fall_keys() -> void:
	if not _setup():
		return
	var less := CFG.duplicate()
	less.erase("fall_max_s")
	var wind := func(_at: Vector3) -> Vector3: return Vector3.ZERO
	var now := func() -> float: return 0.0
	check(not _cut.setup(_field, _world, [], wind, now, less), "fails")
	check(", ".join(_cut.errors).contains("fall_max_s"), "names the key")


## The felled tree falls in its place, comes to rest and is then a stump.
func test_a_felled_tree_falls_and_lands() -> void:
	if not _setup():
		return
	var g := _ground()
	var landed: Array = []
	_cut.tree_landed.connect(func(id: int, drops: Dictionary) -> void: landed.append([id, drops]))
	var id := _first_id()
	_cut.chop(id, 1000.0, _eye(TREE - Vector2(2.0, 0.0)))
	_cut.chop(id, 1000.0, _eye(TREE - Vector2(2.0, 0.0)))
	check_eq(_cut.awake().size(), 1, "one falling tree")
	var body: FallingTree = _cut.awake()[0] if _cut.awake().size() == 1 else null
	if body != null:
		check_eq(body.tree_id, id)
		var at := _world.world_to_grid(body.global_position)
		check(Vector2(at.x, at.z).distance_to(TREE) < 0.01, "in the tree's place")
	for _i in 60 * 8:
		await tree.physics_frame
		if not landed.is_empty():
			break
	var def := TreeDef.from_dict(_entries()[0])
	check_eq(landed.size(), 1, "landed once")
	check_eq([landed[0][0], landed[0][1].logs, landed[0][1].sticks], [id, def.logs, def.sticks])
	check_eq(_cut.felling.state(id), TreeFelling.STUMP)
	check(_cut.awake().is_empty(), "no longer awake")
	g.free()


func test_too_many_awake_freezes_the_oldest() -> void:
	if not _setup():
		return
	_cut.max_awake = 1
	var landed: Array = []
	_cut.tree_landed.connect(func(id: int, _d: Dictionary) -> void: landed.append(id))
	var first := _first_id()
	var second := first + 1
	if not check(not _cut.record_of(second).is_empty(), "a second sample tree"):
		return
	_cut.chop(first, 1000.0, _eye(TREE - Vector2(2.0, 0.0)))
	var body: FallingTree = _cut.awake()[0]
	_cut.chop(second, 1000.0, _eye(TREE - Vector2(2.0, 0.0)))
	check_eq(landed, [first], "the first is frozen and landed")
	check(body.is_landed, "at rest")
	check_eq(_cut.awake().size(), 1, "the second still falls")


## The first sample tree made young (no logs; 1 pole, 3 sticks), on flat
## ground; items its break-up places are collected in `placed`.
func _young(placed: Array, known: Array) -> bool:
	if not _setup():
		return false
	var young := TreeDef.from_dict(_entries()[0])
	young.logs = 0
	young.poles = 1
	young.sticks = 3
	_cut._defs[0] = young
	var any: ItemDef = ContentDB.item(StringName(ContentDB.ids("items")[0]))
	_cut.item_of = func(id: StringName) -> ItemDef: return any if known.has(id) else null
	_cut.place_item = func(w: WorldItem, at: Transform3D) -> void:
		placed.append([w.stack.def, at])
		w.free()
	return true


func _entries() -> Array:
	return (
		JSON
		. parse_string(FileAccess.get_file_as_string(ContentDB.SAMPLE_ROOT + "/data/trees.json"))
		. trees
	)


func _fell_and_wait(id: int, seconds: float) -> void:
	_cut.chop(id, 1000.0, _eye(TREE - Vector2(2.0, 0.0)))
	for _i in int(60 * seconds):
		await tree.physics_frame


func test_a_young_tree_turns_into_poles_and_sticks() -> void:
	var placed: Array = []
	if not _young(placed, [&"p", &"s"]):
		return
	var g := _ground()
	var id := _first_id()
	_cut.chop(id, 1000.0, _eye(TREE - Vector2(2.0, 0.0)))
	var body: FallingTree = _cut.awake()[0]
	var length := body.length_m
	await _fell_and_wait(id, 9.0)
	check_eq(_cut.felling.state(id), TreeFelling.REMOVED)
	check_eq(placed.size(), 4, "1 pole and 3 sticks")
	check(not is_instance_valid(body), "the body is gone")
	var base := _world.grid_to_world(Vector3(TREE.x, 0.0, TREE.y))
	base.y = _world.height_at(base.x, base.z)
	for p: Array in placed:
		var d := Vector2(
			(p[1] as Transform3D).origin.x - base.x, (p[1] as Transform3D).origin.z - base.z
		)
		check(d.length() < length + 2.0, "around the trunk (%.1f m)" % d.length())
		check(absf((p[1] as Transform3D).basis.y.y) < 0.01, "lying")
		var up := (p[1] as Transform3D).origin.y - base.y
		check_near(up, TreeCutting.LAY_M, 0.02, "on the ground")
	g.free()


func test_a_missing_item_is_skipped() -> void:
	var placed: Array = []
	if not _young(placed, [&"p"]):
		return
	var g := _ground()
	await _fell_and_wait(_first_id(), 9.0)
	check_eq(placed.size(), 1, "only the pole")
	g.free()


## A felled tree is no chop target, and 3 s later all of it is wood lying on
## the ground: nothing stands on end, nothing is left to hit but the stump.
func test_a_tree_with_logs_turns_into_lying_wood_and_a_stump() -> void:
	var seed_was := Rng.save_seed
	Rng.save_seed = 41
	if not _setup():
		return
	var g := _ground()
	_cut.stumps = Stumps.new()
	_cut.add_child(_cut.stumps)
	_cut.stumps.setup(_world, ContentDB.SAMPLE_ROOT)
	var ids: Array = []
	_cut.item_of = func(item: StringName) -> ItemDef:
		var d := ItemDef.new()
		d.id = item
		return d
	_cut.place_item = func(w: WorldItem, at: Transform3D) -> void:
		ids.append(w.stack.def.id)
		check(absf(at.basis.y.y) < 0.01, "%s lies" % w.stack.def.id)
		w.free()
	var id := _first_id()
	_cut.chop(id, 1000.0, _eye(TREE - Vector2(2.0, 0.0)))
	var body: FallingTree = _cut.awake()[0]
	for _i in 60 * 8:
		await tree.physics_frame
		if body.is_landed:
			break
	check(body.is_landed and ids.is_empty(), "it lies whole at first")
	check(ToolTarget.of(body) == null, "and is no chop target")
	check(_cut.about(id).is_empty(), "with nothing to show")
	for _i in int(60 * float(CFG.young_drop_s)) + 10:
		await tree.physics_frame
	var def := TreeDef.from_dict(_entries()[0])
	check_eq(ids.count(&"l"), def.logs, "its logs")
	check_eq(ids.count(&"p"), def.poles, "its poles")
	check_eq(ids.count(&"s"), def.sticks, "its sticks")
	check_eq(ids.count(&"fiber"), _cut.extras_of(id, def.extra_drops).size(), "the rolled extras")
	check(not is_instance_valid(body), "the tree is gone")
	check_eq(_cut.felling.state(id), TreeFelling.STUMP)
	check(_cut.stumps.has(id), "its stump is drawn")
	g.free()
	Rng.save_seed = seed_was


## A new world after loading: the stump is there, the tree is not; a tree
## saved before it became wood falls again and gives all of it.
func test_felled_trees_stay_down_after_loading() -> void:
	if not _setup():
		return
	var g := _ground()
	var id := _first_id()
	await _fell_and_wait(id, 1.0)
	var falling: Variant = JSON.parse_string(JSON.stringify(_cut.to_save()))
	await _fell_and_wait(id, 8.0)
	var done: Variant = JSON.parse_string(JSON.stringify(_cut.to_save()))
	check_eq(_cut.felling.state(id), TreeFelling.STUMP, "felled and turned into wood")
	for data: Variant in [done, falling]:
		after_each()
		before_each()
		if not _setup():
			break
		var placed: Array = []
		_cut.item_of = func(item: StringName) -> ItemDef:
			var d := ItemDef.new()
			d.id = item
			return d
		_cut.place_item = func(w: WorldItem, _at: Transform3D) -> void:
			placed.append(w.stack.def.id)
			w.free()
		_cut.stumps = Stumps.new()
		_cut.add_child(_cut.stumps)
		_cut.stumps.setup(_world, ContentDB.SAMPLE_ROOT)
		check(not _cut.record_of(id).is_empty(), "a new world has the tree")
		check(_cut.load_save(data), "loads")
		check(_cut.record_of(id).is_empty(), "it stands no more")
		if data == done:
			check(_cut.stumps.has(id) and _cut.awake().is_empty(), "only its stump")
		for _i in 60 * (9 if data == falling else 2):
			await tree.physics_frame
			if not placed.is_empty():
				break
		check(_cut.stumps.has(id), "its stump")
		check_eq(placed.has(&"l"), data == falling, "wood only when it was still to come")
	after_each()
	before_each()
	if _setup():
		var other := (done as Dictionary).duplicate(true)
		other["of"] = "another world"
		check(_cut.load_save(other), "a save from another world loads")
		check(not _cut.record_of(id).is_empty(), "its tree numbers mean nothing here")
	check(not _cut.load_save(null), "refuses other data")
	g.free()


func test_extra_rolls_follow_the_save_seed() -> void:
	var extras := [{"item": "fiber", "qty": 1, "chance": 0.5, "condition": ""}]
	var seed_was := Rng.save_seed
	Rng.save_seed = 7
	var first: Array = []
	var hits := 0
	for id in 200:
		var got := _cut.extras_of(id, extras)
		first.append(got.size())
		hits += got.size()
	var again: Array = []
	for id in 200:
		again.append(_cut.extras_of(id, extras).size())
	check_eq(again, first, "same seed, same rolls")
	check(hits > 60 and hits < 140, "about half (%d of 200)" % hits)
	check_eq(
		_cut.extras_of(1, [{"item": "x", "qty": 2, "chance": 1.0, "condition": ""}]), [&"x", &"x"]
	)
	check(
		_cut.extras_of(1, [{"item": "x", "qty": 1, "chance": 1.0, "condition": "rain"}]).is_empty(),
		"conditions are not met"
	)
	Rng.save_seed = seed_was


## The sample tree's harvest (2 berries by hand, 2-day cooldown) by id.
func test_tapping_by_id_then_the_cooldown() -> void:
	if not _setup():
		return
	var tapped: Array = []
	_cut.tree_tapped.connect(
		func(id: int, item: StringName, n: int) -> void: tapped.append([id, item, n])
	)
	var id := _first_id()
	check(_cut.can_tap(id, &"hand"), "can tap by hand")
	check(not _cut.can_tap(id, &"cut"), "not with the wrong tool")
	check(_cut.tap(id, &"cut").is_empty(), "wrong tool gives nothing")
	check_eq(_cut.tap(id, &"hand"), {"item": "berry", "qty": 2})
	check_eq(tapped, [[id, &"berry", 2]], "announced once")
	check(not _cut.can_tap(id, &"hand"), "cooling down")
	check(_cut.tap(id, &"hand").is_empty(), "nothing while cooling down")
	_now += 2.0 * GameClock.GMIN_PER_DAY - 1.0
	check(not _cut.can_tap(id, &"hand"), "a minute before the end")
	_now += 1.0
	check(_cut.can_tap(id, &"hand"), "again after 2 days")
	check(not _cut.can_tap(_first_id() + 4000, &"hand"), "unknown tree")
	check(_cut.tap(_first_id() + 4000, &"hand").is_empty(), "unknown tree gives nothing")
	_cut.chop(id, 1000.0, _eye(TREE - Vector2(2.0, 0.0)))
	check(not _cut.can_tap(id, &"hand"), "felled")
