extends TestCase
## Animals (14 §8): when they are about, where they appear, how they notice,
## run, are hurt and skinned, and the body built from numbers.

const LOOK := {
	"middle": [0, 0.7],
	"box": [0.3, 0.9, 1.1],
	"back": "#806040",
	"belly": "#c0a080",
	"leg": "#604030",
	"body": [[-0.5, 0.7, 0.05, 0.05], [0.0, 0.7, 0.15, 0.17], [0.4, 0.7, 0.05, 0.05]],
	"neck":
	[[0.3, 0.75, 0.1, 0.1], [0.4, 0.9, 0.06, 0.08], [0.5, 1.0, 0.05, 0.06], [0.7, 1.0, 0.03, 0.03]],
	"skull": 2,
	"front":
	{"x": 0.08, "joint": 1, "rings": [[0.3, 0.7, 0.08], [0.3, 0.35, 0.03], [0.3, 0.0, 0.02]]},
	"hind":
	{"x": 0.08, "joint": 1, "rings": [[-0.4, 0.7, 0.1], [-0.45, 0.35, 0.03], [-0.4, 0.0, 0.02]]},
	"ears": {"at": [0.5, 1.05, 0.04], "way": [0, 1, 0.5], "length_m": 0.1, "width_m": 0.03},
	"eyes": {"at": [0.6, 1.02, 0.04], "radius_m": 0.01},
	"tail":
	{"at": [-0.5, 0.7], "way": [-1, -1], "length_m": 0.1, "radius_m": 0.02, "colour": "#ffffff"},
	"gait":
	{
		"full_ms": 4.0,
		"stride_m": 1.0,
		"run_stride_m": 3.0,
		"walk_deg": 24.0,
		"run_deg": 45.0,
		"walk_bend_deg": 40.0,
		"run_bend_deg": 70.0,
		"bounce_m": 0.1,
		"pitch_deg": 6.0,
		"graze_neck_deg": 100.0,
		"graze_head_deg": 20.0
	}
}

var _made: Array[Node] = []


func after_each() -> void:
	for n: Variant in _made:
		if is_instance_valid(n):
			(n as Node).free()
	_made.clear()


func _def() -> AnimalDef:
	var d := AnimalDef.new()
	d.id = &"doe"
	d.hp = 40
	d.walk_ms = 1.0
	d.flee_ms = 10.0
	d.sense_m = 30.0
	d.max_active_desktop = 3
	d.active_hours.assign([Vector2i(4, 10), Vector2i(21, 3)])
	return d


func _animal() -> Animal:
	var a := Animal.new()
	a.setup(_def(), LOOK, 7)
	tree.root.add_child(a)
	_made.append(a)
	return a


func test_hours_wrap_past_midnight() -> void:
	var d := _def()
	for h: float in [5.0, 9.9, 22.0, 1.0]:
		check(Animals.is_about(d, h), "about at %s" % h)
	for h: float in [10.0, 15.0, 3.0]:
		check(not Animals.is_about(d, h), "away at %s" % h)


func test_the_body_stands_on_its_feet() -> void:
	var b := AnimalBody.new()
	b.setup(LOOK)
	tree.root.add_child(b)
	_made.append(b)
	var m := b.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var box := m.mesh.get_aabb()
	check(absf(box.position.y) < 0.05, "feet at the ground: %s" % box.position.y)
	check(box.position.z < -0.69 and box.end.z > 0.49, "it faces -Z: %s" % box)
	check_eq(m.mesh.get_surface_count(), 1, "one draw")


func test_its_skin_faces_outward() -> void:
	var loft := AnimalBody.Loft.new()
	var way: Array[Vector3] = [Vector3(0, 1, 1), Vector3(0, 1, 0), Vector3(0, 0, 0)]
	var wide: Array[Vector2] = [Vector2(0.1, 0.1), Vector2(0.1, 0.1), Vector2(0.1, 0.1)]
	var held := [{0: 1.0}, {0: 1.0}, {0: 1.0}]
	loft.tube(way, wide, held, 8, func(_up: float, _t: float) -> Color: return Color.WHITE)
	var a := loft.st.commit_to_arrays()
	var at: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var index: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var wrong := 0
	for i in range(0, index.size(), 3):
		var p := at[index[i]]
		var middle := (p + at[index[i + 1]] + at[index[i + 2]]) / 3.0
		# clockwise triangles face the viewer
		var face := (at[index[i + 2]] - p).cross(at[index[i + 1]] - p)
		var near := way[0]
		for c: Vector3 in [
			way[0], way[1], way[2], (way[0] + way[1]) * 0.5, (way[1] + way[2]) * 0.5
		]:
			near = c if middle.distance_to(c) < middle.distance_to(near) else near
		if middle.distance_to(near) > 0.02:
			wrong += int(face.dot(middle - near) < 0.0)
	check_eq(wrong, 0, "triangles inside out of %d" % (index.size() / 3))


func test_feet_keep_pace_with_the_ground() -> void:
	var b := AnimalBody.new()
	b.setup(LOOK)
	tree.root.add_child(b)
	_made.append(b)
	for i in 60:
		b.move(1.0 / 60.0, 1.0, 5.0)
	check(absf(b._phase - 1.0) < 0.02 or b._phase < 0.02, "a metre is one stride: %s" % b._phase)


func test_the_wind_carries_the_smell() -> void:
	var d := _def()
	var cfg := {"range_mult": 2.0, "cone_deg": 30.0, "from_ms": 1.0}
	var south := Vector3(0, 0, 3)
	check_eq(Animals.scent_m(d, Vector3(0, 0, 40), south, cfg), 60.0, "downwind")
	check_eq(Animals.scent_m(d, Vector3(10, 5, 40), south, cfg), 60.0, "nearly downwind, uphill")
	check_eq(Animals.scent_m(d, Vector3(0, 0, -40), south, cfg), 0.0, "upwind")
	check_eq(Animals.scent_m(d, Vector3(40, 0, 0), south, cfg), 0.0, "aside")
	check_eq(Animals.scent_m(d, Vector3(0, 0, 40), south * 0.2, cfg), 0.0, "still air")


func test_a_quiet_player_is_smelled_downwind_only() -> void:
	for z: float in [20.0, -20.0]:
		var herd := Animals.new()
		_made.append(herd)
		tree.root.add_child(herd)
		var scent := {"range_mult": 1.6, "cone_deg": 35.0, "from_ms": 0.8}
		herd._cfg = {"gone_m": 100.0, "tries_s": 10.0, "kinds": {}, "scent": scent}
		herd.wind_at = func(_pos: Vector3) -> Vector3: return Vector3(0, 0, 4)
		var a := herd.add(_def(), LOOK, Vector3(0, 0, z))
		herd.step(0.1, Vector3.ZERO, Vector3.FORWARD, 0.5)
		if z > 0.0:
			check_eq(a.state, Animal.State.FLEE, "it smelled the player")
		else:
			check_eq(a.state, Animal.State.GRAZE, "against the wind it did not")


func test_a_near_noise_scares_a_far_one_alerts() -> void:
	var a := _animal()
	a.notice(Vector3(0, 0, 25), 0.2)
	check_eq(a.state, Animal.State.ALERT, "it looks up")
	a.notice(Vector3(0, 0, 5), 0.8)
	check_eq(a.state, Animal.State.FLEE, "it runs")


func test_a_call_is_heard_only_so_far() -> void:
	var all := Animals.new()
	tree.root.add_child(all)
	_made.append(all)
	var near := all.add(_def(), LOOK, Vector3(0, 0, 20))
	var far := all.add(_def(), LOOK, Vector3(0, 0, 60))
	all.frighten(Vector3.ZERO, 40.0)
	check_eq(near.state, Animal.State.FLEE, "the near one runs")
	check(far.state != Animal.State.FLEE, "the far one does not")


func test_it_runs_away_and_tells_its_group() -> void:
	var a := _animal()
	var b := _animal()
	a.alarmed.connect(b.scare)
	b.alarmed.connect(a.scare)
	a.scare(Vector3(0, 0, 5))
	check_eq(b.state, Animal.State.FLEE, "both run")
	for i in 60:
		await tree.physics_frame
	check(a.global_position.distance_to(Vector3(0, 0, 5)) > 8.0, "away: %s" % a.global_position)


## Runs a frightened animal for two seconds on the ground `height`.
func _run_on(height: Callable, depth := Callable()) -> Animal:
	var a := _animal()
	a.ground_at = height
	if depth.is_valid():
		a.depth_at = depth
	a.scare(Vector3(0, 0, 5))
	a._way = 0.0
	a._yaw = 0.0
	a.set_physics_process(false)
	await tree.physics_frame
	for i in 120:
		a._physics_process(1.0 / 60.0)
	return a


func test_it_is_slower_uphill_and_leans_with_the_slope() -> void:
	check_eq(Animal.climb_share(-0.5), 1.0, "downhill at full speed")
	check_near(Animal.climb_share(Animal.STEEP_UP), Animal.CLIMB_SPEED, 1e-4, "steep")
	# the ground rises towards -Z, where it runs
	var up := await _run_on(func(_x: float, z: float) -> float: return -z * 0.4)
	var flat := await _run_on(func(_x: float, _z: float) -> float: return 0.0)
	check(up.global_position.length() < flat.global_position.length() - 1.0, "slower")
	check(up.global_basis.z.y < -0.2, "its head is up: %s" % up.global_basis.z)
	check_near(up.global_position.y, -up.global_position.z * 0.4, 0.05, "on the ground")


func test_it_goes_round_cliffs_and_water() -> void:
	var cliff := func(_x: float, z: float) -> float: return maxf(-z - 6.0, 0.0) * 3.0
	var a := await _run_on(cliff)
	check(a.global_position.z > -7.0, "not up the cliff: %s" % a.global_position)
	check(absf(a.global_position.x) > 2.0, "but along it: %s" % a.global_position)
	var flat := func(_x: float, _z: float) -> float: return 0.0
	var lake := func(at: Vector3) -> float: return 1.0 if at.z < -6.0 else 0.0
	var b := await _run_on(flat, lake)
	check(b.global_position.z > -7.0, "not into the lake: %s" % b.global_position)


func test_hurt_ones_are_slower_and_dead_ones_are_skinned() -> void:
	var a := _animal()
	a.hurt(20.0, Vector3(0, 0, 5))
	check(a.goal_speed() < 9.0 and a.goal_speed() > 4.0, "half: %s" % a.goal_speed())
	check(not a.interactable.enabled, "nothing to take yet")
	a.take_impact(30.0, null)
	check_eq(a.state, Animal.State.DEAD, "dead")
	check(a.interactable.enabled, "a carcass")
	var got := [0]
	a.skinned.connect(func() -> void: got[0] += 1)
	a.gather()
	a.gather()
	check_eq(got[0], 1, "once")


func test_blades_hurt_and_empty_hands_do_not() -> void:
	var use := ToolUse.new()
	check(use.setup(ContentDB.tuning("gathering")), ", ".join(use.errors))
	check_eq(use.power(null, ToolUse.HUNT, 0), 0.0, "hands")
	var spear := ItemDef.new()
	spear.tool = ItemDef.Tool.new()
	spear.tool.power = 12.0
	check_eq(use.power(spear, ToolUse.HUNT, 0), 12.0, "a tool with its power")
