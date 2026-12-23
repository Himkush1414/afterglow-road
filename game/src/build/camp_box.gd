class_name CampBox
extends ContainerObject
## A storage box the player built: opened with a tap, taken apart by holding
## on while it is empty.

## Asked to be taken apart.
signal packed


func _ready() -> void:
	super()
	interactable.hold_key = "prompt.take_apart"


## The hold action (the Player calls it).
func pack_up() -> void:
	packed.emit()


## Whether nothing is in it.
func is_empty() -> bool:
	return item_container().items.slots.all(func(s: Variant) -> bool: return s == null)
