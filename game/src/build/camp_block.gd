class_name CampBlock
extends CampStation
## A block to build with: set against others on a half metre grid
## (BlockSnap), it keeps wind and rain off like a wall and is taken apart by
## holding on while nothing stands on it.

## Not drawn from farther away than this (m).
const SEEN_M := 260.0

## How large it is (m); its zero is the middle of its underside.
var size := Vector3.ONE


## The block of `piece`; `look` is its model.
static func of(piece: PieceDef, look: Node3D) -> CampBlock:
	var b := CampBlock.new()
	b.name_key = piece.name_key
	b.height_m = piece.size_m.y * 0.5
	b.size = piece.size_m
	b.collision_layer = Camp.SOLID | Camp.PIECE | Camp.WIND
	b.collision_mask = 0
	for n: Node in [look] + look.find_children("*", "MeshInstance3D", true, false):
		if n is MeshInstance3D:
			(n as MeshInstance3D).visibility_range_end = SEEN_M
	b.add_child(look)
	for part in shapes(piece.size_m, piece.stages):
		var c := CollisionShape3D.new()
		c.shape = part[0]
		c.position = part[1]
		b.add_child(c)
	return b


## The boxes of a block of `size`, [[BoxShape3D, middle], ...]: one, or with
## `steps` more than one a stair that rises towards -z.
static func shapes(size_m: Vector3, steps: int) -> Array[Array]:
	var out: Array[Array] = []
	var deep := size_m.z / steps
	for i in steps:
		var box := BoxShape3D.new()
		box.size = Vector3(size_m.x, size_m.y * (i + 1) / steps, deep)
		out.append([box, Vector3(0.0, box.size.y * 0.5, size_m.z * 0.5 - deep * (i + 0.5))])
	return out


## Whether something set up stands on it.
func carries() -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(size.x - 0.1, 0.04, size.z - 0.1)
	q.shape = box
	q.transform = global_transform.translated_local(Vector3.UP * (size.y + 0.03))
	q.collision_mask = Camp.SOLID | Camp.PIECE
	q.exclude = [get_rid()]
	for hit in get_world_3d().direct_space_state.intersect_shape(q, 8):
		if (hit.collider as Object).has_signal(&"packed"):
			return true
	return false
