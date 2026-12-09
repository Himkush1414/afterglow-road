class_name DroppedPack
extends ContainerObject
## The pack left at the place of death (13 §7): a container holding the
## dropped stacks, one slot each; focusable with Open. Saved by the game
## as {uid, pos, items}.

## Placeholder size of the pack, metres.
const SIZE := Vector3(0.5, 0.3, 0.35)

var uid := 0


func _init() -> void:
	name_key = "fixture.dropped_pack"


func _ready() -> void:
	super()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = SIZE
	shape.shape = box
	shape.position.y = SIZE.y * 0.5
	add_child(shape)
	var mesh := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = SIZE
	mesh.mesh = bm
	mesh.position.y = SIZE.y * 0.5
	add_child(mesh)


## Holds `stacks` (ItemStack or null entries skipped), one per slot.
func fill(stacks: Array) -> void:
	var kept := stacks.filter(func(s: Variant) -> bool: return s != null)
	_own = ItemContainer.new()
	_own.setup(uid, maxi(kept.size(), 1))
	_own.opened = true  # nothing to roll
	for i in kept.size():
		_own.items.slots[i] = kept[i]


## The pack's own container (never a region's).
func item_container() -> ItemContainer:
	if _own == null:
		fill([])
	return _own
