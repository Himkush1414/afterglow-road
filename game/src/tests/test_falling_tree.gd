extends TestCase
## FallingTree (06 §A5.3): a felled tree tips toward its fall direction in
## about its fall time, without turning about its own axis, and lies still on
## what is under it, announced once.

const CFG := {
	"fall_delay_s": 0.4,
	"fall_min_s": 2.5,
	"fall_max_s": 4.0,
	"stump_h_m": 0.3,
}
const FOLIAGE := "res://shaders/foliage.gdshader"

var _ground: StaticBody3D
var _landed: Array = []
var _hits: Array = []


func before_each() -> void:
	_ground = StaticBody3D.new()
	_ground.collision_layer = 1
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	_ground.add_child(shape)
	tree.root.add_child(_ground)
	_landed.clear()
	_hits.clear()


func after_each() -> void:
	_ground.free()


func _def() -> TreeDef:
	var defs: Array = (
		JSON
		. parse_string(FileAccess.get_file_as_string(ContentDB.SAMPLE_ROOT + "/data/trees.json"))
		. trees
	)
	return TreeDef.from_dict(defs[0])


func _fell(fall_yaw: float) -> FallingTree:
	var t := FallingTree.new()
	t.setup(7, _def(), Vector3(3.0, 0.0, -2.0), 0.5, 1.0, fall_yaw, null, CFG)
	t.landed.connect(func(id: int, x: Transform3D) -> void: _landed.append([id, x]))
	t.hit_ground.connect(func(id: int, at: Vector3) -> void: _hits.append([id, at]))
	tree.root.add_child(t)
	for _i in 60 * 10:
		await tree.physics_frame
		if t.is_landed:
			break
	return t


func test_missing_keys_are_reported() -> void:
	check_eq(FallingTree.missing(CFG).size(), 0, "full tuning")
	var less := CFG.duplicate()
	less.erase("stump_h_m")
	check_eq(FallingTree.missing(less), PackedStringArray(["felling: missing stump_h_m"]))


func test_the_spin_matches_the_rod_fall_time() -> void:
	for l: float in [8.0, 20.0, 30.0]:
		for s: float in [2.5, 4.0]:
			var w := FallingTree.spin_for(s, l)
			check(absf(FallingTree._rod_fall_s(w, l) - s) < 0.01, "rod %s m in %s s" % [l, s])


func test_a_tree_falls_toward_its_direction_and_lands_once() -> void:
	for yaw: float in [0.0, 2.2, -1.3]:
		_landed.clear()
		_hits.clear()
		var t := await _fell(yaw)
		check(t.is_landed, "landed (yaw %s)" % yaw)
		check_eq(_landed.size(), 1, "announced once")
		check_eq(_hits.size(), 1, "hit the ground once")
		var along := t.global_transform.basis.y
		var lying := Vector2(along.x, along.z)
		check_near(along.y, 0.0, 0.01, "lies flat")
		var side := Vector3.UP.cross(Vector3(cos(yaw), 0.0, sin(yaw)))
		check_near((t.basis * side).dot(side), 1.0, 1e-3, "not turned about its axis")
		var off := absf(rad_to_deg(angle_difference(lying.angle(), yaw)))
		check(off < 0.1, "along the fall direction (off %.1f°)" % off)
		check(
			t.fall_s >= 2.5 and t.fall_s <= 4.0 and absf(t.hit_s - t.fall_s) < 0.6,
			"fall time %.2f s for target %.2f s" % [t.hit_s, t.fall_s]
		)
		t.free()


## A box on the ground across the fall line, its near side `at` m from the cut.
func _block(at: float, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 2
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	body.position = Vector3(3.0 + at + size.x / 2.0, size.y / 2.0, -2.0)
	tree.root.add_child(body)
	return body


func test_it_lies_across_a_bump_and_leans_on_a_wall() -> void:
	var length := _def().height_m - float(CFG.stump_h_m)
	var bump := _block(length * 0.7, Vector3(1.0, 1.0, 4.0))
	var t := await _fell(0.0)
	var top := t.global_transform * (Vector3.UP * length)
	check(top.y > 1.0 and top.y < 3.0, "the top is held up by the bump (%.2f m)" % top.y)
	check(t.global_position.y < 0.3, "the cut end is on the ground")
	t.free()
	bump.free()
	var wall := _block(2.0, Vector3(1.0, 3.0, 4.0))
	t = await _fell(0.0)
	check(t.global_position.y < 0.3, "against a wall the end stays down")
	check(t.global_transform.basis.y.y > 0.6, "and the trunk leans on it")
	t.free()
	wall.free()


func test_the_line_a_trunk_rests_on() -> void:
	var slope := PackedVector2Array([Vector2(0, 5), Vector2(5, 4), Vector2(10, 3)])
	var line := FallingTree.rest_line(slope, 4.5)
	check_near(line.x, 5.0, 1e-4, "on a slope: the end on the ground")
	check_near(line.y, -0.2, 1e-4, "along the slope")
	var ridge := PackedVector2Array([Vector2(0, 0), Vector2(4, 0.5), Vector2(10, 0)])
	line = FallingTree.rest_line(ridge, 4.5)
	check(line.x > 0.5 and line.y < 0.0, "over a ridge short of its middle it tips on")
	var wall := PackedVector2Array([Vector2(0, 0), Vector2(2, 3), Vector2(10, 0)])
	check_eq(FallingTree.rest_line(wall, 4.5), Vector2(0, 1.5), "leans on a wall")


## A trunk mesh of square rings that leans and bends `bend` m toward +X over
## `top` m; above it one branch up to 8 m.
func _bent_mesh(top: float, bend: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in 9:
		var u := k / 8.0
		var c := Vector3(bend * (0.6 * u + 0.4 * u * u), top * u, 0.0)
		for corner: Vector3 in [Vector3(0.2, 0, 0.2), Vector3(-0.2, 0, 0.2), Vector3(0, 0, -0.2)]:
			st.set_color(Color(0, 0, 0))
			st.add_vertex(c + corner)
	for p: Vector3 in [Vector3(0, top, 0), Vector3(-3, 8, 0), Vector3(-3, 7.9, 0)]:
		st.set_color(Color(0, 0, 0.5))
		st.add_vertex(p)
	return st.commit()


## Whatever way a bent trunk falls, all of it lies on the ground: none of it
## under the surface, and its ends not in the air.
func test_a_bent_trunk_lies_on_the_ground() -> void:
	var mesh := _bent_mesh(6.0, 1.0)
	for yaw: float in [0.0, 1.6, 3.1, -1.6]:
		var t := FallingTree.new()
		t.setup(7, _def(), Vector3.ZERO, 0.0, 1.0, yaw, mesh, CFG)
		check_near(t.trunk_m, 5.8, 0.1, "the trunk ends below the crown")
		var box := t.get_child(0) as CollisionShape3D
		check_near((box.shape as CapsuleShape3D).height, t.trunk_m, 0.01, "so does its collider")
		tree.root.add_child(t)
		await tree.physics_frame
		t.settle()
		var look := t.get_node("Look") as MeshInstance3D
		var low := INF
		var high := -INF
		var off := 0.0
		for p in FallingTree.trunk_points(mesh, Transform3D(Basis.IDENTITY, Vector3.DOWN * 0.3)):
			var q := look.global_transform * (p + Vector3.UP * 0.3)
			low = minf(low, q.y)
			high = maxf(high, q.y)
			var a := t.to_local(q)
			off = maxf(off, Vector2(a.x, a.z).length())
		check(low > -0.15, "yaw %s: lowest point at %.2f m" % [yaw, low])
		check(low < 0.1, "yaw %s: it touches the ground (%.2f m)" % [yaw, low])
		check(high < 1.0, "yaw %s: nothing stands up (%.2f m)" % [yaw, high])
		check(off < 0.6, "yaw %s: along its collider (%.2f m)" % [yaw, off])
		t.free()


func test_the_wind_no_longer_leans_a_lying_tree() -> void:
	var shared := ShaderMaterial.new()
	shared.shader = load(FOLIAGE)
	shared.set_shader_parameter("flex", 0.4)
	var mesh := BoxMesh.new()
	mesh.surface_set_material(0, shared)
	var t := FallingTree.new()
	t.setup(3, _def(), Vector3.ZERO, 0.0, 1.0, 0.0, mesh, CFG)
	tree.root.add_child(t)
	var own := (t.get_node("Look") as MeshInstance3D).material_override as ShaderMaterial
	check_near(float(own.get_shader_parameter("flex")), 0.4, 1e-5, "while it stands")
	t.settle()
	check_near(float(own.get_shader_parameter("flex")), 0.0, 1e-5, "not when it lies")
	check_near(float(shared.get_shader_parameter("flex")), 0.4, 1e-5, "other trees as before")
	t.free()


## The falling tree's own material copy has the tier fade off; the shared
## tree material keeps it (instanced trees fade as before).
func test_the_falling_tree_is_not_tier_faded() -> void:
	var shared := ShaderMaterial.new()
	shared.shader = load(FOLIAGE)
	shared.set_shader_parameter("tier", 1)
	var mesh := BoxMesh.new()
	mesh.surface_set_material(0, shared)
	var t := FallingTree.new()
	t.setup(3, _def(), Vector3.ZERO, 0.0, 1.0, 0.0, mesh, CFG)
	var look := t.get_node("Look") as MeshInstance3D
	var own := look.material_override as ShaderMaterial
	check(own != null and own != shared, "an own copy")
	if own != null:
		check_eq(own.get_shader_parameter("tier_fade"), false, "fade off")
		check_eq(own.get_shader_parameter("tier"), 1, "the rest kept")
	check(shared.get_shader_parameter("tier_fade") in [null, true], "shared material unchanged")
	check(FallingTree.unfaded(null) == null, "null stays null")
	var plain := StandardMaterial3D.new()
	check(FallingTree.unfaded(plain) == plain, "other materials as they are")
	t.free()
