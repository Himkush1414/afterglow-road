extends TestCase
## Shelter (16 §7, T-16-4): a closed hut, an opened door, a missing roof, a
## tent, and what a place is made of.

const CFG := {
	"roof_m": 12.0,
	"wall_m": 8.0,
	"rays": 16,
	"open_share": 0.3,
	"layers": [2, 3],
	"kind": "building"
}
const AT := Vector3(500, 40, 500)

var _root: Node3D


func before_each() -> void:
	_root = Node3D.new()
	tree.root.add_child(_root)


func after_each() -> void:
	_root.free()


func _slab(at: Vector3, size: Vector3, kind := "") -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = 1 << 1
	var c := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	c.shape = box
	b.add_child(c)
	if kind != "":
		b.set_meta(Shelter.KIND_META, kind)
	_root.add_child(b)
	b.global_position = AT + at
	return b


## A hut of 4 x 4 m; returns [roof, wall north].
func _hut(kind := "") -> Array[StaticBody3D]:
	var roof := _slab(Vector3(0, 2.5, 0), Vector3(4.4, 0.2, 4.4), kind)
	var north := _slab(Vector3(0, 1.2, -2), Vector3(4.2, 2.4, 0.2), kind)
	_slab(Vector3(0, 1.2, 2), Vector3(4.2, 2.4, 0.2), kind)
	_slab(Vector3(-2, 1.2, 0), Vector3(0.2, 2.4, 4.2), kind)
	_slab(Vector3(2, 1.2, 0), Vector3(0.2, 2.4, 4.2), kind)
	return [roof, north]


func _shelter() -> Shelter:
	var s := Shelter.new()
	s.setup(CFG, _root.get_world_3d())
	return s


func test_t_16_4_hut_door_and_roof() -> void:
	var hut := _hut()
	var s := _shelter()
	await tree.physics_frame
	await tree.physics_frame
	check_eq(s.look(AT), ["building", 1.0], "closed all around")
	hut[1].free()
	await tree.physics_frame
	var open: Array = s.look(AT)
	var missed := (1.0 - float(open[1])) * 16.0
	check_near(missed, roundf(missed), 1e-4, "whole rays: %f" % missed)
	check(missed >= 3.0 and missed <= 5.0, "one side of four open: %f rays" % missed)
	hut[0].free()
	await tree.physics_frame
	var bare: Array = s.look(AT)
	check_eq(bare[0], "", "no roof, no shelter")
	check(float(bare[1]) <= 0.3, "walls alone: %f" % bare[1])


func test_open_ground_has_none() -> void:
	await tree.physics_frame
	check_eq(_shelter().look(AT), ["", 0.0])


func test_the_kind_is_what_most_of_it_is_made_of() -> void:
	_hut("timber")
	var s := _shelter()
	await tree.physics_frame
	await tree.physics_frame
	check_eq(s.look(AT)[0], "timber")


func test_a_tent_counts_inside_only() -> void:
	var bed := CampBed.new()
	bed.kind = "tent"
	bed.enclosure = 0.9
	bed.room = Vector3(1.8, 1.4, 2.4)
	_root.add_child(bed)
	bed.global_transform = Transform3D(Basis(Vector3.UP, PI * 0.5), AT)
	check(bed.covers(AT + Vector3(1.1, 0.1, 0.0)), "along the turned tent")
	check(not bed.covers(AT + Vector3(0.0, 0.1, 1.1)), "beside it")
	check(not bed.covers(AT + Vector3(0.0, 1.6, 0.0)), "above it")
	var s := _shelter()
	s.inside_of = func(pos: Vector3) -> Array: return ["tent", 0.9] if bed.covers(pos) else []
	check_eq(s.at(AT), ["tent", 0.9])


func test_an_answer_holds_until_one_moves() -> void:
	var s := _shelter()
	var asked := [0]
	s.inside_of = func(_pos: Vector3) -> Array:
		asked[0] += 1
		return ["tent", 0.9]
	for i in 5:
		s.at(AT)
	check_eq(asked[0], 1, "asked once for one place")
	s.at(AT + Vector3(2, 0, 0))
	check_eq(asked[0], 2, "again after a step away")
