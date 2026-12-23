class_name CampStation
extends StaticBody3D
## A work place the player built, such as a block to chop on: the hand goes
## to it and what can be made there is shown.

## The hand is on it.
signal used
## Asked to be taken apart.
signal packed

var name_key := ""
var height_m := 0.5
var interactable := Interactable.new()


func _ready() -> void:
	interactable.name_key = name_key
	interactable.primary_key = "prompt.use"
	interactable.hold_key = "prompt.take_apart"
	add_child(interactable)


## Where the hand reaches to (the Player's take action).
func middle() -> Vector3:
	return global_position + global_basis.y * height_m


func gather() -> void:
	used.emit()


## The hold action (the Player calls it).
func pack_up() -> void:
	packed.emit()
