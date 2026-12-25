extends TestCase
## Tool hit test (10 §2 rule 7): the view line from the eye (the origin,
## looking -Z) for the reach, then a sphere along it; the first body, the
## radius, reach, excluded bodies and areas, and no aimed swing lost.

var _root: Node3D
var _hit: ToolHit


func before_each() -> void:
	_root = Node3D.new()
	tree.root.add_child(_root)
	_hit = ToolHit.new()
	_hit.setup({"reach_m": 2.5, "hit_radius_m": 0.15})


func after_each() -> void:
	_root.free()


func _box(pos: Vector3, size: Vector3, area := false) -> CollisionObject3D:
	var body: CollisionObject3D = Area3D.new() if area else StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	_root.add_child(body)
	body.global_position = pos
	return body


func _cast() -> Dictionary:
	await tree.physics_frame
	await tree.physics_frame
	return _hit.cast(_root.get_world_3d().direct_space_state, Vector3.ZERO, Vector3.FORWARD)


func test_the_first_body_on_the_view() -> void:
	var near := _box(Vector3(0, 0, -1.0), Vector3(0.4, 0.4, 0.2))
	_box(Vector3(0, 0, -2.0), Vector3(0.4, 0.4, 0.2))
	var r := await _cast()
	check_eq(r.get("collider"), near, "the nearer body")
	check_near(float(r.get("distance", -1.0)), 0.9, 0.02, "to the near face")
	check_near((r.get("normal", Vector3.ZERO) as Vector3).z, 1.0, 0.02, "facing the eye")
	check_near((r.get("point", Vector3.ZERO) as Vector3).z, -0.9, 0.02, "contact on the near face")


func test_the_radius_counts() -> void:
	var side := _box(Vector3(0.2, 0, -1.5), Vector3(0.2, 0.2, 0.2))  # 0.1 m off the line
	var r := await _cast()
	check_eq(r.get("collider"), side, "within the radius")
	side.free()
	_box(Vector3(0.4, 0, -1.5), Vector3(0.2, 0.2, 0.2))  # 0.3 m off
	check((await _cast()).is_empty(), "beyond the radius: a miss")


func test_beyond_reach_is_a_miss() -> void:
	_box(Vector3(0, 0, -2.9), Vector3(0.4, 0.4, 0.2))  # near face at 2.8 > 2.5 + 0.15
	check((await _cast()).is_empty(), "too far")


func test_excluded_bodies_and_areas_are_not_hit() -> void:
	var own := _box(Vector3(0, 0, -0.5), Vector3(0.4, 0.4, 0.2))
	_box(Vector3(0, 0, -1.0), Vector3(0.4, 0.4, 0.2), true)
	var far := _box(Vector3(0, 0, -2.0), Vector3(0.4, 0.4, 0.2))
	_hit.exclude = [own.get_rid()]
	var r := await _cast()
	check_eq(r.get("collider"), far, "past the excluded body and the area")


func test_no_swing_aimed_at_a_trunk_is_lost() -> void:
	var trunk := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.14
	capsule.height = 16.0
	shape.shape = capsule
	trunk.add_child(shape)
	_root.add_child(trunk)
	trunk.global_position = Vector3(-2600.0, 68.0, 2760.0)
	await tree.physics_frame
	await tree.physics_frame
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var space := _root.get_world_3d().direct_space_state
	var lost := 0
	var off := 0
	for i in 1000:
		var side := Vector3.RIGHT.rotated(Vector3.UP, rng.randf() * TAU)
		var at := trunk.global_position + Vector3.UP * rng.randf_range(-5.0, 5.0)
		var eye := at + side * rng.randf_range(0.6, 2.0) + Vector3.UP * rng.randf_range(-0.5, 0.5)
		var r := _hit.cast(space, eye, (at - eye).normalized())
		if r.is_empty():
			lost += 1
			continue
		var p: Vector3 = r.point - trunk.global_position
		off += int(absf(Vector2(p.x, p.z).length() - 0.14) > 0.01)
	check_eq(lost, 0, "aimed swings that touched nothing")
	check_eq(off, 0, "contacts off the outer surface")


func test_a_sweep_meets_every_body_once() -> void:
	var left := _box(Vector3(-0.8, 0, -1.5), Vector3(0.5, 0.5, 0.2))
	var ahead := _box(Vector3(0, 0, -1.5), Vector3(0.5, 0.5, 0.2))
	_box(Vector3(2.0, 0, -0.2), Vector3(0.4, 0.4, 0.2))  # beside, outside the arc
	await _cast()
	var space := _root.get_world_3d().direct_space_state
	var met := _hit.sweep(space, Transform3D.IDENTITY, 75.0)
	check_eq(met.size(), 2, "each body once")
	check(met.any(func(r: Dictionary) -> bool: return r.collider == left), "the one on the left")
	check(met.any(func(r: Dictionary) -> bool: return r.collider == ahead), "the one ahead")
