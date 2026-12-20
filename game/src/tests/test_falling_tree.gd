extends TestCase
## FallingTree (06 §A5.3, §A6): a felled tree tips toward its fall
## direction in about its fall time, lets go of the cut when it touches the
## ground and is frozen at rest, announced once.

const CFG := {
	"fall_delay_s": 0.4,
	"fall_min_s": 2.5,
	"fall_max_s": 4.0,
	"rest_max_s": 6.0,
	"stump_h_m": 0.3,
	"mass_young_kg": 60,
	"mass_mature_kg": 600,
	"mass_old_kg": 1500,
}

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
		check(t.freeze, "frozen at rest")
		var along := t.global_transform.basis.y
		var lying := Vector2(along.x, along.z)
		check(absf(along.y) < 0.35, "lies down (up %.2f)" % along.y)
		var off := absf(rad_to_deg(angle_difference(lying.angle(), yaw)))
		check(off < 25.0, "within 25° of the fall direction (off %.1f°)" % off)
		check(
			t.fall_s >= 2.5 and t.fall_s <= 4.0 and absf(t.hit_s - t.fall_s) < 0.6,
			"fall time %.2f s for target %.2f s" % [t.hit_s, t.fall_s]
		)
		await tree.physics_frame
		check(t.get_parent().get_node_or_null("Hinge") == null, "hinge let go")
		t.free()


## The falling tree's own material copy has the tier fade off; the shared
## tree material keeps it (instanced trees fade as before).
func test_the_falling_tree_is_not_tier_faded() -> void:
	var shared := ShaderMaterial.new()
	shared.shader = load("res://shaders/foliage.gdshader")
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
