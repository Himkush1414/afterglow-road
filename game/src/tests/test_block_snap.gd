extends TestCase
## Blocks to build with: where the next one goes, what holds it, and when one
## can be taken away.

const FULL := Vector3(1.0, 0.5, 0.5)
const HALF := Vector3(0.5, 0.5, 0.5)
const SLAB := Vector3(2.0, 0.25, 1.0)

var _root: Node3D
var _snap: BlockSnap


func before_each() -> void:
	_root = Node3D.new()
	tree.root.add_child(_root)
	_snap = BlockSnap.new()
	_snap.space = _root.get_world_3d().direct_space_state


func after_each() -> void:
	_root.free()


func _piece(size: Vector3, steps := 1) -> PieceDef:
	var p := PieceDef.new()
	p.id = &"brick"
	p.name_key = "piece.brick"
	p.size_m = size
	p.stages = steps
	return p


func _block(size: Vector3, at: Transform3D) -> CampBlock:
	var b := CampBlock.of(_piece(size), Node3D.new())
	_root.add_child(b)
	b.global_transform = at
	return b


func _settle() -> void:
	for i in 2:
		await tree.physics_frame


func test_the_next_one_lies_on_the_grid_of_the_first() -> void:
	var at := Transform3D(Basis(Vector3.UP, 0.6), Vector3(30.0, 5.0, -7.0))
	var b := _block(FULL, at)
	var side := BlockSnap.beside(b, at * Vector3(0.5, 0.2, 0.07), at.basis.x, FULL, 0)
	check((at.affine_inverse() * side).origin.is_equal_approx(Vector3(1.0, 0.0, 0.0)), "beside")
	var top := BlockSnap.beside(b, at * Vector3(0.3, 0.5, 0.1), Vector3.UP, FULL, 0)
	var local := (at.affine_inverse() * top).origin
	check(local.is_equal_approx(Vector3(0.5, 0.5, 0.0)), "on top, half over: %s" % local)
	var turned := BlockSnap.beside(b, at * Vector3(-0.2, 0.5, 0.1), Vector3.UP, FULL, 1)
	local = (at.affine_inverse() * turned).origin
	check_near(local.x, -0.25, 1e-4, "turned: half a metre wide")
	check_near(local.z, 0.0, 0.2501, "over the block")
	check_near(absf(turned.basis.x.dot(at.basis.z)), 1.0, 1e-4, "a quarter round")


func test_every_size_fits_every_side() -> void:
	var at := Transform3D(Basis(Vector3.UP, -1.1), Vector3(-4.0, 2.0, 9.0))
	var sizes: Array[Vector3] = [FULL, HALF, SLAB, Vector3(2.0, 0.25, 0.5)]
	for mine in sizes:
		var b := _block(mine, at)
		for other in sizes:
			for turns in 4:
				for way: Vector3 in [
					Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.BACK, Vector3.FORWARD
				]:
					var on := Vector3(0.0, mine.y * 0.5, 0.0) + way * mine * 0.5
					var pose := BlockSnap.beside(b, at * on, at.basis * way, other, turns)
					var box := AABB(-other * 0.5, other)
					box.position.y = 0.0
					var there := at.affine_inverse() * pose * box
					var here := AABB(Vector3(-mine.x * 0.5, 0.0, -mine.z * 0.5), mine)
					var name := "%s at %s of %s, turned %d" % [other, way, mine, turns]
					check(not here.grow(-0.01).intersects(there.grow(-0.01)), name)
					check(here.grow(0.01).intersects(there.grow(0.01)), name + " touches")
		b.free()


func test_a_block_needs_something_under_it() -> void:
	_snap.height_at = func(_x: float, _z: float) -> float: return 0.0
	check_eq(_snap.reason_at(Transform3D.IDENTITY, FULL), "", "on the ground")
	var high := Transform3D(Basis.IDENTITY, Vector3(0.0, 0.5, 0.0))
	check_eq(_snap.reason_at(high, FULL), BlockSnap.NOTHING_UNDER, "in the air")
	_block(FULL, Transform3D.IDENTITY)
	await _settle()
	check_eq(_snap.reason_at(high, FULL), "", "on a block")
	check_eq(_snap.reason_at(Transform3D.IDENTITY, FULL), "ghost.blocked", "not into one")
	var out := Transform3D(Basis.IDENTITY, Vector3(1.0, 0.5, 0.0))
	check_eq(_snap.reason_at(out, SLAB), "", "a slab reaches out over an edge")
	out.origin.x = 2.0
	check_eq(_snap.reason_at(out, SLAB), BlockSnap.NOTHING_UNDER, "but not from beside it")


func test_looking_at_the_ground_and_at_a_block() -> void:
	_snap.height_at = func(x: float, _z: float) -> float: return 0.2 * x
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	(shape.shape as WorldBoundaryShape3D).plane = Plane(Vector3(-0.2, 1.0, 0.0).normalized(), 0.0)
	ground.add_child(shape)
	ground.collision_layer = 1
	_root.add_child(ground)
	await _settle()
	var eye := Vector3(0.0, 1.6, 2.0)
	var def := _piece(FULL)
	var got := _snap.find(eye, Vector3.ZERO, true, 0, def)
	check_eq(got[1], "", "on the slope")
	check_near((got[0] as Transform3D).origin.y, -0.1, 0.01, "no gap at the low end")
	check_eq(_snap.find(eye, Vector3(0.0, 1.0, -9.0), false, 0, def), [], "nothing there")
	var b := _block(FULL, got[0])
	await _settle()
	var on_top := _snap.find(eye, b.global_position + Vector3(0.0, 0.5, 0.0), true, 0, def)
	check_near((on_top[0] as Transform3D).origin.y, 0.4, 0.01, "the next one on top")
	check_eq(on_top[1], "", "fits")
	_block(FULL, on_top[0])
	await _settle()
	check(b.carries(), "something stands on the first")


func test_on_the_ground_beside_a_block_it_joins_the_row() -> void:
	var at := Transform3D(Basis(Vector3.UP, 0.4), Vector3(12.0, 3.0, 5.0))
	var b := _block(FULL, at)
	var next := BlockSnap.in_row(b, at * Vector3(1.13, 0.52, 0.1), FULL, 0)
	var local := (at.affine_inverse() * next).origin
	check(local.is_equal_approx(Vector3(1.0, 0.5, 0.0)), "a step up with the ground: %s" % local)
	next = BlockSnap.in_row(b, at * Vector3(1.13, 0.3, 0.1), FULL, 0)
	check_near((at.affine_inverse() * next).origin.y, 0.0, 1e-4, "level while it shows")
	next = BlockSnap.in_row(b, at * Vector3(0.9, -0.02, 0.0), HALF, 0)
	local = (at.affine_inverse() * next).origin
	check(local.is_equal_approx(Vector3(0.75, 0.0, 0.0)), "level where the ground is: %s" % local)
	await _settle()
	check(_snap._neighbour(at * Vector3(1.2, 0.0, 0.0)) == b, "near")
	check(_snap._neighbour(at * Vector3(4.0, 0.0, 0.0)) == null, "far")


func test_a_stair_has_a_shape_for_each_step() -> void:
	var parts := CampBlock.shapes(Vector3(1.0, 0.5, 0.5), 2)
	check_eq(parts.size(), 2)
	check_near((parts[0][0] as BoxShape3D).size.y, 0.25, 1e-6, "the low one in front")
	check((parts[0][1] as Vector3).z > (parts[1][1] as Vector3).z, "rises away")
