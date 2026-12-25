extends TestCase
## Buildings in the world (16 §4, §13): bodies one bumps into, one MultiMesh
## per kind of piece, falling in waves, saving.

const T := Structure.Place

var _b: BuildSystem
var _defs := {}


func before_each() -> void:
	_b = BuildSystem.new()
	tree.root.add_child(_b)
	_defs = {
		"base": _def("cell_floor", Vector3(2, 0.5, 2), 100.0),
		"wall": _def("edge", Vector3(2, 3, 0.2)),
		"door_wall": _def("edge", Vector3(2, 3, 0.2), -1.0, "door"),
		"window_wall": _def("edge", Vector3(2, 3, 0.2), -1.0, "window"),
		"tile": _def("cell_floor", Vector3(2, 0.2, 2)),
		"door": _def("door", Vector3(1, 2.1, 0.06)),
		"roof": _def("cell_roof", Vector3(2, 2, 2)),
	}
	for id: String in _defs:
		(_defs[id] as PieceDef).id = StringName(id)


func after_each() -> void:
	_b.free()


func _def(slot: String, size: Vector3, base := -1.0, opening := "") -> PieceDef:
	var d := PieceDef.new()
	d.slot = StringName(slot)
	d.size_m = size
	d.support_base = base
	d.support_v = 20.0
	d.support_h = 30.0
	d.stages = 1
	d.opening = StringName(opening)
	d.category = &"timber"
	return d


func _put(id: String, key: Vector4i, dir := 0) -> Structure.Piece:
	var spot := BuildSnap.Spot.new()
	spot.structure = _b.structures[0] if not _b.structures.is_empty() else null
	spot.xform = Transform3D(Basis(Vector3.UP, 0.5), Vector3(700, 40, 700))
	spot.key = key
	spot.dir = dir
	return _b.put(spot, _defs[id], [{"item": "x", "qty": 2}])


## What a ray from `from` to `to` (in the building's frame) hits, or {}.
func _ray(from: Vector3, to: Vector3) -> Dictionary:
	await tree.physics_frame
	await tree.physics_frame
	var x := _b.structures[0].xform
	var q := PhysicsRayQueryParameters3D.create(x * from, x * to, BuildSystem.LAYERS)
	return _b.get_world_3d().direct_space_state.intersect_ray(q)


func test_walls_stop_and_doorways_let_through() -> void:
	_put("base", Vector4i(0, 0, 0, T.TILE))
	var wall := _put("wall", Vector4i(0, 0, 0, T.NORTH))
	_put("door_wall", Vector4i(0, 1, 0, T.NORTH))
	var hit: Dictionary = await _ray(Vector3(1, 1, 1), Vector3(1, 1, -3))
	if check(not hit.is_empty(), "a wall"):
		check_eq(_b.piece_of(hit.collider, hit.shape), [_b.structures[0], wall])
	hit = await _ray(Vector3(1, 1, 1), Vector3(1, 1, 5))
	check(hit.is_empty(), "through the doorway")
	hit = await _ray(Vector3(0.2, 1, 1), Vector3(0.2, 1, 5))
	check(not hit.is_empty(), "beside the doorway")
	hit = await _ray(Vector3(1, 1, 1), Vector3(1, -1, 1))
	check_near((_b.structures[0].xform.affine_inverse() * (hit.position as Vector3)).y, 0.0, 0.001)


func test_a_roof_slopes_up_to_its_direction() -> void:
	_put("base", Vector4i(0, 0, 0, T.TILE))
	_put("wall", Vector4i(0, 0, 0, T.NORTH))
	_put("roof", Vector4i(0, 0, 1, T.ROOF), 0)
	var into := _b.structures[0].xform.affine_inverse()
	for z: float in [0.5, 1.5]:
		var hit: Dictionary = await _ray(Vector3(1, 9, z), Vector3(1, 2, z))
		if check(not hit.is_empty(), "roof at %s" % z):
			check_near((into * (hit.position as Vector3)).y, 3.0 + 2.0 - z, 0.01)


func test_one_multimesh_for_a_kind() -> void:
	for i in 3:
		_put("base", Vector4i(i, 0, 0, T.TILE))
		_put("wall", Vector4i(i, 0, 0, T.NORTH))
	var found := _b.find_children("*", "MultiMeshInstance3D", true, false)
	check_eq(found.size(), 2, "foundations and walls")
	for m: MultiMeshInstance3D in found:
		check_eq(m.multimesh.instance_count, 3)


func test_what_loses_its_hold_falls() -> void:
	_put("base", Vector4i(0, 0, 0, T.TILE))
	var wall := _put("wall", Vector4i(0, 0, 0, T.NORTH))
	_put("tile", Vector4i(0, 0, 1, T.TILE))
	_put("wall", Vector4i(0, 0, 1, T.NORTH))
	var fallen: Array[StringName] = []
	_b.fell.connect(func(p: Structure.Piece, _at: Transform3D) -> void: fallen.append(p.def.id))
	_b.remove(_b.structures[0], wall)
	check(fallen.is_empty(), "not at once")
	_b._process(BuildSystem.WAVE_S)
	check_eq(fallen, [&"tile"] as Array[StringName])
	_b._process(BuildSystem.WAVE_S)
	check_eq(fallen, [&"tile", &"wall"] as Array[StringName])
	_b._process(BuildSystem.WAVE_S)
	check(_b._shaken.is_empty(), "the rest stands")
	_b.remove(_b.structures[0], _b.structures[0].all()[0])
	check(_b.structures.is_empty(), "nothing left of it")


func test_putting_a_piece_is_quick_in_a_large_building() -> void:
	for i in 12:
		for j in 12:
			_put("base", Vector4i(i, j, 0, T.TILE))
			_put("wall", Vector4i(i, j, 0, T.NORTH))
			_put("wall", Vector4i(i, j, 0, T.WEST))
	var ms := INF
	for i in 5:  # the best of five: other programs share the processor
		var from := Time.get_ticks_usec()
		_put("tile", Vector4i(i, 0, 1, T.TILE))
		ms = minf(ms, (Time.get_ticks_usec() - from) / 1000.0)
	print("a piece more on 432: %.2f ms" % ms)
	check(ms < 20.0, "%.2f ms" % ms)


func test_a_door_opens_and_shuts() -> void:
	_put("base", Vector4i(0, 0, 0, T.TILE))
	_put("door_wall", Vector4i(0, 0, 0, T.NORTH))
	var door := _put("door", Vector4i(0, 0, 0, T.HANGS_NORTH))
	var from := Vector3(1.0, 1.0, 1.0)
	var to := Vector3(1.0, 1.0, -1.0)
	await tree.physics_frame
	await tree.physics_frame
	var hit: Dictionary = await _ray(from, to)
	check(not hit.is_empty(), "shut")
	check_eq(_b.piece_of(hit.collider, hit.shape), [_b.structures[0], door])
	var leaf := hit.collider as BuildLeaf
	check_eq(leaf.interactable.primary_key, "prompt.open")
	leaf.gather()
	for i in 50:
		await tree.physics_frame
	check((await _ray(from, to)).is_empty(), "open")
	check_eq([door.state, leaf.interactable.primary_key], [{"open": true}, "prompt.close"])
	check_eq(_b.structures[0].to_save().size(), 3, "still a piece of the building")
	var body := StaticBody3D.new()  # stands in the doorway
	body.collision_layer = 1 << 5
	var ball := CollisionShape3D.new()
	ball.shape = SphereShape3D.new()
	body.add_child(ball)
	_b.add_child(body)
	body.global_position = _b.structures[0].xform * Vector3(1.0, 1.0, 0.0)
	await tree.physics_frame
	await tree.physics_frame
	leaf.gather()
	check(leaf.is_open(), "does not close on anyone")
	body.free()
	await tree.physics_frame
	leaf.gather()
	for i in 50:
		await tree.physics_frame
	check(not (await _ray(from, to)).is_empty(), "shut again")
	_b.remove(_b.structures[0], door)
	await tree.physics_frame
	await tree.physics_frame
	check((await _ray(from, to)).is_empty(), "gone")


func test_a_house_is_a_shelter() -> void:
	for i in 2:
		for j in 2:
			_put("base", Vector4i(i, j, 0, T.TILE))
	for n in 2:
		_put("window_wall" if n == 1 else "door_wall", Vector4i(n, 2, 0, T.NORTH))
		_put("wall", Vector4i(n, 0, 0, T.NORTH))
		_put("wall", Vector4i(0, n, 0, T.WEST))
		_put("wall", Vector4i(2, n, 0, T.WEST))
	var door := _put("door", Vector4i(0, 2, 0, T.HANGS_NORTH))
	for i in 2:
		for j in 2:
			_put("tile", Vector4i(i, j, 1, T.TILE))
	var s := Shelter.new()
	s.setup(ContentDB.tuning("shelter"), _b.get_world_3d())
	var feet: Vector3 = _b.structures[0].xform * Vector3(2.0, 0.0, 2.0)
	await tree.physics_frame
	await tree.physics_frame
	var shut := s.look(feet)
	check_eq(shut[0], "timber", "what it is made of")
	check(shut[1] >= 0.8 and shut[1] < 1.0, "only the window is open: %s" % shut[1])
	_b.leaf_of(_b.structures[0], door).gather()
	for i in 50:
		await tree.physics_frame
	var open := s.look(feet)
	check(open[1] < shut[1], "an open door lets the wind in: %s" % open[1])
	for i in 2:
		for j in 2:
			_b.remove(_b.structures[0], _b.structures[0].at(Vector4i(i, j, 1, T.TILE)))
	await tree.physics_frame
	await tree.physics_frame
	check_eq(s.look(feet)[0], "", "no roof")


func test_t_16_9_taking_down_gives_back_what_was_paid() -> void:
	_put("base", Vector4i(0, 0, 0, T.TILE))
	var wall := _put("wall", Vector4i(0, 0, 0, T.NORTH))
	wall.paid = [{"item": "timber_block", "qty": 4}, {"item": "peg", "qty": 4}]
	var work := BuildWork.new()
	work.buildings = _b
	var got := []
	work.taken.connect(func(p: Structure.Piece, _at: Transform3D) -> void: got.append(p.paid))
	check(not work.press(true), "nothing in view")
	var there := [_b.structures[0], wall]
	work.advance(0.1, there)
	check(work.press(true))
	work.advance(1.0, there)
	work.press(false)
	work.advance(1.0, there)
	check_eq(got, [], "let go too early")
	work.press(true)
	work.advance(1.0, there)
	work.advance(0.1, [])
	work.advance(1.0, there)
	check_eq(got, [], "looked away")
	work.press(true)
	work.advance(1.6, there)
	check_eq(got, [[{"item": "timber_block", "qty": 4}, {"item": "peg", "qty": 4}]])
	check_eq(_b.structures[0].all().size(), 1, "the wall is gone")
	work.free()


func test_no_plants_root_under_or_against_a_floor() -> void:
	_put("base", Vector4i(0, 0, 0, T.TILE))
	_put("base", Vector4i(1, 0, 0, T.TILE))
	var holes := _b.holes()
	check_eq(holes.size(), 2, "one for each foundation")
	for x in 17:
		for z in 9:
			var at := _b.structures[0].xform * Vector3(x * 0.25, 0.0, z * 0.25)
			check(GrassField._in_hole(holes, at.x, at.z), "bare at %d %d" % [x, z])
	var off := _b.structures[0].xform * Vector3(1.0, 0.0, 4.0)
	check(not GrassField._in_hole(holes, off.x, off.z), "but not two metres off")


func test_t_16_6_what_is_poured_holds_only_when_cured() -> void:
	var now := [100.0]
	_b.clock_now = func() -> float: return now[0]
	_defs.poured = _def("edge", Vector3(2, 3, 0.2))
	var def: PieceDef = _defs.poured
	def.id = &"poured"
	def.stages = 2
	def.hp = 800.0
	_put("base", Vector4i(0, 0, 0, T.TILE))
	var p := _put("poured", Vector4i(0, 0, 0, T.NORTH))
	var s := _b.structures[0]
	check_eq([p.stage, p.hp, p.ready_gmin], [1, BuildSystem.WET_HP, 820.0], "wet for 720 minutes")
	check_eq(Support._gives(s, _b.support[s], p.key), 0.0, "holds nothing yet")
	var draw: Dictionary = _b._shown[s].draw
	check(draw.has(&"poured_wet") and not draw.has(&"poured"), "drawn as wet")
	var done := [0]
	_b.cured.connect(func(_p: Structure.Piece, _at: Transform3D) -> void: done[0] += 1)
	_b.cure(819.0)
	check_eq([p.stage, done[0]], [1, 0], "a minute too early")
	var saved: Array = s.to_save()
	_b.cure(820.0)
	check_eq([p.stage, p.hp, done[0]], [2, 800.0, 1], "cured")
	check(Support._gives(s, _b.support[s], p.key) > 0.0, "and holds")
	check(draw.has(&"poured") and not draw.has(&"poured_wet"), "drawn as cured")
	var back := Structure.new()
	back.load_save(
		JSON.parse_string(JSON.stringify(saved)),
		func(id: StringName) -> PieceDef: return _defs.get(String(id))
	)
	var q := back.at(p.key)
	check_eq([q.stage, q.hp, q.ready_gmin], [1, BuildSystem.WET_HP, 820.0], "saved while wet")


func test_a_piece_of_one_stage_is_done_at_once() -> void:
	var p := _put("base", Vector4i(0, 0, 0, T.TILE))
	check(not BuildSystem.is_wet(p) and p.ready_gmin == 0.0)
