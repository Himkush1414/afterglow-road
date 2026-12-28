class_name CampStation
extends StaticBody3D
## Something solid the player built. A work place, such as a block to chop
## on, has a primary key: the hand goes to it and what can be made there is
## shown. Furniture has none and can only be taken apart.

## The hand is on it.
signal used
## Asked to be taken apart.
signal packed

var name_key := ""
var height_m := 0.5
var interactable := Interactable.new()


func _ready() -> void:
	interactable.name_key = name_key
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
