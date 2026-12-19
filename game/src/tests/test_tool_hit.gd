extends TestCase
## Tool hit test (10 §2 rule 7): a sphere cast from the eye (the origin,
## looking -Z) for the reach; the first body, the radius, reach, excluded
## bodies and areas.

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
	check_near(float(r.get("distance", -1.0)), 0.75, 0.02, "sphere front meets the face at 0.9")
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
