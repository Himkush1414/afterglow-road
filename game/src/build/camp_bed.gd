class_name CampBed
extends SleepPlace
## A tent or a bedroll the player laid out: sleep in it with a tap, pack it up
## by holding on.

## Asked to be packed up.
signal packed

## Room under the canvas, along the bed's own axes from its middle on the
## ground (m); zero: it has no canvas.
var room := Vector3.ZERO


func _ready() -> void:
	super()
	interactable.hold_key = "prompt.pack"


## Whether feet at `pos` are under the canvas.
func covers(pos: Vector3) -> bool:
	var at := (global_transform.affine_inverse() * pos).abs()
	return at.x < room.x * 0.5 and at.z < room.z * 0.5 and at.y < room.y


## The hold action (the Player calls it).
func pack_up() -> void:
	packed.emit()
