extends TestCase
## Placement ghost (12 §4): T-12-6 — red on a 35° slope and in water, green
## on a table top, the placed item rests at the ghost pose within 1 cm; also
## out of reach, blocked and the rotate step.

const EYE := Vector3(0.0, 1.6, 0.0)

var _root: Node3D
var _place: Placement
var _stone := (
	ItemDef
	. from_dict(
		{
			"id": "stone",
			"name_key": "item.stone",
			"category": "resource",
			"stack": 5,
			"weight_kg": 1.0,
			"material": "stone",
			"hold": "1h",
			"held_pose": "small_1h",
			"world_scene": "",
			"icon": "",
			"tool": null,
			"fuel": null,
			"effect": null,
			"place": null,
		}
	)
)


class Puddle:
	extends RefCounted
	var under_a_bridge := false

	func depth_at(_pos: Vector3) -> float:
		return 0.4

	func surface_y(pos: Vector3) -> float:
		return pos.y + 0.4 if not under_a_bridge else pos.y - 5.0


func before_each() -> void:
	_root = Node3D.new()
	tree.root.add_child(_root)
	_place = Placement.new()
	_root.add_child(_place)
	_place.start(_stone, ContentDB.tuning("handling"), 2.5)


func after_each() -> void:
	_root.free()


func _box(size: Vector3, at: Vector3, tilt_deg := 0.0) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	_root.add_child(body)
	body.global_transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(tilt_deg)), at)
	return body


func _aim(target: Vector3) -> void:
	await tree.physics_frame
	await tree.physics_frame
	_place.update(_root.get_world_3d().direct_space_state, EYE, (target - EYE).normalized())


func test_a_free_piece_stands_upright_and_reports_its_place() -> void:
	_box(Vector3(20.0, 1.0, 20.0), Vector3(0.0, -0.5, 0.0), 8.0)
	var look := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = Vector3(1.0, 0.5, 1.0)
	look.mesh = mesh
	look.position.y = 0.25
	var got := []
	var rules := {
		"size": mesh.size, "slope_deg": 20.0, "upright": true, "reach_m": 4.0, "step_deg": 15.0
	}
	_place.start_free(look, rules, func(at: Transform3D) -> void: got.append(at))
	await _aim(Vector3(0.0, 0.0, -2.5))
	check(_place.valid, _place.reason)
	check(_place.pose.basis.y.angle_to(Vector3.UP) < 0.001, "upright on a slope")
	_place.done.call(_place.pose)
	check_eq(got.size(), 1)
	_box(Vector3(0.4, 2.0, 0.4), Vector3(0.0, 1.0, -2.6))
	await _aim(Vector3(0.0, 0.3, -2.0))
	check(not _place.valid, "a post is in the way")
	_place.stop()
	check(not _place.done.is_valid(), "forgotten when it ends")


func test_a_free_piece_can_be_refused_by_its_own_rule() -> void:
	_box(Vector3(20.0, 1.0, 20.0), Vector3(0.0, -0.5, 0.0))
	var look := MeshInstance3D.new()
	look.mesh = BoxMesh.new()
	(look.mesh as BoxMesh).size = Vector3(0.4, 0.4, 0.4)
	var rules := {
		"slope_deg": 20.0,
		"upright": true,
		"reach_m": 4.0,
		"step_deg": 15.0,
		"refuses": func(at: Vector3) -> String: return "msg.trap_water" if at.x > 1.0 else "",
	}
	_place.start_free(look, rules, func(_at: Transform3D) -> void: pass)
	await _aim(Vector3(0.0, 0.0, -2.0))
	check(_place.valid, _place.reason)
	await _aim(Vector3(1.5, 0.0, -2.0))
	check(not _place.valid, "its own rule says no")
	check_eq(_place.reason, "msg.trap_water")
	_place.stop()
	check(not _place.refuses.is_valid(), "forgotten when it ends")


func test_t_12_6_table_slope_water() -> void:
	var table := _box(Vector3(1.0, 0.1, 1.0), Vector3(0.0, 0.75, -1.0))
	await _aim(Vector3(0.0, 0.8, -1.0))
	check(_place.valid, "green on a table top: %s" % _place.reason)
	var bottom := _place.pose * Vector3(0.0, -WorldItem.STAND_IN_M * 0.5, 0.0)  # stand-in box
	check_near(bottom.y, 0.8, 1e-3, "base on the table")
	var w := WorldItem.new()
	w.setup(ItemStack.of(_stone, 1))
	_root.add_child(w)
	w.global_transform = _place.pose
	w.sleeping = true
	var at := w.global_position
	for i in 30:
		await tree.physics_frame
	check(w.global_position.distance_to(at) < 0.01, "rests at the ghost pose within 1 cm")
	w.free()
	table.free()
	var slope := _box(Vector3(2.0, 0.1, 2.0), Vector3(0.0, 0.5, -1.2), 35.0)
	await _aim(Vector3(0.0, 0.55, -1.2))
	check_eq(_place.reason, "ghost.steep", "red on a 35° slope")
	check(not _place.valid, "invalid on the slope")
	slope.free()
	var ground := _box(Vector3(4.0, 0.1, 4.0), Vector3(0.0, -0.05, -1.0))
	_place.water = Puddle.new()
	await _aim(Vector3(0.0, 0.0, -1.0))
	check_eq(_place.reason, "ghost.water", "red in water")
	(_place.water as Puddle).under_a_bridge = true
	await _aim(Vector3(0.0, 0.0, -1.0))
	check(_place.valid, "green on a bridge over it")
	_place.water = null
	await _aim(Vector3(0.0, 0.0, -1.0))
	check(_place.valid, "green on dry ground")
	ground.free()


func test_reach_blocked_and_rotation() -> void:
	await _aim(Vector3(0.0, 1.6, -10.0))
	check_eq(_place.reason, "ghost.reach", "nothing within reach")
	_box(Vector3(4.0, 0.1, 4.0), Vector3(0.0, -0.05, -1.0))
	var post := _box(Vector3(0.3, 1.0, 0.3), Vector3(0.1, 0.5, -1.0))
	await _aim(Vector3(-0.1, 0.0, -1.0))
	check_eq(_place.reason, "ghost.blocked", "blocked by another body")
	post.free()
	var step := float(ContentDB.tuning("handling").place_step_deg)
	_place.rotate_steps(2)
	check_near(rad_to_deg(_place.yaw), -step * 2.0, 1e-3, "two rotate steps")
	await _aim(Vector3(-0.1, 0.0, -1.0))
	var fwd := -_place.pose.basis.z
	check_near(rad_to_deg(Vector3.FORWARD.angle_to(fwd)), step * 2.0, 0.1, "ghost turned")
	check(fwd.x > 0.0, "clockwise: what faced away now faces right")


func test_the_ghost_look_is_on_every_mesh_of_any_scene() -> void:
	var root := Node3D.new()
	_root.add_child(root)
	var meshes: Array[MeshInstance3D] = [MeshInstance3D.new(), MeshInstance3D.new()]
	root.add_child(meshes[0])
	meshes[0].add_child(meshes[1])
	var look := ShaderMaterial.new()
	Placement.cover(root, look)
	for m in meshes:
		check(m.material_override == look, "under a plain node")
	var alone := MeshInstance3D.new()
	_root.add_child(alone)
	Placement.cover(alone, look)
	check(alone.material_override == look, "the root itself")


func test_a_snapped_ghost_goes_where_it_is_told() -> void:
	var at := Transform3D(Basis.IDENTITY, Vector3(3, 0, -2))
	var answer := [at, ""]
	var asked := []
	var find := func(_eye: Vector3, _end: Vector3, hit: bool, turns: int) -> Array:
		asked.append([hit, turns])
		return answer
	_place.start_snapped(Node3D.new(), 5.0, find, Callable())
	_place.rotate_steps(2)
	_place.update(_root.get_world_3d().direct_space_state, EYE, Vector3.FORWARD)
	check_eq(asked, [[false, 2]], "nothing hit, turned twice")
	check(_place.valid and _place.pose == at, "there")
	answer[1] = "ghost.no_support"
	_place.update(_root.get_world_3d().direct_space_state, EYE, Vector3.FORWARD)
	check(not _place.valid and _place.reason == "ghost.no_support")
	answer.clear()
	_place.update(_root.get_world_3d().direct_space_state, EYE, Vector3.FORWARD)
	check_eq([_place.valid, _place.ghost.visible], [false, false], "nowhere")
	check_eq(_place.reason, "ghost.needs_foundation")
	_place.nowhere = "ghost.reach"
	_place.update(_root.get_world_3d().direct_space_state, EYE, Vector3.FORWARD)
	check_eq(_place.reason, "ghost.reach", "a piece that needs nothing below")
	_place.stop()
	check_eq([_place.turns, _place.nowhere], [0, "ghost.needs_foundation"], "as at first")
