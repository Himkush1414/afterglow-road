extends TestCase
## Water API (05 §7): surface, depth and kind for the sea, lakes, rivers and
## streams of water.json, on the active and the sample world.

const JOIN_M := 20.0

var _world: WorldData
var _water: Water


func before_each() -> void:
	_world = WorldData.new()
	_water = Water.new()


func after_each() -> void:
	_water.free()
	_world.free()


func _load(dir: String) -> bool:
	if not check(_world.load_dir(dir), "load %s: %s" % [dir, ", ".join(_world.errors)]):
		return false
	return check(_water.setup(_world), "water %s: %s" % [dir, ", ".join(_water.errors)])


func _at(map_x: float, map_z: float) -> Vector3:
	return _world.map_to_world(Vector3(map_x, 0.0, map_z))


func test_every_river_point_reports_its_level() -> void:
	for dir: String in [WorldData.default_dir(), ContentDB.SAMPLE_ROOT + "/world"]:
		if not _load(dir):
			continue
		check(not _water.rivers().is_empty(), "%s has rivers" % dir)
		for r: Dictionary in _water.rivers():
			var centre: PackedVector2Array = r.centre
			var level: PackedFloat32Array = r.level
			var worst := 0.0
			var wet := 0
			for i in centre.size():
				var p := _at(centre[i].x, centre[i].y)
				if level[i] <= _world.height_at(p.x, p.z):
					continue
				wet += 1
				p.y = level[i]  # one under a stream that is held up is not in it
				var kind: StringName = Water.LAKE if _in_a_lake(centre[i], level[i]) else r.kind
				check_eq(_water.kind_at(p), kind, "%s point %d" % [r.id, i])
				worst = maxf(worst, absf(_water.surface_y(p) - level[i]))
			check(wet > centre.size() / 2, "%s: %d of %d wet" % [r.id, wet, centre.size()])
			check(worst <= 0.01, "%s: level differs by %.4f m" % [r.id, worst])


## Is this river point the still water of a lake: inside it, at its level?
func _in_a_lake(at: Vector2, level: float) -> bool:
	for lake: Dictionary in _water.lakes():
		if absf(level - float(lake.level)) <= Water.SAME_LEVEL_M:
			if Geometry2D.is_point_in_polygon(at, lake.polygon):
				return true
	return false


func test_lakes_report_their_level_inside_and_nothing_outside() -> void:
	for dir: String in [WorldData.default_dir(), ContentDB.SAMPLE_ROOT + "/world"]:
		if not _load(dir):
			continue
		for lake: Dictionary in _water.lakes():
			var c := _inside(lake.polygon)
			var p := _wet_near(_at(c.x, c.y), float(lake.level))
			check_eq(_water.kind_at(p), Water.LAKE, "%s middle" % lake.id)
			check_near(_water.surface_y(p), lake.level, 1e-4, "%s level" % lake.id)
			check_near(_water.depth_at(p), lake.level - _world.height_at(p.x, p.z), 1e-4)


## The middle of the largest triangle of `poly`: always inside, however crooked
## the shore is (the mean of its corners may lie on a headland).
func _inside(poly: PackedVector2Array) -> Vector2:
	var best := Vector2.ZERO
	var most := 0.0
	var tris := Geometry2D.triangulate_polygon(poly)
	for i in range(0, tris.size(), 3):
		var a := poly[tris[i]]
		var b := poly[tris[i + 1]]
		var c := poly[tris[i + 2]]
		var area := absf((b - a).cross(c - a))
		if area > most:
			most = area
			best = (a + b + c) / 3.0
	return best


## The point nearest to `p` whose ground is below `level`: the middle of a lake
## may be an island or a bed of a flooded field.
func _wet_near(p: Vector3, level: float) -> Vector3:
	for ring in 20:
		for k in 12:
			var at := p + Vector3(ring * 2.0, 0.0, 0.0).rotated(Vector3.UP, TAU * k / 12.0)
			if _world.height_at(at.x, at.z) < level - 0.05:
				return at
	return p


func test_the_sea_covers_ground_below_sea_level() -> void:
	if not _load(WorldData.default_dir()):
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	var seen := 0
	var low := 0
	for k in 4000:
		var p := _at(rng.randf() * _world.size_m, rng.randf() * _world.size_m)
		var bed := _world.height_at(p.x, p.z)
		var kind := _water.kind_at(p)
		low += 1 if bed < _water.sea_level else 0
		if bed < _water.sea_level and kind == Water.SEA:
			seen += 1
			check_eq(_water.surface_y(p), _water.sea_level)
		elif kind == Water.SEA:
			fail("sea over ground at %.2f m" % bed)
	check(seen > 0 or low == 0, "ground below the sea level has sea")


func test_surface_is_above_the_ground_or_absent() -> void:
	for dir: String in [WorldData.default_dir(), ContentDB.SAMPLE_ROOT + "/world"]:
		if not _load(dir):
			continue
		var rng := RandomNumberGenerator.new()
		rng.seed = 10
		var wrong := 0
		for k in 3000:
			var p := _at(rng.randf() * _world.size_m, rng.randf() * _world.size_m)
			var s := _water.surface_y(p)
			var bed := _world.height_at(p.x, p.z)
			if s == -INF:
				wrong += 1 if (_water.depth_at(p) != 0.0 or _water.kind_at(p) != &"") else 0
			else:
				wrong += 1 if (s <= bed or absf(_water.depth_at(p) - (s - bed)) > 1e-4) else 0
		check_eq(wrong, 0, "%s: inconsistent answers" % dir)


## The water counts as far as it is seen: over the banks, not beyond them.
func test_a_stream_reaches_over_its_banks_and_ends_there() -> void:
	if not _load(ContentDB.SAMPLE_ROOT + "/world"):
		return
	var r: Dictionary = _water.rivers()[0]
	var centre: PackedVector2Array = r.centre
	var width: PackedFloat32Array = r.width
	# the deepest centre point, so a bank that rises sideways stays under water
	var i := 0
	for k in centre.size() - 1:
		if (
			_water.depth_at(_at(centre[k].x, centre[k].y))
			> _water.depth_at(_at(centre[i].x, centre[i].y))
		):
			i = k
	var c := centre[i]
	var along := (centre[i + 1] - c).normalized()
	var side := Vector2(-along.y, along.x)
	var half := width[i] * 0.5
	check_eq(_water.kind_at(_at(c.x + side.x * half * 0.5, c.y + side.y * half * 0.5)), r.kind)
	var bank := float(ContentDB.tuning("water").get("bank_m", 0.0))
	check(bank > 0.0, "the banks are part of the tuning")
	var level: float = r.level[i]
	for s: float in [-1.0, 1.0]:
		var over := c + side * s * (half + bank * 0.5)
		var ground := _world.height_at(_at(over.x, over.y).x, _at(over.x, over.y).z)
		check_eq(_water.kind_at(_at(over.x, over.y)) == r.kind, ground < level, "on the bank")
		var beyond := c + side * s * (half + bank * 1.5)
		check(_water.kind_at(_at(beyond.x, beyond.y)) != r.kind, "beyond the banks")


func test_a_changed_water_file_is_refused() -> void:
	if not check(_world.load_dir(ContentDB.SAMPLE_ROOT + "/world"), "load"):
		return
	var dir := "user://water_test_copy"
	DirAccess.make_dir_recursive_absolute(dir)
	for f: String in ["meta.json", "height.bin", "biome.bin", "water.json"]:
		DirAccess.copy_absolute(ContentDB.SAMPLE_ROOT + "/world/" + f, dir + "/" + f)
	var out := FileAccess.open(dir + "/water.json", FileAccess.READ_WRITE)
	out.seek(2)
	out.store_8(0x20)
	out.close()
	check(_world.load_dir(dir), "load the copy")
	check(not _water.setup(_world), "a changed water file is refused")
	check(_water.errors.size() == 1 and "water.json" in _water.errors[0], "error names it")
	for f: String in ["meta.json", "height.bin", "biome.bin", "water.json"]:
		DirAccess.remove_absolute(dir + "/" + f)
	DirAccess.remove_absolute(dir)


func test_the_game_sets_up_its_water() -> void:
	check_eq(await App.start_game("slot_1", true), OK)
	await tree.process_frame
	var game := Game.current
	if check(game != null, "game scene running"):
		check(not game.water.rivers().is_empty(), "water loaded in the game")


func _at_a_crest(p: Vector3) -> bool:
	var bank := float(ContentDB.tuning("water").get("bank_m", 0.0))
	for f: Dictionary in _water.falls:
		var at: Vector3 = f.at
		# its banks are drawn beyond its water
		if Vector2(p.x - at.x, p.z - at.z).length() < float(f.width_m) + bank:
			return true
	return false


## Where a stream begins or ends it may lie over the one it joins.
func _at_a_join(p: Vector3) -> bool:
	var m := _world.world_to_map(p)
	for r in _water.rivers():
		var line: PackedVector2Array = r.centre
		for end: Vector2 in [line[0], line[-1]]:
			if Vector2(m.x, m.z).distance_to(end) < JOIN_M:
				return true
	return false


func test_build_makes_sea_lake_and_river_surfaces() -> void:
	for dir: String in [WorldData.default_dir(), ContentDB.SAMPLE_ROOT + "/world"]:
		if not _load(dir):
			continue
		var t0 := Time.get_ticks_msec()
		_water.build(ImageTexture.new())
		print("       %s: surfaces built in %d ms" % [dir, Time.get_ticks_msec() - t0])
		check_eq(_water.sea.get_child_count(), 2, "sea grid and far ring")
		check_eq(_water.lake_meshes.size(), _water.lakes().size(), "one mesh per lake")
		check(_water.river_meshes.size() >= _water.rivers().size(), "river pieces")
		var cfg := ContentDB.tuning("water")
		var bank := float(cfg.get("bank_m", 0.0))
		var off_level := 0
		var off_ribbon := 0
		var bad_speed := 0
		var points := 0
		for node in _water.river_meshes:
			var arr := node.mesh.surface_get_arrays(0)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var uv2: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2]
			var uv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
			var seen := {}
			for k in verts.size():
				# the grid at a mouth has points inside the ribbon and many on its edge
				if absf(absf(uv[k].x) - uv2[k].y) > 1e-3 or seen.has(verts[k].snappedf(2.0)):
					continue
				seen[verts[k].snappedf(2.0)] = true
				if _at_a_crest(verts[k]) or _at_a_join(verts[k]):
					continue  # no banks there, or those of another stream
				points += 1
				# a vertex on the edge of the drawn bank, moved to the ribbon's edge: just
				# inside it the water is at that level
				var share := (uv2[k].y - bank) / uv2[k].y
				var v := _ribbon_centre(verts[k]).lerp(verts[k], share)
				v.y = verts[k].y
				check(uv2[k].y > bank, "half the drawn width")
				var inward := _water.surface_y(v.lerp(_ribbon_centre(v), 0.05))
				# on a bend in a rapid the edge belongs to the next stretch already
				var allowed := maxf(0.05, 0.35 * _fall_at(v))
				if inward != -INF and absf(inward - v.y) > allowed:
					off_level += 1
					print(
						"       off level at %s: %.2f, %.2f" % [_world.world_to_map(v), inward, v.y]
					)
				if _water.kind_at(v.lerp(_ribbon_centre(v), 0.05)) == &"":
					off_ribbon += 1 if inward != -INF else 0
				var sp := uv2[k].x
				if sp < cfg.flow_min_mps - 1e-4 or sp > cfg.flow_max_mps + 1e-4:
					bad_speed += 1
		check(points > 0, "ribbon vertices")
		check_eq(off_level, 0, "%s: ribbon edges off the river level" % dir)
		check_eq(bad_speed, 0, "%s: flow speed outside the range" % dir)
		var lake: MeshInstance3D = (
			_water.lake_meshes[0] if not _water.lake_meshes.is_empty() else null
		)
		if lake != null:
			check_near(lake.get_aabb().position.y, _water.lakes()[0].level, 1e-3, "lake mesh level")


func test_a_river_fades_out_inside_the_lake_it_meets() -> void:
	var lake := PackedVector2Array(
		[Vector2(0, 0), Vector2(200, 0), Vector2(200, 200), Vector2(0, 200)]
	)
	var end := Vector2(100, 100)
	check_eq(Water.mouth_share(Vector2(-5, 100), end, lake), 1.0, "all of it before the shore")
	check_near(Water.mouth_share(Vector2(0.01, 100), end, lake), 1.0, 1e-3, "no step at the shore")
	check_eq(Water.mouth_share(end, end, lake), 0.0, "nothing at its end")
	check_eq(Water.mouth_share(Vector2(6, 100), Vector2(6, 100), lake), 0.0, "a short end too")
	check_eq(Water.mouth_share(end, end, PackedVector2Array()), 1.0, "no lake there")
	for dir: String in [WorldData.default_dir(), ContentDB.SAMPLE_ROOT + "/world"]:
		if not _load(dir):
			continue
		_water.build(ImageTexture.new())
		var twice := 0
		var inside := 0
		for node in _water.river_meshes:
			var arr := node.mesh.surface_get_arrays(0)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var colours: PackedColorArray = arr[Mesh.ARRAY_COLOR]
			for k in verts.size():
				var m := _world.world_to_map(verts[k])
				var at := Vector2(m.x, m.z)
				if not _in_a_lake(at, verts[k].y):
					continue
				inside += 1
				for l: Dictionary in _water.lakes():
					if (
						Geometry2D.is_point_in_polygon(at, l.polygon)
						and Water._shore_distance(at, l.polygon) > Water.MOUTH_M + 0.5
					):
						twice += int(colours[k].a > 0.01)
		if dir == WorldData.default_dir():
			check(inside > 0, "%s: some river runs into a lake" % dir)
		check_eq(twice, 0, "%s: river drawn on top of a lake" % dir)


func test_the_sea_follows_the_camera_in_quad_steps() -> void:
	if not _load(WorldData.default_dir()):
		return
	_water.build(ImageTexture.new())
	_water.follow(Vector3(1003.0, 50.0, -2005.0))
	var step := Water.SEA_GRID_M / Water.SEA_GRID_QUADS
	check_eq(
		_water.sea.position,
		Vector3(snappedf(1003.0, step), _water.sea_level, snappedf(-2005.0, step))
	)


## The nearest river centre point to `v` (engine), at v's height.
func _ribbon_centre(v: Vector3) -> Vector3:
	var best := INF
	var out := v
	var m := _world.world_to_map(v)
	for r: Dictionary in _water.rivers():
		var c: PackedVector2Array = r.centre
		for p in c:
			var d := Vector2(m.x, m.z).distance_squared_to(p)
			if d < best:
				best = d
				out = _world.map_to_world(Vector3(p.x, v.y, p.y))
	return Vector3(out.x, v.y, out.z)


## How much the river falls from one of its points to the next, at `v`.
func _fall_at(v: Vector3) -> float:
	var best := INF
	var fall := 0.0
	var m := _world.world_to_map(v)
	for r: Dictionary in _water.rivers():
		var c: PackedVector2Array = r.centre
		for i in c.size() - 1:
			var d := Vector2(m.x, m.z).distance_squared_to((c[i] + c[i + 1]) * 0.5)
			if d < best:
				best = d
				fall = r.level[i] - r.level[i + 1]
	return fall


func test_look_numbers_reach_the_shader() -> void:
	var water := Water.new()
	var world := WorldData.new()
	check(world.load_dir(ContentDB.SAMPLE_ROOT + "/world"))
	check(water.setup(world), str(water.errors))
	var cfg := {"absorption": [0.7, 0.4, 0.6], "bank_mirror": [0.4, 0.1], "flow_period_s": 5.0}
	var river := water._material(null, cfg, true)
	var lake := water._material(null, cfg, false)
	var lost: Vector3 = river.get_shader_parameter("absorption")
	check(lost.is_equal_approx(Vector3(0.7, 0.4, 0.6)), "absorption %s" % lost)
	check_near(river.get_shader_parameter("bank_mirror"), 0.4, 1e-6, "river between banks")
	check_near(lake.get_shader_parameter("bank_mirror"), 0.1, 1e-6, "open lake")
	check_near(river.get_shader_parameter("flow_period_s"), 5.0, 1e-6)
	water.free()


func test_waves_need_room() -> void:
	var pond := PackedVector2Array(
		[Vector2(0, 0), Vector2(150, 0), Vector2(150, 900), Vector2(0, 900)]
	)
	check_near(Water.wave_share(pond), 150.0 / Water.FULL_WAVES_M, 1e-6, "by its narrow side")
	var scale := Transform2D(0.0, Vector2(100, 100), 0.0, Vector2.ZERO)
	check_eq(Water.wave_share(scale * pond), 1.0, "a wide one has the sea's waves")


func test_the_desktop_path_follows_the_preset() -> void:
	var saved := Quality.current
	Quality.current = {"water_refraction": false}
	check(not Water.uses_desktop_path(), "refraction off in the preset: phone path")
	Quality.current = {"water_refraction": true}
	var mobile := RenderingServer.get_current_rendering_method() == "mobile"
	check_eq(Water.uses_desktop_path(), not mobile, "refraction on: desktop path unless Mobile")
	Quality.current = saved


func test_a_wide_lake_mirrors_its_banks_only_low_down() -> void:
	var small := PackedVector2Array(
		[Vector2(0, 0), Vector2(60, 0), Vector2(60, 90), Vector2(0, 90)]
	)
	var wide := PackedVector2Array([Vector2(0, 0), Vector2(1000, 0), Vector2(900, 800)])
	check_near(Water.bank_rise(small), Water.BANK_TREES_M / 30.0, 1e-5)
	check_near(Water.bank_rise(wide), Water.BANK_TREES_M / 400.0, 1e-5)
	var puddle := PackedVector2Array([Vector2(5, 5), Vector2(7, 5), Vector2(6, 8)])
	check_eq(Water.bank_rise(puddle), 1.0, "never more than straight up")
