class_name ContainerObject
extends StaticBody3D
## A container in the world (07 §2.5 rule 4): focusable with the "Open"
## action; its ItemContainer comes from the Region it is in (saved there,
## rolled once) or is its own outside a region. The Player opens it with
## Interact (Player.container_opened).

@export var sid := 0
@export var capacity := 1
@export var table := &""
@export var name_key := ""

var interactable := Interactable.new()
var _own: ItemContainer


func _ready() -> void:
	interactable.name_key = name_key
	interactable.primary_key = "prompt.open"
	add_child(interactable)


## This object's container (from its region when it is in one).
func item_container() -> ItemContainer:
	var n := get_parent()
	while n != null and not n is Region:
		n = n.get_parent()
	if n != null:
		return (n as Region).container(sid, capacity, table)
	if _own == null:
		_own = ItemContainer.new()
		_own.setup(sid, capacity, table)
	return _own


## Back to never opened; a container of a region stays as it is there.
func forget() -> void:
	_own = null
