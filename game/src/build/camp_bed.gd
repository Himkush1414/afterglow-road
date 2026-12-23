class_name CampBed
extends SleepPlace
## A tent or a bedroll the player laid out: sleep in it with a tap, pack it up
## by holding on.

## Asked to be packed up.
signal packed


func _ready() -> void:
	super()
	interactable.hold_key = "prompt.pack"


## The hold action (the Player calls it).
func pack_up() -> void:
	packed.emit()
