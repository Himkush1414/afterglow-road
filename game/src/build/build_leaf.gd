class_name BuildLeaf
extends StaticBody3D
## A door or a shutter in a building (16 §3): it turns about its left edge
## when the hand is on it. While it turns nothing bumps into it, and it does
## not close on someone who stands in the way.

## It starts to open or to shut.
signal moved(opens: bool)

## Layers of the player and the animals.
const LIVING := 1 << 5 | 1 << 6
const TURN_S := 0.55
const OPEN_ANGLE := -PI * 0.5

## Its state keeps {"open": bool}.
var piece: Structure.Piece
var interactable := Interactable.new()

var _shut: Transform3D
var _hinge: Vector3
var _shape := CollisionShape3D.new()
## 0 shut … 1 open.
var _turned := 0.0


## Hangs `p` at `at` (in the parent's frame), drawn with `mesh`.
func setup(p: Structure.Piece, at: Transform3D, mesh: Mesh, layers: int) -> void:
	piece = p
	_shut = at
	_hinge = Vector3(-p.def.size_m.x * 0.5, 0.0, 0.0)
	collision_layer = layers
	collision_mask = 0
	var look := MeshInstance3D.new()
	look.mesh = mesh
	add_child(look)
	var part: Array = PieceShapes.of(p.def)[0]
	_shape.shape = part[0]
	_shape.transform = part[1]
	add_child(_shape)
	interactable.name_key = p.def.name_key
	set_meta(Shelter.KIND_META, String(p.def.category))
	add_child(interactable)
	_turned = 1.0 if is_open() else 0.0
	_show()


func _physics_process(delta: float) -> void:
	_turned = move_toward(_turned, 1.0 if is_open() else 0.0, delta / TURN_S)
	_show()


func is_open() -> bool:
	return bool(piece.state.get("open", false))


## Where the hand reaches to (the Player's take action).
func middle() -> Vector3:
	return _shape.global_position


## The hand is on it: opens or shuts it.
func gather() -> void:
	if is_open() and _someone_in_the_way():
		return
	piece.state["open"] = not is_open()
	moved.emit(is_open())
	_show()


func _show() -> void:
	var goal := 1.0 if is_open() else 0.0
	var turn := Basis(Vector3.UP, OPEN_ANGLE * smoothstep(0.0, 1.0, _turned))
	transform = _shut * Transform3D(turn, _hinge - turn * _hinge)
	_shape.disabled = _turned != goal
	set_meta(Shelter.AJAR_META, is_open())
	interactable.primary_key = "prompt.close" if is_open() else "prompt.open"
	set_physics_process(_turned != goal)


func _someone_in_the_way() -> bool:
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _shape.shape
	q.transform = (get_parent() as Node3D).global_transform * _shut * _shape.transform
	q.collision_mask = LIVING
	return not get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()
